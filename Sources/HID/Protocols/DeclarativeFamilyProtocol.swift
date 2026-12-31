import Foundation

struct RawFamily: Decodable, Sendable {
    struct Source: Decodable, Sendable {
        let project: String?
        let url: String?
        let revision: String?
        let license: String?
        let evidence: String?
    }

    struct Device: Decodable, Sendable {
        let vendorId: String
        let productId: String
        let name: String
        let productString: String?
    }

    struct Collection: Decodable, Sendable {
        let usagePage: String
        let usage: String
    }

    struct Report: Decodable, Sendable {
        let id: String
        let length: Int
    }

    struct Reports: Decodable, Sendable {
        let input: Report?
        let output: Report?
        let feature: Report?
    }

    struct Rule: Decodable, Sendable {
        let at: Int
        let eq: String
        let mask: String?
    }

    struct RuleList: Decodable, Sendable {
        let rules: [Rule]

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(Rule.self) {
                rules = [value]
            } else {
                rules = try container.decode([Rule].self)
            }
        }
    }

    struct Span: Decodable, Sendable {
        let at: Int
        let count: Int
        let min: String
        let max: String
    }

    struct Checksum: Decodable, Sendable {
        let equals: String
        let sum: [Int]?
        let xor: [Int]?
    }

    struct Percent: Decodable, Sendable {
        let at: Int
        let min: Int
        let max: Int
        let mask: String?
    }

    struct Variant: Decodable, Sendable {
        let when: RuleList?
        let percent: Percent
        let charging: Rule?
        let chargingAlways: Bool?
        let asleep: RuleList?
        let require: RuleList?
    }

    struct Reply: Decodable, Sendable {
        let length: Int?
        let match: RuleList
        let spans: [Span]?
        let checksum: Checksum?
        let asleep: RuleList?
        let percent: Percent?
        let charging: Rule?
        let chargingAlways: Bool?
        let variants: [Variant]?
    }

    struct Gate: Decodable, Sendable {
        let request: String
        let match: RuleList
        let checksum: Checksum?
        let online: Rule
        let offline: Rule?
        let length: Int?
    }

    struct Read: Decodable, Sendable {
        let name: String
        let transport: String
        let request: String?
        let timeoutMs: Int?
        let maxReads: Int?
        let reply: Reply
        let gate: Gate?
        let waitMs: Int?
        let sequenceAt: Int?
    }

    let schema: Int
    let id: String
    let name: String
    let kind: String
    let verificationLevel: VerificationLevel
    let source: Source
    let devices: [Device]?
    let collections: [Collection]
    let reports: Reports
    let reads: [Read]
    let interface: Int?
    let preferProductName: Bool?
}

private struct CompiledRule {
    let at: Int
    let equals: UInt8
    let mask: UInt8

    init?(_ raw: RawFamily.Rule) {
        guard raw.at >= 0, let equals = raw.eq.hexByte else { return nil }
        let mask: UInt8
        if let rawMask = raw.mask {
            guard let parsed = rawMask.hexByte else { return nil }
            mask = parsed
        } else {
            mask = 0xFF
        }
        guard equals & mask == equals else { return nil }
        at = raw.at
        self.equals = equals
        self.mask = mask
    }

    func holds(_ data: [UInt8]) -> Bool {
        guard data.indices.contains(at) else { return false }
        return data[at] & mask == equals
    }
}

private struct CompiledSpan {
    let at: Int
    let count: Int
    let minimum: UInt8
    let maximum: UInt8

    init?(_ raw: RawFamily.Span) {
        guard raw.at >= 0, raw.count > 0,
              let minimum = raw.min.hexByte,
              let maximum = raw.max.hexByte,
              minimum <= maximum else { return nil }
        at = raw.at
        count = raw.count
        self.minimum = minimum
        self.maximum = maximum
    }
}

private struct CompiledChecksum {
    let start: Int
    let end: Int
    let equals: UInt8
    let isXor: Bool

    init?(_ raw: RawFamily.Checksum) {
        let span = raw.sum ?? raw.xor
        guard let span, span.count == 2,
              span[0] >= 0, span[1] > span[0],
              let equals = raw.equals.hexByte,
              (raw.sum != nil) != (raw.xor != nil) else { return nil }
        start = span[0]
        end = span[1]
        self.equals = equals
        isXor = raw.xor != nil
    }

    func isValid(_ data: [UInt8]) -> Bool {
        guard end <= data.count else { return false }
        let value: UInt8
        if isXor {
            value = data[start..<end].reduce(0, ^)
        } else {
            value = data[start..<end].reduce(0) { $0 &+ $1 }
        }
        return value == equals
    }
}

private struct CompiledVariant {
    let when: [CompiledRule]
    let percentAt: Int
    let percentMin: Int
    let percentMax: Int
    let percentMask: UInt8
    let charging: CompiledRule?
    let chargingAlways: Bool
    let asleep: [CompiledRule]
    let require: [CompiledRule]

    init?(_ raw: RawFamily.Variant) {
        guard raw.percent.at >= 0,
              (0...100).contains(raw.percent.min),
              raw.percent.min <= raw.percent.max,
              raw.percent.max <= 100 else {
            return nil
        }
        let mask: UInt8
        if let rawMask = raw.percent.mask {
            guard let parsed = rawMask.hexByte else { return nil }
            mask = parsed
        } else {
            mask = 0xFF
        }
        when = raw.when?.rules.compactMap(CompiledRule.init) ?? []
        percentAt = raw.percent.at
        percentMin = raw.percent.min
        percentMax = raw.percent.max
        percentMask = mask
        charging = raw.charging.flatMap(CompiledRule.init)
        chargingAlways = raw.chargingAlways == true
        asleep = raw.asleep?.rules.compactMap(CompiledRule.init) ?? []
        require = raw.require?.rules.compactMap(CompiledRule.init) ?? []
    }
}

private struct CompiledReply {
    let length: Int?
    let match: [CompiledRule]
    let spans: [CompiledSpan]
    let checksum: CompiledChecksum?
    let asleep: [CompiledRule]
    let variants: [CompiledVariant]

    init?(_ raw: RawFamily.Reply) {
        let match = raw.match.rules.compactMap(CompiledRule.init)
        guard !match.isEmpty else { return nil }
        let spans = raw.spans?.compactMap(CompiledSpan.init) ?? []
        let asleep = raw.asleep?.rules.compactMap(CompiledRule.init) ?? []
        if let variants = raw.variants {
            self.variants = variants.compactMap(CompiledVariant.init)
        } else if let percent = raw.percent {
            let legacy = RawFamily.Variant(
                when: nil,
                percent: percent,
                charging: raw.charging,
                chargingAlways: raw.chargingAlways,
                asleep: nil,
                require: nil)
            self.variants = [CompiledVariant(legacy)].compactMap { $0 }
        } else {
            return nil
        }
        guard !self.variants.isEmpty else { return nil }
        length = raw.length
        self.match = match
        self.spans = spans
        checksum = raw.checksum.flatMap(CompiledChecksum.init)
        self.asleep = asleep
    }
}

private struct CompiledGate {
    let request: [UInt8]
    let match: [CompiledRule]
    let checksum: CompiledChecksum?
    let online: CompiledRule
    let offline: CompiledRule?
    let length: Int?

    init?(_ raw: RawFamily.Gate) {
        guard let request = raw.request.hexBytes,
              let online = CompiledRule(raw.online),
              !raw.match.rules.isEmpty else { return nil }
        self.request = request
        match = raw.match.rules.compactMap(CompiledRule.init)
        checksum = raw.checksum.flatMap(CompiledChecksum.init)
        self.online = online
        offline = raw.offline.flatMap(CompiledRule.init)
        length = raw.length
    }
}

private struct CompiledRead {
    let name: String
    let transport: String
    let request: [UInt8]
    let timeout: TimeInterval
    let maxReads: Int
    let reply: CompiledReply
    let gate: CompiledGate?
    let waitMs: Int
    let sequenceAt: Int?

    init?(_ raw: RawFamily.Read) {
        guard let reply = CompiledReply(raw.reply),
              ["output", "feature", "featureGet", "listen"].contains(raw.transport) else {
            return nil
        }
        let request: [UInt8]
        if raw.transport == "listen" {
            request = []
        } else {
            guard let text = raw.request, let parsed = text.hexBytes else {
                return nil
            }
            request = parsed
        }
        name = raw.name
        transport = raw.transport
        self.request = request
        timeout = Double(raw.timeoutMs ?? 1_000) / 1_000
        maxReads = max(1, min(64, raw.maxReads ?? 32))
        self.reply = reply
        gate = raw.gate.flatMap(CompiledGate.init)
        waitMs = max(0, min(200, raw.waitMs ?? 0))
        sequenceAt = raw.sequenceAt
    }
}

private struct CompiledFamily {
    let id: String
    let name: String
    let kind: DeviceKind
    let verificationLevel: VerificationLevel
    let evidence: String
    let devices: [RawFamily.Device]
    let collections: [(page: UInt16, usage: UInt16)]
    let input: (id: UInt8, length: Int)?
    let output: (id: UInt8, length: Int)?
    let feature: (id: UInt8, length: Int)?
    let reads: [CompiledRead]
    let interface: Int?
    let preferProductName: Bool

    init?(_ raw: RawFamily) {
        guard raw.schema == 1, !raw.id.isEmpty,
              let kind = Self.kind(raw.kind),
              !raw.collections.isEmpty,
              !raw.reads.isEmpty else { return nil }
        let reads = raw.reads.compactMap(CompiledRead.init)
        guard reads.count == raw.reads.count else { return nil }
        id = raw.id
        name = raw.name
        self.kind = kind
        verificationLevel = raw.verificationLevel
        evidence = raw.source.url ?? raw.source.evidence ?? raw.source.project ?? "MyFinder"
        devices = raw.devices ?? []
        collections = raw.collections.compactMap {
            guard let page = UInt16($0.usagePage, radix: 16),
                  let usage = UInt16($0.usage, radix: 16) else { return nil }
            return (page, usage)
        }
        guard collections.count == raw.collections.count else { return nil }
        input = Self.report(raw.reports.input)
        output = Self.report(raw.reports.output)
        feature = Self.report(raw.reports.feature)
        self.reads = reads
        interface = raw.interface
        preferProductName = raw.preferProductName == true
    }

    private static func report(_ raw: RawFamily.Report?) -> (id: UInt8, length: Int)? {
        guard let raw,
              let id = raw.id.hexByte,
              (2...4_096).contains(raw.length) else { return nil }
        return (id, raw.length)
    }

    private static func kind(_ raw: String) -> DeviceKind? {
        switch raw {
        case "mouse": return .mouse
        case "keyboard": return .keyboard
        case "headset", "headphone": return .headphone
        case "gamepad": return .gamepad
        case "other": return .mouse
        default: return nil
        }
    }
}

private enum FamilyOutcome {
    case reading(level: Int, charging: Bool?, note: String)
    case asleep
    case silent
    case rejected
    case anomaly
}

enum DeclarativeFamilyValidator {
    struct Summary {
        let id: String
        let name: String
        let verificationLevel: VerificationLevel
        let deviceCount: Int
        let fingerprints: [String]
    }

    static func decode(data: Data) throws -> RawFamily {
        do {
            return try JSONDecoder().decode(RawFamily.self, from: data)
        } catch {
            throw ProtocolPackError.invalid("声明式协议 JSON 无法解析")
        }
    }

    static func inspect(_ raw: RawFamily) throws -> Summary {
        guard raw.schema == 1 else {
            throw ProtocolPackError.invalid("不支持的声明式协议 schema")
        }
        guard !raw.id.isEmpty, raw.id.count <= 80 else {
            throw ProtocolPackError.invalid("声明式协议 ID 为空或过长")
        }
        guard !raw.name.isEmpty, raw.name.count <= 80 else {
            throw ProtocolPackError.invalid("声明式协议名称过长")
        }
        guard let family = CompiledFamily(raw), !family.devices.isEmpty else {
            throw ProtocolPackError.invalid("声明式协议内容无效")
        }
        guard family.devices.count <= 500 else {
            throw ProtocolPackError.invalid("声明式协议设备数量异常")
        }
        var seen = Set<String>()
        var fingerprints = [String]()
        for device in family.devices {
            guard isHexID(device.vendorId), isHexID(device.productId) else {
                throw ProtocolPackError.invalid("声明式协议 VID/PID 格式错误")
            }
            guard !device.name.isEmpty, device.name.count <= 80 else {
                throw ProtocolPackError.invalid("声明式协议设备名称无效")
            }
            if let productString = device.productString,
               productString.count > 80 {
                throw ProtocolPackError.invalid("声明式协议产品名过长")
            }
            for collection in family.collections {
                let match = ProtocolDeviceMatch(
                    vendorId: device.vendorId.uppercased(),
                    productId: device.productId.uppercased(),
                    usagePage: String(format: "%04X", collection.page),
                    usage: String(format: "%04X", collection.usage),
                    inputBytes: family.input?.length,
                    outputBytes: family.output?.length,
                    productNameEquals: device.productString,
                    interfaceNumber: family.interface,
                    featureBytes: family.feature?.length)
                let fingerprint = match.validationFingerprint
                guard seen.insert(fingerprint).inserted else {
                    throw ProtocolPackError.invalid("声明式协议包含相同匹配条件")
                }
                fingerprints.append(fingerprint)
            }
        }
        return Summary(
            id: raw.id,
            name: raw.name,
            verificationLevel: raw.verificationLevel,
            deviceCount: family.devices.count,
            fingerprints: fingerprints)
    }

    private static func isHexID(_ value: String) -> Bool {
        value.count == 4 && value.allSatisfy(\.isHexDigit)
    }
}

final class DeclarativeFamilyRegistry {
    static let shared = DeclarativeFamilyRegistry()

    private struct Entry {
        let family: CompiledFamily
        let device: RawFamily.Device
        let definition: ProtocolDeviceDefinition
    }

    private let lock = NSLock()
    private var entries: [Entry] = []

    var deviceCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return Set(entries.map {
            "\($0.device.vendorId):\($0.device.productId):\($0.device.productString ?? $0.device.name)"
        }).count
    }

    var familyCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return Set(entries.map { $0.family.id }).count
    }

    private init() {
        reloadFromStore()
    }

    func reload(pack: ProtocolPack) {
        if let families = pack.families, !families.isEmpty {
            replaceEntries(Self.buildEntries(from: families))
        } else {
            replaceEntries(Self.buildEntries(from: Self.loadBundledFamilies()))
        }
    }

    private func reloadFromStore() {
        if let cached = ProtocolPackStore.loadActive()?.pack,
           let families = cached.families, !families.isEmpty {
            replaceEntries(Self.buildEntries(from: families))
        } else {
            replaceEntries(Self.buildEntries(from: Self.loadBundledFamilies()))
        }
    }

    private func replaceEntries(_ newEntries: [Entry]) {
        lock.lock()
        entries = newEntries
        lock.unlock()
    }

    func protocols(matching context: HIDMatchContext) -> [HIDProtocol] {
        lock.lock()
        defer { lock.unlock() }
        return entries.compactMap { entry in
            guard entry.definition.match.matches(context) else { return nil }
            return DeclarativeFamilyProtocol(
                definition: entry.definition,
                family: entry.family,
                device: entry.device)
        }
    }

    private static func buildEntries(from families: [RawFamily]) -> [Entry] {
        var all = [Entry]()
        for raw in families {
            guard let family = CompiledFamily(raw) else { continue }
            for device in family.devices {
                for (collectionIndex, collection) in family.collections.enumerated() {
                    let id = [
                        "family", family.id,
                        device.vendorId.lowercased(),
                        device.productId.lowercased(),
                        String(collectionIndex),
                    ].joined(separator: "-")
                    let match = ProtocolDeviceMatch(
                        vendorId: device.vendorId.uppercased(),
                        productId: device.productId.uppercased(),
                        usagePage: String(format: "%04X", collection.page),
                        usage: String(format: "%04X", collection.usage),
                        inputBytes: family.input?.length,
                        outputBytes: family.output?.length,
                        productNameEquals: device.productString,
                        interfaceNumber: family.interface,
                        featureBytes: family.feature?.length)
                    let definition = ProtocolDeviceDefinition(
                        id: id,
                        adapter: .declarativeFamily,
                        name: device.name,
                        kind: family.kind,
                        verificationLevel: family.verificationLevel,
                        match: match,
                        evidenceReference: family.evidence,
                        unverified: ["声明式协议已迁入，待 macOS 实机复核"])
                    all.append(Entry(family: family, device: device, definition: definition))
                }
            }
        }
        return all
    }

    private static func loadBundledFamilies() -> [RawFamily] {
        familyURLs().compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(RawFamily.self, from: data)
        }
    }

    private static func familyURLs() -> [URL] {
        if let urls = Bundle.main.urls(
            forResourcesWithExtension: "json",
            subdirectory: "declarative-families") {
            return urls.sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
        let fallback = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/declarative-families")
        return (try? FileManager.default.contentsOfDirectory(
            at: fallback, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
    }
}

private final class FeatureSequence {
    static let shared = FeatureSequence()
    private let lock = NSLock()
    private var value: UInt8 = 0

    func next() -> UInt8 {
        lock.lock()
        defer { lock.unlock() }
        value = value == 255 ? 1 : value + 1
        return value
    }
}

struct DeclarativeFamilyProtocol: HIDProtocol {
    let definition: ProtocolDeviceDefinition
    private let family: CompiledFamily
    private let device: RawFamily.Device

    fileprivate init(
        definition: ProtocolDeviceDefinition,
        family: CompiledFamily,
        device: RawFamily.Device
    ) {
        self.definition = definition
        self.family = family
        self.device = device
    }

    func read(exchange: ExchangeFn) -> DeviceReading {
        failure(
            "声明式协议需要 HID 帧接口",
            state: .unavailable,
            reason: .unsupported)
    }

    func read(io: HIDDeviceIO) -> DeviceReading {
        var last: FamilyOutcome = .silent
        for read in family.reads {
            let outcome = perform(read, io: io)
            last = outcome
            switch outcome {
            case .reading(let level, let charging, let note):
                return DeviceReading(
                    id: definition.id,
                    name: displayName,
                    level: level,
                    charging: charging,
                    detail: "\(displayName) | \(note)",
                    ok: true,
                    kind: definition.kind,
                    source: .hid,
                    state: .live)
            case .asleep:
                return failure(
                    "设备休眠或未连接", state: .asleep,
                    reason: .noReply)
            case .anomaly:
                break
            case .silent, .rejected:
                continue
            }
            if case .anomaly = outcome { break }
        }
        switch last {
        case .rejected:
            return failure(
                "设备回复无法校验", state: .unavailable,
                reason: .invalidReply)
        default:
            return failure(
                "设备没有回复", state: .offline,
                reason: .noReply)
        }
    }

    private var displayName: String {
        return definition.name
    }

    private func perform(_ read: CompiledRead, io: HIDDeviceIO) -> FamilyOutcome {
        if let gate = read.gate {
            let answer = sendGate(gate, for: read, io: io)
            if answer == false { return .asleep }
            guard answer == true else { return .silent }
        }
        switch read.transport {
        case "output":
            return performOutput(read, io: io)
        case "feature", "featureGet":
            return performFeature(read, io: io)
        case "listen":
            return performListen(read, io: io)
        default:
            return .anomaly
        }
    }

    private func performOutput(_ read: CompiledRead, io: HIDDeviceIO) -> FamilyOutcome {
        guard let output = family.output,
              let input = family.input,
              let transfer = io.transferFrame else { return .anomaly }
        let request = padded(read.request, to: output.length)
        guard let first = transfer(
            request, output.id, input.id, read.timeout) else {
            return .silent
        }
        if let outcome = accept(first, read: read, request: request, inputID: input.id) {
            if case .rejected = outcome {} else { return outcome }
        }
        guard let readInput = io.readInputFrame else { return .silent }
        let deadline = CFAbsoluteTimeGetCurrent() + read.timeout
        for _ in 1..<read.maxReads {
            let remaining = deadline - CFAbsoluteTimeGetCurrent()
            guard remaining > 0,
                  let frame = readInput(input.id, remaining) else { break }
            if let outcome = accept(frame, read: read, request: request, inputID: input.id),
               !isRejected(outcome) {
                return outcome
            }
        }
        return .silent
    }

    private func performFeature(_ read: CompiledRead, io: HIDDeviceIO) -> FamilyOutcome {
        guard let feature = family.feature,
              let getFeature = io.getFeature else { return .anomaly }
        var request = [feature.id]
        if read.transport == "feature" {
            guard let setFeature = io.setFeature else { return .anomaly }
            var packet = padded(read.request, to: feature.length)
            if let sequenceAt = read.sequenceAt,
               packet.indices.contains(sequenceAt) {
                packet[sequenceAt] = FeatureSequence.shared.next()
            }
            request = packet
            guard setFeature(packet, feature.id) else { return .anomaly }
            if read.waitMs > 0 {
                Thread.sleep(forTimeInterval: Double(read.waitMs) / 1_000)
            }
        }
        let attempts = read.waitMs > 0 ? min(read.maxReads, 4) : 1
        for attempt in 0..<attempts {
            if attempt > 0 {
                Thread.sleep(forTimeInterval: Double(read.waitMs) / 1_000)
            }
            guard let raw = getFeature(feature.id, feature.length) else { continue }
            let frame = normalizeFeature(raw, id: feature.id, length: feature.length)
            if read.transport == "feature", frame == request { continue }
            if let outcome = accept(frame, read: read, request: request, inputID: feature.id),
               !isRejected(outcome) {
                return outcome
            }
        }
        return .silent
    }

    private func performListen(_ read: CompiledRead, io: HIDDeviceIO) -> FamilyOutcome {
        guard let input = family.input,
              let readInput = io.readInputFrame else { return .anomaly }
        let deadline = CFAbsoluteTimeGetCurrent() + read.timeout
        for _ in 0..<read.maxReads {
            let remaining = deadline - CFAbsoluteTimeGetCurrent()
            guard remaining > 0,
                  let frame = readInput(input.id, remaining) else { break }
            if let outcome = accept(frame, read: read, request: [], inputID: input.id),
               !isRejected(outcome) {
                return outcome
            }
        }
        return .silent
    }

    private func sendGate(
        _ gate: CompiledGate, for read: CompiledRead, io: HIDDeviceIO
    ) -> Bool? {
        switch read.transport {
        case "output":
            guard let output = family.output,
                  let input = family.input,
                  let transfer = io.transferFrame else { return nil }
            let request = padded(gate.request, to: output.length)
            guard let frame = transfer(
                request, output.id, input.id, read.timeout) else { return nil }
            return parseGate(gate, frame)
        case "feature":
            guard let feature = family.feature,
                  let setFeature = io.setFeature,
                  let getFeature = io.getFeature else { return nil }
            let request = padded(gate.request, to: feature.length)
            guard setFeature(request, feature.id) else { return nil }
            Thread.sleep(forTimeInterval: 0.02)
            guard let raw = getFeature(feature.id, feature.length) else {
                return nil
            }
            return parseGate(
                gate, normalizeFeature(
                    raw, id: feature.id, length: feature.length))
        default:
            return nil
        }
    }

    private func parseGate(_ gate: CompiledGate, _ data: [UInt8]) -> Bool? {
        guard envelopeValid(
            data, length: gate.length, match: gate.match,
            spans: [], checksum: gate.checksum) else {
            return nil
        }
        if gate.online.holds(data) { return true }
        if let offline = gate.offline, offline.holds(data) { return false }
        return nil
    }

    private func accept(
        _ data: [UInt8],
        read: CompiledRead,
        request: [UInt8],
        inputID: UInt8
    ) -> FamilyOutcome? {
        let echo = inputID == 0 ? Array(request.dropFirst()) : request
        if !echo.isEmpty, data.starts(with: echo) {
            return .rejected
        }
        return parse(data, reply: read.reply)
    }

    private func parse(_ data: [UInt8], reply: CompiledReply) -> FamilyOutcome? {
        guard envelopeValid(
            data, length: reply.length, match: reply.match,
            spans: reply.spans, checksum: reply.checksum) else {
            return .rejected
        }
        if reply.asleep.contains(where: { $0.holds(data) }) {
            return .asleep
        }
        for variant in reply.variants {
            let positions = variant.when.map(\.at)
                + [variant.percentAt]
                + variant.asleep.map(\.at)
                + variant.require.map(\.at)
                + (variant.charging.map { [$0.at] } ?? [])
            guard positions.allSatisfy({ data.indices.contains($0) }),
                  variant.when.allSatisfy({ $0.holds(data) }) else {
                continue
            }
            if variant.asleep.contains(where: { $0.holds(data) }) {
                return .asleep
            }
            guard variant.require.allSatisfy({ $0.holds(data) }) else {
                continue
            }
            let level = Int(data[variant.percentAt] & variant.percentMask)
            guard (variant.percentMin...variant.percentMax).contains(level) else {
                return .rejected
            }
            let charging: Bool?
            if variant.chargingAlways {
                charging = true
            } else {
                charging = variant.charging.map { $0.holds(data) }
            }
            return .reading(
                level: level,
                charging: charging,
                note: "\(family.name) | HID")
        }
        return .rejected
    }

    private func envelopeValid(
        _ data: [UInt8],
        length: Int?,
        match: [CompiledRule],
        spans: [CompiledSpan],
        checksum: CompiledChecksum?
    ) -> Bool {
        if let length, data.count != length { return false }
        guard match.allSatisfy({ $0.holds(data) }) else { return false }
        for span in spans {
            guard span.at + span.count <= data.count,
                  data[span.at..<(span.at + span.count)].allSatisfy({
                      (span.minimum...span.maximum).contains($0)
                  }) else { return false }
        }
        return checksum?.isValid(data) ?? true
    }

    private func normalizeFeature(
        _ raw: [UInt8], id: UInt8, length: Int
    ) -> [UInt8] {
        if raw.count == length { return raw }
        if raw.count == length - 1 { return [id] + raw }
        return raw
    }

    private func padded(_ request: [UInt8], to length: Int) -> [UInt8] {
        request + [UInt8](repeating: 0, count: max(0, length - request.count))
    }

    private func isRejected(_ outcome: FamilyOutcome) -> Bool {
        if case .rejected = outcome { return true }
        return false
    }

    private func failure(
        _ detail: String,
        state: DeviceState,
        reason: DeviceFailureReason
    ) -> DeviceReading {
        DeviceReading(
            id: definition.id,
            name: displayName,
            level: nil,
            charging: nil,
            detail: detail,
            ok: false,
            kind: definition.kind,
            source: .hid,
            state: state,
            failureReason: reason)
    }
}

private extension String {
    var hexByte: UInt8? {
        guard count == 2, allSatisfy(\.isHexDigit) else { return nil }
        return UInt8(self, radix: 16)
    }

    var hexBytes: [UInt8]? {
        let values = split(separator: " ").compactMap { UInt8($0, radix: 16) }
        return values.isEmpty ? nil : values
    }
}
