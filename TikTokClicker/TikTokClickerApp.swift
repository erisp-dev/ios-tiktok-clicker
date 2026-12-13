import SwiftUI

@main
struct TikTokClickerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var engine = ClickerEngine()

    var body: some Scene {
        WindowGroup {
            ContentView(engine: engine)
                .preferredColorScheme(.dark)
                .statusBarHidden(false)
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .background {
                        engine.handleAppBackgrounded()
                    }
                }
        }
    }
}
