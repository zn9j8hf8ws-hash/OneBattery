import Foundation

// 离线回放：用真机抓取的报文帧驱动同一套 HIDProtocol，无需插设备即可验证解析逻辑。
struct ReplayFixture: Codable {
    struct Frame: Codable {
        let command: Int?
        let index: Int?
        let reportID: Int?
        let reply: String
    }

    let name: String
    let frames: [Frame]
}

enum ReplayHarness {
    static func load(named fixtureName: String) -> ReplayFixture? {
        let bundleURL = Bundle.main.url(
            forResource: fixtureName, withExtension: "json", subdirectory: "fixtures")
        let sourceURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/fixtures/\(fixtureName).json")
        guard let url = [bundleURL, sourceURL]
            .compactMap({ $0 })
            .first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let data = try? Data(contentsOf: url),
              let fixture = try? JSONDecoder().decode(ReplayFixture.self, from: data) else {
            return nil
        }
        return fixture
    }

    static func run(rule: HIDProtocol, fixture: ReplayFixture) -> DeviceReading {
        // 每个命令字独立计数；无 command 字段的帧作为通用帧（如 VGN）单独顺序计数
        var seen = [Int: Int]()
        var genericCursor = 0

        let exchange: ExchangeFn = { payload, reportID, _ in
            let cmd = payload.count > 1 ? Int(payload[1]) : -1
            let sameCommand = fixture.frames.filter { ($0.command ?? -1) == cmd }
            let frame: ReplayFixture.Frame
            if !sameCommand.isEmpty {
                let n = seen[cmd] ?? 0
                seen[cmd] = n + 1
                guard n < sameCommand.count else { return nil }
                frame = sameCommand[n]
            } else {
                let generic = fixture.frames.filter { $0.command == nil }
                guard genericCursor < generic.count else { return nil }
                frame = generic[genericCursor]
                genericCursor += 1
            }

            var bytes = [UInt8]()
            var hex = frame.reply
            while hex.count >= 2 {
                bytes.append(UInt8(hex.prefix(2), radix: 16) ?? 0)
                hex.removeFirst(2)
            }
            return bytes
        }

        return rule.read(exchange: exchange)
    }
}
