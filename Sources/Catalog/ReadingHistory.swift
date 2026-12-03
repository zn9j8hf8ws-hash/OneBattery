import Foundation

struct ReadingHistorySample: Codable, Sendable {
    let deviceID: String
    let level: Int
    let charging: Bool?
    let measuredAt: Date
}

private struct ReadingHistoryFile: Codable {
    let schema: Int
    let samples: [ReadingHistorySample]
}

enum ReadingHistoryPolicy {
    static let retention: TimeInterval = 7 * 24 * 60 * 60
    static let minimumInterval: TimeInterval = 10 * 60
    static let maximumSamplesPerDevice = 2_016

    static func shouldAppend(
        previous: ReadingHistorySample,
        level: Int,
        now: Date
    ) -> Bool {
        previous.level != level
            || now.timeIntervalSince(previous.measuredAt) >= minimumInterval
    }
}

enum ReadingHistoryStore {
    private static let lock = NSLock()

    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/OneBattery/history.json")
    }

    static func record(
        _ readings: [DeviceReading], now: Date = Date()
    ) -> [String: [Int]] {
        lock.lock()
        defer { lock.unlock() }

        var samples = load()
        for reading in readings {
            guard reading.state == .live, let level = reading.level else { continue }
            if let index = samples.lastIndex(where: { $0.deviceID == reading.id }) {
                guard ReadingHistoryPolicy.shouldAppend(
                    previous: samples[index], level: level, now: now) else {
                    continue
                }
            }
            samples.append(ReadingHistorySample(
                deviceID: reading.id,
                level: level,
                charging: reading.charging,
                measuredAt: reading.observedAt))
        }

        let cutoff = now.addingTimeInterval(-ReadingHistoryPolicy.retention)
        samples.removeAll { $0.measuredAt < cutoff }
        samples = limitPerDevice(samples)
        save(samples)

        var recent = [String: [Int]]()
        for sample in samples.sorted(by: { $0.measuredAt < $1.measuredAt }) {
            recent[sample.deviceID, default: []].append(sample.level)
        }
        return recent.mapValues { Array($0.suffix(24)) }
    }

    static func recentLevels(
        for deviceID: String, now: Date = Date()
    ) -> [Int] {
        lock.lock()
        defer { lock.unlock() }
        let cutoff = now.addingTimeInterval(-ReadingHistoryPolicy.retention)
        return load()
            .filter { $0.deviceID == deviceID && $0.measuredAt >= cutoff }
            .sorted { $0.measuredAt < $1.measuredAt }
            .suffix(24)
            .map(\.level)
    }

    static func clear() {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.removeItem(at: fileURL)
    }

    private static func limitPerDevice(
        _ samples: [ReadingHistorySample]
    ) -> [ReadingHistorySample] {
        var result = [ReadingHistorySample]()
        var grouped = Dictionary(grouping: samples, by: \.deviceID)
        for key in grouped.keys {
            grouped[key] = grouped[key, default: []]
                .sorted { $0.measuredAt < $1.measuredAt }
                .suffix(ReadingHistoryPolicy.maximumSamplesPerDevice)
        }
        for values in grouped.values {
            result.append(contentsOf: values)
        }
        return result
    }

    private static func load() -> [ReadingHistorySample] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(ReadingHistoryFile.self, from: data),
              file.schema == 1 else {
            return []
        }
        return file.samples
    }

    private static func save(_ samples: [ReadingHistorySample]) {
        let file = ReadingHistoryFile(schema: 1, samples: samples)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(file) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
