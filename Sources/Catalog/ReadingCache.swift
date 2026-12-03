import Foundation

private struct ReadingCacheFile: Codable {
    let schema: Int
    let savedAt: Date
    let readings: [DeviceReading]
}

enum ReadingCacheStore {
    private static let maxAge: TimeInterval = 7 * 24 * 60 * 60

    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/OneBattery/readings-cache.json")
    }

    static func load(now: Date = Date()) -> [DeviceReading] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(ReadingCacheFile.self, from: data),
              file.schema == 1,
              file.readings.count <= 64 else {
            return []
        }
        return file.readings.compactMap { reading in
            let age = now.timeIntervalSince(reading.observedAt)
            guard age >= 0, age <= maxAge else { return nil }
            var stale = reading
            stale.state = .stale
            if !reading.detail.contains("本机缓存") {
                stale.detail = "\(reading.detail)；本机缓存"
            }
            return stale
        }
    }

    static func save(_ readings: [DeviceReading], now: Date = Date()) {
        let file = ReadingCacheFile(
            schema: 1,
            savedAt: now,
            readings: Array(readings.prefix(64)))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(file) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
