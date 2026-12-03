import XCTest
@testable import OneBattery

final class WeikavNut75ProtocolTests: XCTestCase {
    func testStatusPage() {
        var frame = [UInt8](repeating: 0, count: 64)
        frame[0] = 0x55
        frame[1] = 0x10
        frame[25] = 66

        let reading = ProtocolTestSupport.fixed(
            BuiltInProtocolDefinitions.weikavNut75, frame: frame)

        XCTAssertEqual(reading.level, 66)
    }

    func testRejectsNoReplyAndShortReply() {
        ProtocolTestSupport.assertFixedProtocolRejectsInvalidReplies(
            BuiltInProtocolDefinitions.weikavNut75)
    }
}
