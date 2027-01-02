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
    @ObservedObject private var events = Events.shared
    @ObservedObject private var updates = Updates.shared
    @ObservedObject private var cloud = CloudSave.shared
    @ObservedObject private var fly = FlyToCollection.shared
    @State private var showRestore = false
    private let poller = Timer.publish(every: 20, on: .main, in: .common).autoconnect()
    /// Lets the screenshot step open a chosen tab (e.g. launch with "-startTab 1")
    @State private var tab = UserDefaults.standard.integer(forKey: "startTab")
    @Environment(\.scenePhase) private var phase

    init() {
        // Keep downloaded card pictures on the phone so they load instantly
        URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 300_000_000)
        ErrorLog.installCrashCatcher()
        // wishlist price alerts in the background (must be set up before the app finishes launching)
        PriceAlerts.register()
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                PacksView()
                    .tabEnter(tab == 0)
                    .tabItem { Label("Packs", systemImage: "rectangle.portrait.on.rectangle.portrait.fill") }
                    .tag(0)
                TycoonView()
                    .tabEnter(tab == 4)
                    .tabItem { Label("Tycoon", systemImage: "building.columns.fill") }
                    .tag(4)
                SocialView()
                    .tabEnter(tab == 1)
                    .tabItem { Label("Friends", systemImage: "person.2.fill") }
                    .tag(1)
                // Forge lives inside Collection now (the hammer button)
                CollectionView()
                    .tabEnter(tab == 2)
                    .tabItem { Label("Collection", systemImage: "square.grid.2x2.fill") }
                    .badge(fly.unseen)
                    .tag(2)
                SettingsView()
                    .tabEnter(tab == 3)
                    .tabItem { Label("More", systemImage: "gearshape.fill") }
                    .tag(3)
            }
            .tint(Theme.accentText)
            .environmentObject(store)
            .environmentObject(pool)
            .environmentObject(tycoon)
            .environmentObject(tycoonData)
            .environmentObject(online)
            .environmentObject(center)
            .environmentObject(cardShop)
            .preferredColorScheme(.dark)
            .task {
                // binders and the Pokédex: note every card already in the collection
                _ = Facts.shared
                _ = Dex.shared
                Album.shared.add(pulls: store.pulls)
                Album.shared.add(owned: tycoon.cards)
                PlayClock.shared.start()
                ValueHistory.shared.record(store: store, tycoon: tycoon)
                // download whatever changed on GitHub since last time (prices, sets, Pokédex...)
                Task { await updates.check(pool: pool, data: tycoonData, force: true) }
                // sign back in quietly, so friends' pulls and gifts can show up anywhere in the app
                Events.shared.tycoon = tycoon
                if UserDefaults.standard.bool(forKey: "demoAdmin") { await online.demo(pool: pool) }
                if !UserDefaults.standard.bool(forKey: "demoVersus") {
                    await online.loadMe()
                    if online.isAdmin && UserDefaults.standard.bool(forKey: "fakeFriendOn") { online.setFakeFriend(true) }
                    await online.loadFriends()
                    // moved data waiting from an old phone? otherwise keep the cloud save fresh
                    await cloud.checkWaiting(online: online)
                    await cloud.upload(online: online)
                    await online.poll(store: store, tycoon: tycoon, data: tycoonData)
                }
            }
            // look for new achievements a moment after anything changes (and when a rip closes)
            .onReceive(store.objectWillChange.merge(with: tycoon.objectWillChange)
                .debounce(for: .seconds(0.7), scheduler: RunLoop.main)) { _ in
                center.check(store: store, tycoon: tycoon, data: tycoonData)
                ValueHistory.shared.record(store: store, tycoon: tycoon)
                SetRewards.check(album: Album.shared, data: tycoonData)
            }
            .onReceive(center.$holds.removeDuplicates().debounce(for: .seconds(0.5), scheduler: RunLoop.main)) { _ in
                center.check(store: store, tycoon: tycoon, data: tycoonData)
            }
            // friends' pulls, gifts and live battle invites, every 20 seconds while the app is open
            .onReceive(poller) { _ in
                guard UserDefaults.standard.bool(forKey: "demoVersus") == false else { return }
                Task {
                    await online.poll(store: store, tycoon: tycoon, data: tycoonData)
                    await cloud.upload(online: online)   // only every few minutes, and only if something changed
                    await SharedBinders.shared.contribute(online: online, data: tycoonData)   // every 2 minutes
                }
            }
            // time played: counts only while the app is on screen
            .onChange(of: phase) { now in
                if now == .active {
                    PlayClock.shared.start()
                    // back in the app after a while: look for new data again
                    Task { await updates.check(pool: pool, data: tycoonData) }
                } else {
                    PlayClock.shared.stop()
                }
                // wishlist price alerts: let iPhone check prices now and then while the app is closed
                if now == .background {
                    PriceAlerts.schedule()
                    // leaving the app: save to the cloud right away (iPhone gives a few seconds for it)
                    let task = UIApplication.shared.beginBackgroundTask(withName: "cloud-save")
                    Task {
                        await cloud.upload(online: online, now: true)
                        UIApplication.shared.endBackgroundTask(task)
                    }
                }
            }
            .sheet(item: $events.announcement) { e in AnnouncementView(event: e) }
            .overlay(alignment: .top) { UpdateBanner() }
            .overlay { FlyingCardsOverlay() }
            .onChange(of: tab) { now in if now == 2 { fly.unseen = 0 } }
            .onReceive(cloud.$waiting) { from in if from != nil { showRestore = true } }
            .sheet(isPresented: $showRestore) {
                RestoreWaitingView(from: cloud.waiting ?? "your old account")
                    .environmentObject(online)
            }
            .sheet(item: $updates.newBuild) { release in
                NewBuildView(release: release)
                    .presentationDetents([.large])
            }
            .fullScreenCover(item: $online.pendingGift, onDismiss: {
                Task { await online.loadGifts() }
            }) { gift in GiftOpenView(gift: gift).environmentObject(online).environmentObject(store).environmentObject(tycoon) }
            .onAppear {
                // Used only by the screenshot step: lots of play money so big packs can be filmed
                let extra: Double = UserDefaults.standard.double(forKey: "ciBalance")
                if extra > 0 { store.balance = extra }
                if extra > 0, UserDefaults.standard.integer(forKey: "autoBulk") > 0 || UserDefaults.standard.bool(forKey: "autoVault") { tycoon.balance = extra }
            }
        }
    }
}
