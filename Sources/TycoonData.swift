import SwiftUI

// Tycoon mode: buy real booster packs and boxes from real Pokémon and One Piece sets,
// rip them with the real number of cards per pack, keep or sell what you pull.
// The set lists, card lists, rarities, prices and pack pictures come from TCGplayer's
// catalog (copied daily by our GitHub job from TCGCSV, a free public copy of it).

// MARK: - Data from the daily job

struct TycoonProduct: Codable, Hashable {
    let kind: String      // pack, bundle, etb, box
    let name: String
    let price: Double
    let image: String

    var imageURLs: [URL] { cardImages(imageID: "", imageURL: image, large: true) }
}

/// Card pictures: TCGplayer's, but for One Piece try Bandai's own card list first
/// (TCGplayer's big One Piece pictures carry a "SAMPLE" stamp)
func tycoonImages(image: String, number: String, name: String, onePiece: Bool, large: Bool) -> [URL] {
    let tcg: [URL] = cardImages(imageID: "", imageURL: image, large: large)
    guard onePiece, !number.isEmpty else { return tcg }
    let n = name.lowercased()
    let alt: Bool = n.contains("parallel") || n.contains("alternate art") || n.contains("manga")
    let code: String = number.uppercased() + (alt ? "_p1" : "")
    var list: [URL] = []
    if let official = URL(string: "https://en.onepiece-cardgame.com/images/cardlist/card/\(code).png") { list.append(official) }
    return list + tcg
}

struct TycoonSetInfo: Codable, Identifiable, Hashable {
    let id: String
    let game: String      // pokemon or onepiece
    let name: String
    let code: String
    let date: String      // yyyy-mm-dd
    let products: [TycoonProduct]
    let count: Int

    var pack: TycoonProduct? { products.first { $0.kind == "pack" } }
    var year: String { String(date.prefix(4)) }
    var isOnePiece: Bool { game == "onepiece" }
}

struct TycoonIndex: Codable {
    let updated: String
    let sets: [TycoonSetInfo]
}

/// One card in a set
struct TycoonCard: Identifiable, Hashable {
    let id: Int           // TCGplayer product id
    let name: String
    let number: String
    let rarity: String
    let price: Double
    let image: String
    let kind: String
    var onePiece: Bool = false

    var smallImages: [URL] { tycoonImages(image: image, number: number, name: name, onePiece: onePiece, large: false) }
    var largeImages: [URL] { tycoonImages(image: image, number: number, name: name, onePiece: onePiece, large: true) }
}

struct TycoonSet {
    let info: TycoonSetInfo
    let cards: [TycoonCard]
}

// MARK: - How packs are made

/// Rarity groups used to fill pack slots, from most common to rarest
enum RarityClass: Int, Comparable {
    case common, uncommon, rare, holo, double, ultra, illustration, special, hyper
    case leader, secret, parallel, skip

    static func < (a: RarityClass, b: RarityClass) -> Bool { a.rawValue < b.rawValue }

    /// Turns TCGplayer's rarity text into a group
    static func of(_ rarity: String, name: String, onePiece: Bool) -> RarityClass {
        let r = rarity.lowercased()
        let n = name.lowercased()
        if onePiece {
            if r == "p" || r.contains("promo") || r.contains("don") { return .skip }
            if n.contains("manga") { return .hyper }
            if n.contains("parallel") || n.contains("alternate art") || r == "sp" || r.contains("special") { return .parallel }
            switch r {
            case "c": return .common
            case "uc": return .uncommon
            case "r": return .rare
            case "sr": return .double
            case "sec": return .secret
            case "l": return .leader
            case "tr": return .special
            default: return .common
            }
        }
        if r.contains("promo") || r.contains("code card") { return .skip }
        if r.contains("hyper") { return .hyper }
        if r.contains("special illustration") || r.contains("rainbow") || r.contains("secret") || r.contains("shiny ultra")
            || r.contains("super rare") { return .special }
        if r.contains("illustration") || r.contains("trainer gallery") || r.contains("character") || r.contains("radiant")
            || r.contains("amazing") || r.contains("shiny") || r.contains("ace spec") || r.contains("classic collection") {
            return .illustration
        }
        if r.contains("ultra") || r.contains("full art") { return .ultra }
        if r.contains("double") || r.contains("holo v") || r.contains("holo ex") || r.contains("holo gx")
            || r.contains("vmax") || r.contains("vstar") || r.contains("lv.x") || r.contains("break")
            || r.contains("prime") || r.contains("legend") || r.contains("star") { return .double }
        if r.contains("holo") { return .holo }
        if r == "rare" { return .rare }
        if r.contains("uncommon") { return .uncommon }
        if r.contains("common") { return .common }
        if r.contains("rare") { return .rare }
        return .common
    }
}

/// Builds packs for a set, slot by slot, using rough real pull rates
struct PackMaker {
    let set: TycoonSet
    private var groups: [RarityClass: [TycoonCard]] = [:]

    init(set: TycoonSet) {
        self.set = set
        var g: [RarityClass: [TycoonCard]] = [:]
        for card in set.cards {
            let c = RarityClass.of(card.rarity, name: card.name, onePiece: set.info.isOnePiece)
            if c == .skip { continue }
            g[c, default: []].append(card)
        }
        groups = g
    }

    /// Cards in one pack: 10 for Pokémon, 12 for One Piece (rarest last)
    func pack() -> [TycoonCard] {
        set.info.isOnePiece ? onePiecePack() : pokemonPack()
    }

    private func any(_ classes: [RarityClass]) -> TycoonCard? {
        for c in classes {
            if let list = groups[c], let card = list.randomElement() { return card }
        }
        let all: [TycoonCard] = groups.values.flatMap { $0 }
        return all.randomElement()
    }

    private func has(_ c: RarityClass) -> Bool { !(groups[c]?.isEmpty ?? true) }

    /// Rolls a 1-in-n chance, only if the set has cards of that group
    private func lucky(_ c: RarityClass, oneIn n: Double) -> Bool {
        has(c) && Double.random(in: 0..<1) < 1 / n
    }

    private func pokemonPack() -> [TycoonCard] {
        var cards: [TycoonCard] = []
        for _ in 0..<4 { if let c = any([.common, .uncommon]) { cards.append(c) } }
        for _ in 0..<3 { if let c = any([.uncommon, .common]) { cards.append(c) } }
        // a reverse-holo slot that can turn into an illustration rare or better
        if let c = any([.common, .uncommon, .rare]) { cards.append(c) }
        if lucky(.hyper, oneIn: 140) {
            if let c = any([.hyper]) { cards.append(c) }
        } else if lucky(.special, oneIn: 45) {
            if let c = any([.special]) { cards.append(c) }
        } else if lucky(.illustration, oneIn: 12) {
            if let c = any([.illustration]) { cards.append(c) }
        } else if let c = any([.common, .uncommon, .rare]) {
            cards.append(c)
        }
        // the rare slot
        if lucky(.ultra, oneIn: 15) {
            if let c = any([.ultra]) { cards.append(c) }
        } else if lucky(.double, oneIn: 6) {
            if let c = any([.double]) { cards.append(c) }
        } else if lucky(.holo, oneIn: 3) {
            if let c = any([.holo]) { cards.append(c) }
        } else if let c = any([.rare, .holo, .double, .uncommon]) {
            cards.append(c)
        }
        return cards
    }

    private func onePiecePack() -> [TycoonCard] {
        var cards: [TycoonCard] = []
        for _ in 0..<7 { if let c = any([.common, .uncommon]) { cards.append(c) } }
        for _ in 0..<3 { if let c = any([.uncommon, .common]) { cards.append(c) } }
        // the extra slot: a leader, an alt art, or the very rare manga art
        if lucky(.hyper, oneIn: 600) {
            if let c = any([.hyper]) { cards.append(c) }
        } else if lucky(.parallel, oneIn: 9) {
            if let c = any([.parallel]) { cards.append(c) }
        } else if lucky(.special, oneIn: 48) {
            if let c = any([.special]) { cards.append(c) }
        } else if lucky(.leader, oneIn: 3) {
            if let c = any([.leader]) { cards.append(c) }
        } else if let c = any([.common, .uncommon]) {
            cards.append(c)
        }
        // the rare slot
        if lucky(.secret, oneIn: 24) {
            if let c = any([.secret]) { cards.append(c) }
        } else if lucky(.double, oneIn: 4) {
            if let c = any([.double]) { cards.append(c) }
        } else if let c = any([.rare, .uncommon]) {
            cards.append(c)
        }
        return cards
    }
}

/// Packs inside each kind of product
func packsIn(_ kind: String, onePiece: Bool) -> Int {
    switch kind {
    case "box": return onePiece ? 24 : 36
    case "etb": return 9
    case "bundle": return 6
    default: return 1
    }
}

func productTitle(_ kind: String) -> String {
    switch kind {
    case "box": return "Booster Box"
    case "etb": return "Elite Trainer Box"
    case "bundle": return "Booster Bundle"
    default: return "Booster Pack"
    }
}

// MARK: - Loading sets

@MainActor
final class TycoonData: ObservableObject {
    @Published private(set) var sets: [TycoonSetInfo] = []
    @Published private(set) var updated: String = ""
    @Published private(set) var failed = false
    private var loaded: [String: TycoonSet] = [:]

    private let base = "https://raw.githubusercontent.com/HollywoodDRMS/slab-roller/pool/sets/"
    private var folder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("sets")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    init() {
        if let data = try? Data(contentsOf: folder.appendingPathComponent("index.json")) { read(data) }
    }

    private func read(_ data: Data) {
        guard let index = try? JSONDecoder().decode(TycoonIndex.self, from: data) else { return }
        sets = index.sets
        updated = index.updated
    }

    func refresh() async {
        guard let url = URL(string: base + "index.json") else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { failed = sets.isEmpty; return }
            read(data)
            try? data.write(to: folder.appendingPathComponent("index.json"))
            failed = false
        } catch {
            failed = sets.isEmpty
        }
    }

    /// A set's full card list: from memory, the phone, or GitHub
    func load(_ info: TycoonSetInfo) async -> TycoonSet? {
        if let done = loaded[info.id] { return done }
        let file = folder.appendingPathComponent(info.id + ".json")
        var data: Data? = try? Data(contentsOf: file)
        if let url = URL(string: base + info.id + ".json") {
            if let result = try? await URLSession.shared.data(from: url),
               (result.1 as? HTTPURLResponse)?.statusCode == 200 {
                data = result.0
                try? result.0.write(to: file)
            }
        }
        guard let data, let set = TycoonData.parse(data, info: info) else { return nil }
        loaded[info.id] = set
        return set
    }

    static func parse(_ data: Data, info: TycoonSetInfo) -> TycoonSet? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["cards"] as? [[Any]] else { return nil }
        var cards: [TycoonCard] = []
        for row in rows where row.count >= 6 {
            let id: Int = (row[0] as? NSNumber)?.intValue ?? 0
            let name: String = row[1] as? String ?? ""
            let number: String = row[2] as? String ?? ""
            let rarity: String = row[3] as? String ?? ""
            let raw: Double = (row[4] as? NSNumber)?.doubleValue ?? 0
            let image: String = row[5] as? String ?? ""
            let kind: String = row.count > 6 ? (row[6] as? String ?? "") : ""
            cards.append(TycoonCard(id: id, name: name, number: number, rarity: rarity,
                                    price: max(raw, 0.03), image: image, kind: kind, onePiece: info.isOnePiece))
        }
        return TycoonSet(info: info, cards: cards)
    }
}

// MARK: - Your tycoon: money, cards, stats

struct OwnedCard: Codable, Identifiable, Hashable {
    let id: UUID
    let setID: String
    let setName: String
    let cardID: Int
    let name: String
    let number: String
    let rarity: String
    var price: Double
    let image: String
    let game: String
    let date: Date
    /// The set's release date (yyyy-mm-dd), used for grading odds
    var setDate: String? = nil
    /// Set once the card comes back from grading
    var grade: Int? = nil
    var cert: String? = nil
    var rawPrice: Double? = nil

    init(card: TycoonCard, set: TycoonSetInfo) {
        id = UUID()
        setID = set.id
        setName = set.name
        cardID = card.id
        name = card.name
        number = card.number
        rarity = card.rarity
        price = card.price
        image = card.image
        game = set.game
        date = Date()
        setDate = set.date
    }

    var isSlab: Bool { grade != nil }

    /// What its slab label shows
    var slabFacts: SlabFacts {
        let year: String = String((setDate ?? "").prefix(4))
        let maker: String = game == "onepiece" ? "ONE PIECE" : "POKEMON"
        return SlabFacts(name: name, setLine: "\(year) \(maker) \(setName.uppercased())", note: rarity,
                         number: number, grade: grade ?? 0, cert: cert ?? certNumber(for: id),
                         small: smallImages, large: largeImages, holo: HoloSpec(card: self))
    }

    var smallImages: [URL] { tycoonImages(image: image, number: number, name: name, onePiece: game == "onepiece", large: false) }
    var largeImages: [URL] { tycoonImages(image: image, number: number, name: name, onePiece: game == "onepiece", large: true) }
}

/// One opened pack, waiting for you to keep or sell it
struct OpenedPack: Identifiable {
    let id = UUID()
    let number: Int
    var cards: [OwnedCard]
    var decided = false
    var sold = false

    var value: Double { cards.reduce(0) { $0 + $1.price } }
}

@MainActor
final class TycoonStore: ObservableObject {
    static let startMoney: Double = 250
    static let sellRate: Double = 0.9

    @Published var balance: Double = TycoonStore.startMoney { didSet { save() } }
    @Published var cards: [OwnedCard] = [] { didSet { save() } }
    @Published var packsOpened = 0 { didSet { save() } }
    @Published var spent: Double = 0 { didSet { save() } }
    @Published var earned: Double = 0 { didSet { save() } }
    @Published var restarts = 0 { didSet { save() } }
    /// Cards away at the grader (and finished ones waiting to be revealed)
    @Published var grading: [GradingJob] = [] { didSet { save() } }

    private var loading = true

    private struct Saved: Codable {
        var balance: Double
        var cards: [OwnedCard]
        var packsOpened: Int
        var spent: Double
        var earned: Double
        var restarts: Int
        var grading: [GradingJob]?
    }

    private var file: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tycoon.json")
    }

    init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            balance = saved.balance
            cards = saved.cards
            packsOpened = saved.packsOpened
            spent = saved.spent
            earned = saved.earned
            restarts = saved.restarts
            grading = saved.grading ?? []
        }
        loading = false
    }

    private func save() {
        guard !loading else { return }
        let saved = Saved(balance: balance, cards: cards, packsOpened: packsOpened, spent: spent,
                          earned: earned, restarts: restarts, grading: grading)
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: file, options: .atomic) }
    }

    var collectionValue: Double { cards.reduce(0) { $0 + $1.price } }
    var netWorth: Double { balance + collectionValue }

    func canBuy(_ product: TycoonProduct) -> Bool { balance >= product.price - 0.0001 }

    /// Pays for a product and rips every pack in it
    func buy(_ product: TycoonProduct, set: TycoonSet) -> [OpenedPack]? {
        guard canBuy(product) else { return nil }
        let maker = PackMaker(set: set)
        let count: Int = packsIn(product.kind, onePiece: set.info.isOnePiece)
        var packs: [OpenedPack] = []
        for n in 0..<count {
            let pulled: [OwnedCard] = maker.pack().map { OwnedCard(card: $0, set: set.info) }
            packs.append(OpenedPack(number: n + 1, cards: pulled))
        }
        balance -= product.price
        spent += product.price
        packsOpened += count
        return packs
    }

    func keep(_ pack: OpenedPack) { cards.insert(contentsOf: pack.cards, at: 0) }

    func sellValue(_ value: Double) -> Double { (value * TycoonStore.sellRate * 100).rounded() / 100 }

    func sell(_ pack: OpenedPack) {
        let gain: Double = sellValue(pack.value)
        balance += gain
        earned += gain
    }

    func sell(_ card: OwnedCard) {
        guard let i = cards.firstIndex(of: card) else { return }
        cards.remove(at: i)
        let gain: Double = sellValue(card.price)
        balance += gain
        earned += gain
    }

    /// Sells every extra copy, keeping one of each card
    func sellDuplicates(in setID: String) -> Int {
        var seen = Set<Int>()
        var extras: [OwnedCard] = []
        for card in cards where card.setID == setID {
            if seen.contains(card.cardID) { extras.append(card) } else { seen.insert(card.cardID) }
        }
        let gone = Set(extras.map { $0.id })
        let gain: Double = sellValue(extras.reduce(0) { $0 + $1.price })
        cards.removeAll { gone.contains($0.id) }
        balance += gain
        earned += gain
        return extras.count
    }

    func restart() {
        cards = []
        grading = []
        balance = TycoonStore.startMoney
        packsOpened = 0
        spent = 0
        earned = 0
        restarts += 1
    }
}
