import Foundation
import UserNotifications

// 测试通知：触发系统授权弹窗并投递一条通知，用于真机验证通知链路。
enum NotificationTester {
    static func send() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let c = UNMutableNotificationContent()
            c.title = "OneBattery 测试通知"
            c.body = "低电量通知链路正常"
            let req = UNNotificationRequest(
                identifier: "ob-test-\(Date().timeIntervalSince1970)",
                content: c, trigger: nil)
            center.add(req)
        }
    }
}
