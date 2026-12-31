import AppKit
import UserNotifications

let args = CommandLine.arguments

if args.count > 1 && args[1] == "--once" {
    let readings = HIDDiscovery.read()
    for r in readings {
        if r.ok, let level = r.level {
            print("\(r.name): OK \(level)% \(r.detail)")
        } else {
            print("\(r.name): FAIL \(r.detail)")
        }
    }
    exit(0)
}

if args.count > 1 && args[1] == "--backtest" {
    let sessions = BatterySessionStore.savedSessions()
    let withTrajectory = sessions.filter { !($0.points ?? []).isEmpty }.count
    print("历史放电会话：\(sessions.count) 轮（带轨迹 \(withTrajectory) 轮）")
    for item in BatteryBacktest.evaluate(sessions: sessions) {
        if let absMean = item.meanAbsolutePercentError,
           let bias = item.meanSignedPercentError {
            print(String(
                format: "%@：检验 %d 个，平均绝对误差 %.1f%%，平均偏差 %+.1f%%",
                item.algorithm, item.samples, absMean, bias))
        } else {
            print("\(item.algorithm)：暂无足够样本")
        }
    }
    let summary = PredictionLedger.summary()
    if summary.isEmpty {
        print("预测记录：暂无已结算记录")
    }
    for item in summary {
        let low = item.band * BatteryEstimatePolicy.bandWidth
        let high = min(100, low + BatteryEstimatePolicy.bandWidth)
        let errorText = item.meanErrorPercent.map {
            String(format: "%+.1f%%", $0)
        } ?? "--"
        print("区间 \(low)-\(high)%：已结算 \(item.scoredCount) 条，平均偏差 \(errorText)，待验证 \(item.pendingCount) 条")
    }
    exit(0)
}

if args.count > 1 && args[1] == "--nsstatus" {
    let sem = DispatchSemaphore(value: 0)
    UNUserNotificationCenter.current().getNotificationSettings { s in
        print("授权状态:", s.authorizationStatus.rawValue,
              "(0未决定 1拒绝 2允许)")
        sem.signal()
    }
    sem.wait(); exit(0)
}

if args.count > 1 && args[1] == "--notify" {
    let center = UNUserNotificationCenter.current()
    let sem = DispatchSemaphore(value: 0)
    center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
        print("授权结果:", granted)
        if granted {
            let c = UNMutableNotificationContent()
            c.title = "OneBattery 测试通知"
            c.body = "低电量通知链路正常"
            let req = UNNotificationRequest(
                identifier: "ob-test", content: c, trigger: nil)
            center.add(req) { err in print("投递:", err == nil ? "成功" : err!.localizedDescription) }
        }
        sem.signal()
    }
    sem.wait()
    Thread.sleep(forTimeInterval: 1)
    exit(0)
}

if args.count > 1 && args[1] == "--update" {
    let sem = DispatchSemaphore(value: 0)
    Task {
        let s = await UpdateChecker.check()
        switch s {
        case .upToDate(let d): print("最新:", d)
        case .available(let d): print("可更新:", d)
        case .failed(let r): print("失败:", r)
        }
        sem.signal()
    }
    sem.wait()
    exit(0)
}

if args.count > 1 && args[1] == "--diag" {
    if let url = DiagnosticExporter.export() {
        print("诊断已导出:", url.path)
    } else {
        print("导出失败")
    }
    exit(0)
}

if args.count > 1 && args[1] == "--widget-check" {
    print("快照路径:", WidgetSnapshotIO.fileURL.path)
    if let snapshot = WidgetSnapshotIO.load() {
        print("快照设备数:", snapshot.devices.count)
        for device in snapshot.devices {
            print(" -", device.name, device.state, device.level.map { "\($0)%" } ?? "--")
        }
    } else {
        print("快照读取失败")
        exit(1)
    }
    exit(0)
}

if args.count > 1 && args[1] == "--device-pack-status" {
    let pack = HIDRuleRegistry.currentPack
    print("协议库版本:", pack.version)
    print("来源:", HIDRuleRegistry.currentSource)
    print("内置设备数:", pack.devices.count)
    print("声明式协议设备记录数:", DeclarativeFamilyRegistry.shared.deviceCount)
    print("声明式协议家族数:", DeclarativeFamilyRegistry.shared.familyCount)
    print("当前协议设备记录总数:", HIDRuleRegistry.availableDeviceCount)
    print("禁用数:", pack.disabled.count)
    exit(0)
}

if args.count > 2 && args[1] == "--device-pack-validate" {
    let url = URL(fileURLWithPath: args[2])
    do {
        let data = try Data(contentsOf: url)
        let pack = try JSONDecoder().decode(ProtocolPack.self, from: data)
        try ProtocolPackValidation.validate(pack)
        let familyRecords = (pack.families ?? []).reduce(0) { $0 + ($1.devices?.count ?? 0) }
        print("协议包校验通过: v\(pack.version), 设备 \(pack.devices.count), 家族 \(pack.families?.count ?? 0), 家族设备记录 \(familyRecords)")
        exit(0)
    } catch {
        print("协议包校验失败:", error.localizedDescription)
        exit(1)
    }
}

if args.count > 1 && args[1] == "--device-pack-update" {
    let sem = DispatchSemaphore(value: 0)
    Task {
        let status = await DevicePackUpdater.checkAndInstall()
        switch status {
        case .upToDate(let version):
            print("已是最新:", version)
        case .installed(let version, let devices):
            print("已更新:", version, "设备数:", devices)
        case .unavailable(let reason):
            print("不可用:", reason)
        case .failed(let reason):
            print("失败:", reason)
        }
        sem.signal()
    }
    sem.wait()
    exit(0)
}

if args.count > 1 && args[1] == "--catalog" {
    guard let catalog = DeviceCatalog.load() else {
        print("数据库加载失败"); exit(1)
    }
    print("数据库 schema=\(catalog.schemaVersion) native=\(catalog.nativeProfiles.count) "
          + "readers=\(catalog.readers.count) unsupported=\(catalog.unsupported.count)")
    print("上游 commit=\(catalog.upstreamCommit ?? "?") license=\(catalog.upstreamLicense ?? "?")")
    let cases = [
        (0x3554, 0xF503, UInt32(0xFF05), UInt32(0), 17, 17, "VGN F1"),
        (0x3837, 0x3033, UInt32(1), UInt32(0), 64, 64, "K99 V3"),
        (0x373B, 0x1278, UInt32(0xFF02), UInt32(2), 17, 17, "ATK A9 Air"),
    ]
    for c in cases {
        let m = catalog.match(vendorID: c.0, productID: c.1, usagePage: c.2,
                              usage: c.3, inputBytes: c.4, outputBytes: c.5)
        print("--- \(c.6)")
        if let n = m.native { print("  native: \(n.name) [\(n.verificationLevel.rawValue)]") }
        for r in m.readers {
            print("  reader: \(r.name) [\(r.verificationLevel.rawValue)] kinds=\(r.kinds)")
        }
        if m.native == nil && m.readers.isEmpty { print("  无命中") }
    }
    exit(0)
}

if args.count > 1 && args[1] == "--replay" {
    let cases: [(String, HIDProtocol)] = [
        ("vgn_f1", VGNProtocol()),
        ("k99_v3", MCHOSEGLWProtocol()),
    ]
    var failures = 0
    for (fixtureName, rule) in cases {
        guard let fixture = ReplayHarness.load(named: fixtureName) else {
            print("\(fixtureName): 加载失败"); failures += 1; continue
        }
        let r = ReplayHarness.run(rule: rule, fixture: fixture)
        if r.ok, let level = r.level {
            print("\(fixtureName): OK \(level)%\(r.charging == true ? " 充电中" : "") \(r.detail)")
        } else {
            print("\(fixtureName): FAIL \(r.detail)"); failures += 1
        }
    }
    exit(failures == 0 ? 0 : 1)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
