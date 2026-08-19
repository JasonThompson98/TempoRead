import SwiftUI

@main
struct TempoReadApp: App {
    @StateObject private var store = LibraryStore()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(store)
                .tint(Color(red: 0.28, green: 0.48, blue: 0.96))
                .onOpenURL { url in
                    Task { await store.importDocument(from: url) }
                }
        }
    }
}
