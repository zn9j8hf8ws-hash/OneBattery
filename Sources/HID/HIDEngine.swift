import Foundation
import IOKit.hid

// 专用 HID 线程：设备打开、回调注册、收发都在这条线程自己的 RunLoop 上串行执行。
// RunLoop 无事件时阻塞睡眠，不空转；回调与请求共用同一线程，等待槽无需加锁。
final class HIDWorker {
    static let shared = HIDWorker()

    private final class Box {
        var runLoop: CFRunLoop?
        var source: CFRunLoopSource?
    }

    private let box: Box
    private let thread: Thread

    private init() {
        let box = Box()
        self.box = box
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [box] in
            let loop = CFRunLoopGetCurrent()
            var context = CFRunLoopSourceContext()
            let source = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &context)
            if let source {
                CFRunLoopAddSource(
                    loop, source, CFRunLoopMode.defaultMode)
            }
            box.runLoop = loop
            box.source = source
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "OneBattery.HID"
        thread.qualityOfService = QualityOfService.userInitiated
        self.thread = thread
        thread.start()
        ready.wait()
    }

    /// 在 HID 线程上同步执行；若已在 HID 线程则直接执行，避免自锁。
    func sync<T>(_ block: @escaping () -> T) -> T {
        if Thread.current === thread {
            return block()
        }
        guard let runLoop = box.runLoop else {
            return block()
        }
        let semaphore = DispatchSemaphore(value: 0)
        var result: T?
        CFRunLoopPerformBlock(
            runLoop, CFRunLoopMode.defaultMode.rawValue as CFString
        ) {
            result = block()
            semaphore.signal()
        }
        CFRunLoopWakeUp(runLoop)
        semaphore.wait()
        return result!
    }

    /// 在 HID 线程上排队执行，不等待调用方。
    func async(_ block: @escaping () -> Void) {
        guard let runLoop = box.runLoop else { return }
        CFRunLoopPerformBlock(
            runLoop, CFRunLoopMode.defaultMode.rawValue as CFString
        ) {
            block()
        }
        CFRunLoopWakeUp(runLoop)
    }
}

private let hidPresenceCallback: IOHIDDeviceCallback = {
    context, _, _, _ in
    guard let context else { return }
    Unmanaged<HIDPresenceMonitor>.fromOpaque(context)
        .takeUnretainedValue()
        .deviceTreeChanged()
}

final class HIDPresenceMonitor {
    private let manager: IOHIDManager
    private let onChange: @MainActor () -> Void
    private let runLoop = CFRunLoopGetMain()!
    private let runLoopMode = CFRunLoopMode.defaultMode.rawValue as CFString

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(0))
        IOHIDManagerSetDeviceMatching(manager, nil)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(
            manager, hidPresenceCallback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(
            manager, hidPresenceCallback, context)
        IOHIDManagerScheduleWithRunLoop(manager, runLoop, runLoopMode)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    fileprivate func deviceTreeChanged() {
        Task { @MainActor [onChange] in onChange() }
    }

    deinit {
        IOHIDManagerUnscheduleFromRunLoop(manager, runLoop, runLoopMode)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }
}

enum HIDQueryPolicyEvaluator {
    static func isDue(
        lastAttempt: Date, lastSucceeded: Bool,
        policy: HIDQueryPolicy, now: Date
    ) -> Bool {
        let interval = lastSucceeded
            ? policy.successInterval
            : policy.failureCooldown
        return now.timeIntervalSince(lastAttempt) >= interval
    }
}

final class HIDQueryScheduler {
    static let shared = HIDQueryScheduler()

    private struct Record {
        let lastAttempt: Date
        let lastSucceeded: Bool
    }

    private let lock = NSLock()
    private var records = [String: Record]()

    private init() {}

    func begin(_ key: String, policy: HIDQueryPolicy, now: Date = Date()) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let record = records[key],
           !HIDQueryPolicyEvaluator.isDue(
            lastAttempt: record.lastAttempt,
            lastSucceeded: record.lastSucceeded,
            policy: policy,
            now: now) {
            return false
        }
        records[key] = Record(lastAttempt: now, lastSucceeded: false)
        return true
    }

    func finish(_ key: String, succeeded: Bool, now: Date = Date()) {
        lock.lock()
        records[key] = Record(lastAttempt: now, lastSucceeded: succeeded)
        lock.unlock()
    }

    func invalidateAll() {
        lock.lock()
        records.removeAll()
        lock.unlock()
    }
}

// 通用 HID 发现：枚举全部 HID 接口，按规则注册表识别可读设备。
// 识别不了的设备不返回（按需求隐藏），不写死任何型号。
enum HIDDiscovery {
    private struct CachedEnumeration {
        let manager: IOHIDManager
        let entries: [Entry]
    }

    struct Present {
        let vendorID: Int
        let productID: Int
        let stableKey: String
    }

    // 在场检测：返回当前已知（有读取规则）的 2.4G/USB 设备键
    static func present() -> [Present] {
        enumerate().map { Present(vendorID: $0.vid, productID: $0.pid,
                                  stableKey: $0.stableKey) }
    }

    // 读取全部已知设备电量。设备会话常驻，不随每轮刷新重建。
    static func read() -> [DeviceReading] {
        HIDWorker.shared.sync {
            var readings = [DeviceReading]()
            for entry in enumerate() {
                let key = ObjectIdentifier(entry.device)
                let probe: HIDProbe
                if let existing = probes[key] {
                    probe = existing
                } else {
                    probe = HIDProbe(
                        device: entry.device, rule: entry.rule,
                        stableKey: entry.stableKey,
                        productName: entry.productName)
                    probes[key] = probe
                }
                readings.append(contentsOf: probe.runAll())
            }
            return readings
        }
    }

    static func invalidateCache() {
        HIDWorker.shared.async {
            let closing = probes
            probes.removeAll()
            for (_, probe) in closing {
                probe.teardown()
            }
            // 退役会话与缓冲区保留到进程结束：注销之后仍可能有在途回调持有旧上下文指针。
            retiredProbes.append(contentsOf: closing.values)
            cacheLock.lock()
            cache = nil
            cacheLock.unlock()
        }
    }

    private struct Entry {
        let device: IOHIDDevice
        let rule: HIDProtocol
        let vid: Int
        let pid: Int
        let stableKey: String
        let productName: String
    }

    private static let cacheLock = NSLock()
    private static var cache: CachedEnumeration?
    // 只在 HID 线程上访问，无需加锁。
    private static var probes: [ObjectIdentifier: HIDProbe] = [:]
    private static var retiredProbes: [HIDProbe] = []
    private static func enumerate() -> [Entry] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cache {
            return cache.entries
        }

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(0))
        IOHIDManagerSetDeviceMatching(manager, nil)

        guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {
            return []
        }

        // 同一接收器的多个集合共享卡片；型号相同但物理位置不同的设备分别保留。
        var seenKeys = Set<String>()
        var entries = [Entry]()

        for d in set.sorted(by: { deviceSortKey($0) < deviceSortKey($1) }) {
            let vid = intProperty(d, key: kIOHIDVendorIDKey)
            let pid = intProperty(d, key: kIOHIDProductIDKey)
            let page = uint32Property(d, key: kIOHIDPrimaryUsagePageKey)
            let usage = uint32Property(d, key: kIOHIDPrimaryUsageKey)
            let inLen = uint32Property(d, key: kIOHIDMaxInputReportSizeKey)
            let outLen = uint32Property(d, key: kIOHIDMaxOutputReportSizeKey)
            let featureLen = uint32Property(d, key: kIOHIDMaxFeatureReportSizeKey)
            let productName = stringProperty(d, key: kIOHIDProductKey)
            let interfaceNumber = optionalIntProperty(d, key: "InterfaceNumber")
            let locationID = optionalIntProperty(d, key: kIOHIDLocationIDKey)
            let physicalID = physicalParentID(d)

            let context = HIDMatchContext(
                vendorID: vid, productID: pid, usagePage: page, usage: usage,
                inputBytes: inLen, outputBytes: outLen, productName: productName,
                interfaceNumber: interfaceNumber, locationID: locationID,
                featureBytes: featureLen, physicalID: physicalID)
            let matches = HIDRuleRegistry.rules(context)
            guard matches.count == 1 else { continue }
            let rule = matches[0]

            let key = stableKey(
                device: d, vendorID: vid, productID: pid, productName: productName)
            if seenKeys.contains(key) { continue }
            seenKeys.insert(key)

            entries.append(Entry(device: d, rule: rule, vid: vid, pid: pid,
                                 stableKey: key, productName: productName))
        }
        cache = CachedEnumeration(
            manager: manager,
            entries: entries)
        return entries
    }

    static func physicalParentID(_ device: IOHIDDevice) -> String? {
        var entry = IOHIDDeviceGetService(device)
        guard entry != 0 else { return nil }
        var ownsEntry = false
        defer {
            if ownsEntry {
                IOObjectRelease(entry)
            }
        }
        for _ in 0..<8 {
            var parent: io_service_t = 0
            guard IORegistryEntryGetParentEntry(
                entry, kIOServicePlane, &parent) == KERN_SUCCESS else {
                return nil
            }
            if ownsEntry {
                IOObjectRelease(entry)
            }
            entry = parent
            ownsEntry = true
            var registryID: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(
                entry, &registryID) == KERN_SUCCESS {
                return String(format: "io-%016llx", registryID)
            }
        }
        return nil
    }

    private static func stableKey(device: IOHIDDevice, vendorID: Int,
                                  productID: Int, productName: String) -> String {
        let serial = stringProperty(device, key: kIOHIDSerialNumberKey)
        let location = intProperty(device, key: kIOHIDLocationIDKey)
        let unique = stringProperty(device, key: kIOHIDUniqueIDKey)
        let identity: String
        if !serial.isEmpty {
            identity = serial
        } else if location != 0 {
            identity = String(format: "%08x", location)
        } else if !unique.isEmpty {
            identity = unique
        } else {
            identity = productName
        }
        let safeIdentity = identity.lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." }
        return String(format: "hid-%04x%04x-%@", vendorID, productID, safeIdentity)
    }

    private static func deviceSortKey(_ device: IOHIDDevice) -> String {
        [
            stringProperty(device, key: kIOHIDProductKey),
            intProperty(device, key: kIOHIDLocationIDKey).description,
            stringProperty(device, key: kIOHIDSerialNumberKey),
        ].joined(separator: "|")
    }

    private static func intProperty(_ d: IOHIDDevice, key: String) -> Int {
        (IOHIDDeviceGetProperty(d, key as CFString) as? NSNumber)?.intValue ?? 0
    }

    private static func uint32Property(_ d: IOHIDDevice, key: String) -> UInt32 {
        var v: UInt32 = 0
        if let prop = IOHIDDeviceGetProperty(d, key as CFString) as? NSNumber {
            v = prop.uint32Value
        }
        return v
    }

    private static func optionalIntProperty(_ d: IOHIDDevice, key: String) -> Int? {
        (IOHIDDeviceGetProperty(d, key as CFString) as? NSNumber)?.intValue
    }

    private static func stringProperty(_ d: IOHIDDevice, key: String) -> String {
        let prop = IOHIDDeviceGetProperty(d, key as CFString)
        if let value = prop as? String { return value }
        if let value = prop as? NSNumber { return value.stringValue }
        return ""
    }
}

// 单个已知设备的 HID 收发读取
private final class HIDProbe {
    private let target: IOHIDDevice
    private let rule: HIDProtocol
    private let stableKey: String
    private let productName: String
    // 回调会长期持有这块地址并往里写数据，生命周期必须覆盖整个会话。
    private static let inputBufferSize = 1024
    private let inputBuffer = UnsafeMutablePointer<UInt8>.allocate(
        capacity: HIDProbe.inputBufferSize)

    // 以下状态只在 HID 线程上访问，天然串行。
    private var prepared = false
    private var closed = false
    private var generation: UInt64 = 0
    private var pending: PendingRequest?

    private struct PendingRequest {
        let generation: UInt64
        let inputReportID: UInt32?
        let sentAt: UInt64
        var reply: [UInt8]?
    }

    init(
        device: IOHIDDevice, rule: HIDProtocol,
        stableKey: String, productName: String
    ) {
        self.target = device
        self.rule = rule
        self.stableKey = stableKey
        self.productName = productName
    }

    deinit {
        inputBuffer.deallocate()
    }

    // 打开连接、注册回调、挂到 HID 线程的 RunLoop，整个设备会话只做一次。
    private func prepare() -> Bool {
        if prepared { return !closed }
        guard !closed else { return false }
        let openResult = IOHIDDeviceOpen(
            target, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else { return false }

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportWithTimeStampCallback(
            target, inputBuffer, HIDProbe.inputBufferSize,
            { ctxPtr, result, _, type, reportID, report, length, timeStamp in
                guard let ctxPtr, result == kIOReturnSuccess,
                      type == kIOHIDReportTypeInput else { return }
                Unmanaged<HIDProbe>.fromOpaque(ctxPtr).takeUnretainedValue()
                    .handleInput(
                        reportID: reportID, report: report,
                        length: length, timeStamp: timeStamp)
            }, context)
        IOHIDDeviceScheduleWithRunLoop(
            target, CFRunLoopGetCurrent(),
            CFRunLoopMode.defaultMode.rawValue as CFString)
        prepared = true
        return true
    }

    // 注销回调、解除挂载、关闭连接。缓冲区和对象不在此处释放：
    // 注销返回时可能仍有在途回调持有旧上下文指针。
    func teardown() {
        guard prepared, !closed else {
            closed = true
            pending = nil
            return
        }
        closed = true
        pending = nil
        IOHIDDeviceRegisterInputReportWithTimeStampCallback(
            target, inputBuffer, HIDProbe.inputBufferSize, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(
            target, CFRunLoopGetCurrent(),
            CFRunLoopMode.defaultMode.rawValue as CFString)
        IOHIDDeviceClose(target, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    func runAll() -> [DeviceReading] {
        guard HIDQueryScheduler.shared.begin(
            stableKey, policy: rule.queryPolicy) else {
            return [DeviceReading(
                id: stableKey, name: rule.displayName,
                level: nil, charging: nil,
                detail: "查询冷却中，显示上次读数", ok: false,
                kind: rule.kind, transport: "2.4G/USB",
                source: .hid, state: .stale,
                failureReason: .cooldown)]
        }

        guard prepare() else {
            HIDQueryScheduler.shared.finish(stableKey, succeeded: false)
            return [DeviceReading(id: stableKey, name: rule.displayName,
                                 level: nil, charging: nil,
                                 detail: "接口被占用，请关闭对应 HUB 后刷新", ok: false,
                                 kind: rule.kind, transport: "2.4G/USB",
                                 source: .hid, state: .offline,
                                 failureReason: .interfaceBusy)]
        }

        let io = HIDDeviceIO(
            exchange: { [weak self] payload, reportID, timeout in
                self?.exchange(payload, reportID: reportID, timeout: timeout)
            },
            transferFrame: { [weak self] payload, outputID, inputID, timeout in
                self?.transferFrame(
                    payload, outputID: outputID,
                    inputID: inputID, timeout: timeout)
            },
            readInputFrame: { [weak self] reportID, timeout in
                self?.readInputFrame(reportID: reportID, timeout: timeout)
            },
            getFeature: { [weak self] reportID, length in
                self?.getFeature(reportID: reportID, length: length)
            },
            setFeature: { [weak self] payload, reportID in
                self?.setFeature(payload, reportID: reportID) ?? false
            },
            productName: productName,
            deviceKey: stableKey)
        var readings = rule.readAll(io: io)
        for index in readings.indices {
            if readings[index].id.isEmpty
                || readings[index].id == rule.definition.id {
                readings[index].id = stableKey
            }
            readings[index].source = .hid
            if readings[index].transport.isEmpty {
                readings[index].transport = "2.4G/USB"
            }
            if readings[index].mergeKey == nil {
                readings[index].mergeKey = rule.definition.mergeGroup
            }
        }
        HIDQueryScheduler.shared.finish(
            stableKey,
            succeeded: readings.contains { $0.ok && $0.level != nil })
        return readings
    }

    private func exchange(_ payload: [UInt8], reportID: UInt8,
                          timeout seconds: Double) -> [UInt8]? {
        performOutput(
            payload, outputID: reportID,
            inputID: reportID, timeout: seconds,
            includeInputReportID: false)
    }

    private func transferFrame(
        _ payload: [UInt8],
        outputID: UInt8,
        inputID: UInt8,
        timeout seconds: Double
    ) -> [UInt8]? {
        performOutput(
            payload, outputID: outputID,
            inputID: inputID, timeout: seconds,
            includeInputReportID: true)
    }

    private func performOutput(
        _ payload: [UInt8],
        outputID: UInt8,
        inputID: UInt8,
        timeout seconds: Double,
        includeInputReportID: Bool
    ) -> [UInt8]? {
        guard prepared, !closed else { return nil }
        // 先建立本轮等待状态，再发送，避免回复早于状态初始化。
        let request = beginRequest(
            inputReportID: inputID == 0 ? nil : UInt32(inputID))
        defer { endRequest(request) }
        let result = IOHIDDeviceSetReport(
            target, kIOHIDReportTypeOutput, CFIndex(outputID),
            payload, payload.count)
        guard result == kIOReturnSuccess else { return nil }
        guard let reply = waitForReply(request, timeout: seconds) else {
            return nil
        }
        if includeInputReportID, inputID != 0 {
            return [inputID] + reply
        }
        return reply
    }

    private func readInputFrame(
        reportID: UInt8, timeout seconds: Double
    ) -> [UInt8]? {
        guard prepared, !closed else { return nil }
        let request = beginRequest(
            inputReportID: reportID == 0 ? nil : UInt32(reportID))
        defer { endRequest(request) }
        guard let reply = waitForReply(request, timeout: seconds) else {
            return nil
        }
        if reportID != 0 {
            return [reportID] + reply
        }
        return reply
    }

    private func beginRequest(inputReportID: UInt32?) -> PendingRequest {
        generation &+= 1
        let request = PendingRequest(
            generation: generation,
            inputReportID: inputReportID,
            sentAt: mach_absolute_time(),
            reply: nil)
        pending = request
        return request
    }

    // 原子关闭等待槽：只关闭属于本轮的槽，不误伤更新的请求。
    private func endRequest(_ request: PendingRequest) {
        if pending?.generation == request.generation {
            pending = nil
        }
    }

    private func waitForReply(
        _ request: PendingRequest, timeout seconds: Double
    ) -> [UInt8]? {
        let end = CFAbsoluteTimeGetCurrent() + seconds
        while CFAbsoluteTimeGetCurrent() < end {
            guard pending?.generation == request.generation else {
                return nil
            }
            if let reply = pending?.reply {
                return reply
            }
            CFRunLoopRunInMode(CFRunLoopMode.defaultMode, 0.05, true)
        }
        return nil
    }

    private func setFeature(_ payload: [UInt8], reportID: UInt8) -> Bool {
        IOHIDDeviceSetReport(
            target, kIOHIDReportTypeFeature, CFIndex(reportID),
            payload, payload.count) == kIOReturnSuccess
    }

    private func getFeature(reportID: UInt8, length: Int) -> [UInt8]? {
        guard length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        var reportLength = CFIndex(length)
        let result = IOHIDDeviceGetReport(
            target, kIOHIDReportTypeFeature, CFIndex(reportID),
            &buffer, &reportLength)
        guard result == kIOReturnSuccess, reportLength > 0 else { return nil }
        return Array(buffer.prefix(Int(reportLength)))
    }

    private func handleInput(
        reportID: UInt32,
        report: UnsafeMutablePointer<UInt8>,
        length: CFIndex,
        timeStamp: UInt64
    ) {
        guard length > 0, let request = pending, request.reply == nil else {
            return
        }
        if let expected = request.inputReportID, reportID != expected {
            return
        }
        // 时间戳早于本轮请求发送时刻的报告属于上一轮，丢弃。
        if timeStamp != 0, timeStamp < request.sentAt { return }
        pending?.reply = Array(
            UnsafeBufferPointer(start: report, count: Int(length)))
    }
}
