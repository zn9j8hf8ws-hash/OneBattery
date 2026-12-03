import Foundation

struct LogitechHIDPPProtocol: HIDProtocol {
    let definition: ProtocolDeviceDefinition

    func read(exchange: ExchangeFn) -> DeviceReading {
        failure("Logitech HID++ 需要 HID 帧接口")
    }

    func readAll(io: HIDDeviceIO) -> [DeviceReading] {
        guard let transfer = io.transferFrame else {
            return [failure("HID 帧接口不可用")]
        }
        let slots = Array(UInt8(1)...UInt8(6)) + [0xFF]
        var readings = [DeviceReading]()
        for slot in slots {
            guard let battery = queryBattery(slot: slot, transfer: transfer) else {
                continue
            }
            let identity = queryIdentity(slot: slot, transfer: transfer)
            let kind = identity.kind ?? definition.kind
            let name = identity.name.isEmpty
                ? fallbackName(kind: kind, slot: slot)
                : identity.name
            let id = "\(io.deviceKey)-slot-\(String(format: "%02X", slot))"
            readings.append(DeviceReading(
                id: id,
                name: name,
                level: battery.level,
                charging: battery.charging,
                detail: "\(name) | Logitech HID++",
                ok: true,
                kind: kind,
                source: .hid,
                state: .live))
        }
        if readings.isEmpty {
            return []
        }
        return readings
    }

    private struct Battery {
        let level: Int
        let charging: Bool?
    }

    private func queryBattery(
        slot: UInt8,
        transfer: FrameTransferFn
    ) -> Battery? {
        if let index = featureIndex(
            0x1004, slot: slot, transfer: transfer),
           let params = request(
            slot: slot, featureIndex: index,
            function: 1, transfer: transfer) {
            let level = Int(params[0])
            if (1...100).contains(level) {
                return Battery(
                    level: level,
                    charging: (1...4).contains(Int(params[2])))
            }
        }
        if let index = featureIndex(
            0x1000, slot: slot, transfer: transfer),
           let params = request(
            slot: slot, featureIndex: index,
            function: 0, transfer: transfer) {
            let level = Int(params[0])
            if (1...100).contains(level) {
                return Battery(
                    level: level,
                    charging: (1...4).contains(Int(params[2])))
            }
        }
        for feature in [UInt16(0x1001), 0x1F20] {
            guard let index = featureIndex(
                feature, slot: slot, transfer: transfer),
                let params = request(
                    slot: slot, featureIndex: index,
                    function: 0, transfer: transfer) else {
                continue
            }
            let millivolts = Int(params[0]) << 8 | Int(params[1])
            if feature == 0x1F20, params[2] & 0x01 == 0 {
                continue
            }
            if let level = voltagePercent(millivolts) {
                return Battery(
                    level: level,
                    charging: params[2] & 0x02 != 0)
            }
        }
        return nil
    }

    private func featureIndex(
        _ feature: UInt16,
        slot: UInt8,
        transfer: FrameTransferFn
    ) -> UInt8? {
        guard let params = request(
            slot: slot,
            featureIndex: 0,
            function: 0,
            extra: [UInt8(feature >> 8), UInt8(feature & 0xFF)],
            transfer: transfer),
            let index = params.first,
            index != 0 else {
            return nil
        }
        return index
    }

    private func queryIdentity(
        slot: UInt8,
        transfer: FrameTransferFn
    ) -> (name: String, kind: DeviceKind?) {
        guard let nameIndex = featureIndex(
            0x0005, slot: slot, transfer: transfer),
              let lengthReply = request(
                slot: slot, featureIndex: nameIndex,
                function: 0, transfer: transfer),
              let length = lengthReply.first,
              (1...64).contains(Int(length)) else {
            return ("", nil)
        }
        var bytes = [UInt8]()
        var offset = 0
        while offset < Int(length), bytes.count < Int(length) {
            guard let chunk = request(
                slot: slot, featureIndex: nameIndex,
                function: 1, extra: [UInt8(offset)],
                transfer: transfer) else {
                break
            }
            let take = min(16, Int(length) - offset)
            bytes.append(contentsOf: chunk.prefix(take))
            offset += take
        }
        let name = String(decoding: bytes, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let kindReply = request(
            slot: slot, featureIndex: nameIndex,
            function: 2, transfer: transfer)
        let kind: DeviceKind?
        switch kindReply?.first ?? 0xFF {
        case 0, 2: kind = .keyboard
        case 3, 4, 5: kind = .mouse
        default: kind = nil
        }
        return (name, kind)
    }

    private func request(
        slot: UInt8,
        featureIndex: UInt8,
        function: UInt8,
        extra: [UInt8] = [],
        transfer: FrameTransferFn
    ) -> [UInt8]? {
        let swid = LogitechSequence.shared.next()
        var packet = [UInt8](repeating: 0, count: 20)
        packet[0] = 0x11
        packet[1] = slot
        packet[2] = featureIndex
        packet[3] = (function << 4) | swid
        for (index, byte) in extra.prefix(16).enumerated() {
            packet[4 + index] = byte
        }
        guard let frame = transfer(
            packet, 0x11, 0x11, 0.45),
              frame.count >= 7,
              frame[0] == 0x11,
              frame[1] == slot,
              frame[2] != 0x8F,
              frame[2] != 0xFF,
              frame[2] == featureIndex,
              frame[3] & 0x0F == swid else {
            return nil
        }
        return Array(frame.dropFirst(4))
    }

    private func voltagePercent(_ millivolts: Int) -> Int? {
        guard millivolts >= 2_500 else { return nil }
        let curve = [
            (4_186, 100), (4_067, 90), (3_989, 80), (3_922, 70),
            (3_859, 60), (3_811, 50), (3_778, 40), (3_751, 30),
            (3_717, 20), (3_671, 10), (3_646, 5), (3_579, 2),
            (3_500, 0),
        ]
        if millivolts >= curve[0].0 { return 100 }
        for index in 1..<curve.count {
            let high = curve[index - 1]
            let low = curve[index]
            if millivolts >= low.0 {
                let value = Double(low.1)
                    + Double(millivolts - low.0)
                    * Double(high.1 - low.1)
                    / Double(high.0 - low.0)
                return Int(value.rounded())
            }
        }
        return 0
    }

    private func fallbackName(kind: DeviceKind, slot: UInt8) -> String {
        let type: String
        switch kind {
        case .keyboard: type = "Keyboard"
        case .headphone: type = "Headset"
        case .gamepad: type = "Controller"
        case .mouse: type = "Mouse"
        }
        return slot == 0xFF ? "Logitech \(type)" : "Logitech \(type) \(slot)"
    }

    private func failure(_ detail: String) -> DeviceReading {
        DeviceReading(
            id: definition.id,
            name: definition.name,
            level: nil,
            charging: nil,
            detail: detail,
            ok: false,
            kind: definition.kind,
            source: .hid,
            state: .offline,
            failureReason: .noReply)
    }
}

private final class LogitechSequence {
    static let shared = LogitechSequence()
    private let lock = NSLock()
    private var value: UInt8 = 9

    func next() -> UInt8 {
        lock.lock()
        defer { lock.unlock() }
        value = value == 15 ? 10 : value + 1
        return value
    }
}
