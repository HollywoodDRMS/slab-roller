import SwiftUI

// The weekly recap: a few swipeable cards about your week, like a year-in-review but every week.
// The journal below notes each pull as it happens (selling a card later doesn't change the recap).

struct RecapCard: Codable, Hashable {
    var name: String
    var set: String
    var game: String
    var imageID: String
    var image: String?
    var number: String = ""
    var price: Double
    var grade: Int?
    /// What the pack cost (0 for Tycoon cards and free packs)
    var cost: Double
    var tier: String

    var images: [URL] {
        game == "pack" ? cardImages(imageID: imageID, imageURL: image, large: true)
            : tycoonImages(image: image ?? "", number: number, name: name, onePiece: game == "onepiece", large: true)
    }
}

struct WeekLog: Codable {
    var packs = 0
    var cards = 0
    var value: Double = 0
    var best: RecapCard?
    var flop: RecapCard?
    /// card key -> Pokédex number counts are worked out later; this keeps the names pulled
    var pokemon: [Int: Int] = [:]
    var pokemonCard: [Int: RecapCard] = [:]
}

@MainActor
final class Journal: ObservableObject {
    static let shared = Journal()

    /// "2026-W50" -> that week's notes
    @Published private(set) var weeks: [String: WeekLog] = [:]
    private let key = "journal-v1"
    private var saveWork: DispatchWorkItem?

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([String: WeekLog].self, from: data) {
            weeks = saved
        }
    }

    private func saveSoon() {
        saveWork?.cancel()
        // keep 10 weeks
        if weeks.count > 10 { for k in weeks.keys.sorted().dropLast(10) { weeks[k] = nil } }
        let snapshot = weeks
        let work = DispatchWorkItem { [key] in
            if let data = try? JSONEncoder().encode(snapshot) { UserDefaults.standard.set(data, forKey: key) }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    func addPacks(_ n: Int) {
        guard n > 0 else { return }
        weeks[Race.week(), default: WeekLog()].packs += n
        saveSoon()
    }

    func add(pulls: [PackPull]) {
        // only brand-new pulls (not cards coming back from a backup)
        let fresh = pulls.filter { $0.date > Date().addingTimeInterval(-600) }
        guard !fresh.isEmpty else { return }
        for p in fresh {
            let cost: Double = Packs.tiers.first(where: { $0.name == p.tier }).map { $0.free ? 0 : $0.price } ?? 0
            note(RecapCard(name: p.name, set: p.set, game: "pack", imageID: p.imageID, image: p.imageURL,
                           number: p.number, price: p.price, grade: p.grade, cost: cost, tier: p.tier),
                 key: Facts.key(p.cardID))
        }
        saveSoon()
    }

    func add(owned: [OwnedCard]) {
        let fresh = owned.filter { $0.date > Date().addingTimeInterval(-600) }
        guard !fresh.isEmpty else { return }
        for c in fresh {
            note(RecapCard(name: c.name, set: c.setName, game: c.game, imageID: String(c.cardID), image: c.image,
                           number: c.number, price: c.price, grade: c.grade, cost: 0, tier: "Tycoon"),
                 key: String(c.cardID))
        }
        saveSoon()
    }

    private func note(_ card: RecapCard, key: String) {
        let week = Race.week()
        var log = weeks[week] ?? WeekLog()
        log.cards += 1
        log.value += card.price
        if card.price > (log.best?.price ?? -1) { log.best = card }
        // the flop: the worst value for money from a pack that cost at least $5
        if card.cost >= 5 {
            let ratio: Double = card.price / card.cost
            let old: Double = log.flop.map { $0.price / max($0.cost, 0.01) } ?? .infinity
            if ratio < old { log.flop = card }
        }
        if let n = Facts.shared.dex(key) {
            log.pokemon[n, default: 0] += 1
            if log.pokemonCard[n] == nil || card.price > (log.pokemonCard[n]?.price ?? 0) { log.pokemonCard[n] = card }
        }
        weeks[week] = log
    }

    /// Screenshot step only: a made-up week so the recap can be filmed
    func demo(pool: PoolStore, force: Bool = false) {
        guard force || weeks[Race.week()] == nil else { return }
        var log = WeekLog()
        log.packs = 23
        let picks = pool.cards.filter { $0.id.hasPrefix("tcg-") }.shuffled().prefix(40)
        for c in picks {
            let r = RecapCard(name: c.name, set: c.set, game: "pack", imageID: c.imageID, image: c.imageURL, number: c.number,
                              price: c.price, grade: c.grade, cost: 24.99, tier: "Ultra Pack")
            log.cards += 1
            log.value += c.price
            if c.price > (log.best?.price ?? -1) { log.best = r }
            if c.price < (log.flop?.price ?? .infinity) { log.flop = r }
        }
        if let pika = pool.cards.first(where: { $0.name.hasPrefix("Pikachu") && $0.id.hasPrefix("tcg-") }) {
            log.pokemon[25] = 4
            log.pokemonCard[25] = RecapCard(name: pika.name, set: pika.set, game: "pack", imageID: pika.imageID,
                                            image: pika.imageURL, price: pika.price, cost: 0, tier: "Basic Pack")
        }
        weeks[Race.week()] = log
        if force { saveSoon() }
    }
}

// MARK: - The recap screen

struct RecapView: View {
    @EnvironmentObject var online: Online
    @EnvironmentObject var pool: PoolStore
    @ObservedObject private var journal = Journal.shared
    @ObservedObject private var album = Album.shared
    @ObservedObject private var facts = Facts.shared
    @ObservedObject private var clock = PlayClock.shared
    @State private var lastWeek = false
    @State private var page = 0

    private var week: String { lastWeek ? Race.lastWeek() : Race.week() }
    private var log: WeekLog { journal.weeks[week] ?? WeekLog() }

    private var dateRange: String {
        let days = PlayClock.daysOf(week: week)
        guard let a = days.first, let b = days.last else { return week }
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return "\(f.string(from: a)) – \(f.string(from: b))"
    }

    /// Pokémon you found for the first time this week
    private var newPokemon: [(Int, AlbumCard)] {
        let days = PlayClock.daysOf(week: week)
        guard let first = days.first, let last = days.last else { return [] }
        let start = Calendar.current.startOfDay(for: first)
        let end = Calendar.current.startOfDay(for: last).addingTimeInterval(86400)
        return album.caught(facts: facts)
            .filter { $0.value.date >= start && $0.value.date < end }
            .sorted { $0.key < $1.key }
            .map { ($0.key, $0.value) }
    }

    var body: some View {
        VStack(spacing: 12) {
            Picker("Week", selection: $lastWeek) {
                Text("This week").tag(false)
                Text("Last week").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            TabView(selection: $page) {
                slides
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
        }
        .padding(.top, 8)
        .background(AppBackground())
        .navigationTitle("Weekly recap")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            clock.flush()
            if UserDefaults.standard.bool(forKey: "demoAlbum") { journal.demo(pool: pool) }
            if UserDefaults.standard.integer(forKey: "autoRecap") > 0 { autoFlip() }
        }
    }

    /// Screenshot step only: turns the pages by itself
    private func autoFlip() {
        for i in 1..<6 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5 * Double(i)) {
                withAnimation { page = i }
            }
        }
    }

    @ViewBuilder
    private var slides: some View {
        RecapSlide(tint: Color(hex: 0x1f9d5a), tag: 0) {
            Text("Your week")
                .font(.system(size: 34, weight: .heavy))
            Text(dateRange).foregroundStyle(Color.white.opacity(0.75))
            VStack(spacing: 14) {
                BigStat(value: "\(log.packs)", label: log.packs == 1 ? "pack opened" : "packs opened")
                BigStat(value: "\(log.cards)", label: log.cards == 1 ? "card pulled" : "cards pulled")
                BigStat(value: money(log.value, cents: false), label: "worth of cards")
            }
            .padding(.top, 20)
        }
        .tag(0)

        RecapSlide(tint: Color(hex: 0xc8961c), tag: 1) {
            Text("Best pull")
                .font(.system(size: 30, weight: .heavy))
            if let best = log.best {
                RecapCardPicture(card: best, width: 190)
                Text(best.name)
                    .font(.system(size: 18, weight: .bold))
                    .multilineTextAlignment(.center)
                Text(money(best.price))
                    .font(.system(size: 34, weight: .heavy))
                    .foregroundStyle(Color(hex: 0xffe07a))
                Text(best.tier == "Tycoon" ? best.set : "from a \(best.tier)")
                    .foregroundStyle(Color.white.opacity(0.75))
            } else {
                EmptyRecap(text: "No pulls yet this week.")
            }
        }
        .tag(1)

        RecapSlide(tint: Color(hex: 0x8a4ae0), tag: 2) {
            Text("Funniest flop")
                .font(.system(size: 30, weight: .heavy))
            if let flop = log.flop {
                RecapCardPicture(card: flop, width: 170)
                Text("You opened a \(money(flop.cost)) \(flop.tier) and got…")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.white.opacity(0.85))
                Text(flop.name)
                    .font(.system(size: 18, weight: .bold))
                    .multilineTextAlignment(.center)
                Text("worth \(money(flop.price))")
                    .font(.system(size: 26, weight: .heavy))
            } else {
                EmptyRecap(text: "No flops this week. Nice!")
            }
        }
        .tag(2)

        RecapSlide(tint: Color(hex: 0xd83a3a), tag: 3) {
            Text("Your Pokémon")
                .font(.system(size: 30, weight: .heavy))
            if let top = log.pokemon.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) {
                if let card = log.pokemonCard[top.key] { RecapCardPicture(card: card, width: 150) }
                Text("Most pulled: \(facts.speciesName(top.key))")
                    .font(.system(size: 20, weight: .bold))
                Text("\(top.value) \(top.value == 1 ? "card" : "cards")")
                    .foregroundStyle(Color.white.opacity(0.8))
            }
            let fresh = newPokemon
            Text(fresh.isEmpty ? "No new Pokédex entries" : "\(fresh.count) new in your Pokédex")
                .font(.system(size: 18, weight: .semibold))
                .padding(.top, 10)
            if !fresh.isEmpty {
                HStack(spacing: 6) {
                    ForEach(fresh.prefix(5), id: \.0) { item in
                        RemoteImage(urls: item.1.smallImages) { Color.white.opacity(0.1) }
                            .aspectRatio(63.0 / 88.0, contentMode: .fit)
                            .frame(width: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
            }
        }
        .tag(3)

        RecapSlide(tint: Color(hex: 0x2f6fe0), tag: 4) {
            Text("Weekly race")
                .font(.system(size: 30, weight: .heavy))
            raceBoard
        }
        .tag(4)

        RecapSlide(tint: Color(hex: 0x14806e), tag: 5) {
            Text("Time played")
                .font(.system(size: 30, weight: .heavy))
            Text(PlayClock.words(clock.seconds(week: week)))
                .font(.system(size: 44, weight: .heavy))
                .monospacedDigit()
            HStack(alignment: .bottom, spacing: 8) {
                let days = PlayClock.daysOf(week: week)
                let secs = days.map { clock.seconds(on: $0) }
                let top = max(secs.max() ?? 1, 60)
                ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.white.opacity(0.85))
                            .frame(width: 26, height: max(3, 120 * secs[i] / top))
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
            }
            .frame(height: 150, alignment: .bottom)
            .padding(.top, 10)
        }
        .tag(5)
    }

    @ViewBuilder
    private var raceBoard: some View {
        if let me = online.me {
            let rows: [(String, Double)] = ([me] + online.friends).map { p in
                (p.id == me.id ? "You" : p.username, lastWeek ? (Race.lastGain(p) ?? 0) : Race.gain(p))
            }.sorted { $0.1 > $1.1 }
            VStack(spacing: 10) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    HStack {
                        Image(systemName: i == 0 ? "crown.fill" : "\(i + 1).circle")
                            .foregroundStyle(i == 0 ? Color(hex: 0xffe07a) : Color.white.opacity(0.7))
                            .frame(width: 28)
                        Text(row.0)
                            .font(.system(size: 18, weight: i == 0 ? .bold : .regular))
                        Spacer()
                        Text((row.1 >= 0 ? "+" : "") + money(row.1, cents: false))
                            .font(.system(size: 18, weight: .bold))
                            .monospacedDigit()
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(i == 0 ? 0.18 : 0.08)))
                }
            }
            .padding(.top, 10)
            if let first = rows.first {
                Text(rows.count < 2 ? "Add a friend to race each other." :
                        (first.0 == "You" ? "You won the week!" : "\(first.0) is ahead this week."))
                    .font(.system(size: 17, weight: .semibold))
                    .padding(.top, 8)
            }
        } else {
            EmptyRecap(text: "Sign in on the Friends tab to race your friends each week.")
        }
    }
}

private struct RecapSlide<Content: View>: View {
    let tint: Color
    let tag: Int
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 10) {
            content()
        }
        .foregroundStyle(Color.white)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 26)
                .fill(LinearGradient(colors: [tint, tint.opacity(0.55), Color(hex: 0x0b1411)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.white.opacity(0.12), lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.bottom, 40)
    }
}

private struct BigStat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.system(size: 46, weight: .heavy))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(label)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.8))
        }
    }
}

private struct RecapCardPicture: View {
    let card: RecapCard
    let width: CGFloat

    var body: some View {
        RemoteImage(urls: card.images)
            .aspectRatio(63.0 / 88.0, contentMode: .fit)
            .frame(width: width)
            .clipShape(RoundedRectangle(cornerRadius: width * 0.045))
            .shadow(color: .black.opacity(0.45), radius: 14, y: 10)
            .padding(.vertical, 6)
    }
}

private struct EmptyRecap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 17))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.white.opacity(0.8))
            .padding(.top, 30)
    }
}
