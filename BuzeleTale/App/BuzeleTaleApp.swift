import SwiftUI

@main
struct BuzeleTaleApp: App {
    @State private var auth: AuthSession

    init() {
        ServiceWiring.wire()
        _auth = State(initialValue: AuthSession())
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "liveVideoSelfTest") {
            Task { await ExporterSelfTest.runLive() }
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            root
                .environment(auth)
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
            RootView()
        }
        #else
        RootView()
        #endif
    }
}
