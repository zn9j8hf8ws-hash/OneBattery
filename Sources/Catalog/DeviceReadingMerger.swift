import Foundation

enum DeviceReadingMerger {
    static func merge(_ readings: [DeviceReading]) -> [DeviceReading] {
        var order = [String]()
        var grouped = [String: [DeviceReading]]()
        for reading in readings {
            let key = reading.mergeKey ?? reading.id
            if grouped[key] == nil {
                order.append(key)
            }
            grouped[key, default: []].append(reading)
        }

        return order.compactMap { key in
            guard let group = grouped[key], !group.isEmpty else { return nil }
            if group.count == 1 { return group[0] }

            let live = group.filter { $0.state == .live }
            let primary = (live.isEmpty ? group : live)
                .max { $0.observedAt < $1.observedAt }!
            let charging: Bool?
            if group.contains(where: { $0.charging == true }) {
                charging = true
            } else if group.contains(where: { $0.charging == false }) {
                charging = false
            } else {
                charging = nil
            }
            let transports = Array(
                Set(group.map(\.transport).filter { !$0.isEmpty }))
                .sorted()
            let details = Array(Set(group.map(\.detail))).sorted()
            return DeviceReading(
                id: key,
                name: primary.name,
                level: primary.level,
                charging: charging,
                detail: details.joined(separator: " / "),
                ok: live.isEmpty == false,
                kind: primary.kind,
                transport: transports.joined(separator: " + "),
                source: primary.source,
                state: live.isEmpty ? primary.state : .live,
                observedAt: group.map(\.observedAt).max() ?? primary.observedAt,
                historyLevels: primary.historyLevels,
                mergeKey: key)
        }
    }
}
