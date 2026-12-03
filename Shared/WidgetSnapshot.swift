import Foundation
import os
import Darwin

// 主 App 与 Widget 共享的快照模型（Codable）。
// 主 App 采集后编码为 JSON，Widget 只读解码渲染。

struct WidgetDevice: Codable {
    let id: String
    let name: String
    let kind: String       // mouse / keyboard / headphone
    let transport: String
    let level: Int?
    let charging: Bool?
    let state: String
    let observedAt: Date

    init(id: String, name: String, kind: String, transport: String, level: Int?,
         charging: Bool?, state: String, observedAt: Date) {
        self.id = id
        self.name = name
        self.kind = kind
        self.transport = transport
        self.level = level
        self.charging = charging
        self.state = state
        self.observedAt = observedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, transport, level, charging, state, observedAt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        kind = try values.decode(String.self, forKey: .kind)
        transport = try values.decodeIfPresent(String.self, forKey: .transport) ?? ""
        level = try values.decodeIfPresent(Int.self, forKey: .level)
        charging = try values.decodeIfPresent(Bool.self, forKey: .charging)
        id = try values.decodeIfPresent(String.self, forKey: .id)
            ?? "\(kind)-\(name.lowercased())"
        state = try values.decodeIfPresent(String.self, forKey: .state) ?? "stale"
        observedAt = try values.decodeIfPresent(Date.self, forKey: .observedAt) ?? .distantPast
    }
}

struct WidgetSnapshot: Codable {
    let updatedAt: Date
    let devices: [WidgetDevice]
}

enum WidgetSnapshotIO {
    static let appGroup = "group.com.liu.onebattery"
    private static let logger = Logger(
        subsystem: "com.liu.onebattery", category: "widget-snapshot")

    static var directoryURL: URL {
        candidateDirectories[0]
    }

    private static var candidateDirectories: [URL] {
        var urls = [applicationSupportURL]
#if DEBUG || LOCAL_BUILD
        urls.append(fileManagerApplicationSupportURL)
#else
        if let group = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroup) {
            urls.append(group.appendingPathComponent("OneBattery", isDirectory: true))
        }
#endif
        var seen = Set<String>()
        return urls.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private static var applicationSupportURL: URL {
        return realUserHomeURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("OneBattery", isDirectory: true)
    }

    private static var realUserHomeURL: URL {
        if let entry = getpwuid(getuid()),
           let home = String(validatingCString: entry.pointee.pw_dir) {
            return URL(fileURLWithPath: home)
        }
        return URL(fileURLWithPath: "/Users")
            .appendingPathComponent(NSUserName(), isDirectory: true)
    }

    private static var fileManagerApplicationSupportURL: URL {
        FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OneBattery", isDirectory: true)
    }

    static var fileURL: URL {
        directoryURL.appendingPathComponent("widget-snapshot.json")
    }

    static func write(_ snapshot: WidgetSnapshot) {
        guard let data = encode(snapshot) else { return }
        for directory in candidateDirectories {
            do {
                try FileManager.default.createDirectory(
                    at: directory, withIntermediateDirectories: true)
                try data.write(
                    to: directory.appendingPathComponent("widget-snapshot.json"),
                    options: .atomic)
            } catch {
                logger.error(
                    "Failed to write widget snapshot to \(directory.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    static func load() -> WidgetSnapshot? {
        let urls = candidateDirectories.map {
            $0.appendingPathComponent("widget-snapshot.json")
        }
        for url in urls {
            guard let data = try? Data(contentsOf: url) else { continue }
            guard let snapshot = decode(data) else {
                logger.error(
                    "Widget snapshot decode failed at \(url.path, privacy: .public)")
                continue
            }
            logger.info(
                "Loaded \(snapshot.devices.count, privacy: .public) widget devices from \(url.path, privacy: .public)")
            return snapshot
        }
        logger.error(
            "Widget snapshot not found; tried \(urls.map(\.path).joined(separator: ", "), privacy: .public)")
        return nil
    }

    static func encode(_ snapshot: WidgetSnapshot) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(snapshot)
    }

    static func decode(_ data: Data) -> WidgetSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }
}
