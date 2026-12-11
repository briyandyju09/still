import SwiftUI

@main
struct PaneApp: App {
    @StateObject private var store: PaneStore
    @StateObject private var web: WebController

    init() {
        Appearance.configure()
        let store = PaneStore()
        _store = StateObject(wrappedValue: store)
        _web = StateObject(wrappedValue: WebController(store: store))
    }

    var body: some Scene {
        WindowGroup {
            BrowserView(web: web)
                .environmentObject(store)
                .accentColor(Ink.primary)
                .onOpenURL(perform: handle)
        }
    }

    /// http(s) links when Pane is the default browser; pane://open?url=… and pane://search?q=… otherwise.
    private func handle(_ url: URL) {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "http" || scheme == "https" {
            web.open(url)
            return
        }
        guard scheme == "pane",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return }
        if let raw = items.first(where: { $0.name == "url" })?.value, let target = store.destination(for: raw) {
            web.open(target)
        } else if let q = items.first(where: { $0.name == "q" })?.value, let target = store.engine.url(for: q) {
            web.open(target)
        }
    }
}
