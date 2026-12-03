import XCTest
@testable import OneBattery

final class MCHOSEGLWProtocolTests: XCTestCase {
    func testReplayFixture() throws {
        let fixture = try XCTUnwrap(ReplayHarness.load(named: "k99_v3"))
        let reading = ReplayHarness.run(
            rule: MCHOSEGLWProtocol(), fixture: fixture)

        XCTAssertTrue(reading.ok)
        XCTAssertEqual(reading.level, 40)
        XCTAssertEqual(reading.kind, .keyboard)
        XCTAssertEqual(reading.state, .live)
    }

    func testQueryPolicyIsTenMinutes() {
        let policy = MCHOSEGLWProtocol().queryPolicy
        XCTAssertEqual(policy.successInterval, 600)
        XCTAssertEqual(policy.failureCooldown, 60)
    }

    func testNoReplyAndMalformedBaseAreRejected() {
        let noReply = MCHOSEGLWProtocol().read { _, _, _ in nil }
        XCTAssertEqual(noReply.state, .offline)
        XCTAssertFalse(noReply.ok)

        let malformed = MCHOSEGLWProtocol().read { _, _, _ in
            [0xAA, 0x04]
        }
        XCTAssertEqual(malformed.state, .offline)
        XCTAssertFalse(malformed.ok)
    }
}
