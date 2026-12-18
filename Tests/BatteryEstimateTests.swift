import XCTest
@testable import OneBattery

final class BatteryEstimateTests: XCTestCase {
    func testWeightedMedianForExampleSessions() throws {
        let now = Date()
        func session(_ start: Int, _ end: Int, _ hours: Double) -> DischargeSession {
            DischargeSession(
                deviceID: "device",
                startLevel: start,
                endLevel: end,
                startedAt: now.addingTimeInterval(-hours * 3_600),
                endedAt: now)
        }
        let estimate = try XCTUnwrap(BatteryEstimateEngine.estimate(
            currentLevel: 50,
            charging: false,
            sessions: [
                session(100, 50, 200),
                session(100, 40, 220),
                session(100, 80, 50),
            ]))

        XCTAssertEqual(estimate.sessionCount, 3)
        XCTAssertEqual(estimate.confidence, .medium)
        XCTAssertGreaterThan(estimate.remainingHours, 175)
        XCTAssertLessThan(estimate.remainingHours, 190)
    }

    func testChargingOrShortSessionsDoNotEstimate() {
        let now = Date()
        let short = DischargeSession(
            deviceID: "device",
            startLevel: 100,
            endLevel: 98,
            startedAt: now.addingTimeInterval(-600),
            endedAt: now)

        XCTAssertNil(BatteryEstimateEngine.estimate(
            currentLevel: 50, charging: true, sessions: [short]))
        XCTAssertNil(BatteryEstimateEngine.estimate(
            currentLevel: 50, charging: false, sessions: [short]))
    }

    func testHighConfidenceRequiresMoreCoverage() throws {
        let now = Date()
        let sessions = (0..<5).map { index in
            DischargeSession(
                deviceID: "device",
                startLevel: 100,
                endLevel: 50,
                startedAt: now.addingTimeInterval(
                    -(50 + Double(index)) * 3_600),
                endedAt: now)
        }
        let estimate = try XCTUnwrap(BatteryEstimateEngine.estimate(
            currentLevel: 80,
            charging: false,
            sessions: sessions))

        XCTAssertEqual(estimate.confidence, .high)
    }

    func testHistorySamplingPolicyAvoidsNoise() {
        let now = Date()
        let previous = ReadingHistorySample(
            deviceID: "device",
            level: 80,
            charging: false,
            measuredAt: now.addingTimeInterval(-60))

        XCTAssertFalse(ReadingHistoryPolicy.shouldAppend(
            previous: previous, level: 80, now: now))
        XCTAssertTrue(ReadingHistoryPolicy.shouldAppend(
            previous: previous, level: 79, now: now))
        XCTAssertTrue(ReadingHistoryPolicy.shouldAppend(
            previous: previous,
            level: 80,
            now: now.addingTimeInterval(10 * 60)))
    }

    func testLowBatteryAlertWaitsTwentyFourHours() {
        let now = Date()

        XCTAssertTrue(LowBatteryAlertPolicy.shouldNotify(
            level: 20, threshold: 20, lastNotifiedAt: nil, now: now))
        XCTAssertFalse(LowBatteryAlertPolicy.shouldNotify(
            level: 20,
            threshold: 20,
            lastNotifiedAt: now.addingTimeInterval(-23 * 60 * 60),
            now: now))
        XCTAssertTrue(LowBatteryAlertPolicy.shouldNotify(
            level: 20,
            threshold: 20,
            lastNotifiedAt: now.addingTimeInterval(-24 * 60 * 60),
            now: now))
        XCTAssertFalse(LowBatteryAlertPolicy.shouldNotify(
            level: 21, threshold: 20, lastNotifiedAt: nil, now: now))
    }

    // MARK: - 自适应预测

    private func trajectorySession(
        deviceID: String = "device",
        startedAt: Date,
        points: [(Int, TimeInterval)]
    ) -> DischargeSession {
        let pts = points.map {
            DischargePoint(level: $0.0, at: startedAt.addingTimeInterval($0.1))
        }
        let start = pts.first!
        let end = pts.last!
        return DischargeSession(
            deviceID: deviceID,
            startLevel: start.level,
            endLevel: end.level,
            startedAt: start.at,
            endedAt: end.at,
            points: pts)
    }

    func testBandsUseTrajectoryRates() throws {
        let now = Date()
        let session = trajectorySession(
            startedAt: now.addingTimeInterval(-150 * 3_600),
            points: [
                (100, 0.0), (80, 10 * 3_600.0), (60, 110 * 3_600.0),
                (40, 120 * 3_600.0), (20, 130 * 3_600.0), (0, 140 * 3_600.0),
            ])
        let estimate = try XCTUnwrap(BatteryEstimateEngine.estimate(
            currentLevel: 70, charging: false, sessions: [session], now: now))
        let bandHours = try XCTUnwrap(estimate.bandHoursPerPercent)
        XCTAssertEqual(bandHours.count, 5)
        // 60-79 区间慢，40-59 区间快
        XCTAssertGreaterThan(bandHours[3], bandHours[2] * 2)
        // 按整体均速 70% 要 98 小时；分段后应明显更短
        XCTAssertLessThan(estimate.remainingHours, 95)
        XCTAssertGreaterThan(estimate.remainingHours, 50)
    }

    func testShrinkageMovesTowardOwnBandAsSamplesGrow() {
        let small = BatteryEstimateEngine.shrunkRate(own: 5, effectiveWeight: 2, prior: 1)
        let large = BatteryEstimateEngine.shrunkRate(own: 5, effectiveWeight: 80, prior: 1)
        XCTAssertLessThan(small, 2)
        XCTAssertGreaterThan(large, 4)
    }

    func testRecencyWeightFavorsRecentSessions() throws {
        let now = Date()
        let oldEnd = now.addingTimeInterval(-180 * 86_400)
        let old = DischargeSession(
            deviceID: "device", startLevel: 100, endLevel: 50,
            startedAt: oldEnd.addingTimeInterval(-200 * 3_600), endedAt: oldEnd)
        let recent = DischargeSession(
            deviceID: "device", startLevel: 100, endLevel: 50,
            startedAt: now.addingTimeInterval(-50 * 3_600), endedAt: now)
        let estimate = try XCTUnwrap(BatteryEstimateEngine.estimate(
            currentLevel: 50, charging: false, sessions: [old, recent], now: now))
        // 近期那轮 1%/h，旧轮 0.25%/h；没有近期权重会被旧轮主导（约 200 小时）
        XCTAssertLessThan(estimate.remainingHours, 100)
    }

    func testAnomalousDropIsExcluded() {
        let start = Date().addingTimeInterval(-3_600)
        let session = trajectorySession(
            startedAt: start, points: [(80, 0.0), (60, 300.0)])
        let samples = BatteryEstimateEngine.bandContributions(for: session)
        XCTAssertEqual(samples.map(\.percent).reduce(0, +), 0)
    }

    func testHoursToDropSumsBandRates() {
        let bandHours = [1.0, 1.0, 1.0, 5.0, 1.0]
        XCTAssertEqual(BatteryEstimateEngine.hoursToDrop(
            from: 70, to: 60, bandHoursPerPercent: bandHours), 50, accuracy: 0.001)
        XCTAssertEqual(BatteryEstimateEngine.hoursToDrop(
            from: 60, to: 40, bandHoursPerPercent: bandHours), 20, accuracy: 0.001)
    }

    private func bandedSessions(base: Date) -> [DischargeSession] {
        (0..<4).map { index in
            let end = base.addingTimeInterval(Double(index) * 300 * 3_600)
            let start = end.addingTimeInterval(-116 * 3_600)
            return trajectorySession(startedAt: start, points: [
                (100, 0.0), (80, 4 * 3_600.0), (60, 104 * 3_600.0),
                (40, 108 * 3_600.0), (20, 112 * 3_600.0), (0, 116 * 3_600.0),
            ])
        }
    }

    func testBacktestDoesNotUseFutureSessions() {
        let base = Date().addingTimeInterval(-2_000 * 3_600)
        let all = bandedSessions(base: base)
        let two = BatteryBacktest.errors(sessions: Array(all.prefix(2)))
        let full = BatteryBacktest.errors(sessions: all)
        XCTAssertGreaterThan(two.banded.count, 0)
        XCTAssertEqual(Array(full.banded.prefix(two.banded.count)), two.banded)
        XCTAssertEqual(Array(full.legacy.prefix(two.legacy.count)), two.legacy)
    }

    func testBacktestPrefersBandModelOnStablePattern() throws {
        let base = Date().addingTimeInterval(-2_000 * 3_600)
        let results = BatteryBacktest.evaluate(sessions: bandedSessions(base: base))
        XCTAssertEqual(results.count, 2)
        let legacy = try XCTUnwrap(results[0].meanAbsolutePercentError)
        let banded = try XCTUnwrap(results[1].meanAbsolutePercentError)
        XCTAssertGreaterThan(results[1].samples, 0)
        XCTAssertLessThan(banded, legacy)
    }
}
