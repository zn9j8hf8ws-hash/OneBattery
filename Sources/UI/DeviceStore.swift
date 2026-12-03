import SwiftUI
import UserNotifications
import WidgetKit
import Combine

enum LowBatteryAlertPolicy {
    static let repeatInterval: TimeInterval = 24 * 60 * 60

    static func shouldNotify(
        level: Int,
        threshold: Int,
        lastNotifiedAt: Date?,
        now: Date
    ) -> Bool {
        guard level <= threshold else { return false }
        guard let lastNotifiedAt else { return true }
        return now.timeIntervalSince(lastNotifiedAt) >= repeatInterval
    }
}

@MainActor
final class DeviceStore: ObservableObject {
    @Published private(set) var readings: [DeviceReading] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var quietHoursActive = false
    @Published var lastUpdated: Date?

    private var presenceTask: Task<Void, Never>?
    private var hidPresenceTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var intervalCancellable: AnyCancellable?
    private var pollingCancellable: AnyCancellable?
    private var quietHoursCancellable: AnyCancellable?
    private var hidPresentKeys = Set<String>()
    private var bluetoothPresentKeys = Set<String>()
    private var hidPresenceMonitor: HIDPresenceMonitor?
    private var lastKnown = [String: DeviceReading]()
    private let settings: SettingsStore
    private var alertDates: [String: Date] = [:]
    private let alertDatesKey = "ob.lowBatteryAlertDates"

    init(settings: SettingsStore) {
        self.settings = settings
        alertDates = Self.loadAlertDates(key: alertDatesKey)
        intervalCancellable = settings.$refreshInterval
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in self?.scheduleBatteryRefresh() }
            }
        pollingCancellable = settings.$backgroundPolling
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.scheduleBatteryRefresh()
                }
            }
        quietHoursCancellable = settings.$quietHoursEnabled
            .combineLatest(
                settings.$quietStartMinutes,
                settings.$quietEndMinutes)
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.scheduleBatteryRefresh()
                    self.preparePanel()
                }
            }
    }

    func start() {
        let cached = ReadingCacheStore.load()
        if !cached.isEmpty {
            readings = cached.sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            for index in readings.indices {
                readings[index].historyLevels = ReadingHistoryStore.recentLevels(
                    for: readings[index].id)
            }
            lastKnown.removeAll()
            for reading in cached {
                lastKnown[reading.id] = reading
            }
            lastUpdated = cached.map(\.observedAt).max()
        }
        refresh()
        hidPresenceMonitor = HIDPresenceMonitor { [weak self] in
            self?.hidDeviceTreeChanged()
        }
        presenceTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard !Task.isCancelled else { return }
                self?.checkBluetoothPresence()
            }
        }
        scheduleBatteryRefresh()
    }

    func preparePanel() {
        quietHoursActive = settings.isQuietHours()
        let staleAfter: TimeInterval = 5 * 60
        let now = Date()
        readings = readings.map { reading in
            guard quietHoursActive || reading.state == .live,
                  now.timeIntervalSince(reading.observedAt) >= staleAfter else {
                return reading
            }
            guard reading.state == .live else { return reading }
            var value = reading
            value.state = .stale
            value.detail = quietHoursActive
                ? "\(reading.detail)；禁用时段，未主动查询"
                : "\(reading.detail)；打开面板未主动查询"
            return value
        }
    }

    func clearHistoryAndCache() {
        ReadingCacheStore.clear()
        ReadingHistoryStore.clear()
        BatterySessionStore.clear()
        lastKnown = lastKnown.mapValues { reading in
            var value = reading
            value.historyLevels = []
            value.estimate = nil
            return value
        }
        readings = readings.map { reading in
            var value = reading
            value.historyLevels = []
            value.estimate = nil
            return value
        }
    }

    private func scheduleBatteryRefresh() {
        refreshTask?.cancel()
        guard settings.backgroundPolling else { return }
        let interval = TimeInterval(settings.refreshInterval.rawValue)
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(
                    nanoseconds: UInt64(interval * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
    }

    private func hidDeviceTreeChanged() {
        HIDDiscovery.invalidateCache()
        HIDQueryScheduler.shared.invalidateAll()
        hidPresenceTask?.cancel()
        hidPresenceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.checkHIDPresence()
        }
    }

    private func checkHIDPresence() {
        let hid = HIDDiscovery.present().map(\.stableKey)
        let keys = Set(hid)
        if keys != hidPresentKeys {
            hidPresentKeys = keys
            refresh()
        }
    }

    // Bluetooth has no equivalent IOKit callback here, so only its passive
    // system accessory list is checked periodically.
    private func checkBluetoothPresence() {
        let keys = Set(PmsetAccessoryReader.presentIdentifiers().map {
            "bt-\($0.lowercased())"
        })
        if keys != bluetoothPresentKeys {
            bluetoothPresentKeys = keys
            refresh()
        }
    }

    func refresh() {
        quietHoursActive = settings.isQuietHours()
        guard !quietHoursActive else {
            preparePanel()
            return
        }
        guard !isRefreshing else { return }
        isRefreshing = true

        Task {
            let snapshot = await Task.detached(priority: .userInitiated) {
                Self.collectSnapshot()
            }.value
            apply(snapshot)
        }
    }

    private struct Snapshot: Sendable {
        let readings: [DeviceReading]
        let hidKeys: Set<String>
        let bluetoothKeys: Set<String>
    }

    nonisolated private static func collectSnapshot() -> Snapshot {
        let hid = HIDDiscovery.read()
        let bt = PmsetAccessoryReader.read().map { $0.toReading() }
        let merged = DeviceReadingMerger.merge(hid + bt)
        let btPresent = PmsetAccessoryReader.presentIdentifiers().map {
            "bt-\($0.lowercased())"
        }
        return Snapshot(
            readings: merged,
            hidKeys: Set(merged.filter { $0.source == .hid }.map(\.id)),
            bluetoothKeys: Set(btPresent))
    }

    private func apply(_ snapshot: Snapshot) {
        var current = [String: DeviceReading]()

        for reading in snapshot.readings {
            if reading.ok, reading.level != nil {
                lastKnown[reading.id] = reading
                current[reading.id] = reading
            } else if let previous = lastKnown[reading.id] {
                current[reading.id] = retained(
                    previous, failure: reading)
            } else {
                current[reading.id] = reading
            }
        }

        let allPresentKeys = snapshot.hidKeys.union(snapshot.bluetoothKeys)
        let retainedChildKeys = Set(lastKnown.keys.filter { id in
            allPresentKeys.contains { parent in
                id.hasPrefix("\(parent)-slot-")
            }
        })
        for (id, previous) in lastKnown
        where (allPresentKeys.contains(id) || retainedChildKeys.contains(id))
            && current[id] == nil {
            current[id] = retained(
                previous,
                failure: DeviceReading(
                    id: id,
                    name: previous.name,
                    level: nil,
                    charging: nil,
                    detail: "设备暂时没有返回电量",
                    ok: false,
                    kind: previous.kind,
                    transport: previous.transport,
                    source: previous.source,
                    state: .asleep))
        }

        if !retainedChildKeys.isEmpty {
            for parent in allPresentKeys
            where current[parent]?.level == nil {
                current.removeValue(forKey: parent)
            }
        }
        lastKnown = lastKnown.filter {
            allPresentKeys.contains($0.key)
                || retainedChildKeys.contains($0.key)
        }
        alertDates = alertDates.filter {
            allPresentKeys.contains($0.key)
                || retainedChildKeys.contains($0.key)
        }
        saveAlertDates()
        hidPresentKeys = snapshot.hidKeys
        bluetoothPresentKeys = snapshot.bluetoothKeys
        readings = current.values.sorted {
            if $0.state != $1.state { return $0.state == .live }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        let histories = ReadingHistoryStore.record(readings)
        let estimates = BatterySessionStore.record(readings)
        readings = readings.map { reading in
            var value = reading
            value.historyLevels = histories[reading.id] ?? []
            value.estimate = estimates[reading.id]
            return value
        }
        for (id, reading) in Array(lastKnown) {
            var value = reading
            value.historyLevels = histories[id] ?? []
            value.estimate = estimates[id]
            lastKnown[id] = value
        }
        ReadingCacheStore.save(Array(lastKnown.values))
        lastUpdated = readings.compactMap {
            $0.level != nil ? $0.observedAt : nil
        }.max() ?? lastUpdated
        isRefreshing = false
        evaluateLowBattery()
        writeWidgetSnapshot(readings)
    }

    private func retained(
        _ reading: DeviceReading, failure: DeviceReading
    ) -> DeviceReading {
        var value = reading
        switch failure.state {
        case .asleep, .offline:
            value.state = failure.state
        case .live, .stale, .unavailable:
            value.state = .stale
        }
        value.detail = "\(failure.detail)；显示上次读数"
        return value
    }

    private func evaluateLowBattery() {
        guard settings.lowBatteryAlert else { return }
        let threshold = settings.lowBatteryThreshold

        for r in readings {
            guard r.state == .live, let level = r.level else { continue }
            let now = Date()
            if LowBatteryAlertPolicy.shouldNotify(
                level: level,
                threshold: threshold,
                lastNotifiedAt: alertDates[r.id],
                now: now) {
                alertDates[r.id] = now
                saveAlertDates()
                notify(reading: r)
            } else if level > threshold, alertDates.removeValue(forKey: r.id) != nil {
                saveAlertDates()
            }
        }
    }

    private static func loadAlertDates(key: String) -> [String: Date] {
        guard let values = UserDefaults.standard.dictionary(
            forKey: key) as? [String: Double] else {
            return [:]
        }
        return values.mapValues(Date.init(timeIntervalSince1970:))
    }

    private func saveAlertDates() {
        UserDefaults.standard.set(
            alertDates.mapValues(\.timeIntervalSince1970),
            forKey: alertDatesKey)
    }

    private func writeWidgetSnapshot(_ readings: [DeviceReading]) {
        let devices = readings.map { r in
            WidgetDevice(
                id: r.id,
                name: r.name,
                kind: r.kind.snapshotKey,
                transport: r.transport,
                level: r.level,
                charging: r.charging,
                state: r.state.rawValue,
                observedAt: r.observedAt)
        }
        WidgetSnapshotIO.write(WidgetSnapshot(updatedAt: Date(), devices: devices))
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func notify(reading: DeviceReading) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { status in
            switch status.authorizationStatus {
            case .authorized:
                Self.deliverLowBatteryNotification(reading)
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    guard granted else { return }
                    Self.deliverLowBatteryNotification(reading)
                }
            default:
                return
            }
        }
    }

    private nonisolated static func deliverLowBatteryNotification(
        _ reading: DeviceReading) {
        let content = UNMutableNotificationContent()
        content.title = "\(reading.name) 电量过低"
        content.body = "当前电量 \(reading.level ?? 0)%，请及时充电"
        let req = UNNotificationRequest(
            identifier: "ob-low-\(reading.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    deinit {
        presenceTask?.cancel()
        hidPresenceTask?.cancel()
        refreshTask?.cancel()
    }
}

func deviceIcon(for kind: DeviceKind) -> String { kind.icon }

func levelColor(_ level: Int?) -> Color {
    guard let level else { return .secondary }
    if level <= 20 { return .red }
    if level <= 40 { return .orange }
    return .green
}

extension SystemAccessory {
    func toReading() -> DeviceReading {
        DeviceReading(
            id: stableKey,
            name: name,
            level: level,
            charging: charging,
            detail: "\(name) | 蓝牙 | \(kindLabel)",
            ok: true,
            kind: kind,
            transport: "蓝牙",
            source: .bluetooth)
    }

    private var kindLabel: String {
        switch kind {
        case .mouse: return "鼠标"
        case .keyboard: return "键盘"
        case .headphone: return "耳机"
        case .gamepad: return "手柄"
        }
    }
}
