import SwiftUI

@main
struct BuzeleTaleApp: App {
    init() {
        ServiceWiring.wire()
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .preferredColorScheme(.dark)
                .tint(Theme.pink)
        }
    }
}
