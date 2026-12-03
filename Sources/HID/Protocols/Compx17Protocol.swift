import Foundation

struct Compx17Protocol: HIDProtocol {
    let definition: ProtocolDeviceDefinition

    init(definition: ProtocolDeviceDefinition = BuiltInProtocolDefinitions.vgnF1) {
        self.definition = definition
    }

    func read(exchange: ExchangeFn) -> DeviceReading {
        let status = query(command: 0x03, exchange: exchange, timeout: 0.3)
        if let status, status[6] == 0 {
            return reading(
                level: nil, charging: nil, ok: false, state: .offline,
                detail: "接收器在线，鼠标未连接",
                failureReason: .notLinked)
        }

        for _ in 0..<3 {
            guard let data = query(command: 0x04, exchange: exchange, timeout: 0.8)
            else { continue }
            let level = Int(data[6])
            guard (0...100).contains(level) else { continue }
            let charging = data[7] != 0
            let millivolts = Int(data[8]) << 8 | Int(data[9])
            return reading(
                level: level, charging: charging, ok: true, state: .live,
                detail: "\(displayName) | \(charging ? "充电中" : "2.4G 无线") | \(millivolts) mV",
                failureReason: nil)
        }

        return reading(
            level: nil, charging: nil, ok: false, state: .offline,
            detail: "设备没有回复",
            failureReason: .noReply)
    }

    private func query(
        command: UInt8, exchange: ExchangeFn, timeout: Double
    ) -> [UInt8]? {
        guard let data = exchange(request(command), 0x08, timeout),
              data.count >= 17,
              data[0] == 0x08,
              data[1] == command,
              data != request(command) else {
            return nil
        }
        return data
    }

    private func request(_ command: UInt8) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: 17)
        packet[0] = 0x08
        packet[1] = command
        packet[16] = (0x55 - packet[0..<16].reduce(0, +)) & 0xFF
        return packet
    }

    private func reading(
        level: Int?, charging: Bool?, ok: Bool, state: DeviceState,
        detail: String, failureReason: DeviceFailureReason? = nil
    ) -> DeviceReading {
        DeviceReading(
            id: definition.id,
            name: displayName,
            level: level,
            charging: charging,
            detail: detail,
            ok: ok,
            kind: kind,
            source: .hid,
            state: state,
            failureReason: failureReason)
    }
}

typealias VGNProtocol = Compx17Protocol
