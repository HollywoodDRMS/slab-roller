import SwiftUI

// MARK: - Card pool (thousands of cards with live TCGplayer prices)

struct PoolCard: Identifiable, Hashable {
    let id: String        // unique id in the pool
    let imageID: String   // Pokémon TCG API id, used for the picture
    let name: String
    let set: String
    let year: Int
    let price: Double
    let grade: Int?       // only for the PriceCharting slab entries
    var imageURL: String? = nil   // TCGplayer picture, when the card came from the TCGplayer list
    var element: String? = nil    // card type (Water, Fire...), used for the forge reveal effect
    var rarity: String? = nil     // TCGplayer rarity, used for the holo foil

    var number: String { imageURL == nil ? String(imageID.split(separator: "-").last ?? "") : "" }
    var smallImages: [URL] { cardImages(imageID: imageID, imageURL: imageURL, large: false) }
    var largeImages: [URL] { cardImages(imageID: imageID, imageURL: imageURL, large: true) }
}

/// Backup TCGplayer pictures for our 28 classic cards (filled from pool.json)
enum CatalogImages {
    static var backup: [String: String] = [:]
}

/// Every picture link to try for a card, best first.
/// TCGplayer pictures come as ..._200w.jpg; the big one is ..._in_1000x1000.jpg.
/// Our 28 classic cards use the Pokémon TCG image site first, then a TCGplayer backup.
func cardImages(imageID: String, imageURL: String?, large: Bool) -> [URL] {
    func tcg(_ base: String) -> [URL] {
        let big = URL(string: base.replacingOccurrences(of: "_200w", with: "_in_1000x1000"))
        let small = URL(string: base)
        return (large ? [big, small] : [small, big]).compactMap { $0 }
    }
    if let imageURL, imageURL.hasPrefix("bundle:") { return bundledImage(imageURL).map { [$0] } ?? [] }
    // grails with a real picture still keep our own art as a backup
    if imageID.hasPrefix("grail-") || imageID.hasPrefix("high-"), let imageURL, !imageURL.isEmpty {
        return tcg(imageURL) + (bundledImage("bundle:" + imageID).map { [$0] } ?? [])
    }
    if let imageURL, !imageURL.isEmpty { return tcg(imageURL) }
    let number = String(imageID.split(separator: "-").last ?? "")
    let setID = imageID.split(separator: "-").dropLast().joined(separator: "-")
    let hires = URL(string: "https://images.pokemontcg.io/\(setID)/\(number)_hires.png")
    let small = URL(string: "https://images.pokemontcg.io/\(setID)/\(number).png")
    var list = (large ? [hires, small] : [small, hires]).compactMap { $0 }
    if let backup = CatalogImages.backup[imageID] { list += tcg(backup) }
    return list
}

/// "bundle:grail-illustrator-10" -> the picture of that name inside the app
func bundledImage(_ text: String) -> URL? {
    guard text.hasPrefix("bundle:") else { return nil }
    let name = String(text.dropFirst(7))
    return Bundle.main.url(forResource: name, withExtension: "jpg") ?? Bundle.main.url(forResource: name, withExtension: "png")
}

/// A picture link that may point inside the app
func pictureURL(_ text: String) -> URL? { bundledImage(text) ?? URL(string: text) }

/// Loads the card list: newest download from GitHub, else the copy saved on the phone, else the one inside the app
@MainActor
final class PoolStore: ObservableObject {
    @Published private(set) var cards: [PoolCard] = []   // sorted cheapest first
    @Published private(set) var updated: String = ""

    private let remote = URL(string: "https://raw.githubusercontent.com/HollywoodDRMS/slab-roller/pool/pool.json")
    private var cacheFile: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("pool.json")
    }

    /// The app's card list, for code that isn't on a screen
    static weak var shared: PoolStore?

    init() {
        defer { PoolStore.shared = self }
        if let data = try? Data(contentsOf: cacheFile), load(data) { return }
        if let url = Bundle.main.url(forResource: "pool", withExtension: "json"),
           let data = try? Data(contentsOf: url) {
            _ = load(data)
        }
    }

    @discardableResult
    func refresh() async -> Bool {
        guard let remote else { return false }
        var request = URLRequest(url: remote)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            ErrorLog.add("Prices", "Couldn't download today's card prices")
            return false
        }
        guard load(data) else { return false }
        do {
            try? data.write(to: cacheFile)
            // wishlist price alerts: compare today's prices with last time
            var prices: [String: Double] = [:]
            let wanted = Set(Wishlist.shared.items.map(\.id))
            for c in cards where wanted.contains(c.id) { prices[c.id] = c.price }
            PriceAlerts.shared.check(prices)
        }
        return true
    }

    /// Reads pool.json. Returns false if it's broken or too small to use.
    @discardableResult
    private func load(_ data: Data) -> Bool {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["cards"] as? [[Any]], rows.count > 500 else { return false }
        var list: [PoolCard] = []
        list.reserveCapacity(rows.count + 120)
        for row in rows where row.count >= 5 {
            guard let id = row[0] as? String, let name = row[1] as? String,
                  let set = row[2] as? String else { continue }
            let year = (row[3] as? NSNumber)?.intValue ?? 0
            let price = (row[4] as? NSNumber)?.doubleValue ?? 0
            guard price > 0 else { continue }
            let image = row.count > 5 ? row[5] as? String : nil
            let element = row.count > 6 ? row[6] as? String : nil
            let rarity = row.count > 7 ? row[7] as? String : nil
            // grails come graded (their value is a slab's last sale)
            let grade = row.count > 8 ? (row[8] as? NSNumber)?.intValue : nil
            list.append(PoolCard(id: id, imageID: id, name: name, set: set, year: year, price: price,
                                 grade: grade, imageURL: image, element: element, rarity: rarity))
        }
        // Add our 28 PriceCharting slabs at grades 7–10, so big packs have big hits
        for card in Catalog.cards {
            for grade in 7...10 {
                list.append(PoolCard(id: "pc-\(card.id)-\(grade)", imageID: card.id,
                                     name: card.name, set: card.set, year: card.year,
                                     price: card.price(grade: grade), grade: grade,
                                     element: card.type.rawValue))
            }
        }
        if let backup = json["catalogImages"] as? [String: String] {
            CatalogImages.backup = backup
        }
        list.sort { $0.price < $1.price }
        cards = list
        updated = json["updated"] as? String ?? ""
        return true
    }

    /// First index whose price is >= value
    private func lowerBound(_ value: Double) -> Int {
        var lo = 0, hi = cards.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if cards[mid].price < value { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    func cards(from low: Double, to high: Double) -> ArraySlice<PoolCard> {
        guard !cards.isEmpty else { return [] }
        let a = lowerBound(low), b = lowerBound(high)
        return a < b ? cards[a..<b] : []
    }

    /// A random card priced inside the band, or nil if there is none.
    /// slabChance says how often a graded slab is picked when the band has one (0 = never, 1 = always).
    /// Without it, the 100-odd slabs would be lost among 27,000 raw cards and almost never come up.
    func pick(from low: Double, to high: Double, slabChance: Double) -> PoolCard? {
        let band = cards(from: low, to: high)
        if band.isEmpty { return nil }
        let graded: [PoolCard] = band.filter { $0.grade != nil }
        if graded.isEmpty { return band.randomElement() }
        if Double.random(in: 0..<1) < slabChance { return graded.randomElement() }
        let raw: [PoolCard] = band.filter { $0.grade == nil }
        return raw.randomElement() ?? graded.randomElement()
    }

    /// A random card priced inside the band, or the closest card if the band is empty
    func randomCard(from low: Double, to high: Double, slabChance: Double = 0) -> PoolCard? {
        if let card = pick(from: low, to: high, slabChance: slabChance) { return card }
        guard !cards.isEmpty else { return nil }
        let i = min(lowerBound(low), cards.count - 1)
        return cards[i]
    }

    /// Splits a pack's odds into: bands that can only give a slab ("forced"),
    /// and bands that have both slabs and raw cards ("mixed"), each as a share (0 to 1)
    func slabSplit(for tier: PackTier) -> (forced: Double, mixed: Double) {
        let total: Double = tier.bands.reduce(0) { $0 + $1.percent }
        guard total > 0 else { return (0, 0) }
        var forced: Double = 0
        var mixed: Double = 0
        for band in tier.bands {
            let list = cards(from: band.low, to: band.high)
            if list.isEmpty {
                // an empty band falls back to the nearest card; count it if that one is a slab
                if let near = randomCard(from: band.low, to: band.high), near.grade != nil { forced += band.percent }
                continue
            }
            let hasSlab: Bool = list.contains { $0.grade != nil }
            let hasRaw: Bool = list.contains { $0.grade == nil }
            if hasSlab && hasRaw {
                mixed += band.percent
            } else if hasSlab {
                forced += band.percent
            }
        }
        return (forced / total, mixed / total)
    }

    /// Inside a band that has both, how often to hand out a slab so the pack hits its slab odds
    func slabChance(for tier: PackTier) -> Double {
        let split = slabSplit(for: tier)
        guard split.mixed > 0 else { return 0 }
        let wanted: Double = Packs.slabTarget(price: tier.price) - split.forced
        return min(max(wanted / split.mixed, 0), 1)
    }

    /// The real chance that opening this pack gives a graded slab (0 to 1)
    func slabOdds(for tier: PackTier) -> Double {
        let split = slabSplit(for: tier)
        return split.forced + split.mixed * slabChance(for: tier)
    }

    /// The most valuable cards a tier can give
    func grails(for tier: PackTier, count: Int = 6) -> [PoolCard] {
        Array(cards(from: tier.minValue, to: tier.maxValue + 0.01).suffix(count).reversed())
    }
}

// MARK: - Pack tiers (odds from Rips by Triumph's "Normal" pack style)

struct Band {
    let low: Double
    let high: Double
    let percent: Double
}

struct PackTier: Identifiable {
    let id: String
    let name: String
    let price: Double
    let minValue: Double
    let maxValue: Double
    let bands: [Band]
    let colors: [Color]
    /// True when the video didn't show this tier's odds, so they're copied from the tiers around it
    let oddsEstimated: Bool
    /// The free Wife Pack: its cards come from WifeCards, not the value bands
    var wife = false
    /// A free pack from an event drop: costs nothing, same odds
    var free = false

    func rollBand() -> Band {
        // a luck boost event tilts the odds toward the higher bands
        let luck: Double = Luck.multiplier
        guard luck > 1.001, bands.count > 1 else { return pickWeighted(bands) { $0.percent } }
        let n = Double(bands.count - 1)
        return pickWeighted(Array(bands.enumerated())) { $0.element.percent * pow(luck, Double($0.offset) / n) }.element
    }
}

private func bands(_ list: [(Double, Double, Double)]) -> [Band] {
    list.map { Band(low: $0.0, high: $0.1, percent: $0.2) }
}

enum Packs {
    static let wifePack = PackTier(id: "wife", name: "Wife Pack", price: 0, minValue: 0.05, maxValue: 0,
                                   bands: bands([(0, 1_000_000, 100)]),
                                   colors: [Color(hex: 0xc2185b), Color(hex: 0xff8cc6)], oddsEstimated: false, wife: true)

    /// The cheapest pack that costs money
    static var cheapest: PackTier { tiers.first { !$0.wife } ?? tiers[0] }

    static let tiers: [PackTier] = [
        wifePack,
        PackTier(id: "starter", name: "Starter Pack", price: 1, minValue: 0.10, maxValue: 20,
                 bands: bands([(0.10, 1, 60), (1, 2, 29.6), (2, 3, 7.9), (3, 4, 1.9), (4, 20, 0.6)]),
                 colors: [Color(hex: 0x1b1b1d), Color(hex: 0xf26a1b)], oddsEstimated: false),
        PackTier(id: "select", name: "Select Pack", price: 2.5, minValue: 0.50, maxValue: 50,
                 bands: bands([(0.5, 1, 27.1), (1, 2.5, 22.9), (2.5, 3, 20), (3, 4, 19.4), (4, 5, 6.9), (5, 50, 3.7)]),
                 colors: [Color(hex: 0x111214), Color(hex: 0x3a3a3f)], oddsEstimated: false),
        PackTier(id: "basic", name: "Basic Pack", price: 5, minValue: 1, maxValue: 100,
                 bands: bands([(1, 2, 29.8), (2, 5, 20.2), (5, 6, 21.8), (6, 7, 11.5), (7, 11, 13.6), (11, 100, 3.1)]),
                 colors: [Color(hex: 0xf26a1b), Color(hex: 0xffa24a)], oddsEstimated: false),
        PackTier(id: "signature", name: "Signature Pack", price: 10, minValue: 3, maxValue: 200,
                 bands: bands([(3, 4, 29.8), (4, 10, 20.2), (10, 12, 21.8), (12, 14, 11.5), (14, 22, 13.6), (22, 200, 3.1)]),
                 colors: [Color(hex: 0x7a2e0e), Color(hex: 0xd2561c)], oddsEstimated: true),
        PackTier(id: "bronze", name: "Bronze Pack", price: 25, minValue: 8, maxValue: 500,
                 bands: bands([(8, 10, 29.8), (10, 25, 20.2), (25, 30, 21.8), (30, 35, 11.5), (35, 55, 13.6), (55, 500, 3.1)]),
                 colors: [Color(hex: 0x6b3417), Color(hex: 0xc9784a)], oddsEstimated: true),
        PackTier(id: "silver", name: "Silver Pack", price: 50, minValue: 15, maxValue: 1_000,
                 bands: bands([(15, 20, 21.3), (20, 50, 28.7), (50, 55, 14), (55, 65, 16.6), (65, 85, 14.7), (85, 1_000, 4.6)]),
                 colors: [Color(hex: 0x5c6670), Color(hex: 0xdfe5ea)], oddsEstimated: false),
        PackTier(id: "gold", name: "Gold Pack", price: 100, minValue: 30, maxValue: 2_000,
                 bands: bands([(30, 50, 34.3), (50, 100, 15.7), (100, 125, 30.2), (125, 150, 10.1), (150, 175, 4.6), (175, 2_000, 5)]),
                 colors: [Color(hex: 0x8a6510), Color(hex: 0xf3cf5a)], oddsEstimated: false),
        PackTier(id: "sapphire", name: "Sapphire Pack", price: 250, minValue: 75, maxValue: 5_000,
                 bands: bands([(75, 100, 21.9), (100, 250, 28.1), (250, 275, 14.8), (275, 325, 17), (325, 437.5, 13.5), (437.5, 5_000, 4.8)]),
                 colors: [Color(hex: 0x0f2f8a), Color(hex: 0x3f7cf0)], oddsEstimated: true),
        PackTier(id: "amethyst", name: "Amethyst Pack", price: 500, minValue: 150, maxValue: 10_000,
                 bands: bands([(150, 200, 22.5), (200, 500, 27.5), (500, 550, 12.7), (550, 700, 23.1), (700, 900, 10.2), (900, 10_000, 4.1)]),
                 colors: [Color(hex: 0x3d1475), Color(hex: 0x9b4ae6)], oddsEstimated: false),
        PackTier(id: "ruby", name: "Ruby Pack", price: 1_000, minValue: 300, maxValue: 20_000,
                 bands: bands([(300, 400, 21.9), (400, 1_000, 28.1), (1_000, 1_100, 14.8), (1_100, 1_300, 17), (1_300, 1_750, 13.5), (1_750, 20_000, 4.8)]),
                 colors: [Color(hex: 0x6e0a12), Color(hex: 0xe0303c)], oddsEstimated: false),
        PackTier(id: "diamond", name: "Diamond Pack", price: 2_500, minValue: 850, maxValue: 50_000,
                 bands: bands([(850, 1_000, 21.9), (1_000, 2_500, 28.1), (2_500, 2_750, 14.8), (2_750, 3_250, 17), (3_250, 4_375, 13.5), (4_375, 50_000, 4.8)]),
                 colors: [Color(hex: 0x6f8fa8), Color(hex: 0xe6f2fb)], oddsEstimated: true),
        PackTier(id: "master", name: "Master Pack", price: 5_000, minValue: 1_500, maxValue: 170_000,
                 bands: bands([(1_500, 2_000, 22.5), (2_000, 5_000, 27.5), (5_000, 5_750, 21.4), (5_750, 6_750, 10.8), (6_750, 8_750, 12.8), (8_750, 170_000, 4.9)]),
                 colors: [Color(hex: 0x3a1016), Color(hex: 0x9c3b45)], oddsEstimated: false),
        PackTier(id: "grandmaster", name: "Grandmaster Pack", price: 10_000, minValue: 3_000, maxValue: 198_512,
                 bands: bands([(3_000, 4_000, 22.9), (4_000, 10_000, 27.1), (10_000, 11_250, 16.5), (11_250, 13_000, 13.9), (13_000, 17_500, 15.1), (17_500, 198_512, 4.5)]),
                 colors: [Color(hex: 0x063b2a), Color(hex: 0x1fae7a)], oddsEstimated: false),
        // the grails: last-sale values of the most expensive cards ever sold (Pikachu Illustrator and friends)
        PackTier(id: "grail", name: "Grail Pack", price: 100_000, minValue: 20_000, maxValue: 16_500_000,
                 bands: bands([(20_000, 50_000, 44.45), (50_000, 100_000, 30), (100_000, 300_000, 20),
                               (300_000, 500_000, 5), (500_000, 1_000_000, 0.5), (1_000_000, 17_000_000, 0.05)]),
                 colors: [Color(hex: 0x1a1406), Color(hex: 0xf5d36a)], oddsEstimated: true),
    ]

    /// The share of pulls that should be graded slabs: almost none from the cheapest packs,
    /// most of them from the dearest. `price` is the pack's price (or a forge's total value).
    static func slabTarget(price: Double) -> Double {
        let steps: [(Double, Double)] = [
            (2, 0.003), (4, 0.01), (8, 0.03), (20, 0.10), (40, 0.18), (80, 0.26),
            (200, 0.34), (400, 0.42), (800, 0.50), (2000, 0.58), (4000, 0.65), (8000, 0.72),
        ]
        for step in steps where price < step.0 { return step.1 }
        return 0.80
    }

    static let bandColors: [Color] = [
        Color(hex: 0x8a9098), Color(hex: 0x22b052), Color(hex: 0x2f6fe0),
        Color(hex: 0x8a4ae0), Color(hex: 0xd83a3a), Color(hex: 0xe6c21c),
    ]
}

// MARK: - A card pulled from a pack

struct PackPull: Identifiable, Codable, Hashable {
    let id: UUID
    let cardID: String
    let imageID: String
    let name: String
    let set: String
    let year: Int
    let price: Double
    let grade: Int?
    let tier: String
    let date: Date
    var imageURL: String? = nil
    var element: String? = nil
    var rarity: String? = nil

    var number: String { imageURL == nil ? String(imageID.split(separator: "-").last ?? "") : "" }
    var largeImages: [URL] { cardImages(imageID: imageID, imageURL: imageURL, large: true) }
    var smallImages: [URL] { cardImages(imageID: imageID, imageURL: imageURL, large: false) }

    init(card: PoolCard, tier: String) {
        id = UUID()
        cardID = card.id
        imageID = card.imageID
        name = card.name
        set = card.set
        year = card.year
        price = card.price
        grade = card.grade
        self.tier = tier
        date = Date()
        imageURL = card.imageURL
        element = card.element
        rarity = card.rarity
    }
}
