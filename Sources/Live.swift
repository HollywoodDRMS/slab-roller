import SwiftUI

// Live features with friends: the pull feed (with reactions), gifts, live pack battles
// and the display shelf. The app checks the server every 20 seconds while it's open.

// MARK: - Models

struct FeedPost: Codable, Identifiable, Hashable {
    let id: UUID
    let player_id: UUID
    let item: TradeItem
    let value: Double
    let source: String
    let created_at: String

    var date: Date { ServerDate.parse(created_at) ?? Date() }
}

struct Reaction: Codable, Hashable {
    let feed_id: UUID
    let player_id: UUID
    let emoji: String
}

struct Gift: Codable, Identifiable, Hashable {
    let id: UUID
    let from_id: UUID
    let to_id: UUID
    let item: TradeItem?
    let note: String
    var opened: Bool
    /// Admin money gifts: an amount, and "tycoon" or "play"
    var money: Double? = nil
    var money_kind: String? = nil

    var isMoney: Bool { item == nil && (money ?? 0) > 0 }
    var value: Double { item?.price ?? money ?? 0 }
    var title: String { item?.name ?? "\(money_kind == "play" ? "Play money" : "Tycoon cash"): \(cash(money ?? 0))" }
}

/// money() under another name, for types that have their own "money" property
func cash(_ value: Double) -> String { money(value) }

struct LiveBattle: Codable, Identifiable, Hashable {
    let id: UUID
    let host_id: UUID
    let guest_id: UUID
    let set_id: String
    let set_name: String
    let pack_price: Double
    let count: Int
    var status: String          // waiting, live, declined, cancelled
    let host_cards: [TradeItem]
    let guest_cards: [TradeItem]
    let host_value: Double
    let guest_value: Double
    var start_at: String?

    var cost: Double { pack_price * Double(count) }
    var start: Date? { start_at.flatMap { ServerDate.parse($0) } }
    var winner: UUID? { host_value > guest_value ? host_id : (guest_value > host_value ? guest_id : nil) }
}

enum ServerDate {
    static func parse(_ text: String) -> Date? {
        let a = ISO8601DateFormatter()
        a.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = a.date(from: text) { return d }
        let b = ISO8601DateFormatter()
        b.formatOptions = [.withInternetDateTime]
        return b.date(from: text)
    }
    static func string(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }
}

/// Your display shelf: up to 6 slabs shown on your profile
enum Shelf {
    static let max = 6
    static var items: [TradeItem] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "shelf-v1") else { return [] }
            return (try? JSONDecoder().decode([TradeItem].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(Array(newValue.prefix(max))) { UserDefaults.standard.set(data, forKey: "shelf-v1") }
        }
    }
}

// MARK: - Live battle timeline (both phones work it out the same way)

struct LiveTimeline {
    struct Step { let at: Double; let host: TradeItem?; let guest: TradeItem?; let slow: Bool }
    let steps: [Step]
    let length: Double

    init(_ b: LiveBattle) {
        let h = b.host_cards.sorted { $0.price < $1.price }
        let g = b.guest_cards.sorted { $0.price < $1.price }
        let n = max(h.count, g.count)
        var t: Double = 3   // a 3 second countdown first
        var list: [Step] = []
        for i in 0..<n {
            let hc = h[safe: i], gc = g[safe: i]
            let slow = (hc?.price ?? 0) >= 2 || (gc?.price ?? 0) >= 2
            list.append(Step(at: t, host: hc, guest: gc, slow: slow))
            t += slow ? 1.5 : 0.35
        }
        steps = list
        length = t + 1
    }
}

// MARK: - Talking to the server

extension Online {
    /// Called every 20 seconds while the app is open
    func poll(store: Store, tycoon: TycoonStore, data: TycoonData) async {
        guard enabled, let me else { return }
        await loadFeed()
        await loadGifts()
        await loadLive()
        await Events.shared.load(self)
        // the pretend friend (admin testing) pulls something now and then
        if fakeFriend != nil, Double.random(in: 0..<1) < 0.25, let pool = PoolStore.shared { fakePull(pool: pool) }
        // new big pulls from friends
        let fresh = feed.filter { $0.player_id != me.id && $0.date > lastFeedSeen }
        if let top = fresh.max(by: { $0.value < $1.value }) {
            let who = names[top.player_id] ?? "A friend"
            AchievementCenter.current?.announce(title: "\(who) pulled \(top.item.name)!",
                                                detail: "\(money(top.value)) · \(top.source)", icon: "sparkles")
        }
        if let newest = feed.map({ $0.date }).max(), newest > lastFeedSeen { lastFeedSeen = newest }
        // an unopened gift
        if pendingGift == nil, let gift = gifts.first(where: { $0.to_id == me.id && !$0.opened }) {
            pendingGift = gift
        }
        // a live battle invite
        let seenKey = "live-invites-seen"
        var seen = Set(UserDefaults.standard.stringArray(forKey: seenKey) ?? [])
        for b in liveBattles where b.guest_id == me.id && b.status == "waiting" && !seen.contains(b.id.uuidString) {
            seen.insert(b.id.uuidString)
            AchievementCenter.current?.announce(title: "\(names[b.host_id] ?? "A friend") wants a live pack battle!",
                                                detail: "\(b.count) × \(b.set_name) · open Friends → Play", icon: "bolt.fill")
        }
        UserDefaults.standard.set(Array(seen), forKey: seenKey)
        settleLive(tycoon: tycoon)
    }

    // Feed

    func post(item: TradeItem, value: Double, source: String) {
        guard enabled, let me else { return }
        struct New: Codable { let player_id: UUID; let item: TradeItem; let value: Double; let source: String }
        let row = New(player_id: me.id, item: item, value: (value * 100).rounded() / 100, source: source)
        Task {
            guard let body = try? JSONEncoder().encode(row) else { return }
            _ = try? await request("/rest/v1/feed", method: "POST", body: body, prefer: "return=minimal")
        }
    }

    /// Posts pulls big enough to brag about
    static func brag(_ pull: PackPull) {
        guard pull.price >= 25 || pull.grade != nil || Wishlist.shared.contains(pull.cardID) else { return }
        current?.post(item: TradeItem(pull: pull), value: pull.price, source: pull.tier)
    }
    static func brag(_ card: OwnedCard) {
        guard card.price >= 25 else { return }
        current?.post(item: TradeItem(card: card), value: card.price, source: card.setName)
    }

    func loadFeed() async {
        guard enabled, me != nil else { return }
        do {
            let d = try await request("/rest/v1/feed?select=*&order=created_at.desc&limit=40")
            feed = (try decode([FeedPost].self, d) + fakeFeed).sorted { $0.date > $1.date }
            if !feed.isEmpty {
                let ids = feed.map { $0.id.uuidString }.joined(separator: ",")
                let r = try await request("/rest/v1/reactions?feed_id=in.(\(ids))&select=feed_id,player_id,emoji")
                reactions = try decode([Reaction].self, r)
            }
        } catch {
            message = error.localizedDescription
        }
    }

    func react(_ post: FeedPost, _ emoji: String) async {
        guard let me else { return }
        let mine = reactions.contains { $0.feed_id == post.id && $0.player_id == me.id && $0.emoji == emoji }
        let e = emoji.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? emoji
        do {
            if mine {
                _ = try await request("/rest/v1/reactions?feed_id=eq.\(post.id.uuidString)&player_id=eq.\(me.id.uuidString)&emoji=eq.\(e)",
                                      method: "DELETE", prefer: "return=minimal")
                reactions.removeAll { $0.feed_id == post.id && $0.player_id == me.id && $0.emoji == emoji }
            } else {
                let body = try JSONEncoder().encode([Reaction(feed_id: post.id, player_id: me.id, emoji: emoji)])
                _ = try await request("/rest/v1/reactions", method: "POST", body: body,
                                      prefer: "return=minimal,resolution=ignore-duplicates")
                reactions.append(Reaction(feed_id: post.id, player_id: me.id, emoji: emoji))
            }
        } catch {
            message = error.localizedDescription
        }
    }

    // Gifts

    func loadGifts() async {
        guard enabled, me != nil else { return }
        if let d = try? await request("/rest/v1/gifts?select=*&order=created_at.desc&limit=30"),
           let list = try? decode([Gift].self, d) { gifts = list.filter { $0.from_id == me?.id || $0.to_id == me?.id } }
    }

    /// Sends a card: it leaves your collection now
    func sendGift(_ item: TradeItem, to friend: Player, note: String, store: Store, tycoon: TycoonStore) async throws {
        guard let me else { throw OnlineError.off }
        guard Online.owns(item, store: store, tycoon: tycoon) else { throw OnlineError.missing }
        struct New: Codable { let from_id: UUID; let to_id: UUID; let item: TradeItem; let note: String }
        let body = try JSONEncoder().encode(New(from_id: me.id, to_id: friend.id, item: item, note: String(note.prefix(140))))
        _ = try await request("/rest/v1/gifts", method: "POST", body: body, prefer: "return=minimal")
        Online.remove(item, store: store, tycoon: tycoon)
        Versus.count("giftsSent")
    }

    func openGift(_ gift: Gift, store: Store, tycoon: TycoonStore) async {
        let body = try? JSONSerialization.data(withJSONObject: ["opened": true])
        _ = try? await request("/rest/v1/gifts?id=eq.\(gift.id.uuidString)&opened=eq.false", method: "PATCH",
                               body: body, prefer: "return=minimal")
        let key = "gift-opened-\(gift.id.uuidString)"
        if !UserDefaults.standard.bool(forKey: key) {
            UserDefaults.standard.set(true, forKey: key)
            if let item = gift.item {
                Online.add(item, store: store, tycoon: tycoon)
            } else if let amount = gift.money, amount > 0 {
                if gift.money_kind == "play" { store.balance += amount } else { tycoon.balance += amount }
            }
        }
        if let i = gifts.firstIndex(of: gift) { gifts[i].opened = true }
    }

    // Live battles

    func loadLive() async {
        guard enabled, me != nil else { return }
        if let d = try? await request("/rest/v1/live_battles?select=*&order=created_at.desc&limit=20"),
           let list = try? decode([LiveBattle].self, d) {
            liveBattles = list.filter { $0.host_id == me?.id || $0.guest_id == me?.id } + fakeLive
        }
    }

    func fetchLive(_ id: UUID) async -> LiveBattle? {
        guard let d = try? await request("/rest/v1/live_battles?id=eq.\(id.uuidString)&select=*") else { return nil }
        return (try? decode([LiveBattle].self, d))?.first
    }

    /// Host: you pay now, and both sides' packs are opened (but kept hidden until the battle plays)
    func hostLive(against friend: Player, info: TycoonSetInfo, count: Int, data: TycoonData, tycoon: TycoonStore) async throws -> LiveBattle {
        guard let me else { throw OnlineError.off }
        guard let pack = info.pack, let set = await data.load(info) else { throw OnlineError.server("Couldn't load that set.") }
        guard tycoon.balance >= pack.price * Double(count) else { throw OnlineError.server("Not enough Tycoon cash.") }
        var mine: [OwnedCard] = []
        for _ in 0..<count { if let p = tycoon.buy(pack, set: set) { mine += p.flatMap { $0.cards } } }
        let maker = PackMaker(set: set)
        let theirs: [OwnedCard] = maker.packs(count).flatMap { $0 }.map { OwnedCard(card: $0, set: info) }
        struct New: Codable {
            let host_id: UUID; let guest_id: UUID; let set_id: String; let set_name: String
            let pack_price: Double; let count: Int; let host_cards: [TradeItem]; let guest_cards: [TradeItem]
            let host_value: Double; let guest_value: Double
        }
        func total(_ c: [OwnedCard]) -> Double { (c.reduce(0) { $0 + $1.price } * 100).rounded() / 100 }
        let row = New(host_id: me.id, guest_id: friend.id, set_id: info.id, set_name: info.name, pack_price: pack.price,
                      count: count, host_cards: mine.map { TradeItem(card: $0) }, guest_cards: theirs.map { TradeItem(card: $0) },
                      host_value: total(mine), guest_value: total(theirs))
        do {
            let d = try await request("/rest/v1/live_battles", method: "POST", body: try JSONEncoder().encode(row),
                                      prefer: "return=representation")
            guard let made = try decode([LiveBattle].self, d).first else { throw OnlineError.server("No battle came back.") }
            await loadLive()
            return made
        } catch {
            // couldn't host: keep the packs you paid for
            for c in mine { tycoon.cards.insert(c, at: 0) }
            throw error
        }
    }

    /// Guest: pay and start the clock for both phones
    func joinLive(_ b: LiveBattle, tycoon: TycoonStore) async throws -> LiveBattle {
        guard tycoon.balance >= b.cost else { throw OnlineError.server("Not enough Tycoon cash.") }
        let start = ServerDate.string(Date().addingTimeInterval(4))
        let body = try JSONSerialization.data(withJSONObject: ["status": "live", "start_at": start])
        let d = try await request("/rest/v1/live_battles?id=eq.\(b.id.uuidString)&status=eq.waiting", method: "PATCH",
                                  body: body, prefer: "return=representation")
        guard let joined = try decode([LiveBattle].self, d).first else { throw OnlineError.server("That battle already started.") }
        tycoon.balance -= b.cost
        tycoon.spent += b.cost
        await loadLive()
        return joined
    }

    func endLive(_ b: LiveBattle, status: String) async {
        let body = try? JSONSerialization.data(withJSONObject: ["status": status])
        _ = try? await request("/rest/v1/live_battles?id=eq.\(b.id.uuidString)&status=eq.waiting", method: "PATCH",
                               body: body, prefer: "return=minimal")
        await loadLive()
    }

    /// Hands out the cards once a battle has played (or been called off), once per phone
    func settleLive(tycoon: TycoonStore) {
        guard let me else { return }
        for b in liveBattles where b.host_id == me.id || b.guest_id == me.id {
            let key = "live-settled-\(b.id.uuidString)"
            guard !UserDefaults.standard.bool(forKey: key) else { continue }
            let host = b.host_id == me.id
            var incoming: [TradeItem] = []
            if b.status == "live", let start = b.start, Date() > start.addingTimeInterval(LiveTimeline(b).length) {
                if b.winner == me.id { incoming = b.host_cards + b.guest_cards; Versus.count("battleWins") }
                else if b.winner == nil { incoming = host ? b.host_cards : b.guest_cards }
            } else if host && (b.status == "declined" || b.status == "cancelled") {
                incoming = b.host_cards   // you paid for these: they're yours
            } else {
                continue
            }
            UserDefaults.standard.set(true, forKey: key)
            for item in incoming { Online.add(item, store: nil, tycoon: tycoon) }
        }
    }
}

// MARK: - Feed

struct LiveFeed: View {
    @EnvironmentObject var online: Online
    static let emojis = ["❤️", "🔥", "😱", "😂"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Live pulls", systemImage: "dot.radiowaves.left.and.right").font(.system(size: 17, weight: .heavy))
                Spacer()
                Circle().fill(Color.red).frame(width: 8, height: 8)
                Text("LIVE").font(.system(size: 11, weight: .heavy)).foregroundStyle(Color.red)
            }
            if online.feed.isEmpty {
                Text("Pulls worth $25+, slabs and wishlist hits show up here for both of you.")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft)
            }
            ForEach(online.feed.prefix(15)) { post in row(post) }
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private func row(_ post: FeedPost) -> some View {
        let who = post.player_id == online.me?.id ? "You" : (online.names[post.player_id] ?? "Friend")
        return HStack(alignment: .top, spacing: 10) {
            RemoteImage(urls: post.item.imageURL.map { [$0] } ?? []).aspectRatio(63.0 / 88.0, contentMode: .fit).frame(width: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(who) pulled").font(.system(size: 11)).foregroundStyle(Theme.soft)
                Text(post.item.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                HStack(spacing: 6) {
                    Text(money(post.value)).font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.value)
                    Text("· \(post.source) · \(post.date, style: .relative) ago").font(.system(size: 10)).foregroundStyle(Theme.soft).lineLimit(1)
                }
                HStack(spacing: 6) {
                    ForEach(LiveFeed.emojis, id: \.self) { e in
                        let count = online.reactions.filter { $0.feed_id == post.id && $0.emoji == e }.count
                        let mine = online.reactions.contains { $0.feed_id == post.id && $0.emoji == e && $0.player_id == online.me?.id }
                        Button { Task { await online.react(post, e) } } label: {
                            Text(count > 0 ? "\(e) \(count)" : e).font(.system(size: 13))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(mine ? Theme.green.opacity(0.35) : Color.white.opacity(0.07)))
                        }
                        .buttonStyle(.springy)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Gifts

struct GiftSheet: View {
    let item: TradeItem
    var onSent: () -> Void = {}
    @EnvironmentObject var online: Online
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @Environment(\.dismiss) private var dismiss
    @State private var friend: Player?
    @State private var note = ""
    @State private var sending = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    RemoteImage(urls: item.imageURL.map { [$0] } ?? []).aspectRatio(63.0 / 88.0, contentMode: .fit).frame(width: 70)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name).font(.system(size: 17, weight: .bold))
                        Text(money(item.price)).font(.system(size: 15, weight: .heavy)).foregroundStyle(Theme.value)
                    }
                }
                if online.friends.isEmpty {
                    Text("Add a friend in the Friends tab first.").foregroundStyle(Theme.soft)
                } else {
                    Text("To").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.soft)
                    FriendPicker(friend: $friend)
                    TextField("Add a note (optional)", text: $note, axis: .vertical)
                        .lineLimit(2...4).textFieldStyle(.roundedBorder)
                }
                if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Color(hex: 0xff6b6b)) }
                Spacer()
                Button(action: send) {
                    Label(sending ? "Wrapping…" : "Send gift", systemImage: "gift.fill")
                        .font(.system(size: 17, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(Color(hex: 0xff5fa8), in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(.white)
                }
                .disabled(friend == nil || sending)
                Text("The card leaves your collection and appears wrapped on their phone.")
                    .font(.system(size: 11)).foregroundStyle(Theme.soft)
            }
            .padding(16)
            .background(AppBackground())
            .navigationTitle("Gift a card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    private func send() {
        guard let friend else { return }
        sending = true
        Task {
            do {
                try await online.sendGift(item, to: friend, note: note, store: store, tycoon: tycoon)
                SFX.play(.unlock)
                Haptics.notify(.success)
                dismiss()
                onSent()
            } catch {
                self.error = error.localizedDescription
            }
            sending = false
        }
    }
}

/// A wrapped present: tap to open it
struct GiftOpenView: View {
    let gift: Gift
    @EnvironmentObject var online: Online
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @Environment(\.dismiss) private var dismiss
    @State private var opened = false
    @State private var openStart: Date?
    @State private var wiggle = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            FXBokeh(color: Color(hex: 0xff8cc6), count: 50, seed: 3)
            VStack(spacing: 20) {
                Text("\(online.names[gift.from_id] ?? "A friend") sent you a gift!")
                    .font(.system(size: 22, weight: .heavy)).multilineTextAlignment(.center)
                ZStack {
                    if opened, gift.isMoney {
                        VStack(spacing: 10) {
                            Image(systemName: "banknote.fill").font(.system(size: 90)).foregroundStyle(Theme.value)
                            Text(money(gift.money ?? 0)).font(.system(size: 44, weight: .heavy, design: .rounded))
                        }
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                    } else if opened, let item = gift.item {
                        RemoteImage(urls: item.pull?.largeImages ?? item.tycoonCard?.largeImages
                                    ?? (item.imageURL.map { [$0] } ?? []))
                            .aspectRatio(63.0 / 88.0, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .shadow(color: Color(hex: 0xff8cc6).opacity(0.7), radius: 30)
                            .frame(height: 340)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    } else {
                        present
                            .rotationEffect(.degrees(wiggle ? 4 : -4))
                            .animation(.easeInOut(duration: 0.18).repeatForever(autoreverses: true), value: wiggle)
                            .onTapGesture(perform: open)
                    }
                }
                .frame(height: 360)
                .overlay {
                    if let openStart {
                        RevealConfetti(start: openStart, width: 360, height: 360)
                            .frame(width: 360, height: 360)
                            .allowsHitTesting(false)
                    }
                }
                if opened {
                    VStack(spacing: 6) {
                        Text(gift.title).font(.system(size: 18, weight: .bold))
                        if !gift.isMoney {
                            Text(money(gift.value)).font(.system(size: 16, weight: .heavy)).foregroundStyle(Theme.value)
                        }
                        if !gift.note.isEmpty {
                            Text("“\(gift.note)”").font(.system(size: 15).italic()).multilineTextAlignment(.center)
                                .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
                        }
                    }
                    .padding(.horizontal, 20)
                    Button { dismiss() } label: {
                        Text("Add to my collection").font(.system(size: 17, weight: .bold))
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(Color(hex: 0xff5fa8), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .padding(.horizontal, 24)
                } else {
                    Text("Tap to unwrap").font(.system(size: 15)).foregroundStyle(Theme.soft)
                }
            }
            .foregroundStyle(.white)
        }
        .onAppear {
            wiggle = true
            if UserDefaults.standard.bool(forKey: "demoGift") { DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { open() } }
        }
    }

    private var present: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18).fill(LinearGradient(colors: [Color(hex: 0xff6fb5), Color(hex: 0xc2185b)],
                                                                   startPoint: .top, endPoint: .bottom))
                .frame(width: 200, height: 170).offset(y: 30)
            Rectangle().fill(Color(hex: 0xffe08a)).frame(width: 30, height: 170).offset(y: 30)
            RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0xff8cc6)).frame(width: 224, height: 50).offset(y: -60)
            Rectangle().fill(Color(hex: 0xffe08a)).frame(width: 30, height: 50).offset(y: -60)
            Image(systemName: "heart.fill").font(.system(size: 46)).foregroundStyle(Color(hex: 0xffe08a)).offset(y: -100)
        }
        .shadow(color: Color(hex: 0xff8cc6).opacity(0.5), radius: 24)
    }

    private func open() {
        guard !opened else { return }
        openStart = Date()
        SFX.play(.tear)
        Haptics.pull(level: Haptics.level(price: gift.value) + 1)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { opened = true }
        Task { await online.openGift(gift, store: store, tycoon: tycoon) }
    }
}

/// The small gift button for card viewers
struct GiftButton: View {
    let item: TradeItem
    var onSent: () -> Void = {}
    @EnvironmentObject var online: Online
    @State private var gifting = false

    var body: some View {
        if online.me != nil && !online.friends.isEmpty {
            Button { gifting = true } label: {
                Image(systemName: "gift.fill").font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color(hex: 0xff8cc6))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .accessibilityLabel("Gift to a friend")
            .sheet(isPresented: $gifting) { GiftSheet(item: item, onSent: onSent).presentationDetents([.medium, .large]) }
        }
    }
}

// MARK: - Live pack battles

struct NewLiveSheet: View {
    @EnvironmentObject var online: Online
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData
    @Environment(\.dismiss) private var dismiss
    @State private var friend: Player?
    @State private var count = 1
    @State private var search = ""
    @State private var chosen: TycoonSetInfo?
    @State private var busy = false
    @State private var error = ""
    @State private var hosting: LiveBattle?

    private var sets: [TycoonSetInfo] {
        data.sets.filter { $0.pack != nil && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
    }
    private var cost: Double { (chosen?.pack?.price ?? 0) * Double(count) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Against").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.soft)
                FriendPicker(friend: $friend)
                Picker("Packs", selection: $count) {
                    Text("1 pack").tag(1); Text("3 packs").tag(3); Text("5 packs").tag(5)
                }
                .pickerStyle(.segmented)
                TextField("Search sets", text: $search).textFieldStyle(.roundedBorder)
                List(sets) { s in
                    Button { chosen = s } label: {
                        HStack {
                            Text(s.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                            Spacer()
                            Text(money(s.pack?.price ?? 0)).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.value)
                            if chosen?.id == s.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green) }
                        }
                    }
                    .listRowBackground(chosen?.id == s.id ? Theme.green.opacity(0.2) : Theme.panel)
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
                if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Color(hex: 0xff6b6b)) }
                Text("You both rip at the same time, card by card. Higher total takes every card. Your friend needs the app open to join; you'll wait in a lobby.")
                    .font(.system(size: 11)).foregroundStyle(Theme.soft)
                Button(action: host) {
                    Text(chosen == nil ? "Pick a set" : (busy ? "Opening…" : "Start live battle · \(money(cost))"))
                        .font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Color(hex: 0x8a3fd8), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
                }
                .disabled(chosen == nil || friend == nil || busy || tycoon.balance < cost)
            }
            .padding(16)
            .background(AppBackground())
            .navigationTitle("Live pack battle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .fullScreenCover(item: $hosting, onDismiss: { dismiss() }) { b in LiveBattleScreen(battleID: b.id) }
    }

    private func host() {
        guard let friend, let chosen else { return }
        busy = true
        Task {
            do { hosting = try await online.hostLive(against: friend, info: chosen, count: count, data: data, tycoon: tycoon) }
            catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

/// The lobby and the battle itself, for both players
struct LiveBattleScreen: View {
    let battleID: UUID
    @EnvironmentObject var online: Online
    @EnvironmentObject var tycoon: TycoonStore
    @Environment(\.dismiss) private var dismiss
    @State private var battle: LiveBattle?
    @State private var done = false
    private let ticker = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    private var meHost: Bool { battle?.host_id == online.me?.id }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            FXBokeh(color: Color(hex: 0xb07aff), count: 40, seed: 12)
            if let battle, battle.status == "live", let start = battle.start {
                TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
                    arena(battle, timeline: LiveTimeline(battle), t: ctx.date.timeIntervalSince(start))
                }
            } else {
                lobby
            }
            VStack {
                HStack {
                    Button { leave() } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .bold))
                            .frame(width: 36, height: 36).background(Circle().fill(Color.white.opacity(0.12)))
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                Spacer()
            }
        }
        .foregroundStyle(.white)
        .task { battle = await online.fetchLive(battleID) ?? online.liveBattles.first { $0.id == battleID } }
        .onReceive(ticker) { _ in
            guard battle?.status != "live" else { return }
            Task { if let fresh = await online.fetchLive(battleID) { battle = fresh } }
        }
    }

    private var lobby: some View {
        VStack(spacing: 16) {
            ProgressView().tint(.white).scaleEffect(1.4)
            if let battle {
                let other = online.names[meHost ? battle.guest_id : battle.host_id] ?? "your friend"
                Text(battle.status == "waiting" ? "Waiting for \(other) to join…" : "This battle was \(battle.status).")
                    .font(.system(size: 18, weight: .bold))
                Text("\(battle.count) × \(battle.set_name)").font(.system(size: 13)).foregroundStyle(Theme.soft)
                if battle.status == "waiting" && meHost {
                    Button("Call it off (keep my packs)") {
                        Task { await online.endLive(battle, status: "cancelled"); online.settleLive(tycoon: tycoon); dismiss() }
                    }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(hex: 0xff8a8a))
                }
            }
        }
        .padding(30)
    }

    private func arena(_ b: LiveBattle, timeline: LiveTimeline, t: Double) -> some View {
        let shown = timeline.steps.filter { $0.at <= t }
        let current = shown.last
        let myCards: [TradeItem] = shown.compactMap { meHost ? $0.host : $0.guest }
        let theirCards: [TradeItem] = shown.compactMap { meHost ? $0.guest : $0.host }
        let mySum = myCards.reduce(0) { $0 + $1.price }
        let theirSum = theirCards.reduce(0) { $0 + $1.price }
        let finished = t >= timeline.length
        let other = online.names[meHost ? b.guest_id : b.host_id] ?? "Friend"
        return VStack(spacing: 16) {
            Text(b.set_name.uppercased()).font(.system(size: 12, weight: .heavy)).tracking(1).foregroundStyle(Theme.soft)
                .padding(.top, 50)
            if t < 3 {
                Text("\(Int(ceil(3 - max(t, 0))))").font(.system(size: 90, weight: .black, design: .rounded))
                    .frame(maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 14) {
                    side("You", card: meHost ? current?.host : current?.guest, total: mySum,
                         leading: mySum >= theirSum, win: finished && b.winner == online.me?.id)
                    side(other, card: meHost ? current?.guest : current?.host, total: theirSum,
                         leading: theirSum > mySum, win: finished && b.winner != nil && b.winner != online.me?.id)
                }
                .padding(.horizontal, 14)
                Text("\(shown.count) / \(timeline.steps.count) cards").font(.system(size: 12)).foregroundStyle(Theme.soft)
                Spacer()
                if finished {
                    Text(b.winner == online.me?.id ? "You win every card!" : (b.winner == nil ? "A tie: you each keep yours" : "\(other) wins this one"))
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundStyle(b.winner == online.me?.id ? Theme.value : .white)
                        .onAppear { finish(b) }
                    Button { dismiss() } label: {
                        Text("Done").font(.system(size: 17, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(Color(hex: 0x8a3fd8), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .padding(.horizontal, 24).padding(.bottom, 20)
                }
            }
        }
    }

    private func side(_ name: String, card: TradeItem?, total: Double, leading: Bool, win: Bool) -> some View {
        VStack(spacing: 8) {
            Text(name).font(.system(size: 14, weight: .bold)).lineLimit(1)
            Text(money(total)).font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(win ? Theme.value : (leading ? .white : Theme.soft))
                .contentTransition(.numericText())
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05))
                if let card {
                    RemoteImage(urls: card.tycoonCard?.largeImages ?? card.pull?.largeImages ?? (card.imageURL.map { [$0] } ?? []))
                        .aspectRatio(63.0 / 88.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .id(card.id)
                        .transition(.asymmetric(insertion: .scale(scale: 0.7).combined(with: .opacity), removal: .opacity))
                }
            }
            .aspectRatio(63.0 / 88.0, contentMode: .fit)
            .shadow(color: (card?.price ?? 0) >= 10 ? Theme.gold.opacity(0.7) : .clear, radius: 18)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: card?.id)
            Text(card.map { money($0.price) } ?? " ").font(.system(size: 13, weight: .bold))
                .foregroundStyle((card?.price ?? 0) >= 10 ? Theme.gold : Theme.soft)
            if win { Label("Winner", systemImage: "crown.fill").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.gold) }
        }
        .frame(maxWidth: .infinity)
    }

    private func finish(_ b: LiveBattle) {
        guard !done else { return }
        done = true
        online.settleLive(tycoon: tycoon)
        if b.winner == online.me?.id { SFX.play(.unlock); Haptics.pull(level: 5) } else { SFX.play(.thud) }
    }

    private func leave() {
        if let b = battle, b.status == "waiting", meHost {
            Task { await online.endLive(b, status: "cancelled"); online.settleLive(tycoon: tycoon) }
        }
        dismiss()
    }
}

struct LiveBattleCard: View {
    let battle: LiveBattle
    let onOpen: () -> Void
    @EnvironmentObject var online: Online
    @EnvironmentObject var tycoon: TycoonStore
    @State private var error = ""

    private var meHost: Bool { battle.host_id == online.me?.id }
    private var other: String { online.names[meHost ? battle.guest_id : battle.host_id] ?? "your friend" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(meHost ? "You vs \(other)" : "\(other) vs you", systemImage: "bolt.fill").font(.system(size: 15, weight: .bold))
                Spacer()
                Text(statusText).font(.system(size: 12, weight: .bold)).foregroundStyle(statusColor)
            }
            Text("\(battle.count) × \(battle.set_name) · \(money(battle.cost)) each").font(.system(size: 12)).foregroundStyle(Theme.soft)
            if battle.status == "waiting" {
                if meHost {
                    Button("Open lobby", action: onOpen).buttonStyle(.bordered)
                } else {
                    HStack {
                        Button("Decline") { Task { await online.endLive(battle, status: "declined") } }.buttonStyle(.bordered)
                        Button("Join · \(money(battle.cost))") { join() }
                            .buttonStyle(.borderedProminent).tint(Color(hex: 0x8a3fd8))
                            .disabled(tycoon.balance < battle.cost)
                    }
                }
            } else if battle.status == "live" {
                Button("Watch", action: onOpen).buttonStyle(.bordered)
            }
            if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Color(hex: 0xff6b6b)) }
        }
        .font(.system(size: 14, weight: .semibold))
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
    }

    private var statusText: String {
        switch battle.status {
        case "waiting": return meHost ? "WAITING" : "INVITED"
        case "live":
            if let s = battle.start, Date() < s.addingTimeInterval(LiveTimeline(battle).length) { return "LIVE" }
            if battle.winner == nil { return "TIE" }
            return battle.winner == online.me?.id ? "YOU WON" : "\(other.uppercased()) WON"
        default: return battle.status.uppercased()
        }
    }

    private var statusColor: Color {
        statusText == "YOU WON" ? Theme.value : (statusText == "LIVE" || statusText == "INVITED" ? Color(hex: 0xb07aff) : Theme.soft)
    }

    private func join() {
        Task {
            do { _ = try await online.joinLive(battle, tycoon: tycoon); onOpen() }
            catch { self.error = error.localizedDescription }
        }
    }
}

// MARK: - Display shelf

struct ShelfView: View {
    let items: [TradeItem]
    var title = "Display shelf"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: "square.stack.3d.up.fill").font(.system(size: 20, weight: .bold))
            ForEach(Array(stride(from: 0, to: max(items.count, 1), by: 3)), id: \.self) { start in
                VStack(spacing: 0) {
                    HStack(alignment: .bottom, spacing: 14) {
                        ForEach(0..<3, id: \.self) { j in
                            if let item = items[safe: start + j] {
                                ShelfSlab(item: item, index: start + j)
                            } else {
                                Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: items.isEmpty ? 60 : 0)
                    // the wooden plank
                    LinearGradient(colors: [Color(hex: 0x8a5a32), Color(hex: 0x5a3519)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 14)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .shadow(color: .black.opacity(0.6), radius: 8, y: 6)
                }
            }
        }
    }
}

private struct ShelfSlab: View {
    let item: TradeItem
    let index: Int
    @State private var sway = false

    private var facts: SlabFacts? {
        if let p = item.pull, p.grade != nil { return SlabFacts(pull: p) }
        if let c = item.tycoonCard, c.isSlab { return c.slabFacts }
        return nil
    }

    var body: some View {
        Group {
            if let facts {
                SlabCase(facts: facts)
            } else {
                RemoteImage(urls: item.imageURL.map { [$0] } ?? []).aspectRatio(63.0 / 88.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            }
        }
        .frame(maxWidth: .infinity)
        .rotation3DEffect(.degrees(sway ? 9 : -9), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
        .shadow(color: .black.opacity(0.5), radius: 6, y: 4)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.6 + Double(index % 3) * 0.4).repeatForever(autoreverses: true).delay(Double(index) * 0.3)) {
                sway = true
            }
        }
    }
}

struct ShelfEditor: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var online: Online
    @State private var picked: [TradeItem] = Shelf.items

    private var slabs: [TradeItem] {
        let pulls = store.pulls.filter { $0.grade != nil }.map { TradeItem(pull: $0) }
        let ty = tycoon.cards.filter { $0.isSlab }.map { TradeItem(card: $0) }
        return (pulls + ty).sorted { $0.price > $1.price }
    }

    var body: some View {
        List {
            Section {
                ShelfView(items: picked, title: "Preview").listRowBackground(Color.clear)
            }
            Section("Your slabs (pick up to \(Shelf.max))") {
                if slabs.isEmpty { Text("No slabs yet. Pull some, or grade cards in Tycoon.").foregroundStyle(Theme.soft) }
                ForEach(slabs) { item in
                    let on = picked.contains { $0.id == item.id }
                    Button {
                        if on { picked.removeAll { $0.id == item.id } }
                        else if picked.count < Shelf.max { picked.append(item) }
                        Shelf.items = picked
                        Haptics.select()
                    } label: {
                        HStack(spacing: 12) {
                            RemoteImage(urls: item.imageURL.map { [$0] } ?? []).frame(width: 36, height: 50)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                Text(item.detail).font(.system(size: 11)).foregroundStyle(Theme.soft).lineLimit(1)
                            }
                            Spacer()
                            Text(money(item.price)).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.value)
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.green : Theme.soft)
                        }
                    }
                    .listRowBackground(Theme.panel)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Display shelf")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { Task { await online.sync(store: store, tycoon: tycoon) } }
    }
}
