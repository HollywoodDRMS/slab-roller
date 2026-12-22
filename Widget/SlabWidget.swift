import WidgetKit
import SwiftUI
import AppIntents

// Slab Roller's Home Screen widgets:
// - Card of the day: the same famous or expensive card as in the app
// - Player's pull: anyone's newest or best pull (yours, your wife's...). Hold the widget > Edit Widget to pick the player.

@main
struct SlabWidgets: WidgetBundle {
    var body: some Widget {
        CardOfDayWidget()
        PlayerPullWidget()
    }
}

// MARK: - Look

private let base = Color(red: 0.03, green: 0.03, blue: 0.05)
private let accent = Color(red: 0.39, green: 0.38, blue: 0.95)
private let valueGreen = Color(red: 0.18, green: 0.85, blue: 0.65)
private let gold = Color(red: 1.0, green: 0.71, blue: 0.28)

private func widgetMoney(_ v: Double) -> String {
    let f = NumberFormatter()
    f.numberStyle = .currency
    f.locale = Locale(identifier: "en_US")
    f.maximumFractionDigits = v >= 1000 ? 0 : 2
    return f.string(from: NSNumber(value: v)) ?? "$\(v)"
}

private func loadPicture(_ url: URL?) async -> UIImage? {
    guard let url else { return nil }
    var request = URLRequest(url: url)
    request.timeoutInterval = 12
    guard let (data, response) = try? await URLSession.shared.data(for: request),
          (response as? HTTPURLResponse)?.statusCode == 200, let img = UIImage(data: data) else { return nil }
    // keep it small: widgets have little memory
    let maxSide: CGFloat = 420
    let scale = min(1, maxSide / max(img.size.width, img.size.height))
    if scale >= 1 { return img }
    let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
    return UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
}

private struct CardPicture: View {
    let image: UIImage?
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08))
                    .overlay(Image(systemName: "rectangle.portrait").foregroundStyle(Color.white.opacity(0.3)))
                    .aspectRatio(63.0 / 88.0, contentMode: .fit)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: .black.opacity(0.5), radius: 6, y: 4)
    }
}

private struct Background: View {
    var body: some View {
        ZStack {
            base
            RadialGradient(colors: [accent.opacity(0.5), .clear], center: .topLeading, startRadius: 0, endRadius: 220)
            RadialGradient(colors: [valueGreen.opacity(0.28), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 200)
        }
    }
}

// MARK: - Card of the day

struct DailyEntry: TimelineEntry {
    let date: Date
    let card: DailyCard?
    let picture: UIImage?
}

struct DailyProvider: TimelineProvider {
    func placeholder(in context: Context) -> DailyEntry { DailyEntry(date: Date(), card: nil, picture: nil) }

    func getSnapshot(in context: Context, completion: @escaping (DailyEntry) -> Void) {
        Task { completion(await entry()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DailyEntry>) -> Void) {
        Task {
            let e = await entry()
            // a new card every day: refresh just after midnight (New York time)
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
            let tomorrow = cal.startOfDay(for: Date().addingTimeInterval(86400)).addingTimeInterval(120)
            completion(Timeline(entries: [e], policy: .after(tomorrow)))
        }
    }

    private func entry() async -> DailyEntry {
        guard let list = await CardOfDay.load(), let card = CardOfDay.pick(list) else {
            return DailyEntry(date: Date(), card: nil, picture: nil)
        }
        var picture: UIImage?
        if let name = card.bundledName, let url = Bundle.main.url(forResource: name, withExtension: "jpg") {
            picture = UIImage(contentsOfFile: url.path)
        }
        if picture == nil { picture = await loadPicture(card.smallWebImage) }
        return DailyEntry(date: Date(), card: card, picture: picture)
    }
}

struct DailyWidgetView: View {
    let entry: DailyEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .systemSmall {
                VStack(spacing: 4) {
                    HStack(spacing: 3) {
                        Image(systemName: "star.fill").font(.system(size: 9))
                        Text("CARD OF THE DAY").font(.system(size: 9, weight: .heavy)).lineLimit(1)
                    }
                    .foregroundStyle(gold)
                    CardPicture(image: entry.picture)
                    Text(entry.card.map { widgetMoney($0.price) } ?? "–")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(valueGreen)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            } else {
                HStack(spacing: 12) {
                    CardPicture(image: entry.picture)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill").font(.system(size: 10))
                            Text("CARD OF THE DAY").font(.system(size: 10, weight: .heavy))
                        }
                        .foregroundStyle(gold)
                        Text(entry.card?.name ?? "Opening Slab Roller…")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                        Text(entry.card.map { $0.year > 0 ? "\(String($0.year)) · \($0.set)" : $0.set } ?? "")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.65))
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text(entry.card.map { widgetMoney($0.price) } ?? "")
                            .font(.system(size: 22, weight: .heavy))
                            .foregroundStyle(valueGreen)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if let fact = entry.card?.story ?? entry.card?.artist.map({ "Drawn by \($0)" }) {
                            Text(fact)
                                .font(.system(size: 10))
                                .foregroundStyle(Color.white.opacity(0.7))
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .containerBackground(for: .widget) { Background() }
    }
}

struct CardOfDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CardOfDay", provider: DailyProvider()) { entry in
            DailyWidgetView(entry: entry)
        }
        .configurationDisplayName("Card of the day")
        .description("A famous or expensive Pokémon card every day.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - A player's pull

enum PullKind: String, AppEnum {
    case latest, best

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Which pull"
    static var caseDisplayRepresentations: [PullKind: DisplayRepresentation] = [
        .latest: "Newest pull",
        .best: "Best pull",
    ]
}

struct PlayerIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Player's pull"
    static var description = IntentDescription("Shows a Slab Roller player's newest or best pull.")

    @Parameter(title: "Player's username")
    var username: String?

    @Parameter(title: "Show", default: .latest)
    var kind: PullKind
}

struct PlayerEntry: TimelineEntry {
    let date: Date
    let username: String?
    let kind: PullKind
    let pull: PullStamp?
    let picture: UIImage?
    let note: String?
}

struct PlayerProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PlayerEntry {
        PlayerEntry(date: Date(), username: "Player", kind: .latest, pull: nil, picture: nil, note: nil)
    }

    func snapshot(for configuration: PlayerIntent, in context: Context) async -> PlayerEntry {
        await entry(configuration)
    }

    func timeline(for configuration: PlayerIntent, in context: Context) async -> Timeline<PlayerEntry> {
        let e = await entry(configuration)
        return Timeline(entries: [e], policy: .after(Date().addingTimeInterval(30 * 60)))
    }

    private func entry(_ c: PlayerIntent) async -> PlayerEntry {
        let name = (c.username ?? "").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else {
            return PlayerEntry(date: Date(), username: nil, kind: c.kind, pull: nil, picture: nil,
                               note: "Hold this widget, tap Edit Widget and type a username.")
        }
        guard !OnlineConfig.url.isEmpty, let encoded = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: OnlineConfig.url + "/rest/v1/players?username=ilike.\(encoded)&select=username,latest_pull,best_pull&limit=1") else {
            return PlayerEntry(date: Date(), username: name, kind: c.kind, pull: nil, picture: nil, note: "Online play isn't on.")
        }
        var request = URLRequest(url: url)
        request.setValue(OnlineConfig.key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer " + OnlineConfig.key, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 12
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let player = (try? JSONDecoder().decode([WidgetPlayer].self, from: data))?.first else {
            return PlayerEntry(date: Date(), username: name, kind: c.kind, pull: nil, picture: nil,
                               note: "Couldn't find \(name).")
        }
        let pull = c.kind == .best ? player.best_pull : player.latest_pull
        let picture = await loadPicture(pull.flatMap { URL(string: $0.image.replacingOccurrences(of: "_200w", with: "_in_1000x1000")) })
        return PlayerEntry(date: Date(), username: player.username, kind: c.kind, pull: pull, picture: picture,
                           note: pull == nil ? "\(player.username) hasn't pulled anything yet." : nil)
    }
}

struct PlayerWidgetView: View {
    let entry: PlayerEntry
    @Environment(\.widgetFamily) private var family

    private var heading: String {
        guard let u = entry.username else { return "PLAYER'S PULL" }
        return (entry.kind == .best ? "\(u)'s best" : "\(u)'s newest").uppercased()
    }

    var body: some View {
        Group {
            if let pull = entry.pull {
                if family == .systemSmall {
                    VStack(spacing: 4) {
                        Text(heading).font(.system(size: 9, weight: .heavy)).foregroundStyle(gold).lineLimit(1)
                        CardPicture(image: entry.picture)
                        Text(widgetMoney(pull.price)).font(.system(size: 15, weight: .heavy)).foregroundStyle(valueGreen)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                } else {
                    HStack(spacing: 12) {
                        CardPicture(image: entry.picture)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(heading).font(.system(size: 10, weight: .heavy)).foregroundStyle(gold).lineLimit(1)
                            Text(pull.name).font(.system(size: 15, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                            Text(pull.set).font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.65)).lineLimit(1)
                            Spacer(minLength: 2)
                            HStack(spacing: 6) {
                                Text(widgetMoney(pull.price)).font(.system(size: 22, weight: .heavy)).foregroundStyle(valueGreen)
                                    .lineLimit(1).minimumScaleFactor(0.6)
                                if let g = pull.grade {
                                    Text("PSA \(g)").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Capsule().fill(Color(red: 0.83, green: 0.17, blue: 0.17)))
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "person.crop.square.badge.camera").font(.system(size: 26)).foregroundStyle(gold)
                    Text(heading).font(.system(size: 10, weight: .heavy)).foregroundStyle(gold)
                    Text(entry.note ?? "").font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
            }
        }
        .containerBackground(for: .widget) { Background() }
    }
}

struct PlayerPullWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "PlayerPull", intent: PlayerIntent.self, provider: PlayerProvider()) { entry in
            PlayerWidgetView(entry: entry)
        }
        .configurationDisplayName("Player's pull")
        .description("Your newest or best pull, or a friend's. Hold the widget and tap Edit Widget to pick the player.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
