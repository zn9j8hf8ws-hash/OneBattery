import Foundation

struct MCHOSEGLWProtocol: HIDProtocol {
    let definition: ProtocolDeviceDefinition

    init(definition: ProtocolDeviceDefinition = BuiltInProtocolDefinitions.mchoseK99) {
        self.definition = definition
    }

    var queryPolicy: HIDQueryPolicy {
        HIDQueryPolicy(successInterval: 10 * 60, failureCooldown: 60)
    }

    func read(exchange: ExchangeFn) -> DeviceReading {
        if let direct = exchange(
            glwRequest(command: 5, offset: 0, length: 56), 0, 1.0),
           let parsed = parseFunctionConfig(direct) {
            return live(parsed)
        }

        guard let base = exchange(glwRequest(command: 4, offset: 0, length: 56), 0, 1.0),
              base.count == 64, base[0] == 0xAA, base[1] == 0x04 else {
            return failure("设备没有回复", state: .offline)
        }

        let data = Array(base[8..<64])
        let slots = Array(data[2..<6])
        let profile: Int
        if slots.sorted() == [0, 1, 2, 3] {
            profile = Int(slots[Int(data[0])])
        } else if data[0] <= 3 {
            profile = Int(data[0])
        } else {
            return failure("活动配置索引异常", state: .unavailable)
        }

        guard let first = exchange(
                glwRequest(command: 5, offset: 64 * profile, length: 56),
                0, 1.0),
              first.count == 64, first[0] == 0xAA, first[1] == 0x05,
              let tail = exchange(
                glwRequest(command: 5, offset: 64 * profile + 56, length: 8),
                0, 1.0),
              tail.count == 64, tail[0] == 0xAA, tail[1] == 0x05 else {
            return failure("配置读取失败", state: .offline)
        }

        let config = Array(first[8..<64]) + Array(tail[8..<16])
        return live((rawByte: config[32], source: "分段配置"))
    }

    private func parseFunctionConfig(
        _ data: [UInt8]
    ) -> (rawByte: UInt8, source: String)? {
        guard data.count == 64, data[0] == 0xAA, data[1] == 0x05 else {
            return nil
        }
        let size = Int(data[4])
        guard size >= 33, 8 + size <= data.count else { return nil }
        return (data[8 + 32], "func-config")
    }

    private func live(_ parsed: (rawByte: UInt8, source: String)) -> DeviceReading {
        let level = Int(parsed.rawByte & 0x7F)
        guard level <= 100 else {
            return failure(
                "电量数据超出范围", state: .unavailable,
                reason: .invalidReply)
        }
        let charging = (parsed.rawByte & 0x80) != 0
        return DeviceReading(
            id: definition.id,
            name: displayName,
            level: level,
            charging: charging,
            detail: "\(displayName) | 2.4G 无线",
            ok: true,
            kind: kind,
            source: .hid,
            state: .live)
    }

    private func failure(
        _ detail: String, state: DeviceState,
        reason: DeviceFailureReason? = nil
    ) -> DeviceReading {
        DeviceReading(
            id: definition.id,
            name: displayName,
            level: nil,
            charging: nil,
            detail: detail,
            ok: false,
            kind: kind,
            source: .hid,
            state: state,
            failureReason: reason ?? (state == .offline ? .noReply : .invalidReply))
    }

    private func glwRequest(command: UInt8, offset: Int, length: UInt8) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: 64)
        packet[0] = 0x55
        packet[1] = command
        packet[4] = length
        packet[5] = UInt8(offset & 255)
        packet[6] = UInt8(offset >> 8)
        packet[3] = packet[4..<64].reduce(UInt8(0), { ($0 + $1) & 0xFF })
        return packet
    }
}
