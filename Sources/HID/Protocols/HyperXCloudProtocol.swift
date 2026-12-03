import Foundation

struct HyperXCloudProtocol: HIDProtocol {
    enum Variant: Equatable {
        case cloudII
        case cloudIII
    }

    let definition: ProtocolDeviceDefinition
    let variant: Variant

    func read(exchange: ExchangeFn) -> DeviceReading {
        failure(
            "HyperX 协议需要 HID 帧接口",
            state: .unavailable,
            reason: .unsupported)
    }

    func read(io: HIDDeviceIO) -> DeviceReading {
        guard let transfer = io.transferFrame else {
            return failure(
                "HID 帧接口不可用",
                state: .unavailable,
                reason: .unsupported)
        }
        let batteryCommand: UInt8 = variant == .cloudII ? 0x02 : 0x89
        guard let battery = query(
            batteryCommand,
            transfer: transfer) else {
            return failure(
                "设备没有回复",
                state: .offline,
                reason: .noReply)
        }
        guard let level = parseBattery(battery) else {
            return failure(
                "设备回复电量无效",
                state: .unavailable,
                reason: .invalidReply)
        }
        let chargingCommand: UInt8 = variant == .cloudII ? 0x03 : 0x8A
        let charging = query(
            chargingCommand,
            transfer: transfer).flatMap(parseCharging)
        return DeviceReading(
            id: definition.id,
            name: definition.name,
            level: level,
            charging: charging,
            detail: "\(definition.name) | HyperX | HID",
            ok: true,
            kind: .headphone,
            source: .hid,
            state: .live)
    }

    private func query(
        _ command: UInt8,
        transfer: FrameTransferFn
    ) -> [UInt8]? {
        let packet: [UInt8]
        let length: Int
        switch variant {
        case .cloudII:
            packet = [0x06, 0xFF, 0xBB, command]
                + [UInt8](repeating: 0, count: 48)
            length = 52
        case .cloudIII:
            packet = [0x66, command]
                + [UInt8](repeating: 0, count: 60)
            length = 62
        }
        return transfer(packet, packet[0], packet[0], length == 52 ? 1.0 : 1.2)
    }

    private func parseBattery(_ data: [UInt8]) -> Int? {
        switch variant {
        case .cloudII:
            guard data.count > 7,
                  Array(data[0..<4]) == [0x06, 0xFF, 0xBB, 0x02],
                  (0...100).contains(Int(data[7])) else {
                return nil
            }
            return Int(data[7])
        case .cloudIII:
            guard data.count > 4,
                  data[0] == 0x66,
                  data[1] == 0x89 || data[1] == 0x0D,
                  data[2] != 0 || data[3] != 0,
                  (0...100).contains(Int(data[4])) else {
                return nil
            }
            return Int(data[4])
        }
    }

    private func parseCharging(_ data: [UInt8]) -> Bool? {
        switch variant {
        case .cloudII:
            guard data.count > 4,
                  Array(data[0..<4]) == [0x06, 0xFF, 0xBB, 0x03] else {
                return nil
            }
            return data[4] == 1
        case .cloudIII:
            guard data.count > 2,
                  data[0] == 0x66,
                  data[1] == 0x8A || data[1] == 0x0C else {
                return nil
            }
            switch data[2] {
            case 0: return false
            case 1, 2: return true
            default: return nil
            }
        }
    }

    private func failure(
        _ detail: String,
        state: DeviceState,
        reason: DeviceFailureReason
    ) -> DeviceReading {
        DeviceReading(
            id: definition.id,
            name: definition.name,
            level: nil,
            charging: nil,
            detail: detail,
            ok: false,
            kind: .headphone,
            source: .hid,
            state: state,
            failureReason: reason)
    }
}
