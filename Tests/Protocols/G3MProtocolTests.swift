import XCTest
@testable import OneBattery

final class G3MProtocolTests: XCTestCase {
    func testValidReply() {
        var frame = [UInt8](repeating: 0, count: 64)
        frame[0] = 0x04
        frame[3] = 0x1A
        frame[8] = 93

        let reading = ProtocolTestSupport.fixed(
            BuiltInProtocolDefinitions.g3mPro, frame: frame)

        XCTAssertEqual(reading.level, 93)
        XCTAssertNil(reading.charging)
    }

    func testRejectsOfflineMarker() {
        var frame = [UInt8](repeating: 0, count: 64)
        frame[0] = 0x04
        frame[3] = 0x1A
        frame[7] = 0xFF
        frame[8] = 93

        XCTAssertFalse(ProtocolTestSupport.fixed(
            BuiltInProtocolDefinitions.g3mPro, frame: frame).ok)
    }

    func testRejectsNoReplyAndShortReply() {
        ProtocolTestSupport.assertFixedProtocolRejectsInvalidReplies(
            BuiltInProtocolDefinitions.g3mPro)
    }
}
