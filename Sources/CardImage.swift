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

    var body: some View {
        RemoteImage(urls: cardImages(imageID: card.id, imageURL: nil, large: true)) {
            StandInCard(card: card)
        }
        .aspectRatio(63.0 / 88.0, contentMode: .fit)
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

/// The card back designs you can pick in More (all original, not the official back)
enum CardBackStyle: String, CaseIterable, Identifiable {
    case classic, pink, gold, midnight, rainbow, forest
    // earned ones: set badges and the holiday advent calendar
    case collector, master, champion, holiday

    var id: String { rawValue }

    /// Earned backs stay locked until you meet their goal
    var goal: String? {
        switch self {
        case .collector: return "Get 3 sets to 50%"
        case .master: return "Finish any set"
        case .champion: return "Finish 3 sets"
        case .holiday: return "Open Dec 25 on the advent calendar"
        default: return nil
        }
    }

    var unlocked: Bool { goal == nil || CardBackStyle.earned.contains(rawValue) }

    static var earned: Set<String> { Set(UserDefaults.standard.stringArray(forKey: "backs-unlocked") ?? []) }

    /// Unlocks an earned back; true if it's new
    @discardableResult
    static func unlock(_ style: CardBackStyle) -> Bool {
        var have = earned
        guard !have.contains(style.rawValue) else { return false }
        have.insert(style.rawValue)
        UserDefaults.standard.set(Array(have).sorted(), forKey: "backs-unlocked")
        return true
    }

    var title: String {
        switch self {
        case .classic: return "Classic blue"
        case .pink: return "Pink hearts"
        case .gold: return "Gold rush"
        case .midnight: return "Midnight"
        case .rainbow: return "Holo rainbow"
        case .forest: return "Slab green"
        case .collector: return "Collector"
        case .master: return "Master Set"
        case .champion: return "Champion"
        case .holiday: return "Holiday"
        }
    }

    static var current: CardBackStyle {
        CardBackStyle(rawValue: UserDefaults.standard.string(forKey: "cardBack") ?? "") ?? .classic
    }
}

/// An original card back design (not the official one), in the style picked in More
struct CardBack: View {
    @AppStorage("cardBack") private var chosen = CardBackStyle.classic.rawValue
    /// Set to show one style no matter what's picked (the picker uses this)
    var style: CardBackStyle? = nil

    var body: some View {
        let look: CardBackStyle = style ?? CardBackStyle(rawValue: chosen) ?? .classic
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                switch look {
                case .classic: classic(w)
                case .pink: pink(w)
                case .gold: gold(w)
                case .midnight: midnight(w)
                case .rainbow: rainbow(w)
                case .forest: forest(w)
                case .collector: collector(w)
                case .master: master(w)
                case .champion: champion(w)
                case .holiday: holiday(w)
                }
            }
        }
        .aspectRatio(63.0 / 88.0, contentMode: .fit)
    }

    private func plate(_ w: CGFloat, edge: Color, inner: [Color]) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: w * 0.05).fill(edge)
            RoundedRectangle(cornerRadius: w * 0.03)
                .fill(RadialGradient(colors: inner, center: .center, startRadius: 0, endRadius: w * 0.7))
                .padding(w * 0.05)
        }
    }

    @ViewBuilder private func classic(_ w: CGFloat) -> some View {
        plate(w, edge: Color(hex: 0x2b4fa8),
              inner: [Color(hex: 0x3a6bd8), Color(hex: 0x1c3c8f), Color(hex: 0x2a55b8), Color(hex: 0x152d70)])
        Circle()
            .stroke(Color(hex: 0xf1c83b), lineWidth: w * 0.035)
            .frame(width: w * 0.42)
            .shadow(color: Color(hex: 0xf1c83b).opacity(0.6), radius: w * 0.06)
        Circle()
            .stroke(Color(hex: 0x1a347e), lineWidth: w * 0.04)
            .frame(width: w * 0.52)
    }

    @ViewBuilder private func pink(_ w: CGFloat) -> some View {
        plate(w, edge: Color(hex: 0xe86aa6),
              inner: [Color(hex: 0xffb3d6), Color(hex: 0xf06ba8), Color(hex: 0xd94b8f), Color(hex: 0xb83273)])
        ForEach(0..<6, id: \.self) { i in
            Image(systemName: "heart.fill")
                .font(.system(size: w * 0.08))
                .foregroundStyle(Color.white.opacity(0.22))
                .offset(x: w * 0.3 * cos(Double(i) * .pi / 3), y: w * 0.42 * sin(Double(i) * .pi / 3))
        }
        Image(systemName: "heart.fill")
            .font(.system(size: w * 0.34))
            .foregroundStyle(Color.white)
            .shadow(color: Color(hex: 0xff3d8b).opacity(0.8), radius: w * 0.05)
    }

    @ViewBuilder private func gold(_ w: CGFloat) -> some View {
        plate(w, edge: Color(hex: 0xb8860b),
              inner: [Color(hex: 0xfff1b0), Color(hex: 0xf0c94a), Color(hex: 0xc9971c), Color(hex: 0x8a6410)])
        Image(systemName: "star.fill")
            .font(.system(size: w * 0.38))
            .foregroundStyle(LinearGradient(colors: [Color.white, Color(hex: 0xffe27a)], startPoint: .top, endPoint: .bottom))
            .shadow(color: Color(hex: 0x7a5200).opacity(0.6), radius: w * 0.03, y: w * 0.01)
        RoundedRectangle(cornerRadius: w * 0.02)
            .stroke(Color.white.opacity(0.55), lineWidth: w * 0.012)
            .padding(w * 0.1)
    }

    @ViewBuilder private func midnight(_ w: CGFloat) -> some View {
        plate(w, edge: Color(hex: 0x141a33),
              inner: [Color(hex: 0x2c3570), Color(hex: 0x161c44), Color(hex: 0x0b0f26), Color(hex: 0x05070f)])
        ForEach(0..<14, id: \.self) { i in
            let x: Double = Double((i * 37) % 100) / 100 - 0.5
            let y: Double = Double((i * 61 + 17) % 100) / 100 - 0.5
            Circle()
                .fill(Color.white.opacity(0.5 + 0.4 * Double(i % 3) / 2))
                .frame(width: w * (i % 4 == 0 ? 0.025 : 0.014))
                .offset(x: w * 0.78 * x, y: w * 1.15 * y)
        }
        Image(systemName: "moon.fill")
            .font(.system(size: w * 0.32))
            .foregroundStyle(Color(hex: 0xf4e7b0))
            .shadow(color: Color(hex: 0xf4e7b0).opacity(0.6), radius: w * 0.07)
    }

    @ViewBuilder private func rainbow(_ w: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: w * 0.05).fill(Color(hex: 0xdcdce6))
        RoundedRectangle(cornerRadius: w * 0.03)
            .fill(AngularGradient(colors: [Color(hex: 0xff6b9a), Color(hex: 0xffd36b), Color(hex: 0x7cf2a0),
                                           Color(hex: 0x6bc8ff), Color(hex: 0xb07bff), Color(hex: 0xff6b9a)],
                                  center: .center))
            .padding(w * 0.05)
        RoundedRectangle(cornerRadius: w * 0.03)
            .fill(LinearGradient(colors: [Color.white.opacity(0.45), Color.clear, Color.white.opacity(0.3)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .padding(w * 0.05)
        Circle()
            .stroke(Color.white, lineWidth: w * 0.04)
            .frame(width: w * 0.44)
        Circle()
            .fill(Color.white.opacity(0.9))
            .frame(width: w * 0.12)
    }

    @ViewBuilder private func collector(_ w: CGFloat) -> some View {
        plate(w, edge: Color(hex: 0x8a5a2b),
              inner: [Color(hex: 0xe3a869), Color(hex: 0xb8743a), Color(hex: 0x8f5626), Color(hex: 0x5e3515)])
        ForEach(0..<3, id: \.self) { i in
            RoundedRectangle(cornerRadius: w * 0.02)
                .fill(Color.white.opacity(0.18 + Double(i) * 0.12))
                .frame(width: w * 0.3, height: w * 0.42)
                .rotationEffect(.degrees(Double(i - 1) * 14))
                .offset(x: CGFloat(i - 1) * w * 0.1)
        }
        Image(systemName: "medal.fill")
            .font(.system(size: w * 0.2))
            .foregroundStyle(Color.white)
            .offset(y: w * 0.36)
    }

    @ViewBuilder private func master(_ w: CGFloat) -> some View {
        plate(w, edge: Color(hex: 0x5f6b78),
              inner: [Color(hex: 0xf2f5f8), Color(hex: 0xc2ccd6), Color(hex: 0x8d99a6), Color(hex: 0x5b6672)])
        ForEach(0..<9, id: \.self) { i in
            RoundedRectangle(cornerRadius: w * 0.01)
                .stroke(Color.white.opacity(0.7), lineWidth: w * 0.01)
                .frame(width: w * 0.17, height: w * 0.23)
                .offset(x: CGFloat(i % 3 - 1) * w * 0.21, y: CGFloat(i / 3 - 1) * w * 0.27)
        }
        Image(systemName: "checkmark.seal.fill")
            .font(.system(size: w * 0.3))
            .foregroundStyle(Color(hex: 0x2c3e50))
            .shadow(color: .white.opacity(0.8), radius: w * 0.02)
    }

    @ViewBuilder private func champion(_ w: CGFloat) -> some View {
        plate(w, edge: Color(hex: 0x4b1d6e),
              inner: [Color(hex: 0xc58bff), Color(hex: 0x8a3fd1), Color(hex: 0x5f1f9c), Color(hex: 0x330c5e)])
        ForEach(0..<12, id: \.self) { i in
            Rectangle()
                .fill(Color(hex: 0xffd76b).opacity(0.25))
                .frame(width: w * 0.02, height: w * 0.9)
                .rotationEffect(.degrees(Double(i) * 15))
        }
        Image(systemName: "crown.fill")
            .font(.system(size: w * 0.32))
            .foregroundStyle(LinearGradient(colors: [Color(hex: 0xfff1a8), Color(hex: 0xe0a91f)], startPoint: .top, endPoint: .bottom))
            .shadow(color: Color(hex: 0xffd76b).opacity(0.7), radius: w * 0.06)
    }

    @ViewBuilder private func holiday(_ w: CGFloat) -> some View {
        plate(w, edge: Color(hex: 0x0f4d2c),
              inner: [Color(hex: 0xd83a3a), Color(hex: 0xb02525), Color(hex: 0x8a1a1a), Color(hex: 0x5c0f0f)])
        ForEach(0..<16, id: \.self) { i in
            Image(systemName: "snowflake")
                .font(.system(size: w * (i % 3 == 0 ? 0.08 : 0.05)))
                .foregroundStyle(Color.white.opacity(0.55))
                .offset(x: w * 0.75 * (Double((i * 37) % 100) / 100 - 0.5), y: w * 1.15 * (Double((i * 61 + 13) % 100) / 100 - 0.5))
        }
        Rectangle().fill(Color(hex: 0x1f8a4c)).frame(width: w * 0.12)
        Rectangle().fill(Color(hex: 0x1f8a4c)).frame(height: w * 0.12)
        Image(systemName: "star.fill")
            .font(.system(size: w * 0.26))
            .foregroundStyle(Color(hex: 0xffd76b))
            .shadow(color: Color(hex: 0xffd76b).opacity(0.8), radius: w * 0.06)
    }

    @ViewBuilder private func forest(_ w: CGFloat) -> some View {
        plate(w, edge: Color(hex: 0x123d2a),
              inner: [Color(hex: 0x2fd081), Color(hex: 0x1f9d5a), Color(hex: 0x146b3f), Color(hex: 0x0b3a22)])
        RoundedRectangle(cornerRadius: w * 0.04)
            .stroke(Color.white.opacity(0.85), lineWidth: w * 0.03)
            .frame(width: w * 0.42, height: w * 0.6)
        RoundedRectangle(cornerRadius: w * 0.015)
            .fill(Color.white.opacity(0.85))
            .frame(width: w * 0.3, height: w * 0.07)
            .offset(y: -w * 0.2)
    }
}

/// Pick the back of your cards (More > Card backs)
struct CardBackPicker: View {
    @AppStorage("cardBack") private var chosen = CardBackStyle.classic.rawValue
    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Shows when a card is flipped over, and while a picture loads.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.soft)
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(CardBackStyle.allCases) { style in
                        Button {
                            guard style.unlocked else { Haptics.notify(.warning); return }
                            chosen = style.rawValue
                            Haptics.select()
                        } label: {
                            VStack(spacing: 6) {
                                CardBack(style: style)
                                    .saturation(style.unlocked ? 1 : 0.1)
                                    .opacity(style.unlocked ? 1 : 0.45)
                                    .overlay {
                                        if !style.unlocked {
                                            Image(systemName: "lock.fill")
                                                .font(.system(size: 22, weight: .bold))
                                                .foregroundStyle(.white)
                                                .shadow(radius: 4)
                                        }
                                    }
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(chosen == style.rawValue ? Theme.accentText : Color.clear, lineWidth: 3)
                                            .padding(-4)
                                    )
                                    .shadow(color: .black.opacity(0.4), radius: 6, y: 4)
                                Text(style.title)
                                    .font(.system(size: 12, weight: chosen == style.rawValue ? .bold : .regular))
                                    .foregroundStyle(chosen == style.rawValue ? Theme.accentText : Color.white)
                                if let goal = style.goal, !style.unlocked {
                                    Text(goal)
                                        .font(.system(size: 10))
                                        .foregroundStyle(Theme.soft)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2, reservesSpace: true)
                                }
                            }
                        }
                        .buttonStyle(.springy)
                    }
                }
                .padding(.top, 4)
                HStack {
                    Spacer()
                    PullTiltBack(width: 170)
                    Spacer()
                }
                .padding(.top, 10)
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle("Card backs")
    }
}

/// A card shown back-side up that you can tilt, to try the chosen back
private struct PullTiltBack: View {
    let width: CGFloat

    var body: some View {
        TiltView(width: width, aspect: 63.0 / 88.0, thickness: 2, corner: width * 0.045,
                 edge: Color(hex: 0xdedbd2), startFlipped: true) {
            CardBack().frame(width: width, height: width / (63.0 / 88.0))
        } back: {
            CardBack().frame(width: width, height: width / (63.0 / 88.0))
        }
        .frame(height: width / (63.0 / 88.0) + 30)
    }
}
