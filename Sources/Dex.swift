import SwiftUI

// The real Pokédex: every Pokémon's category, types, size, base stats, evolutions and its
// Pokédex entries from every game. Made by tools/make_dex.py from PokeAPI's free data files
// (github.com/PokeAPI/pokeapi), stored in dex.json, and kept up to date by Updates.

struct DexMon: Codable, Hashable, Identifiable {
    let n: Int
    let name: String
    let genus: String
    let types: [String]
    let h: Int          // decimetres
    let w: Int          // hectograms
    let gen: Int
    let stats: [Int]    // HP, Attack, Defense, Sp. Atk, Sp. Def, Speed
    let from: Int       // the Pokémon it evolves from (0 = none)
    let how: String     // how it evolves from it ("Level 16", "Thunder Stone"...)
    let chain: Int
    let color: String
    let habitat: String
    let tag: String     // legendary, mythical, baby or ""
    let entries: [DexEntry]

    var id: Int { n }
    var number: String { String(format: "#%03d", n) }

    /// 0.4 m (1′04″)
    var heightText: String {
        let inches = Int((Double(h) * 3.937).rounded())
        return String(format: "%.1f m", Double(h) / 10) + " (\(inches / 12)′\(String(format: "%02d", inches % 12))″)"
    }
    /// 6.0 kg (13.2 lbs)
    var weightText: String {
        String(format: "%.1f kg (%.1f lbs)", Double(w) / 10, Double(w) * 0.220462)
    }

    static func smallSprite(_ n: Int) -> [URL] {
        [URL(string: "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon/\(n).png")!]
    }
    static func artwork(_ n: Int) -> [URL] {
        [URL(string: "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon/other/official-artwork/\(n).png")!,
         URL(string: "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon/\(n).png")!]
    }
}

/// One Pokédex entry and every game it appeared in
struct DexEntry: Codable, Hashable {
    let games: [Int]
    let text: String

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        games = try c.decode([Int].self)
        text = try c.decode(String.self)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(games)
        try c.encode(text)
    }
}

private struct DexFile: Codable {
    let updated: String
    let games: [String]
    let mons: [DexMon]
}

@MainActor
final class Dex: ObservableObject {
    static let shared = Dex()

    @Published private(set) var mons: [DexMon] = []
    @Published private(set) var games: [String] = []
    @Published private(set) var updated = ""

    static let remote = URL(string: "https://raw.githubusercontent.com/HollywoodDRMS/slab-roller/pool/dex.json")!
    private var cacheFile: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("dex.json")
    }

    init() {
        let cached = cacheFile
        Task.detached(priority: .utility) {
            var data: Data? = try? Data(contentsOf: cached)
            if data == nil, let url = Bundle.main.url(forResource: "dex", withExtension: "json") {
                data = try? Data(contentsOf: url)
            }
            guard let data, let file = try? JSONDecoder().decode(DexFile.self, from: data) else { return }
            await MainActor.run { self.use(file, keepIfNewer: true) }
        }
    }

    var ready: Bool { !mons.isEmpty }

    func mon(_ n: Int) -> DexMon? {
        guard n >= 1, n <= mons.count, mons[n - 1].n == n else { return mons.first { $0.n == n } }
        return mons[n - 1]
    }

    func gameName(_ i: Int) -> String { i >= 0 && i < games.count ? games[i] : "" }

    /// The whole evolution family, oldest first, as stages: [[Eevee], [Vaporeon, Jolteon, ...]]
    func family(of mon: DexMon) -> [[DexMon]] {
        let members = mons.filter { $0.chain == mon.chain }
        guard members.count > 1 else { return [[mon]] }
        let numbers = Set(members.map(\.n))
        var stages: [[DexMon]] = [members.filter { $0.from == 0 || !numbers.contains($0.from) }]
        var seen = Set(stages[0].map(\.n))
        while let last = stages.last, stages.count < 5 {
            let next = members.filter { last.map(\.n).contains($0.from) && !seen.contains($0.n) }
            if next.isEmpty { break }
            next.forEach { seen.insert($0.n) }
            stages.append(next)
        }
        return stages
    }

    /// Downloads the newest copy. Returns true if it worked.
    @discardableResult
    func refresh() async -> Bool {
        var request = URLRequest(url: Dex.remote)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 40
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        let file: DexFile? = await Task.detached(priority: .utility) {
            try? JSONDecoder().decode(DexFile.self, from: data)
        }.value
        guard let file, file.mons.count > 900 else { return false }
        use(file, keepIfNewer: false)
        try? data.write(to: cacheFile, options: .atomic)
        return true
    }

    private func use(_ file: DexFile, keepIfNewer: Bool) {
        if keepIfNewer, !updated.isEmpty, updated >= file.updated { return }
        mons = file.mons.sorted { $0.n < $1.n }
        games = file.games
        updated = file.updated
    }
}

// MARK: - Type colours (like the games)

enum PokeType {
    static func color(_ type: String) -> Color {
        switch type.lowercased() {
        case "normal": return Color(hex: 0x9fa19f)
        case "fire": return Color(hex: 0xe62829)
        case "water": return Color(hex: 0x2980ef)
        case "grass": return Color(hex: 0x3fa129)
        case "electric": return Color(hex: 0xfac000)
        case "ice": return Color(hex: 0x3dcef3)
        case "fighting": return Color(hex: 0xff8000)
        case "poison": return Color(hex: 0x9141cb)
        case "ground": return Color(hex: 0x915121)
        case "flying": return Color(hex: 0x81b9ef)
        case "psychic": return Color(hex: 0xef4179)
        case "bug": return Color(hex: 0x91a119)
        case "rock": return Color(hex: 0xafa981)
        case "ghost": return Color(hex: 0x704170)
        case "dragon": return Color(hex: 0x5060e1)
        case "dark": return Color(hex: 0x624d4e)
        case "steel": return Color(hex: 0x60a1b8)
        case "fairy": return Color(hex: 0xef70ef)
        default: return Color(hex: 0x68a090)
        }
    }

    static func icon(_ type: String) -> String {
        switch type.lowercased() {
        case "fire": return "flame.fill"
        case "water": return "drop.fill"
        case "grass": return "leaf.fill"
        case "electric": return "bolt.fill"
        case "ice": return "snowflake"
        case "fighting": return "figure.boxing"
        case "poison": return "allergens"
        case "ground": return "mountain.2.fill"
        case "flying": return "bird.fill"
        case "psychic": return "eye.fill"
        case "bug": return "ladybug.fill"
        case "rock": return "circle.hexagongrid.fill"
        case "ghost": return "moon.haze.fill"
        case "dragon": return "lizard.fill"
        case "dark": return "moon.fill"
        case "steel": return "shield.fill"
        case "fairy": return "sparkles"
        default: return "circle.fill"
        }
    }
}

struct TypePill: View {
    let type: String
    var small = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: PokeType.icon(type)).font(.system(size: small ? 8 : 11, weight: .bold))
            Text(type.uppercased()).font(.system(size: small ? 9 : 12, weight: .heavy)).tracking(0.5)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, small ? 6 : 10)
        .padding(.vertical, small ? 2 : 5)
        .background(Capsule().fill(PokeType.color(type)))
        .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 0.5))
    }
}
