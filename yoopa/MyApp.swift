import SwiftUI
import FirebaseCore
import UIKit

@MainActor
final class YoopaAppDelegate: NSObject, UIApplicationDelegate {
    let runtime = ProximityRuntime()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        FirebaseApp.configure()
        runtime.start()
        return true
    }
}

@main struct MyApp: App {
    @UIApplicationDelegateAdaptor(YoopaAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView(runtime: appDelegate.runtime)
        }
    }
}
