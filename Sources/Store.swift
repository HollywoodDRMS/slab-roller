import SwiftUI

/// Picks one item at random, where items with a bigger weight come up more often
func pickWeighted<T>(_ items: [T], weight: (T) -> Double) -> T {
    let total = items.reduce(0) { $0 + weight($1) }
    var r = Double.random(in: 0..<total)
    for item in items {
        r -= weight(item)
        if r < 0 { return item }
    }
    return items[items.count - 1]
}

/// Holds the collection and stats, and saves them on the phone
@MainActor
final class Store: ObservableObject {
    @Published var slabs: [Slab] = [] { didSet { save() } }
    @Published var rolls: Int = 0 { didSet { save() } }
    @Published var perRoll: Double = 5 { didSet { save() } }

    private var loading = true
    private let key = "slab-roller-v1"

    private struct Saved: Codable {
        var slabs: [Slab]
        var rolls: Int
        var perRoll: Double
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            slabs = saved.slabs
            rolls = saved.rolls
            perRoll = saved.perRoll
        }
        loading = false
    }

    private func save() {
        guard !loading else { return }
        let saved = Saved(slabs: slabs, rolls: rolls, perRoll: perRoll)
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// Rolls a random card and grade, adds it to the collection and returns it
    func roll() -> Slab {
        let tier = pickWeighted(Tier.allCases) { $0.weight }
        let pool = Catalog.cards.filter { $0.tier == tier }
        let card = pool.randomElement() ?? Catalog.cards[0]
        let grade = pickWeighted(grades) { $0.weight }
        let slab = Slab(
            id: UUID(),
            cardID: card.id,
            grade: grade.value,
            price: card.price(grade: grade.value),
            cert: String(Int.random(in: 10_000_000...99_999_999)),
            date: Date()
        )
        rolls += 1
        slabs.insert(slab, at: 0)
        if slabs.count > 1000 { slabs.removeLast(slabs.count - 1000) }
        return slab
    }

    var kept: Double { Double(rolls) * perRoll }
    var totalValue: Double { slabs.reduce(0) { $0 + $1.price } }
    var grails: Int { slabs.filter { $0.card?.tier == .grail }.count }

    func clear() {
        slabs = []
        rolls = 0
    }
}
