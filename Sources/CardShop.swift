import SwiftUI

// Your own card shop (Tycoon). Put cards from your Tycoon collection in the display case,
// pick how much over market you charge, and customers walk in and buy them over time.
// Some walk-ins want to sell you a card instead. Sales give shop XP; levels add case
// slots and bring richer customers. Customers keep coming while the app is closed
// (up to 3 hours' worth).

struct ShopLog: Codable, Identifiable, Hashable {
    let id: UUID
    let date: Date
    let text: String
    let amount: Double     // + money in, - money out, 0 nothing changed hands
}

struct ShopOffer: Codable, Identifiable, Hashable {
    var id: UUID { card.id }
    let card: OwnedCard
    let ask: Double
    let expires: Date
}

/// What happened since the last time the shop was checked
struct ShopSummary: Equatable {
    var visitors = 0
    var sold = 0
    var money: Double = 0
    var offers = 0
}

@MainActor
final class CardShop: ObservableObject {
    @Published var listed: [UUID] = [] { didSet { save() } }
    @Published var markup: Double = 0.15 { didSet { save() } }
    @Published private(set) var xp: Double = 0 { didSet { save() } }
    @Published private(set) var sales = 0 { didSet { save() } }
    @Published private(set) var revenue: Double = 0 { didSet { save() } }
    @Published private(set) var visitors = 0 { didSet { save() } }
    @Published private(set) var log: [ShopLog] = [] { didSet { save() } }
    @Published var offers: [ShopOffer] = [] { didSet { save() } }
    /// Set by tick(); the view shows it as a "while you were away" note
    @Published var away: ShopSummary?

    private var lastTick = Date()
    private var pending: Double = 0
    private var loading = true

    private struct Saved: Codable {
        var listed: [UUID]
        var markup: Double
        var xp: Double
        var sales: Int
        var revenue: Double
        var visitors: Int
        var log: [ShopLog]
        var offers: [ShopOffer]
        var lastTick: Date
        var pending: Double
    }

    private var file: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("shop.json")
    }

    init() {
        if let data = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Saved.self, from: data) {
            listed = s.listed; markup = s.markup; xp = s.xp; sales = s.sales; revenue = s.revenue
            visitors = s.visitors; log = s.log; offers = s.offers; lastTick = s.lastTick; pending = s.pending
        }
        loading = false
    }

    private func save() {
        guard !loading else { return }
        let s = Saved(listed: listed, markup: markup, xp: xp, sales: sales, revenue: revenue, visitors: visitors,
                      log: log, offers: offers, lastTick: lastTick, pending: pending)
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: file, options: .atomic) }
        // Mirrors for achievements
        UserDefaults.standard.set(sales, forKey: "shopSales")
        UserDefaults.standard.set(level, forKey: "shopLevel")
    }

    // MARK: levels

    /// Total XP needed to reach a level
    static func xpFor(level: Int) -> Double { level <= 1 ? 0 : 40 * pow(Double(level - 1), 1.7) }

    var level: Int {
        var l = 1
        while xp >= CardShop.xpFor(level: l + 1) && l < 50 { l += 1 }
        return l
    }

    /// 0...1 progress to the next level
    var levelProgress: Double {
        let a = CardShop.xpFor(level: level), b = CardShop.xpFor(level: level + 1)
        return b > a ? min(1, max(0, (xp - a) / (b - a))) : 1
    }

    var slots: Int { min(24, 3 + level) }
    /// Seconds between walk-ins
    var interval: Double { max(8, 40 / (1 + 0.12 * Double(level - 1))) }
    /// The richest customers' budget
    var budgetTop: Double { 25 * pow(1.35, Double(level - 1)) }

    static let maxAway: Double = 3 * 3600

    // MARK: case

    func caseCards(_ tycoon: TycoonStore) -> [OwnedCard] {
        listed.compactMap { id in tycoon.cards.first { $0.id == id } }
    }

    func ask(for card: OwnedCard) -> Double { max(0.25, (card.price * (1 + markup) * 100).rounded() / 100) }

    func list(_ card: OwnedCard) {
        guard listed.count < slots, !listed.contains(card.id) else { return }
        listed.append(card.id)
    }

    func unlist(_ card: OwnedCard) { listed.removeAll { $0 == card.id } }

    /// Cards you could put in the case: not already there and not away at the grader
    func stockable(_ tycoon: TycoonStore) -> [OwnedCard] {
        let away = Set(tycoon.grading.map { $0.card.id })
        return tycoon.cards.filter { !listed.contains($0.id) && !away.contains($0.id) }.sorted { $0.price > $1.price }
    }

    // MARK: customers

    /// Lets the clock run: customers who came in since last time buy or leave.
    /// Returns what happened, so the view can show it.
    @discardableResult
    func tick(_ tycoon: TycoonStore, data: TycoonData, now: Date = Date()) -> ShopSummary {
        // Drop cards that were sold, graded or traded somewhere else
        let have = Set(tycoon.cards.map { $0.id })
        let away = Set(tycoon.grading.map { $0.card.id })
        let cleaned = listed.filter { have.contains($0) && !away.contains($0) }
        if cleaned != listed { listed = cleaned }
        offers.removeAll { $0.expires < now }

        let elapsed = min(CardShop.maxAway, max(0, now.timeIntervalSince(lastTick)))
        lastTick = now
        pending += elapsed / interval
        let arrivals = min(80, Int(pending))
        pending -= Double(arrivals)
        guard arrivals > 0 else { save(); return ShopSummary() }

        var sum = ShopSummary()
        var sellers = 0
        for _ in 0..<arrivals {
            sum.visitors += 1
            if Double.random(in: 0...1) < 0.12 && offers.count + sellers < 3 {
                sellers += 1
                continue
            }
            guard let card = chooseCard(tycoon) else { continue }
            let price = ask(for: card)
            sell(card, for: price, tycoon: tycoon)
            sum.sold += 1
            sum.money += price
        }
        visitors += sum.visitors
        sum.offers = sellers
        if sellers > 0 { Task { await makeOffers(sellers, data: data) } }
        save()
        return sum
    }

    /// One customer looks at the case. Returns the card they buy, if any.
    private func chooseCard(_ tycoon: TycoonStore) -> OwnedCard? {
        let budget = exp(Double.random(in: Foundation.log(1.0)...Foundation.log(budgetTop)))
        let tolerance = Double.random(in: 0...0.5)
        let inReach = caseCards(tycoon).filter { ask(for: $0) <= budget }
        guard let card = inReach.randomElement() else { return nil }
        let chance = markup <= tolerance ? 0.85 : max(0, 0.85 * (1 - (markup - tolerance) / 0.25))
        return Double.random(in: 0...1) < chance ? card : nil
    }

    private func sell(_ card: OwnedCard, for price: Double, tycoon: TycoonStore) {
        tycoon.cards.removeAll { $0.id == card.id }
        listed.removeAll { $0 == card.id }
        tycoon.balance += price
        tycoon.earned += price
        sales += 1
        revenue += price
        xp += max(1, price)
        note("Sold \(card.name) for \(money(price))", amount: price)
    }

    private func makeOffers(_ count: Int, data: TycoonData) async {
        let sets = data.sets.filter { $0.pack != nil }
        for _ in 0..<count {
            guard let info = sets.randomElement(), let set = await data.load(info) else { continue }
            let top = budgetTop * 1.5
            let pool = set.cards.filter { $0.price >= 1 && $0.price <= top }
            guard let card = pool.randomElement() else { continue }
            let owned = OwnedCard(card: card, set: info)
            let ask = PriceGuess.tidy(card.price * Double.random(in: 0.45...0.8))
            offers.append(ShopOffer(card: owned, ask: ask, expires: Date().addingTimeInterval(20 * 60)))
            note("Someone wants to sell you \(card.name)", amount: 0)
        }
    }

    func accept(_ offer: ShopOffer, tycoon: TycoonStore) {
        guard tycoon.balance >= offer.ask - 0.0001, offers.contains(offer) else { return }
        offers.removeAll { $0 == offer }
        tycoon.balance -= offer.ask
        tycoon.spent += offer.ask
        tycoon.cards.append(offer.card)
        xp += max(1, offer.card.price - offer.ask)
        note("Bought \(offer.card.name) for \(money(offer.ask))", amount: -offer.ask)
    }

    func decline(_ offer: ShopOffer) { offers.removeAll { $0 == offer } }

    private func note(_ text: String, amount: Double) {
        log.insert(ShopLog(id: UUID(), date: Date(), text: text, amount: amount), at: 0)
        if log.count > 40 { log.removeLast(log.count - 40) }
    }

    /// Admin: time travel (customers who would have come in that time come now)
    func skip(_ seconds: Double) { lastTick = lastTick.addingTimeInterval(-seconds) }
    /// Admin: free shop XP
    func addXP(_ amount: Double) { xp += amount }

    /// CI recording only: pretend the shop was left alone for a while
    func rewind(_ seconds: Double) {
        lastTick = Date().addingTimeInterval(-seconds)
        markup = 0.1
    }

    func restart() {
        listed = []; xp = 0; sales = 0; revenue = 0; visitors = 0; log = []; offers = []
        lastTick = Date(); pending = 0
    }
}

// MARK: - Screens

/// The row on the Tycoon screen that opens the shop
struct ShopEntryRow: View {
    @EnvironmentObject var shop: CardShop
    @EnvironmentObject var tycoon: TycoonStore

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "storefront.fill")
                .font(.system(size: 22)).foregroundStyle(Theme.gold)
                .frame(width: 44, height: 44)
                .background(Theme.gold.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text("Your card shop").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                Text("Level \(shop.level) · \(shop.listed.count)/\(shop.slots) in the case"
                     + (shop.offers.isEmpty ? "" : " · \(shop.offers.count) offer\(shop.offers.count == 1 ? "" : "s")"))
                    .font(.system(size: 12)).foregroundStyle(Theme.soft)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Theme.soft)
        }
        .padding(12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
    }
}

struct ShopFront: View {
    @EnvironmentObject var shop: CardShop
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData
    @State private var picking = false
    @State private var toast: ShopLog?
    @State private var viewing: OwnedCard?
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                sign
                if let away = shop.away, away.visitors > 0 { awayNote(away) }
                priceTag
                displayCase
                if !shop.offers.isEmpty { offersList }
                activity
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle("Card shop")
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .top) {
            if let toast {
                Label(toast.text, systemImage: toast.amount > 0 ? "person.fill.checkmark" : "person.fill.questionmark")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(toast.amount > 0 ? Theme.green : Theme.panel, in: Capsule())
                    .shadow(radius: 8)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onAppear {
            if UserDefaults.standard.bool(forKey: "autoShop") { seedForDemo() }
            let s = shop.tick(tycoon, data: data)
            shop.away = s
        }
        .onReceive(timer) { _ in live() }
        .sheet(isPresented: $picking) { StockPicker() }
    }

    private func live() {
        let before = shop.log.first?.id
        let s = shop.tick(tycoon, data: data)
        guard s.visitors > 0, let newest = shop.log.first, newest.id != before else { return }
        if s.sold > 0 { SFX.play(.coin) }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { toast = newest }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            withAnimation { if toast?.id == newest.id { toast = nil } }
        }
    }

    /// CI recording: fill the case so customers have something to buy
    private func seedForDemo() {
        for card in shop.stockable(tycoon).prefix(shop.slots - shop.listed.count) { shop.list(card) }
    }

    // MARK: parts

    private var sign: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Level \(shop.level)").font(.system(size: 28, weight: .heavy)).foregroundStyle(.white)
                Spacer()
                Text(money(shop.revenue)).font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.value)
            }
            ProgressView(value: shop.levelProgress).tint(Theme.gold)
            HStack {
                Text("\(shop.sales) sold · \(shop.visitors) visitors")
                Spacer()
                Text("Next level: +1 case slot, richer customers")
            }
            .font(.system(size: 11)).foregroundStyle(Theme.soft)
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private func awayNote(_ s: ShopSummary) -> some View {
        HStack {
            Image(systemName: "moon.stars.fill").foregroundStyle(Theme.gold)
            Text(s.sold > 0
                 ? "While you were away: \(s.visitors) visitors, \(s.sold) sold for \(money(s.money))"
                 : "While you were away: \(s.visitors) visitors, nothing sold")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            Spacer()
            Button { shop.away = nil } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.soft)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
            .padding(-10)
        }
        .padding(12)
        .background(Theme.gold.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
    }

    private var priceTag: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Price tags").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                Spacer()
                Text(shop.markup >= 0 ? "+\(Int((shop.markup * 100).rounded()))% over market"
                                      : "\(Int((shop.markup * 100).rounded()))% under market")
                    .font(.system(size: 14, weight: .heavy)).foregroundStyle(shop.markup > 0.35 ? .orange : Theme.value)
            }
            Slider(value: $shop.markup, in: -0.2...0.8, step: 0.05).tint(Theme.gold)
            Text("Higher prices make more per sale, but fewer customers will pay them. Selling a card the quick way pays 90%.")
                .font(.system(size: 11)).foregroundStyle(Theme.soft)
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private var displayCase: some View {
        let cards = shop.caseCards(tycoon)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Display case").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                Spacer()
                Text("\(cards.count)/\(shop.slots)").font(.system(size: 13)).foregroundStyle(Theme.soft)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(cards) { card in
                    Button { viewing = card } label: { caseSlot(card) }.buttonStyle(.springy)
                }
                ForEach(0..<max(0, shop.slots - cards.count), id: \.self) { _ in
                    Button { picking = true } label: { emptySlot }.buttonStyle(.springy)
                }
            }
            if cards.isEmpty {
                Text("Tap a slot to put a card from your Tycoon collection on sale.")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft)
            }
        }
        .padding(14)
        .background(
            LinearGradient(colors: [Color(hex: 0x2a1d10), Color(hex: 0x17110a)], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.gold.opacity(0.35), lineWidth: 1))
        .confirmationDialog(viewing?.name ?? "", isPresented: Binding(get: { viewing != nil }, set: { if !$0 { viewing = nil } }),
                            titleVisibility: .visible) {
            if let card = viewing {
                Button("Take it out of the case") { shop.unlist(card) }
            }
        } message: {
            if let card = viewing {
                Text("Market \(money(card.price)) · tagged \(money(shop.ask(for: card)))")
            }
        }
    }

    private func caseSlot(_ card: OwnedCard) -> some View {
        VStack(spacing: 4) {
            Group {
                if card.isSlab {
                    SlabCase(facts: card.slabFacts)
                } else {
                    RemoteImage(urls: card.smallImages)
                        .aspectRatio(63.0 / 88.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }
            }
            .frame(height: 120)
            Text(money(shop.ask(for: card)))
                .font(.system(size: 12, weight: .heavy)).foregroundStyle(.black)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color(hex: 0xf3e3b5), in: RoundedRectangle(cornerRadius: 4))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    private var emptySlot: some View {
        VStack(spacing: 6) {
            Image(systemName: "plus").font(.system(size: 20, weight: .bold))
            Text("Add").font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(Theme.gold.opacity(0.7))
        .frame(maxWidth: .infinity).frame(height: 150)
        .background(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.gold.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }

    private var offersList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Walk-ins selling cards").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
            ForEach(shop.offers) { offer in
                HStack(spacing: 12) {
                    RemoteImage(urls: offer.card.smallImages)
                        .aspectRatio(63.0 / 88.0, contentMode: .fit)
                        .frame(width: 50)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(offer.card.name).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                        Text(offer.card.setName).font(.system(size: 11)).foregroundStyle(Theme.soft).lineLimit(1)
                        Text("Market \(money(offer.card.price)) · asks \(money(offer.ask))")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.value)
                    }
                    Spacer(minLength: 4)
                    VStack(spacing: 6) {
                        Button { shop.accept(offer, tycoon: tycoon); SFX.play(.coin) } label: {
                            Text("Buy")
                                .font(.system(size: 14, weight: .bold))
                                .frame(width: 76, height: 36)
                                .background(Theme.green, in: Capsule()).foregroundStyle(.white)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.springy)
                        .opacity(tycoon.balance < offer.ask ? 0.45 : 1)
                        .disabled(tycoon.balance < offer.ask)
                        Button { shop.decline(offer) } label: {
                            Text("No thanks")
                                .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.soft)
                                .frame(width: 76, height: 30)
                                .background(Capsule().stroke(Color.white.opacity(0.14)))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.springy)
                    }
                }
                .padding(10)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent activity").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
            if shop.log.isEmpty {
                Text("No customers yet. Stock the case and they'll start coming in.")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft)
            }
            ForEach(shop.log.prefix(15)) { entry in
                HStack {
                    Text(entry.text).font(.system(size: 13)).foregroundStyle(.white).lineLimit(1)
                    Spacer()
                    if entry.amount != 0 {
                        Text((entry.amount > 0 ? "+" : "") + money(entry.amount))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(entry.amount > 0 ? Theme.value : Theme.red)
                    }
                }
                Text(entry.date, style: .relative).font(.system(size: 10)).foregroundStyle(Theme.soft)
                Divider().overlay(Theme.line)
            }
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Choose cards from your Tycoon collection to put on sale
struct StockPicker: View {
    @EnvironmentObject var shop: CardShop
    @EnvironmentObject var tycoon: TycoonStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            let cards = shop.stockable(tycoon)
            List {
                if cards.isEmpty {
                    Text("No cards to sell. Rip some Tycoon packs first.").foregroundStyle(Theme.soft)
                }
                ForEach(cards) { card in
                    Button {
                        shop.list(card)
                        if shop.listed.count >= shop.slots { dismiss() }
                    } label: {
                        HStack(spacing: 12) {
                            RemoteImage(urls: card.smallImages)
                                .aspectRatio(63.0 / 88.0, contentMode: .fit)
                                .frame(width: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(card.name + (card.isSlab ? " · \(gradeName(card.grade ?? 0))" : ""))
                                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                Text(card.setName).font(.system(size: 11)).foregroundStyle(Theme.soft).lineLimit(1)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(money(card.price)).font(.system(size: 13)).foregroundStyle(Theme.soft)
                                Text(money(shop.ask(for: card))).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.value)
                            }
                        }
                    }
                    .listRowBackground(Theme.panel)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Put on sale (\(shop.listed.count)/\(shop.slots))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}
