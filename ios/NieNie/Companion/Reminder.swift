import Foundation
import UserNotifications

/// 每天一則提醒寫日記的通知。只排在這支手機上，不經過伺服器。哪幾天要響在 ReminderRules.fires
enum Reminder {
    /// 12-26 以前是一則每天重複的，代號就是這個。那種沒辦法只跳過今天，改成一天一則分開排
    static let id: String = "diary.daily"
    private static func name(_ i: Int) -> String { "\(id).\(i)" }

    /// 問通知權限。問過的話直接回當時的答案
    static func allowed() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [UNAuthorizationOptions.alert, UNAuthorizationOptions.sound])
        } catch {
            return false
        }
    }

    /// 重排接下來的每一則。代號一樣的會被新的蓋掉，多出來的才拿掉。wrote：每篇日記是哪時寫的，那幾天不響
    static func place(minutes: Int, wrote: [Date]) {
        let center = UNUserNotificationCenter.current()
        let calendar = Calendar.current
        let times: [Date] = ReminderRules.fires(now: Date(), minutes: minutes, wrote: wrote, calendar: calendar)
        var extra: [String] = [id]
        for i in 0..<ReminderRules.ahead {
            guard i < times.count else { extra.append(name(i)); continue }
            let content = UNMutableNotificationContent()
            content.body = ReminderRules.body
            content.sound = UNNotificationSound.default
            let when: DateComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: times[i])
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            center.add(UNNotificationRequest(identifier: name(i), content: content, trigger: trigger), withCompletionHandler: nil)
        }
        center.removePendingNotificationRequests(withIdentifiers: extra)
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
            let mine: Bool = response.notification.request.identifier.hasPrefix(Reminder.id)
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
        let all: [String] = [id] + (0..<ReminderRules.ahead).map { (i: Int) -> String in name(i) }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: all)
    }
}
