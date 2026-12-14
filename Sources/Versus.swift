import SwiftUI

// Playing against a friend: pack battles, the weekly race and trade-up ladders.
// Both phones talk through the same Supabase tables as trades. Everything is play money.

// MARK: - Weekly race

enum Race {
    /// "2026-W50": the week a date falls in, weeks starting Monday
    static func week(_ date: Date = Date()) -> String {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let c = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(format: "%04d-W%02d", c.yearForWeekOfYear ?? 0, c.weekOfYear ?? 0)
    }

    static func lastWeek() -> String { week(Date().addingTimeInterval(-7 * 86400)) }

    /// When this week's race ends (next Monday, midnight Eastern)
    static func ends() -> Date {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let start = cal.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        return start.addingTimeInterval(7 * 86400)
    }

    /// This week's growth for a player (0 if they haven't opened the app this week)
    static func gain(_ p: Player) -> Double { p.race_week == week() ? (p.race_gain ?? 0) : 0 }

    /// Last week's final growth, wherever it's stored
    static func lastGain(_ p: Player) -> Double? {
        let prev = lastWeek()
        if p.race_week == prev { return p.race_gain ?? 0 }
        if p.last_week == prev { return p.last_gain ?? 0 }
        return nil
    }

    static let prize: Double = 100
}

// MARK: - Pack battles

struct Battle: Codable, Identifiable, Hashable {
    let id: UUID
    let from_id: UUID
    let to_id: UUID
    let set_id: String
    let set_name: String
    let pack_price: Double
    let pack_image: String
    let count: Int
    var status: String          // open, done, declined, cancelled
    var from_cards: [TradeItem]
    var from_value: Double
    var to_cards: [TradeItem]
    var to_value: Double
    var winner: UUID?
    var settled: Bool

    var cost: Double { pack_price * Double(count) }
}

// MARK: - Trade-up ladders

struct Ladder: Codable, Identifiable, Hashable {
    let id: UUID
    let from_id: UUID
    let to_id: UUID
    let starter: TradeItem
    let steps: [[TradeItem]]
    var status: String          // open, done, declined, cancelled
    var from_picks: [Int]?
    var from_score: Double
    var to_picks: [Int]?
    var to_score: Double
    var winner: UUID?
    var settled: Bool

    static let length = 5

    func score(_ picks: [Int]) -> Double {
        zip(steps, picks).reduce(0) { $0 + ($1.1 < $1.0.count ? $1.0[$1.1].price : 0) }
    }

    func finalCard(_ picks: [Int]) -> TradeItem? {
        guard let step = steps.last, let pick = picks.last, pick < step.count else { return nil }
        return step[pick]
    }

    /// Builds a new ladder from today's cards: a cheap starter, then 5 steps of 3 cards each.
    /// Each step has one low, one middle and one high card (shuffled), all near the same price range,
    /// so you need to know your cards to pick the best one.
    @MainActor static func make(pool: PoolStore) -> (TradeItem, [[TradeItem]])? {
        func card(_ low: Double, _ high: Double, avoid: Set<String>) -> PoolCard? {
            for _ in 0..<20 {
                if let c = pool.cards(from: low, to: high).randomElement(),
                   c.grade == nil, c.imageURL != nil, !avoid.contains(c.id),
                   !c.set.localizedCaseInsensitiveContains("championship"),
                   !c.name.contains("[Staff]"), !c.name.localizedCaseInsensitiveContains("prerelease") { return c }
            }
            return nil
        }
        var used = Set<String>()
        guard let start = card(0.5, 1.5, avoid: used) else { return nil }
        used.insert(start.id)
        var steps: [[TradeItem]] = []
        for k in 1...length {
            let center: Double = pow(3, Double(k))
            var options: [TradeItem] = []
            for band in [(0.35, 0.75), (0.85, 1.4), (1.6, 3.0)] {
                guard let c = card(center * band.0, center * band.1, avoid: used) else { return nil }
                used.insert(c.id)
                options.append(TradeItem(pull: PackPull(card: c, tier: "Trade-up")))
            }
            steps.append(options.shuffled())
        }
        return (TradeItem(pull: PackPull(card: start, tier: "Trade-up")), steps)
    }
}

// MARK: - Talking to the server

extension Online {
    var myID: UUID? { me?.id }

    func loadVersus() async {
        guard enabled, me != nil else { return }
        do {
            let b = try await request("/rest/v1/battles?select=*&order=created_at.desc&limit=40")
            battles = try decode([Battle].self, b).filter { $0.from_id == me?.id || $0.to_id == me?.id }
            let l = try await request("/rest/v1/ladders?select=*&order=created_at.desc&limit=40")
            ladders = try decode([Ladder].self, l).filter { $0.from_id == me?.id || $0.to_id == me?.id }
        } catch {
            message = error.localizedDescription
        }
    }

    // Battles

    /// You already ripped your packs; this sends the challenge with your cards held in it
    func startBattle(against friend: Player, info: TycoonSetInfo, pack: TycoonProduct, count: Int,
                     cards: [OwnedCard]) async throws {
        guard let me else { throw OnlineError.off }
        struct New: Codable {
            let from_id: UUID; let to_id: UUID; let set_id: String; let set_name: String
            let pack_price: Double; let pack_image: String; let count: Int
            let from_cards: [TradeItem]; let from_value: Double
        }
        let value: Double = (cards.reduce(0) { $0 + $1.price } * 100).rounded() / 100
        let row = New(from_id: me.id, to_id: friend.id, set_id: info.id, set_name: info.name,
                      pack_price: pack.price, pack_image: pack.image, count: count,
                      from_cards: cards.map { TradeItem(card: $0) }, from_value: value)
        _ = try await request("/rest/v1/battles", method: "POST", body: try JSONEncoder().encode(row), prefer: "return=minimal")
        await loadVersus()
    }

    /// The friend ripped their packs: decide the winner. If you win, every card is yours now.
    func finishBattle(_ battle: Battle, cards: [OwnedCard], tycoon: TycoonStore) async throws -> UUID? {
        guard let me else { throw OnlineError.off }
        let value: Double = (cards.reduce(0) { $0 + $1.price } * 100).rounded() / 100
        let winner: UUID? = value > battle.from_value ? me.id : (value < battle.from_value ? battle.from_id : nil)
        let mine: [TradeItem] = cards.map { TradeItem(card: $0) }
        let cardsJSON: Any = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(mine))
        var body: [String: Any] = ["status": "done", "to_value": value, "to_cards": cardsJSON]
        body["winner"] = winner?.uuidString ?? NSNull()
        _ = try await request("/rest/v1/battles?id=eq.\(battle.id.uuidString)&status=eq.open", method: "PATCH",
                              body: try JSONSerialization.data(withJSONObject: body), prefer: "return=minimal")
        if winner == me.id {
            for item in battle.from_cards + mine { Online.add(item, store: nil, tycoon: tycoon) }
            Versus.count("battleWins")
        } else if winner == nil {
            for item in mine { Online.add(item, store: nil, tycoon: tycoon) }
        }
        await loadVersus()
        return winner
    }

    func declineBattle(_ battle: Battle) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["status": battle.from_id == me?.id ? "cancelled" : "declined"])
        _ = try await request("/rest/v1/battles?id=eq.\(battle.id.uuidString)&status=eq.open", method: "PATCH",
                              body: body, prefer: "return=minimal")
        await loadVersus()
    }

    /// On the challenger's phone: collect the winnings (or get your cards back)
    func settleBattles(tycoon: TycoonStore) async {
        guard let me else { return }
        await loadVersus()
        for b in battles where b.from_id == me.id && !b.settled && b.status != "open" {
            do {
                let body = try JSONSerialization.data(withJSONObject: ["settled": true])
                _ = try await request("/rest/v1/battles?id=eq.\(b.id.uuidString)&settled=eq.false", method: "PATCH",
                                      body: body, prefer: "return=minimal")
                var incoming: [TradeItem] = []
                if b.status != "done" || b.winner == nil { incoming = b.from_cards }
                else if b.winner == me.id { incoming = b.from_cards + b.to_cards; Versus.count("battleWins") }
                for item in incoming { Online.add(item, store: nil, tycoon: tycoon) }
            } catch {
                message = error.localizedDescription
            }
        }
        await loadVersus()
    }

    // Ladders

    func startLadder(against friend: Player, starter: TradeItem, steps: [[TradeItem]]) async throws {
        guard let me else { throw OnlineError.off }
        struct New: Codable { let from_id: UUID; let to_id: UUID; let starter: TradeItem; let steps: [[TradeItem]] }
        let row = New(from_id: me.id, to_id: friend.id, starter: starter, steps: steps)
        _ = try await request("/rest/v1/ladders", method: "POST", body: try JSONEncoder().encode(row), prefer: "return=minimal")
        await loadVersus()
    }

    /// Saves your picks. The second player to finish decides the winner (and claims their prize).
    func submitLadder(_ ladder: Ladder, picks: [Int], store: Store) async throws {
        guard let me else { throw OnlineError.off }
        let score: Double = (ladder.score(picks) * 100).rounded() / 100
        let iAmFrom = ladder.from_id == me.id
        // Get the newest copy, so we know whether the other player has finished
        let fresh = try await request("/rest/v1/ladders?id=eq.\(ladder.id.uuidString)&select=*")
        guard let now = try decode([Ladder].self, fresh).first else { throw OnlineError.missing }
        let theirPicks: [Int]? = iAmFrom ? now.to_picks : now.from_picks
        let theirScore: Double = iAmFrom ? now.to_score : now.from_score
        let picksKey: String = iAmFrom ? "from_picks" : "to_picks"
        let scoreKey: String = iAmFrom ? "from_score" : "to_score"
        var body: [String: Any] = [picksKey: picks, scoreKey: score]
        if theirPicks != nil {
            let other: UUID = iAmFrom ? ladder.to_id : ladder.from_id
            let winner: UUID? = score > theirScore ? me.id : (score < theirScore ? other : nil)
            body["status"] = "done"
            body["winner"] = winner?.uuidString ?? NSNull()
            body["settled"] = true
            if winner == me.id, let prize = ladder.finalCard(picks) {
                UserDefaults.standard.set(true, forKey: "ladder-claimed-\(ladder.id.uuidString)")
                Online.add(prize, store: store, tycoon: nil)
                Versus.count("ladderWins")
            }
        }
        _ = try await request("/rest/v1/ladders?id=eq.\(ladder.id.uuidString)", method: "PATCH",
                              body: try JSONSerialization.data(withJSONObject: body), prefer: "return=minimal")
        await loadVersus()
    }

    func declineLadder(_ ladder: Ladder) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["status": ladder.from_id == me?.id ? "cancelled" : "declined"])
        _ = try await request("/rest/v1/ladders?id=eq.\(ladder.id.uuidString)&status=eq.open", method: "PATCH",
                              body: body, prefer: "return=minimal")
        await loadVersus()
    }

    /// If you finished first and won, your prize arrives here once the other player finishes
    func settleLadders(store: Store) async {
        guard let me else { return }
        for l in ladders where l.status == "done" && l.winner == me.id {
            let key = "ladder-claimed-\(l.id.uuidString)"
            guard !UserDefaults.standard.bool(forKey: key) else { continue }
            UserDefaults.standard.set(true, forKey: key)
            let picks: [Int]? = l.from_id == me.id ? l.from_picks : l.to_picks
            if let picks, let prize = l.finalCard(picks),
               !store.pulls.contains(where: { $0.id == prize.id }) {
                Online.add(prize, store: store, tycoon: nil)
                Versus.count("ladderWins")
            }
        }
    }

    // Weekly race prize: the winner's phone pays itself once
    func claimRace(friends: [Player], tycoon: TycoonStore) -> Double? {
        guard let me else { return nil }
        let prev = Race.lastWeek()
        let key = "race-claimed-\(prev)"
        guard !UserDefaults.standard.bool(forKey: key), let mine = Race.lastGain(me), mine > 0 else { return nil }
        let others: [Double] = friends.compactMap { Race.lastGain($0) }
        guard !others.isEmpty, others.allSatisfy({ mine > $0 }) else { return nil }
        UserDefaults.standard.set(true, forKey: key)
        tycoon.balance += Race.prize
        Versus.count("raceWins")
        return Race.prize
    }
}

enum Versus {
    static func count(_ key: String) {
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: key) + 1, forKey: key)
    }
}
