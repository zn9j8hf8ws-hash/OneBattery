import SwiftUI
import ServiceManagement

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
        didSet { defaults.set(launchAtLogin, forKey: Keys.launch) ; applyLoginItem() }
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
    @Published var quietHoursEnabled: Bool {
        didSet { defaults.set(quietHoursEnabled, forKey: Keys.quietHoursEnabled) }
    }
    @Published var quietStartMinutes: Int {
        didSet { defaults.set(quietStartMinutes, forKey: Keys.quietStartMinutes) }
    }
    @Published var quietEndMinutes: Int {
        didSet { defaults.set(quietEndMinutes, forKey: Keys.quietEndMinutes) }
    }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let launch = "ob.launchAtLogin"
        static let lowAlert = "ob.lowBatteryAlert"
        static let lowThreshold = "ob.lowThreshold"
        static let layout = "ob.layout"
        static let theme = "ob.theme"
        static let refresh = "ob.refreshInterval"
        static let backgroundPolling = "ob.backgroundPolling"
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
        quietHoursEnabled = defaults.bool(forKey: Keys.quietHoursEnabled)
        quietStartMinutes = defaults.integer(forKey: Keys.quietStartMinutes)
        quietEndMinutes = defaults.integer(forKey: Keys.quietEndMinutes)
    }

    private func applyLoginItem() {
        let service = SMAppService.mainApp
        do {
            if launchAtLogin {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            // 注册失败时回滚开关，不显示假状态
            launchAtLogin = false
        }
    }

    func isQuietHours(at date: Date = Date()) -> Bool {
        guard quietHoursEnabled else { return false }
        return QuietHoursRule.isActive(
            now: date, startMinute: quietStartMinutes, endMinute: quietEndMinutes)
    }
}

struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    var onDone: () -> Void
    @State private var diagnosticResult: String?
    @State private var packResult: String?
    @State private var checkingPack = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("设置")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("完成") { onDone() }
                    .keyboardShortcut(.defaultAction)
            }

            Toggle("开机自动启动 OneBattery", isOn: $settings.launchAtLogin)
                .font(.system(size: 12))

            // 布局
            HStack {
                Text("布局")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $settings.layout) {
                    ForEach(LayoutKind.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .frame(width: 130)
            }

            // 配色
            HStack {
                Text("配色")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $settings.theme) {
                    ForEach(ThemeKind.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .frame(width: 130)
            }

            Toggle("后台自动读取", isOn: $settings.backgroundPolling)
                .font(.system(size: 12))

            HStack {
                Text("电量刷新")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $settings.refreshInterval) {
                    ForEach(RefreshInterval.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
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
                        "",
                        selection: quietStartBinding,
                        displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .frame(width: 82)
                    Text("至")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    DatePicker(
                        "",
                        selection: quietEndBinding,
                        displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .frame(width: 82)
                }
            }

            Divider()

            Toggle("低电量通知", isOn: $settings.lowBatteryAlert)
                .font(.system(size: 12))

            if settings.lowBatteryAlert {
                HStack(spacing: 8) {
                    Text("低于")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $settings.lowBatteryThreshold) {
                        ForEach([10, 15, 20, 30, 40], id: \.self) { v in
                            Text("\(v)%").tag(v)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 90)
                    Spacer()
                    Button("测试") {
                        NotificationTester.send()
                    }
                }
            }

            Divider()

            // 诊断导出
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("诊断导出")
                        .font(.system(size: 12))
                    if let r = diagnosticResult {
                        Text(r)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
                Button("导出") {
                    if let url = DiagnosticExporter.export() {
                        diagnosticResult = "已保存到 \(url.path)"
                    } else {
                        diagnosticResult = "导出失败"
                    }
                }
            }

            Divider()

            // 设备协议库
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("设备协议库")
                        .font(.system(size: 12))
                    Text("v\(HIDRuleRegistry.currentPack.version) · "
                         + "\(HIDRuleRegistry.currentPack.devices.count) 个设备 · "
                         + HIDRuleRegistry.currentSource)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    if let r = packResult {
                        Text(r)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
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
                .disabled(checkingPack)
            }

            Spacer()
        }
        .padding(16)
        .frame(width: 330, height: 620)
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
