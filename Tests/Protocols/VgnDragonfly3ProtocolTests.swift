import XCTest
@testable import OneBattery

final class VgnDragonfly3ProtocolTests: XCTestCase {
    func testValidReply() {
        var frame = [UInt8](repeating: 0, count: 64)
        frame[1] = 0x30
        frame[8] = 73

        let reading = ProtocolTestSupport.fixed(
            BuiltInProtocolDefinitions.vgnDragonfly3, frame: frame)

        XCTAssertEqual(reading.level, 73)
    }

    func testWiredMarkerRejectsReply() {
        var frame = [UInt8](repeating: 0, count: 64)
        frame[1] = 0x30
        frame[8] = 73
        frame[9] = 1

        XCTAssertFalse(ProtocolTestSupport.fixed(
            BuiltInProtocolDefinitions.vgnDragonfly3, frame: frame).ok)
    }

    func testRejectsNoReplyAndShortReply() {
        ProtocolTestSupport.assertFixedProtocolRejectsInvalidReplies(
            BuiltInProtocolDefinitions.vgnDragonfly3)
    }
}
