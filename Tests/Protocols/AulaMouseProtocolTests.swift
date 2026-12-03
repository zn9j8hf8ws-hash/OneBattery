import XCTest
@testable import OneBattery

final class AulaMouseProtocolTests: XCTestCase {
    func testValidReply() {
        var frame = [UInt8](repeating: 0, count: 64)
        frame[0] = 0x04
        frame[3] = 0x1A
        frame[8] = 80
        frame[9] = 1

        let reading = ProtocolTestSupport.fixed(
            BuiltInProtocolDefinitions.aulaV9Pro, frame: frame)

        XCTAssertEqual(reading.level, 80)
        XCTAssertEqual(reading.charging, true)
    }

    func testRejectsNoReplyAndShortReply() {
        ProtocolTestSupport.assertFixedProtocolRejectsInvalidReplies(
            BuiltInProtocolDefinitions.aulaV9Pro)
    }
}
