import SwiftUI

struct HistoryView: View {
    @ObservedObject var store: DeviceStore
    var onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("电量历史")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("关闭") { onDone() }
                    .keyboardShortcut(.defaultAction)
            }

            ScrollView {
                VStack(spacing: 10) {
                    if store.readings.isEmpty {
                        Text("暂无历史数据")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        ForEach(store.readings, id: \.id) { reading in
                            historyCard(reading)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 330, height: 620)
    }

    private func historyCard(_ reading: DeviceReading) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Image(systemName: deviceIcon(for: reading.kind))
                    .foregroundStyle(levelColor(reading.level))
                Text(reading.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                Text(reading.level.map { "\($0)%" } ?? "--")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
            }
            HStack(spacing: 5) {
                Text(reading.state.label)
                Text("·")
                Text(reading.observedAt, style: .date)
                Text(reading.observedAt, style: .time)
            }
            .font(.system(size: 9))
            .foregroundStyle(.secondary)

            if reading.historyLevels.count >= 2 {
                HistoryDetailSparkline(
                    levels: reading.historyLevels,
                    color: levelColor(reading.level))
                    .frame(height: 32)
            }
            if let estimate = reading.estimate {
                Text("预计剩余 \(estimate.remainingText)")
                    .font(.system(size: 10))
                Text(
                    "\(estimate.confidence.label) · "
                    + "\(estimate.sessionCount) 次放电 · "
                    + String(format: "%.0f 小时样本", estimate.coveredHours))
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("需要至少一次持续 1 小时、消耗 10% 以上的有效放电")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.55)))
    }
}

private struct HistoryDetailSparkline: View {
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
                    let y = geometry.size.height
                        * (1 - CGFloat(level - minimum) / CGFloat(span))
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }
}
