import SwiftUI

@main
struct MarioTestApp: App {
    var body: some Scene {
        WindowGroup {
            GameView()
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}
