import SwiftUI

/// Finds each card's picture in the free Pokémon TCG API and remembers it
actor ImageResolver {
    static let shared = ImageResolver()

    private var cache: [String: URL] = [:]
    private let defaultsKey = "card-image-urls"

    private struct One: Decodable { let data: APICard }
    private struct Many: Decodable { let data: [APICard] }
    private struct APICard: Decodable {
        let id: String
        let set: APISet
        let images: Images
    }
    private struct APISet: Decodable { let name: String }
    private struct Images: Decodable {
        let small: String
        let large: String
    }

    init() {
        if let saved = UserDefaults.standard.dictionary(forKey: "card-image-urls") as? [String: String] {
            for (key, value) in saved {
                if let url = URL(string: value) { cache[key] = url }
            }
        }
    }

    func url(for card: Card) async -> URL? {
        if let known = cache[card.id] { return known }
        var found = await direct(card)
        if found == nil { found = await fetchByID(card.id) }
        if found == nil { found = await search(card) }
        if let found {
            cache[card.id] = found
            let strings = cache.mapValues { $0.absoluteString }
            UserDefaults.standard.set(strings, forKey: defaultsKey)
        }
        return found
    }

    /// Loads every card's picture once so rolls show up instantly later
    func prefetchAll() async {
        for card in Catalog.cards {
            if let url = await url(for: card) {
                _ = try? await URLSession.shared.data(from: url)
            }
        }
    }

    /// Fast path: card pictures live at images.pokemontcg.io/<set>/<number>_hires.png
    private func direct(_ card: Card) async -> URL? {
        let setID = card.id.split(separator: "-").dropLast().joined(separator: "-")
        guard let url = URL(string: "https://images.pokemontcg.io/\(setID)/\(card.number)_hires.png") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 15
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return url
    }

    private func fetchByID(_ id: String) async -> URL? {
        guard let url = URL(string: "https://api.pokemontcg.io/v2/cards/\(id)") else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let one = try? JSONDecoder().decode(One.self, from: data) else { return nil }
        return URL(string: one.data.images.large)
    }

    /// Backup: search by first word of the name + card number, then pick the right set
    private func search(_ card: Card) async -> URL? {
        let firstWord = card.name.split(separator: " ").first.map(String.init) ?? card.name
        var parts = URLComponents(string: "https://api.pokemontcg.io/v2/cards")
        parts?.queryItems = [URLQueryItem(name: "q", value: "name:\(firstWord)* number:\(card.number)")]
        guard let url = parts?.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let many = try? JSONDecoder().decode(Many.self, from: data) else { return nil }
        let hint = Catalog.setHint(card)
        let exact = many.data.first { $0.set.name.lowercased() == hint }
        let close = many.data.first { $0.set.name.lowercased().contains(hint) }
        guard let pick = exact ?? close else { return nil }
        return URL(string: pick.images.large)
    }
}

/// The real card picture, with a coloured stand-in underneath while it loads (or if it can't)
struct CardImage: View {
    let card: Card
    @State private var url: URL?

    var body: some View {
        ZStack {
            StandInCard(card: card)
            if let url {
                AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.2))) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    }
                }
            }
        }
        .aspectRatio(63.0 / 88.0, contentMode: .fit)
        .task(id: card.id) {
            url = await ImageResolver.shared.url(for: card)
        }
    }
}

struct StandInCard: View {
    let card: Card

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                RoundedRectangle(cornerRadius: w * 0.05).fill(card.type.light)
                RoundedRectangle(cornerRadius: w * 0.03).fill(card.type.main).padding(w * 0.04)
                VStack(spacing: w * 0.04) {
                    Text(card.name)
                        .font(.system(size: max(8, w * 0.08), weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Image(systemName: card.type.symbol)
                        .font(.system(size: w * 0.3))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(maxHeight: .infinity)
                    Text(card.set)
                        .font(.system(size: max(6, w * 0.06)))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                }
                .padding(w * 0.1)
            }
        }
        .aspectRatio(63.0 / 88.0, contentMode: .fit)
    }
}

/// An original card back design (not the official one)
struct CardBack: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                RoundedRectangle(cornerRadius: w * 0.05).fill(Color(hex: 0x2b4fa8))
                RoundedRectangle(cornerRadius: w * 0.03)
                    .fill(RadialGradient(
                        colors: [Color(hex: 0x3a6bd8), Color(hex: 0x1c3c8f), Color(hex: 0x2a55b8), Color(hex: 0x152d70)],
                        center: .center, startRadius: 0, endRadius: w * 0.7))
                    .padding(w * 0.05)
                Circle()
                    .stroke(Color(hex: 0xf1c83b), lineWidth: w * 0.035)
                    .frame(width: w * 0.42)
                    .shadow(color: Color(hex: 0xf1c83b).opacity(0.6), radius: w * 0.06)
                Circle()
                    .stroke(Color(hex: 0x1a347e), lineWidth: w * 0.04)
                    .frame(width: w * 0.52)
            }
        }
        .aspectRatio(63.0 / 88.0, contentMode: .fit)
    }
}
