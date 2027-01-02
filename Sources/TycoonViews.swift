import SwiftUI

// Screens for Tycoon mode: the shop, a set's products, ripping packs card by card,
// the results (keep or sell each pack), and binders for every set you collect.


/// 0 (grey) ... 5 (gold), for colours and effects
func rarityLevel(_ c: RarityClass) -> Int {
    switch c {
    case .common, .uncommon, .skip: return 0
    case .rare, .holo: return 1
    case .double, .leader: return 2
    case .ultra, .illustration: return 3
    case .foil: return 1
    case .parallel: return 3
    case .special, .secret, .leaderAlt: return 4
    case .hyper, .sp, .treasure: return 5
    case .pikachu: return 1
    case .classic: return 3
    case .futuristic: return 4
    case .rgb: return 5
    }
}

// MARK: - Tycoon home

struct TycoonView: View {
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData
    @State private var game = "pokemon"
    @State private var era = Era.latest
    @State private var search = ""
    @State private var shopping: TycoonSetInfo?
    @State private var confirmRestart = false
    @State private var revealing: GradingJob?
    @State private var autoCard: OwnedCard?

    enum Era: String, CaseIterable, Identifiable {
        case latest = "Latest", modern = "Modern", vintage = "Vintage"
        var id: Self { self }
    }

    private var shown: [TycoonSetInfo] {
        let cutLatest: String = TycoonView.dateString(monthsAgo: 18)
        return data.sets.filter { s in
            guard s.game == game else { return false }
            if !search.isEmpty { return s.name.localizedCaseInsensitiveContains(search) || s.code.localizedCaseInsensitiveContains(search) }
            switch era {
            case .latest: return s.date >= cutLatest
            case .modern: return s.date < cutLatest && s.date >= "2011-01-01"
            case .vintage: return s.date < "2011-01-01"
            }
        }
    }

    static func dateString(monthsAgo: Int) -> String {
        let past: Date = Calendar.current.date(byAdding: .month, value: -monthsAgo, to: Date()) ?? Date()
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: past)
    }

    @EnvironmentObject var cardShop: CardShop
    @State private var autoShop = false
    @State private var autoMystery = UserDefaults.standard.bool(forKey: "autoMystery")

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TycoonHeader()
                    NavigationLink { MysteryBoxView() } label: { MysteryEntryRow() }
                    GradingPanel(revealing: $revealing)
                    SealedVault()
                    NavigationLink { TycoonBinders() } label: { bindersRow }
                    NavigationLink { TycoonSlabs() } label: { slabsRow }
                    NavigationLink { ShopFront() } label: { ShopEntryRow() }
                    shopControls
                    if data.sets.isEmpty {
                        Text(data.failed ? "Couldn't load the sets. Check your internet and pull down to retry."
                                         : "Loading sets…")
                            .foregroundStyle(Theme.soft)
                            .padding(.top, 20)
                    }
                    LazyVStack(spacing: 10) {
                        ForEach(shown) { s in
                            Button { shopping = s } label: { SetRow(info: s) }
                                .buttonStyle(.springy)
                        }
                    }
                    if !data.sets.isEmpty && shown.isEmpty {
                        Text("No sets here yet.").foregroundStyle(Theme.soft)
                    }
                }
                .padding(16)
            }
            .refreshable { _ = await data.refresh() }
            .background(AppBackground(Theme.value, Theme.orange))
            .navigationTitle("Tycoon")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("Start over with \(money(TycoonStore.startMoney, cents: false))", role: .destructive) { confirmRestart = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(item: $shopping) { s in SetShop(info: s).presentationDetents([.large]) }
            .fullScreenCover(item: $revealing) { job in GradeReveal(job: job).holdsPopups() }
            .fullScreenCover(item: $autoCard) { c in TycoonCardViewer(card: c, owned: true) }
            .navigationDestination(isPresented: $autoShop) { ShopFront() }
            .navigationDestination(isPresented: $autoMystery) { MysteryBoxView() }
            .confirmationDialog("Sell nothing, keep nothing: start the tycoon over?", isPresented: $confirmRestart, titleVisibility: .visible) {
                Button("Start over", role: .destructive) { tycoon.restart(); cardShop.restart() }
                Button("Cancel", role: .cancel) {}
            }
            .task {
                if data.sets.isEmpty { await data.refresh() }
                tycoon.refreshSealed(data)
                // used only by the screenshot step: grade the best card of the newest set
                if TycoonStore.quickGrading, let first = data.sets.first(where: { $0.game == "pokemon" }),
                   let set = await data.load(first) {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    let best: [TycoonCard] = Array(set.cards.sorted { $0.price > $1.price }.prefix(3))
                    for c in best { tycoon.cards.insert(OwnedCard(card: c, set: first), at: 0) }
                    autoCard = tycoon.cards.first
                    // after it is sent, wait for it to come back, then turn it over
                    try? await Task.sleep(nanoseconds: 14_000_000_000)
                    autoCard = nil
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    revealing = tycoon.grading.first
                }
                // used only by the screenshot step: stock the card shop and open it
                if UserDefaults.standard.bool(forKey: "autoShop"), let first = data.sets.first(where: { $0.game == "pokemon" }),
                   let set = await data.load(first) {
                    let picks = set.cards.filter { $0.price >= 1 && $0.price <= 25 }.shuffled().prefix(8)
                    for c in picks { tycoon.cards.insert(OwnedCard(card: c, set: first), at: 0) }
                    cardShop.rewind(3600)
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    autoShop = true
                }
                // used only by the screenshot step: fill the sealed vault
                if UserDefaults.standard.bool(forKey: "autoVault") {
                    let some = data.sets.filter { $0.game == "pokemon" && $0.products.contains { $0.kind == "box" } }.prefix(2)
                    for (i, info) in some.enumerated() {
                        if let box = info.products.first(where: { $0.kind == "box" }) { _ = tycoon.buySealed(box, set: info, count: i == 0 ? 6 : 1) }
                    }
                }
                // used only by the screenshot step: open the newest set's shop by itself
                if TycoonView.auto > 0, shopping == nil {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if TycoonView.auto == 2 { game = "onepiece" }
                    if TycoonView.auto == 3 { game = "pokemon-jp" }
                    // "-autoTycoonSet 30th" opens a set by name instead of the newest one
                    let wanted = UserDefaults.standard.string(forKey: "autoTycoonSet") ?? ""
                    shopping = wanted.isEmpty ? shown.first
                        : (data.sets.first { $0.game == game && $0.name.localizedCaseInsensitiveContains(wanted) } ?? shown.first)
                }
            }
        }
    }

    /// Stand-in when a set isn't in today's list
    static let placeholderSet = TycoonSetInfo(id: "", game: "pokemon", name: "", code: "", date: "", products: [], count: 0)

    /// "-autoTycoon 1" films a Pokémon pack, "-autoTycoon 2" a One Piece pack
    static var auto: Int { UserDefaults.standard.integer(forKey: "autoTycoon") }

    private var bindersRow: some View {
        EntryRow(icon: "books.vertical.fill", title: "My binders",
                 detail: "\(tycoon.cards.count) card\(tycoon.cards.count == 1 ? "" : "s")", tint: Theme.accent)
    }

    private var slabsRow: some View {
        EntryRow(icon: "seal.fill", title: "My slabs",
                 detail: "\(tycoon.slabs.count) slab\(tycoon.slabs.count == 1 ? "" : "s")", tint: Theme.gold)
    }

    private var shopControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Shop").font(.system(size: 22, weight: .bold))
            GlowPicker("Game", selection: $game, [("pokemon", "Pokémon"), ("onepiece", "One Piece"), ("pokemon-jp", "Japan")])
            GlowPicker("Era", selection: $era, Era.allCases.map { ($0, $0.rawValue) }, quiet: true)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.soft)
                TextField("Search sets", text: $search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .padding(12)
            .fieldWell()
        }
    }
}

/// The balance as the headline, with what it's made of in tiles underneath
struct TycoonHeader: View {
    @EnvironmentObject var tycoon: TycoonStore

    var body: some View {
        // how much of your net worth is cards, and how much is cash
        let cash: Double = max(0, tycoon.balance)
        let cards: Double = max(0, tycoon.netWorth - tycoon.balance)
        let share: Double = cash + cards > 0 ? cash / (cash + cards) : 1
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Tycoon balance").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.soft)
                    Spacer()
                    GlowTag(text: "Play money")
                }
                Text(money(tycoon.balance))
                    .rolling(tycoon.balance)
                    .font(.system(size: 42, weight: .heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(Theme.value)
                    .shadow(color: Theme.value.opacity(0.5), radius: 14)
                    .padding(.top, 6)
                GeometryReader { geo in
                    HStack(spacing: 4) {
                        Capsule().fill(Theme.value)
                            .frame(width: max(6, (geo.size.width - 4) * CGFloat(share)))
                        if cards > 0 { Capsule().fill(Theme.accent) }
                    }
                }
                .frame(height: 8)
                .padding(.top, 14)
                HStack {
                    key("Cash", money(cash), Theme.value)
                    Spacer()
                    key("Cards", money(cards), Theme.accentText)
                }
                .padding(.top, 9)
            }
            .padding(18)
            .glowCard(Theme.value)
            HStack(spacing: 12) {
                StatTile(icon: "chart.line.uptrend.xyaxis", value: money(tycoon.netWorth), label: "Net worth", tint: Theme.accent)
                StatTile(icon: "shippingbox.fill", value: "\(tycoon.packsOpened)", label: tycoon.packsOpened == 1 ? "Pack opened" : "Packs opened", tint: Theme.orange)
            }
        }
        .foregroundStyle(Color.white)
    }

    private func key(_ title: String, _ value: String, _ tint: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 8, height: 8).shadow(color: tint.opacity(0.8), radius: 4)
            Text(title).foregroundStyle(Theme.soft)
            Text(value).fontWeight(.bold).monospacedDigit()
        }
        .font(.system(size: 13))
        .lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// A set in the shop list: pack picture, name, release date, pack price
struct SetRow: View {
    let info: TycoonSetInfo

    var body: some View {
        HStack(spacing: 12) {
            PackImage(urls: info.pack?.imageURLs ?? [])
                .frame(width: 52, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(info.name).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                Text("\(info.code.isEmpty ? "" : info.code + " · ")\(info.date) · \(info.count) cards")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft).lineLimit(1)
            }
            Spacer(minLength: 6)
            if let pack = info.pack {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(money(pack.price)).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.value)
                    Text("per pack").font(.system(size: 10)).foregroundStyle(Theme.soft)
                }
            }
        }
        .padding(10)
        .glowCard()
        .foregroundStyle(Color.white)
    }
}

// MARK: - A set's products

struct OpenedProduct: Identifiable {
    let id = UUID()
    let set: TycoonSet
    let product: TycoonProduct
    let packs: [OpenedPack]
}

struct SetShop: View {
    let info: TycoonSetInfo
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData
    @Environment(\.dismiss) private var dismiss
    @State private var set: TycoonSet?
    @State private var choice: TycoonProduct?
    @State private var opened: OpenedProduct?
    @State private var loadFailed = false
    @State private var keptNote = ""
    @State private var amount = 1
    @State private var bulk: BulkOpening?

    private var product: TycoonProduct? { choice ?? info.pack }
    private var hits: [TycoonCard] {
        Array((set?.cards ?? []).sorted { $0.price > $1.price }.prefix(8))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }.font(.system(size: 17, weight: .semibold))
                }
                if let pack = info.pack {
                    TiltView(width: 170, aspect: 0.62, thickness: 2, corner: 8, edge: Color(hex: 0x9aa2aa),
                             holo: 0.5, glass: false, interactive: true) {
                        PackImage(urls: pack.imageURLs).frame(width: 170, height: 170 / 0.62)
                    } back: {
                        PackImage(urls: pack.imageURLs).frame(width: 170, height: 170 / 0.62).brightness(-0.3)
                    }
                    .padding(.vertical, 18)
                }
                Text(info.name).font(.system(size: 22, weight: .bold)).multilineTextAlignment(.center)
                Text("\(info.date) · \(info.count) cards · \(info.isOnePiece ? "12" : "10") cards a pack")
                    .font(.system(size: 13)).foregroundStyle(Theme.soft)
                products
                if let product {
                    AmountPicker(kind: product.kind, packsEach: packsIn(product.kind, set: info), amount: $amount)
                }
                openButton
                oneByOneButton
                keepSealedButton
                if !keptNote.isEmpty {
                    Text(keptNote).font(.system(size: 12)).foregroundStyle(Theme.gold).multilineTextAlignment(.center)
                }
                if !hits.isEmpty {
                    Text("Biggest hits").font(.system(size: 18, weight: .bold)).frame(maxWidth: .infinity, alignment: .leading)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(hits) { card in
                                VStack(spacing: 4) {
                                    RemoteImage(urls: card.smallImages).frame(width: 96, height: 134)
                                    Text(money(card.price)).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.value)
                                    Text(card.rarity).font(.system(size: 10)).foregroundStyle(Theme.soft).lineLimit(1)
                                }
                                .frame(width: 100)
                            }
                        }
                    }
                } else if loadFailed {
                    Text("Couldn't load this set's cards. Check your internet.").foregroundStyle(Theme.soft)
                } else {
                    ProgressView().padding()
                }
            }
            .padding(16)
        }
        .background(AppBackground())
        .foregroundStyle(Color.white)
        .task {
            set = await data.load(info)
            loadFailed = set == nil
            if TycoonView.auto > 0, set != nil {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                // "-autoBulk 10" picks that many boxes (or packs) and opens them; "-autoBulkLook 1" only picks them
                let many = UserDefaults.standard.integer(forKey: "autoBulk")
                if many > 0 {
                    choice = info.products.first { $0.kind == "box" } ?? info.pack
                    amount = many
                    if !UserDefaults.standard.bool(forKey: "autoBulkLook") { open() }
                } else if let set, let pack = info.pack, let packs = tycoon.buy(pack, set: set) {
                    opened = OpenedProduct(set: set, product: pack, packs: packs)
                }
            }
        }
        .fullScreenCover(item: $opened) { o in TycoonRip(opened: o).holdsPopups() }
        .background(Color.clear.fullScreenCover(item: $bulk) { b in BulkRip(opening: b).holdsPopups() })
    }

    private var products: some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(info.products, id: \.self) { p in
                let picked: Bool = p == product
                Button {
                    choice = p
                    amount = min(amount, AmountPicker.most(packsEach: packsIn(p.kind, set: info)))
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(productTitle(p.kind).uppercased())
                                .font(.system(size: 11, weight: .bold)).tracking(0.6)
                                .foregroundStyle(Color.white.opacity(0.7))
                            Spacer()
                            Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(picked ? Theme.accentText : Color.white.opacity(0.3))
                        }
                        Text(money(p.price)).font(.system(size: 20, weight: .bold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.6)
                        let n: Int = packsIn(p.kind, set: info)
                        Text("\(n) pack\(n == 1 ? "" : "s")" + (p.estimated == true ? " · estimated" : ""))
                            .font(.system(size: 12)).foregroundStyle(Theme.soft)
                    }
                    .padding(12)
                    .glowCard(picked ? Theme.accent : nil, radius: 16)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(picked ? Theme.accentText : Color.clear, lineWidth: 1.5))
                }
                .buttonStyle(.springy)
            }
        }
    }

    private var cost: Double { (product?.price ?? 0) * Double(amount) }
    private var can: Bool { product.map { tycoon.canBuy($0, count: amount) } ?? false }

    private var openButton: some View {
        let ready: Bool = set != nil
        return Button { open() } label: {
            Text(can ? (amount > 1 ? "Open \(amount) · \(money(cost))" : "Open · \(money(cost))") : "Not enough tycoon money")
                .font(.system(size: 18, weight: .bold))
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(Color.white)
                .glowButton()
        }
        .disabled(!can || !ready)
        .opacity(can && ready ? 1 : 0.5)
    }

    private func open() {
        guard let set, let product, let packs = tycoon.buy(product, set: set, count: amount) else { return }
        Haptics.impact(.medium)
        if amount == 1 {
            opened = OpenedProduct(set: set, product: product, packs: packs)
        } else {
            tycoon.rememberOpening(packs)
            bulk = BulkOpening(title: productCount(amount, product.kind), setName: info.name, images: (info.pack ?? product).imageURLs,
                               paid: product.price * Double(amount), packs: packs)
        }
    }

    /// A few loose packs can still be ripped by hand
    @ViewBuilder
    private var oneByOneButton: some View {
        if let product, product.kind == "pack", amount > 1, amount <= 36 {
            Button {
                guard let set, let packs = tycoon.buy(product, set: set, count: amount) else { return }
                Haptics.impact(.medium)
                let all = TycoonProduct(kind: product.kind, name: product.name, price: cost, image: product.image)
                opened = OpenedProduct(set: set, product: all, packs: packs)
            } label: {
                Text("Rip them one by one")
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .quietButton()
            }
            .disabled(!can || set == nil)
            .opacity(can && set != nil ? 1 : 0.5)
        }
    }

    private var keepSealedButton: some View {
        Button {
            guard let product, tycoon.buySealed(product, set: info, count: amount) else { return }
            SFX.play(.thud)
            Haptics.notify(.success)
            keptNote = amount > 1 ? "Added \(productCount(amount, product.kind)) to your sealed vault. Their value follows the real price every day."
                                  : "Added to your sealed vault. Its value follows the real price every day."
        } label: {
            Label(amount > 1 ? "Keep \(amount) sealed" : "Keep it sealed", systemImage: "lock.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.gold)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Capsule().stroke(Theme.gold.opacity(0.7), lineWidth: 1.4))
        }
        .disabled(!can)
        .opacity(can ? 1 : 0.5)
    }
}

// MARK: - Sealed vault

/// Products you bought and kept sealed: their value moves with the real price
struct SealedVault: View {
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData
    @State private var opened: OpenedProduct?
    @State private var bulk: BulkOpening?
    @State private var busy = false
    @State private var confirmAll = false

    /// The same product bought more than once is one row
    private struct Pile: Identifiable {
        let id: String
        var items: [SealedItem]
        var first: SealedItem { items[0] }
        var paid: Double { items.reduce(0) { $0 + $1.paid } }
        var value: Double { items.reduce(0) { $0 + $1.value } }
    }

    private var piles: [Pile] {
        var list: [Pile] = []
        for item in tycoon.sealed {
            let id = item.setID + "|" + item.kind
            if let i = list.firstIndex(where: { $0.id == id }) { list[i].items.append(item) } else { list.append(Pile(id: id, items: [item])) }
        }
        return list
    }

    /// As many as fit in one opening, and how many packs that is
    private func fitting(_ items: [SealedItem]) -> [SealedItem] {
        var packs = 0
        return Array(items.prefix { item in
            packs += data.sets.first { $0.id == item.setID }.map { packsIn(item.kind, set: $0) } ?? 0
            return packs <= BulkOpening.limit
        })
    }

    var body: some View {
        if !tycoon.sealed.isEmpty {
            let piles = self.piles
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    IconChip(icon: "lock.fill", tint: Theme.gold, size: 42)
                    Text("Sealed vault").font(.system(size: 16, weight: .bold))
                    Spacer()
                    Text(money(tycoon.sealedValue)).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.gold)
                }
                ForEach(piles) { pile in row(pile) }
                if piles.count > 1 {
                    let some = fitting(tycoon.sealed)
                    Button { confirmAll = true } label: {
                        Text(some.count == tycoon.sealed.count ? "Open everything (\(some.count))" : "Open the first \(some.count)")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .quietButton()
                    }
                    .disabled(busy)
                    .confirmationDialog("Open \(some.count) sealed products at once?", isPresented: $confirmAll, titleVisibility: .visible) {
                        Button("Open \(some.count)") { open(some) }
                        Button("Cancel", role: .cancel) {}
                    }
                }
            }
            .padding(14)
            .glowCard(Theme.gold)
            .foregroundStyle(Color.white)
            .fullScreenCover(item: $opened) { o in TycoonRip(opened: o).holdsPopups() }
            .background(Color.clear.fullScreenCover(item: $bulk) { b in BulkRip(opening: b).holdsPopups() })
        }
    }

    private func row(_ pile: Pile) -> some View {
        let item = pile.first, count = pile.items.count
        let change: Double = pile.value - pile.paid
        return HStack(spacing: 12) {
            PackImage(urls: item.imageURLs)
                .frame(width: 46, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 3) {
                Text(count > 1 ? productCount(count, item.kind) : productTitle(item.kind)).font(.system(size: 14, weight: .bold))
                Text(item.setName).font(.system(size: 12)).foregroundStyle(Theme.soft).lineLimit(1)
                Text("Paid \(money(pile.paid)) · now \(money(pile.value)) (" + (change >= 0 ? "+" : "−") + money(abs(change)) + ")")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(change >= 0 ? Theme.value : Theme.loss)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            Spacer(minLength: 4)
            VStack(spacing: 6) {
                if count > 1 {
                    let some = fitting(pile.items)
                    Menu {
                        Button("Open 1") { open([item]) }
                        if some.count > 1 { Button("Open \(some.count) at once") { open(some) } }
                    } label: { openLabel }
                        .disabled(busy)
                    Menu {
                        Button("Sell 1 for \(money(tycoon.sellValue(item.value)))") { sell([item]) }
                        Button("Sell all \(count) for \(money(pile.items.reduce(0) { $0 + tycoon.sellValue($1.value) }))") { sell(pile.items) }
                    } label: { sellLabel }
                } else {
                    Button { open([item]) } label: { openLabel }.disabled(busy)
                    Button { sell([item]) } label: { sellLabel }
                }
            }
        }
    }

    private var openLabel: some View {
        Text("Open")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .glowButton(Theme.mint)
    }

    private var sellLabel: some View {
        Text("Sell")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Theme.accentText)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(0.1)))
    }

    private func sell(_ items: [SealedItem]) {
        tycoon.sellSealed(items)
        SFX.play(.coin)
    }

    private func open(_ items: [SealedItem]) {
        guard !busy, let first = items.first else { return }
        busy = true
        Task {
            var sets: [String: TycoonSet] = [:]
            for id in Set(items.map(\.setID)) {
                if let info = data.sets.first(where: { $0.id == id }) { sets[id] = await data.load(info) }
            }
            // a set that couldn't be loaded stays sealed
            let here = items.filter { sets[$0.setID] != nil }
            if here.count == 1, let set = sets[here[0].setID] {
                let packs: [OpenedPack] = tycoon.openSealed(here[0], set: set)
                let product = TycoonProduct(kind: here[0].kind, name: here[0].name, price: 0, image: here[0].image)
                opened = OpenedProduct(set: set, product: product, packs: packs)
            } else if here.count > 1 {
                let packs = tycoon.openSealed(here, sets: sets)
                tycoon.rememberOpening(packs)
                let same = Set(here.map { $0.setID + $0.kind }).count == 1
                bulk = BulkOpening(title: same ? productCount(here.count, first.kind) : "\(here.count) sealed products",
                                   setName: sets.count == 1 ? first.setName : "\(sets.count) sets",
                                   images: sets[first.setID]?.info.pack?.imageURLs ?? first.imageURLs,
                                   paid: here.reduce(0) { $0 + $1.paid }, packs: packs)
            }
            busy = false
        }
    }
}

// MARK: - Ripping packs card by card

struct TycoonRip: View {
    let opened: OpenedProduct
    /// Pack battles: the cards don't go to your collection; this gets them when you're done
    var battleDone: (([OwnedCard]) -> Void)? = nil
    @EnvironmentObject var tycoon: TycoonStore
    @Environment(\.dismiss) private var dismiss

    enum Stage { case pack, cards, between, results }

    @State private var stage: Stage = .pack
    @State private var packIndex = 0
    /// How many cards of the current pack have been flicked away
    @State private var gone = 0
    @State private var torn = false
    @State private var tearStart: Date?
    @State private var hitStart: Date?
    @State private var packs: [OpenedPack] = []
    @State private var viewing: OwnedCard?
    /// The little jump a hit card does when it lands on top
    @State private var hitPop = false
    /// Packs whose card pictures are downloaded
    @State private var readyPacks: Set<Int> = []
    /// The pack was tapped before its pictures were ready: rip it as soon as they are
    @State private var waitingToTear = false

    private var pack: OpenedPack? { packIndex < packs.count ? packs[packIndex] : nil }
    private var cardWidth: CGFloat { min(UIScreen.main.bounds.width * 0.62, 260) }
    private func rarityClass(_ c: OwnedCard) -> RarityClass {
        SlabRoller.rarityClass(of: c)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            DustField(count: 50, seed: 5)
            switch stage {
            case .pack: packStage
            case .cards: cardStage
            case .between: betweenStage
            case .results:
                if battleDone != nil {
                    BattleRipSummary(packs: packs, onView: { viewing = $0 }, onDone: { finish() })
                } else {
                    TycoonResults(packs: $packs, setName: opened.set.info.name, paid: opened.product.price,
                                  onView: { viewing = $0 }, onDone: { finish() })
                }
            }
            if stage != .results { topBar }
        }
        .foregroundStyle(Color.white)
        .onAppear {
            packs = opened.packs
            prepare(0)
            if TycoonView.auto > 0 { autoPlay() }
        }
        .fullScreenCover(item: $viewing) { c in TycoonCardViewer(card: c, owned: false) }
    }

    private var topBar: some View {
        VStack {
            HStack {
                Text(packs.count > 1 ? "Pack \(packIndex + 1) of \(packs.count)" : opened.set.info.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                Spacer()
                Button { showResults() } label: {
                    HStack(spacing: 4) {
                        Text("Skip")
                        Image(systemName: "forward.fill").font(.system(size: 11))
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    // The sealed pack: tap to cut it open
    private var packStage: some View {
        let w: CGFloat = min(UIScreen.main.bounds.width * 0.6, 250)
        let h: CGFloat = w / 0.62
        return ZStack {
            if let pack = opened.set.info.pack {
                PackImage(urls: pack.imageURLs)
                    .frame(width: w, height: h)
                    .mask(alignment: .bottom) { Rectangle().frame(height: h * 0.9) }
                    .offset(y: torn ? 620 : 0)
                PackImage(urls: pack.imageURLs)
                    .frame(width: w, height: h)
                    .mask(alignment: .top) { Rectangle().frame(height: h * 0.1) }
                    .rotationEffect(.degrees(torn ? -18 : 0), anchor: .bottomLeading)
                    .offset(x: torn ? 50 : 0, y: torn ? -200 : 0)
                    .opacity(torn ? 0 : 1)
            }
            if let tearStart {
                CutSparks(start: tearStart, width: w)
                    .offset(y: -h / 2 + h * 0.1 - (CutSparks.lineY - CutSparks.canvas.height / 2))
            }
            VStack {
                Spacer()
                if waitingToTear && !torn {
                    GettingReady().padding(.bottom, 44)
                } else {
                    Text(torn ? "" : "Tap the pack to rip it")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .padding(.bottom, 50)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { tear() }
    }

    // The cards: tap to flick the top one away and see the next
    private var cardStage: some View {
        let cards: [OwnedCard] = pack?.cards ?? []
        let h: CGFloat = cardWidth / (63.0 / 88.0)
        let top: OwnedCard? = gone < cards.count ? cards[gone] : nil
        let level: Int = top.map { rarityLevel(rarityClass($0)) } ?? 0
        let shownValue: Double = cards.prefix(gone + 1).reduce(0) { $0 + $1.price }
        return ZStack {
            if let hitStart, level >= 2 {
                RevealBack(start: hitStart, color: Rarity.color(level), rarity: level, width: cardWidth)
                    .frame(width: 1, height: 1)
            }
            ForEach(Array(cards.enumerated()).reversed(), id: \.element.id) { i, card in
                let depth: Int = i - gone
                let cardLevel: Int = rarityLevel(rarityClass(card))
                RemoteImage(urls: card.largeImages)
                    .frame(width: cardWidth, height: h)
                    .overlay {
                        if i == gone { HoloOverlay(spec: HoloSpec(card: card), sweep: true) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: cardWidth * 0.045))
                    .overlay {
                        if i == gone && cardLevel >= 1 {
                            RoundedRectangle(cornerRadius: cardWidth * 0.045)
                                .stroke(Rarity.color(cardLevel).opacity(0.85), lineWidth: 2)
                        }
                    }
                    .shadow(color: Color.black.opacity(0.5), radius: 10, y: 6)
                    .breathingGlow(Rarity.color(cardLevel), strength: Double(cardLevel) / 4, on: i == gone && cardLevel >= 1)
                    .scaleEffect(i == gone && cardLevel >= 2 && hitPop ? 1.06 : 1)
                    .rotation3DEffect(.degrees(i == gone && cardLevel >= 2 && hitPop ? 8 : 0), axis: (x: 0, y: 1, z: 0))
                    .rotationEffect(.degrees(i < gone ? -24 : Double(min(depth, 3)) * 1.6))
                    .offset(x: i < gone ? -UIScreen.main.bounds.width : CGFloat(min(max(depth, 0), 3)) * 5,
                            y: i < gone ? -40 : CGFloat(min(max(depth, 0), 3)) * 4)
                    .opacity(i < gone - 1 ? 0 : 1)
                    .animation(.spring(response: 0.38, dampingFraction: 0.8), value: gone)
            }
            if let hitStart, level >= 2 {
                RevealFront(start: hitStart, color: Rarity.color(level), rarity: level, width: cardWidth, height: h)
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
            }
            VStack {
                Spacer()
                if let top {
                    Text(top.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    Text("\(top.rarity) · \(money(top.price))")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(level >= 2 ? Rarity.color(level) : Theme.soft)
                }
                Text("\(min(gone + 1, cards.count)) / \(cards.count) · pack value \(money(shownValue))")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft).monospacedDigit()
                    .padding(.top, 4)
                    .padding(.bottom, 40)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { nextCard() }
    }

    private var betweenStage: some View {
        VStack(spacing: 14) {
            Spacer()
            Text("Pack \(packIndex + 1) done").font(.system(size: 22, weight: .bold))
            Text(money(pack?.value ?? 0)).font(.system(size: 34, weight: .heavy)).foregroundStyle(Theme.value)
            Button { nextPack() } label: {
                Text("Rip pack \(packIndex + 2)")
                    .font(.system(size: 17, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .glowButton(Theme.mint)
            }
            Button("See all \(packs.count) packs") { showResults() }
                .font(.system(size: 15, weight: .semibold))
            Spacer()
        }
        .padding(.horizontal, 30)
    }

    // MARK: Steps

    /// Downloads a pack's card pictures; rips it right away if it was tapped while waiting
    private func prepare(_ index: Int) {
        guard index < packs.count, !readyPacks.contains(index) else { return }
        let lists = packs[index].cards.map(\.largeImages)
        Task { @MainActor in
            await PictureCache.ready(lists)
            readyPacks.insert(index)
            if waitingToTear && index == packIndex {
                waitingToTear = false
                tear()
            }
        }
    }

    private func tear() {
        guard !torn else { return }
        // wait for every card picture in this pack, so none shows up blank
        if !readyPacks.contains(packIndex) {
            waitingToTear = true
            prepare(packIndex)
            return
        }
        SFX.play(.tear)
        // start on the next pack's pictures while this one is looked at
        prepare(packIndex + 1)
        tearStart = Date()
        Haptics.impact(.rigid)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            withAnimation(.easeIn(duration: 0.45)) { torn = true }
            Haptics.impact(.heavy)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
            gone = 0
            withAnimation(.easeOut(duration: 0.3)) { stage = .cards }
            checkHit()
        }
    }

    private func nextCard() {
        SFX.play(.flick, pitch: Float.random(in: 0.92...1.1))
        let count: Int = pack?.cards.count ?? 0
        if gone + 1 < count {
            gone += 1
            Haptics.impact(.light)
            checkHit()
        } else if packIndex + 1 < packs.count {
            withAnimation { stage = .between }
        } else {
            showResults()
        }
    }

    /// A big card on top: light it up
    private func checkHit() {
        guard let card = pack?.cards[safe: gone] else { return }
        Wishlist.shared.reveal(id: Wishlist.key(productID: card.cardID), name: card.name)
        let level: Int = rarityLevel(rarityClass(card))
        if level >= 2 {
            hitStart = Date()
            SFX.play(level >= 4 ? .ding : .reveal)
            Haptics.pull(level: level)
            // the card jumps toward you, then settles
            hitPop = false
            withAnimation(.spring(response: 0.22, dampingFraction: 0.5).delay(0.05)) { hitPop = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { hitPop = false }
            }
        } else {
            hitStart = nil
        }
    }

    /// Screenshot step only: rip the pack and tap through every card
    private func autoPlay() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { tear() }
        let count: Int = opened.packs.first?.cards.count ?? 10
        for k in 0..<count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.2 + 1.1 * Double(k)) { nextCard() }
        }
    }

    private func nextPack() {
        packIndex += 1
        torn = false
        tearStart = nil
        hitStart = nil
        gone = 0
        waitingToTear = false
        withAnimation { stage = .pack }
        prepare(packIndex)
    }

    private func showResults() {
        withAnimation(.easeInOut(duration: 0.3)) { stage = .results }
    }

    /// Leaving: anything not sold is kept, so nothing is ever lost
    private func finish() {
        if let battleDone {
            battleDone(packs.flatMap { $0.cards })
            dismiss()
            return
        }
        let kept = packs.filter { !$0.decided }
        tycoon.keep(kept)
        let pictures = kept.flatMap(\.cards).sorted { $0.price > $1.price }.prefix(5).map(\.smallImages)
        dismiss()
        if !pictures.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { FlyToCollection.shared.launch(Array(pictures)) }
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { i >= 0 && i < count ? self[i] : nil }
}

// MARK: - Results: keep or sell each pack

struct TycoonResults: View {
    @Binding var packs: [OpenedPack]
    let setName: String
    let paid: Double
    let onView: (OwnedCard) -> Void
    let onDone: () -> Void
    @EnvironmentObject var tycoon: TycoonStore

    private var total: Double { packs.reduce(0) { $0 + $1.value } }
    private var open: [OpenedPack] { packs.filter { !$0.decided } }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(setName.uppercased()).font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(Theme.soft)
                HStack(alignment: .firstTextBaseline) {
                    Text("Pack Results").font(.system(size: 26, weight: .heavy))
                    Spacer()
                    let diff: Double = total - paid
                    Text((diff >= 0 ? "+" : "−") + money(abs(diff)))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(diff >= 0 ? Theme.value : Color(hex: 0xff5d5d))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill((diff >= 0 ? Theme.value : Color(hex: 0xff5d5d)).opacity(0.15)))
                }
                Text("\(money(total)) pulled from \(packs.count) pack\(packs.count == 1 ? "" : "s") · paid \(money(paid))")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach($packs) { $pack in
                        PackResultRow(pack: $pack, onView: onView)
                    }
                    if let best = packs.flatMap(\.cards).max(by: { $0.price < $1.price }) {
                        BestPullSpotlight(card: best, cardCount: packs.reduce(0) { $0 + $1.cards.count })
                            .onTapGesture { onView(best) }
                            .padding(.top, 10)
                    }
                }
                .padding(.vertical, 8)
            }
            HStack(spacing: 10) {
                Button {
                    tycoon.keep(open)
                    for i in packs.indices where !packs[i].decided { packs[i].decided = true }
                    onDone()
                } label: {
                    Text(open.isEmpty ? "Done" : "Keep all")
                        .font(.system(size: 17, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .glowButton(Theme.accent, radius: 18)
                }
                Button {
                    tycoon.sell(open)
                    SFX.play(.coin)
                    for i in packs.indices where !packs[i].decided {
                        packs[i].decided = true
                        packs[i].sold = true
                    }
                    Haptics.notify(.success)
                } label: {
                    Text(open.isEmpty ? "All sorted" : "Sell all \(money(tycoon.sellValue(open.reduce(0) { $0 + $1.value })))")
                        .font(.system(size: 17, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .glowButton(Theme.mint, radius: 18)
                }
                .disabled(open.isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .foregroundStyle(Color.white)
    }
}

/// The best card of the opening, shown big under the packs
struct BestPullSpotlight: View {
    let card: OwnedCard
    let cardCount: Int
    @State private var glow = false

    private var hot: Bool { card.price >= 5 }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "crown.fill").font(.system(size: 11))
                Text("BEST PULL").font(.system(size: 11, weight: .heavy)).tracking(1)
                Text("· top of \(cardCount) cards").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.soft)
            }
            .foregroundStyle(hot ? Theme.gold : Theme.accentText)
            RemoteImage(urls: card.largeImages)
                .frame(width: 190, height: 190 / 0.716)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke((hot ? Theme.gold : Theme.accentText).opacity(0.6), lineWidth: 1.5))
                .shadow(color: (hot ? Theme.gold : Theme.accentText).opacity(glow ? 0.55 : 0.2), radius: glow ? 26 : 12)
            Text(card.name).font(.system(size: 17, weight: .bold)).multilineTextAlignment(.center).lineLimit(2)
            HStack(spacing: 8) {
                if !card.number.isEmpty {
                    Text("#\(card.number)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.soft)
                }
                if !card.rarity.isEmpty {
                    Text(card.rarity).font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.1)))
                }
            }
            Text(money(card.price)).font(.system(size: 28, weight: .heavy)).monospacedDigit()
                .foregroundStyle(hot ? Theme.gold : Theme.value)
            Text("Tap to look closer").font(.system(size: 11)).foregroundStyle(Theme.soft)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(RadialGradient(colors: [(hot ? Theme.gold : Theme.accentText).opacity(0.16), Color.white.opacity(0.03)],
                                     center: .top, startRadius: 10, endRadius: 320))
        )
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.08)))
        .padding(.horizontal, 16)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { glow = true }
        }
    }
}

private struct PackResultRow: View {
    @Binding var pack: OpenedPack
    let onView: (OwnedCard) -> Void
    @EnvironmentObject var tycoon: TycoonStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Pack \(pack.number)").font(.system(size: 15, weight: .bold))
                Text(money(pack.value)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.value)
                Spacer()
                if pack.decided {
                    Text(pack.sold ? "Sold" : "Kept")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.soft)
                } else {
                    Button {
                        tycoon.keep(pack)
                        pack.decided = true
                    } label: {
                        Text("Keep Pack")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 36)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.springy)
                    Button {
                        tycoon.sell(pack)
                        SFX.play(.coin)
                        pack.decided = true
                        pack.sold = true
                    } label: {
                        Text("Sell Pack")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 36)
                            .glowButton(Theme.mint)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.springy)
                }
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(pack.cards.reversed()) { card in
                        VStack(spacing: 3) {
                            RemoteImage(urls: card.smallImages)
                                .frame(width: 92, height: 128)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                            Text(money(card.price)).font(.system(size: 12, weight: .bold))
                                .foregroundStyle(card.price >= 5 ? Theme.gold : Theme.value)
                        }
                        .onTapGesture { onView(card) }
                    }
                }
                .padding(.horizontal, 16)
            }
            .opacity(pack.sold ? 0.4 : 1)
        }
    }
}

// MARK: - Holding one card

struct TycoonCardViewer: View {
    let card: OwnedCard
    /// True when the card is in your binders (so it can be sold from here)
    let owned: Bool
    @EnvironmentObject var tycoon: TycoonStore
    @Environment(\.dismiss) private var dismiss
    @State private var opened = Date()
    @State private var sold = false
    @State private var grading = false
    @State private var sentOff = false
    @State private var showFacts = false

    var body: some View {
        ZStack {
            ViewerBackdrop()
            VStack(spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "arrow.left").font(.system(size: 16, weight: .bold))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        Button { showFacts = true } label: {
                            Image(systemName: "info").font(.system(size: 16, weight: .bold))
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                        }
                        .accessibilityLabel("Fun facts")
                        ShareCardButton(info: ShareInfo(name: card.name, setLine: "\(card.setDate.map { String($0.prefix(4)) + " " } ?? "")\(card.setName)",
                                                        price: card.price, grade: card.grade, images: card.largeImages))
                        if owned && !sold && tycoon.cards.contains(card) {
                            GiftButton(item: TradeItem(card: card), onSent: { dismiss() })
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8)
                Spacer(minLength: 8)
                let w: CGFloat = min(UIScreen.main.bounds.width * 0.56, 260)
                if card.isSlab {
                    let sw: CGFloat = w * 0.92
                    TiltView(width: sw, aspect: SlabCase.aspect, thickness: sw * 0.04, corner: sw * 0.045,
                             edge: Color(hex: 0xaeb6bf), holo: 0, glass: true,
                             entrance: opened) {
                        SlabCase(facts: card.slabFacts).frame(width: sw, height: sw / SlabCase.aspect)
                    } back: {
                        PlainSlabBack(cert: card.cert ?? "").frame(width: sw, height: sw / SlabCase.aspect)
                    }
                } else {
                    TiltView(width: w, aspect: 63.0 / 88.0, thickness: max(2, w * 0.009), corner: w * 0.045,
                             edge: Color(hex: 0xdedbd2), holo: 0, entrance: opened) {
                        RemoteImage(urls: card.largeImages).frame(width: w, height: w / (63.0 / 88.0))
                            .overlay(HoloOverlay(spec: HoloSpec(card: card)))
                    } back: {
                        CardBack().frame(width: w, height: w / (63.0 / 88.0))
                    }
                }
                Spacer(minLength: 40)
                Text(money(card.price)).font(.system(size: 38, weight: .bold)).monospacedDigit()
                if card.estimated == true && !card.isSlab {
                    Text("Estimate: no recent sales, so this is the cheapest listing")
                        .font(.system(size: 11)).foregroundStyle(.orange)
                }
                Text(card.name + (card.grade.map { " · \(gradeName($0)) \($0)" } ?? ""))
                    .font(.system(size: 16, weight: .medium)).multilineTextAlignment(.center).lineLimit(2)
                Text("\(card.setName) · \(card.number) · \(card.rarity)")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft).multilineTextAlignment(.center)
                    .padding(.top, 4).padding(.horizontal, 24)
                PriceChart(productID: card.isSlab ? nil : card.cardID)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                Spacer(minLength: 10)
                if owned && !card.isSlab && !sold {
                    Button { grading = true } label: {
                        Label("Grade this card", systemImage: "seal.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Theme.gold)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Capsule().stroke(Theme.gold.opacity(0.8), lineWidth: 1.5))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                }
                if owned {
                    SplitActionBar(sold: sold, sellTitle: "Sell \(money(tycoon.sellValue(card.price)))",
                                   onSell: {
                                       tycoon.sell(card)
                                       SFX.play(.coin)
                                       sold = true
                                       Haptics.notify(.success)
                                   }, onKeep: { dismiss() })
                        .padding(.horizontal, 16)
                }
                Text("Drag to tilt · swipe across or double-tap to flip")
                    .font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.4))
                    .padding(.top, 10).padding(.bottom, 8)
            }
        }
        .foregroundStyle(Color.white)
        .sheet(isPresented: $grading, onDismiss: { if sentOff { dismiss() } }) {
            GradeSheet(card: card, onSent: { sentOff = true })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .background(Color.clear.sheet(isPresented: $showFacts) {
            CardFactsView(cardID: String(card.cardID), name: card.name, set: card.setName,
                          year: Int((card.setDate ?? "").prefix(4)) ?? 0, price: card.price, images: card.largeImages)
        })
        .task {
            // screenshot step only: open the grading sheet by itself
            if TycoonStore.quickGrading && owned && !card.isSlab {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                grading = true
            }
        }
    }
}

// MARK: - Binders

struct TycoonBinders: View {
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData

    private struct Shelf: Identifiable {
        let id: String
        let name: String
        let unique: Int
        let total: Int
        let value: Double
        let top: [OwnedCard]
    }

    private var shelves: [Shelf] {
        let grouped = Dictionary(grouping: tycoon.cards, by: { $0.setID })
        var list: [Shelf] = []
        for (id, cards) in grouped {
            let info: TycoonSetInfo? = data.sets.first { $0.id == id }
            let unique: Int = Set(cards.map { $0.cardID }).count
            let top: [OwnedCard] = Array(cards.sorted { $0.price > $1.price }.prefix(6))
            list.append(Shelf(id: id, name: cards.first?.setName ?? id, unique: unique,
                              total: info?.count ?? max(unique, 1), value: cards.reduce(0) { $0 + $1.price }, top: top))
        }
        return list.sorted { $0.value > $1.value }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if tycoon.cards.isEmpty {
                    Text("Nothing here yet. Rip some packs in the shop.").foregroundStyle(Theme.soft).padding(.top, 30)
                }
                ForEach(shelves) { shelf in
                    NavigationLink {
                        BinderDetail(setID: shelf.id, setName: shelf.name)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(shelf.name).font(.system(size: 16, weight: .bold)).lineLimit(1)
                                Spacer()
                                Text(money(shelf.value)).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.value)
                            }
                            HStack {
                                Text("\(shelf.unique) / \(shelf.total) collected")
                                    .font(.system(size: 12)).foregroundStyle(Theme.soft)
                                if tycoon.stats.completedSets.contains(shelf.id) {
                                    Label("COMPLETE", systemImage: "checkmark.seal.fill")
                                        .font(.system(size: 10, weight: .heavy))
                                        .foregroundStyle(Color.black)
                                        .padding(.horizontal, 7).padding(.vertical, 3)
                                        .background(Capsule().fill(Theme.gold))
                                } else {
                                    Text("Finish it: +\(money(TycoonStore.setReward(data.sets.first { $0.id == shelf.id } ?? TycoonView.placeholderSet), cents: false))")
                                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.gold.opacity(0.8))
                                }
                            }
                            GlowBar(value: Double(shelf.unique), total: Double(max(shelf.total, shelf.unique)))
                                .tint(tycoon.stats.completedSets.contains(shelf.id) ? Theme.gold : Theme.accentText)
                            HStack(spacing: 6) {
                                ForEach(shelf.top) { c in
                                    RemoteImage(urls: c.smallImages).frame(width: 46, height: 64)
                                }
                            }
                        }
                        .padding(14)
                        .glowCard()
                        .overlay(RoundedRectangle(cornerRadius: 20)
                            .stroke(tycoon.stats.completedSets.contains(shelf.id) ? Theme.gold : Theme.line,
                                    lineWidth: tycoon.stats.completedSets.contains(shelf.id) ? 1.5 : 1))
                    }
                    .buttonStyle(.springy)
                }
            }
            .padding(16)
        }
        .background(AppBackground())
        .foregroundStyle(Color.white)
        .navigationTitle("Binders")
    }
}

struct BinderDetail: View {
    let setID: String
    let setName: String
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData
    @State private var set: TycoonSet?
    @State private var showMissing = false
    @State private var viewing: OwnedCard?
    @State private var soldNote = ""

    private var owned: [Int: [OwnedCard]] {
        Dictionary(grouping: tycoon.cards.filter { $0.setID == setID }, by: { $0.cardID })
    }

    private var list: [TycoonCard] {
        let all: [TycoonCard] = set?.cards ?? []
        let sorted: [TycoonCard] = all.sorted { $0.price > $1.price }
        return showMissing ? sorted.filter { owned[$0.id] == nil } : sorted.filter { owned[$0.id] != nil }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                GlowPicker("Show", selection: $showMissing, [(false, "Owned (\(owned.count))"), (true, "Missing")])
                HStack {
                    Button("Sell dupes") {
                        let n: Int = tycoon.sellDuplicates(in: setID)
                        soldNote = n == 0 ? "No duplicates to sell" : "Sold \(n) duplicate\(n == 1 ? "" : "s")"
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .glowButton(Theme.mint)
                    Text(soldNote).font(.system(size: 12)).foregroundStyle(Theme.soft)
                    Spacer()
                }
                if set == nil { ProgressView().padding() }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 10) {
                    ForEach(list) { card in
                        let mine: [OwnedCard] = owned[card.id] ?? []
                        VStack(spacing: 3) {
                            RemoteImage(urls: card.smallImages)
                                .frame(height: 150)
                                .saturation(mine.isEmpty ? 0 : 1)
                                .opacity(mine.isEmpty ? 0.45 : 1)
                                .overlay(alignment: .topTrailing) {
                                    if mine.count > 1 {
                                        Text("×\(mine.count)").font(.system(size: 11, weight: .heavy))
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(Capsule().fill(Color.black.opacity(0.75)))
                                    }
                                }
                            Text(money(card.price)).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.value)
                        }
                        .onTapGesture { if let first = mine.first { viewing = first } }
                    }
                }
            }
            .padding(16)
        }
        .background(AppBackground())
        .foregroundStyle(Color.white)
        .navigationTitle(setName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let info = data.sets.first(where: { $0.id == setID }) { set = await data.load(info) }
        }
        .fullScreenCover(item: $viewing) { c in TycoonCardViewer(card: c, owned: true) }
    }
}
