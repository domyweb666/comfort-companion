import SwiftUI

@main
struct CloudCompanionApp: App {
    @StateObject private var controller: SlimeController
    @StateObject private var companion: CompanionModel

    init() {
        Reminder.listen()   // 點提醒的通知要直接進寫日記頁，得在 App 開好之前就接上
        let c = SlimeController()
        _controller = StateObject(wrappedValue: c)
        _companion = StateObject(wrappedValue: CompanionModel(rig: c.rig))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(controller)
                .environmentObject(companion)
        }
    }
}
