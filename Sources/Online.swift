import SwiftUI
import WidgetKit

// Friends, trades and the leaderboard, through a small Supabase database.
// Sign-in is just a username: the phone gets its own hidden account the first time,
// kept in the Keychain. Everything here is play money.

// MARK: - What goes over the wire

/// A card in a showcase or a trade. `kind` says which collection it belongs to.
struct TradeItem: Codable, Hashable, Identifiable {
    let id: UUID
    let kind: String          // "pull" (pack pulls) or "tycoon"
    let name: String
    let detail: String
    let price: Double
    let image: String
    /// The whole card, so the other phone can add it exactly as it was
    let payload: String

    init(pull: PackPull) {
        id = pull.id
        kind = "pull"
        name = pull.name
        detail = pull.grade.map { "\(gradeWord($0)) \($0) · \(pull.set)" } ?? pull.set
        price = pull.price
        image = (pull.imageURL?.hasPrefix("bundle:") == true ? pull.imageURL : nil) ?? pull.smallImages.first?.absoluteString ?? ""
        payload = (try? JSONEncoder().encode(pull)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    init(card: OwnedCard) {
        id = card.id
        kind = "tycoon"
        name = card.name
        detail = "\(card.rarity) · \(card.setName)"
        price = card.price
        image = card.smallImages.first?.absoluteString ?? ""
        payload = (try? JSONEncoder().encode(card)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    var imageURL: URL? { pictureURL(image) }
    var pull: PackPull? { try? JSONDecoder().decode(PackPull.self, from: Data(payload.utf8)) }
    var tycoonCard: OwnedCard? { try? JSONDecoder().decode(OwnedCard.self, from: Data(payload.utf8)) }
}

struct Player: Codable, Identifiable, Hashable {
    let id: UUID
    let username: String
    var collection_value: Double
    var tycoon_net_worth: Double
    var packs_opened: Int
    var showcase: [TradeItem]
    // Weekly race (missing on old rows, so optional)
    var race_week: String? = nil
    var race_base: Double? = nil
    var race_gain: Double? = nil
    var last_week: String? = nil
    var last_gain: Double? = nil
    var wishlist: [WishItem]? = nil
    var shelf: [TradeItem]? = nil
    var hidden: Bool? = nil
    var updated_at: String? = nil
    // for the Home Screen widget
    var latest_pull: PullStamp? = nil
    var best_pull: PullStamp? = nil
}

struct Trade: Codable, Identifiable, Hashable {
    let id: UUID
    let from_id: UUID
    let to_id: UUID
    let offer: [TradeItem]
    let request: [TradeItem]
    var status: String        // pending, accepted, declined, cancelled
    var settled: Bool
}

private struct FriendRow: Codable { let player_id: UUID; let friend_id: UUID }

private struct Session: Codable {
    var access: String
    var refresh: String
    var user: UUID
    var expires: Date
}

enum OnlineError: LocalizedError {
    case off, taken, badName, server(String), missing
    var errorDescription: String? {
        switch self {
        case .off: return "Online isn't set up yet."
        case .taken: return "That username is taken."
        case .badName: return "Use 2–20 letters, numbers or _."
        case .server(let text): return text
        case .missing: return "You no longer have one of those cards."
        }
    }
}

// MARK: - Talking to the server

@MainActor
final class Online: ObservableObject {
    @Published private(set) var me: Player?
    /// Has this account set a PIN for signing back in? (nil until checked)
    @Published var hasPin: Bool?
    @Published private(set) var leaders: [Player] = []
    @Published private(set) var friends: [Player] = []
    @Published private(set) var trades: [Trade] = []
    @Published var names: [UUID: String] = [:]
    @Published var battles: [Battle] = []
    @Published var feed: [FeedPost] = []
    @Published var reactions: [Reaction] = []
    @Published var gifts: [Gift] = []
    @Published var liveBattles: [LiveBattle] = []
    /// A gift waiting to be unwrapped (shown over everything)
    @Published var pendingGift: Gift?
    /// The app's one connection, so packs can post big pulls to the feed
    static weak var current: Online?
    var lastFeedSeen: Date = Date()
    @Published var ladders: [Ladder] = []
    @Published var message = "" { didSet { ErrorLog.add("Online", message) } }
    /// Admin testing: a pretend friend who lives only on this phone
    @Published var fakeFriend: Player?
    var fakeFeed: [FeedPost] = []
    var fakeLive: [LiveBattle] = []
    var isAdmin: Bool { me?.username.lowercased() == "brenden" }

    var enabled: Bool { !OnlineConfig.url.isEmpty && !OnlineConfig.key.isEmpty }
    var signedIn: Bool { session != nil && me != nil }

    private var session: Session? {
        didSet {
            if let session, let data = try? JSONEncoder().encode(session) {
                Keychain.save(String(data: data, encoding: .utf8) ?? "", account: "online-session")
            }
        }
    }

    init() {
        defer { Online.current = self }
        if let text = Keychain.load(account: "online-session"),
           let saved = try? JSONDecoder().decode(Session.self, from: Data(text.utf8)) {
            session = saved
        }
    }

    // MARK: Plumbing

    func request(_ path: String, method: String = "GET", body: Data? = nil,
                         prefer: String? = nil, auth: Bool = true) async throws -> Data {
        guard enabled, let url = URL(string: OnlineConfig.url + path) else { throw OnlineError.off }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        req.setValue(OnlineConfig.key, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
        if auth {
            let token: String = try await freshToken()
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        } else {
            req.setValue("Bearer " + OnlineConfig.key, forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        let code: Int = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 409 { throw OnlineError.taken }
        if code >= 300 {
            let text: String = String(data: data, encoding: .utf8) ?? "error \(code)"
            if text.contains("duplicate key") { throw OnlineError.taken }
            throw OnlineError.server("Server said: \(text.prefix(140))")
        }
        return data
    }

    /// Throws away this phone's sign-in (the server no longer knows it, e.g. the account was removed)
    private func forgetSession() {
        session = nil
        me = nil
        Keychain.save("", account: "online-session")
    }

    /// The server's answer means the saved sign-in is gone for good (not just a bad connection)
    private func signInIsGone(_ error: Error) -> Bool {
        guard case OnlineError.server(let text) = error else { return false }
        let t = text.lowercased()
        return t.contains("refresh_token") || t.contains("refresh token") || t.contains("user_not_found")
            || t.contains("user from sub claim") || t.contains("invalid_grant")
    }

    private func freshToken() async throws -> String {
        guard var s = session else { throw OnlineError.off }
        if s.expires > Date().addingTimeInterval(60) { return s.access }
        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": s.refresh])
        let data: Data
        do {
            data = try await request("/auth/v1/token?grant_type=refresh_token", method: "POST", body: body, auth: false)
        } catch {
            if signInIsGone(error) {
                forgetSession()
                throw OnlineError.server("Your sign-in ran out. Tap Join to sign in again.")
            }
            throw error
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String, let refresh = json["refresh_token"] as? String else {
            throw OnlineError.server("Couldn't renew the sign-in.")
        }
        let life: Double = (json["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        s.access = access
        s.refresh = refresh
        s.expires = Date().addingTimeInterval(life)
        session = s
        return access
    }

    func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }

    // MARK: Account

    /// First time on this phone: make a hidden account, then claim the username
    func join(username raw: String, retried: Bool = false) async throws {
        let name: String = raw.trimmingCharacters(in: .whitespaces)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        guard (2...20).contains(name.count), name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw OnlineError.badName
        }
        try await ensureSession()
        guard let user = session?.user else { throw OnlineError.off }
        let player = Player(id: user, username: name, collection_value: 0, tycoon_net_worth: 0, packs_opened: 0, showcase: [])
        let body = try JSONEncoder().encode(player)
        do {
            _ = try await request("/rest/v1/players", method: "POST", body: body, prefer: "return=minimal")
        } catch {
            // the account behind this sign-in was removed: make a new one and try once more
            if !retried, case OnlineError.server(let text) = error, text.contains("foreign key") || text.contains("23503") {
                forgetSession()
                try await join(username: name, retried: true)
                return
            }
            throw error
        }
        me = player
        hasPin = false
    }

    /// Makes sure this copy of the app has a working sign-in, making a new (nameless) one if needed
    func ensureSession() async throws {
        // an old sign-in from before (kept on the phone even after a reinstall) may be gone on the server:
        // check it, and start fresh if it is
        if session != nil {
            do { _ = try await freshToken() } catch { if session != nil { throw error } }
        }
        if session == nil {
            let data = try await request("/auth/v1/signup", method: "POST", body: Data("{}".utf8), auth: false)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let access = json["access_token"] as? String, let refresh = json["refresh_token"] as? String,
                  let user = json["user"] as? [String: Any], let idText = user["id"] as? String,
                  let id = UUID(uuidString: idText) else {
                throw OnlineError.server("Couldn't make an account.")
            }
            let life: Double = (json["expires_in"] as? NSNumber)?.doubleValue ?? 3600
            session = Session(access: access, refresh: refresh, user: id, expires: Date().addingTimeInterval(life))
        }
    }

    /// Loads my player row (if this phone has joined before)
    func loadMe() async {
        guard enabled, let user = session?.user else { return }
        do {
            let data = try await request("/rest/v1/players?id=eq.\(user.uuidString)&select=*")
            me = try decode([Player].self, data).first
        } catch {
            message = error.localizedDescription
        }
    }

    // MARK: Sharing my stats and showcase

    func sync(store: Store, tycoon: TycoonStore) async {
        guard enabled, var mine = me else { return }
        await settleTrades(store: store, tycoon: tycoon)
        await settleBattles(tycoon: tycoon)
        await settleLadders(store: store)
        var items: [TradeItem] = store.pulls.map { TradeItem(pull: $0) } + tycoon.cards.map { TradeItem(card: $0) }
        items.sort { $0.price > $1.price }
        mine.showcase = Array(items.prefix(60))
        mine.wishlist = Wishlist.shared.items
        mine.shelf = Shelf.items
        // the Home Screen widget shows my newest and best pull (only cards with a picture on the internet)
        func stamp(_ p: PackPull) -> PullStamp? {
            guard let url = p.smallImages.first(where: { !$0.isFileURL }) else { return nil }
            return PullStamp(name: p.name, set: p.set, price: p.price, grade: p.grade, image: url.absoluteString,
                             date: ServerDate.string(p.date))
        }
        mine.latest_pull = store.pulls.max(by: { $0.date < $1.date }).flatMap(stamp)
        mine.best_pull = store.pulls.filter { $0.tier != Packs.wifePack.name }.max(by: { $0.price < $1.price }).flatMap(stamp)
        mine.hidden = nil   // only the admin changes this
        mine.updated_at = ServerDate.string(Date())
        // Wife Pack pulls are a free gift, so they stay off the leaderboard
        let packValue: Double = store.pulls.filter { $0.tier != Packs.wifePack.name }.reduce(0) { $0 + $1.price }
        mine.collection_value = ((packValue + tycoon.collectionValue) * 100).rounded() / 100
        mine.tycoon_net_worth = (tycoon.netWorth * 100).rounded() / 100
        mine.packs_opened = store.packsOpened + tycoon.packsOpened
        // Weekly race: a new week starts from today's net worth
        let week: String = Race.week()
        if mine.race_week != week {
            if let old = mine.race_week, !old.isEmpty {
                mine.last_week = old
                mine.last_gain = mine.race_gain ?? 0
            }
            mine.race_week = week
            mine.race_base = mine.tycoon_net_worth
        }
        mine.race_gain = ((mine.tycoon_net_worth - (mine.race_base ?? mine.tycoon_net_worth)) * 100).rounded() / 100
        do {
            let body = try JSONEncoder().encode(mine)
            _ = try await request("/rest/v1/players?id=eq.\(mine.id.uuidString)", method: "PATCH", body: body,
                                  prefer: "return=minimal")
            if me?.latest_pull != mine.latest_pull || me?.best_pull != mine.best_pull {
                WidgetCenter.shared.reloadTimelines(ofKind: "PlayerPull")
            }
            me = mine
        } catch {
            message = error.localizedDescription
        }
    }

    // MARK: Leaderboard and friends

    func loadLeaders(by column: String) async {
        guard enabled else { return }
        do {
            let data = try await request("/rest/v1/players?select=*&hidden=eq.false&order=\(column).desc&limit=50")
            leaders = try decode([Player].self, data)
            for p in leaders { names[p.id] = p.username }
        } catch {
            message = error.localizedDescription
        }
    }

    func find(_ username: String) async -> Player? {
        guard enabled, let q = username.trimmingCharacters(in: .whitespaces)
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        do {
            let data = try await request("/rest/v1/players?username=ilike.\(q)&select=*")
            return try decode([Player].self, data).first
        } catch {
            message = error.localizedDescription
            return nil
        }
    }

    func addFriend(_ player: Player) async {
        guard let me, player.id != me.id else { return }
        do {
            let body = try JSONEncoder().encode([FriendRow(player_id: me.id, friend_id: player.id)])
            _ = try await request("/rest/v1/friends", method: "POST", body: body,
                                  prefer: "return=minimal,resolution=ignore-duplicates")
            await loadFriends()
        } catch {
            message = error.localizedDescription
        }
    }

    func loadFriends() async {
        guard enabled, let me else { return }
        do {
            let data = try await request("/rest/v1/friends?select=player_id,friend_id")
            let rows = try decode([FriendRow].self, data)
            var ids = Set<UUID>()
            for r in rows { ids.insert(r.player_id == me.id ? r.friend_id : r.player_id) }
            ids.remove(me.id)
            if ids.isEmpty { friends = fakeFriend.map { [$0] } ?? []; return }
            let list: String = ids.map { $0.uuidString }.joined(separator: ",")
            let players = try await request("/rest/v1/players?id=in.(\(list))&select=*")
            friends = try decode([Player].self, players).sorted { $0.username.lowercased() < $1.username.lowercased() }
            if let fakeFriend { friends.append(fakeFriend) }
            for p in friends { names[p.id] = p.username }
        } catch {
            message = error.localizedDescription
        }
    }

    // MARK: Trades

    func loadTrades() async {
        guard enabled, me != nil else { return }
        do {
            let data = try await request("/rest/v1/trades?select=*&order=created_at.desc&limit=50")
            trades = try decode([Trade].self, data).filter { $0.from_id == me?.id || $0.to_id == me?.id }
        } catch {
            message = error.localizedDescription
        }
    }

    /// Sends a trade. The cards you offer leave your collection now and are held in the trade;
    /// they come back if it is declined or cancelled.
    func propose(to friend: Player, offer: [TradeItem], request wanted: [TradeItem],
                 store: Store, tycoon: TycoonStore) async throws {
        guard let me else { throw OnlineError.off }
        for item in offer where !Online.owns(item, store: store, tycoon: tycoon) { throw OnlineError.missing }
        struct NewTrade: Codable { let from_id: UUID; let to_id: UUID; let offer: [TradeItem]; let request: [TradeItem] }
        let body = try JSONEncoder().encode(NewTrade(from_id: me.id, to_id: friend.id, offer: offer, request: wanted))
        _ = try await request("/rest/v1/trades", method: "POST", body: body, prefer: "return=minimal")
        for item in offer { Online.remove(item, store: store, tycoon: tycoon) }
        await loadTrades()
    }

    /// The other player answers: accepting swaps the cards on this phone straight away
    func answer(_ trade: Trade, accept: Bool, store: Store, tycoon: TycoonStore) async throws {
        if accept {
            for item in trade.request where !Online.owns(item, store: store, tycoon: tycoon) { throw OnlineError.missing }
        }
        let body = try JSONSerialization.data(withJSONObject: ["status": accept ? "accepted" : "declined"])
        _ = try await request("/rest/v1/trades?id=eq.\(trade.id.uuidString)&status=eq.pending", method: "PATCH",
                              body: body, prefer: "return=minimal")
        if accept {
            for item in trade.request { Online.remove(item, store: store, tycoon: tycoon) }
            for item in trade.offer { Online.add(item, store: store, tycoon: tycoon) }
        }
        await loadTrades()
    }

    func cancel(_ trade: Trade) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["status": "cancelled"])
        _ = try await request("/rest/v1/trades?id=eq.\(trade.id.uuidString)&status=eq.pending", method: "PATCH",
                              body: body, prefer: "return=minimal")
        await loadTrades()
    }

    /// On the phone that started a trade: once it's answered, collect the cards (or get yours back)
    func settleTrades(store: Store, tycoon: TycoonStore) async {
        guard let me else { return }
        await loadTrades()
        for trade in trades where trade.from_id == me.id && !trade.settled && trade.status != "pending" {
            do {
                let body = try JSONSerialization.data(withJSONObject: ["settled": true])
                _ = try await request("/rest/v1/trades?id=eq.\(trade.id.uuidString)&settled=eq.false", method: "PATCH",
                                      body: body, prefer: "return=minimal")
                let incoming: [TradeItem] = trade.status == "accepted" ? trade.request : trade.offer
                for item in incoming { Online.add(item, store: store, tycoon: tycoon) }
            } catch {
                message = error.localizedDescription
            }
        }
        await loadTrades()
    }

    // MARK: Admin tools that need to change "me" or the friends list

    /// Starts this week's race over from today's net worth
    func resetRace(store: Store, tycoon: TycoonStore) async {
        guard var mine = me else { return }
        mine.race_week = ""
        me = mine
        await sync(store: store, tycoon: tycoon)
    }

    /// Turns the pretend friend on or off
    func setFakeFriend(_ on: Bool) {
        if on {
            let fake = Player(id: UUID(uuidString: "00000000-0000-0000-0000-00000000FA4E") ?? UUID(), username: "TestBuddy",
                              collection_value: 777, tycoon_net_worth: 555, packs_opened: 12, showcase: [],
                              race_week: Race.week(), race_base: 400, race_gain: 155)
            fakeFriend = fake
            names[fake.id] = fake.username
            if !friends.contains(where: { $0.id == fake.id }) { friends.append(fake) }
        } else {
            if let f = fakeFriend { friends.removeAll { $0.id == f.id } }
            fakeFriend = nil
            fakeFeed = []
            fakeLive = []
        }
    }

    /// The pretend friend pulls something good (shows in the feed with a banner)
    func fakePull(pool: PoolStore) {
        guard let fake = fakeFriend, let card = pool.randomCard(from: 25, to: 400) else { return }
        let post = FeedPost(id: UUID(), player_id: fake.id, item: TradeItem(pull: PackPull(card: card, tier: "Gold Pack")),
                            value: card.price, source: "Gold Pack", created_at: ServerDate.string(Date()))
        fakeFeed.insert(post, at: 0)
        feed.insert(post, at: 0)
        AchievementCenter.current?.announce(title: "\(fake.username) pulled \(card.name)!", detail: "\(money(card.price)) · Gold Pack",
                                            icon: "sparkles")
    }

    /// The pretend friend reacts to your newest feed post
    func fakeReact() {
        guard let fake = fakeFriend, let post = feed.first(where: { $0.player_id == me?.id }) ?? feed.first else { return }
        reactions.append(Reaction(feed_id: post.id, player_id: fake.id, emoji: LiveFeed.emojis.randomElement() ?? "🔥"))
    }

    /// The pretend friend sends you a gift (opens right away)
    func fakeGift(pool: PoolStore) {
        guard let fake = fakeFriend, let me, let card = pool.randomCard(from: 5, to: 120) else { return }
        pendingGift = Gift(id: UUID(), from_id: fake.id, to_id: me.id, item: TradeItem(pull: PackPull(card: card, tier: "Gift")),
                           note: "A test gift from your pretend friend", opened: false)
    }

    /// A live battle against the pretend friend, starting in 5 seconds
    func fakeLiveBattle(pool: PoolStore) -> LiveBattle? {
        guard let fake = fakeFriend, let me else { return nil }
        let cards: [TradeItem] = (0..<16).compactMap { _ in pool.randomCard(from: 0.1, to: 30) }
            .map { TradeItem(pull: PackPull(card: $0, tier: "Live")) }
        guard cards.count == 16 else { return nil }
        let a = Array(cards[0..<8]), b = Array(cards[8..<16])
        let battle = LiveBattle(id: UUID(), host_id: me.id, guest_id: fake.id, set_id: "test", set_name: "Test battle",
                                pack_price: 0, count: 1, status: "live", host_cards: a, guest_cards: b,
                                host_value: a.reduce(0) { $0 + $1.price }, guest_value: b.reduce(0) { $0 + $1.price },
                                start_at: ServerDate.string(Date().addingTimeInterval(5)))
        fakeLive.insert(battle, at: 0)
        liveBattles.insert(battle, at: 0)
        return battle
    }

    // MARK: Screenshot demo (CI only, nothing is sent to the server)

    func demo(pool: PoolStore) async {
        if pool.cards.isEmpty { await pool.refresh() }
        let mine = Player(id: UUID(), username: UserDefaults.standard.bool(forKey: "demoAdmin") ? "Brenden" : "Hollywood", collection_value: 1234, tycoon_net_worth: 980, packs_opened: 50,
                          showcase: [], race_week: Race.week(), race_base: 700, race_gain: 280)
        let her = Player(id: UUID(), username: "Wifey", collection_value: 1500, tycoon_net_worth: 1100, packs_opened: 61,
                         showcase: [], race_week: Race.week(), race_base: 905, race_gain: 195,
                         last_week: Race.lastWeek(), last_gain: 140)
        me = mine
        friends = [her]
        names[mine.id] = mine.username
        names[her.id] = her.username
        let items: [TradeItem] = (0..<6).compactMap { _ in pool.randomCard(from: 1, to: 40) }
            .map { TradeItem(pull: PackPull(card: $0, tier: "Battle")) }
        guard items.count == 6 else { return }
        let a = Array(items[0..<3]), b = Array(items[3..<6])
        battles = [
            Battle(id: UUID(), from_id: her.id, to_id: mine.id, set_id: "demo", set_name: "Prismatic Evolutions",
                   pack_price: 9.99, pack_image: "", count: 3, status: "open", from_cards: a,
                   from_value: a.reduce(0) { $0 + $1.price }, to_cards: [], to_value: 0, winner: nil, settled: false),
            Battle(id: UUID(), from_id: mine.id, to_id: her.id, set_id: "demo", set_name: "Surging Sparks",
                   pack_price: 5.49, pack_image: "", count: 3, status: "done", from_cards: b,
                   from_value: b.reduce(0) { $0 + $1.price }, to_cards: a, to_value: a.reduce(0) { $0 + $1.price },
                   winner: b.reduce(0) { $0 + $1.price } >= a.reduce(0) { $0 + $1.price } ? mine.id : her.id, settled: true),
        ]
        // live feed, a live battle about to start, a shelf, and (if asked) a gift
        let now = ServerDate.string(Date())
        feed = [
            FeedPost(id: UUID(), player_id: her.id, item: a[2], value: max(a[2].price, 45), source: "Gold Pack", created_at: now),
            FeedPost(id: UUID(), player_id: mine.id, item: b[1], value: max(b[1].price, 30), source: "Surging Sparks", created_at: now),
        ]
        reactions = [Reaction(feed_id: feed[0].id, player_id: mine.id, emoji: "🔥"),
                     Reaction(feed_id: feed[0].id, player_id: her.id, emoji: "😱")]
        let more: [TradeItem] = (0..<16).compactMap { _ in pool.randomCard(from: 0.1, to: 30) }
            .map { TradeItem(pull: PackPull(card: $0, tier: "Live")) }
        if more.count == 16 {
            liveBattles = [LiveBattle(id: UUID(), host_id: mine.id, guest_id: her.id, set_id: "demo", set_name: "Prismatic Evolutions",
                                      pack_price: 9.99, count: 1, status: "live", host_cards: Array(more[0..<8]),
                                      guest_cards: Array(more[8..<16]),
                                      host_value: more[0..<8].reduce(0) { $0 + $1.price },
                                      guest_value: more[8..<16].reduce(0) { $0 + $1.price },
                                      start_at: ServerDate.string(Date().addingTimeInterval(5)))]
        }
        let slabs: [TradeItem] = pool.cards.filter { $0.grade != nil }.shuffled().prefix(5).map { TradeItem(pull: PackPull(card: $0, tier: "Gold Pack")) }
        Shelf.items = slabs
        me?.shelf = slabs
        if UserDefaults.standard.bool(forKey: "demoGift") {
            pendingGift = Gift(id: UUID(), from_id: her.id, to_id: mine.id, item: a[0], note: "Saw this and thought of you ❤️", opened: false)
        }
        if let made = Ladder.make(pool: pool) {
            ladders = [Ladder(id: UUID(), from_id: her.id, to_id: mine.id, starter: made.0, steps: made.1, status: "open",
                              from_picks: [2, 1, 0, 1, 2], from_score: 0, to_picks: nil, to_score: 0, winner: nil, settled: false)]
        }
    }

    // MARK: Moving cards in and out of this phone's collections

    static func owns(_ item: TradeItem, store: Store, tycoon: TycoonStore) -> Bool {
        item.kind == "pull" ? store.pulls.contains { $0.id == item.id } : tycoon.cards.contains { $0.id == item.id }
    }

    static func remove(_ item: TradeItem, store: Store, tycoon: TycoonStore) {
        if item.kind == "pull" {
            store.pulls.removeAll { $0.id == item.id }
        } else {
            tycoon.cards.removeAll { $0.id == item.id }
        }
    }

    static func add(_ item: TradeItem, store: Store?, tycoon: TycoonStore?) {
        if item.kind == "pull", let store, let pull = item.pull, !store.pulls.contains(where: { $0.id == pull.id }) {
            store.pulls.insert(pull, at: 0)
        } else if item.kind == "tycoon", let tycoon, let card = item.tycoonCard, !tycoon.cards.contains(where: { $0.id == card.id }) {
            tycoon.cards.insert(card, at: 0)
        }
    }
}
