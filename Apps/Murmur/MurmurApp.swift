import SwiftUI

@main
struct MurmurApp: App {
    @StateObject private var store: JournalStore

    init() {
        Appearance.configure()
        _store = StateObject(wrappedValue: JournalStore())
    }

    var body: some Scene {
        WindowGroup {
            MurmurHomeView()
                .environmentObject(store)
                .accentColor(Ink.primary)
        }
    }
}
