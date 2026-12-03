import Foundation
import IOKit.hid
import CryptoKit

// 诊断导出：枚举全部 HID 设备（含未识别）+ 系统蓝牙配件快照，
// 落成本地文件，方便后续给新设备写读取协议。
enum DiagnosticExporter {
    static func export() -> URL? {
        var report = [String: Any]()
        report["generatedAt"] = ISO8601DateFormatter().string(from: Date())
        report["appVersion"] = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        report["hidDevices"] = allHIDDevices()
        report["accessories"] = accessoriesSnapshot()

        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/OneBattery/diagnostics")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let url = dir.appendingPathComponent("diagnostic-\(stamp.string(from: Date())).json")

        guard JSONSerialization.isValidJSONObject(report),
              let data = try? JSONSerialization.data(
                withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    private static func allHIDDevices() -> [[String: Any]] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(0))
        IOHIDManagerSetDeviceMatching(manager, nil)
        guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {
            return []
        }

        return set.map { d in
            func s(_ key: String) -> Any? {
                guard let v = IOHIDDeviceGetProperty(d, key as CFString) else { return nil }
                return v
            }
            var out = [String: Any]()
            out["product"] = s(kIOHIDProductKey) ?? "?"
            out["vendorID"] = s(kIOHIDVendorIDKey) ?? 0
            out["productID"] = s(kIOHIDProductIDKey) ?? 0
            out["transport"] = s(kIOHIDTransportKey) ?? "?"
            out["usagePage"] = s(kIOHIDPrimaryUsagePageKey) ?? 0
            out["usage"] = s(kIOHIDPrimaryUsageKey) ?? 0
            out["maxInput"] = s(kIOHIDMaxInputReportSizeKey) ?? 0
            out["maxOutput"] = s(kIOHIDMaxOutputReportSizeKey) ?? 0
            out["manufacturer"] = s(kIOHIDManufacturerKey) ?? "?"
            out["interfaceNumber"] = s("InterfaceNumber") ?? NSNull()
            out["locationID"] = s(kIOHIDLocationIDKey) ?? NSNull()
            out["physicalParentID"] = HIDDiscovery.physicalParentID(d) ?? NSNull()
            return out
        }
    }

    private static func accessoriesSnapshot() -> [[String: Any]] {
        PmsetAccessoryReader.read().map {
            [
                "name": $0.name,
                "kind": $0.kind.rawValue,
                "identifier": redacted($0.identifier),
                "level": $0.level,
                "charging": $0.charging ?? NSNull(),
                "vendorID": $0.vendorID ?? 0,
                "productID": $0.productID ?? 0,
            ]
        }
    }

    static func redacted(_ value: String) -> String {
        let digest = SHA256.hash(data: Data(value.utf8))
        let prefix = digest.prefix(6).map { String(format: "%02x", $0) }.joined()
        return "redacted-\(prefix)"
    }
}
