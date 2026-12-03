import Foundation
import XCTest
@testable import OneBattery

enum ProtocolTestSupport {
    static func hex(_ value: String) -> [UInt8] {
        stride(from: 0, to: value.count, by: 2).map { offset in
            let start = value.index(value.startIndex, offsetBy: offset)
            let end = value.index(start, offsetBy: 2)
            return UInt8(value[start..<end], radix: 16) ?? 0
        }
    }

    static func fixed(
        _ definition: ProtocolDeviceDefinition,
        frame: [UInt8]
    ) -> DeviceReading {
        FixedReportProtocol(definition: definition).read { _, _, _ in frame }
    }

    static func assertFixedProtocolRejectsInvalidReplies(
        _ definition: ProtocolDeviceDefinition,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let noReply = FixedReportProtocol(definition: definition)
            .read { _, _, _ in nil }
        XCTAssertEqual(noReply.state, .offline, file: file, line: line)
        XCTAssertFalse(noReply.ok, file: file, line: line)

        let short = FixedReportProtocol(definition: definition)
            .read { _, _, _ in [0, 1, 2] }
        XCTAssertEqual(short.state, .unavailable, file: file, line: line)
        XCTAssertFalse(short.ok, file: file, line: line)
    }
}
