import Foundation

/// 历史回放测试：只用某个时刻之前已经结束的会话做预测，再和之后真实发生的时间比较。
/// 不允许使用未来数据。
enum BatteryBacktest {
    struct Checkpoint {
        let at: Date
        let level: Int
        let target: Int
        let actualHours: Double
    }

    struct ErrorSets: Sendable {
        let legacy: [Double]
        let banded: [Double]
    }

    struct Evaluation: Sendable {
        let algorithm: String
        let samples: Int
        let meanAbsolutePercentError: Double?
        let meanSignedPercentError: Double?
    }

    /// 在轨迹里找「跌进更低区间」的时刻，预测掉一个区间（20%）的耗时，再和实际耗时对照。
    static func checkpoints(for session: DischargeSession) -> [Checkpoint] {
        guard let points = session.points, points.count >= 2 else { return [] }
        let sorted = points
            .filter { (0...100).contains($0.level) }
            .sorted { $0.at < $1.at }
        guard sorted.count >= 2 else { return [] }
        var result = [Checkpoint]()
        var previousBand: Int?
        for (index, point) in sorted.enumerated() {
            let band = BatteryEstimateEngine.band(forLevel: point.level)
            if let previousBand, band < previousBand {
                let target = max(0, point.level - BatteryEstimatePolicy.bandWidth)
                if let hit = sorted[(index + 1)...].first(where: { $0.level <= target }) {
                    let actual = hit.at.timeIntervalSince(point.at) / 3_600
                    if actual > 0 {
                        result.append(Checkpoint(
                            at: point.at,
                            level: point.level,
                            target: target,
                            actualHours: actual))
                    }
                }
            }
            previousBand = band
        }
        return result
    }

    /// 误差百分比：(实际 - 预测) / 预测 × 100，正数表示预测偏短。
    static func errors(
        sessions: [DischargeSession], now: Date = Date()
    ) -> ErrorSets {
        let ordered = sessions.sorted { $0.startedAt < $1.startedAt }
        var legacy = [Double]()
        var banded = [Double]()
        for (index, session) in ordered.enumerated() {
            for cp in checkpoints(for: session) {
                let training = ordered.enumerated()
                    .filter { $0.offset != index && $0.element.endedAt <= cp.at }
                    .map { $0.element }
                guard !training.isEmpty else { continue }
                if let predicted = legacyHours(
                    from: cp.level, to: cp.target,
                    sessions: training, now: cp.at) {
                    legacy.append((cp.actualHours - predicted) / predicted * 100)
                }
                if let estimate = BatteryEstimateEngine.estimate(
                    currentLevel: cp.level,
                    charging: false,
                    sessions: training,
                    now: cp.at),
                   let bandHours = estimate.bandHoursPerPercent {
                    let predicted = BatteryEstimateEngine.hoursToDrop(
                        from: cp.level, to: cp.target,
                        bandHoursPerPercent: bandHours)
                    if predicted > 0 {
                        banded.append((cp.actualHours - predicted) / predicted * 100)
                    }
                }
            }
        }
        return ErrorSets(legacy: legacy, banded: banded)
    }

    static func evaluate(
        sessions: [DischargeSession], now: Date = Date()
    ) -> [Evaluation] {
        let sets = errors(sessions: sessions, now: now)
        func summarize(_ name: String, _ values: [Double]) -> Evaluation {
            guard !values.isEmpty else {
                return Evaluation(
                    algorithm: name,
                    samples: 0,
                    meanAbsolutePercentError: nil,
                    meanSignedPercentError: nil)
            }
            let absMean = values.map { abs($0) }.reduce(0, +) / Double(values.count)
            let signed = values.reduce(0, +) / Double(values.count)
            return Evaluation(
                algorithm: name,
                samples: values.count,
                meanAbsolutePercentError: absMean,
                meanSignedPercentError: signed)
        }
        return [
            summarize("旧算法（整体均速）", sets.legacy),
            summarize("新算法（分段+近期权重+收缩）", sets.banded),
        ]
    }

    /// 改造前的算法：只按整轮放电的加权中位数算均速，不分段、不加近期权重。
    static func legacyHours(
        from level: Int, to target: Int,
        sessions: [DischargeSession], now: Date
    ) -> Double? {
        let valid = sessions.filter {
            BatterySessionPolicy.isComplete($0) && $0.ratePerHour > 0
        }
        let weighted = valid.map { session in
            (
                value: session.ratePerHour,
                weight: Double(session.consumed) * sqrt(max(1, session.durationHours))
            )
        }.sorted { $0.value < $1.value }
        let total = weighted.reduce(0.0) { $0 + $1.weight }
        guard total > 0 else { return nil }
        var cumulative = 0.0
        var rate = weighted.last?.value ?? 0
        for item in weighted {
            cumulative += item.weight
            if cumulative >= total / 2 {
                rate = item.value
                break
            }
        }
        guard rate > 0, target < level else { return nil }
        return Double(level - target) / rate
    }
}