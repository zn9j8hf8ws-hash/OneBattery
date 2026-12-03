import XCTest
@testable import OneBattery

final class FlydigiProtocolTests: XCTestCase {
    func testTierMapsToApproximateLevel() {
        var frame = [UInt8](repeating: 0, count: 32)
        frame.replaceSubrange(
            0..<7, with: [0x04, 0x5A, 0xA5, 0x01, 0x01, 0x00, 0x80])
        frame[7] = 1
        frame[12] = 3

        let reading = ProtocolTestSupport.fixed(
            BuiltInProtocolDefinitions.flydigiApex5, frame: frame)

        XCTAssertEqual(reading.level, 60)
        XCTAssertEqual(reading.kind, .gamepad)
    }

    func testRejectsNoReplyAndShortReply() {
        ProtocolTestSupport.assertFixedProtocolRejectsInvalidReplies(
            BuiltInProtocolDefinitions.flydigiApex5)
    }
}
