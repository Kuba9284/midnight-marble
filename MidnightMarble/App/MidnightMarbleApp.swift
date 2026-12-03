import SwiftUI

@main
struct MidnightMarbleApp: App {
    @StateObject private var engine = MarbleEngine()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(engine: engine)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
                .onChange(of: scenePhase) { phase in
                    if phase != .active {
                        engine.pauseForBackground()
                    }
                }
        }
    }
}
