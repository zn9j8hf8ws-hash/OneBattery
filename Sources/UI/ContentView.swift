import SwiftUI

struct ContentView: View {
    @ObservedObject var store: DeviceStore
    @ObservedObject var settings: SettingsStore
    @State private var showSettings = false
    @State private var showHistory = false

    var body: some View {
        Group {
            if showSettings {
                SettingsView(settings: settings, onDone: { showSettings = false })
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
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            header
            Divider().padding(.bottom, 10)

            deviceSection
                .padding(.horizontal, 14)

            AudioSection()
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            footer
        }
        .frame(width: settings.layout == .grid ? 330 : 330)
        .applyTheme(settings.theme)
    }

    @ViewBuilder
    private var deviceSection: some View {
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

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(.plain)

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
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var footer: some View {
        VStack(spacing: 2) {
            Divider().padding(.top, 12)
            HStack {
                Text(store.quietHoursActive
                     ? "禁用时段内不主动查询电量"
                     : "数据来自设备实时回复，不预测续航")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                if let t = store.lastUpdated {
                    Text(t, style: .time)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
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
                    if reading.charging == true {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.green)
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

            Spacer()

            if let level = reading.level {
                Text("\(level)%")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(levelColor(level))
                    .monospacedDigit()
            } else {
                Text("--")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.55))
        )
        .opacity(reading.state == .live ? 1 : 0.65)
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
