import SwiftUI

@main
struct SlabRollerApp: App {
    @StateObject private var store = Store()

    init() {
        // Keep downloaded card pictures on the phone so they load instantly
        URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 300_000_000)
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                RollView()
                    .tabItem { Label("Roll", systemImage: "sparkles") }
                CollectionView()
                    .tabItem { Label("Collection", systemImage: "square.grid.2x2.fill") }
                SettingsView()
                    .tabItem { Label("More", systemImage: "gearshape.fill") }
            }
            .tint(Theme.value)
            .environmentObject(store)
            .preferredColorScheme(.dark)
            .task { await ImageResolver.shared.prefetchAll() }
        }
    }
}
