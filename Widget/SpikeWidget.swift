import WidgetKit
import SwiftUI
import AppKit

// OneBattery 正式小组件：小/中/大三个尺寸。
// 数据只读主 App 写入的共享快照，不直接访问设备。

struct WidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct WidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry {
        WidgetEntry(date: Date(), snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (WidgetEntry) -> Void) {
        completion(WidgetEntry(date: Date(), snapshot: WidgetSnapshotIO.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry>) -> Void) {
        let entry = WidgetEntry(date: Date(), snapshot: WidgetSnapshotIO.load())
        let next = Calendar.current.date(
            byAdding: .minute, value: 30, to: Date())
            ?? Date().addingTimeInterval(1_800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

// MARK: - 颜色与图标

func widgetColor(_ level: Int?) -> Color {
    guard let level else { return .secondary }
    if level <= 20 { return .red }
    if level <= 40 { return .orange }
    return .green
}

func symbol(for kind: String) -> String {
    switch kind {
    case "keyboard": return "keyboard.fill"
    case "headphone": return "headphones"
    case "gamepad": return "gamecontroller.fill"
    default: return "magicmouse.fill"
    }
}

// MARK: - 环形仪表

struct RingGauge: View {
    let device: WidgetDevice
    var lineWidth: CGFloat = 9

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.12), lineWidth: lineWidth)
            if let level = device.level {
                Circle()
                    .trim(from: 0, to: CGFloat(level) / 100)
                    .stroke(widgetColor(level),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Image(systemName: symbol(for: device.kind))
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.primary)
        }
    }
}

// MARK: - 小尺寸：2x2 环形网格

struct GridRing: View {
    let device: WidgetDevice?

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.12), lineWidth: 6)
            if let device {
                if let level = device.level {
                    Circle()
                        .trim(from: 0, to: CGFloat(level) / 100)
                        .stroke(widgetColor(level),
                                style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                VStack(spacing: 1) {
                    Image(systemName: symbol(for: device.kind))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary)
                    if let level = device.level {
                        Text("\(level)%")
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                }
                if device.charging == true {
                    VStack {
                        HStack {
                            Spacer()
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.green)
                        }
                        Spacer()
                    }
                    .padding(3)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        guard let device else { return "空电量位置" }
        let level = device.level.map { "\($0)%" } ?? "电量未知"
        return "\(device.name)，\(level)，\(widgetStateLabel(device.state))"
    }
}

struct SmallView: View {
    let devices: [WidgetDevice]

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        if devices.isEmpty {
            emptyState
        } else {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(0..<4, id: \.self) { i in
                    GridRing(device: i < devices.count ? devices[i] : nil)
                }
            }
        }
    }
}

// MARK: - 设备行

struct DeviceRow: View {
    let device: WidgetDevice

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol(for: device.kind))
                .font(.system(size: 15))
                .foregroundStyle(widgetColor(device.level))
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).font(.caption).lineLimit(1)
                Text("\(device.transport) · \(widgetStateLabel(device.state))")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer()
            if device.charging == true {
                Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(.green)
            }
            Text(levelText)
                .font(.subheadline.monospacedDigit())
                .fixedSize()
        }
        .opacity(device.state == "live" ? 1 : 0.65)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(device.name)，\(levelText)，\(widgetStateLabel(device.state))")
    }

    private var levelText: String {
        guard let level = device.level else { return "--" }
        return device.state == "live" ? "\(level)%" : "\(level)% 上次"
    }
}

func widgetStateLabel(_ state: String) -> String {
    switch state {
    case "live": return "实时"
    case "asleep": return "设备休眠"
    case "offline": return "设备离线"
    case "unavailable": return "暂不可用"
    default: return "上次读数"
    }
}

// MARK: - 中尺寸：多设备列表

struct MediumView: View {
    let devices: [WidgetDevice]

    var body: some View {
        if devices.isEmpty {
            emptyState
        } else {
            VStack(spacing: 10) {
                HStack {
                    Text("OneBattery").font(.caption.weight(.semibold))
                    Spacer()
                }
                ForEach(devices.prefix(4), id: \.id) { DeviceRow(device: $0) }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - 大尺寸：全量 + 环形概览

struct LargeView: View {
    let devices: [WidgetDevice]

    var body: some View {
        if devices.isEmpty {
            emptyState
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("OneBattery").font(.headline)
                ForEach(devices, id: \.id) { DeviceRow(device: $0) }
                Spacer(minLength: 0)
            }
        }
    }
}

struct EmptyView: View {
    var body: some View { emptyState }
}

private var emptyState: some View {
    VStack(spacing: 6) {
        Image(systemName: "battery.25")
            .font(.title2).foregroundStyle(.secondary)
        Text("暂无在线设备").font(.caption).foregroundStyle(.secondary)
    }
}

struct OneBatteryWidgetView: View {
    let entry: WidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let devices = entry.snapshot?.devices ?? []
        Group {
            switch family {
            case .systemSmall:
                SmallView(devices: devices)
            case .systemMedium:
                MediumView(devices: devices)
            case .systemLarge:
                LargeView(devices: devices)
            default:
                MediumView(devices: devices)
            }
        }
        .containerBackground(for: .widget) {
            RoundedRectangle(cornerRadius: 18).fill(Color(nsColor: .windowBackgroundColor))
        }
    }
}

struct OneBatteryWidget: Widget {
    let kind = "OneBatterySpike"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WidgetProvider()) { entry in
            OneBatteryWidgetView(entry: entry)
        }
        .configurationDisplayName("OneBattery")
        .description("鼠标、键盘、耳机电量")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct OneBatteryWidgetBundle: WidgetBundle {
    var body: some Widget { OneBatteryWidget() }
}
