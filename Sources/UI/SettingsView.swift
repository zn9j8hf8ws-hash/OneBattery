import SwiftUI
import ServiceManagement
import UserNotifications
import AppKit

enum LayoutKind: String, CaseIterable, Identifiable {
    case card, ring, bar, grid
    var id: String { rawValue }
    var label: String {
        switch self {
        case .card: return "卡片"
        case .ring: return "环形"
        case .bar: return "电量条"
        case .grid: return "网格"
        }
    }
    var icon: String {
        switch self {
        case .card: return "rectangle.grid.1x2"
        case .ring: return "circle.lefthalf.filled"
        case .bar: return "chart.bar.fill"
        case .grid: return "square.grid.2x2"
        }
    }
}

enum RefreshInterval: Int, CaseIterable, Identifiable {
    case halfHour = 1800
    case oneHour = 3600
    case twoHours = 7200
    case sixHours = 21600
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .halfHour: return "30 分钟"
        case .oneHour: return "1 小时"
        case .twoHours: return "2 小时"
        case .sixHours: return "6 小时"
        }
    }
}

enum ThemeKind: String, CaseIterable, Identifiable {
    case automatic, light, dark, contrast
    var id: String { rawValue }
    var label: String {
        switch self {
        case .automatic: return "自动跟随"
        case .light: return "浅色"
        case .dark: return "深色"
        case .contrast: return "高对比"
        }
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    @Published var launchAtLogin: Bool {
        didSet {
            defaults.set(launchAtLogin, forKey: Keys.launch)
            guard !isApplyingLoginItem else { return }
            applyLoginItem()
        }
    }
    @Published var lowBatteryAlert: Bool {
        didSet { defaults.set(lowBatteryAlert, forKey: Keys.lowAlert) }
    }
    @Published var lowBatteryThreshold: Int {
        didSet { defaults.set(lowBatteryThreshold, forKey: Keys.lowThreshold) }
    }
    @Published var layout: LayoutKind {
        didSet { defaults.set(layout.rawValue, forKey: Keys.layout) }
    }
    @Published var theme: ThemeKind {
        didSet { defaults.set(theme.rawValue, forKey: Keys.theme) }
    }
    @Published var refreshInterval: RefreshInterval {
        didSet { defaults.set(refreshInterval.rawValue, forKey: Keys.refresh) }
    }
    @Published var backgroundPolling: Bool {
        didSet { defaults.set(backgroundPolling, forKey: Keys.backgroundPolling) }
    }
    @Published var showMenuBarPercentage: Bool {
        didSet {
            defaults.set(showMenuBarPercentage, forKey: Keys.showMenuBarPercentage)
        }
    }
    @Published var quietHoursEnabled: Bool {
        didSet { defaults.set(quietHoursEnabled, forKey: Keys.quietHoursEnabled) }
    }
    @Published var quietStartMinutes: Int {
        didSet { defaults.set(quietStartMinutes, forKey: Keys.quietStartMinutes) }
    }
    @Published var quietEndMinutes: Int {
        didSet { defaults.set(quietEndMinutes, forKey: Keys.quietEndMinutes) }
    }
    @Published private(set) var loginItemError: String?
    @Published private(set) var notificationAuthorization =
        UNAuthorizationStatus.notDetermined

    private let defaults = UserDefaults.standard
    private var isApplyingLoginItem = false

    private enum Keys {
        static let launch = "ob.launchAtLogin"
        static let lowAlert = "ob.lowBatteryAlert"
        static let lowThreshold = "ob.lowThreshold"
        static let layout = "ob.layout"
        static let theme = "ob.theme"
        static let refresh = "ob.refreshInterval"
        static let backgroundPolling = "ob.backgroundPolling"
        static let showMenuBarPercentage = "ob.showMenuBarPercentage"
        static let quietHoursEnabled = "ob.quietHoursEnabled"
        static let quietStartMinutes = "ob.quietStartMinutes"
        static let quietEndMinutes = "ob.quietEndMinutes"
    }

    init() {
        defaults.register(defaults: [
            Keys.launch: false,
            Keys.lowAlert: true,
            Keys.lowThreshold: 20,
            Keys.layout: LayoutKind.card.rawValue,
            Keys.theme: ThemeKind.automatic.rawValue,
            Keys.refresh: RefreshInterval.oneHour.rawValue,
            Keys.backgroundPolling: true,
            Keys.showMenuBarPercentage: true,
            Keys.quietHoursEnabled: true,
            Keys.quietStartMinutes: 20 * 60,
            Keys.quietEndMinutes: 9 * 60,
        ])
        launchAtLogin = defaults.bool(forKey: Keys.launch)
        lowBatteryAlert = defaults.bool(forKey: Keys.lowAlert)
        lowBatteryThreshold = defaults.integer(forKey: Keys.lowThreshold)
        layout = LayoutKind(rawValue: defaults.string(forKey: Keys.layout) ?? "") ?? .card
        theme = ThemeKind(rawValue: defaults.string(forKey: Keys.theme) ?? "") ?? .automatic
        refreshInterval = RefreshInterval(rawValue: defaults.integer(forKey: Keys.refresh))
            ?? .oneHour
        backgroundPolling = defaults.bool(forKey: Keys.backgroundPolling)
        showMenuBarPercentage = defaults.bool(forKey: Keys.showMenuBarPercentage)
        quietHoursEnabled = defaults.bool(forKey: Keys.quietHoursEnabled)
        quietStartMinutes = defaults.integer(forKey: Keys.quietStartMinutes)
        quietEndMinutes = defaults.integer(forKey: Keys.quietEndMinutes)
    }

    private func applyLoginItem() {
        let desired = launchAtLogin
        let service = SMAppService.mainApp
        do {
            if desired {
                try service.register()
            } else {
                try service.unregister()
            }
            loginItemError = nil
        } catch {
            isApplyingLoginItem = true
            launchAtLogin = !desired
            isApplyingLoginItem = false
            loginItemError = desired
                ? "系统未允许注册开机启动"
                : "系统未能关闭开机启动"
        }
    }

    func isQuietHours(at date: Date = Date()) -> Bool {
        guard quietHoursEnabled else { return false }
        return QuietHoursRule.isActive(
            now: date, startMinute: quietStartMinutes, endMinute: quietEndMinutes)
    }

    func refreshNotificationAuthorization() {
        UNUserNotificationCenter.current().getNotificationSettings { status in
            Task { @MainActor in
                self.notificationAuthorization = status.authorizationStatus
            }
        }
    }

    var notificationStatusLabel: String {
        switch notificationAuthorization {
        case .authorized: return "已允许"
        case .denied: return "已拒绝"
        case .provisional, .ephemeral: return "临时允许"
        case .notDetermined: return "尚未请求"
        @unknown default: return "未知"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: DeviceStore
    @ObservedObject var settings: SettingsStore
    var onDone: () -> Void
    @State private var diagnosticResult: String?
    @State private var diagnosticURL: URL?
    @State private var packResult: String?
    @State private var checkingPack = false
    @State private var showClearConfirmation = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("设置")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("关闭") { onDone() }
                    .keyboardShortcut(.defaultAction)
            }
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    generalSection
                    batterySection
                    notificationSection
                    maintenanceSection
                    aboutSection
                }
                .padding(16)
            }
        }
        .frame(width: 330, height: 620)
        .onAppear {
            settings.refreshNotificationAuthorization()
        }
        .alert("清除电量和续航历史？", isPresented: $showClearConfirmation) {
            Button("清除", role: .destructive) {
                store.clearHistoryAndCache()
                diagnosticResult = "历史、放电阶段和缓存已清除"
                diagnosticURL = nil
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前设备卡片会保留，但历史趋势、放电阶段和续航预测将被删除。")
        }
    }

    private var generalSection: some View {
        section("通用") {
            Toggle("开机自动启动 OneBattery", isOn: $settings.launchAtLogin)
                .font(.system(size: 12))
            Toggle("在菜单栏显示最低电量", isOn: $settings.showMenuBarPercentage)
                .font(.system(size: 12))
            if let error = settings.loginItemError {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
            }
            settingRow("布局") {
                Picker("布局", selection: $settings.layout) {
                    ForEach(LayoutKind.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .accessibilityLabel("布局")
                .frame(width: 130)
            }
            settingRow("配色") {
                Picker("配色", selection: $settings.theme) {
                    ForEach(ThemeKind.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .accessibilityLabel("配色")
                .frame(width: 130)
            }
        }
    }

    private var batterySection: some View {
        section("电量读取") {
            Toggle("后台自动读取", isOn: $settings.backgroundPolling)
                .font(.system(size: 12))
            if !settings.backgroundPolling {
                Text("仅在启动、重连和手动刷新时读取")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            settingRow("电量刷新") {
                Picker("电量刷新", selection: $settings.refreshInterval) {
                    ForEach(RefreshInterval.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .accessibilityLabel("电量刷新间隔")
                .frame(width: 130)
                .disabled(!settings.backgroundPolling)
            }
            .opacity(settings.backgroundPolling ? 1 : 0.5)

            Toggle("禁用时段", isOn: $settings.quietHoursEnabled)
                .font(.system(size: 12))
            if settings.quietHoursEnabled {
                HStack(spacing: 8) {
                    Spacer()
                    DatePicker(
                        "开始时间",
                        selection: quietStartBinding,
                        displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .accessibilityLabel("禁用时段开始时间")
                        .frame(width: 82)
                    Text("至")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    DatePicker(
                        "结束时间",
                        selection: quietEndBinding,
                        displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .accessibilityLabel("禁用时段结束时间")
                        .frame(width: 82)
                }
                if settings.quietStartMinutes == settings.quietEndMinutes {
                    Text("开始和结束时间不能相同")
                        .font(.system(size: 10))
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private var notificationSection: some View {
        section("通知") {
            Toggle("低电量通知", isOn: $settings.lowBatteryAlert)
                .font(.system(size: 12))
            if settings.lowBatteryAlert {
                settingRow("低于") {
                    Picker("低电量阈值", selection: $settings.lowBatteryThreshold) {
                        ForEach([10, 15, 20, 30, 40], id: \.self) {
                            Text("\($0)%").tag($0)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel("低电量阈值")
                    .frame(width: 90)
                }
                HStack {
                    Text("通知权限")
                        .font(.system(size: 11))
                    Spacer()
                    Text(settings.notificationStatusLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Button("测试通知") {
                        NotificationTester.send()
                        Task {
                            try? await Task.sleep(nanoseconds: 800_000_000)
                            settings.refreshNotificationAuthorization()
                        }
                    }
                    Spacer()
                    if settings.notificationAuthorization == .denied {
                        Button("打开系统通知设置") {
                            if let url = URL(
                                string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            }
        }
    }

    private var maintenanceSection: some View {
        section("数据与维护") {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("诊断导出")
                        .font(.system(size: 12))
                    if let result = diagnosticResult {
                        Text(result)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
                if diagnosticURL != nil {
                    Button("显示") {
                        if let diagnosticURL {
                            NSWorkspace.shared.activateFileViewerSelecting([diagnosticURL])
                        }
                    }
                }
                Button("导出") {
                    if let url = DiagnosticExporter.export() {
                        diagnosticURL = url
                        diagnosticResult = "已保存到 \(url.path)"
                    } else {
                        diagnosticURL = nil
                        diagnosticResult = "导出失败"
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("设备协议库")
                        .font(.system(size: 12))
                    Spacer()
                    Button(checkingPack ? "同步中" : "检查更新") {
                        checkingPack = true
                        Task {
                            let status = await DevicePackUpdater.checkAndInstall()
                            checkingPack = false
                            switch status {
                            case .upToDate(let version):
                                packResult = "已是最新 v\(version)"
                            case .installed(let version, let devices):
                                packResult = "已更新到 v\(version)，共 \(devices) 个设备"
                            case .unavailable(let reason):
                                packResult = reason
                            case .failed(let reason):
                                packResult = "更新失败：\(reason)"
                            }
                        }
                    }
                    .disabled(checkingPack || !DevicePackUpdateConfig.isConfigured)
                }
                Text("v\(HIDRuleRegistry.currentPack.version) · "
                     + "\(HIDRuleRegistry.currentPack.devices.count) 个设备 · "
                     + HIDRuleRegistry.currentSource)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                if !DevicePackUpdateConfig.isConfigured {
                    Text("未配置协议库更新源")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                if let packResult {
                    Text(packResult)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Button("清除电量与续航历史…", role: .destructive) {
                showClearConfirmation = true
            }
        }
    }

    private var aboutSection: some View {
        section("关于") {
            HStack {
                Text("OneBattery")
                Spacer()
                Text(Bundle.main.object(
                    forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.1")
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 11))
            HStack(spacing: 12) {
                if let licenseURL = Bundle.main.url(
                    forResource: "LICENSE", withExtension: "txt") {
                    Button("AGPL 许可证") {
                        NSWorkspace.shared.open(licenseURL)
                    }
                }
                if let sourceURL = URL(
                    string: "https://github.com/zn9j8hf8ws-hash/OneBattery") {
                    Link("源代码", destination: sourceURL)
                }
            }
            .font(.system(size: 11))
            Text("构建 \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-")")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
        }
    }

    private func section<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
            content()
        }
    }

    private func settingRow<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
            Spacer()
            content()
        }
    }

    private var quietStartBinding: Binding<Date> {
        Binding(
            get: { date(minutes: settings.quietStartMinutes) },
            set: { settings.quietStartMinutes = minutes(from: $0) })
    }

    private var quietEndBinding: Binding<Date> {
        Binding(
            get: { date(minutes: settings.quietEndMinutes) },
            set: { settings.quietEndMinutes = minutes(from: $0) })
    }

    private func date(minutes: Int) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        return calendar.date(byAdding: .minute, value: minutes, to: start) ?? start
    }

    private func minutes(from date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
