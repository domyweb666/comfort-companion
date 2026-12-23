import SwiftUI

@main
struct CloudCompanionApp: App {
    @StateObject private var controller: SlimeController
    @StateObject private var companion: CompanionModel

    init() {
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
