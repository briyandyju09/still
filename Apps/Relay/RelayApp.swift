import SwiftUI
import UIKit
import BackgroundTasks
import UserNotifications

@main
struct RelayApp: App {
    @UIApplicationDelegateAdaptor(RelayAppDelegate.self) private var delegate
    @StateObject private var store = RelayStore.shared
    @StateObject private var dir = Directory.shared
    @Environment(\.scenePhase) private var phase

    init() {
        SlackAppearance.configure()
        ImagePipeline.shared.scale = UIScreen.main.scale
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(dir)
                .onOpenURL { store.handle(url: $0) }
                .onChange(of: phase) { p in
                    switch p {
                    case .active:
                        Task { await store.refreshHome(full: false) }
                    case .background:
                        RelayBackground.schedule()
                    default:
                        break
                    }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: RelayStore

    var body: some View {
        Group {
            if store.isSignedIn {
                MainTabs()
            } else {
                OnboardingView()
            }
        }
        .accentColor(S.link)
    }
}

final class RelayAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        RelayBackground.register()
        return true
    }

    // In-app: no banners. You're already here.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if let channel = info["channel"] as? String {
            let thread = info["thread"] as? String
            Task { @MainActor in
                RelayStore.shared.link = ConversationLink(channelID: channel, threadTs: thread)
            }
        }
        completionHandler()
    }
}

/// BGAppRefreshTask that checks DMs + mentions and posts local notifications.
enum RelayBackground {
    static let identifier = "xyz.briyan.relay.refresh"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(refresh)
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGAppRefreshTask) {
        schedule()
        let work = Task { @MainActor in
            await RelayStore.shared.backgroundCheck()
            task.setTaskCompleted(success: !Task.isCancelled)
        }
        task.expirationHandler = { work.cancel() }
    }
}
