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
}
