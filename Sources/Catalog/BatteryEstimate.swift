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
    /// 每个 20% 电量区间「每降 1% 预计耗时（小时）」，下标 0...4 对应 0-20 ... 80-100。
    /// 仅内部使用，不显示。
    let bandHoursPerPercent: [Double]?
    /// 历史波动给出的参考范围，仅内部使用，不显示。
    let optimisticHours: Double?
    let pessimisticHours: Double?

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

struct DischargePoint: Codable, Sendable {
    let level: Int
    let at: Date
}

struct DischargeSession: Codable, Sendable {
    let deviceID: String
    let startLevel: Int
    let endLevel: Int
    let startedAt: Date
    let endedAt: Date
    /// 放电过程中的电量轨迹点。旧版本记录没有这个字段，读到 nil。
    var points: [DischargePoint]? = nil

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
    var points: [DischargePoint]? = nil

    var asCompleted: DischargeSession {
        let trajectory: [DischargePoint]
        if let points, points.count >= 2 {
            trajectory = points
        } else {
            trajectory = [
                DischargePoint(level: startLevel, at: startedAt),
                DischargePoint(level: lastLevel, at: lastUpdatedAt),
            ]
        }
        return DischargeSession(
            deviceID: deviceID,
            startLevel: startLevel,
            endLevel: lastLevel,
            startedAt: startedAt,
            endedAt: lastUpdatedAt,
            points: trajectory)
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

enum BatteryEstimatePolicy {
    static let bandCount = 5
    static let bandWidth = 20
    /// 收缩估计的先验强度，相当于一个完整区间的百分点数。
    static let priorStrength = 20.0
    /// 近期权重半衰期（天）。
    static let recencyHalfLifeDays = 90.0
    /// 单次间隔内掉电超过这个百分点数且用时不足下面这个窗口，视为异常段。
    static let anomalyDropPercent = 10
    static let anomalyWindowHours = 1.0
}

enum BatteryEstimateEngine {
    struct BandSample {
        var hours: Double = 0
        var percent: Double = 0
    }

    struct Transition {
        let from: Int
        let to: Int
        let fromAt: Date
        let toAt: Date
    }

    /// 电量所在的 20% 区间：0-19→0，20-39→1，40-59→2，60-79→3，80-100→4。
    static func band(forLevel level: Int) -> Int {
        min(BatteryEstimatePolicy.bandCount - 1,
            max(0, level / BatteryEstimatePolicy.bandWidth))
    }

    /// 从轨迹中取出可信的下降段：忽略上涨、重复时间戳、越界电量和异常骤降。
    static func transitions(for session: DischargeSession) -> [Transition] {
        guard let points = session.points, points.count >= 2 else { return [] }
        let sorted = points
            .filter { (0...100).contains($0.level) }
            .sorted { $0.at < $1.at }
        guard sorted.count >= 2 else { return [] }
        var result = [Transition]()
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            let hours = b.at.timeIntervalSince(a.at) / 3_600
            guard hours > 0, b.level < a.level else { continue }
            let drop = a.level - b.level
            if drop > BatteryEstimatePolicy.anomalyDropPercent,
               hours < BatteryEstimatePolicy.anomalyWindowHours {
                continue
            }
            result.append(Transition(from: a.level, to: b.level, fromAt: a.at, toAt: b.at))
        }
        return result
    }

    /// 把一轮放电的轨迹按区间拆开：每降 1% 归入所在区间，耗时按月步均摊。
    static func bandContributions(for session: DischargeSession) -> [BandSample] {
        var samples = Array(
            repeating: BandSample(), count: BatteryEstimatePolicy.bandCount)
        for t in transitions(for: session) {
            let drop = t.from - t.to
            let hours = t.toAt.timeIntervalSince(t.fromAt) / 3_600
            guard drop > 0, hours > 0 else { continue }
            let perStep = hours / Double(drop)
            for k in stride(from: t.from, to: t.to, by: -1) {
                let index = band(forLevel: k - 1)
                samples[index].hours += perStep
                samples[index].percent += 1
            }
        }
        return samples
    }

    static func recencyWeight(endedAt: Date, now: Date) -> Double {
        let days = max(0, now.timeIntervalSince(endedAt)) / 86_400
        return pow(0.5, days / BatteryEstimatePolicy.recencyHalfLifeDays)
    }

    static func weightedMedian(_ items: [(value: Double, weight: Double)]) -> Double? {
        let sorted = items.filter { $0.weight > 0 }.sorted { $0.value < $1.value }
        let total = sorted.reduce(0.0) { $0 + $1.weight }
        guard total > 0 else { return nil }
        var cumulative = 0.0
        for item in sorted {
            cumulative += item.weight
            if cumulative >= total / 2 { return item.value }
        }
        return sorted.last?.value
    }

    static func weightedQuantile(
        _ items: [(value: Double, weight: Double)], q: Double
    ) -> Double? {
        let sorted = items.filter { $0.weight > 0 }.sorted { $0.value < $1.value }
        let total = sorted.reduce(0.0) { $0 + $1.weight }
        guard total > 0 else { return nil }
        let target = total * q
        var cumulative = 0.0
        for item in sorted {
            cumulative += item.weight
            if cumulative >= target { return item.value }
        }
        return sorted.last?.value
    }

    /// 收缩估计：区间自己样本少时向整体均速靠，样本越足越信自己。
    static func shrunkRate(own: Double, effectiveWeight: Double, prior: Double) -> Double {
        let strength = BatteryEstimatePolicy.priorStrength
        guard strength > 0 else { return own }
        guard effectiveWeight > 0 else { return prior }
        return (effectiveWeight * own + strength * prior) / (effectiveWeight + strength)
    }

    static func hoursToDrop(
        from level: Int, to target: Int, bandHoursPerPercent: [Double]
    ) -> Double {
        guard target < level,
              bandHoursPerPercent.count == BatteryEstimatePolicy.bandCount else { return 0 }
        var hours = 0.0
        for k in stride(from: min(100, level), to: max(0, target), by: -1) {
            hours += bandHoursPerPercent[band(forLevel: k - 1)]
        }
        return hours
    }

    static func estimate(
        currentLevel: Int,
        charging: Bool?,
        sessions: [DischargeSession],
        now: Date = Date()
    ) -> BatteryEstimate? {
        guard charging != true else { return nil }
        let valid = sessions.filter {
            BatterySessionPolicy.isComplete($0) && $0.ratePerHour > 0
        }
        let totalHours = valid.reduce(0) { $0 + $1.durationHours }
        guard currentLevel > 0 else {
            return BatteryEstimate(
                remainingHours: 0,
                ratePerHour: 0,
                sessionCount: valid.count,
                coveredHours: totalHours,
                confidence: confidence(for: valid),
                bandHoursPerPercent: nil,
                optimisticHours: nil,
                pessimisticHours: nil)
        }
        guard !valid.isEmpty else { return nil }

        let weighted = valid.map { session in
            (
                value: session.ratePerHour,
                weight: Double(session.consumed)
                    * sqrt(max(1, session.durationHours))
                    * recencyWeight(endedAt: session.endedAt, now: now)
            )
        }
        guard let overallRate = weightedMedian(weighted), overallRate > 0 else { return nil }
        let globalHoursPerPercent = 1.0 / overallRate

        var bandItems = Array(
            repeating: [(value: Double, weight: Double)](),
            count: BatteryEstimatePolicy.bandCount)
        var bandEffective = [Double](
            repeating: 0, count: BatteryEstimatePolicy.bandCount)
        for session in valid {
            let recency = recencyWeight(endedAt: session.endedAt, now: now)
            let contributions = bandContributions(for: session)
            for i in 0..<BatteryEstimatePolicy.bandCount {
                let percent = contributions[i].percent
                guard percent > 0, contributions[i].hours > 0 else { continue }
                bandItems[i].append((
                    value: contributions[i].hours / percent,
                    weight: percent * sqrt(max(1, session.durationHours)) * recency))
                bandEffective[i] += percent * recency
            }
        }
        var bandHours = [Double](
            repeating: globalHoursPerPercent,
            count: BatteryEstimatePolicy.bandCount)
        for i in 0..<BatteryEstimatePolicy.bandCount {
            if let own = weightedMedian(bandItems[i]) {
                bandHours[i] = shrunkRate(
                    own: own,
                    effectiveWeight: bandEffective[i],
                    prior: globalHoursPerPercent)
            }
        }
        let remaining = hoursToDrop(
            from: currentLevel, to: 0, bandHoursPerPercent: bandHours)
        guard remaining > 0 else { return nil }

        var optimistic: Double?
        var pessimistic: Double?
        if valid.count >= 2 {
            let items = valid.map { session in
                (
                    value: session.ratePerHour,
                    weight: Double(session.consumed)
                        * sqrt(max(1, session.durationHours))
                        * recencyWeight(endedAt: session.endedAt, now: now)
                )
            }
            if let slow = weightedQuantile(items, q: 0.25), slow > 0,
               let fast = weightedQuantile(items, q: 0.75), fast > 0 {
                optimistic = Double(currentLevel) / slow
                pessimistic = Double(currentLevel) / fast
            }
        }

        return BatteryEstimate(
            remainingHours: remaining,
            ratePerHour: Double(currentLevel) / remaining,
            sessionCount: valid.count,
            coveredHours: totalHours,
            confidence: confidence(for: valid),
            bandHoursPerPercent: bandHours,
            optimisticHours: optimistic,
            pessimisticHours: pessimistic)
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
                        lastUpdatedAt: reading.observedAt,
                        points: [DischargePoint(level: level, at: reading.observedAt)])
                } else {
                    var points = session.points ?? [
                        DischargePoint(level: session.startLevel, at: session.startedAt),
                        DischargePoint(level: session.lastLevel, at: session.lastUpdatedAt),
                    ]
                    if level < session.lastLevel {
                        points.append(DischargePoint(level: level, at: reading.observedAt))
                    }
                    session.points = points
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
                    lastUpdatedAt: reading.observedAt,
                    points: [DischargePoint(level: level, at: reading.observedAt)])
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
                sessions: sessions,
                now: now) {
                estimates[reading.id] = estimate
            }
        }
        PredictionLedger.record(readings: readings, estimates: estimates, now: now)
        return estimates
    }

    static func savedSessions() -> [DischargeSession] {
        lock.lock()
        defer { lock.unlock() }
        return load().completed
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