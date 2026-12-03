import XCTest
@testable import OneBattery

final class Compx17ProtocolTests: XCTestCase {
    func testStatusOfflineDoesNotSendPowerQuery() {
        var commands = [UInt8]()
        var status = [UInt8](repeating: 0, count: 17)
        status[0] = 0x08
        status[1] = 0x03
        status[6] = 0

        let reading = Compx17Protocol().read { payload, _, _ in
            commands.append(payload[1])
            return status
        }

        XCTAssertEqual(commands, [0x03])
        XCTAssertEqual(reading.state, .offline)
        XCTAssertFalse(reading.ok)
    }

    func testStatusOnlineThenPower() {
        var commands = [UInt8]()
        var status = [UInt8](repeating: 0, count: 17)
        status[0] = 0x08
        status[1] = 0x03
        status[6] = 1
        let power = ProtocolTestSupport.hex(
            "08040000000032000F2B00000000000000")

        let reading = Compx17Protocol().read { payload, _, _ in
            commands.append(payload[1])
            return payload[1] == 0x03 ? status : power
        }

        XCTAssertEqual(commands, [0x03, 0x04])
        XCTAssertEqual(reading.level, 50)
        XCTAssertEqual(reading.charging, false)
        XCTAssertEqual(reading.state, .live)
    }

    func testInvalidPowerLevelIsRejected() {
        var power = ProtocolTestSupport.hex(
            "08040000000032000F2B00000000000000")
        power[6] = 101

        let reading = Compx17Protocol().read { payload, _, _ in
            payload[1] == 0x04 ? power : nil
        }

        XCTAssertFalse(reading.ok)
        XCTAssertNil(reading.level)
        XCTAssertEqual(reading.state, .offline)
    }
}
