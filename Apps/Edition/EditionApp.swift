import SwiftUI
import UIKit

@main
struct EditionApp: App {
    @UIApplicationDelegateAdaptor(EditionAppDelegate.self) private var appDelegate
    @StateObject private var store = EditionStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Appearance.configure()
    }

    var body: some Scene {
        WindowGroup {
            EditionHomeView()
                .environmentObject(store)
                .onAppear { store.refreshIfNeeded() }
                .onChange(of: scenePhase) { phase in
                    switch phase {
                    case .active: store.refreshIfNeeded()
                    case .background: EditionBackground.schedule()
                    default: break
                    }
                }
        }
    }
}

final class EditionAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Must register before launch finishes.
        EditionBackground.register()
        EditionBackground.schedule()
        return true
    }
}
