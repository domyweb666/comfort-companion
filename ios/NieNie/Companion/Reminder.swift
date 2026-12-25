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

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
}
