import Foundation

struct FixedReportProtocol: HIDProtocol {
    let definition: ProtocolDeviceDefinition

    func read(exchange: ExchangeFn) -> DeviceReading {
        guard let data = exchange(request, reportID, timeout) else {
            return failure(
                "设备没有回复", state: .offline, reason: .noReply)
        }
        guard let parsed = parse(data) else {
            return failure(
                "设备回复无效", state: .unavailable, reason: .invalidReply)
        }
        return DeviceReading(
            id: definition.id,
            name: displayName,
            level: parsed.level,
            charging: parsed.charging,
            detail: parsed.detail,
            ok: parsed.level != nil,
            kind: kind,
            source: .hid,
            state: parsed.level == nil ? .unavailable : .live)
    }

    private var request: [UInt8] {
        switch definition.adapter {
        case .aulaMouse:
            return [0x04, 0x00, 0x00, 0x1A, 0x00] + [UInt8](repeating: 0, count: 59)
        case .g3m:
            return [0x04, 0x20, 0x00, 0x1A, 0x06] + [UInt8](repeating: 0, count: 59)
        case .vgnDragonfly3:
            return [0x00, 0x55, 0x30] + [UInt8](repeating: 0, count: 61)
        case .flydigi:
            return [0x03, 0x5A, 0xA5, 0x01, 0x02, 0x03]
                + [UInt8](repeating: 0, count: 26)
        case .delux17:
            return [0x08, 0x04, 0x00] + [UInt8](repeating: 0, count: 13) + [0x49]
        case .weikavNut75:
            return [0xAA, 0x10, 0x30, 0x00, 0x00, 0x00, 0x01]
                + [UInt8](repeating: 0, count: 57)
        case .compx17, .mchoseGLW, .razerFeature, .declarativeFamily,
             .hyperXCloudII, .hyperXCloudIII, .logitechHIDPP:
            return []
        }
    }

    private var reportID: UInt8 {
        switch definition.adapter {
        case .aulaMouse, .g3m: return 0x04
        case .vgnDragonfly3: return 0x00
        case .flydigi: return 0x03
        case .delux17: return 0x08
        case .weikavNut75: return 0x00
        case .compx17, .mchoseGLW, .razerFeature, .declarativeFamily,
             .hyperXCloudII, .hyperXCloudIII, .logitechHIDPP:
            return 0
        }
    }

    private var timeout: Double { 1.2 }

    private func failure(
        _ detail: String, state: DeviceState,
        reason: DeviceFailureReason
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
            failureReason: reason)
    }

    private func parse(_ data: [UInt8]) -> (level: Int?, charging: Bool?, detail: String)? {
        switch definition.adapter {
        case .aulaMouse:
            guard data.count == 64,
                  Array(data[0..<4]) == [0x04, 0x00, 0x00, 0x1A],
                  data != request,
                  (0...100).contains(Int(data[8])),
                  data[9] == 0 || data[9] == 1 else { return nil }
            return (Int(data[8]), data[9] == 1,
                    "\(displayName) | 2.4G 无线")

        case .g3m:
            guard data.count == 64, data[0] == 0x04, data[3] == 0x1A,
                  data[7] != 0xFE, data[7] != 0xFF,
                  (0...100).contains(Int(data[8])),
                  data != request else { return nil }
            return (Int(data[8]), nil, "\(displayName) | 2.4G 无线")

        case .vgnDragonfly3:
            guard data.count == 64, data[1] == 0x30, data[9] != 1,
                  (0...100).contains(Int(data[8])) else { return nil }
            return (Int(data[8]), nil, "\(displayName) | 2.4G 无线")

        case .flydigi:
            guard data.count == 32,
                  Array(data[0..<7]) == [0x04, 0x5A, 0xA5, 0x01, 0x01, 0x00, 0x80],
                  data[7] == 1 || data[7] == 2 else { return nil }
            let tier = Int(data[12] & 0x0F)
            let charge = data[12] >> 4
            guard charge == 0, tier <= 5 else { return nil }
            return (tier * 20, false,
                    "\(displayName) | 约 \(tier * 20)% (\(tier)/5)")

        case .delux17:
            let checksum = data.reduce(0) { ($0 + Int($1)) & 0xFF }
            guard data.count == 17, data[0] == 0x08, data[1] == 0x04,
                  data[2] == 0x00, checksum == 0x55,
                  (0...100).contains(Int(data[6])) else { return nil }
            let millivolts = Int(data[8]) << 8 | Int(data[9])
            guard (2_500...5_000).contains(millivolts) else { return nil }
            return (Int(data[6]), nil,
                    "\(displayName) | \(millivolts) mV")

        case .weikavNut75:
            guard data.count == 64, data[0] == 0x55, data[1] == 0x10,
                  (1...100).contains(Int(data[25])) else { return nil }
            return (Int(data[25]), nil, "\(displayName) | 2.4G 无线")

        case .compx17, .mchoseGLW, .razerFeature, .declarativeFamily,
             .hyperXCloudII, .hyperXCloudIII, .logitechHIDPP:
            return nil
        }
    }
}
