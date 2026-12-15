import SwiftUI

// MARK: - 环形布局

struct RingCard: View {
    let reading: DeviceReading

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(levelColor(reading.level).opacity(0.2), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: reading.level.map { CGFloat($0) / 100.0 } ?? 0)
                    .stroke(levelColor(reading.level),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 1) {
                    Image(systemName: deviceIcon(for: reading.kind))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(levelColor(reading.level))
                    Text(reading.level.map { "\($0)%" } ?? "--")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                }
            }
            .frame(width: 50, height: 50)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(reading.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if reading.charging == true {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9)).foregroundStyle(.green)
                    }
                    if reading.state != .live {
                        Text(reading.state.label)
                            .font(.system(size: 8, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Text(secondaryText)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(cardFill))
        .opacity(reading.state.cardOpacity)
    }

    private var secondaryText: String {
        if let estimate = reading.estimate {
            return "预计剩余 \(estimate.remainingText)"
        }
        if reading.charging == true {
            return "正在充电"
        }
        return "续航估算中"
    }
}

// MARK: - 电量条布局

struct BarCard: View {
    let reading: DeviceReading

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: deviceIcon(for: reading.kind))
                    .font(.system(size: 12))
                    .foregroundStyle(levelColor(reading.level))
                Text(reading.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if reading.charging == true {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9)).foregroundStyle(.green)
                }
                Text(reading.level.map { "\($0)%" } ?? "--")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(levelColor(reading.level))
                    .monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(levelColor(reading.level).opacity(0.18))
                    RoundedRectangle(cornerRadius: 4)
                        .fill(levelColor(reading.level))
                        .frame(width: reading.level.map {
                            geo.size.width * CGFloat($0) / 100.0
                        } ?? 0)
                }
            }
            .frame(height: 8)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(cardFill))
        .opacity(reading.state.cardOpacity)
    }
}

// MARK: - 网格布局

struct GridCard: View {
    let reading: DeviceReading

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: deviceIcon(for: reading.kind))
                .font(.system(size: 20))
                .foregroundStyle(levelColor(reading.level))
            Text(reading.name)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
            Text(reading.level.map { "\($0)%" } ?? "--")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(levelColor(reading.level))
                .monospacedDigit()
            if reading.charging == true {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 9)).foregroundStyle(.green)
            }
            if reading.state != .live {
                Text(reading.state.label)
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 10).fill(cardFill))
        .opacity(reading.state.cardOpacity)
    }
}

// MARK: - 配色

private var cardFill: Color {
    Color(NSColor.controlBackgroundColor).opacity(0.55)
}

// MARK: - 卡片明暗规则

extension DeviceState {
    /// 只有真正没连上（离线 / 休眠）才压暗。
    /// 冷却中的 stale 拿到的仍是有效读数，按正常亮度显示。
    var cardOpacity: Double {
        switch self {
        case .offline, .asleep: return 0.65
        default: return 1
        }
    }
}

extension View {
    func applyTheme(_ theme: ThemeKind) -> some View {
        switch theme {
        case .automatic: return AnyView(self)
        case .light: return AnyView(self.environment(\.colorScheme, .light))
        case .dark: return AnyView(self.environment(\.colorScheme, .dark))
        case .contrast:
            // 深色 + 不透明高饱和底色，强化对比
            return AnyView(self
                .environment(\.colorScheme, .dark)
                .background(Color.black))
        }
    }
}
