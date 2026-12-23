import SwiftUI

@main
struct CloudCompanionApp: App {
    @StateObject private var controller = SlimeController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(controller)
        }
    }
}
