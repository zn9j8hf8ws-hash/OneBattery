import AppKit
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

struct AppUpdateRelease: Equatable {
    let version: String
    let build: Int?
    let tagName: String
    let name: String
    let notes: String
    let htmlURL: URL
    let downloadURL: URL?
    let digest: String?
    let checksumURL: URL?

    var displayVersion: String {
        if let build {
            return "\(version) (build \(build))"
        }
        return version
    }
}

enum AppUpdatePhase: Equatable {
    case idle
    case checking
    case upToDate
    case available(AppUpdateRelease)
    case downloading(AppUpdateRelease, Double)
    case preparing(AppUpdateRelease?)
    case ready(AppUpdateRelease)
    case installing(AppUpdateRelease)
    case failed(String)
}

struct GitHubReleaseResponse: Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
        let digest: String?
    }

    let tag_name: String
    let name: String?
    let body: String?
    let html_url: String
    let draft: Bool?
    let prerelease: Bool?
    let assets: [Asset]?
}

private final class DownloadContext: @unchecked Sendable {
    let release: AppUpdateRelease
    let sessionDir: URL
    let zipURL: URL

    init(release: AppUpdateRelease, sessionDir: URL, zipURL: URL) {
        self.release = release
        self.sessionDir = sessionDir
        self.zipURL = zipURL
    }
}

private final class DownloadBox: @unchecked Sendable {
    private let lock = NSLock()
    private var context: DownloadContext?

    func set(_ value: DownloadContext?) {
        lock.lock()
        context = value
        lock.unlock()
    }

    func get() -> DownloadContext? {
        lock.lock()
        let value = context
        lock.unlock()
        return value
    }
}

private final class ValueBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T?

    func set(_ newValue: T?) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> T? {
        lock.lock()
        let current = value
        lock.unlock()
        return current
    }
}

private let sharedDownloadBox = DownloadBox()
private let oneBatteryReleasesAPIURL = URL(string: "https://api.github.com/repos/zn9j8hf8ws-hash/OneBattery/releases/latest")!
private let oneBatteryReleasesPageURL = URL(string: "https://github.com/zn9j8hf8ws-hash/OneBattery/releases")!
private let oneBatteryBundleIdentifier = "com.liu.onebattery"
private let oneBatteryAppName = "OneBattery"

private enum AppUpdatePreparationError: Error {
    case message(String)
}

private let appUpdateInstallerScript = """
#!/bin/sh
PARENT_PID="$1"
TARGET_APP="$2"
STAGED_APP="$3"
SESSION_DIR="$4"
SCRIPT_PATH="$5"
LOG_PATH="$6"

exec >>"$LOG_PATH" 2>&1
echo "[$(date '+%Y-%m-%d %H:%M:%S')] install update start"

wait_count=0
while kill -0 "$PARENT_PID" 2>/dev/null; do
    /bin/sleep 0.2
    wait_count=$((wait_count + 1))
    if [ "$wait_count" -ge 150 ]; then
        echo "parent process did not exit in time"
        exit 1
    fi
done

/bin/rm -rf "$SESSION_DIR/previous-OneBattery.app" 2>/dev/null || true
if [ -e "$TARGET_APP" ]; then
    if ! /bin/mv "$TARGET_APP" "$SESSION_DIR/previous-OneBattery.app"; then
        echo "failed to back up current app"
        exit 1
    fi
fi

if /bin/mv "$STAGED_APP" "$TARGET_APP"; then
    /usr/bin/xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$TARGET_APP" >/dev/null 2>&1 || true
    extension_path="$TARGET_APP/Contents/PlugIns/OneBatteryWidget.appex"
    if [ -d "$extension_path" ]; then
        /usr/bin/pluginkit -a "$extension_path" >/dev/null 2>&1 || true
    fi
    /usr/bin/open "$TARGET_APP"
    /bin/sleep 3
    if /usr/bin/pgrep -f "$TARGET_APP/Contents/MacOS/OneBattery" >/dev/null 2>&1; then
        echo "update succeeded"
        /bin/rm -rf "$SESSION_DIR"
        /bin/rm -f "$SCRIPT_PATH"
        exit 0
    fi
    echo "new app did not start; rolling back"
    /bin/rm -rf "$TARGET_APP"
    if [ -e "$SESSION_DIR/previous-OneBattery.app" ]; then
        /bin/mv "$SESSION_DIR/previous-OneBattery.app" "$TARGET_APP"
        /usr/bin/open "$TARGET_APP"
    fi
    exit 1
else
    echo "replace failed; rolling back"
    if [ -e "$SESSION_DIR/previous-OneBattery.app" ]; then
        /bin/rm -rf "$TARGET_APP"
        /bin/mv "$SESSION_DIR/previous-OneBattery.app" "$TARGET_APP"
        /usr/bin/open "$TARGET_APP"
    fi
    exit 1
fi
"""

@MainActor
final class AppUpdateManager: NSObject, ObservableObject {
    static let shared = AppUpdateManager()

    private static let lastCheckKey = "ob.lastUpdateCheckAt"
    private static let lastNotifiedKey = "ob.lastNotifiedUpdateTag"
    private static let sevenDays: TimeInterval = 7 * 24 * 60 * 60

    let currentVersion: String
    let currentBuild: Int

    @Published private(set) var phase: AppUpdatePhase = .idle
    @Published private(set) var latestRelease: AppUpdateRelease?
    @Published private(set) var downloadProgress: Double = 0
    @Published private(set) var downloadReceivedBytes: Int64 = 0
    @Published private(set) var downloadTotalBytes: Int64 = 0
    @Published private(set) var lastCheckDate: Date?
    @Published private(set) var lastCheckSucceeded: Bool?
    @Published private(set) var aboutRequestToken = 0

    private var started = false
    private var dueTimer: Timer?
    private var checkSession: URLSession?
    private var downloadSession: URLSession?
    private var downloadTask: URLSessionDownloadTask?
    private var stagedAppURL: URL?
    private var readySessionDir: URL?
    private var pendingAboutScroll = false
    private var pendingShowAboutPage = false

    override init() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
        let buildText = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        currentVersion = version
        currentBuild = Int(buildText) ?? 0
        if let timestamp = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Double {
            lastCheckDate = Date(timeIntervalSince1970: timestamp)
        }
        super.init()
    }

    var isBusy: Bool {
        switch phase {
        case .checking, .downloading, .preparing, .installing:
            return true
        default:
            return false
        }
    }

    var isReadyToInstall: Bool {
        if case .ready = phase { return true }
        return false
    }

    var lastCheckDateText: String? {
        guard let date = lastCheckDate else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    var downloadSizeText: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        let received = formatter.string(fromByteCount: downloadReceivedBytes)
        guard downloadTotalBytes > 0 else { return received }
        return received + " / " + formatter.string(fromByteCount: downloadTotalBytes)
    }

    func consumePendingAboutScroll() -> Bool {
        let value = pendingAboutScroll
        pendingAboutScroll = false
        return value
    }

    func consumePendingShowAboutPage() -> Bool {
        let value = pendingShowAboutPage
        pendingShowAboutPage = false
        return value
    }

    func startAutomaticChecks() {
        guard !started else { return }
        started = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.checkIfDue()
        }
    }

    func checkManually() {
        guard !isBusy, !isReadyToInstall else { return }
        performCheck(isAutomatic: false)
    }

    /// 从状态栏右键菜单触发：打开主面板到「设置 → 关于」并立即检查更新。
    func openAboutAndCheck() {
        openAboutPage()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.checkManually()
        }
    }

    /// 打开主面板到「设置 → 关于 → 软件更新」卡片。
    func openAboutPage() {
        pendingShowAboutPage = true
        pendingAboutScroll = true
        aboutRequestToken += 1
    }

    func openReleasePage() {
        NSWorkspace.shared.open(oneBatteryReleasesPageURL)
    }

    // MARK: - Check for updates

    private func checkIfDue() {
        if let last = lastCheckDate, Date().timeIntervalSince(last) < Self.sevenDays {
            scheduleNextAutomaticCheck()
            return
        }
        performCheck(isAutomatic: true)
    }

    private func scheduleNextAutomaticCheck() {
        dueTimer?.invalidate()
        let interval: TimeInterval
        if let last = lastCheckDate {
            interval = max(60, Self.sevenDays - Date().timeIntervalSince(last))
        } else {
            interval = Self.sevenDays
        }
        dueTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.checkIfDue() }
        }
    }

    private func performCheck(isAutomatic: Bool) {
        guard !isBusy else { return }
        phase = .checking
        latestRelease = nil
        var request = URLRequest(url: oneBatteryReleasesAPIURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("OneBattery/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config)
        checkSession = session
        session.dataTask(with: request) { [weak self] data, response, error in
            session.finishTasksAndInvalidate()
            Task { @MainActor in
                self?.handleCheckResponse(data: data, response: response, error: error, automatic: isAutomatic)
            }
        }.resume()
    }

    private func handleCheckResponse(data: Data?, response: URLResponse?, error: Error?, automatic: Bool) {
        checkSession = nil
        let now = Date()
        lastCheckDate = now
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.lastCheckKey)

        if let error {
            lastCheckSucceeded = false
            let message = Self.isConnectivityError(error)
                ? "请检查联网状态环境，目前网络不支持GitHub连接"
                : "检查更新失败：\(error.localizedDescription)"
            phase = .failed(message)
            scheduleNextAutomaticCheck()
            if !automatic { presentFailureAlert(message) }
            return
        }
        guard let http = response as? HTTPURLResponse else {
            failCheck("检查更新失败：无法读取 GitHub 返回的数据。", automatic: automatic)
            return
        }
        guard http.statusCode == 200 else {
            failCheck("检查更新失败：GitHub 返回错误（HTTP \(http.statusCode)）。", automatic: automatic)
            return
        }
        guard let data else {
            failCheck("检查更新失败：无法读取 GitHub 返回的数据。", automatic: automatic)
            return
        }
        do {
            let decoded = try JSONDecoder().decode(GitHubReleaseResponse.self, from: data)
            guard !(decoded.draft ?? false), !(decoded.prerelease ?? false) else {
                failCheck("检查更新失败：无法读取 GitHub 返回的数据。", automatic: automatic)
                return
            }
            let version = Self.versionString(decoded.tag_name)
            let build = Self.buildNumber(fromTag: decoded.tag_name)
            guard !version.isEmpty, let htmlURL = URL(string: decoded.html_url) else {
                failCheck("检查更新失败：无法读取 GitHub 返回的数据。", automatic: automatic)
                return
            }
            let picked = Self.pickAsset(decoded.assets ?? [], version: version)
            let release = AppUpdateRelease(
                version: version,
                build: build,
                tagName: decoded.tag_name,
                name: decoded.name ?? "OneBattery \(version)",
                notes: decoded.body ?? "",
                htmlURL: htmlURL,
                downloadURL: picked.flatMap { URL(string: $0.zip.browser_download_url) },
                digest: picked?.zip.digest,
                checksumURL: picked?.checksum.flatMap { URL(string: $0.browser_download_url) }
            )
            lastCheckSucceeded = true
            if Self.isNewer(
                version: version, build: build,
                thanVersion: currentVersion, build: currentBuild) {
                latestRelease = release
                phase = .available(release)
                if automatic, UserDefaults.standard.string(forKey: Self.lastNotifiedKey) != release.tagName {
                    UserDefaults.standard.set(release.tagName, forKey: Self.lastNotifiedKey)
                    presentUpdateFoundAlert(release)
                }
            } else {
                latestRelease = nil
                phase = .upToDate
            }
            scheduleNextAutomaticCheck()
        } catch {
            failCheck("检查更新失败：无法读取 GitHub 返回的数据。", automatic: automatic)
        }
    }

    private func failCheck(_ message: String, automatic: Bool) {
        lastCheckSucceeded = false
        phase = .failed(message)
        scheduleNextAutomaticCheck()
        if !automatic { presentFailureAlert(message) }
    }

    private func presentFailureAlert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "检查更新失败"
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func presentUpdateFoundAlert(_ release: AppUpdateRelease) {
        let alert = NSAlert()
        alert.messageText = "发现新版本 V\(release.displayVersion)"
        var notes = Self.plainReleaseNotes(release.notes)
        if notes.count > 600 {
            notes = String(notes.prefix(600)) + "…"
        }
        let guide = "可在 设置 → 关于 → 软件更新 中下载并更新。"
        alert.informativeText = notes.isEmpty ? guide : notes + "\n\n" + guide
        alert.addButton(withTitle: "查看更新")
        alert.addButton(withTitle: "稍后")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            openAboutPage()
        }
    }

    // MARK: - Download

    func downloadUpdate() {
        guard let release = latestRelease else { return }
        guard let url = release.downloadURL else {
            openReleasePage()
            return
        }
        if isBusy || isReadyToInstall { return }
        downloadSession?.invalidateAndCancel()
        downloadTask?.cancel()
        sharedDownloadBox.set(nil)
        stagedAppURL = nil
        readySessionDir = nil
        downloadProgress = 0
        downloadReceivedBytes = 0
        downloadTotalBytes = 0

        let fm = FileManager.default
        let root = Self.updatesRootURL()
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            Self.cleanupOldSessions(in: root)
        } catch {
            phase = .failed("无法创建更新临时目录。")
            return
        }
        let sessionDir = root.appendingPathComponent("session-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        } catch {
            phase = .failed("无法创建更新临时目录。")
            return
        }
        let zipURL = sessionDir.appendingPathComponent("OneBattery-\(release.version).zip")
        sharedDownloadBox.set(DownloadContext(release: release, sessionDir: sessionDir, zipURL: zipURL))
        phase = .downloading(release, 0)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 3600
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("OneBattery/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: request)
        downloadSession = session
        downloadTask = task
        task.resume()
    }

    private func downloadFinished(context: DownloadContext, zipSize: Int64) {
        sharedDownloadBox.set(nil)
        downloadSession?.finishTasksAndInvalidate()
        downloadSession = nil
        downloadTask = nil
        downloadProgress = 1.0
        downloadReceivedBytes = zipSize
        downloadTotalBytes = zipSize
        phase = .preparing(context.release)
        beginPreparation(zipURL: context.zipURL, sessionDir: context.sessionDir, expectedRelease: context.release)
    }

    private func downloadFailed(_ message: String) {
        downloadSession?.invalidateAndCancel()
        downloadSession = nil
        downloadTask = nil
        sharedDownloadBox.set(nil)
        downloadProgress = 0
        phase = .failed(message)
    }

    func chooseLocalUpdateArchive() {
        guard !isBusy, !isReadyToInstall else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "选择已下载的 OneBattery 安装包"
        panel.message = "选择已下载的 OneBattery 安装包（.zip）"
        panel.prompt = "选择"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        startPreparingLocalZip(url)
    }

    private func startPreparingLocalZip(_ source: URL) {
        let fm = FileManager.default
        let root = Self.updatesRootURL()
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            Self.cleanupOldSessions(in: root)
        } catch {
            phase = .failed("无法创建更新临时目录。")
            return
        }
        let sessionDir = root.appendingPathComponent("session-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        } catch {
            phase = .failed("无法创建更新临时目录。")
            return
        }
        let zipURL = sessionDir.appendingPathComponent("OneBattery-update.zip")
        latestRelease = nil
        stagedAppURL = nil
        readySessionDir = nil
        downloadProgress = 1.0
        downloadReceivedBytes = 0
        downloadTotalBytes = 0
        phase = .preparing(nil)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try FileManager.default.copyItem(at: source, to: zipURL)
                Task { @MainActor [weak self] in
                    self?.beginPreparation(zipURL: zipURL, sessionDir: sessionDir, expectedRelease: nil)
                }
            } catch {
                let message = "无法读取所选安装包：\(error.localizedDescription)"
                Task { @MainActor [weak self] in
                    self?.phase = .failed(message)
                }
            }
        }
    }

    private func beginPreparation(zipURL: URL, sessionDir: URL, expectedRelease: AppUpdateRelease?) {
        let extractDir = sessionDir.appendingPathComponent("extract", isDirectory: true)
        let currentVersion = self.currentVersion
        let currentBuild = self.currentBuild
        let zipSize = ((try? FileManager.default.attributesOfItem(atPath: zipURL.path))?[.size] as? NSNumber)?.int64Value ?? 0
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let fm = FileManager.default
            do {
                try? fm.removeItem(at: extractDir)
                try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
                if let release = expectedRelease {
                    var expectedHex: String?
                    if let digest = release.digest?.lowercased(), digest.hasPrefix("sha256:") {
                        expectedHex = String(digest.dropFirst("sha256:".count))
                    } else if let checksumURL = release.checksumURL {
                        expectedHex = Self.fetchChecksumHex(from: checksumURL)
                    }
                    if let expectedHex {
                        guard let actual = Self.sha256Hex(of: zipURL), actual == expectedHex else {
                            throw AppUpdatePreparationError.message("下载的安装包校验失败，请重试。")
                        }
                    }
                }
                let unpack = Self.runTool("/usr/bin/ditto", ["-x", "-k", zipURL.path, extractDir.path])
                guard unpack.status == 0 else {
                    throw AppUpdatePreparationError.message("下载的安装包无法解压或格式不正确。")
                }
                guard let appURL = Self.findAppBundle(in: extractDir),
                      let infoData = try? Data(contentsOf: appURL.appendingPathComponent("Contents/Info.plist")),
                      let info = try? PropertyListSerialization.propertyList(from: infoData, options: [], format: nil) as? [String: Any],
                      let bundleID = info["CFBundleIdentifier"] as? String,
                      bundleID == oneBatteryBundleIdentifier,
                      let appVersion = info["CFBundleShortVersionString"] as? String else {
                    throw AppUpdatePreparationError.message("安装包不是有效的 OneBattery 应用。")
                }
                let appBuildText = info["CFBundleVersion"] as? String ?? "0"
                let appBuild = Int(appBuildText) ?? 0
                if let expectedRelease {
                    let versionMatches = Self.compareVersions(appVersion, expectedRelease.version) == 0
                    let buildMatches = expectedRelease.build == nil || expectedRelease.build == appBuild
                    guard versionMatches, buildMatches else {
                        throw AppUpdatePreparationError.message(
                            "安装包版本（\(appVersion)）与更新信息（\(expectedRelease.displayVersion)）不一致。"
                        )
                    }
                } else {
                    guard Self.isNewer(
                        version: appVersion,
                        build: appBuild > 0 ? appBuild : nil,
                        thanVersion: currentVersion,
                        build: currentBuild) else {
                        throw AppUpdatePreparationError.message("所选安装包不是比当前版本更新的 OneBattery 安装包。")
                    }
                }
                let verify = Self.runTool("/usr/bin/codesign", ["--verify", "--deep", "--strict", appURL.path])
                guard verify.status == 0 else {
                    throw AppUpdatePreparationError.message("安装包签名校验失败，已取消更新。")
                }
                let release = expectedRelease ?? AppUpdateRelease(
                    version: appVersion,
                    build: appBuild > 0 ? appBuild : nil,
                    tagName: "v\(appVersion)",
                    name: "OneBattery \(appVersion)",
                    notes: "",
                    htmlURL: oneBatteryReleasesPageURL,
                    downloadURL: nil,
                    digest: nil,
                    checksumURL: nil
                )
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.downloadProgress = 1.0
                    self.downloadReceivedBytes = zipSize
                    self.downloadTotalBytes = zipSize
                    self.latestRelease = release
                    self.stagedAppURL = appURL
                    self.readySessionDir = sessionDir
                    self.phase = .ready(release)
                }
            } catch {
                let message: String
                if case AppUpdatePreparationError.message(let detail) = error {
                    message = detail
                } else {
                    message = error.localizedDescription
                }
                Task { @MainActor [weak self] in
                    self?.phase = .failed(message)
                }
            }
        }
    }

    // MARK: - Install

    func installAndRestart() {
        guard case .ready(let release) = phase,
              let staged = stagedAppURL,
              let sessionDir = readySessionDir else { return }
        let target = Bundle.main.bundleURL
        guard target.pathExtension == "app" else {
            presentInstallAlert(
                title: "暂时无法更新",
                message: "没有权限替换当前 OneBattery 应用，请将 OneBattery 移到“应用程序”文件夹后再试。"
            )
            return
        }
        let parent = target.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            let message = "没有权限替换当前 OneBattery 应用，请将 OneBattery 移到“应用程序”文件夹后再试。"
            phase = .failed(message)
            presentInstallAlert(title: "暂时无法更新", message: message)
            return
        }
        let root = Self.updatesRootURL()
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        } catch {
            phase = .failed("无法创建更新临时目录。")
            return
        }
        let scriptURL = root.appendingPathComponent("install-update-\(UUID().uuidString).sh")
        let logURL = root.appendingPathComponent("install.log")
        do {
            try appUpdateInstallerScript.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        } catch {
            let message = "无法启动更新程序：\(error.localizedDescription)"
            phase = .failed(message)
            presentInstallAlert(title: "暂时无法更新", message: message)
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            scriptURL.path,
            "\(ProcessInfo.processInfo.processIdentifier)",
            target.path,
            staged.path,
            sessionDir.path,
            scriptURL.path,
            logURL.path
        ]
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            let message = "无法启动更新程序：\(error.localizedDescription)"
            phase = .failed(message)
            presentInstallAlert(title: "暂时无法更新", message: message)
            return
        }
        phase = .installing(release)
        DispatchQueue.main.async {
            NSApp.terminate(nil)
        }
    }

    private func presentInstallAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: - Utilities

    private static func updatesRootURL() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OneBattery", isDirectory: true)
            .appendingPathComponent("Updates", isDirectory: true)
    }

    private static func cleanupOldSessions(in root: URL) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for item in items {
            let name = item.lastPathComponent
            if name.hasPrefix("session-") || name.hasPrefix("install-update-") {
                try? fm.removeItem(at: item)
            }
        }
    }

    private nonisolated static func findAppBundle(in directory: URL) -> URL? {
        let fm = FileManager.default
        let direct = directory.appendingPathComponent("\(oneBatteryAppName).app")
        if fm.fileExists(atPath: direct.path) { return direct }
        guard let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return nil
        }
        for case let url as URL in enumerator {
            if url.lastPathComponent == "\(oneBatteryAppName).app" && url.pathExtension == "app" {
                return url
            }
        }
        return nil
    }

    private nonisolated static func runTool(_ path: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
        } catch {
            return (-1, error.localizedDescription)
        }
    }

    private nonisolated static func sha256Hex(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = handle.readData(ofLength: 1024 * 1024)
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func fetchChecksumHex(from url: URL) -> String? {
        let box = ValueBox<String>()
        let semaphore = DispatchSemaphore(value: 0)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("OneBattery/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.dataTask(with: request) { data, _, _ in
            if let data, let text = String(data: data, encoding: .utf8) {
                let token = text.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
                if token.count == 64, token.allSatisfy({ $0.isHexDigit }) {
                    box.set(token.lowercased())
                }
            }
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + 20)
        return box.get()
    }

    private nonisolated static func isConnectivityError(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
             .dnsLookupFailed, .notConnectedToInternet, .internationalRoamingOff,
             .dataNotAllowed, .secureConnectionFailed, .serverCertificateUntrusted:
            return true
        default:
            return false
        }
    }

    nonisolated static func plainReleaseNotes(_ notes: String) -> String {
        var lines: [String] = []
        for raw in notes.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            while line.hasPrefix("#") {
                line.removeFirst()
            }
            line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                line = "• " + line.dropFirst(2)
            }
            line = line.replacingOccurrences(of: "**", with: "")
            line = line.replacingOccurrences(of: "`", with: "")
            line = line.replacingOccurrences(
                of: "\\[([^\\]]+)\\]\\([^\\)]+\\)",
                with: "$1",
                options: .regularExpression
            )
            if line.isEmpty {
                if let last = lines.last, !last.isEmpty { lines.append("") }
            } else {
                lines.append(line)
            }
        }
        while let first = lines.first, first.isEmpty { lines.removeFirst() }
        while let last = lines.last, last.isEmpty { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    static func versionString(_ tag: String) -> String {
        var value = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("v") || value.hasPrefix("V") {
            value.removeFirst()
        }
        if let range = value.range(of: "-build", options: .caseInsensitive) {
            value = String(value[..<range.lowerBound])
        } else if let dash = value.firstIndex(of: "-") {
            value = String(value[..<dash])
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func buildNumber(fromTag tag: String) -> Int? {
        let lower = tag.lowercased()
        guard let range = lower.range(of: "-build") else { return nil }
        let digits = lower[range.upperBound...].prefix(while: { $0.isNumber })
        guard !digits.isEmpty else { return nil }
        return Int(digits)
    }

    nonisolated static func compareVersions(_ lhs: String, _ rhs: String) -> Int {
        func components(_ value: String) -> [Int] {
            valueString(value).split(separator: ".").map { part in
                Int(part.prefix(while: { $0.isNumber })) ?? 0
            }
        }
        func valueString(_ value: String) -> String {
            var result = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if result.hasPrefix("v") || result.hasPrefix("V") { result.removeFirst() }
            if let range = result.range(of: "-build", options: .caseInsensitive) {
                result = String(result[..<range.lowerBound])
            } else if let dash = result.firstIndex(of: "-") {
                result = String(result[..<dash])
            }
            return result
        }
        let left = components(lhs)
        let right = components(rhs)
        let count = max(left.count, right.count)
        for index in 0..<count {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a < b ? -1 : 1 }
        }
        return 0
    }

    /// 判断远端版本是否比当前安装的版本更新。同一短版本号时仅当远端 tag 带 build 且更大才算更新。
    nonisolated static func isNewer(version: String, build: Int?, thanVersion currentVersion: String, build currentBuild: Int) -> Bool {
        let order = compareVersions(version, currentVersion)
        if order != 0 { return order > 0 }
        guard let build else { return false }
        return build > currentBuild
    }

    static func pickAsset(_ assets: [GitHubReleaseResponse.Asset], version: String) -> (zip: GitHubReleaseResponse.Asset, checksum: GitHubReleaseResponse.Asset?)? {
        let zipAssets = assets.filter { asset in
            let name = asset.name.lowercased()
            return name.hasSuffix(".zip") && !name.contains("source")
        }
        let expected = "onebattery-\(version).zip".lowercased()
        let chosen = zipAssets.first(where: { $0.name.lowercased() == expected })
            ?? zipAssets.first(where: { $0.name.lowercased().hasPrefix("onebattery") })
            ?? zipAssets.first
        guard let chosen else { return nil }
        let checksumName = chosen.name.lowercased() + ".sha256"
        let checksum = assets.first(where: { $0.name.lowercased() == checksumName })
        return (chosen, checksum)
    }
}

extension AppUpdateManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let context = sharedDownloadBox.get()
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : 0
        let progress = expected > 0
            ? min(max(Double(totalBytesWritten) / Double(expected), 0), 0.995)
            : 0
        Task { @MainActor [weak self] in
            guard let self, let release = context?.release else { return }
            self.downloadReceivedBytes = totalBytesWritten
            self.downloadTotalBytes = expected
            self.downloadProgress = progress
            if case .downloading = self.phase {
                self.phase = .downloading(release, progress)
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let context = sharedDownloadBox.get() else { return }
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: context.zipURL.path) {
                try fm.removeItem(at: context.zipURL)
            }
            try fm.moveItem(at: location, to: context.zipURL)
            let attrs = try? fm.attributesOfItem(atPath: context.zipURL.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            Task { @MainActor [weak self] in
                self?.downloadFinished(context: context, zipSize: size)
            }
        } catch {
            let message = "下载更新失败：\(error.localizedDescription)"
            Task { @MainActor [weak self] in
                self?.downloadFailed(message)
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        if let error {
            guard sharedDownloadBox.get() != nil else { return }
            let message: String
            if Self.isConnectivityError(error) {
                message = "请检查联网状态环境，目前网络不支持GitHub连接"
            } else {
                message = "下载更新失败：\(error.localizedDescription)"
            }
            Task { @MainActor [weak self] in
                self?.downloadFailed(message)
            }
        } else {
            Task { @MainActor [weak self] in
                self?.downloadSession?.finishTasksAndInvalidate()
                self?.downloadSession = nil
                self?.downloadTask = nil
            }
        }
    }
}
