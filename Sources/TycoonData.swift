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
    /// Hardly ever sold: the price is worked out from the set's cards, or is only an asking price
    var estimated: Bool? = nil

    var imageURLs: [URL] { cardImages(imageID: "", imageURL: image, large: true) }
}

/// Card pictures: TCGplayer's, but for One Piece try Bandai's own card list first
/// (TCGplayer's big One Piece pictures carry a "SAMPLE" stamp)
func tycoonImages(image: String, number: String, name: String, onePiece: Bool, large: Bool) -> [URL] {
    let tcg: [URL] = cardImages(imageID: "", imageURL: image, large: large)
    guard onePiece, !number.isEmpty else { return tcg }
    let n = name.lowercased()
    // Bandai numbers every version of a card _p1, _p2, _p3... in no fixed order (manga is _p2 in one set,
    // _p5 in another), so for the special versions only TCGplayer's own photo is sure to be the right one.
    // Before this, a Manga pulled showed Bandai's _p1, which is the plain alt art.
    let special: [String] = ["manga", "(sp)", "wanted poster", "super alt", "super-alt", "red super", "(tr)", "treasure",
                             "(gold)", "(silver)", "gold stamped", "signature", "super leader", "heroine leader",
                             "jolly roger", "textured", "full art", "kentaro yabuki", "holy knights"]
    if special.contains(where: { n.contains($0) }) { return tcg }
    let alt: Bool = n.contains("parallel") || n.contains("alternate art")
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
    var isJapanese: Bool { game == "pokemon-jp" }

    /// Japanese pack types: standard (5 cards, 30 packs), enhanced (7 cards, 20 packs), high class (10 cards, 10 packs)
    enum JapaneseKind { case standard, enhanced, highClass }
    var japaneseKind: JapaneseKind {
        let n = name.lowercased()
        let high = ["shiny treasure", "terastal fest", "vstar universe", "vmax climax", "shiny star v", "dream ex",
                    "high class", "tag team gx all stars", "gx ultra shiny", "shining legends"]
        if high.contains(where: { n.contains($0) }) { return .highClass }
        if n.contains("151") || n.contains("black bolt") || n.contains("white flare") || n.contains("enhanced") { return .enhanced }
        return .standard
    }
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
    /// No recent sales: the price is the cheapest listing instead
    var estimated: Bool = false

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
    // One Piece only
    case leaderAlt, sp, treasure, foil
    // 30th Celebration only
    case pikachu, classic, futuristic, rgb

    static func < (a: RarityClass, b: RarityClass) -> Bool { a.rawValue < b.rawValue }

    /// Japanese rarity names: AR = illustration rare, SR = full art, SAR = special illustration, UR = gold
    static func japanese(_ rarity: String, name: String) -> RarityClass {
        let r = rarity.lowercased()
        let n = name.lowercased()
        if r.contains("promo") || r.contains("code") || n.contains("jumbo") { return .skip }
        // cards printed without a rarity: mirror foils are the special ones, the rest are fillers
        if r == "none" || r.isEmpty { return n.contains("holofoil") || n.contains("mirror") ? .holo : .common }
        if r.contains("ultra rare") || r.contains("hyper") || r == "ur" || r.contains("gold") { return .hyper }
        if r.contains("special art") || r == "sar" || r.contains("special illustration") || r.contains("secret") { return .special }
        if r.contains("super rare") || r == "sr" || r.contains("mega attack") || r.contains("full art") { return .ultra }
        if r.contains("art rare") || r == "ar" || r.contains("character rare") || r.contains("shiny rare")
            || r.contains("ace") || r.contains("illustration") || r == "s" || r == "k" || r.contains("kagayaku")
            || r.contains("amazing") || r.contains("pikachu rare") || r.contains("classic collection")
            || r.contains("futuristic") || r.contains("rgb") || r.contains("black white") { return .illustration }
        if r.contains("double rare") || r.contains("triple rare") || r == "rr" || r == "rrr" { return .double }
        if r.contains("holo") { return .holo }
        if r == "rare" || r == "r" { return .rare }
        if r.contains("uncommon") || r == "u" { return .uncommon }
        if r.contains("common") || r == "c" { return .common }
        if r.contains("rare") { return .rare }
        return .common
    }

    /// Turns TCGplayer's rarity text into a group
    static func of(_ rarity: String, name: String, onePiece: Bool) -> RarityClass {
        let r = rarity.lowercased()
        let n = name.lowercased()
        if onePiece {
            // TCGplayer keeps the base rarity (R, SR, SEC, L) and puts the version in the name:
            // "Nami (Alternate Art)", "Zoro (SP)", "Luffy (Manga)", "Shanks (Wanted Poster)"
            if r == "p" || r == "pr" || r.contains("promo") || r.contains("don") { return .skip }
            // Tournament prizes, judge and event cards are never in packs
            let notInPacks: [String] = ["box topper", "pre-release", "prerelease", "regionals", "championship", "top 64",
                                        "top 32", "top 16", "top 8", "top 4", "winner", "finalist", "judge", "tournament",
                                        "treasure cup", "store", "celebration", "event pack", "promo", "flagship"]
            if notInPacks.contains(where: { n.contains($0) }) { return .skip }
            // the rarest: manga, super alt arts and gold-stamped signature cards (about 1 in 40 boxes)
            if n.contains("manga") || n.contains("super alternate art") || n.contains("super-alt") || n.contains("super alt")
                || n.contains("gold stamped") || n.contains("signature") { return .hyper }
            if r == "tr" || n.contains("treasure") || n.contains("super leader") { return .treasure }
            if n.contains("(sp)") || r == "sp" || r.contains("special") || n.contains("wanted poster") || n.contains("(gold)") { return .sp }
            if n.contains("heroine leader") { return .leaderAlt }
            if n.contains("parallel") || n.contains("alternate art") || n.contains("alt art") {
                return r == "l" ? .leaderAlt : .parallel
            }
            if n.contains("jolly roger") || n.contains("textured foil") || n.contains("full art") { return .foil }
            switch r {
            case "c": return .common
            case "uc": return .uncommon
            case "r": return .rare
            case "sr": return .double
            case "sec": return .secret
            case "l": return .leader
            default: return .common
            }
        }
        if r.contains("promo") || r.contains("code card") { return .skip }
        // 30th Celebration's own rarities
        if r.contains("rgb") { return .rgb }
        if r.contains("futuristic") { return .futuristic }
        if r.contains("pikachu rare") { return .pikachu }
        if r.contains("classic collection") { return .classic }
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
            let c = set.info.isJapanese ? RarityClass.japanese(card.rarity, name: card.name)
                                        : RarityClass.of(card.rarity, name: card.name, onePiece: set.info.isOnePiece)
            if c == .skip { continue }
            g[c, default: []].append(card)
        }
        groups = g
    }

    /// Cards in one pack: 10 for Pokémon, 12 for One Piece (rarest last)
    func pack() -> [TycoonCard] {
        if premium { return premiumPack() }
        if isThirtieth { return thirtiethPack() }
        if set.info.isJapanese {
            let n: Double = Double(packsIn("box", set: set.info))
            return japanesePack(ar: Self.chance(3 / 30), rr: Self.chance(4 / 30), srPlus: Self.chance(1 / max(n, 1)))
        }
        return set.info.isOnePiece ? onePiecePack(sr: Self.chance(1.0 / 4), leader: Self.chance(1.0 / 3)) : pokemonPack()
    }

    /// Premium Boosters (PRB) are built differently from the main sets
    var premium: Bool {
        let info: TycoonSetInfo = self.set.info
        return info.isOnePiece && (info.code.uppercased().hasPrefix("PRB") || info.name.localizedCaseInsensitiveContains("premium booster"))
    }

    static func chance(_ p: Double) -> Bool { Double.random(in: 0..<1) < p }

    /// The English 30th Celebration set has its own 5-card packs
    var isThirtieth: Bool {
        !set.info.isJapanese && !set.info.isOnePiece && has(.pikachu)
            && set.info.name.localizedCaseInsensitiveContains("30th Celebration")
    }

    /// ME: 30th Celebration (English). 5 cards: 2 commons, a common that can become an Illustration Rare
    /// or a Classic Collection card, a Legendary rare that can become a Double Rare or better, and a Pikachu.
    /// Rates measured by collectors over about 10,500 packs (Wargamer, 4,063 packs; Sports Illustrated /
    /// @switchstock, 6,500 packs): Double Rare 1 in 4, Illustration Rare 1 in 5, Classic Collection 1 in 10,
    /// Special Illustration Rare 1 in 19, Futuristic Rare 1 in 109, RGB Mew about 1 in 3,500.
    private func thirtiethPack() -> [TycoonCard] {
        let m = Luck.multiplier
        var cards: [TycoonCard] = []
        for _ in 0..<2 { if let c = any([.common, .uncommon]) { cards.append(c) } }

        // third card
        let third = Double.random(in: 0..<1)
        if has(.illustration), third < m / 5, let c = any([.illustration]) {
            cards.append(c)
        } else if has(.classic), third < m / 5 + m / 10, let c = any([.classic]) {
            cards.append(c)
        } else if let c = any([.common, .uncommon]) {
            cards.append(c)
        }

        // fourth card: the rare slot (thresholds add up, rarest first)
        let fourth = Double.random(in: 0..<1)
        let rgb = m / 3500, futuristic = rgb + m / 109, special = futuristic + m / 19, double = special + m / 4
        if has(.rgb), fourth < rgb, let c = any([.rgb]) {
            cards.append(c)
        } else if has(.futuristic), fourth < futuristic, let c = any([.futuristic]) {
            cards.append(c)
        } else if has(.special), fourth < special, let c = any([.special]) {
            cards.append(c)
        } else if has(.double), fourth < double, let c = any([.double]) {
            cards.append(c)
        } else if let c = any([.rare, .holo]) {
            cards.append(c)
        }

        // fifth card: always a Pikachu
        if let c = any([.pikachu]) { cards.append(c) }
        return cards
    }

    /// Every pack in a product. A One Piece booster box is packed like a real one:
    /// exactly 7 packs with a Super Rare and 4 with a Leader, spread at random.
    func packs(_ count: Int) -> [[TycoonCard]] {
        // A Japanese box (not high class) is packed like a real one: 3 Art Rares, about 4 Double Rares
        // and one Super Rare or better, spread at random
        if set.info.isJapanese, set.info.japaneseKind != .highClass, count >= 20 {
            let order = Array(0..<count)
            let ar = Set(order.shuffled().prefix(3 * count / 30))
            let rr = Set(order.shuffled().prefix(max(3, 4 * count / 30)))
            let sr = Set(order.shuffled().prefix(1))
            return (0..<count).map { japanesePack(ar: ar.contains($0), rr: rr.contains($0), srPlus: sr.contains($0)) }
        }
        guard set.info.isOnePiece, !premium, count >= 24 else { return (0..<count).map { _ in pack() } }
        let order = Array(0..<count).shuffled()
        // a box spreads its Super Rares (1 in 4 packs) and Leaders (1 in 3 packs) evenly: 6 SRs and 8 Leaders per 24 packs
        let srPacks = Set(order.prefix(count / 4))
        let leaderPacks = Set(Array(0..<count).shuffled().prefix(count / 3))
        return (0..<count).map { onePiecePack(sr: srPacks.contains($0), leader: leaderPacks.contains($0)) }
    }

    private func any(_ classes: [RarityClass]) -> TycoonCard? {
        for c in classes {
            if let list = groups[c], let card = list.randomElement() { return card }
        }
        let all: [TycoonCard] = groups.values.flatMap { $0 }
        return all.randomElement()
    }

    private func has(_ c: RarityClass) -> Bool { !(groups[c]?.isEmpty ?? true) }

    /// Rolls a 1-in-n chance, only if the set has cards of that group (a luck boost event makes it likelier)
    private func lucky(_ c: RarityClass, oneIn n: Double) -> Bool {
        has(c) && Double.random(in: 0..<1) < Luck.multiplier / n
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

    /// A main-set (OP) or Extra Booster (EB) pack: 12 cards.
    /// Rates (given by the player, from real English pack openings):
    /// Leader 1 in 3 packs, Super Rare 1 in 4, alt art 1 in 12, alt-art Leader 1.39% (1 in 72),
    /// Secret Rare 2.08% (1 in 48), SP or Treasure 0.69% (1 in 144), Manga Rare 1 in 864.
    private func onePiecePack(sr: Bool, leader: Bool) -> [TycoonCard] {
        let m = Luck.multiplier
        var cards: [TycoonCard] = []
        for _ in 0..<6 { if let c = any([.common, .uncommon]) { cards.append(c) } }
        for _ in 0..<3 { if let c = any([.uncommon, .common]) { cards.append(c) } }

        // leader slot: a regular Leader in 1 pack in 3, otherwise a common
        if leader, has(.leader), let c = any([.leader]) {
            cards.append(c)
        } else if let c = any([.common, .uncommon]) {
            cards.append(c)
        }

        // rare slot: a Rare, a Super Rare in 1 pack in 4, a Secret Rare in 1 in 48
        if has(.secret), Double.random(in: 0..<1) < m / 48, let c = any([.secret]) {
            cards.append(c)
        } else if sr, has(.double), let c = any([.double]) {
            cards.append(c)
        } else if let c = any([.rare, .uncommon]) {
            cards.append(c)
        }

        // hit slot: one roll, so each chase card keeps exactly its own chance
        // "-ciManga 1" (screenshot step only) makes this slot a Manga, to photograph one
        let roll: Double = UserDefaults.standard.integer(forKey: "ciManga") > 0 ? 0 : Double.random(in: 0..<1)
        let manga = m / 864
        let spOrTreasure = manga + m / 144
        let altLeader = spOrTreasure + m / 72
        let altArt = altLeader + m / 12
        if roll < manga, has(.hyper), let c = any([.hyper]) {
            cards.append(c)
        } else if roll >= manga, roll < spOrTreasure, has(.sp) || has(.treasure) {
            // SP and Treasure share one chance; when a set has both, it's a coin flip which one
            let pick: RarityClass = has(.sp) && has(.treasure) ? (Bool.random() ? .sp : .treasure) : (has(.sp) ? .sp : .treasure)
            if let c = any([pick]) { cards.append(c) }
        } else if roll >= spOrTreasure, roll < altLeader, has(.leaderAlt), let c = any([.leaderAlt]) {
            cards.append(c)
        } else if roll >= altLeader, roll < altArt, has(.parallel), let c = any([.parallel]) {
            cards.append(c)
        } else if let c = any([.rare, .uncommon]) {
            cards.append(c)
        }
        return cards
    }

    /// A Japanese pack. Collector-reported box contents (not official): 3 Art Rares, about 4 Double Rares and
    /// one Super Rare or better per 30-pack box; a Special Art Rare about 1 box in 4, a gold Ultra Rare about 1 in 10.
    /// High class packs (10 cards) have a Double Rare in every pack and far more hits.
    private func japanesePack(ar: Bool, rr: Bool, srPlus: Bool) -> [TycoonCard] {
        var cards: [TycoonCard] = []
        let kind = set.info.japaneseKind
        if kind == .highClass {
            for _ in 0..<6 { if let c = any([.common, .uncommon]) { cards.append(c) } }
            for _ in 0..<2 { if let c = any([.uncommon, .rare, .common]) { cards.append(c) } }
            if let c = any([.double, .rare, .uncommon, .common]) { cards.append(c) }
            if lucky(.hyper, oneIn: 66) {
                if let c = any([.hyper]) { cards.append(c) }
            } else if lucky(.special, oneIn: 16) {
                if let c = any([.special]) { cards.append(c) }
            } else if lucky(.ultra, oneIn: 8) {
                if let c = any([.ultra]) { cards.append(c) }
            } else if lucky(.illustration, oneIn: 2.5) {
                if let c = any([.illustration]) { cards.append(c) }
            } else if let c = any([.rare, .double, .uncommon, .common]) {
                cards.append(c)
            }
            return cards
        }
        let filler: Int = kind == .enhanced ? 5 : 3
        for i in 0..<filler { if let c = any(i == filler - 1 ? [.uncommon, .common] : [.common, .uncommon]) { cards.append(c) } }
        // the mirror slot: a reverse foil, or an Art Rare
        if ar, has(.illustration), let c = any([.illustration]) {
            cards.append(c)
        } else if let c = any([.common, .uncommon]) {
            cards.append(c)
        }
        // the rare slot
        if srPlus {
            if lucky(.hyper, oneIn: 10) {
                if let c = any([.hyper]) { cards.append(c) }
            } else if lucky(.special, oneIn: 4) {
                if let c = any([.special]) { cards.append(c) }
            } else if let c = any([.ultra, .double, .holo, .rare, .uncommon, .common]) {
                cards.append(c)
            }
        } else if rr, has(.double), let c = any([.double]) {
            cards.append(c)
        } else if lucky(.holo, oneIn: 3), let c = any([.holo]) {
            cards.append(c)
        } else if let c = any([.rare, .holo, .uncommon, .common]) {
            cards.append(c)
        }
        return cards
    }

    /// A Premium Booster pack: 10 cards, all reprints and special versions.
    /// Every pack has a special-foil version (Jolly Roger, textured or full art) and at least one
    /// Super Rare or better (Bandai's PRB-02 promise); alt arts are much more common than in main sets.
    private func premiumPack() -> [TycoonCard] {
        var cards: [TycoonCard] = []
        for _ in 0..<4 { if let c = any([.common, .uncommon]) { cards.append(c) } }
        for _ in 0..<3 { if let c = any([.rare, .uncommon]) { cards.append(c) } }
        if let c = any([.foil, .rare]) { cards.append(c) }
        if lucky(.rare, oneIn: 3), let c = any([.double]) { cards.append(c) } else if let c = any([.rare]) { cards.append(c) }
        // the guaranteed Super Rare-or-better slot
        if lucky(.hyper, oneIn: 700) {
            if let c = any([.hyper]) { cards.append(c) }
        } else if lucky(.leaderAlt, oneIn: 300) {
            if let c = any([.leaderAlt]) { cards.append(c) }
        } else if lucky(.sp, oneIn: 60) {
            if let c = any([.sp]) { cards.append(c) }
        } else if lucky(.secret, oneIn: 10) {
            if let c = any([.secret]) { cards.append(c) }
        } else if lucky(.parallel, oneIn: 4) {
            if let c = any([.parallel]) { cards.append(c) }
        } else if let c = any([.double, .rare]) {
            cards.append(c)
        }
        return cards
    }
}

/// Packs inside each kind of product
/// Packs in a product, for any set (Japanese boxes vary by type)
func packsIn(_ kind: String, set info: TycoonSetInfo) -> Int {
    if info.isJapanese && kind == "box" {
        switch info.japaneseKind {
        case .standard: return 30
        case .enhanced: return 20
        case .highClass: return 10
        }
    }
    let premium = info.isOnePiece && info.code.uppercased().hasPrefix("PRB")
    return packsIn(kind, onePiece: info.isOnePiece, premium: premium)
}

func packsIn(_ kind: String, onePiece: Bool, premium: Bool = false) -> Int {
    switch kind {
    case "box": return onePiece ? (premium ? 20 : 24) : 36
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

    @discardableResult
    func refresh() async -> Bool {
        guard let url = URL(string: base + "index.json") else { return false }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { failed = sets.isEmpty; return false }
            read(data)
            try? data.write(to: folder.appendingPathComponent("index.json"))
            failed = false
            return true
        } catch {
            failed = sets.isEmpty
            return false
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
            let estimated: Bool = row.count > 7 ? ((row[7] as? NSNumber)?.intValue ?? 0) == 1 : false
            cards.append(TycoonCard(id: id, name: name, number: number, rarity: rarity,
                                    price: max(raw, 0.03), image: image, kind: kind, onePiece: info.isOnePiece,
                                    estimated: estimated))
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
    /// The price came from listings, not sales
    var estimated: Bool? = nil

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
        estimated = card.estimated ? true : nil
    }

    var isSlab: Bool { grade != nil }

    /// What its slab label shows
    var slabFacts: SlabFacts {
        let year: String = String((setDate ?? "").prefix(4))
        let maker: String = game == "onepiece" ? "ONE PIECE" : (game == "pokemon-jp" ? "POKEMON JAPANESE" : "POKEMON")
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

/// Counters used for achievements
struct TycoonStats: Codable {
    var boxes = 0
    var onePiecePacks = 0
    var graded = 0
    var tens = 0
    var bestPull: Double = 0
    var completedSets: [String] = []
}

/// A product bought to keep sealed. Its value follows the real price every day.
struct SealedItem: Codable, Identifiable, Hashable {
    let id: UUID
    let setID: String
    let setName: String
    let kind: String
    let name: String
    let image: String
    let paid: Double
    let bought: Date
    var value: Double

    var imageURLs: [URL] { cardImages(imageID: "", imageURL: image, large: true) }
}

@MainActor
final class TycoonStore: ObservableObject {
    static let startMoney: Double = 250
    static let sellRate: Double = 0.9

    @Published var balance: Double = TycoonStore.startMoney { didSet { save() } }
    @Published var cards: [OwnedCard] = [] {
        didSet {
            save()
            let known = Set(oldValue.map(\.id))
            let fresh = cards.filter { !known.contains($0.id) }
            if !fresh.isEmpty {
                Album.shared.add(owned: fresh)
                Journal.shared.add(owned: fresh)
            }
        }
    }
    @Published var packsOpened = 0 {
        didSet {
            save()
            if packsOpened > oldValue, packsOpened - oldValue < 1000 { Journal.shared.addPacks(packsOpened - oldValue) }
        }
    }
    @Published var spent: Double = 0 { didSet { save() } }
    @Published var earned: Double = 0 { didSet { save() } }
    @Published var restarts = 0 { didSet { save() } }
    /// Cards away at the grader (and finished ones waiting to be revealed)
    @Published var grading: [GradingJob] = [] { didSet { save() } }
    @Published var stats = TycoonStats() { didSet { save() } }
    @Published var sealed: [SealedItem] = [] { didSet { save() } }

    private var loading = true
    private var batching = 0

    private struct Saved: Codable {
        var balance: Double
        var cards: [OwnedCard]
        var packsOpened: Int
        var spent: Double
        var earned: Double
        var restarts: Int
        var grading: [GradingJob]?
        var stats: TycoonStats?
        var sealed: [SealedItem]?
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
            stats = saved.stats ?? TycoonStats()
            sealed = saved.sealed ?? []
        }
        loading = false
        recoverOpening()
    }

    /// Several changes, saved once at the end (saving writes your whole collection)
    private func batch(_ changes: () -> Void) {
        batching += 1
        changes()
        batching -= 1
        save()
    }

    private func save() {
        guard !loading, batching == 0 else { return }
        let saved = Saved(balance: balance, cards: cards, packsOpened: packsOpened, spent: spent,
                          earned: earned, restarts: restarts, grading: grading, stats: stats, sealed: sealed)
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: file, options: .atomic) }
    }

    var collectionValue: Double { cards.reduce(0) { $0 + $1.price } }
    var sealedValue: Double { sealed.reduce(0) { $0 + $1.value } }
    var netWorth: Double { balance + collectionValue + sealedValue }

    func canBuy(_ product: TycoonProduct, count: Int = 1) -> Bool { balance >= product.price * Double(count) - 0.0001 }

    /// Rips every pack in these products (already paid for)
    private func rip(_ products: [(kind: String, set: TycoonSet)]) -> [OpenedPack] {
        var makers: [String: PackMaker] = [:]
        var packs: [OpenedPack] = []
        var next = stats
        for (kind, set) in products {
            let maker = makers[set.info.id] ?? PackMaker(set: set)
            makers[set.info.id] = maker
            let count: Int = packsIn(kind, set: set.info)
            for contents in maker.packs(count) {
                let pulled: [OwnedCard] = contents.map { OwnedCard(card: $0, set: set.info) }
                for c in pulled { next.bestPull = max(next.bestPull, c.price) }
                packs.append(OpenedPack(number: packs.count + 1, cards: pulled))
            }
            if kind == "box" { next.boxes += 1 }
            if set.info.isOnePiece { next.onePiecePacks += count }
        }
        packsOpened += packs.count
        stats = next
        // share the best card of the lot with friends, if it's a big one
        if let top = packs.flatMap({ $0.cards }).max(by: { $0.price < $1.price }) { Online.brag(top) }
        for c in packs.flatMap({ $0.cards }) { Events.shared.pulled(c.name) }
        return packs
    }

    /// Pays for a product (or several of it) and rips every pack
    func buy(_ product: TycoonProduct, set: TycoonSet, count: Int = 1) -> [OpenedPack]? {
        guard count > 0, canBuy(product, count: count) else { return nil }
        var packs: [OpenedPack] = []
        batch {
            let cost: Double = product.price * Double(count)
            balance -= cost
            spent += cost
            packs = rip((0..<count).map { _ in (kind: product.kind, set: set) })
        }
        return packs
    }

    /// Buys a product to keep sealed
    func buySealed(_ product: TycoonProduct, set: TycoonSetInfo, count: Int = 1) -> Bool {
        guard count > 0, canBuy(product, count: count) else { return false }
        batch {
            let cost: Double = product.price * Double(count)
            balance -= cost
            spent += cost
            let items = (0..<count).map { _ in
                SealedItem(id: UUID(), setID: set.id, setName: set.name, kind: product.kind, name: product.name,
                           image: product.image, paid: product.price, bought: Date(), value: product.price)
            }
            sealed.insert(contentsOf: items, at: 0)
        }
        return true
    }

    /// Opens something you kept sealed
    func openSealed(_ item: SealedItem, set: TycoonSet) -> [OpenedPack] { openSealed([item], sets: [set.info.id: set]) }

    /// Opens several sealed products at once (those whose set is loaded)
    func openSealed(_ items: [SealedItem], sets: [String: TycoonSet]) -> [OpenedPack] {
        let here = Set(sealed.map(\.id))
        let opening = items.filter { here.contains($0.id) && sets[$0.setID] != nil }
        let gone = Set(opening.map(\.id))
        var packs: [OpenedPack] = []
        batch {
            sealed.removeAll { gone.contains($0.id) }
            packs = rip(opening.map { (kind: $0.kind, set: sets[$0.setID]!) })
        }
        return packs
    }

    // MARK: Big openings

    /// The cards of a big opening that hasn't been sorted yet. If the app is closed halfway, they're kept next time.
    private var openingFile: URL { file.deletingLastPathComponent().appendingPathComponent("tycoon-opening.json") }

    func rememberOpening(_ packs: [OpenedPack]) {
        if let data = try? JSONEncoder().encode(packs.flatMap(\.cards)) { try? data.write(to: openingFile, options: .atomic) }
    }

    /// Keeps some cards and sells the others, all in one go
    func settle(keep: [OwnedCard], sell: [OwnedCard]) {
        batch {
            if !keep.isEmpty { cards.insert(contentsOf: keep, at: 0) }
            let gain: Double = sellValue(sell.reduce(0) { $0 + $1.price })
            balance += gain
            earned += gain
        }
        try? FileManager.default.removeItem(at: openingFile)
    }

    private func recoverOpening() {
        guard let data = try? Data(contentsOf: openingFile) else { return }
        let known = Set(cards.map(\.id))
        let lost = ((try? JSONDecoder().decode([OwnedCard].self, from: data)) ?? []).filter { !known.contains($0.id) }
        settle(keep: lost, sell: [])
    }

    func sellSealed(_ item: SealedItem) { sellSealed([item]) }

    func sellSealed(_ items: [SealedItem]) {
        let wanted = Set(items.map(\.id))
        let here = sealed.filter { wanted.contains($0.id) }
        guard !here.isEmpty else { return }
        batch {
            sealed.removeAll { wanted.contains($0.id) }
            let gain: Double = here.reduce(0) { $0 + sellValue($1.value) }
            balance += gain
            earned += gain
        }
    }

    /// Updates sealed values from today's prices
    func refreshSealed(_ data: TycoonData) {
        var changed = false
        var list = sealed
        for i in list.indices {
            guard let info = data.sets.first(where: { $0.id == list[i].setID }),
                  let product = info.products.first(where: { $0.kind == list[i].kind }) else { continue }
            if abs(product.price - list[i].value) > 0.004 {
                list[i].value = product.price
                changed = true
            }
        }
        if changed { sealed = list }
    }

    /// Bonus for finishing a set: bigger for sets with pricier packs
    static func setReward(_ info: TycoonSetInfo) -> Double {
        let pack: Double = info.pack?.price ?? 4
        return max(25, (pack * 15).rounded())
    }

    /// Finds sets you have just completed, pays their bonus, and returns them
    func checkCompletions(_ data: TycoonData) -> [TycoonSetInfo] {
        var done: [TycoonSetInfo] = []
        let grouped = Dictionary(grouping: cards, by: { $0.setID })
        var next = stats
        for (id, list) in grouped where !next.completedSets.contains(id) {
            guard let info = data.sets.first(where: { $0.id == id }) else { continue }
            let unique: Int = Set(list.map { $0.cardID }).count
            if unique >= info.count && info.count > 0 {
                next.completedSets.append(id)
                done.append(info)
            }
        }
        if !done.isEmpty {
            stats = next
            for info in done {
                let bonus: Double = TycoonStore.setReward(info)
                balance += bonus
                earned += bonus
            }
        }
        return done
    }

    func keep(_ pack: OpenedPack) { cards.insert(contentsOf: pack.cards, at: 0) }

    func keep(_ packs: [OpenedPack]) {
        // the last pack ends up on top, like keeping them one by one
        if !packs.isEmpty { cards.insert(contentsOf: packs.reversed().flatMap(\.cards), at: 0) }
    }

    func sell(_ packs: [OpenedPack]) {
        batch { for p in packs { sell(p) } }
    }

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
        sealed = []
        balance = TycoonStore.startMoney
        packsOpened = 0
        spent = 0
        earned = 0
        restarts += 1
    }
}
