import SwiftData
import SwiftUI

@main
struct BaselineApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    private let model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(Theme.text)
        }
        .modelContainer(model.container)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await model.catchUp() }
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// HealthKit can launch the app in the background to deliver new samples. The
    /// observers have to exist before this returns, or the delivery is lost.
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        MainActor.assumeIsolated {
            AppModel.shared.startObserving()
        }
        return true
    }
}
