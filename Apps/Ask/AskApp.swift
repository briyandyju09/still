import SwiftUI

@main
struct AskApp: App {
    @StateObject private var store = ChatStore()

    init() {
        Appearance.configure()
    }

    var body: some Scene {
        WindowGroup {
            ChatListView()
                .environmentObject(store)
        }
    }
}
