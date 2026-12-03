import Foundation

// MARK: - 验证等级

enum VerificationLevel: String, Codable, Sendable {
    case A, B, C, D, E

    var rank: Int {
        switch self {
        case .A: return 4
        case .B: return 3
        case .C: return 2
        case .D: return 1
        case .E: return 0
        }
    }

    var label: String {
        switch self {
        case .A: return "A 历史实机验证"
        case .B: return "B 上游有实机证据"
        case .C: return "C 协议已接入，待实测"
        case .D: return "D 已发现设备，无电量"
        case .E: return "E 当前不支持"
        }
    }
}

// MARK: - 结构化匹配条件（native profiles）

struct MatchRule: Codable {
    let vendorId: String
    let productId: String
    let usagePage: String?
    let usage: String?
    let inputBytes: Int?
    let outputBytes: Int?
    let interface: Int?
    let collection: Int?

    var vendorID: Int { Int(vendorId, radix: 16) ?? 0 }
    var productID: Int { Int(productId, radix: 16) ?? 0 }
    var usagePageValue: Int? { usagePage.flatMap { Int($0, radix: 16) } }
    var usageValue: Int? { usage.flatMap { Int($0, radix: 16) } }
}

// MARK: - 数据库条目

struct NativeProfile: Codable {
    let id: String
    let provider: String
    let name: String
    let kind: String
    let verificationLevel: VerificationLevel
    let compatible: Bool
    let match: MatchRule
    let transport: String?
    let capabilities: [String]?
}

struct ReaderEntry: Codable {
    let provider: String
    let name: String
    let kinds: [String]
    let verificationLevel: VerificationLevel
    let source: String
    let matchScope: String?
    let reference: String?
    let precision: String?
    let refreshScope: String?

    var scopeIDs: Set<String> {
        let text = (matchScope ?? "") + " " + (reference ?? "")
        let pairs = Self.idPattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var result = Set<String>()
        for m in pairs {
            if let r = Range(m.range, in: text) {
                result.insert(text[r].replacingOccurrences(of: ":", with: "").lowercased())
            }
        }
        return result
    }

    private static let idPattern = try! NSRegularExpression(
        pattern: "[0-9A-Fa-f]{4}:[0-9A-Fa-f]{4}")
}

struct UnsupportedEntry: Codable {
    let name: String
    let reason: String?
    let match: MatchRule?
}

// MARK: - 目录

struct DeviceCatalog {
    let schemaVersion: Int
    let nativeProfiles: [NativeProfile]
    let readers: [ReaderEntry]
    let unsupported: [UnsupportedEntry]
    let upstreamCommit: String?
    let upstreamLicense: String?

    static func load() -> DeviceCatalog? {
        guard let url = Bundle.main.url(forResource: "compatibility", withExtension: "json")
                ?? bundledFallbackURL(),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return parse(json)
    }

    // 命令行（--once）运行时 Bundle.main 不是标准 .app 资源路径，提供工作区兜底
    private static func bundledFallbackURL() -> URL? {
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/compatibility.json")
    }

    private static func parse(_ json: [String: Any]) -> DeviceCatalog? {
        let decoder = JSONDecoder()
        guard let nativeData = try? JSONSerialization.data(withJSONObject: json["nativeProfiles"] ?? []),
              let readerData = try? JSONSerialization.data(withJSONObject: json["readers"] ?? []),
              let unsupportedData = try? JSONSerialization.data(withJSONObject: json["observedUnsupported"] ?? []),
              let nativeProfiles = try? decoder.decode([NativeProfile].self, from: nativeData),
              let readers = try? decoder.decode([ReaderEntry].self, from: readerData),
              let unsupported = try? decoder.decode([UnsupportedEntry].self, from: unsupportedData) else {
            return nil
        }
        let upstream = json["upstream"] as? [String: Any]
        return DeviceCatalog(
            schemaVersion: json["schema"] as? Int ?? 0,
            nativeProfiles: nativeProfiles,
            readers: readers,
            unsupported: unsupported,
            upstreamCommit: upstream?["commit"] as? String,
            upstreamLicense: upstream?["license"] as? String)
    }

    // MARK: 匹配

    struct Match {
        let native: NativeProfile?
        let readers: [ReaderEntry]
    }

    /// 依据 HID 设备属性查找候选；native 精确匹配优先，reader 按 VID:PID 命中
    func match(vendorID: Int, productID: Int, usagePage: UInt32?, usage: UInt32?,
               inputBytes: Int?, outputBytes: Int?) -> Match {
        let key = String(format: "%04x%04x", vendorID, productID)

        var native: NativeProfile?
        for p in nativeProfiles where p.match.vendorID == vendorID
            && p.match.productID == productID {
            if let up = p.match.usagePageValue, up != usagePage.map(Int.init) { continue }
            if let u = p.match.usageValue, u != usage.map(Int.init) { continue }
            if let out = p.match.outputBytes, out != outputBytes { continue }
            native = p
            break
        }

        var matchedReaders = readers.filter { $0.scopeIDs.contains(key) }
        if let usagePage, let usage {
            let pageHex = String(format: "%04x", usagePage)
            let usageHex = String(format: "%04x", usage)
            let precise = matchedReaders.filter {
                ($0.matchScope ?? "").localizedCaseInsensitiveContains(pageHex)
                    && ($0.matchScope ?? "").localizedCaseInsensitiveContains(usageHex)
            }
            if !precise.isEmpty { matchedReaders = precise }
        }

        return Match(native: native, readers: matchedReaders)
    }
}
