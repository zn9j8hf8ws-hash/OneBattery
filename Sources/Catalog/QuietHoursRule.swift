import Foundation

enum QuietHoursRule {
    static func isActive(
        now: Date, startMinute: Int, endMinute: Int,
        calendar: Calendar = .current
    ) -> Bool {
        guard (0..<(24 * 60)).contains(startMinute),
              (0..<(24 * 60)).contains(endMinute),
              startMinute != endMinute else {
            return false
        }
        let components = calendar.dateComponents([.hour, .minute], from: now)
        let minute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        if startMinute < endMinute {
            return minute >= startMinute && minute < endMinute
        }
        return minute >= startMinute || minute < endMinute
    }
}
