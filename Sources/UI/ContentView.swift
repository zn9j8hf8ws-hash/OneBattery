import SwiftUI
import AppKit
import Combine

struct ContentView: View {
    @ObservedObject var store: DeviceStore
    @ObservedObject var settings: SettingsStore
    @State private var showSettings = false
    @State private var showHistory = false

    var body: some View {
        Group {
            if showSettings {
                SettingsView(
                    store: store,
                    settings: settings)
            } else if showHistory {
                HistoryView(store: store, onDone: { showHistory = false })
            } else {
                mainContent
            }
        }
        // popover 整体关闭时复位，下次打开回到主界面
        .onDisappear {
            showSettings = false
            showHistory = false
        }
        .onReceive(NotificationCenter.default.publisher(
            for: NSPopover.didCloseNotification)) { _ in
            showSettings = false
            showHistory = false
        }
        .onAppear {
            if AppUpdateManager.shared.consumePendingShowAboutPage() {
                showSettings = true
                showHistory = false
            }
        }
        .onReceive(AppUpdateManager.shared.$aboutRequestToken.dropFirst()) { _ in
            _ = AppUpdateManager.shared.consumePendingShowAboutPage()
            showSettings = true
            showHistory = false
        }
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            header
            Divider().padding(.bottom, 10)

            deviceArea
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            footer
        }
        .frame(width: settings.layout == .grid ? 330 : 330)
        .applyTheme(settings.theme)
    }

    private var deviceArea: some View {
        Group {
            if shouldScrollDeviceList {
                ScrollView {
                    deviceSection
                }
                .frame(maxHeight: 360)
            } else {
                deviceSection
            }
        }
    }

    private var shouldScrollDeviceList: Bool {
        switch settings.layout {
        case .grid:
            return store.readings.count > 6
        case .card, .ring, .bar:
            return store.readings.count > 4
        }
    }

    @ViewBuilder
    private var deviceSection: some View {
        if store.readings.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: store.isRefreshing
                      ? "arrow.triangle.2.circlepath" : "battery.25")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
                Text(store.quietHoursActive ? "禁用时段内不扫描设备" : "未发现受支持的设备")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if !store.quietHoursActive {
                    Button("重新扫描") { store.refresh() }
                        .disabled(store.isRefreshing)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 118)
        } else {
            switch settings.layout {
            case .card:
                VStack(spacing: 10) {
                    ForEach(store.readings, id: \.id) { DeviceCard(reading: $0) }
                }
            case .ring:
                VStack(spacing: 10) {
                    ForEach(store.readings, id: \.id) { RingCard(reading: $0) }
                }
            case .bar:
                VStack(spacing: 10) {
                    ForEach(store.readings, id: \.id) { BarCard(reading: $0) }
                }
            case .grid:
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10),
                    ],
                    spacing: 10) {
                    ForEach(store.readings, id: \.id) { GridCard(reading: $0) }
                }
            }
        }
    }

    private var header: some View {
        HStack {
            Text("OneBattery")
                .font(.system(size: 15, weight: .semibold))
            Spacer()
            HStack(spacing: 14) {
                Button {
                    showHistory = true
                } label: {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(.plain)
                .help("电量历史")
                .accessibilityLabel("电量历史")

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(.plain)
                .help("设置")
                .accessibilityLabel("设置")

                Button {
                    store.refresh()
                } label: {
                    Image(systemName: store.quietHoursActive
                          ? "moon.zzz.fill"
                          : store.isRefreshing
                          ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium))
                        .rotationEffect(.degrees(store.isRefreshing ? 360 : 0))
                        .animation(store.isRefreshing
                                   ? .linear(duration: 1).repeatForever(autoreverses: false)
                                   : .default, value: store.isRefreshing)
                }
                .buttonStyle(.plain)
                .disabled(store.isRefreshing || store.quietHoursActive)
                .help(store.quietHoursActive
                      ? "禁用时段内不查询电量" : "刷新电量")
                .accessibilityLabel("刷新电量")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var footer: some View {
        VStack(spacing: 2) {
            Divider().padding(.top, 12)
            HStack {
                Text(readingSummary)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                if let t = store.lastUpdated {
                    HStack(spacing: 2) {
                        Text("最新测量")
                        Text(t, style: .time)
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
    }

    private var readingSummary: String {
        let measured = store.readings.filter { $0.level != nil }
        let live = measured.filter { $0.state == .live }.count
        let previous = measured.count - live
        let unavailable = store.readings.count - measured.count
        var parts = [String]()
        if live > 0 { parts.append("实时 \(live)") }
        if previous > 0 { parts.append("上次 \(previous)") }
        if unavailable > 0 { parts.append("不可用 \(unavailable)") }
        if store.quietHoursActive {
            parts.append("禁用时段")
        }
        return parts.isEmpty ? "未发现受支持设备" : parts.joined(separator: " · ")
    }
}

struct DeviceCard: View {
    let reading: DeviceReading

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(levelColor(reading.level).opacity(0.15))
                    .frame(width: 38, height: 38)
                Image(systemName: deviceIcon(for: reading.kind))
                    .font(.system(size: 17))
                    .foregroundStyle(levelColor(reading.level))
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(reading.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if reading.charging == true {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.green)
                    }
                    if reading.state != .live {
                        Text(reading.state.label)
                            .font(.system(size: 8, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                HStack(spacing: 4) {
                    Text(reading.detail)
                        .lineLimit(1)
                    Text("·")
                    Text(reading.observedAt, style: .time)
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                if reading.historyLevels.count >= 2 {
                    MiniHistorySparkline(
                        levels: reading.historyLevels,
                        color: levelColor(reading.level))
                        .frame(width: 180, height: 18)
                }
                if let estimate = reading.estimate {
                    Text("预计剩余 \(estimate.remainingText)")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .layoutPriority(1)

            Spacer()

            if let level = reading.level {
                Text("\(level)%")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(levelColor(level))
                    .monospacedDigit()
                    .fixedSize()
            } else {
                Text("--")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .fixedSize()
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.55))
        )
        .opacity(reading.state.cardOpacity)
    }
}

private struct MiniHistorySparkline: View {
    let levels: [Int]
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            Path { path in
                let minimum = levels.min() ?? 0
                let maximum = levels.max() ?? 100
                let span = max(1, maximum - minimum)
                for (index, level) in levels.enumerated() {
                    let x = geometry.size.width
                        * CGFloat(index) / CGFloat(max(1, levels.count - 1))
                    let normalized = CGFloat(level - minimum) / CGFloat(span)
                    let y = geometry.size.height * (1 - normalized)
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
    }
}
