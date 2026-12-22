import SwiftUI

// The Friends tab: pick a username, the leaderboard, friends' showcases, and trades.

struct SocialView: View {
    @EnvironmentObject var online: Online
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var pool: PoolStore
    @State private var section: Part = UserDefaults.standard.bool(forKey: "autoPlayTab") ? .play : .leaderboard

    enum Part: String, CaseIterable, Identifiable {
        case leaderboard = "Leaders", friends = "Friends", play = "Play", trades = "Trades"
        var id: Self { self }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !online.enabled {
                    OnlineOff()
                } else if online.me == nil {
                    JoinView()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            MeCard()
                            PinReminderCard()
                            Picker("Show", selection: $section) {
                                ForEach(Part.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            switch section {
                            case .leaderboard: LeaderboardList()
                            case .friends: FriendsList()
                            case .play: VersusHub()
                            case .trades: TradesList()
                            }
                            if !online.message.isEmpty {
                                Text(online.message).font(.system(size: 12)).foregroundStyle(Theme.soft)
                            }
                        }
                        .padding(16)
                    }
                    .refreshable { await refreshAll() }
                }
            }
            .background(AppBackground())
            .navigationTitle("Friends")
            .task {
                if UserDefaults.standard.bool(forKey: "demoVersus") {
                    await online.demo(pool: pool)
                    online.hasPin = false
                    return
                }
                await online.loadMe()
                await online.checkPin()
                await refreshAll()
            }
        }
    }

    private func refreshAll() async {
        await online.sync(store: store, tycoon: tycoon)
        await online.loadLeaders(by: "collection_value")
        await online.loadFriends()
        await online.loadTrades()
        await online.loadVersus()
    }
}

private struct OnlineOff: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.2.wave.2.fill").font(.system(size: 44)).foregroundStyle(Theme.value)
            Text("Friends are almost ready").font(.system(size: 20, weight: .bold))
            Text("Online play needs the free server to be set up first. Once it is, the next app update switches this on.")
                .multilineTextAlignment(.center).foregroundStyle(Theme.soft)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct JoinView: View {
    @EnvironmentObject var online: Online
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @State private var name = ""
    @State private var busy = false
    @State private var error = ""
    // "-autoSignBackIn 1": screenshot step only
    @State private var signingBackIn = UserDefaults.standard.integer(forKey: "autoSignBackIn") > 0

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Text("Pick a username").font(.system(size: 24, weight: .bold))
            Text("Friends find you by this name. Letters, numbers and _ only.")
                .font(.system(size: 14)).foregroundStyle(Theme.soft).multilineTextAlignment(.center)
            TextField("username", text: $name)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 20, weight: .semibold))
                .multilineTextAlignment(.center)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
            Button {
                Task {
                    busy = true
                    defer { busy = false }
                    do {
                        try await online.join(username: name)
                        await online.sync(store: store, tycoon: tycoon)
                        error = ""
                    } catch let e {
                        error = e.localizedDescription
                    }
                }
            } label: {
                Text(busy ? "Joining…" : "Join")
                    .font(.system(size: 18, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Capsule().fill(Theme.green))
                    .foregroundStyle(Color.white)
            }
            .disabled(busy || name.count < 2)
            if !error.isEmpty { Text(error).font(.system(size: 13)).foregroundStyle(Color(hex: 0xff6b6b)) }
            Button { signingBackIn = true } label: {
                (Text("Already have an account? ").foregroundColor(Theme.soft)
                    + Text("Sign back in").foregroundColor(Theme.value).bold())
                    .font(.system(size: 15))
                    .padding(.vertical, 6)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.springy)
            Spacer()
        }
        .padding(24)
        .sheet(isPresented: $signingBackIn) { SignBackInView().environmentObject(online) }
    }
}

private struct MeCard: View {
    @EnvironmentObject var online: Online
    @State private var renaming = false

    var body: some View {
        if let me = online.me {
            HStack(spacing: 12) {
                Text(String(me.username.prefix(1)).uppercased())
                    .font(.system(size: 22, weight: .heavy))
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Theme.green))
                VStack(alignment: .leading, spacing: 2) {
                    Button { renaming = true } label: {
                        HStack(spacing: 5) {
                            Text(me.username).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                            Image(systemName: "pencil").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.soft)
                        }
                        .frame(minHeight: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.springy)
                    .accessibilityLabel("Change username")
                    Text("Collection \(money(me.collection_value)) · Tycoon \(money(me.tycoon_net_worth))")
                        .font(.system(size: 12)).foregroundStyle(Theme.soft).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer()
                NavigationLink { ShelfEditor() } label: {
                    Label("Shelf", systemImage: "square.stack.3d.up.fill").font(.system(size: 12, weight: .bold))
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
            .sheet(isPresented: $renaming) { RenameView().environmentObject(online) }
        }
    }
}

private struct LeaderboardList: View {
    @EnvironmentObject var online: Online
    @State private var byTycoon = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Rank by", selection: $byTycoon) {
                Text("Collection value").tag(false)
                Text("Tycoon net worth").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: byTycoon) { value in
                Task { await online.loadLeaders(by: value ? "tycoon_net_worth" : "collection_value") }
            }
            ForEach(Array(online.leaders.enumerated()), id: \.element.id) { i, p in
                NavigationLink { PlayerView(player: p) } label: {
                    HStack(spacing: 12) {
                        Text("\(i + 1)")
                            .font(.system(size: 16, weight: .heavy)).monospacedDigit()
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(i == 0 ? Theme.gold : (i < 3 ? Color.white.opacity(0.25) : Theme.panel)))
                            .foregroundStyle(i == 0 ? Color.black : Color.white)
                        Text(p.username).font(.system(size: 16, weight: p.id == online.me?.id ? .heavy : .semibold))
                        if p.id == online.me?.id { Text("you").font(.system(size: 11)).foregroundStyle(Theme.soft) }
                        Spacer()
                        Text(money(byTycoon ? p.tycoon_net_worth : p.collection_value))
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.value).monospacedDigit()
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
                }
                .buttonStyle(.springy)
            }
        }
    }
}

private struct FriendsList: View {
    @EnvironmentObject var online: Online
    @State private var search = ""
    @State private var found: Player?
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Add a friend by username", text: $search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel))
                Button("Find") {
                    Task {
                        found = await online.find(search)
                        note = found == nil ? "Nobody called \(search)" : ""
                    }
                }
                .font(.system(size: 15, weight: .semibold))
            }
            if let found {
                HStack {
                    Text(found.username).font(.system(size: 16, weight: .semibold))
                    Spacer()
                    Button("Add friend") {
                        Task {
                            await online.addFriend(found)
                            self.found = nil
                            search = ""
                        }
                    }
                    .font(.system(size: 14, weight: .bold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.green))
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
            }
            if !note.isEmpty { Text(note).font(.system(size: 13)).foregroundStyle(Theme.soft) }
            if online.friends.isEmpty {
                Text("No friends yet. Add someone by their username.").foregroundStyle(Theme.soft)
            }
            ForEach(online.friends) { p in
                NavigationLink { PlayerView(player: p) } label: {
                    HStack {
                        Text(p.username).font(.system(size: 16, weight: .semibold))
                        Spacer()
                        Text(money(p.collection_value)).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.value)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.soft)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
                }
                .buttonStyle(.springy)
            }
        }
    }
}

/// Someone's profile: their best cards, and a button to trade
struct PlayerView: View {
    let player: Player
    @EnvironmentObject var online: Online
    @State private var trading = false

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 18) {
                    stat("Collection", money(player.collection_value))
                    stat("Tycoon", money(player.tycoon_net_worth))
                    stat("Packs", "\(player.packs_opened)")
                }
                if player.id != online.me?.id {
                    HStack(spacing: 10) {
                        if !online.friends.contains(where: { $0.id == player.id }) {
                            Button("Add friend") { Task { await online.addFriend(player) } }
                                .buttonStyle(.bordered)
                        }
                        Button("Propose a trade") { trading = true }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.green)
                    }
                }
                if !(player.shelf ?? []).isEmpty { ShelfView(items: player.shelf ?? []) }
                FriendWishlist(items: player.wishlist ?? [])
                Text("Showcase").font(.system(size: 20, weight: .bold))
                if player.showcase.isEmpty { Text("Nothing to show yet.").foregroundStyle(Theme.soft) }
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(player.showcase) { item in
                        TradeItemTile(item: item, picked: false)
                    }
                }
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle(player.username)
        .sheet(isPresented: $trading) { TradeComposer(friend: player).presentationDetents([.large]) }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.soft)
            Text(value).font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}

struct TradeItemTile: View {
    let item: TradeItem
    let picked: Bool

    var body: some View {
        VStack(spacing: 3) {
            RemoteImage(urls: item.imageURL.map { [$0] } ?? [])
                .frame(height: 120)
                .overlay(alignment: .topTrailing) {
                    if picked {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20)).foregroundStyle(Theme.value)
                            .background(Circle().fill(Color.black))
                            .offset(x: 4, y: -4)
                    }
                }
            Text(money(item.price)).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.value)
            Text(item.name).font(.system(size: 10)).foregroundStyle(Theme.soft).lineLimit(1)
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 10).stroke(picked ? Theme.value : Color.clear, lineWidth: 2))
    }
}

/// Pick cards to give and cards to ask for, then send
struct TradeComposer: View {
    let friend: Player
    @EnvironmentObject var online: Online
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @Environment(\.dismiss) private var dismiss
    @State private var give = Set<UUID>()
    @State private var get = Set<UUID>()
    @State private var busy = false
    @State private var error = ""

    private var mine: [TradeItem] {
        let all: [TradeItem] = store.pulls.map { TradeItem(pull: $0) } + tycoon.cards.map { TradeItem(card: $0) }
        return Array(all.sorted { $0.price > $1.price }.prefix(120))
    }
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    private var giveValue: Double { mine.filter { give.contains($0.id) }.reduce(0) { $0 + $1.price } }
    private var getValue: Double { friend.showcase.filter { get.contains($0.id) }.reduce(0) { $0 + $1.price } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("You give · \(money(giveValue))").font(.system(size: 17, weight: .bold))
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(mine) { item in
                            TradeItemTile(item: item, picked: give.contains(item.id))
                                .onTapGesture { toggleGive(item.id) }
                        }
                    }
                    Text("You get from \(friend.username) · \(money(getValue))").font(.system(size: 17, weight: .bold))
                        .padding(.top, 8)
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(friend.showcase) { item in
                            TradeItemTile(item: item, picked: get.contains(item.id))
                                .onTapGesture { toggleGet(item.id) }
                        }
                    }
                    if !error.isEmpty { Text(error).foregroundStyle(Color(hex: 0xff6b6b)) }
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle("Trade")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Sending…" : "Send") { send() }
                        .disabled(busy || (give.isEmpty && get.isEmpty))
                }
            }
        }
    }

    private func toggleGive(_ id: UUID) {
        if give.contains(id) { give.remove(id) } else { give.insert(id) }
        Haptics.select()
    }

    private func toggleGet(_ id: UUID) {
        if get.contains(id) { get.remove(id) } else { get.insert(id) }
        Haptics.select()
    }

    private func send() {
        let offer: [TradeItem] = mine.filter { give.contains($0.id) }
        let wanted: [TradeItem] = friend.showcase.filter { get.contains($0.id) }
        Task {
            busy = true
            defer { busy = false }
            do {
                try await online.propose(to: friend, offer: offer, request: wanted, store: store, tycoon: tycoon)
                dismiss()
            } catch let e {
                error = e.localizedDescription
            }
        }
    }
}

private struct TradesList: View {
    @EnvironmentObject var online: Online
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if online.trades.isEmpty { Text("No trades yet. Open a friend's profile to propose one.").foregroundStyle(Theme.soft) }
            if !error.isEmpty { Text(error).font(.system(size: 13)).foregroundStyle(Color(hex: 0xff6b6b)) }
            ForEach(online.trades) { trade in
                TradeCard(trade: trade, onAnswer: { accept in
                    Task {
                        do { try await online.answer(trade, accept: accept, store: store, tycoon: tycoon) } catch let e { error = e.localizedDescription }
                    }
                }, onCancel: {
                    Task {
                        do { try await online.cancel(trade) } catch let e { error = e.localizedDescription }
                        await online.settleTrades(store: store, tycoon: tycoon)
                    }
                })
            }
        }
    }
}

private struct TradeCard: View {
    let trade: Trade
    let onAnswer: (Bool) -> Void
    let onCancel: () -> Void
    @EnvironmentObject var online: Online

    private var mineToSend: Bool { trade.from_id == online.me?.id }
    private var other: String {
        online.names[mineToSend ? trade.to_id : trade.from_id] ?? "a friend"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(mineToSend ? "To \(other)" : "From \(other)").font(.system(size: 15, weight: .bold))
                Spacer()
                Text(trade.status.capitalized).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(trade.status == "accepted" ? Theme.value : Theme.soft)
            }
            row(mineToSend ? "You give" : "They give", trade.offer)
            row(mineToSend ? "You get" : "They want", trade.request)
            if trade.status == "pending" {
                HStack {
                    if mineToSend {
                        Button("Cancel trade", role: .destructive, action: onCancel)
                    } else {
                        Button("Decline") { onAnswer(false) }.buttonStyle(.bordered)
                        Button("Accept") { onAnswer(true) }.buttonStyle(.borderedProminent).tint(Theme.green)
                    }
                }
                .font(.system(size: 14, weight: .semibold))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
    }

    private func row(_ title: String, _ items: [TradeItem]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(title) · \(money(items.reduce(0) { $0 + $1.price }))").font(.system(size: 12)).foregroundStyle(Theme.soft)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if items.isEmpty { Text("nothing").font(.system(size: 12)).foregroundStyle(Theme.soft) }
                    ForEach(items) { item in
                        RemoteImage(urls: item.imageURL.map { [$0] } ?? []).frame(width: 50, height: 70)
                    }
                }
            }
        }
    }
}
