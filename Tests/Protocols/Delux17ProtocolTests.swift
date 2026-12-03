import XCTest
@testable import OneBattery

final class Delux17ProtocolTests: XCTestCase {
    func testChecksumAndVoltage() {
        var frame = [UInt8](repeating: 0, count: 17)
        frame[0] = 0x08
        frame[1] = 0x04
        frame[6] = 90
        frame[8] = 0x0F
        frame[9] = 0x2B
        let partial = frame[0..<16].reduce(0) { ($0 + Int($1)) & 0xFF }
        frame[16] = UInt8((0x55 - partial) & 0xFF)

        let reading = ProtocolTestSupport.fixed(
            BuiltInProtocolDefinitions.deluxM900, frame: frame)

        XCTAssertEqual(reading.level, 90)
        XCTAssertNil(reading.charging)
    }

    func testRejectsNoReplyAndShortReply() {
        ProtocolTestSupport.assertFixedProtocolRejectsInvalidReplies(
            BuiltInProtocolDefinitions.deluxM900)
    }
}
