import SwiftUI

@main
struct BuzeleTaleApp: App {
    init() {
        ServiceWiring.wire()
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "liveVideoSelfTest") {
            Task { await ExporterSelfTest.runLive() }
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            root
                .preferredColorScheme(.dark)
                .tint(Theme.pink)
        }
    }

    @ViewBuilder
    private var root: some View {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "companionDemo") {
            CompanionDemoView()
        } else {
            HomeView()
        }
        #else
        HomeView()
        #endif
    }
}
