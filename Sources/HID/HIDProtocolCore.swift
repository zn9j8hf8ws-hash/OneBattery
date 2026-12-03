import Foundation

enum DeviceState: String, Codable, Sendable {
    case live
    case stale
    case asleep
    case offline
    case unavailable

    var label: String {
        switch self {
        case .live: return "实时"
        case .stale: return "上次读数"
        case .asleep: return "设备休眠"
        case .offline: return "设备离线"
        case .unavailable: return "暂不可用"
        }
    }
}

enum DeviceSource: String, Codable, Sendable {
    case hid
    case bluetooth
}

enum DeviceFailureReason: String, Codable, Sendable {
    case interfaceBusy
    case cooldown
    case noReply
    case invalidReply
    case notLinked
    case unsupported
}

struct DeviceReading: Codable, Identifiable, Sendable {
    var id: String
    let name: String
    let level: Int?
    let charging: Bool?
    var detail: String
    let ok: Bool
    var kind: DeviceKind = .mouse
    var transport: String = ""
    var source: DeviceSource = .hid
    var state: DeviceState = .live
    var observedAt = Date()
    var historyLevels: [Int] = []
    var mergeKey: String? = nil
    var estimate: BatteryEstimate? = nil
    var failureReason: DeviceFailureReason? = nil
}

typealias ExchangeFn = (_ payload: [UInt8], _ reportID: UInt8, _ timeout: Double) -> [UInt8]?
typealias FrameTransferFn = (
    _ payload: [UInt8],
    _ outputReportID: UInt8,
    _ inputReportID: UInt8,
    _ timeout: Double
) -> [UInt8]?
typealias InputReadFn = (
    _ reportID: UInt8,
    _ timeout: Double
) -> [UInt8]?
typealias FeatureGetFn = (_ reportID: UInt8, _ length: Int) -> [UInt8]?
typealias FeatureSetFn = (_ payload: [UInt8], _ reportID: UInt8) -> Bool

struct HIDDeviceIO {
    let exchange: ExchangeFn
    let transferFrame: FrameTransferFn?
    let readInputFrame: InputReadFn?
    let getFeature: FeatureGetFn?
    let setFeature: FeatureSetFn?
    let productName: String
    let deviceKey: String

    init(
        exchange: @escaping ExchangeFn,
        transferFrame: FrameTransferFn? = nil,
        readInputFrame: InputReadFn? = nil,
        getFeature: FeatureGetFn? = nil,
        setFeature: FeatureSetFn? = nil,
        productName: String = "",
        deviceKey: String = ""
    ) {
        self.exchange = exchange
        self.transferFrame = transferFrame
        self.readInputFrame = readInputFrame
        self.getFeature = getFeature
        self.setFeature = setFeature
        self.productName = productName
        self.deviceKey = deviceKey
    }
}

struct HIDQueryPolicy: Sendable {
    let successInterval: TimeInterval
    let failureCooldown: TimeInterval

    static let standard = HIDQueryPolicy(
        successInterval: 60,
        failureCooldown: 60)
}

protocol HIDProtocol {
    var definition: ProtocolDeviceDefinition { get }
    var queryPolicy: HIDQueryPolicy { get }
    func read(exchange: ExchangeFn) -> DeviceReading
    func read(io: HIDDeviceIO) -> DeviceReading
    func readAll(io: HIDDeviceIO) -> [DeviceReading]
}

extension HIDProtocol {
    var displayName: String { definition.name }
    var kind: DeviceKind { definition.kind }
    var queryPolicy: HIDQueryPolicy { .standard }

    func read(io: HIDDeviceIO) -> DeviceReading {
        read(exchange: io.exchange)
    }

    func readAll(io: HIDDeviceIO) -> [DeviceReading] {
        [read(io: io)]
    }

    func matches(_ context: HIDMatchContext) -> Bool {
        definition.match.matches(context)
    }
}
