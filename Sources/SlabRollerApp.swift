import SwiftUI
import Combine

@main
struct SlabRollerApp: App {
    @StateObject private var store = Store()
    @StateObject private var pool = PoolStore()
    @StateObject private var tycoon = TycoonStore()
    @StateObject private var tycoonData = TycoonData()
    @StateObject private var online = Online()
    @StateObject private var center = AchievementCenter()
    @StateObject private var cardShop = CardShop()
    /// Lets the screenshot step open a chosen tab (e.g. launch with "-startTab 1")
    @State private var tab = UserDefaults.standard.integer(forKey: "startTab")

    init() {
        // Keep downloaded card pictures on the phone so they load instantly
        URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 300_000_000)
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                PacksView()
                    .tabItem { Label("Packs", systemImage: "rectangle.portrait.on.rectangle.portrait.fill") }
                    .tag(0)
                TycoonView()
                    .tabItem { Label("Tycoon", systemImage: "building.columns.fill") }
                    .tag(4)
                SocialView()
                    .tabItem { Label("Friends", systemImage: "person.2.fill") }
                    .tag(1)
                // Forge lives inside Collection now (the hammer button)
                CollectionView()
                    .tabItem { Label("Collection", systemImage: "square.grid.2x2.fill") }
                    .tag(2)
                SettingsView()
                    .tabItem { Label("More", systemImage: "gearshape.fill") }
                    .tag(3)
            }
            .tint(Theme.value)
            .environmentObject(store)
            .environmentObject(pool)
            .environmentObject(tycoon)
            .environmentObject(tycoonData)
            .environmentObject(online)
            .environmentObject(center)
            .environmentObject(cardShop)
            .preferredColorScheme(.dark)
            .task { await pool.refresh() }
            // look for new achievements a moment after anything changes (and when a rip closes)
            .onReceive(store.objectWillChange.merge(with: tycoon.objectWillChange)
                .debounce(for: .seconds(0.7), scheduler: RunLoop.main)) { _ in
                center.check(store: store, tycoon: tycoon, data: tycoonData)
            }
            .onReceive(center.$holds.removeDuplicates().debounce(for: .seconds(0.5), scheduler: RunLoop.main)) { _ in
                center.check(store: store, tycoon: tycoon, data: tycoonData)
            }
            .onAppear {
                // Used only by the screenshot step: lots of play money so big packs can be filmed
                let extra: Double = UserDefaults.standard.double(forKey: "ciBalance")
                if extra > 0 { store.balance = extra }
            }
        }
    }
}
