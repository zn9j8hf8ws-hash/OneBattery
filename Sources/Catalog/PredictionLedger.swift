import Foundation

/// 一条预测记录：进入某个电量区间时记下「从当前电量掉到目标电量要多久」，
/// 等设备真的跌到目标电量后结算误差；中途充电则标记作废。
struct PredictionRecord: Codable, Sendable {
    let id: String
    let deviceID: String
    let algorithmVersion: String
    let band: Int
    let fromLevel: Int
    let targetLevel: Int
    let predictedHours: Double
    let madeAt: Date
    var actualHours: Double?
    /// (actual - predicted) / predicted，正数表示实际比预测久（预测偏短）。
    var errorRatio: Double?
    var status: String
}

private struct PredictionLedgerFile: Codable {
    var schema: Int = 1
    var pending: [PredictionRecord] = []
    var scored: [PredictionRecord] = []
    var lastBand: [String: Int] = [:]
}

enum PredictionLedger {
    static let algorithmVersion = "bands-recency-v1"
    private static let lock = NSLock()
    private static let retention: TimeInterval = 180 * 24 * 60 * 60
    private static let maximumRecords = 600

    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Application Support/OneBattery/prediction-ledger.json")
    }

    static func record(
        readings: [DeviceReading],
        estimates: [String: BatteryEstimate],
        now: Date = Date()
    ) {
        lock.lock()
        defer { lock.unlock() }

        var file = load()
        for reading in readings where reading.state == .live {
            if reading.charging == true {
                for var rec in file.pending where rec.deviceID == reading.id {
                    rec.status = "censored"
                    file.scored.append(rec)
                }
                file.pending.removeAll { $0.deviceID == reading.id }
                file.lastBand.removeValue(forKey: reading.id)
                continue
            }
            guard let level = reading.level, reading.charging == false,
                  (1...100).contains(level) else { continue }

            var stillPending = [PredictionRecord]()
            for var rec in file.pending {
                if rec.deviceID == reading.id, level <= rec.targetLevel {
                    let actual = reading.observedAt.timeIntervalSince(rec.madeAt) / 3_600
                    rec.actualHours = actual
                    rec.errorRatio = rec.predictedHours > 0
                        ? (actual - rec.predictedHours) / rec.predictedHours
                        : nil
                    rec.status = "scored"
                    file.scored.append(rec)
                } else {
                    stillPending.append(rec)
                }
            }
            file.pending = stillPending

            let currentBand = BatteryEstimateEngine.band(forLevel: level)
            if let previousBand = file.lastBand[reading.id],
               currentBand < previousBand,
               let estimate = estimates[reading.id],
               let bandHours = estimate.bandHoursPerPercent {
                let target = max(0, level - BatteryEstimatePolicy.bandWidth)
                let predicted = BatteryEstimateEngine.hoursToDrop(
                    from: level, to: target, bandHoursPerPercent: bandHours)
                if predicted > 0 {
                    file.pending.append(PredictionRecord(
                        id: UUID().uuidString,
                        deviceID: reading.id,
                        algorithmVersion: algorithmVersion,
                        band: currentBand,
                        fromLevel: level,
                        targetLevel: target,
                        predictedHours: predicted,
                        madeAt: reading.observedAt,
                        actualHours: nil,
                        errorRatio: nil,
                        status: "pending"))
                }
            }
            file.lastBand[reading.id] = currentBand
        }

        let cutoff = now.addingTimeInterval(-retention)
        file.scored.removeAll { $0.madeAt < cutoff }
        if file.scored.count > maximumRecords {
            file.scored = Array(
                file.scored.sorted { $0.madeAt < $1.madeAt }.suffix(maximumRecords))
        }
        save(file)
    }

    struct BandSummary: Sendable {
        let band: Int
        let scoredCount: Int
        let meanErrorPercent: Double?
        let pendingCount: Int
    }

    static func summary() -> [BandSummary] {
        lock.lock()
        defer { lock.unlock() }
        let file = load()
        var result = [BandSummary]()
        for band in 0..<BatteryEstimatePolicy.bandCount {
            let scored = file.scored.filter {
                $0.band == band && $0.status == "scored" && $0.errorRatio != nil
            }
            let pending = file.pending.filter { $0.band == band }.count
            guard !scored.isEmpty || pending > 0 else { continue }
            let mean = scored.isEmpty ? nil
                : scored.compactMap { $0.errorRatio }.reduce(0, +)
                    / Double(scored.count) * 100
            result.append(BandSummary(
                band: band,
                scoredCount: scored.count,
                meanErrorPercent: mean,
                pendingCount: pending))
        }
        return result
    }

    private static func load() -> PredictionLedgerFile {
        guard let data = try? Data(contentsOf: fileURL) else {
            return PredictionLedgerFile()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(PredictionLedgerFile.self, from: data),
              file.schema == 1 else {
            return PredictionLedgerFile()
        }
        return file
    }

    private static func save(_ file: PredictionLedgerFile) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(file) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}