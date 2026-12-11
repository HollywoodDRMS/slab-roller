import SwiftUI

@main
struct SlabRollerApp: App {
    @StateObject private var store = Store()
    /// Lets the screenshot step open a chosen tab (e.g. launch with "-startTab 1")
    @State private var tab = UserDefaults.standard.integer(forKey: "startTab")

    init() {
        // Keep downloaded card pictures on the phone so they load instantly
        URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 300_000_000)
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                RollView()
                    .tabItem { Label("Roll", systemImage: "sparkles") }
                    .tag(0)
                CollectionView()
                    .tabItem { Label("Collection", systemImage: "square.grid.2x2.fill") }
                    .tag(1)
                SettingsView()
                    .tabItem { Label("More", systemImage: "gearshape.fill") }
                    .tag(2)
            }
            .tint(Theme.value)
            .environmentObject(store)
            .preferredColorScheme(.dark)
            .task { await ImageResolver.shared.prefetchAll() }
        }
    }
}
