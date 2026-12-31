import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let settings = SettingsStore()
    private lazy var store = DeviceStore(settings: settings)
    private var readingsCancellable: AnyCancellable?
    private var menuBarSettingsCancellable: AnyCancellable?
    private var aboutRequestCancellable: AnyCancellable?
    private var currentLevel: Int?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }

        updateStatusIcon(level: nil)
        button.target = self
        button.action = #selector(togglePopover)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: ContentView(store: store, settings: settings))

        store.start()
        readingsCancellable = store.$readings.sink { [weak self] readings in
            let liveLevels = readings.filter { $0.state == .live }.compactMap(\.level)
            self?.currentLevel = liveLevels.min()
            self?.updateStatusIcon(level: liveLevels.min())
        }
        menuBarSettingsCancellable = settings.$showMenuBarPercentage
            .dropFirst()
            .sink { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in
                    self.updateStatusIcon(level: self.currentLevel)
                }
            }

        aboutRequestCancellable = AppUpdateManager.shared.$aboutRequestToken
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in self?.showPopover() }
            }
        AppUpdateManager.shared.startAutomaticChecks()

        // 系统唤醒后补读，避免休眠期间显示陈旧数据
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                HIDDiscovery.invalidateCache()
                HIDQueryScheduler.shared.invalidateAll()
                Task { await self?.store.refresh() }
            }
    }

    private func updateStatusIcon(level: Int?) {
        guard let button = statusItem?.button else { return }
        let symbolName: String
        if let level {
            switch level {
            case ..<12: symbolName = "battery.0"
            case ..<37: symbolName = "battery.25"
            case ..<62: symbolName = "battery.50"
            case ..<87: symbolName = "battery.75"
            default: symbolName = "battery.100"
            }
            button.toolTip = "OneBattery 最低电量 \(level)%"
        } else {
            symbolName = "battery.0"
            button.toolTip = "OneBattery 暂无实时电量"
        }
        if let symbol = NSImage(
            systemSymbolName: symbolName, accessibilityDescription: button.toolTip) {
            symbol.isTemplate = true
            button.image = symbol
            if settings.showMenuBarPercentage, let level {
                button.title = " \(level)%"
            } else {
                button.title = ""
            }
            button.imagePosition = .imageLeading
        } else {
            button.image = nil
            button.title = "OB"
        }
    }

    @objc private func togglePopover() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showStatusMenu()
            return
        }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        if !popover.isShown {
            store.preparePanel()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showStatusMenu() {
        guard let button = statusItem.button else { return }
        let menu = NSMenu()
        let updateItem = NSMenuItem(
            title: "检查更新…", action: #selector(checkForUpdatesFromMenu), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: "退出 OneBattery", action: #selector(quitFromMenu), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func checkForUpdatesFromMenu() {
        AppUpdateManager.shared.openAboutAndCheck()
    }

    @objc private func quitFromMenu() {
        NSApp.terminate(nil)
    }
}
