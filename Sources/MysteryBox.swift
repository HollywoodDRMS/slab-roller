import SwiftUI

// Mystery boxes (Tycoon): pay a set price, spin, and rip whatever real booster pack it lands on,
// Pokémon or One Piece. Cheaper packs come up most; pricey vintage packs are rare.
// Odds are worked out from today's pack prices so a box pays back about 85% on average, like real mystery boxes.

struct MysteryTier: Identifiable, Hashable {
    let id: String
    let name: String
    let price: Double
    let low: Double     // cheapest pack it can give
    let high: Double    // dearest pack it can give
    let colors: [Color]

    static let all: [MysteryTier] = [
        MysteryTier(id: "classic", name: "Mystery Box", price: 14.99, low: 4, high: 500,
                    colors: [Color(hex: 0x2b6fe0), Color(hex: 0x7a3fe0)]),
        MysteryTier(id: "premium", name: "Premium Mystery", price: 74.99, low: 15, high: 2_500,
                    colors: [Color(hex: 0xb8306a), Color(hex: 0xf08a2a)]),
        MysteryTier(id: "grail", name: "Grail Mystery", price: 499.99, low: 80, high: 12_000,
                    colors: [Color(hex: 0x8a6510), Color(hex: 0xf3cf5a)]),
    ]
}

struct MysteryOdds {
    let entries: [(info: TycoonSetInfo, pack: TycoonProduct, chance: Double)]

    /// Weight each pack by 1/price^a, with `a` picked so the average pack is worth 85% of the box
    init(tier: MysteryTier, sets: [TycoonSetInfo]) {
        let packs: [(TycoonSetInfo, TycoonProduct)] = sets.compactMap { s in
            guard let p = s.pack, p.price >= tier.low, p.price <= tier.high else { return nil }
            return (s, p)
        }
        guard !packs.isEmpty else { entries = []; return }
        let target: Double = tier.price * 0.85
        func mean(_ a: Double) -> Double {
            let w = packs.map { pow($0.1.price, -a) }
            let total = w.reduce(0, +)
            return zip(packs, w).reduce(0) { $0 + $1.0.1.price * $1.1 } / total
        }
        var best: Double = 1
        var bestGap = Double.infinity
        var a: Double = 0
        while a <= 6 {
            let gap = abs(mean(a) - target)
            if gap < bestGap { bestGap = gap; best = a }
            a += 0.02
        }
        let w = packs.map { pow($0.1.price, -best) }
        let total = w.reduce(0, +)
        entries = zip(packs, w).map { (info: $0.0.0, pack: $0.0.1, chance: $0.1 / total) }
            .sorted { $0.pack.price > $1.pack.price }
    }

    func roll() -> (info: TycoonSetInfo, pack: TycoonProduct)? {
        guard !entries.isEmpty else { return nil }
        let e = pickWeighted(entries) { $0.chance }
        return (e.info, e.pack)
    }
}

/// The row on the Tycoon screen
struct MysteryEntryRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "questionmark.square.dashed")
                .font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(LinearGradient(colors: [Color(hex: 0x2b6fe0), Color(hex: 0x7a3fe0)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text("Mystery boxes").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                Text("A random real pack: Pokémon or One Piece").font(.system(size: 12)).foregroundStyle(Theme.soft)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Theme.soft)
        }
        .padding(12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
    }
}

struct MysteryBoxView: View {
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData
    @State private var tier: MysteryTier = MysteryTier.all[0]
    @State private var spinning: SpinResult?
    @State private var odds = false
    @State private var error = ""
    @State private var loading = false

    struct SpinResult: Identifiable {
        let id = UUID()
        let tier: MysteryTier
        let strip: [(TycoonSetInfo, TycoonProduct)]
        let winner: Int
    }

    private var currentOdds: MysteryOdds { MysteryOdds(tier: tier, sets: data.sets) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(MysteryTier.all) { t in
                    Button { tier = t } label: { tierCard(t) }.buttonStyle(.springy)
                }
                Button { odds = true } label: {
                    Label("What's inside \(tier.name)", systemImage: "eye").font(.system(size: 14, weight: .semibold))
                }
                if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Color(hex: 0xff6b6b)) }
                Button(action: spin) {
                    Text(loading ? "Shuffling packs…" : (tycoon.balance >= tier.price ? "Open \(tier.name) · \(money(tier.price))" : "Need \(money(tier.price))"))
                        .font(.system(size: 18, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 16)
                        .background(LinearGradient(colors: tier.colors, startPoint: .leading, endPoint: .trailing),
                                    in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }
                .disabled(tycoon.balance < tier.price || currentOdds.entries.isEmpty || loading)
                .opacity(tycoon.balance >= tier.price ? 1 : 0.5)
                Text("Tycoon balance: \(money(tycoon.balance)) · play money only")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft)
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle("Mystery boxes")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $odds) { MysteryOddsSheet(tier: tier, odds: currentOdds).presentationDetents([.large]) }
        .fullScreenCover(item: $spinning) { s in MysterySpin(result: s).holdsPopups() }
        .task {
            if data.sets.isEmpty { await data.refresh() }
            if UserDefaults.standard.bool(forKey: "autoMystery") {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                spin()
            }
        }
    }

    private func tierCard(_ t: MysteryTier) -> some View {
        let picked = t == tier
        let o = MysteryOdds(tier: t, sets: data.sets)
        return HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: t.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "questionmark").font(.system(size: 30, weight: .black)).foregroundStyle(.white)
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(t.name).font(.system(size: 17, weight: .heavy)).foregroundStyle(.white)
                Text("\(o.entries.count) packs · up to \(money(o.entries.first?.pack.price ?? t.high, cents: false))")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft)
            }
            Spacer()
            Text(money(t.price)).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.value)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(picked ? Color.white.opacity(0.08) : Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(picked ? t.colors[1] : Theme.line, lineWidth: picked ? 2 : 1))
    }

    private func spin() {
        let o = currentOdds
        guard tycoon.balance >= tier.price, let win = o.roll() else { return }
        // a long strip of random packs (by the same odds) with the winner near the end
        var strip: [(TycoonSetInfo, TycoonProduct)] = (0..<44).compactMap { _ in o.roll() }
        let winner = 38
        if strip.count > winner { strip[winner] = (win.info, win.pack) } else { return }
        let result = SpinResult(tier: tier, strip: strip, winner: winner)
        loading = true
        Task {
            // load the pack pictures first, so the strip isn't blank while it spins (2.5 s at most)
            var seen = Set<URL>()
            let lists = strip.map { $0.1.imageURLs }.filter { $0.first.map { seen.insert($0).inserted } ?? false }
            await withTaskGroup(of: Void.self) { group in
                for urls in lists { group.addTask { _ = await PackPictures.load(urls) } }
                group.addTask { try? await Task.sleep(nanoseconds: 2_500_000_000) }
                await group.next()
                group.cancelAll()
            }
            loading = false
            spinning = result
        }
    }
}

struct MysteryOddsSheet: View {
    let tier: MysteryTier
    let odds: MysteryOdds

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Every pack between \(money(tier.low, cents: false)) and \(money(tier.high, cents: false)) can come out. Cheaper packs come up more; the odds are set from today's prices so a box is worth about 85% of what it costs on average.")
                        .font(.system(size: 12)).foregroundStyle(Theme.soft)
                }
                ForEach(odds.entries, id: \.info.id) { e in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.info.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text("\(e.info.isOnePiece ? "One Piece" : "Pokémon") · \(money(e.pack.price))")
                                .font(.system(size: 11)).foregroundStyle(Theme.soft)
                        }
                        Spacer()
                        Text(e.chance < 0.001 ? "<0.1%" : String(format: "%.1f%%", e.chance * 100))
                            .font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(Theme.value)
                    }
                    .listRowBackground(Theme.panel)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(tier.name)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// The spin: a strip of pack pictures slides past and slows to a stop on your pack, then you rip it
struct MysterySpin: View {
    let result: MysteryBoxView.SpinResult
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData
    @Environment(\.dismiss) private var dismiss
    @State private var offset: CGFloat = 0
    @State private var landed = false
    @State private var opened: OpenedProduct?
    @State private var paid = false
    @State private var error = ""

    private let itemW: CGFloat = 120
    private let gap: CGFloat = 14
    private var win: (TycoonSetInfo, TycoonProduct) { result.strip[result.winner] }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            FXBokeh(count: 40, seed: 9)
            VStack(spacing: 22) {
                Text(result.tier.name.uppercased()).font(.system(size: 13, weight: .heavy)).tracking(1.2).foregroundStyle(Theme.soft)
                GeometryReader { geo in
                    let center = geo.size.width / 2
                    HStack(spacing: gap) {
                        ForEach(Array(result.strip.enumerated()), id: \.offset) { i, item in
                            packTile(item, highlight: landed && i == result.winner)
                        }
                    }
                    .offset(x: center - itemW / 2 + offset)
                    .overlay(alignment: .topLeading) {
                        // the marker in the middle
                        Rectangle().fill(Theme.gold).frame(width: 3, height: 200).offset(x: center - 1.5, y: -10)
                            .shadow(color: Theme.gold, radius: 6)
                    }
                }
                .frame(height: 180)
                if landed {
                    VStack(spacing: 6) {
                        Text(win.0.name).font(.system(size: 20, weight: .heavy)).multilineTextAlignment(.center)
                        Text("\(win.0.isOnePiece ? "One Piece" : "Pokémon") pack · worth \(money(win.1.price))")
                            .font(.system(size: 14)).foregroundStyle(win.1.price >= result.tier.price ? Theme.value : Theme.soft)
                    }
                    .transition(.scale.combined(with: .opacity))
                    Button(action: rip) {
                        Text("Rip it").font(.system(size: 18, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 16)
                            .background(LinearGradient(colors: result.tier.colors, startPoint: .leading, endPoint: .trailing),
                                        in: RoundedRectangle(cornerRadius: 14))
                    }
                    .padding(.horizontal, 24)
                }
                if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Color(hex: 0xff6b6b)) }
            }
            .foregroundStyle(.white)
        }
        .onAppear(perform: start)
        .fullScreenCover(item: $opened, onDismiss: { dismiss() }) { o in TycoonRip(opened: o).holdsPopups() }
    }

    private func packTile(_ item: (TycoonSetInfo, TycoonProduct), highlight: Bool) -> some View {
        VStack(spacing: 6) {
            PackImage(urls: item.1.imageURLs)
                .aspectRatio(contentMode: .fit)
                .frame(width: itemW, height: 140)
            Text(money(item.1.price, cents: false)).font(.system(size: 12, weight: .bold))
                .foregroundStyle(highlight ? Theme.gold : Theme.soft)
        }
        .frame(width: itemW)
        .scaleEffect(highlight ? 1.12 : 1)
        .shadow(color: highlight ? Theme.gold.opacity(0.8) : .clear, radius: 16)
    }

    private func start() {
        // pay up front, then spin
        guard !paid, tycoon.balance >= result.tier.price else { return }
        tycoon.balance -= result.tier.price
        tycoon.spent += result.tier.price
        paid = true
        SFX.play(.whoosh)
        let target: CGFloat = -CGFloat(result.winner) * (itemW + gap) + CGFloat.random(in: -40...40)
        withAnimation(.timingCurve(0.12, 0.8, 0.2, 1, duration: 4.2)) { offset = target }
        // ticks as packs pass the marker
        for i in 0..<26 {
            let t: Double = 4.2 * (1 - pow(1 - Double(i) / 26, 0.45))
            DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                SFX.play(.flick, volume: 0.5, pitch: 1.2)
                Haptics.select()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.3) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                offset = -CGFloat(result.winner) * (itemW + gap)
                landed = true
            }
            SFX.play(win.1.price >= result.tier.price ? .ding : .reveal)
            Haptics.pull(level: Haptics.level(price: win.1.price))
            if UserDefaults.standard.bool(forKey: "autoMystery") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { rip() }
            }
        }
    }

    private func rip() {
        Task {
            guard let set = await data.load(win.0) else { error = "Couldn't load that set. Check your internet."; return }
            // already paid: the pack is "free" here, but results show what the box cost
            let pack = TycoonProduct(kind: "pack", name: win.1.name, price: 0, image: win.1.image)
            guard let packs = tycoon.buy(pack, set: set) else { return }
            opened = OpenedProduct(set: set,
                                   product: TycoonProduct(kind: "pack", name: win.1.name, price: result.tier.price, image: win.1.image),
                                   packs: packs)
        }
    }
}
