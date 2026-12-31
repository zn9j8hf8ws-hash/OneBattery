import Foundation

struct HIDMatchContext: Sendable {
    let vendorID: Int
    let productID: Int
    let usagePage: UInt32
    let usage: UInt32
    let inputBytes: UInt32
    let outputBytes: UInt32
    let productName: String
    let interfaceNumber: Int?
    let locationID: Int?
    let featureBytes: UInt32
    let physicalID: String?

    init(
        vendorID: Int,
        productID: Int,
        usagePage: UInt32,
        usage: UInt32,
        inputBytes: UInt32,
        outputBytes: UInt32,
        productName: String,
        interfaceNumber: Int? = nil,
        locationID: Int? = nil,
        featureBytes: UInt32 = 0,
        physicalID: String? = nil
    ) {
        self.vendorID = vendorID
        self.productID = productID
        self.usagePage = usagePage
        self.usage = usage
        self.inputBytes = inputBytes
        self.outputBytes = outputBytes
        self.productName = productName
        self.interfaceNumber = interfaceNumber
        self.locationID = locationID
        self.featureBytes = featureBytes
        self.physicalID = physicalID
    }
}

enum ProtocolAdapterID: String, Codable, Sendable {
    case compx17
    case mchoseGLW
    case aulaMouse
    case g3m
    case vgnDragonfly3
    case flydigi
    case delux17
    case weikavNut75
    case razerFeature
    case declarativeFamily
    case hyperXCloudII
    case hyperXCloudIII
    case logitechHIDPP
}

struct ProtocolDeviceMatch: Codable, Sendable {
    let vendorId: String
    let productId: String
    let usagePage: String?
    let usage: String?
    let inputBytes: Int?
    let outputBytes: Int?
    let productNameContains: String?
    let productNameEquals: String?
    let interfaceNumber: Int?
    let locationID: Int?
    let featureBytes: Int?
    let physicalIDEquals: String?

    init(
        vendorId: String,
        productId: String,
        usagePage: String? = nil,
        usage: String? = nil,
        inputBytes: Int? = nil,
        outputBytes: Int? = nil,
        productNameContains: String? = nil,
        productNameEquals: String? = nil,
        interfaceNumber: Int? = nil,
        locationID: Int? = nil,
        featureBytes: Int? = nil,
        physicalIDEquals: String? = nil
    ) {
        self.vendorId = vendorId
        self.productId = productId
        self.usagePage = usagePage
        self.usage = usage
        self.inputBytes = inputBytes
        self.outputBytes = outputBytes
        self.productNameContains = productNameContains
        self.productNameEquals = productNameEquals
        self.interfaceNumber = interfaceNumber
        self.locationID = locationID
        self.featureBytes = featureBytes
        self.physicalIDEquals = physicalIDEquals
    }

    var vendorID: Int? { Int(vendorId, radix: 16) }
    var productID: Int? {
        productId == "*" ? nil : Int(productId, radix: 16)
    }

    func matches(_ context: HIDMatchContext) -> Bool {
        guard vendorID == context.vendorID else {
            return false
        }
        if productId != "*", productID != context.productID {
            return false
        }
        if let usagePage,
           Int(usagePage, radix: 16) != Int(context.usagePage) {
            return false
        }
        if let usage, Int(usage, radix: 16) != Int(context.usage) {
            return false
        }
        if let inputBytes, inputBytes != Int(context.inputBytes) {
            return false
        }
        if let outputBytes, outputBytes != Int(context.outputBytes) {
            return false
        }
        if let productNameContains,
           !context.productName.localizedCaseInsensitiveContains(productNameContains) {
            return false
        }
        if let productNameEquals,
           context.productName.compare(
            productNameEquals, options: .caseInsensitive) != .orderedSame {
            return false
        }
        if let interfaceNumber, interfaceNumber != context.interfaceNumber {
            return false
        }
        if let locationID, locationID != context.locationID {
            return false
        }
        if let featureBytes, featureBytes != Int(context.featureBytes) {
            return false
        }
        if let physicalIDEquals, physicalIDEquals != context.physicalID {
            return false
        }
        return true
    }

    var validationFingerprint: String {
        var parts = [String]()
        parts.append(vendorId.lowercased())
        parts.append(productId.lowercased())
        parts.append(usagePage?.lowercased() ?? "")
        parts.append(usage?.lowercased() ?? "")
        parts.append(inputBytes?.description ?? "")
        parts.append(outputBytes?.description ?? "")
        parts.append(productNameContains?.lowercased() ?? "")
        parts.append(productNameEquals?.lowercased() ?? "")
        parts.append(interfaceNumber?.description ?? "")
        parts.append(locationID?.description ?? "")
        parts.append(featureBytes?.description ?? "")
        parts.append(physicalIDEquals?.lowercased() ?? "")
        return parts.joined(separator: "|")
    }
}

struct ProtocolDeviceDefinition: Codable, Identifiable, Sendable {
    let id: String
    let adapter: ProtocolAdapterID
    let name: String
    let kind: DeviceKind
    let verificationLevel: VerificationLevel
    let match: ProtocolDeviceMatch
    let evidenceReference: String
    let unverified: [String]
    let mergeGroup: String?

    init(
        id: String,
        adapter: ProtocolAdapterID,
        name: String,
        kind: DeviceKind,
        verificationLevel: VerificationLevel,
        match: ProtocolDeviceMatch,
        evidenceReference: String = "",
        unverified: [String] = [],
        mergeGroup: String? = nil
    ) {
        self.id = id
        self.adapter = adapter
        self.name = name
        self.kind = kind
        self.verificationLevel = verificationLevel
        self.match = match
        self.evidenceReference = evidenceReference
        self.unverified = unverified
        self.mergeGroup = mergeGroup
    }
}

struct ProtocolPack: Decodable, Sendable {
    let schema: Int
    let version: Int
    let generatedFrom: String
    let devices: [ProtocolDeviceDefinition]
    let disabled: [String]
    var families: [RawFamily]? = nil
}

enum ProtocolPackError: LocalizedError {
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let reason): return reason
        }
    }
}

enum ProtocolPackValidation {
    static func validate(_ pack: ProtocolPack) throws {
        guard pack.schema == 2 || pack.schema == 3 else {
            throw ProtocolPackError.invalid("不支持的协议包 schema")
        }
        guard pack.schema == 3 || pack.families == nil else {
            throw ProtocolPackError.invalid("协议包 schema 与声明式协议不匹配")
        }
        guard (1...2_000).contains(pack.devices.count) else {
            throw ProtocolPackError.invalid("协议包设备数量异常")
        }
        guard pack.generatedFrom.count <= 200 else {
            throw ProtocolPackError.invalid("协议包来源字段过长")
        }

        var ids = Set<String>()
        var matches = Set<String>()
        for device in pack.devices {
            guard !device.id.isEmpty, device.id.count <= 80,
                  ids.insert(device.id).inserted else {
                throw ProtocolPackError.invalid("协议包包含空或重复的设备 ID")
            }
            guard device.name.count <= 80 else {
                throw ProtocolPackError.invalid("设备名称过长")
            }
            guard !device.evidenceReference.isEmpty,
                  device.evidenceReference.count <= 200 else {
                throw ProtocolPackError.invalid("设备缺少证据来源")
            }
            guard device.unverified.count <= 16,
                  device.unverified.allSatisfy({
                    !$0.isEmpty && $0.count <= 120
                  }) else {
                throw ProtocolPackError.invalid("未验证项格式错误")
            }
            guard isHexID(device.match.vendorId),
                  device.match.productId == "*"
                    || isHexID(device.match.productId) else {
                throw ProtocolPackError.invalid("VID/PID 格式错误")
            }
            if let page = device.match.usagePage, !isHexID(page) {
                throw ProtocolPackError.invalid("usagePage 格式错误")
            }
            if let usage = device.match.usage, !isHexID(usage) {
                throw ProtocolPackError.invalid("usage 格式错误")
            }
            if let input = device.match.inputBytes, !(1...4_096).contains(input) {
                throw ProtocolPackError.invalid("输入报告长度异常")
            }
            if let output = device.match.outputBytes, !(1...4_096).contains(output) {
                throw ProtocolPackError.invalid("输出报告长度异常")
            }
            if let product = device.match.productNameContains, product.count > 80 {
                throw ProtocolPackError.invalid("产品名匹配字段过长")
            }
            if let product = device.match.productNameEquals, product.count > 80 {
                throw ProtocolPackError.invalid("精确产品名匹配字段过长")
            }
            if let interface = device.match.interfaceNumber,
               !(0...255).contains(interface) {
                throw ProtocolPackError.invalid("interfaceNumber 异常")
            }
            if let feature = device.match.featureBytes,
               !(1...4_096).contains(feature) {
                throw ProtocolPackError.invalid("Feature Report 长度异常")
            }
            if let physical = device.match.physicalIDEquals, physical.count > 80 {
                throw ProtocolPackError.invalid("physical ID 匹配字段过长")
            }
            let fingerprint = device.match.validationFingerprint
            guard matches.insert(fingerprint).inserted else {
                throw ProtocolPackError.invalid("协议包包含相同匹配条件")
            }
        }
        guard pack.disabled.allSatisfy({ !$0.isEmpty && $0.count <= 80 }) else {
            throw ProtocolPackError.invalid("禁用设备 ID 格式错误")
        }
        if let families = pack.families {
            guard pack.schema == 3, !families.isEmpty, families.count <= 200 else {
                throw ProtocolPackError.invalid("协议包声明式家族数量异常")
            }
            var familyIDs = Set<String>()
            for family in families {
                let summary = try DeclarativeFamilyValidator.inspect(family)
                guard summary.verificationLevel == .C else {
                    throw ProtocolPackError.invalid("在线协议只能以 C 级接入")
                }
                guard familyIDs.insert(summary.id).inserted else {
                    throw ProtocolPackError.invalid("协议包包含重复的声明式家族 ID")
                }
                for fingerprint in summary.fingerprints {
                    guard matches.insert(fingerprint).inserted else {
                        throw ProtocolPackError.invalid("协议包包含相同匹配条件")
                    }
                }
            }
        }
    }

    private static func isHexID(_ value: String) -> Bool {
        value.count == 4 && value.allSatisfy(\.isHexDigit)
    }
}

enum ProtocolPackUpgradePolicy {
    static func validate(previous: ProtocolPack, candidate: ProtocolPack) throws {
        let old = Dictionary(
            uniqueKeysWithValues: previous.devices.map { ($0.id, $0) })
        for device in candidate.devices {
            guard let existing = old[device.id] else {
                guard device.verificationLevel == .C else {
                    throw ProtocolPackError.invalid(
                        "新增设备必须以 C 级验证接入")
                }
                continue
            }
            guard device.verificationLevel.rank <= existing.verificationLevel.rank else {
                throw ProtocolPackError.invalid(
                    "协议包不能自行提升设备验证等级")
            }
        }
    }
}

enum ProtocolPackStore {
    static let cachedURL = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/OneBattery/device-pack.json")

    static var bundledURL: URL? {
        Bundle.main.url(forResource: "device-pack", withExtension: "json")
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/device-pack.json")
    }

    static func loadActive() -> (pack: ProtocolPack, source: String)? {
        let cached = load(cachedURL)
        let bundled = bundledURL.flatMap(load)
        if let cached, cached.pack.version >= (bundled?.pack.version ?? 0) {
            return (cached.pack, "缓存")
        }
        if let bundled {
            return (bundled.pack, "内置")
        }
        return nil
    }

    static func load(_ url: URL) -> (pack: ProtocolPack, data: Data)? {
        guard let data = try? Data(contentsOf: url),
              let pack = try? JSONDecoder().decode(ProtocolPack.self, from: data),
              (try? ProtocolPackValidation.validate(pack)) != nil else {
            return nil
        }
        return (pack, data)
    }

    static func install(_ data: Data) throws -> ProtocolPack {
        let pack = try JSONDecoder().decode(ProtocolPack.self, from: data)
        try ProtocolPackValidation.validate(pack)

        if let current = loadActive()?.pack, pack.version < current.version {
            throw ProtocolPackError.invalid("协议包版本低于当前版本")
        }

        let directory = cachedURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        try data.write(to: cachedURL, options: .atomic)
        return pack
    }
}
