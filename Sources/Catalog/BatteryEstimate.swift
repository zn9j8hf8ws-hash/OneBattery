import Foundation

enum BatteryEstimateConfidence: String, Codable, Sendable {
    case low
    case medium
    case high

    var label: String {
        switch self {
        case .low: return "低置信度"
        case .medium: return "中等置信度"
        case .high: return "高置信度"
        }
    }
}

struct BatteryEstimate: Codable, Sendable {
    let remainingHours: Double
    let ratePerHour: Double
    let sessionCount: Int
    let coveredHours: Double
    let confidence: BatteryEstimateConfidence

    var remainingText: String {
        if remainingHours < 1 {
            return "不足 1 小时"
        }
        if remainingHours < 48 {
            return String(format: "约 %.1f 小时", remainingHours)
        }
        return String(format: "约 %.1f 天", remainingHours / 24)
    }
}

struct DischargeSession: Codable, Sendable {
    let deviceID: String
    let startLevel: Int
    let endLevel: Int
    let startedAt: Date
    let endedAt: Date

    var consumed: Int { max(0, startLevel - endLevel) }
    var durationHours: Double { endedAt.timeIntervalSince(startedAt) / 3_600 }
    var ratePerHour: Double {
        guard durationHours > 0 else { return 0 }
        return Double(consumed) / durationHours
    }
}

struct ActiveDischargeSession: Codable, Sendable {
    let deviceID: String
    let startLevel: Int
    let startedAt: Date
    var lastLevel: Int
    var lastUpdatedAt: Date

    var asCompleted: DischargeSession {
        DischargeSession(
            deviceID: deviceID,
            startLevel: startLevel,
            endLevel: lastLevel,
            startedAt: startedAt,
            endedAt: lastUpdatedAt)
    }
}

enum BatterySessionPolicy {
    static let minimumConsumed = 10
    static let minimumDuration: TimeInterval = 60 * 60
    static let restartRise = 3

    static func isComplete(_ session: DischargeSession) -> Bool {
        session.consumed >= minimumConsumed
            && session.endedAt.timeIntervalSince(session.startedAt) >= minimumDuration
    }
}

enum BatteryEstimateEngine {
    static func estimate(
        currentLevel: Int,
        charging: Bool?,
        sessions: [DischargeSession]
    ) -> BatteryEstimate? {
        guard charging != true else { return nil }
        guard currentLevel > 0 else {
            return BatteryEstimate(
                remainingHours: 0,
                ratePerHour: 0,
                sessionCount: sessions.count,
                coveredHours: sessions.reduce(0) { $0 + $1.durationHours },
                confidence: confidence(for: sessions))
        }
        let valid = sessions.filter {
            BatterySessionPolicy.isComplete($0) && $0.ratePerHour > 0
        }
        guard !valid.isEmpty else { return nil }

        let weighted = valid.map { session in
            (
                rate: session.ratePerHour,
                weight: Double(session.consumed)
                    * sqrt(max(1, session.durationHours))
            )
        }.sorted { $0.rate < $1.rate }
        let totalWeight = weighted.reduce(0) { $0 + $1.weight }
        var cumulative = 0.0
        var selectedRate = weighted.last?.rate ?? 0
        for item in weighted {
            cumulative += item.weight
            if cumulative >= totalWeight / 2 {
                selectedRate = item.rate
                break
            }
        }
        guard selectedRate > 0 else { return nil }
        return BatteryEstimate(
            remainingHours: Double(currentLevel) / selectedRate,
            ratePerHour: selectedRate,
            sessionCount: valid.count,
            coveredHours: valid.reduce(0) { $0 + $1.durationHours },
            confidence: confidence(for: valid))
    }

    private static func confidence(
        for sessions: [DischargeSession]
    ) -> BatteryEstimateConfidence {
        let hours = sessions.reduce(0) { $0 + $1.durationHours }
        if sessions.count >= 5 && hours >= 200 { return .high }
        if sessions.count >= 3 && hours >= 50 { return .medium }
        return .low
    }
}

private struct DischargeSessionFile: Codable {
    let schema: Int
    let active: [ActiveDischargeSession]
    let completed: [DischargeSession]
}

enum BatterySessionStore {
    private static let lock = NSLock()
    private static let retention: TimeInterval = 180 * 24 * 60 * 60
    private static let maximumSessionsPerDevice = 200

    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Application Support/OneBattery/discharge-sessions.json")
    }

    static func record(
        _ readings: [DeviceReading], now: Date = Date()
    ) -> [String: BatteryEstimate] {
        lock.lock()
        defer { lock.unlock() }

        let file = load()
        var active = Dictionary(
            uniqueKeysWithValues: file.active.map { ($0.deviceID, $0) })
        var completed = file.completed

        for reading in readings {
            guard let level = reading.level, reading.state == .live else { continue }
            if reading.charging == true {
                if let session = active.removeValue(forKey: reading.id) {
                    let done = session.asCompleted
                    if BatterySessionPolicy.isComplete(done) {
                        completed.append(done)
                    }
                }
                continue
            }
            guard reading.charging == false, (1...100).contains(level) else { continue }

            if var session = active[reading.id] {
                if level > session.lastLevel + BatterySessionPolicy.restartRise {
                    let done = session.asCompleted
                    if BatterySessionPolicy.isComplete(done) {
                        completed.append(done)
                    }
                    active[reading.id] = ActiveDischargeSession(
                        deviceID: reading.id,
                        startLevel: level,
                        startedAt: reading.observedAt,
                        lastLevel: level,
                        lastUpdatedAt: reading.observedAt)
                } else {
                    session.lastLevel = min(session.lastLevel, level)
                    session.lastUpdatedAt = max(session.lastUpdatedAt, reading.observedAt)
                    active[reading.id] = session
                }
            } else {
                active[reading.id] = ActiveDischargeSession(
                    deviceID: reading.id,
                    startLevel: level,
                    startedAt: reading.observedAt,
                    lastLevel: level,
                    lastUpdatedAt: reading.observedAt)
            }
        }

        let cutoff = now.addingTimeInterval(-retention)
        completed.removeAll { $0.endedAt < cutoff }
        completed = limitPerDevice(completed)
        save(DischargeSessionFile(
            schema: 1,
            active: Array(active.values),
            completed: completed))

        var estimates = [String: BatteryEstimate]()
        for reading in readings {
            guard let level = reading.level else { continue }
            var sessions = completed.filter { $0.deviceID == reading.id }
            if let session = active[reading.id] {
                sessions.append(session.asCompleted)
            }
            if let estimate = BatteryEstimateEngine.estimate(
                currentLevel: level,
                charging: reading.charging,
                sessions: sessions) {
                estimates[reading.id] = estimate
            }
        }
        return estimates
    }

    static func clear() {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.removeItem(at: fileURL)
    }

    private static func limitPerDevice(
        _ sessions: [DischargeSession]
    ) -> [DischargeSession] {
        var grouped = Dictionary(grouping: sessions, by: \.deviceID)
        for key in grouped.keys {
            grouped[key] = Array(
                grouped[key, default: []]
                    .sorted { $0.endedAt < $1.endedAt }
                    .suffix(maximumSessionsPerDevice))
        }
        return grouped.values.flatMap { $0 }
    }

    private static func load() -> DischargeSessionFile {
        guard let data = try? Data(contentsOf: fileURL) else {
            return DischargeSessionFile(schema: 1, active: [], completed: [])
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(DischargeSessionFile.self, from: data),
              file.schema == 1 else {
            return DischargeSessionFile(schema: 1, active: [], completed: [])
        }
        return file
    }

    private static func save(_ file: DischargeSessionFile) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(file) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
