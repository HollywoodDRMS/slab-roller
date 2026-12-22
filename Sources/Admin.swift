import SwiftUI
import UniformTypeIdentifiers

// The admin panel: only for the player named "Brenden" (the server checks the name too).
// Test tools for every part of the app, plus a look at every player and their activity.

// MARK: - Server calls only the admin can make

struct AdminActivity {
    var feed: [FeedPost] = []
    var trades: [Trade] = []
    var gifts: [Gift] = []
    var battles: [Battle] = []
    var live: [LiveBattle] = []
    var ladders: [Ladder] = []
}

extension Online {
    func adminPlayers() async -> [Player] {
        guard let d = try? await request("/rest/v1/players?select=*&order=updated_at.desc&limit=200"),
              let list = try? decode([Player].self, d) else { return [] }
        for p in list { names[p.id] = p.username }
        return list
    }

    func adminActivity() async -> AdminActivity {
        var a = AdminActivity()
        func get<T: Decodable>(_ path: String, _ type: T.Type) async -> T? {
            guard let d = try? await request(path) else { return nil }
            return try? decode(type, d)
        }
        a.feed = await get("/rest/v1/feed?select=*&order=created_at.desc&limit=60", [FeedPost].self) ?? []
        a.trades = await get("/rest/v1/trades?select=*&order=created_at.desc&limit=40", [Trade].self) ?? []
        a.gifts = await get("/rest/v1/gifts?select=*&order=created_at.desc&limit=40", [Gift].self) ?? []
        a.battles = await get("/rest/v1/battles?select=*&order=created_at.desc&limit=40", [Battle].self) ?? []
        a.live = await get("/rest/v1/live_battles?select=*&order=created_at.desc&limit=40", [LiveBattle].self) ?? []
        a.ladders = await get("/rest/v1/ladders?select=*&order=created_at.desc&limit=40", [Ladder].self) ?? []
        return a
    }

    /// Money that arrives like a gift: "tycoon" or "play"
    func adminSendMoney(to player: Player, amount: Double, kind: String, note: String) async throws {
        guard let me else { throw OnlineError.off }
        let body = try JSONSerialization.data(withJSONObject: [
            "from_id": me.id.uuidString, "to_id": player.id.uuidString, "money": amount, "money_kind": kind,
            "note": String(note.prefix(140)),
        ])
        _ = try await request("/rest/v1/gifts", method: "POST", body: body, prefer: "return=minimal")
    }

    /// Any card, made out of thin air, sent as a gift
    func adminSendCard(to player: Player, card: PoolCard, note: String) async throws {
        guard let me else { throw OnlineError.off }
        struct New: Codable { let from_id: UUID; let to_id: UUID; let item: TradeItem; let note: String }
        let item = TradeItem(pull: PackPull(card: card, tier: "Gift"))
        let body = try JSONEncoder().encode(New(from_id: me.id, to_id: player.id, item: item, note: String(note.prefix(140))))
        _ = try await request("/rest/v1/gifts", method: "POST", body: body, prefer: "return=minimal")
    }

    func adminSetHidden(_ player: Player, _ hidden: Bool) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["hidden": hidden])
        _ = try await request("/rest/v1/players?id=eq.\(player.id.uuidString)", method: "PATCH", body: body, prefer: "return=minimal")
    }

    func adminResetStats(_ player: Player) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["collection_value": 0, "tycoon_net_worth": 0, "packs_opened": 0,
                                                               "race_gain": 0, "showcase": [], "shelf": []])
        _ = try await request("/rest/v1/players?id=eq.\(player.id.uuidString)", method: "PATCH", body: body, prefer: "return=minimal")
    }

    func adminDelete(_ player: Player) async throws {
        _ = try await request("/rest/v1/players?id=eq.\(player.id.uuidString)", method: "DELETE", prefer: "return=minimal")
    }

    /// How long a round trip to the server takes, in milliseconds
    func ping() async -> Int? {
        let start = Date()
        guard (try? await request("/rest/v1/events?select=id&limit=1")) != nil else { return nil }
        return Int(Date().timeIntervalSince(start) * 1000)
    }
}

// MARK: - The panel

struct AdminPanel: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var pool: PoolStore
    @EnvironmentObject var data: TycoonData
    @EnvironmentObject var online: Online
    @EnvironmentObject var center: AchievementCenter
    @EnvironmentObject var shop: CardShop
    @State private var slabCash = ""
    @State private var tycoonCash = ""
    @State private var testTier = 6
    @State private var testLevel = 5
    @State private var opening: OpenRequest?
    @State private var bulk = ""
    @State private var picking = false
    @State private var giftTest: Gift?
    @State private var watching: LiveBattle?
    @State private var completing = false
    @State private var boxFor: TycoonSetInfo?
    @State private var boxOpened: OpenedProduct?
    @State private var note = ""
    @State private var pingText = ""
    @State private var confirmWipe = false
    @AppStorage("fakeFriendOn") private var fakeOn = false

    var body: some View {
        List {
            Section("Who you are") {
                LabeledContent("Signed in as", value: online.me?.username ?? "—")
                LabeledContent("Server", value: pingText.isEmpty ? "tap to test" : pingText)
                    .onTapGesture { Task { pingText = await online.ping().map { "\($0) ms" } ?? "can't reach it" } }
            }

            Section("Players & activity") {
                NavigationLink { AdminPlayersView() } label: { Label("All players", systemImage: "person.3.fill") }
                NavigationLink { AdminActivityView() } label: { Label("All activity", systemImage: "list.bullet.rectangle.portrait") }
                NavigationLink { AdminEventsView() } label: { Label("Events & announcements", systemImage: "megaphone.fill") }
                NavigationLink { AdminTransferView() } label: { Label("Move a player's data", systemImage: "arrow.right.arrow.left.circle.fill") }
            }

            Section("Money") {
                HStack {
                    TextField("Play money", text: $slabCash).keyboardType(.decimalPad)
                    Button("Set") { if let v = Double(slabCash) { store.balance = v; done() } }
                }
                HStack {
                    TextField("Tycoon cash", text: $tycoonCash).keyboardType(.decimalPad)
                    Button("Set") { if let v = Double(tycoonCash) { tycoon.balance = v; done() } }
                }
                HStack {
                    Button("+$1k play") { store.balance += 1_000; done() }.buttonStyle(.bordered)
                    Button("+$10k play") { store.balance += 10_000; done() }.buttonStyle(.bordered)
                    Button("+$10k tycoon") { tycoon.balance += 10_000; done() }.buttonStyle(.bordered)
                }
                .font(.system(size: 13))
                LabeledContent("Play money", value: money(store.balance))
                LabeledContent("Tycoon cash", value: money(tycoon.balance))
            }

            Section {
                Picker("Pack", selection: $testTier) {
                    ForEach(Packs.tiers.indices, id: \.self) { i in Text(Packs.tiers[i].name).tag(i) }
                }
                Picker("Reveal colour", selection: $testLevel) {
                    ForEach(0..<6, id: \.self) { i in Text(["Grey", "Green", "Blue", "Purple", "Red", "Gold"][i]).tag(i) }
                }
                Button("Open it free with that reveal") { testReveal() }
                Button(store.forcedNext == nil ? "Force the next pull: pick a card…" : "Next pull: \(store.forcedNext?.name ?? "")") {
                    picking = true
                }
                Button("Free pack (no cost, normal odds)") {
                    var t = Packs.tiers[testTier]; t.free = true
                    opening = OpenRequest(tier: t, count: 1)
                }
                Button("Simulate 1,000 opens of this pack") { simulate() }
                if !bulk.isEmpty { Text(bulk).font(.system(size: 12, design: .monospaced)) }
            } header: { Text("Pack tests") }

            Section("Tycoon tests") {
                Button("Next card sent to grading gets a 10") { TycoonStore.forcedGrade = 10; done() }
                Button("Finish all grading now") { skip(60 * 60 * 24 * 30) }
                Button("Complete a set…") { completing = true }
                Button("Free booster box…") { boxFor = data.sets.first { $0.products.contains { $0.kind == "box" } } }
                Button("Shop: +500 XP") { shop.addXP(500); done() }
                Button("Shop: one hour of customers") { shop.skip(3600); _ = shop.tick(tycoon, data: data); done() }
            }

            Section("Time travel") {
                Button("Skip 1 hour (grading, shop)") { skip(3600) }
                Button("Skip 1 day") { skip(86_400) }
                Button("Restart my weekly race from now") { Task { await online.resetRace(store: store, tycoon: tycoon); done() } }
            }

            Section("Effects, sounds and vibration") {
                ForEach(0..<6, id: \.self) { level in
                    Button("Vibration level \(level)") { Haptics.pull(level: level) }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach([Sound.tear, .flick, .whoosh, .reveal, .ding, .coin, .unlock, .thud, .rise], id: \.self) { s in
                            Button("\(String(describing: s))") { SFX.play(s) }.buttonStyle(.bordered).font(.system(size: 12))
                        }
                    }
                }
                Button("Achievement banner") { center.announce(title: "Test banner", detail: "This is what a banner looks like", icon: "star.fill") }
                Button("Money milestone celebration") { center.testMilestone(1_000) }
                Button("Wishlist hit celebration") {
                    Haptics.pull(level: 5)
                    center.announce(title: "Wishlist hit!", detail: "You pulled a test card", icon: "star.circle.fill")
                }
                Button("Gift unwrap") {
                    if let c = pool.randomCard(from: 20, to: 200), let me = online.me {
                        giftTest = Gift(id: UUID(), from_id: me.id, to_id: me.id, item: TradeItem(pull: PackPull(card: c, tier: "Test")),
                                        note: "Just testing the wrapping paper", opened: true)
                    }
                }
            }

            Section("Binders, Pokédex & recap") {
                Button("Fill binders & Pokédex with test cards") {
                    Task { await Album.shared.demoFill(data: data, pool: pool, force: true); done() }
                }
                Button("Make a test weekly recap") { Journal.shared.demo(pool: pool, force: true); done() }
                Button("Clear binders & Pokédex", role: .destructive) { Album.shared.wipe(); done() }
            }

            Section("Achievements") {
                Button("Unlock all (no cash)") { center.unlockAll(); done() }
                Button("Reset all", role: .destructive) { center.resetAll(); done() }
            }

            Section {
                Toggle("Pretend friend (TestBuddy)", isOn: $fakeOn)
                    .onChange(of: fakeOn) { on in online.setFakeFriend(on) }
                if fakeOn {
                    Button("TestBuddy pulls something") { online.fakePull(pool: pool) }
                    Button("TestBuddy reacts to your pull") { online.fakeReact() }
                    Button("TestBuddy sends a gift") { online.fakeGift(pool: pool) }
                    Button("Live battle against TestBuddy") { watching = online.fakeLiveBattle(pool: pool) }
                }
            } header: { Text("Pretend friend") } footer: {
                Text("Only on this phone. Lets you test the feed, gifts and live battles alone.")
            }

            Section("Debug") {
                NavigationLink { ErrorLogView() } label: { Label("Error & crash log (\(ErrorLog.entries.count))", systemImage: "ladybug.fill") }
                NavigationLink { BackupView() } label: { Label("Backup & restore", systemImage: "externaldrive.fill") }
                Button("Check friends, gifts and events now") {
                    Task { await online.poll(store: store, tycoon: tycoon, data: data); await Events.shared.load(online); done() }
                }
                Button("Refresh prices, sets and Wife Pack now") {
                    Task { await pool.refresh(); await data.refresh(); await WifeCards.shared.refresh(); done() }
                }
                Button("Show live battle invites again") {
                    UserDefaults.standard.removeObject(forKey: "live-invites-seen"); done()
                }
                LabeledContent("Cards in packs", value: "\(pool.cards.count)")
                LabeledContent("Prices from", value: pool.updated)
                LabeledContent("Tycoon sets", value: "\(data.sets.count)")
                LabeledContent("Wife Pack cards", value: "\(WifeCards.shared.cards.count)")
                LabeledContent("Picture cache", value: "\(URLCache.shared.currentDiskUsage / 1_000_000) MB")
                Button("Clear picture cache") { URLCache.shared.removeAllCachedResponses(); done() }
                Button("Wipe everything on this phone…", role: .destructive) { confirmWipe = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Admin")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            slabCash = String(format: "%.2f", store.balance)
            tycoonCash = String(format: "%.2f", tycoon.balance)
        }
        .sheet(isPresented: $picking) {
            NavigationStack { AdminCardPicker { card in store.forcedNext = card; picking = false } }
        }
        .sheet(isPresented: $completing) {
            NavigationStack { AdminSetPicker { info in complete(info); completing = false } }
        }
        .sheet(item: $boxFor) { _ in
            NavigationStack { AdminSetPicker(boxesOnly: true) { info in openBox(info) } }
        }
        .fullScreenCover(item: $opening) { r in OpeningView(tier: r.tier, count: r.count).holdsPopups() }
        .fullScreenCover(item: $giftTest) { g in GiftOpenView(gift: g) }
        .fullScreenCover(item: $watching) { b in LiveBattleScreen(battleID: b.id) }
        .fullScreenCover(item: $boxOpened) { o in TycoonRip(opened: o).holdsPopups() }
        .confirmationDialog("Delete every pull, card, slab and setting on this phone? Your online account stays.",
                            isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("Wipe everything", role: .destructive) { BackupView.wipe() }
        }
    }

    private func done() { Haptics.notify(.success) }

    /// Opens a free pack whose pull lands in the chosen colour band
    private func testReveal() {
        var t = Packs.tiers[testTier]
        t.free = true
        let bands = t.bands
        guard !bands.isEmpty else { return }
        let i = min(testLevel, bands.count - 1)
        let b = bands[testLevel >= 5 ? bands.count - 1 : i]
        store.forcedNext = pool.randomCard(from: b.low, to: b.high)
        opening = OpenRequest(tier: t, count: 1)
    }

    private func simulate() {
        let t = Packs.tiers[testTier]
        var total: Double = 0, best: Double = 0, slabs = 0
        let n = 1000
        for _ in 0..<n {
            guard let c = store.draw(t, pool: pool) else { continue }
            total += c.price
            best = max(best, c.price)
            if c.grade != nil { slabs += 1 }
        }
        let avg = total / Double(n)
        bulk = "\(t.name) × \(n)\naverage \(money(avg)) (\(t.price > 0 ? String(format: "%.0f%%", avg / t.price * 100) : "free") of price)\nbest \(money(best)) · slabs \(slabs) (\(slabs * 100 / n)%)\nluck boost ×\(String(format: "%.1f", Luck.multiplier))"
    }

    private func skip(_ seconds: Double) {
        var jobs = tycoon.grading
        for i in jobs.indices { if let s = jobs[i].sentAt { jobs[i].sentAt = s.addingTimeInterval(-seconds) } }
        tycoon.grading = jobs
        shop.skip(seconds)
        _ = shop.tick(tycoon, data: data)
        done()
    }

    private func complete(_ info: TycoonSetInfo) {
        Task {
            guard let set = await data.load(info) else { return }
            var have = Set(tycoon.cards.filter { $0.setID == info.id }.map { $0.cardID })
            for c in set.cards where !have.contains(c.id) {
                tycoon.cards.append(OwnedCard(card: c, set: info))
                have.insert(c.id)
            }
            done()
        }
    }

    private func openBox(_ info: TycoonSetInfo) {
        Task {
            guard let set = await data.load(info), let box = info.products.first(where: { $0.kind == "box" }) else { return }
            let free = TycoonProduct(kind: "box", name: box.name, price: 0, image: box.image)
            guard let packs = tycoon.buy(free, set: set) else { return }
            boxFor = nil
            try? await Task.sleep(nanoseconds: 400_000_000)
            boxOpened = OpenedProduct(set: set, product: free, packs: packs)
        }
    }
}

// MARK: - Pickers

struct AdminCardPicker: View {
    let onPick: (PoolCard) -> Void
    @EnvironmentObject var pool: PoolStore
    @State private var query = ""

    private var results: [PoolCard] {
        guard query.count >= 2 else { return [] }
        return (pool.cards + WifeCards.shared.cards).filter { $0.name.localizedCaseInsensitiveContains(query) }
            .sorted { $0.price > $1.price }.prefix(100).map { $0 }
    }

    var body: some View {
        List(results) { card in
            Button { onPick(card) } label: {
                HStack {
                    CardRow(card: card)
                    if let g = card.grade { Text("\(gradeWord(g)) \(g)").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.gold) }
                }
            }
            .listRowBackground(Theme.panel)
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Any card")
        .navigationTitle("Pick a card")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AdminSetPicker: View {
    var boxesOnly = false
    let onPick: (TycoonSetInfo) -> Void
    @EnvironmentObject var data: TycoonData
    @State private var query = ""

    var body: some View {
        List(data.sets.filter {
            (!boxesOnly || $0.products.contains { $0.kind == "box" })
                && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        }) { s in
            Button { onPick(s) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    Text("\(s.game) · \(s.count) cards").font(.system(size: 11)).foregroundStyle(Theme.soft)
                }
            }
            .listRowBackground(Theme.panel)
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .searchable(text: $query, prompt: "Set name")
        .navigationTitle(boxesOnly ? "Free booster box" : "Complete a set")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Players

struct AdminPlayersView: View {
    @EnvironmentObject var online: Online
    @State private var players: [Player] = []
    @State private var loading = true

    var body: some View {
        List {
            if loading { ProgressView() }
            ForEach(players) { p in
                NavigationLink { AdminPlayerDetail(player: p, onChange: { Task { players = await online.adminPlayers() } }) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(p.username).font(.system(size: 16, weight: .bold))
                            if p.hidden == true { Text("HIDDEN").font(.system(size: 10, weight: .heavy)).foregroundStyle(.orange) }
                            Spacer()
                            if let u = p.updated_at.flatMap({ ServerDate.parse($0) }) {
                                Text(u, style: .relative).font(.system(size: 11)).foregroundStyle(Theme.soft)
                            }
                        }
                        Text("Collection \(money(p.collection_value)) · Tycoon \(money(p.tycoon_net_worth)) · \(p.packs_opened) packs")
                            .font(.system(size: 12)).foregroundStyle(Theme.soft)
                        Text("Race this week \(money(Race.gain(p))) · wishlist \(p.wishlist?.count ?? 0) · shelf \(p.shelf?.count ?? 0)")
                            .font(.system(size: 11)).foregroundStyle(Theme.soft)
                    }
                }
                .listRowBackground(Theme.panel)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("All players (\(players.count))")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { players = await online.adminPlayers() }
        .task { players = await online.adminPlayers(); loading = false }
    }
}

struct AdminPlayerDetail: View {
    let player: Player
    let onChange: () -> Void
    @EnvironmentObject var online: Online
    @State private var amount = "100"
    @State private var kind = "tycoon"
    @State private var note = ""
    @State private var picking = false
    @State private var status = ""
    @State private var confirmDelete = false
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        List {
            Section("Stats") {
                LabeledContent("Collection", value: money(player.collection_value))
                LabeledContent("Tycoon net worth", value: money(player.tycoon_net_worth))
                LabeledContent("Packs opened", value: "\(player.packs_opened)")
                LabeledContent("Race this week", value: money(Race.gain(player)))
                if let last = Race.lastGain(player) { LabeledContent("Race last week", value: money(last)) }
                LabeledContent("Showcase cards", value: "\(player.showcase.count)")
                LabeledContent("Player id", value: String(player.id.uuidString.prefix(8)))
            }
            Section("Send something") {
                Picker("Kind", selection: $kind) {
                    Text("Tycoon cash").tag("tycoon")
                    Text("Play money").tag("play")
                }
                .pickerStyle(.segmented)
                TextField("Amount", text: $amount).keyboardType(.decimalPad)
                TextField("Note (optional)", text: $note)
                Button("Send money") {
                    Task {
                        do { try await online.adminSendMoney(to: player, amount: Double(amount) ?? 0, kind: kind, note: note); status = "Sent!" }
                        catch { status = error.localizedDescription }
                    }
                }
                Button("Send any card…") { picking = true }
                if !status.isEmpty { Text(status).foregroundStyle(Theme.soft) }
            }
            Section("Leaderboard") {
                Button(player.hidden == true ? "Show on the leaderboard" : "Hide from the leaderboard") {
                    Task {
                        do { try await online.adminSetHidden(player, !(player.hidden ?? false)); status = "Done"; onChange() }
                        catch { status = error.localizedDescription }
                    }
                }
                Button("Reset their stats to zero") {
                    Task {
                        do { try await online.adminResetStats(player); status = "Reset (their phone sends real numbers next time it opens)"; onChange() }
                        catch { status = error.localizedDescription }
                    }
                }
                Button("Rename…") { newName = player.username; renaming = true }
                NavigationLink("Move their data to a new account…") { AdminTransferView(from: player.username) }
                Button("Remove this player…", role: .destructive) { confirmDelete = true }
            }
            Section {
                NavigationLink("Their profile (showcase, shelf, wishlist)") { PlayerView(player: player) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle(player.username)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $picking) {
            NavigationStack {
                AdminCardPicker { card in
                    picking = false
                    Task {
                        do { try await online.adminSendCard(to: player, card: card, note: note); status = "Sent \(card.name)!" }
                        catch { status = error.localizedDescription }
                    }
                }
            }
        }
        .alert("Rename \(player.username)", isPresented: $renaming) {
            TextField("New username", text: $newName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Rename") {
                Task {
                    do { try await online.adminRename(player, to: newName); status = "Renamed to \(newName)"; onChange() }
                    catch { status = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Remove \(player.username)? Their friends, trades and battles go too. Their phone can sign up again.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                Task {
                    do { try await online.adminDelete(player); status = "Removed"; onChange() }
                    catch { status = error.localizedDescription }
                }
            }
        }
    }
}

// MARK: - Activity

struct AdminActivityView: View {
    @EnvironmentObject var online: Online
    @State private var a = AdminActivity()
    @State private var loading = true

    private func name(_ id: UUID) -> String { online.names[id] ?? String(id.uuidString.prefix(6)) }

    var body: some View {
        List {
            if loading { ProgressView() }
            Section("Pulls (\(a.feed.count))") {
                ForEach(a.feed) { p in row("\(name(p.player_id)) pulled \(p.item.name)", money(p.value), p.date) }
            }
            Section("Gifts (\(a.gifts.count))") {
                ForEach(a.gifts) { g in row("\(name(g.from_id)) → \(name(g.to_id)): \(g.title)", g.opened ? "opened" : "wrapped", nil) }
            }
            Section("Trades (\(a.trades.count))") {
                ForEach(a.trades) { t in
                    row("\(name(t.from_id)) → \(name(t.to_id)): \(t.offer.count) for \(t.request.count) cards", t.status, nil)
                }
            }
            Section("Pack battles (\(a.battles.count))") {
                ForEach(a.battles) { b in
                    row("\(name(b.from_id)) vs \(name(b.to_id)) · \(b.set_name)",
                        b.status == "done" ? "\(money(b.from_value)) – \(money(b.to_value))" : b.status, nil)
                }
            }
            Section("Live battles (\(a.live.count))") {
                ForEach(a.live) { b in
                    row("\(name(b.host_id)) vs \(name(b.guest_id)) · \(b.set_name)", "\(money(b.host_value)) – \(money(b.guest_value)) · \(b.status)", nil)
                }
            }
            Section("Trade-ups (\(a.ladders.count))") {
                ForEach(a.ladders) { l in
                    row("\(name(l.from_id)) vs \(name(l.to_id))", "\(money(l.from_score)) – \(money(l.to_score)) · \(l.status)", nil)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("All activity")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { a = await online.adminActivity() }
        .task {
            _ = await online.adminPlayers()   // for names
            a = await online.adminActivity()
            loading = false
        }
    }

    private func row(_ text: String, _ right: String, _ date: Date?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(text).font(.system(size: 13)).lineLimit(2)
                if let date { Text(date, style: .relative).font(.system(size: 10)).foregroundStyle(Theme.soft) }
            }
            Spacer()
            Text(right).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.value).multilineTextAlignment(.trailing)
        }
        .listRowBackground(Theme.panel)
    }
}

// MARK: - Events

struct AdminEventsView: View {
    @EnvironmentObject var online: Online
    @ObservedObject private var events = Events.shared
    @State private var kind = "announcement"
    @State private var title = ""
    @State private var message = ""
    @State private var hours: Double = 24
    @State private var multiplier: Double = 2
    @State private var tier = "gold"
    @State private var count = 1
    @State private var target = ""
    @State private var reward = "100"
    @State private var status = ""

    var body: some View {
        List {
            Section("New event") {
                Picker("Kind", selection: $kind) {
                    Text("Note").tag("announcement")
                    Text("Luck").tag("boost")
                    Text("Drop").tag("drop")
                    Text("Challenge").tag("challenge")
                }
                .pickerStyle(.segmented)
                TextField("Title", text: $title)
                if kind == "announcement" {
                    TextField("Message", text: $message, axis: .vertical).lineLimit(3...6)
                }
                if kind == "boost" {
                    Stepper("Luck ×\(String(format: "%.1f", multiplier))", value: $multiplier, in: 1.5...5, step: 0.5)
                    Text("Higher-value pulls and rare Tycoon hits get this much likelier.").font(.system(size: 11)).foregroundStyle(Theme.soft)
                }
                if kind == "drop" {
                    Picker("Pack", selection: $tier) {
                        ForEach(Packs.tiers.filter { !$0.wife }) { t in Text(t.name).tag(t.id) }
                    }
                    Stepper("\(count) pack\(count == 1 ? "" : "s") each", value: $count, in: 1...10)
                }
                if kind == "challenge" {
                    TextField("Card name to pull (e.g. Charizard)", text: $target)
                    TextField("Reward (Tycoon cash)", text: $reward).keyboardType(.decimalPad)
                }
                Stepper("Lasts \(Int(hours)) hour\(hours == 1 ? "" : "s")", value: $hours, in: 1...168, step: 1)
                Button("Start it for everyone") { start() }
                if !status.isEmpty { Text(status).foregroundStyle(Theme.soft) }
            }
            Section("Running now") {
                if events.active.isEmpty { Text("Nothing running.").foregroundStyle(Theme.soft) }
                ForEach(events.active) { e in
                    HStack {
                        Label(e.title.isEmpty ? e.kind.capitalized : e.title, systemImage: e.icon)
                        Spacer()
                        Text(e.ends, style: .relative).font(.system(size: 11)).foregroundStyle(Theme.soft)
                        Button("End") { Task { await events.end(online, e) } }.buttonStyle(.bordered)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Events")
        .navigationBarTitleDisplayMode(.inline)
        .task { await events.load(online) }
    }

    private func start() {
        var d = EventData()
        switch kind {
        case "boost": d.multiplier = multiplier
        case "drop": d.tier = tier; d.count = count
        case "challenge": d.target = target; d.reward = Double(reward) ?? 0
        default: break
        }
        let defaultTitle: String = [
            "announcement": "Announcement", "boost": "Luck boost", "drop": "Free packs",
            "challenge": "Pull a \(target)",
        ][kind] ?? kind
        Task {
            do {
                try await events.create(online, kind: kind, title: title.isEmpty ? defaultTitle : title, message: message, data: d, hours: hours)
                status = "Started!"
                title = ""; message = ""
            } catch {
                status = error.localizedDescription
            }
        }
    }
}

// MARK: - Error log

struct ErrorLogView: View {
    @State private var entries = ErrorLog.entries

    var body: some View {
        List {
            if entries.isEmpty { Text("No problems logged.").foregroundStyle(Theme.soft) }
            ForEach(entries) { e in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(e.source).font(.system(size: 12, weight: .heavy)).foregroundStyle(e.source == "Crash" ? .red : Theme.gold)
                        Spacer()
                        Text(e.date, style: .relative).font(.system(size: 11)).foregroundStyle(Theme.soft)
                    }
                    Text(e.text).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                }
                .listRowBackground(Theme.panel)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Error log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Clear") { ErrorLog.clear(); entries = [] }
            }
        }
    }
}

// MARK: - Backup & restore

struct BackupView: View {
    @State private var file: URL?
    @State private var importing = false
    @State private var status = ""
    @State private var restored = false

    /// Saved settings and progress that belong in a backup (the online sign-in stays out on purpose)
    static let keys: [String] = ["slab-roller-v1", "feats-v1", "kept-milestone", "wishlist-v1", "wishlist-got", "shelf-v1",
                                 "guessBest", "guessGames", "hlBest", "soundOn", "hapticsOn", "shopSales", "shopLevel",
                                 "battleWins", "ladderWins", "raceWins", "giftsSent", "error-log-v1",
                                 "play-clock-v1", "journal-v1", "price-alerts", "priceAlertsOn", "cardBack", "swipeToRip",
                                 "tiltShine", "dexShowAll", "value-history-v1", "backs-unlocked", MasterSets.key] + Advent.keys
    static let files: [String] = ["tycoon.json", "shop.json", "album.json", RealCards.fileName]
    static var docs: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    var body: some View {
        List {
            Section {
                Button("Make a backup file") { make() }
                if let file {
                    ShareLink(item: file) { Label("Save or send the backup", systemImage: "square.and.arrow.up") }
                }
            } footer: {
                Text("Everything in Packs, Collection and Tycoon, plus achievements, wishlist and shelf. Your online sign-in isn't included.")
            }
            Section {
                Button("Restore from a backup file…") { importing = true }
            } footer: {
                Text("Replaces what's on this phone. Close and reopen the app afterwards.")
            }
            if !status.isEmpty { Text(status).foregroundStyle(Theme.soft) }
            if restored {
                Button("Close the app now", role: .destructive) { exit(0) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Backup & restore")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.propertyList, .data]) { result in
            if case let .success(url) = result { restore(url) }
        }
    }

    /// Everything worth keeping, as one file (also what the cloud save uploads)
    static func snapshot(stamped: Bool = true) -> Data? {
        var dict: [String: Any] = [:]
        var defaults: [String: Any] = [:]
        for k in keys { if let v = UserDefaults.standard.object(forKey: k) { defaults[k] = v } }
        dict["defaults"] = defaults
        var found: [String: Data] = [:]
        for f in files { if let d = try? Data(contentsOf: docs.appendingPathComponent(f)) { found[f] = d } }
        dict["files"] = found
        if stamped { dict["made"] = Date() }
        return try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
    }

    /// Puts a snapshot back on this phone. The app needs a restart afterwards.
    @discardableResult
    static func apply(_ data: Data) -> Bool {
        guard let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return false }
        if let defaults = dict["defaults"] as? [String: Any] {
            for (k, v) in defaults where keys.contains(k) { UserDefaults.standard.set(v, forKey: k) }
        }
        if let found = dict["files"] as? [String: Data] {
            for (name, d) in found where files.contains(name) {
                try? d.write(to: docs.appendingPathComponent(name), options: .atomic)
            }
        }
        return true
    }

    private func make() {
        guard let data = BackupView.snapshot() else {
            status = "Couldn't make the backup."
            return
        }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HHmm"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SlabRoller backup \(f.string(from: Date())).plist")
        do {
            try data.write(to: url)
            file = url
            status = "Backup ready (\(data.count / 1024) KB)."
        } catch {
            status = error.localizedDescription
        }
    }

    private func restore(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), BackupView.apply(data) else {
            status = "That isn't a Slab Roller backup."
            return
        }
        status = "Restored. Close and reopen the app to see it."
        restored = true
    }

    /// Admin: clears everything saved on this phone (not the online account), then closes the app
    static func wipe() {
        for k in keys { UserDefaults.standard.removeObject(forKey: k) }
        for f in files { try? FileManager.default.removeItem(at: docs.appendingPathComponent(f)) }
        exit(0)
    }
}
