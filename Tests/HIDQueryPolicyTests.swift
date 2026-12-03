import XCTest
@testable import OneBattery

final class HIDQueryPolicyTests: XCTestCase {
    func testSuccessAndFailureCooldowns() {
        let now = Date(timeIntervalSince1970: 1_000)
        let policy = HIDQueryPolicy(
            successInterval: 600,
            failureCooldown: 60)

        XCTAssertFalse(HIDQueryPolicyEvaluator.isDue(
            lastAttempt: now.addingTimeInterval(-599),
            lastSucceeded: true,
            policy: policy,
            now: now))
        XCTAssertTrue(HIDQueryPolicyEvaluator.isDue(
            lastAttempt: now.addingTimeInterval(-600),
            lastSucceeded: true,
            policy: policy,
            now: now))
        XCTAssertFalse(HIDQueryPolicyEvaluator.isDue(
            lastAttempt: now.addingTimeInterval(-59),
            lastSucceeded: false,
            policy: policy,
            now: now))
        XCTAssertTrue(HIDQueryPolicyEvaluator.isDue(
            lastAttempt: now.addingTimeInterval(-60),
            lastSucceeded: false,
            policy: policy,
            now: now))
    }
}
