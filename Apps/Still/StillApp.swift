import SwiftUI
import UserNotifications

@main
struct StillApp: App {
    @UIApplicationDelegateAdaptor(StillAppDelegate.self) private var delegate
    @StateObject private var store = StillStore()
    @Environment(\.scenePhase) private var phase

    init() {
        Appearance.configure()
        StillFonts.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .onChange(of: phase) { p in
                    if p == .active { store.reload() }
                }
        }
    }
}

final class StillAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // Show the "focus done" banner even while Still is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

enum StillTab: Hashable { case today, focus, settings }

struct RootView: View {
    @EnvironmentObject private var store: StillStore
    @State private var tab: StillTab = .today
    @State private var focusAdd = false
    @State private var showCountdowns = false

    var body: some View {
        TabView(selection: $tab) {
            TodayScreen(focusAdd: $focusAdd)
                .tabItem { Label("Today", systemImage: "circle.grid.2x2") }
                .tag(StillTab.today)
            FocusScreen()
                .tabItem { Label("Focus", systemImage: "timer") }
                .tag(StillTab.focus)
            SettingsScreen(showCountdowns: $showCountdowns)
                .tabItem { Label("Setup", systemImage: "slider.horizontal.3") }
                .tag(StillTab.settings)
        }
        .accentColor(Ink.primary)
        .overlay(alignment: .top) { ToastView() }
        .onOpenURL(perform: handle)
    }

    private func handle(_ url: URL) {
        guard url.scheme == "still" else { return }
        let id = url.pathComponents.dropFirst().first.flatMap(UUID.init(uuidString:))
        switch url.host {
        case "did":
            tab = .today
            if let id { store.toggleHabit(id: id) }
        case "task":
            tab = .today
            if let id { store.toggleTask(id: id) }
        case "add":
            tab = .today
            focusAdd = true
        case "focus":
            tab = .focus
        case "countdowns":
            tab = .settings
            showCountdowns = true
        default:
            tab = .today
        }
    }
}

struct ToastView: View {
    @EnvironmentObject private var store: StillStore

    var body: some View {
        Group {
            if let t = store.toast {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(t.title).font(Typo.semibold(13)).foregroundColor(Ink.inverse.opacity(0.7)).lineLimit(1)
                        Text(t.value).font(Typo.black(22)).foregroundColor(Ink.inverse)
                    }
                    Spacer(minLength: 8)
                    if let undo = t.undo {
                        Button("Undo") {
                            undo()
                            withAnimation { store.toast = nil }
                        }
                        .font(Typo.bold(15))
                        .foregroundColor(Ink.inverse)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Ink.primary))
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: store.toast)
    }
}
