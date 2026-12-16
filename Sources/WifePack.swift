import SwiftUI

// The Wife Pack: free, pink, and full of every Gardevoir, Sylveon, Tinkatink and Tinkaton card.
// Every card in the list is equally likely, at any price, and some come out graded.

@MainActor
final class WifeCards: ObservableObject {
    static let shared = WifeCards()
    static let pokemon = ["Gardevoir", "Sylveon", "Tinkatink", "Tinkaton"]
    /// How often a pull comes out as a graded slab
    static let gradedChance: Double = 0.15
    /// Of those slabs: PSA 10, 9 and 8
    static let gradeOdds: [(Int, Double)] = [(10, 0.20), (9, 0.45), (8, 0.35)]

    @Published private(set) var cards: [PoolCard] = []
    private let url = URL(string: "https://raw.githubusercontent.com/HollywoodDRMS/slab-roller/pool/wife.json")
    private var file: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("wife.json")
    }

    init() {
        if let data = try? Data(contentsOf: file) { cards = WifeCards.parse(data) }
    }

    @discardableResult
    func refresh() async -> Bool {
        guard let url else { return false }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let result = try? await URLSession.shared.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200 else { return false }
        let list = WifeCards.parse(result.0)
        guard !list.isEmpty else { return false }
        cards = list
        try? result.0.write(to: file, options: .atomic)
        return true
    }

    static func parse(_ data: Data) -> [PoolCard] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["cards"] as? [[Any]] else { return [] }
        var list: [PoolCard] = []
        for row in rows where row.count >= 5 {
            guard let id = row[0] as? String, let name = row[1] as? String, let set = row[2] as? String,
                  isHers(name) else { continue }
            let year = (row[3] as? NSNumber)?.intValue ?? 0
            let price = max((row[4] as? NSNumber)?.doubleValue ?? 0.05, 0.05)
            list.append(PoolCard(id: id, imageID: id, name: name, set: set, year: year, price: price, grade: nil,
                                 imageURL: row.count > 5 ? row[5] as? String : nil,
                                 element: row.count > 6 ? row[6] as? String : nil,
                                 rarity: row.count > 7 ? row[7] as? String : nil))
        }
        return list
    }

    static func isHers(_ name: String) -> Bool {
        // the card's own name only, not a note like "(#20 - Sylveon Half Deck)"
        let n = name.replacingOccurrences(of: "\\(.*?\\)", with: "", options: .regularExpression).lowercased()
        return pokemon.contains { n.contains($0.lowercased()) }
    }

    /// The full list, or (before it has downloaded) her cards from the main price list
    func list(_ pool: PoolStore) -> [PoolCard] {
        cards.isEmpty ? pool.cards.filter { $0.grade == nil && WifeCards.isHers($0.name) } : cards
    }

    func draw(pool: PoolStore) -> PoolCard? {
        guard let raw = list(pool).randomElement() else { return nil }
        guard Double.random(in: 0..<1) < WifeCards.gradedChance else { return raw }
        let grade: Int = pickWeighted(WifeCards.gradeOdds) { $0.1 }.0
        return PoolCard(id: raw.id + "-psa\(grade)", imageID: raw.imageID, name: raw.name, set: raw.set, year: raw.year,
                        price: SlabPricer.value(raw: raw.price, grade: grade, year: raw.year), grade: grade,
                        imageURL: raw.imageURL, element: raw.element, rarity: raw.rarity)
    }

    func cheapest(_ pool: PoolStore) -> Double { list(pool).map { $0.price }.min() ?? 0.05 }

    /// The best possible pull: her priciest card as a PSA 10
    func best(_ pool: PoolStore) -> Double {
        list(pool).map { SlabPricer.value(raw: $0.price, grade: 10, year: $0.year) }.max() ?? 0
    }

    func count(of name: String, _ pool: PoolStore) -> Int {
        list(pool).filter { $0.name.lowercased().contains(name.lowercased()) }.count
    }
}

/// "What's inside" for the Wife Pack
struct WifeOdds: View {
    @EnvironmentObject var pool: PoolStore
    @ObservedObject private var wife = WifeCards.shared

    var body: some View {
        let list = wife.list(pool)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "heart.fill").foregroundStyle(Color(hex: 0xff6fb5))
                Text("Every card of her favorites").font(.system(size: 17, weight: .bold))
            }
            Text("Every \(WifeCards.pokemon.joined(separator: ", ")) card we have a picture of: \(list.count) cards. Each one is equally likely, from the cheapest common to the priciest chase card.")
                .font(.system(size: 13)).foregroundStyle(Theme.soft)
            ForEach(WifeCards.pokemon, id: \.self) { name in
                HStack {
                    Text(name).font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text("\(wife.count(of: name, pool)) cards").font(.system(size: 13)).foregroundStyle(Theme.soft)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel))
            }
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled").foregroundStyle(Theme.gold)
                Text("Graded slab chance").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("\(Int(WifeCards.gradedChance * 100))%").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.value)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel))
            Text("Slabs come out as PSA 10 (20%), 9 (45%) or 8 (35%). Free to open, no limit. Wife Pack pulls don't count on the leaderboard.")
                .font(.system(size: 12)).foregroundStyle(Theme.soft)
        }
    }
}
