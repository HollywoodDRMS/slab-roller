import SwiftUI

// Fun facts about cards: who drew them, which Pokémon is on them, when their set came out,
// and the story behind the famous ones. Made every day by tools/make_facts.py from the free
// Pokémon TCG data and PokeAPI's data (both on GitHub), and stored in facts.json.

struct FamousFacts: Codable, Hashable {
    var story: String?
    var artist: String?
    var released: String?
    var sold: String?
    var venue: String?
    var dex: Int?
}

private struct FactsFile: Decodable {
    let updated: String
    let artists: [String]
    let cards: [String: [Int]]
    let sets: [String: String]
    let dex: [[String]]
    let famous: [String: FamousFacts]
}

@MainActor
final class Facts: ObservableObject {
    static let shared = Facts()

    @Published private(set) var ready = false
    private var file: FactsFile?

    private let remote = URL(string: "https://raw.githubusercontent.com/HollywoodDRMS/slab-roller/pool/facts.json")
    private var cacheFile: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("facts.json")
    }

    init() {
        let cached = cacheFile
        Task.detached(priority: .utility) {
            var data: Data? = try? Data(contentsOf: cached)
            if data == nil, let url = Bundle.main.url(forResource: "facts", withExtension: "json") {
                data = try? Data(contentsOf: url)
            }
            let parsed: FactsFile? = data.flatMap { try? JSONDecoder().decode(FactsFile.self, from: $0) }
            await MainActor.run {
                if let parsed {
                    self.file = parsed
                    self.ready = true
                }
            }
            // new copies are downloaded by Updates when the app opens
        }
    }

    /// Gets today's copy from GitHub (if it's newer than ours)
    @discardableResult
    func refresh() async -> Bool {
        guard let remote else { return false }
        var request = URLRequest(url: remote)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        let parsed: FactsFile? = await Task.detached(priority: .utility) {
            try? JSONDecoder().decode(FactsFile.self, from: data)
        }.value
        guard let parsed else { return false }
        guard parsed.updated >= (file?.updated ?? "") else { return true }
        file = parsed
        ready = true
        try? data.write(to: cacheFile)
        return true
    }

    /// "tcg-12345" and 12345 are the same card
    nonisolated static func key(_ cardID: String) -> String {
        cardID.hasPrefix("tcg-") ? String(cardID.dropFirst(4)) : cardID
    }

    func famous(_ cardID: String) -> FamousFacts? { file?.famous[cardID] }

    func artist(_ cardID: String) -> String? {
        if let a = famous(cardID)?.artist { return a }
        guard let row = file?.cards[Facts.key(cardID)], let i = row.first, i >= 0,
              let list = file?.artists, i < list.count else { return nil }
        return list[i]
    }

    /// The Pokédex number of the Pokémon on the card (nil for trainers, energy and One Piece)
    func dex(_ cardID: String) -> Int? {
        if let d = famous(cardID)?.dex { return d }
        guard let row = file?.cards[Facts.key(cardID)], row.count > 1, row[1] > 0 else { return nil }
        return row[1]
    }

    /// When a set came out, like "January 9, 1999"
    func released(set: String) -> String? {
        guard let text = file?.sets[set], !text.isEmpty else { return nil }
        return Facts.prettyDate(text)
    }

    nonisolated static func prettyDate(_ text: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        guard let date = f.date(from: String(text.prefix(10))) else { return text }
        let out = DateFormatter()
        out.dateStyle = .long
        return out.string(from: date)
    }

    var speciesCount: Int { file?.dex.count ?? 1025 }

    func speciesName(_ n: Int) -> String {
        guard let list = file?.dex, n >= 1, n <= list.count else { return "#\(n)" }
        return list[n - 1].first ?? "#\(n)"
    }

    func speciesEntry(_ n: Int) -> String {
        guard let list = file?.dex, n >= 1, n <= list.count, list[n - 1].count > 1 else { return "" }
        return list[n - 1][1]
    }
}

// MARK: - The fun facts sheet

struct CardFactsView: View {
    let cardID: String
    let name: String
    let set: String
    let year: Int
    let price: Double
    let images: [URL]
    @ObservedObject private var facts = Facts.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 14) {
                        RemoteImage(urls: images)
                            .aspectRatio(63.0 / 88.0, contentMode: .fit)
                            .frame(width: 110)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .shadow(color: .black.opacity(0.5), radius: 8, y: 6)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(name)
                                .font(.system(size: 20, weight: .bold))
                                .fixedSize(horizontal: false, vertical: true)
                            Text(year > 0 ? "\(String(year)) · \(set)" : set)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.soft)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(money(price))
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(Theme.value)
                        }
                    }
                    .padding(.bottom, 4)

                    let famous = facts.famous(cardID)
                    if let story = famous?.story {
                        FactRow(icon: "book.closed.fill", title: "The story", text: story, tint: Theme.gold)
                    }
                    if let sold = famous?.sold {
                        let venue: String = famous?.venue.map { " at \($0)" } ?? ""
                        FactRow(icon: "hammer.fill", title: "Record sale",
                                text: "Sold for \(money(price, cents: false))\(venue) in \(sold).", tint: Theme.gold)
                    }
                    if let artist = facts.artist(cardID) {
                        FactRow(icon: "paintbrush.pointed.fill", title: "Drawn by", text: artist, tint: Color(hex: 0x7aa7ff))
                    }
                    if let date = famous?.released.map(Facts.prettyDate) ?? facts.released(set: set) {
                        FactRow(icon: "calendar", title: "Set came out", text: date, tint: Color(hex: 0x9be38a))
                    }
                    if let n = facts.dex(cardID) {
                        let entry: String = facts.speciesEntry(n)
                        FactRow(icon: "book.fill", title: "Pokédex #\(String(format: "%03d", n)) · \(facts.speciesName(n))",
                                text: entry.isEmpty ? "No Pokédex entry yet." : "\u{201C}\(entry)\u{201D}",
                                tint: Color(hex: 0xff7a7a))
                    }
                    if !facts.ready {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if famous == nil && facts.artist(cardID) == nil && facts.dex(cardID) == nil
                                && facts.released(set: set) == nil {
                        Text("No fun facts for this card yet.")
                            .foregroundStyle(Theme.soft)
                    }
                    Text("Artists and Pokédex entries come from the free Pokémon TCG data and PokeAPI.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.soft.opacity(0.7))
                        .padding(.top, 6)
                }
                .padding(18)
            }
            .background(AppBackground())
            .navigationTitle("Fun facts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct FactRow: View {
    let icon: String
    let title: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(Circle().fill(tint.opacity(0.15)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.soft)
                Text(text)
                    .font(.system(size: 16))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
    }
}
