import SwiftUI
import ClerkKit

@main struct MyApp: App {
    @State private var manager = ProximityManager()

    init() {
        Clerk.configure(publishableKey: "pk_test_c2hpbmluZy1yb2RlbnQtMTc5MS5jbGVyay5hY2NvdW50cy5kZXYk")
    }

    var body: some Scene {
        WindowGroup {
            ContentView(manager: manager)
                .environment(Clerk.shared)
                .onAppear { manager.resumeInForeground() }
        }
    }
}
