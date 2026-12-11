import SwiftUI

// MARK: - Colours used across the app

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255
        )
    }
}

enum Theme {
    static let bg = Color(hex: 0x0b1411)
    static let bgTop = Color(hex: 0x1d3a30)
    static let panel = Color(hex: 0x16251f)
    static let line = Color(hex: 0x24372f)
    static let soft = Color(hex: 0x9cb0a7)
    static let green = Color(hex: 0x1f9d5a)
    static let value = Color(hex: 0x41dc87)
    static let red = Color(hex: 0xd6262b)
    static let gold = Color(hex: 0xd9a72a)
}

struct AppBackground: View {
    var body: some View {
        RadialGradient(colors: [Theme.bgTop, Theme.bg], center: .top, startRadius: 0, endRadius: 700)
            .ignoresSafeArea()
    }
}

func money(_ value: Double, cents: Bool = true) -> String {
    let f = NumberFormatter()
    f.numberStyle = .currency
    f.locale = Locale(identifier: "en_US")
    f.minimumFractionDigits = cents ? 2 : 0
    f.maximumFractionDigits = cents ? 2 : 0
    return f.string(from: NSNumber(value: value)) ?? "$\(value)"
}

// MARK: - Card data

enum Tier: Int, Codable, CaseIterable {
    case common, rare, ultra, grail
    var title: String { ["Common", "Rare", "Ultra rare", "Grail"][rawValue] }
    /// How likely each tier is to roll (out of 100)
    var weight: Double { [55, 28, 13, 4][rawValue] }
}

enum PType: String, Codable {
    case fire, water, grass, electric, psychic, dark, dragon, metal, normal

    var main: Color {
        switch self {
        case .fire: return Color(hex: 0xe0532b)
        case .water: return Color(hex: 0x2b78d0)
        case .grass: return Color(hex: 0x3a9b55)
        case .electric: return Color(hex: 0xd9a400)
        case .psychic: return Color(hex: 0x9354c2)
        case .dark: return Color(hex: 0x3b3346)
        case .dragon: return Color(hex: 0xa97a1f)
        case .metal: return Color(hex: 0x6f7c88)
        case .normal: return Color(hex: 0x8a8375)
        }
    }

    var light: Color {
        switch self {
        case .fire: return Color(hex: 0xffb08a)
        case .water: return Color(hex: 0x9cc8ff)
        case .grass: return Color(hex: 0xa8e0b4)
        case .electric: return Color(hex: 0xffe27a)
        case .psychic: return Color(hex: 0xdcb8f2)
        case .dark: return Color(hex: 0x9a8fb0)
        case .dragon: return Color(hex: 0xf0d48a)
        case .metal: return Color(hex: 0xd0dae3)
        case .normal: return Color(hex: 0xddd6c8)
        }
    }

    var symbol: String {
        switch self {
        case .fire: return "flame.fill"
        case .water: return "drop.fill"
        case .grass: return "leaf.fill"
        case .electric: return "bolt.fill"
        case .psychic: return "eye.fill"
        case .dark: return "moon.fill"
        case .dragon: return "diamond.fill"
        case .metal: return "hexagon.fill"
        case .normal: return "star.fill"
        }
    }
}

struct Card: Identifiable, Hashable {
    /// The card's id in the Pokémon TCG API (set id + card number), used to find its picture
    let id: String
    let name: String
    let set: String
    let year: Int
    let type: PType
    let tier: Tier
    /// PriceCharting prices for grades 7, 8, 9 and 10
    let prices: [Double]

    func price(grade: Int) -> Double { prices[grade - 7] }
    var number: String { String(id.split(separator: "-").last ?? "") }
}

struct Grade {
    let value: Int
    let word: String
    let weight: Double
}

/// PriceCharting only prices grades 7 to 10, so those are the grades that roll
let grades: [Grade] = [
    Grade(value: 10, word: "GEM MT", weight: 10),
    Grade(value: 9, word: "MINT", weight: 35),
    Grade(value: 8, word: "NM-MT", weight: 33),
    Grade(value: 7, word: "NM", weight: 22),
]

func gradeWord(_ value: Int) -> String {
    grades.first { $0.value == value }?.word ?? ""
}

enum Catalog {
    static let priceSource = "PriceCharting · Dec 11, 2026"

    static let cards: [Card] = [
        // Common
        Card(id: "base1-44", name: "Bulbasaur", set: "Base Set", year: 1999, type: .grass, tier: .common, prices: [28, 35.5, 41.24, 367.86]),
        Card(id: "base1-46", name: "Charmander", set: "Base Set", year: 1999, type: .fire, tier: .common, prices: [30, 32.98, 44.77, 347.5]),
        Card(id: "base1-63", name: "Squirtle", set: "Base Set", year: 1999, type: .water, tier: .common, prices: [29.15, 46.28, 58.77, 405.6]),
        Card(id: "base1-58", name: "Pikachu", set: "Base Set", year: 1999, type: .electric, tier: .common, prices: [34.99, 40.5, 76.29, 583.42]),
        Card(id: "base1-35", name: "Magikarp", set: "Base Set", year: 1999, type: .water, tier: .common, prices: [28, 35, 42.13, 428.86]),
        Card(id: "base2-51", name: "Eevee", set: "Jungle", year: 1999, type: .normal, tier: .common, prices: [20.5, 23.36, 34.62, 287.5]),
        Card(id: "base3-53", name: "Psyduck", set: "Fossil", year: 1999, type: .water, tier: .common, prices: [22.5, 34.5, 62, 450]),
        Card(id: "base3-33", name: "Gastly", set: "Fossil", year: 1999, type: .psychic, tier: .common, prices: [16, 19.99, 40, 166.25]),
        Card(id: "sv3pt5-151", name: "Mew ex", set: "Scarlet & Violet 151", year: 2023, type: .psychic, tier: .common, prices: [16, 19.49, 27.5, 172.27]),
        Card(id: "sv8-57", name: "Pikachu ex", set: "Surging Sparks", year: 2024, type: .electric, tier: .common, prices: [11.5, 17.32, 24.48, 70]),
        Card(id: "sv8pt5-34", name: "Espeon ex", set: "Prismatic Evolutions", year: 2025, type: .psychic, tier: .common, prices: [12, 14.49, 22.05, 69.99]),
        // Rare
        Card(id: "sv3-223", name: "Charizard ex", set: "Obsidian Flames", year: 2023, type: .dark, tier: .rare, prices: [64, 79.5, 111.78, 550]),
        Card(id: "base1-10", name: "Mewtwo", set: "Base Set", year: 1999, type: .psychic, tier: .rare, prices: [98.55, 172, 400, 4500]),
        Card(id: "base1-6", name: "Gyarados", set: "Base Set", year: 1999, type: .water, tier: .rare, prices: [74.72, 132, 290.5, 2761.86]),
        Card(id: "base1-1", name: "Alakazam", set: "Base Set", year: 1999, type: .psychic, tier: .rare, prices: [82.61, 157.25, 339.5, 3365]),
        Card(id: "base2-11", name: "Snorlax", set: "Jungle", year: 1999, type: .normal, tier: .rare, prices: [148.29, 220.66, 427, 18222]),
        Card(id: "base1-15", name: "Venusaur", set: "Base Set", year: 1999, type: .grass, tier: .rare, prices: [185.5, 272.76, 485, 3550.23]),
        Card(id: "base3-4", name: "Dragonite", set: "Fossil", year: 1999, type: .normal, tier: .rare, prices: [150, 213.25, 444.94, 14561.18]),
        // Ultra rare
        Card(id: "base1-2", name: "Blastoise", set: "Base Set", year: 1999, type: .water, tier: .ultra, prices: [228.76, 322.51, 845, 7714.98]),
        Card(id: "base3-5", name: "Gengar", set: "Fossil", year: 1999, type: .psychic, tier: .ultra, prices: [205.85, 292.63, 713.19, 18443.74]),
        Card(id: "swsh11-186", name: "Giratina V", set: "Lost Origin", year: 2022, type: .dragon, tier: .ultra, prices: [610, 674.78, 800, 2632.75]),
        Card(id: "swsh7-218", name: "Rayquaza VMAX", set: "Evolving Skies", year: 2021, type: .dragon, tier: .ultra, prices: [806.28, 840.68, 907.12, 1600]),
        Card(id: "swsh7-215", name: "Umbreon VMAX", set: "Evolving Skies", year: 2021, type: .dark, tier: .ultra, prices: [1667.55, 1800, 1826, 3282.22]),
        // Grail
        Card(id: "base1-4", name: "Charizard", set: "Base Set", year: 1999, type: .fire, tier: .grail, prices: [716.81, 1134.64, 2263.16, 32776.71]),
        Card(id: "neo1-9", name: "Lugia", set: "Neo Genesis", year: 2000, type: .normal, tier: .grail, prices: [785.35, 1175, 2206.73, 32100]),
        Card(id: "neo4-107", name: "Shining Charizard", set: "Neo Destiny", year: 2002, type: .normal, tier: .grail, prices: [2900, 3280.49, 4851, 21231]),
        Card(id: "ex13-104", name: "Pikachu ★", set: "Holon Phantoms", year: 2006, type: .metal, tier: .grail, prices: [11249.07, 15200, 21662.79, 198568.42]),
        Card(id: "ex8-107", name: "Rayquaza ★", set: "EX Deoxys", year: 2005, type: .normal, tier: .grail, prices: [31076, 38845.55, 84653.97, 1162421.13]),
    ]

    static let byID: [String: Card] = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })

    /// Words that should appear in the API's set name, used if the id lookup fails
    static func setHint(_ card: Card) -> String {
        switch card.set {
        case "Base Set": return "base"
        case "Scarlet & Violet 151": return "151"
        case "EX Deoxys": return "deoxys"
        default: return card.set.lowercased()
        }
    }
}

// MARK: - A rolled slab

struct Slab: Identifiable, Codable, Hashable {
    let id: UUID
    let cardID: String
    let grade: Int
    let price: Double
    let cert: String
    let date: Date

    var card: Card? { Catalog.byID[cardID] }
}
