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
    @State private var diagnosticResult: String?
    @State private var diagnosticURL: URL?
    @State private var packResult: String?
    @State private var packProgress: Double = 0
    @State private var packStage: String = ""
    @State private var checkingPack = false
    @State private var showClearConfirmation = false
    @State private var revealUpdateCard = false
    @ObservedObject private var updater = AppUpdateManager.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("设置")
                    .font(.system(size: 15, weight: .semibold))
            }
            Divider()

            ScrollViewReader { proxy in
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
                .onReceive(updater.$aboutRequestToken.dropFirst()) { _ in
                    _ = updater.consumePendingAboutScroll()
                    revealUpdateCard = true
                    scrollToUpdateCard(proxy)
                }
                .onAppear {
                    guard updater.consumePendingAboutScroll() else { return }
                    revealUpdateCard = true
                    DispatchQueue.main.async {
                        scrollToUpdateCard(proxy)
                    }
                }
                .onChange(of: updater.phase) { _, phase in
                    guard revealUpdateCard else { return }
                    switch phase {
                    case .available, .upToDate, .failed:
                        scrollToUpdateCard(proxy)
                        revealUpdateCard = false
                    default:
                        break
                    }
                }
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

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("设备协议库")
                        .font(.system(size: 12))
                    Spacer()
                    Button(checkingPack
                           ? "更新中 \(Int((packProgress * 100).rounded()))%"
                           : "检查更新") {
                        checkingPack = true
                        packProgress = 0
                        packStage = "正在准备更新"
                        packResult = nil
                        Task {
                            let status = await DevicePackUpdater.checkAndInstall { progress in
                                packProgress = progress.fraction
                                packStage = progress.stage
                            }
                            checkingPack = false
                            switch status {
                            case .upToDate(let version):
                                packProgress = 1
                                packStage = "已是最新"
                                packResult = "已是最新 v\(version)"
                            case .installed(let version, let devices):
                                packProgress = 1
                                packStage = "更新完成"
                                packResult = "已更新到 v\(version)，共 \(devices) 个协议设备记录"
                            case .unavailable(let reason):
                                packProgress = 0
                                packStage = ""
                                packResult = reason
                            case .failed(let reason):
                                packProgress = 0
                                packStage = ""
                                packResult = "更新失败：\(reason)"
                            }
                        }
                    }
                    .disabled(checkingPack)
                }
                Text("v\(HIDRuleRegistry.currentPack.version) · "
                     + "\(HIDRuleRegistry.availableDeviceCount) 个协议设备记录 · "
                     + HIDRuleRegistry.currentSource)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                if checkingPack || packProgress > 0 {
                    VStack(alignment: .leading, spacing: 2) {
                        ProgressView(value: min(max(packProgress, 0), 1))
                            .progressViewStyle(.linear)
                        Text("\(packStage) · \(Int((packProgress * 100).rounded()))%")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                if !DevicePackUpdateConfig.isConfigured {
                    Text("未配置协议库更新源")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                if let packResult {
                    Text(packResult)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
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
                    forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.2.0")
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
            Divider()
            softwareUpdateContent
                .id("obUpdateCard")
        }
    }

    private func scrollToUpdateCard(_ proxy: ScrollViewProxy) {
        withAnimation(.easeInOut(duration: 0.2)) {
            proxy.scrollTo("obUpdateCard", anchor: .bottom)
        }
    }

    // MARK: - 软件更新

    private var softwareUpdateContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("软件更新")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("当前版本 V\(updater.currentVersion)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.green.opacity(0.12), in: Capsule())
            }
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("检查更新")
                        .font(.system(size: 12, weight: .semibold))
                    Text("检查 GitHub 是否有新版本")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    updater.checkManually()
                } label: {
                    if updater.phase == .checking {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("检查更新")
                    }
                }
                .controlSize(.small)
                .disabled(updater.isBusy || updater.isReadyToInstall)
            }
            HStack {
                Text(lastCheckLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(connectionLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(connectionColor)
            }
            updateResultCard
        }
    }

    private var lastCheckLabel: String {
        if let date = updater.lastCheckDateText {
            return "上次检查：\(date)"
        }
        return "尚未检查"
    }

    private var connectionLabel: String {
        if updater.phase == .checking { return "检查中" }
        switch updater.lastCheckSucceeded {
        case .some(true): return "已连接"
        case .some(false): return "连接失败"
        case .none: return "未检查"
        }
    }

    private var connectionColor: Color {
        switch updater.lastCheckSucceeded {
        case .some(true): return .green
        case .some(false): return .red
        case .none: return .gray
        }
    }

    private func updateBadge(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }

    private func updateCardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(nsColor: .controlBackgroundColor).opacity(0.6),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
    }

    @ViewBuilder
    private var updateResultCard: some View {
        switch updater.phase {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("正在检查 GitHub 更新…")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        case .upToDate:
            updateCardContainer {
                updateBadge("没有更新", color: .green)
                Text("当前已是最新版")
                    .font(.system(size: 13, weight: .semibold))
                Text("当前版本 V\(updater.currentVersion)，暂时不需要更新。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        case .available(let release):
            updateCardContainer {
                updateBadge("发现新版本", color: .blue)
                Text("发现 V\(release.displayVersion)")
                    .font(.system(size: 13, weight: .semibold))
                let notes = AppUpdateManager.plainReleaseNotes(release.notes)
                if notes.isEmpty {
                    Text("发现新版本，可下载并更新。")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else {
                    Text(notes)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(8)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if release.downloadURL == nil {
                    Button {
                        updater.openReleasePage()
                    } label: {
                        Text("打开发布页").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                } else {
                    Button {
                        updater.downloadUpdate()
                    } label: {
                        Text("立即下载更新").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                }
            }
        case .downloading(let release, let progress):
            updateCardContainer {
                updateBadge("正在下载", color: .accentColor)
                Text("正在下载更新 V\(release.displayVersion)")
                    .font(.system(size: 12, weight: .semibold))
                let clamped = min(max(progress, 0), 1)
                ProgressView(value: clamped)
                    .progressViewStyle(.linear)
                HStack {
                    Text("\(Int(clamped * 100))%")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                    Spacer()
                    Text(updater.downloadSizeText)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        case .preparing:
            updateCardContainer {
                updateBadge("下载完成", color: .green)
                Text("正在准备更新…")
                    .font(.system(size: 12, weight: .semibold))
                HStack {
                    Text("100%")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                    Spacer()
                    Text("正在校验并解压安装包…")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        case .ready(let release):
            updateCardContainer {
                updateBadge("下载完成", color: .green)
                Text("可以更新到 V\(release.displayVersion)")
                    .font(.system(size: 12, weight: .semibold))
                HStack {
                    Text("100%")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                    Spacer()
                    Text(updater.downloadSizeText)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Button {
                    updater.installAndRestart()
                } label: {
                    Text("更新并重启").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        case .installing:
            updateCardContainer {
                updateBadge("正在更新", color: .accentColor)
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在安装更新并重启…")
                        .font(.system(size: 11, weight: .medium))
                }
            }
        case .failed(let message):
            updateCardContainer {
                updateBadge("更新失败", color: .red)
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if updater.latestRelease?.downloadURL != nil {
                        Button("重新下载") { updater.downloadUpdate() }
                    }
                    Button("选择已安装包…") { updater.chooseLocalUpdateArchive() }
                    Spacer()
                    Button("发布页") { updater.openReleasePage() }
                        .buttonStyle(.link)
                }
                .controlSize(.small)
            }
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
