import Foundation
import UserNotifications

/// 每天一則提醒寫日記的通知。只排在這支手機上，不經過伺服器。時間怎麼算在 ReminderRules
enum Reminder {
    static let id: String = "diary.daily"

    /// 排好每天的通知。還沒問過權限會先問；沒拿到權限回 false，什麼都不排
    static func schedule(minutes: Int) async -> Bool {
        let center = UNUserNotificationCenter.current()
        var allowed: Bool = false
        do {
            allowed = try await center.requestAuthorization(options: [UNAuthorizationOptions.alert, UNAuthorizationOptions.sound])
        } catch {
            allowed = false
        }
        guard allowed else { return false }
        let p = ReminderRules.parts(minutes)
        var when = DateComponents()
        when.hour = p.hour
        when.minute = p.minute
        let content = UNMutableNotificationContent()
        content.body = ReminderRules.body
        content.sound = UNNotificationSound.default
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
        center.removePendingNotificationRequests(withIdentifiers: [id])
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        } catch {
            return false
        }
        return true
    }

    /// 點了通知進來、還沒帶去寫日記頁。App 還沒開好就點的話，畫面出來時看這個
    static var tapped: Bool = false
    /// 畫面已經在的時候點通知，發這個
    static let tapName = Notification.Name("diary.reminder.tapped")
    private static let watcher = Watcher()

    /// App 一開就要叫：之後點通知才收得到
    static func listen() { UNUserNotificationCenter.current().delegate = watcher }

    private final class Watcher: NSObject, UNUserNotificationCenterDelegate {
        func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
            let mine: Bool = response.notification.request.identifier == Reminder.id
            DispatchQueue.main.async {
                if mine {
                    Reminder.tapped = true
                    NotificationCenter.default.post(name: Reminder.tapName, object: nil)
                }
                completionHandler()
            }
        }
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
}
