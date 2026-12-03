import Foundation

struct RazerFeatureProtocol: HIDProtocol {
    let definition: ProtocolDeviceDefinition

    var queryPolicy: HIDQueryPolicy {
        HIDQueryPolicy(successInterval: 5 * 60, failureCooldown: 60)
    }

    func read(exchange: ExchangeFn) -> DeviceReading {
        failure(
            "Razer 协议需要 Feature Report",
            state: .unavailable,
            reason: .unsupported)
    }

    func read(io: HIDDeviceIO) -> DeviceReading {
        guard let getFeature = io.getFeature, let setFeature = io.setFeature else {
            return failure(
                "Feature Report 不可用",
                state: .unavailable,
                reason: .unsupported)
        }
        for transaction in [UInt8(0x1F), 0x3F, 0xFF, 0x08, 0x9F] {
            switch command(
                transaction: transaction, commandClass: 0x07, commandID: 0x80,
                getFeature: getFeature, setFeature: setFeature) {
            case .success(let args):
                guard args.count > 1 else {
                    return failure(
                        "Razer 电量字段缺失",
                        state: .unavailable,
                        reason: .invalidReply)
                }
                let raw = Int(args[1])
                let level = min(100, (raw * 100 + 127) / 255)
                var charging: Bool? = nil
                if case .success(let chargingArgs) = command(
                    transaction: transaction, commandClass: 0x07, commandID: 0x84,
                    getFeature: getFeature, setFeature: setFeature),
                   chargingArgs.count > 1 {
                    charging = chargingArgs[1] == 1
                }
                return DeviceReading(
                    id: definition.id,
                    name: displayName(from: io.productName),
                    level: level,
                    charging: charging,
                    detail: "\(displayName(from: io.productName)) | Razer | \(level)%",
                    ok: true,
                    kind: kind(from: io.productName),
                    source: .hid,
                    state: .live)
            case .offline:
                return failure(
                    "Razer 设备睡眠或离线",
                    state: .offline,
                    reason: .noReply)
            case .unsupported:
                return failure(
                    "Razer 设备不支持电量查询",
                    state: .unavailable,
                    reason: .unsupported)
            case .noReply:
                continue
            }
        }
        return failure(
            "Razer Feature Report 没有回复",
            state: .offline,
            reason: .noReply)
    }

    private enum CommandResult {
        case success([UInt8])
        case offline
        case unsupported
        case noReply
    }

    private func command(
        transaction: UInt8,
        commandClass: UInt8,
        commandID: UInt8,
        getFeature: FeatureGetFn,
        setFeature: FeatureSetFn
    ) -> CommandResult {
        let request = report(
            transaction: transaction,
            commandClass: commandClass,
            commandID: commandID)
        var shouldSend = true
        for _ in 0..<3 {
            if shouldSend, !setFeature(request, 0) {
                return .noReply
            }
            Thread.sleep(forTimeInterval: 0.02)
            shouldSend = true
            guard var response = getFeature(0, 91) else { continue }
            if response.count >= 91, response[0] == 0 {
                response.removeFirst()
            }
            guard response.count >= 90 else { continue }
            let crc = response[2..<88].reduce(UInt8(0), ^)
            guard response[1] == transaction,
                  response[2] == 0,
                  response[3] == 0,
                  response[4] == 0,
                  response[5] == 0x02,
                  response[6] == commandClass,
                  response[7] == commandID,
                  response[88] == crc else {
                continue
            }
            switch response[0] {
            case 0x01:
                shouldSend = false
                continue
            case 0x02:
                return .success(Array(response[8..<88]))
            case 0x04:
                return .offline
            case 0x03, 0x05:
                return .unsupported
            default:
                continue
            }
        }
        return .noReply
    }

    private func report(
        transaction: UInt8, commandClass: UInt8, commandID: UInt8
    ) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: 90)
        packet[1] = transaction
        packet[5] = 0x02
        packet[6] = commandClass
        packet[7] = commandID
        packet[88] = packet[2..<88].reduce(UInt8(0), ^)
        return packet
    }

    private func displayName(from product: String) -> String {
        let suffixes = [
            " Dongle", " (Wired)", " (Wireless)", " Wireless Receiver",
            " Receiver", " HyperSpeed Dongle",
        ]
        var name = product.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in suffixes where name.hasSuffix(suffix) {
            name.removeLast(suffix.count)
            break
        }
        return name.isEmpty ? "Razer device" : name
    }

    private func kind(from product: String) -> DeviceKind {
        let name = product.lowercased()
        if name.contains("keyboard") || name.contains("blackwidow")
            || name.contains("huntsman") || name.contains("deathstalker")
            || name.contains("ornata") {
            return .keyboard
        }
        if name.contains("headset") || name.contains("blackshark")
            || name.contains("kraken") || name.contains("barracuda")
            || name.contains("nari") {
            return .headphone
        }
        return .mouse
    }

    private func failure(
        _ detail: String, state: DeviceState,
        reason: DeviceFailureReason
    ) -> DeviceReading {
        DeviceReading(
            id: definition.id,
            name: definition.name,
            level: nil,
            charging: nil,
            detail: detail,
            ok: false,
            kind: definition.kind,
            source: .hid,
            state: state,
            failureReason: reason)
    }
}
