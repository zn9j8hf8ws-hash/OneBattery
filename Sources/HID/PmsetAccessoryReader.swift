import Foundation

// 系统蓝牙配件（鼠标/键盘/耳机），数据源与控制中心同源：pmset -g accps
struct SystemAccessory: Sendable {
    let name: String          // 具体型号名
    let kind: DeviceKind
    let identifier: String    // 蓝牙地址或 BLE UUID
    let level: Int
    let charging: Bool?
    let vendorID: Int?
    let productID: Int?

    var stableKey: String { "bt-\(identifier.lowercased())" }
}

enum PmsetAccessoryReader {
    // 只判断"在场"（设备在不在），用轻量文本输出
    static func presentIdentifiers() -> Set<String> {
        guard let out = run(["-g", "accps"]) else { return [] }
        var ids = Set<String>()
        for line in out.split(separator: "\n") {
            if line.contains("(id=") && !line.contains("InternalBattery") {
                if let id = line.split(separator: "(id=").last?.split(separator: ")").first {
                    ids.insert(String(id))
                }
            }
        }
        return ids
    }

    // 读取完整电量（XML）
    static func read() -> [SystemAccessory] {
        guard let xml = run(["-g", "accps", "-xml"]) else { return [] }
        return parse(xml)
    }

    private static func run(_ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do {
            try p.run()
        } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }

    static func parse(_ xml: String) -> [SystemAccessory] {
        // 输出含多个独立 plist 块，逐块解析
        let chunks = xml.components(separatedBy: "<?xml")
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        var result = [SystemAccessory]()
        for chunk in chunks {
            guard let data = ("<?xml" + chunk).data(using: .utf8),
                  let dict = try? PropertyListSerialization.propertyList(
                    from: data, options: [], format: nil) as? [String: Any] else { continue }

            let type = (dict["Type"] as? String) ?? ""
            guard type != "InternalBattery" else { continue }

            guard let name = dict["Name"] as? String,
                  let capacity = dict["Current Capacity"] as? Int,
                  let identifier = dict["Accessory Identifier"] as? String else { continue }

            let category = (dict["Accessory Category"] as? String) ?? ""
            let kind = DeviceKind.from(category: category, name: name)
            guard (0...100).contains(capacity) else { continue }

            result.append(SystemAccessory(
                name: name,
                kind: kind,
                identifier: identifier,
                level: capacity,
                charging: dict["Is Charging"] as? Bool,
                vendorID: dict["Vendor ID"] as? Int,
                productID: dict["Product ID"] as? Int))
        }
        return result
    }
}

// MARK: - 设备类别

enum DeviceKind: String, Codable, Sendable {
    case mouse, keyboard, headphone, gamepad

    var icon: String {
        switch self {
        case .mouse: return "magicmouse.fill"
        case .keyboard: return "keyboard.fill"
        case .headphone: return "headphones"
        case .gamepad: return "gamecontroller.fill"
        }
    }

    var snapshotKey: String { rawValue }

    static func from(category: String, name: String) -> DeviceKind {
        let c = category.lowercased()
        if c.contains("headphone") || c.contains("headset") || c.contains("audio") {
            return .headphone
        }
        if c.contains("gamepad") || c.contains("controller") { return .gamepad }
        if c.contains("keyboard") { return .keyboard }
        if c.contains("mouse") || c.contains("pointer") { return .mouse }

        // 兜底：按型号名推断
        let n = name.lowercased()
        if n.contains("headset") || n.contains("enco") || n.contains("airpod") || n.contains("耳机") {
            return .headphone
        }
        if n.contains("gamepad") || n.contains("controller") { return .gamepad }
        if n.contains("keyboard") || n.contains("k99") || n.contains("键盘") {
            return .keyboard
        }
        return .mouse
    }
}
