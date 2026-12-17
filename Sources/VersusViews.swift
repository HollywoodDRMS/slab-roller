import SwiftUI

// The "Play" part of the Friends tab: weekly race, pack battles and trade-up ladders.

struct VersusHub: View {
    @EnvironmentObject var online: Online
    @EnvironmentObject var tycoon: TycoonStore
    @State private var newBattle = false
    @State private var newLadder = false
    @State private var prize: Double?
    @State private var playing: Ladder?
    @State private var newLive = false
    @State private var watching: LiveBattle?
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LiveFeed()
            RaceCard()
            if let prize {
                Label("You won last week's race! +\(money(prize, cents: false)) Tycoon cash", systemImage: "trophy.fill")
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.gold)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.gold.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
            }
            HStack(spacing: 10) {
                bigButton("Pack battle", "Same packs. Higher total takes every card.", "flame.fill", Color(hex: 0xd6542b)) { newBattle = true }
                bigButton("Trade-up", "Same 3 cards each step. Pick the priciest.", "arrow.up.right.circle.fill", Color(hex: 0x3a6fd8)) { newLadder = true }
            }
            .disabled(online.friends.isEmpty)
            Button { newLive = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "bolt.fill").font(.system(size: 20))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Live pack battle").font(.system(size: 16, weight: .heavy))
                        Text("Rip at the same time, card by card").font(.system(size: 11)).opacity(0.85)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .foregroundStyle(.white).padding(14)
                .background(LinearGradient(colors: [Color(hex: 0x8a3fd8), Color(hex: 0x4a1f9e)], startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.springy)
            .disabled(online.friends.isEmpty)
            if !online.liveBattles.isEmpty {
                Text("Live battles").font(.system(size: 17, weight: .heavy)).padding(.top, 4)
                ForEach(online.liveBattles.prefix(8)) { b in LiveBattleCard(battle: b, onOpen: { watching = b }) }
            }
            if online.friends.isEmpty {
                Text("Add a friend first (Friends tab) to challenge them.").font(.system(size: 12)).foregroundStyle(Theme.soft)
            }
            if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Color(hex: 0xff6b6b)) }

            if !online.battles.isEmpty {
                Text("Pack battles").font(.system(size: 17, weight: .heavy)).padding(.top, 4)
                ForEach(online.battles) { b in BattleCard(battle: b) }
            }
            if !online.ladders.isEmpty {
                Text("Trade-ups").font(.system(size: 17, weight: .heavy)).padding(.top, 4)
                ForEach(online.ladders) { l in LadderCard(ladder: l, onPlay: { playing = l }) }
            }
        }
        .task {
            if UserDefaults.standard.bool(forKey: "demoVersus") {
                // screenshot step only: open the trade-up by itself
                if UserDefaults.standard.bool(forKey: "autoLive") {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    watching = online.liveBattles.first
                }
                if UserDefaults.standard.bool(forKey: "autoLadder") {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    playing = online.ladders.first
                }
                return
            }
            await online.loadVersus()
            await online.loadFeed()
            await online.loadLive()
            online.settleLive(tycoon: tycoon)
            prize = online.claimRace(friends: online.friends, tycoon: tycoon)
        }
        .sheet(isPresented: $newBattle) { NewBattleSheet() }
        .sheet(isPresented: $newLadder) { NewLadderSheet() }
        .sheet(isPresented: $newLive) { NewLiveSheet() }
        .fullScreenCover(item: $watching) { b in LiveBattleScreen(battleID: b.id).holdsPopups() }
        .fullScreenCover(item: $playing) { l in LadderPlay(ladder: l).holdsPopups() }
    }

    private func bigButton(_ title: String, _ detail: String, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).font(.system(size: 22))
                Text(title).font(.system(size: 16, weight: .heavy))
                Text(detail).font(.system(size: 11)).opacity(0.85).multilineTextAlignment(.leading)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .padding(12)
            .background(LinearGradient(colors: [color, color.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.springy)
    }
}

// MARK: - Weekly race

struct RaceCard: View {
    @EnvironmentObject var online: Online

    private var racers: [Player] {
        var list = online.friends
        if let me = online.me { list.append(me) }
        return list.sorted { Race.gain($0) > Race.gain($1) }
    }

    private var lastWinner: (String, Double)? {
        var list = online.friends
        if let me = online.me { list.append(me) }
        let scored = list.compactMap { p in Race.lastGain(p).map { (p.username, $0) } }
        guard scored.count >= 2, let best = scored.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return nil }
        return best
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Weekly race", systemImage: "flag.checkered").font(.system(size: 17, weight: .heavy))
                Spacer()
                Text("ends \(Race.ends(), style: .relative)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.soft)
            }
            Text("Who grows their Tycoon net worth the most this week. Winner gets \(money(Race.prize, cents: false)).")
                .font(.system(size: 12)).foregroundStyle(Theme.soft)
            ForEach(Array(racers.enumerated()), id: \.element.id) { i, p in
                let gain = Race.gain(p)
                HStack(spacing: 10) {
                    Text("\(i + 1)").font(.system(size: 15, weight: .heavy)).frame(width: 22)
                        .foregroundStyle(i == 0 ? Theme.gold : Theme.soft)
                    if i == 0 && gain > 0 { Image(systemName: "crown.fill").foregroundStyle(Theme.gold).font(.system(size: 12)) }
                    Text(p.username + (p.id == online.me?.id ? " (you)" : ""))
                        .font(.system(size: 15, weight: p.id == online.me?.id ? .bold : .regular))
                    Spacer()
                    Text((gain >= 0 ? "+" : "−") + money(abs(gain)))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(gain >= 0 ? Theme.value : Color(hex: 0xff6b6b))
                }
            }
            if let lastWinner {
                Text("Last week: \(lastWinner.0) won with +\(money(lastWinner.1))")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.gold)
            }
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
    }
}

// MARK: - Picking a friend

struct FriendPicker: View {
    @EnvironmentObject var online: Online
    @Binding var friend: Player?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(online.friends) { p in
                    Button { friend = p } label: {
                        Text(p.username).font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(friend?.id == p.id ? Theme.green : Theme.panel))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .onAppear { if friend == nil { friend = online.friends.first } }
    }
}

// MARK: - Pack battles

/// Rips packs for a battle: buys them, plays the normal Tycoon rip, and hands back the cards
@MainActor
enum BattleRipper {
    static func open(info: TycoonSetInfo, count: Int, data: TycoonData, tycoon: TycoonStore) async -> OpenedProduct? {
        guard let pack = info.pack, tycoon.balance >= pack.price * Double(count) - 0.0001,
              let set = await data.load(info) else { return nil }
        var packs: [OpenedPack] = []
        for _ in 0..<count {
            guard let opened = tycoon.buy(pack, set: set) else { break }
            for p in opened { packs.append(OpenedPack(number: packs.count + 1, cards: p.cards)) }
        }
        guard !packs.isEmpty else { return nil }
        return OpenedProduct(set: set, product: pack, packs: packs)
    }
}

struct NewBattleSheet: View {
    @EnvironmentObject var online: Online
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData
    @Environment(\.dismiss) private var dismiss
    @State private var friend: Player?
    @State private var count = 1
    @State private var search = ""
    @State private var chosen: TycoonSetInfo?
    @State private var ripping: OpenedProduct?
    @State private var busy = false
    @State private var error = ""
    @State private var sent = false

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
                TextField("Search sets", text: $search)
                    .textFieldStyle(.roundedBorder)
                List(sets) { s in
                    Button { chosen = s } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                Text("\(s.year) · \(s.isOnePiece ? "One Piece" : "Pokémon")").font(.system(size: 11)).foregroundStyle(Theme.soft)
                            }
                            Spacer()
                            Text(money(s.pack?.price ?? 0)).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.value)
                            if chosen?.id == s.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green) }
                        }
                    }
                    .listRowBackground(chosen?.id == s.id ? Theme.green.opacity(0.2) : Theme.panel)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Color(hex: 0xff6b6b)) }
                Text("You both pay for your own packs. Whoever pulls the higher total value takes every card from both sides. A tie: you each keep yours.")
                    .font(.system(size: 11)).foregroundStyle(Theme.soft)
                Button(action: start) {
                    Text(chosen == nil ? "Pick a set" : "Rip \(count) and send · \(money(cost))")
                        .font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Color(hex: 0xd6542b), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
                }
                .disabled(chosen == nil || friend == nil || busy || tycoon.balance < cost)
                Text("Tycoon balance: \(money(tycoon.balance))").font(.system(size: 11)).foregroundStyle(Theme.soft)
            }
            .padding(16)
            .background(AppBackground())
            .navigationTitle("Pack battle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .fullScreenCover(item: $ripping) { opened in
            TycoonRip(opened: opened, battleDone: { cards in send(cards) }).holdsPopups()
        }
    }

    private func start() {
        guard let chosen else { return }
        busy = true
        Task {
            ripping = await BattleRipper.open(info: chosen, count: count, data: data, tycoon: tycoon)
            if ripping == nil { error = "Couldn't open those packs. Check your balance and internet." }
            busy = false
        }
    }

    private func send(_ cards: [OwnedCard]) {
        guard let friend, let chosen, let pack = chosen.pack else { return }
        Task {
            do {
                try await online.startBattle(against: friend, info: chosen, pack: pack, count: count, cards: cards)
                dismiss()
            } catch {
                // Couldn't send it: the cards are yours, nothing is lost
                for c in cards where !tycoon.cards.contains(c) { tycoon.cards.insert(c, at: 0) }
                self.error = "Couldn't send the battle (\(error.localizedDescription)). Your cards were kept."
            }
        }
    }
}

struct BattleCard: View {
    let battle: Battle
    @EnvironmentObject var online: Online
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData
    @State private var ripping: OpenedProduct?
    @State private var error = ""
    @State private var result: String?

    private var mine: Bool { battle.from_id == online.me?.id }
    private var other: String { online.names[mine ? battle.to_id : battle.from_id] ?? "your friend" }
    private var myValue: Double { mine ? battle.from_value : battle.to_value }
    private var theirValue: Double { mine ? battle.to_value : battle.from_value }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(mine ? "You vs \(other)" : "\(other) vs you").font(.system(size: 15, weight: .bold))
                Spacer()
                Text(statusText).font(.system(size: 12, weight: .bold)).foregroundStyle(statusColor)
            }
            Text("\(battle.count) × \(battle.set_name) · \(money(battle.cost))")
                .font(.system(size: 12)).foregroundStyle(Theme.soft).lineLimit(1)
            if battle.status == "done" {
                HStack(spacing: 16) {
                    score("You", myValue, win: battle.winner == online.me?.id)
                    score(other, theirValue, win: battle.winner != nil && battle.winner != online.me?.id)
                }
                cardsRow(battle.from_cards + battle.to_cards)
            } else if battle.status == "open" {
                if mine {
                    Text("Your pull: \(money(battle.from_value)). Waiting for \(other) to rip.")
                        .font(.system(size: 13)).foregroundStyle(.white)
                    Button("Cancel battle (get your cards back)", role: .destructive) { decline() }
                        .font(.system(size: 13, weight: .semibold))
                } else {
                    Text("Their pull is hidden until you rip.").font(.system(size: 13)).foregroundStyle(.white)
                    HStack {
                        Button("Decline") { decline() }.buttonStyle(.bordered)
                        Button("Rip \(battle.count) for \(money(currentCost))") { accept() }
                            .buttonStyle(.borderedProminent).tint(Color(hex: 0xd6542b))
                            .disabled(tycoon.balance < currentCost)
                    }
                    .font(.system(size: 14, weight: .semibold))
                }
            }
            if let result { Text(result).font(.system(size: 14, weight: .heavy)).foregroundStyle(Theme.gold) }
            if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Color(hex: 0xff6b6b)) }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
        .fullScreenCover(item: $ripping) { opened in
            TycoonRip(opened: opened, battleDone: { cards in finish(cards) }).holdsPopups()
        }
    }

    private var info: TycoonSetInfo? { data.sets.first { $0.id == battle.set_id } }
    private var currentCost: Double { (info?.pack?.price ?? battle.pack_price) * Double(battle.count) }

    private var statusText: String {
        switch battle.status {
        case "done":
            if battle.winner == nil { return "TIE" }
            return battle.winner == online.me?.id ? "YOU WON" : "\(other.uppercased()) WON"
        case "open": return mine ? "WAITING" : "YOUR TURN"
        case "declined": return "DECLINED"
        default: return "CANCELLED"
        }
    }

    private var statusColor: Color {
        if battle.status == "done" { return battle.winner == online.me?.id ? Theme.value : (battle.winner == nil ? Theme.soft : Color(hex: 0xff6b6b)) }
        return battle.status == "open" && !mine ? Theme.gold : Theme.soft
    }

    private func score(_ who: String, _ value: Double, win: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if win { Image(systemName: "crown.fill").foregroundStyle(Theme.gold).font(.system(size: 11)) }
                Text(who).font(.system(size: 12)).foregroundStyle(Theme.soft)
            }
            Text(money(value)).font(.system(size: 18, weight: .heavy)).foregroundStyle(win ? Theme.value : .white)
        }
    }

    private func cardsRow(_ items: [TradeItem]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(items.sorted { $0.price > $1.price }.prefix(12)) { item in
                    VStack(spacing: 2) {
                        RemoteImage(urls: item.imageURL.map { [$0] } ?? []).frame(width: 46, height: 64)
                        Text(money(item.price)).font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.soft)
                    }
                }
            }
        }
    }

    private func decline() {
        Task {
            do { try await online.declineBattle(battle) } catch { self.error = error.localizedDescription }
            await online.settleBattles(tycoon: tycoon)
        }
    }

    private func accept() {
        guard let info else { error = "That set isn't in today's list. Pull down to refresh."; return }
        Task {
            ripping = await BattleRipper.open(info: info, count: battle.count, data: data, tycoon: tycoon)
            if ripping == nil { error = "Couldn't open those packs. Check your balance and internet." }
        }
    }

    private func finish(_ cards: [OwnedCard]) {
        Task {
            do {
                let winner = try await online.finishBattle(battle, cards: cards, tycoon: tycoon)
                let total = cards.count + battle.from_cards.count
                if winner == online.me?.id {
                    result = "You won! All \(total) cards are in your Tycoon collection."
                    SFX.play(.unlock)
                } else if winner == nil {
                    result = "A tie! You each keep your own cards."
                } else {
                    result = "\(other) won this one."
                    SFX.play(.thud)
                }
            } catch {
                // The battle couldn't be saved: keep the cards rather than lose them
                for c in cards where !tycoon.cards.contains(c) { tycoon.cards.insert(c, at: 0) }
                self.error = "Couldn't save the result (\(error.localizedDescription)). Your cards were kept."
            }
        }
    }
}

// MARK: - Trade-up ladders

struct NewLadderSheet: View {
    @EnvironmentObject var online: Online
    @EnvironmentObject var pool: PoolStore
    @Environment(\.dismiss) private var dismiss
    @State private var friend: Player?
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Against").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.soft)
                FriendPicker(friend: $friend)
                VStack(alignment: .leading, spacing: 8) {
                    Text("How it works").font(.system(size: 15, weight: .bold))
                    Text("You both start with the same cheap card.")
                    Text("There are 5 steps. Each step shows 3 cards with the prices hidden, and you both see the same 3.")
                    Text("Pick the one you think is worth the most. It becomes your card.")
                    Text("Highest total of your 5 picks wins, and the winner keeps their final card.")
                }
                .font(.system(size: 13)).foregroundStyle(Theme.soft)
                .padding(14)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
                if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Color(hex: 0xff6b6b)) }
                Spacer()
                Button(action: start) {
                    Text(busy ? "Sending…" : "Send challenge")
                        .font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Color(hex: 0x3a6fd8), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
                }
                .disabled(friend == nil || busy)
            }
            .padding(16)
            .background(AppBackground())
            .navigationTitle("Trade-up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    private func start() {
        guard let friend else { return }
        busy = true
        Task {
            if pool.cards.isEmpty { await pool.refresh() }
            guard let made = Ladder.make(pool: pool) else {
                error = "Couldn't pick cards right now. Try again in a moment."
                busy = false
                return
            }
            do {
                try await online.startLadder(against: friend, starter: made.0, steps: made.1)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

struct LadderCard: View {
    let ladder: Ladder
    let onPlay: () -> Void
    @EnvironmentObject var online: Online
    @State private var error = ""

    private var mine: Bool { ladder.from_id == online.me?.id }
    private var other: String { online.names[mine ? ladder.to_id : ladder.from_id] ?? "your friend" }
    private var myPicks: [Int]? { mine ? ladder.from_picks : ladder.to_picks }
    private var myScore: Double { mine ? ladder.from_score : ladder.to_score }
    private var theirScore: Double { mine ? ladder.to_score : ladder.from_score }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(mine ? "You vs \(other)" : "\(other) vs you").font(.system(size: 15, weight: .bold))
                Spacer()
                Text(statusText).font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ladder.status == "done" && ladder.winner == online.me?.id ? Theme.value :
                                        (ladder.status == "open" && myPicks == nil ? Theme.gold : Theme.soft))
            }
            HStack(spacing: 8) {
                RemoteImage(urls: ladder.starter.imageURL.map { [$0] } ?? []).frame(width: 34, height: 48)
                Text("Starts with \(ladder.starter.name)").font(.system(size: 12)).foregroundStyle(Theme.soft).lineLimit(1)
            }
            if ladder.status == "done" {
                HStack(spacing: 16) {
                    VStack(alignment: .leading) {
                        Text("You").font(.system(size: 12)).foregroundStyle(Theme.soft)
                        Text(money(myScore)).font(.system(size: 18, weight: .heavy))
                    }
                    VStack(alignment: .leading) {
                        Text(other).font(.system(size: 12)).foregroundStyle(Theme.soft)
                        Text(money(theirScore)).font(.system(size: 18, weight: .heavy))
                    }
                    Spacer()
                    if ladder.winner == online.me?.id, let picks = myPicks, let prize = ladder.finalCard(picks) {
                        VStack(spacing: 2) {
                            RemoteImage(urls: prize.imageURL.map { [$0] } ?? []).frame(width: 40, height: 56)
                            Text("Yours").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.value)
                        }
                    }
                }
            } else if ladder.status == "open" {
                if myPicks == nil {
                    HStack {
                        Button(mine ? "Cancel" : "Decline") { decline() }.buttonStyle(.bordered)
                        Button("Play") { onPlay() }.buttonStyle(.borderedProminent).tint(Color(hex: 0x3a6fd8))
                    }
                    .font(.system(size: 14, weight: .semibold))
                } else {
                    Text("Your total: \(money(myScore)). Waiting for \(other).").font(.system(size: 13))
                }
            }
            if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Color(hex: 0xff6b6b)) }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
    }

    private var statusText: String {
        switch ladder.status {
        case "done":
            if ladder.winner == nil { return "TIE" }
            return ladder.winner == online.me?.id ? "YOU WON" : "\(other.uppercased()) WON"
        case "open": return myPicks == nil ? "YOUR TURN" : "WAITING"
        case "declined": return "DECLINED"
        default: return "CANCELLED"
        }
    }

    private func decline() {
        Task { do { try await online.declineLadder(ladder) } catch { self.error = error.localizedDescription } }
    }
}

struct LadderPlay: View {
    let ladder: Ladder
    @EnvironmentObject var online: Online
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var picks: [Int] = []
    @State private var revealed = false
    @State private var sending = false
    @State private var done = false
    @State private var error = ""

    private var current: TradeItem? {
        guard let last = picks.last, picks.count <= ladder.steps.count else { return ladder.starter }
        return ladder.steps[picks.count - 1][last]
    }
    private var total: Double { ladder.score(picks) }

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 14) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .bold))
                            .frame(width: 36, height: 36).background(Circle().fill(Color.white.opacity(0.12)))
                    }
                    Spacer()
                    Text(done ? "Finished" : "Step \(step + 1) of \(ladder.steps.count)").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text(money(total)).font(.system(size: 15, weight: .heavy)).foregroundStyle(Theme.value)
                }
                .padding(.horizontal, 16)
                ladderBar
                if done { finished } else { stepView }
            }
            .padding(.top, 8)
        }
        .foregroundStyle(.white)
        .onAppear { if UserDefaults.standard.bool(forKey: "autoLadder") { autoPlay() } }
    }

    /// Five dots showing how far up the ladder you are
    private var ladderBar: some View {
        HStack(spacing: 6) {
            ForEach(0..<ladder.steps.count, id: \.self) { i in
                Capsule().fill(i < picks.count ? Theme.value : Color.white.opacity(0.15)).frame(height: 6)
            }
        }
        .padding(.horizontal, 16)
    }

    private var stepView: some View {
        let options = ladder.steps[step]
        let best = options.indices.max { options[$0].price < options[$1].price }
        return VStack(spacing: 12) {
            if let current {
                HStack(spacing: 8) {
                    RemoteImage(urls: current.imageURL.map { [$0] } ?? []).frame(width: 30, height: 42)
                    Text("Your card: \(current.name)").font(.system(size: 13)).foregroundStyle(Theme.soft).lineLimit(1)
                }
            }
            Text(revealed ? "Here's what they were worth" : "Trade up to the one worth the most")
                .font(.system(size: 18, weight: .heavy))
            HStack(alignment: .top, spacing: 10) {
                ForEach(options.indices, id: \.self) { i in
                    let item = options[i]
                    let chosen = revealed && picks.last == i && picks.count == step + 1
                    Button { pick(i) } label: {
                        VStack(spacing: 6) {
                            RemoteImage(urls: item.pull?.largeImages ?? (item.imageURL.map { [$0] } ?? []))
                                .aspectRatio(63.0 / 88.0, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6)
                                    .stroke(chosen ? Theme.gold : Color.clear, lineWidth: 3))
                            Text(item.name).font(.system(size: 11, weight: .semibold)).lineLimit(2)
                                .multilineTextAlignment(.center).frame(height: 28)
                            Text(revealed ? money(item.price) : "$ ?")
                                .font(.system(size: 15, weight: .heavy))
                                .foregroundStyle(revealed ? (i == best ? Theme.value : Color(hex: 0xff8a8a)) : Theme.soft)
                        }
                    }
                    .buttonStyle(.springy)
                    .disabled(revealed)
                    .scaleEffect(chosen ? 1.05 : 1)
                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: revealed)
                }
            }
            .padding(.horizontal, 12)
            Spacer()
            if revealed {
                Button(action: next) {
                    Text(step + 1 == ladder.steps.count ? "See my total" : "Next step")
                        .font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Color(hex: 0x3a6fd8), in: RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
            }
        }
    }

    private var finished: some View {
        VStack(spacing: 14) {
            Spacer()
            Text(money(total)).font(.system(size: 54, weight: .heavy, design: .rounded))
            Text("Your trade-up total").foregroundStyle(Theme.soft)
            if let card = ladder.finalCard(picks) {
                RemoteImage(urls: card.pull?.largeImages ?? (card.imageURL.map { [$0] } ?? []))
                    .aspectRatio(63.0 / 88.0, contentMode: .fit).frame(height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text("Win and you keep \(card.name)").font(.system(size: 13)).foregroundStyle(Theme.soft)
            }
            if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Color(hex: 0xff6b6b)) }
            Spacer()
            Button { dismiss() } label: {
                Text(sending ? "Saving…" : "Done").font(.system(size: 16, weight: .bold))
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Theme.green, in: RoundedRectangle(cornerRadius: 12))
            }
            .disabled(sending)
            .padding(.horizontal, 16).padding(.bottom, 20)
        }
    }

    private func pick(_ i: Int) {
        guard !revealed else { return }
        picks.append(i)
        let options = ladder.steps[step]
        let best = options.indices.max { options[$0].price < options[$1].price }
        SFX.play(i == best ? .ding : .thud)
        withAnimation { revealed = true }
    }

    private func next() {
        if step + 1 >= ladder.steps.count {
            withAnimation { done = true }
            sending = true
            Task {
                do { try await online.submitLadder(ladder, picks: picks, store: store) } catch { self.error = error.localizedDescription }
                sending = false
            }
        } else {
            step += 1
            revealed = false
        }
    }

    private func autoPlay() {
        for k in 0..<ladder.steps.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 3 + 1.5) { pick(Int.random(in: 0..<3)) }
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 3 + 2.8) { next() }
        }
    }
}

/// End of a battle rip: your total, then lock it in
struct BattleRipSummary: View {
    let packs: [OpenedPack]
    let onView: (OwnedCard) -> Void
    let onDone: () -> Void

    private var cards: [OwnedCard] { packs.flatMap { $0.cards }.sorted { $0.price > $1.price } }
    private var total: Double { cards.reduce(0) { $0 + $1.price } }

    var body: some View {
        VStack(spacing: 14) {
            Text("BATTLE PULL").font(.system(size: 12, weight: .heavy)).tracking(1).foregroundStyle(Theme.soft)
                .padding(.top, 20)
            Text(money(total)).font(.system(size: 50, weight: .heavy, design: .rounded))
            Text("\(cards.count) cards from \(packs.count) pack\(packs.count == 1 ? "" : "s")")
                .font(.system(size: 13)).foregroundStyle(Theme.soft)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 10) {
                    ForEach(cards) { c in
                        Button { onView(c) } label: {
                            VStack(spacing: 3) {
                                RemoteImage(urls: c.smallImages)
                                    .aspectRatio(63.0 / 88.0, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                Text(money(c.price)).font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.value)
                            }
                        }
                        .buttonStyle(.springy)
                    }
                }
                .padding(.horizontal, 16)
            }
            Text("The winner takes every card from both sides.").font(.system(size: 12)).foregroundStyle(Theme.soft)
            Button(action: onDone) {
                Text("Lock it in").font(.system(size: 17, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(Color(hex: 0xd6542b), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
        }
    }
}
