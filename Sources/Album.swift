import SwiftUI

// Set binders and the Pokédex: every card you have ever pulled (from packs, Tycoon, gifts or trades)
// is noted here, even if you sell it later. A binder fills in as you collect a set's cards,
// and the Pokédex fills in as you find each Pokémon.

struct AlbumCard: Codable, Hashable {
    let name: String
    let set: String
    /// "pack" for slab packs, otherwise the Tycoon game (pokemon, pokemon-jp, onepiece)
    let game: String
    let imageID: String
    let image: String?
    var number: String = ""
    let date: Date

    var smallImages: [URL] {
        game == "pack" ? cardImages(imageID: imageID, imageURL: image, large: false)
            : tycoonImages(image: image ?? "", number: number, name: name, onePiece: game == "onepiece", large: false)
    }
    var largeImages: [URL] {
        game == "pack" ? cardImages(imageID: imageID, imageURL: image, large: true)
            : tycoonImages(image: image ?? "", number: number, name: name, onePiece: game == "onepiece", large: true)
    }
}

@MainActor
final class Album: ObservableObject {
    static let shared = Album()

    /// Card key (TCGplayer product id, or grail id) -> the first copy you got
    @Published private(set) var cards: [String: AlbumCard] = [:]
    /// Set name -> how many of its cards you have
    @Published private(set) var perSet: [String: Int] = [:]
    /// Set name -> the newest card you got from it (shown on the binder's cover)
    @Published private(set) var coverPerSet: [String: AlbumCard] = [:]
    /// Set name -> rewards already claimed (0 to 4: 25%, 50%, 75%, 100%)
    @Published private(set) var claimed: [String: Int] = [:]

    static let milestones: [Double] = [0.25, 0.5, 0.75, 1.0]
    static let rewards: [Double] = [25, 50, 100, 500]

    private struct Saved: Codable {
        var cards: [String: AlbumCard]
        var claimed: [String: Int]
    }

    private var file: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("album.json")
    }
    private var saveWork: DispatchWorkItem?

    init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            cards = saved.cards
            claimed = saved.claimed
        }
        recount()
    }

    private func recount() {
        var counts: [String: Int] = [:]
        var covers: [String: AlbumCard] = [:]
        for c in cards.values {
            counts[c.set, default: 0] += 1
            if let old = covers[c.set], old.date >= c.date { continue }
            covers[c.set] = c
        }
        perSet = counts
        coverPerSet = covers
    }

    private func saveSoon() {
        saveWork?.cancel()
        let snapshot = Saved(cards: cards, claimed: claimed)
        let target = file
        let work = DispatchWorkItem {
            if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: target, options: .atomic) }
        }
        saveWork = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1, execute: work)
    }

    // MARK: Noting cards

    func add(pulls: [PackPull]) {
        var changed = false
        for p in pulls {
            let key: String = Facts.key(p.cardID)
            guard cards[key] == nil else { continue }
            cards[key] = AlbumCard(name: p.name, set: p.set, game: "pack", imageID: p.imageID, image: p.imageURL,
                                   number: p.number, date: p.date)
            changed = true
        }
        if changed { recount(); saveSoon() }
    }

    func add(owned: [OwnedCard]) {
        var changed = false
        for c in owned {
            let key = String(c.cardID)
            guard cards[key] == nil else { continue }
            cards[key] = AlbumCard(name: c.name, set: c.setName, game: c.game, imageID: key, image: c.image,
                                   number: c.number, date: c.date)
            changed = true
        }
        if changed { recount(); saveSoon() }
    }

    func has(_ key: String) -> Bool { cards[key] != nil }

    func count(in set: String) -> Int { perSet[set] ?? 0 }

    // MARK: Binder rewards

    /// How many milestones this set has reached (0 to 4)
    func reached(_ set: String, total: Int) -> Int {
        guard total > 0 else { return 0 }
        let share: Double = Double(count(in: set)) / Double(total)
        return Album.milestones.filter { share >= $0 - 0.000001 }.count
    }

    /// Play money waiting to be claimed for this set
    func unclaimed(_ set: String, total: Int) -> Double {
        let done: Int = claimed[set] ?? 0
        let now: Int = reached(set, total: total)
        guard now > done else { return 0 }
        return Album.rewards[done..<now].reduce(0, +)
    }

    func claim(_ set: String, total: Int, store: Store) -> Double {
        let amount: Double = unclaimed(set, total: total)
        guard amount > 0 else { return 0 }
        claimed[set] = reached(set, total: total)
        store.balance += amount
        saveSoon()
        return amount
    }

    // MARK: Pokédex

    /// Pokédex number -> the first card you got with that Pokémon on it
    func caught(facts: Facts) -> [Int: AlbumCard] {
        var out: [Int: AlbumCard] = [:]
        for (key, card) in cards {
            guard let n = facts.dex(key) else { continue }
            if let have = out[n], have.date <= card.date { continue }
            out[n] = card
        }
        return out
    }

    /// Used by the admin panel and the screenshot step
    func wipe() {
        cards = [:]
        claimed = [:]
        recount()
        saveSoon()
    }

    /// Screenshot step only ("-demoAlbum 1"): fills a set's binder most of the way and adds cards to the Pokédex
    func demoFill(data: TycoonData, pool: PoolStore, force: Bool = false) async {
        guard force || cards.count < 50 else { return }
        if data.sets.isEmpty { await data.refresh() }
        if let info = data.sets.first(where: { $0.game == "pokemon" && $0.name.contains("151") })
            ?? data.sets.first(where: { $0.game == "pokemon" }),
           let set = await data.load(info) {
            let list = set.cards.shuffled().prefix(Int(Double(set.cards.count) * 0.62))
            for (i, c) in list.enumerated() {
                cards[String(c.id)] = AlbumCard(name: c.name, set: info.name, game: info.game, imageID: String(c.id),
                                                image: c.image, number: c.number,
                                                date: Date().addingTimeInterval(-Double(i) * 3000))
            }
        }
        for card in pool.cards.shuffled().prefix(300) where card.id.hasPrefix("tcg-") {
            cards[Facts.key(card.id)] = AlbumCard(name: card.name, set: card.set, game: "pack", imageID: card.imageID,
                                                  image: card.imageURL, number: card.number,
                                                  date: Date().addingTimeInterval(-Double.random(in: 0...900_000)))
        }
        recount()
        if force { saveSoon() }
    }
}
