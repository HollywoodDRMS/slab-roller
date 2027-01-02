import SwiftUI

// Opening a lot at once in Tycoon: up to 10 booster boxes (360 packs) in one go. The packs fly open by themselves, the
// best pulls stop for a moment, and at the end you choose what to keep; the rest is sold together.

/// A big opening that is already paid for
struct BulkOpening: Identifiable {
    let id = UUID()
    /// "10 Booster Boxes"
    let title: String
    let setName: String
    /// The pack that's ripped on screen
    let images: [URL]
    let paid: Double
    let packs: [OpenedPack]

    /// Packs in one go at most: 10 Pokémon booster boxes
    static let limit = 360
}

/// "3 Booster Boxes", "1 Booster Pack"
func productCount(_ count: Int, _ kind: String) -> String {
    let one = productTitle(kind)
    return "\(count) " + (count == 1 ? one : one.hasSuffix("x") ? one + "es" : one + "s")
}

/// How special a card in your hands is, for any game
func rarityClass(of card: OwnedCard) -> RarityClass {
    card.game == "pokemon-jp" ? RarityClass.japanese(card.rarity, name: card.name)
                              : RarityClass.of(card.rarity, name: card.name, onePiece: card.game == "onepiece")
}

// MARK: - What to keep

enum BulkKeep: String, CaseIterable, Hashable {
    case all = "All", best = "New + hits", hits = "Hits", none = "None"
}

/// Everything about a big opening, worked out once (it can be thousands of cards)
struct BulkSummary {
    struct Stack: Identifiable {
        let card: OwnedCard
        var count: Int
        var id: Int { card.cardID }
    }
    struct RarityLine: Identifiable {
        let name: String
        let level: Int
        var count: Int
        var value: Double
        var id: String { name }
    }

    let cards: [OwnedCard]
    /// What all packs up to this one were worth
    let running: [Double]
    let hits: [Stack]
    let rarities: [RarityLine]
    let best: OwnedCard?
    /// The pulls worth stopping for, by pack
    let highlights: [Int: OwnedCard]
    private let hitIDs: Set<UUID>
    /// The first copy of every card you don't have yet
    let newIDs: Set<UUID>

    static func isHit(_ card: OwnedCard) -> Bool {
        let c = rarityClass(of: card)
        // Leaders are in every third One Piece pack: only the valuable ones count
        return card.price >= 5 || (c != .leader && rarityLevel(c) >= 2)
    }

    init(packs: [OpenedPack], owned: [OwnedCard]) {
        cards = packs.flatMap(\.cards)
        var sum = 0.0
        running = packs.map { sum += $0.value; return sum }
        var have = Set(owned.map(\.cardID)), new = Set<UUID>(), hit = Set<UUID>()
        var stacks: [Int: Stack] = [:], lines: [String: RarityLine] = [:]
        for c in cards {
            if have.insert(c.cardID).inserted { new.insert(c.id) }
            if BulkSummary.isHit(c) {
                hit.insert(c.id)
                stacks[c.cardID, default: Stack(card: c, count: 0)].count += 1
            }
            let name = c.rarity.isEmpty ? "Other" : c.rarity
            lines[name, default: RarityLine(name: name, level: rarityLevel(rarityClass(of: c)), count: 0, value: 0)].count += 1
            lines[name]?.value += c.price
        }
        newIDs = new
        hitIDs = hit
        hits = stacks.values.sorted { $0.card.price > $1.card.price }
        rarities = lines.values.sorted { $0.level == $1.level ? $0.value > $1.value : $0.level > $1.level }
        best = cards.max { $0.price < $1.price }
        // the 8 best, at most one per pack
        let top = packs.enumerated().compactMap { i, p in p.cards.filter(BulkSummary.isHit).max { $0.price < $1.price }.map { (i, $0) } }
            .sorted { $0.1.price > $1.1.price }.prefix(8)
        highlights = Dictionary(uniqueKeysWithValues: top.map { ($0.0, $0.1) })
    }

    var total: Double { running.last ?? 0 }
    var hitCount: Int { hitIDs.count }

    func keeps(_ card: OwnedCard, _ choice: BulkKeep) -> Bool {
        switch choice {
        case .all: return true
        case .best: return hitIDs.contains(card.id) || newIDs.contains(card.id)
        case .hits: return hitIDs.contains(card.id)
        case .none: return false
        }
    }
}

// MARK: - The opening

struct BulkRip: View {
    let opening: BulkOpening
    @EnvironmentObject var tycoon: TycoonStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var summary: BulkSummary?
    @State private var showResults = false
    @State private var ready = false
    @State private var opened = 0
    /// The pull being shown big right now
    @State private var star: OwnedCard?
    @State private var starAt = Date()
    /// Good pulls so far, best first
    @State private var shelf: [OwnedCard] = []
    @State private var viewing: OwnedCard?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            DustField(count: 50, seed: 5)
            if let summary {
                if showResults {
                    BulkResults(opening: opening, summary: summary, onView: { viewing = $0 }, onDone: { finish($0) })
                } else {
                    openingStage(summary)
                    topBar
                }
            }
        }
        .foregroundStyle(Color.white)
        .task {
            guard summary == nil else { return }
            let s = BulkSummary(packs: opening.packs, owned: tycoon.cards)
            summary = s
            await play(s)
        }
        .fullScreenCover(item: $viewing) { c in TycoonCardViewer(card: c, owned: false) }
    }

    private var topBar: some View {
        VStack {
            HStack {
                Text(opening.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                Spacer()
                Button { end() } label: {
                    HStack(spacing: 4) {
                        Text("Skip")
                        Image(systemName: "forward.fill").font(.system(size: 11))
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func openingStage(_ s: BulkSummary) -> some View {
        let w: CGFloat = min(UIScreen.main.bounds.width * 0.5, 210)
        let level: Int = star.map { max(2, rarityLevel(rarityClass(of: $0))) } ?? 0
        return VStack(spacing: 0) {
            Spacer(minLength: 64)
            ZStack {
                if let star {
                    RevealBack(start: starAt, color: Rarity.color(level), rarity: level, width: w).frame(width: 1, height: 1)
                    RemoteImage(urls: star.largeImages)
                        .frame(width: w, height: w / (63.0 / 88.0))
                        .overlay { HoloOverlay(spec: HoloSpec(card: star), sweep: true) }
                        .clipShape(RoundedRectangle(cornerRadius: w * 0.045))
                        .overlay(RoundedRectangle(cornerRadius: w * 0.045).stroke(Rarity.color(level).opacity(0.85), lineWidth: 2))
                        .id(star.id)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    PackImage(urls: opening.images)
                        .frame(width: w, height: w / 0.62)
                        // a little shake with every pack
                        .rotationEffect(.degrees(reduceMotion || opened == 0 ? 0 : opened % 2 == 0 ? 1.6 : -1.6))
                        .scaleEffect(reduceMotion || opened % 2 == 0 ? 1 : 1.02)
                }
            }
            .frame(height: w / 0.62)
            VStack(spacing: 2) {
                Text(star?.name ?? " ").font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Text(star.map { "\($0.rarity) · \(money($0.price))" } ?? " ")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Rarity.color(level)).lineLimit(1)
            }
            .padding(.top, 14)
            Spacer(minLength: 10)
            VStack(spacing: 8) {
                if ready {
                    Text(money(opened > 0 ? s.running[opened - 1] : 0))
                        .font(.system(size: 34, weight: .heavy)).monospacedDigit().foregroundStyle(Theme.value)
                    GlowBar(value: Double(opened), total: Double(opening.packs.count)).tint(Theme.accent)
                    Text("\(opened) of \(opening.packs.count) packs").font(.system(size: 13)).foregroundStyle(Theme.soft).monospacedDigit()
                } else {
                    GettingReady()
                }
            }
            .frame(height: 84)
            .padding(.horizontal, 30)
            // the best so far
            HStack(spacing: 8) {
                ForEach(shelf) { c in
                    VStack(spacing: 3) {
                        RemoteImage(urls: c.smallImages).frame(width: 56, height: 78).clipShape(RoundedRectangle(cornerRadius: 4))
                        Text(money(c.price)).font(.system(size: 11, weight: .bold)).foregroundStyle(c.price >= 5 ? Theme.gold : Theme.value)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(width: 58)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(height: 98)
            .padding(.top, 14)
            .padding(.bottom, 30)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Steps

    private func play(_ s: BulkSummary) async {
        // have the pictures of the big pulls first, so none shows up blank
        await PictureCache.ready(s.highlights.values.map(\.largeImages), timeout: 6)
        guard !showResults else { return }
        ready = true
        let count = opening.packs.count
        // about 4 seconds of packs, however many there are
        let step: Double = min(0.14, max(0.012, 4.0 / Double(count)))
        let soundEvery = max(1, Int(0.16 / step))
        for i in 0..<count {
            guard !showResults, !Task.isCancelled else { return }
            opened = i + 1
            if i % soundEvery == 0 {
                SFX.play(.tear, volume: 0.45, pitch: Float.random(in: 0.95...1.15))
                Haptics.impact(.light, intensity: 0.6)
            }
            if let c = s.highlights[i] {
                let level = max(2, rarityLevel(rarityClass(of: c)))
                starAt = Date()
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.65)) { star = c }
                SFX.play(level >= 4 ? .ding : .reveal)
                Haptics.pull(level: level)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !showResults else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                    star = nil
                    shelf = Array((shelf + [c]).sorted { $0.price > $1.price }.prefix(5))
                }
            } else {
                try? await Task.sleep(nanoseconds: UInt64(step * 1_000_000_000))
            }
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
        end()
    }

    private func end() {
        guard !showResults else { return }
        withAnimation(.easeInOut(duration: 0.3)) { showResults = true }
        // wishlist cards get their celebration here
        var told = Set<Int>()
        for c in summary?.cards ?? [] where told.insert(c.cardID).inserted {
            Wishlist.shared.reveal(id: Wishlist.key(productID: c.cardID), name: c.name)
        }
    }

    private func finish(_ choice: BulkKeep) {
        guard let summary else { return }
        let kept = summary.cards.filter { summary.keeps($0, choice) }
        let sold = summary.cards.filter { !summary.keeps($0, choice) }
        tycoon.settle(keep: kept, sell: sold)
        if !sold.isEmpty { SFX.play(.coin) }
        Haptics.notify(.success)
        let pictures = kept.sorted { $0.price > $1.price }.prefix(5).map(\.smallImages)
        dismiss()
        if !pictures.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { FlyToCollection.shared.launch(Array(pictures)) }
        }
    }
}

// MARK: - The results

private struct BulkResults: View {
    let opening: BulkOpening
    let summary: BulkSummary
    let onView: (OwnedCard) -> Void
    let onDone: (BulkKeep) -> Void
    @EnvironmentObject var tycoon: TycoonStore
    @State private var choice = BulkKeep.best
    @State private var done = false

    var body: some View {
        let diff: Double = summary.total - opening.paid
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(opening.setName.uppercased()).font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(Theme.soft).lineLimit(1)
                HStack(alignment: .firstTextBaseline) {
                    Text(opening.title).font(.system(size: 26, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer()
                    Text((diff >= 0 ? "+" : "−") + money(abs(diff)))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(diff >= 0 ? Theme.value : Theme.loss)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill((diff >= 0 ? Theme.value : Theme.loss).opacity(0.15)))
                }
                Text("\(money(summary.total)) pulled from \(opening.packs.count) pack\(opening.packs.count == 1 ? "" : "s") · paid \(money(opening.paid))")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        StatTile(icon: "rectangle.stack.fill", value: summary.cards.count.formatted(), label: "Cards", tint: Theme.accent)
                        StatTile(icon: "star.fill", value: "\(summary.hitCount)", label: "Hits", tint: Theme.gold)
                        StatTile(icon: "sparkles", value: "\(summary.newIDs.count)", label: "New to you", tint: Theme.value)
                    }
                    .padding(.horizontal, 16)
                    if let best = summary.best {
                        BestPullSpotlight(card: best, cardCount: summary.cards.count)
                            .onTapGesture { onView(best) }
                    }
                    if !summary.hits.isEmpty {
                        Text("Hits").font(.system(size: 18, weight: .bold)).padding(.horizontal, 16)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                            ForEach(summary.hits) { s in hit(s) }
                        }
                        .padding(.horizontal, 16)
                    }
                    Text("Everything you pulled").font(.system(size: 18, weight: .bold)).padding(.horizontal, 16)
                    VStack(spacing: 10) {
                        ForEach(summary.rarities) { r in
                            HStack {
                                Circle().fill(Rarity.color(r.level)).frame(width: 8, height: 8)
                                Text(r.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(r.count.formatted()).font(.system(size: 14, weight: .bold)).monospacedDigit()
                                Text(money(r.value)).font(.system(size: 13)).foregroundStyle(Theme.soft).monospacedDigit()
                                    .frame(minWidth: 84, alignment: .trailing)
                            }
                        }
                    }
                    .padding(14)
                    .glowCard()
                    .padding(.horizontal, 16)
                }
                .padding(.vertical, 8)
            }
            footer
        }
        .foregroundStyle(Color.white)
    }

    private func hit(_ s: BulkSummary.Stack) -> some View {
        Button { onView(s.card) } label: {
            VStack(spacing: 3) {
                RemoteImage(urls: s.card.smallImages)
                    .aspectRatio(63.0 / 88.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(alignment: .topTrailing) {
                        if s.count > 1 {
                            Text("×\(s.count)").font(.system(size: 12, weight: .heavy))
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Capsule().fill(Color.black.opacity(0.78)))
                                .padding(5)
                        }
                    }
                Text(money(s.card.price)).font(.system(size: 12, weight: .bold))
                    .foregroundStyle(s.card.price >= 5 ? Theme.gold : Theme.value)
            }
        }
        .buttonStyle(.springy)
        .accessibilityLabel("\(s.card.name), \(s.count)")
    }

    private var footer: some View {
        let sold = summary.cards.filter { !summary.keeps($0, choice) }
        let keep: Int = summary.cards.count - sold.count
        let gain: Double = tycoon.sellValue(sold.reduce(0) { $0 + $1.price })
        return VStack(spacing: 10) {
            HStack {
                Text("What to keep").font(.system(size: 14, weight: .bold))
                Spacer()
                Text(hint).font(.system(size: 12)).foregroundStyle(Theme.soft).lineLimit(1).minimumScaleFactor(0.8)
            }
            GlowPicker("What to keep", selection: $choice, BulkKeep.allCases.map { ($0, $0.rawValue) })
            Button {
                guard !done else { return }
                done = true
                onDone(choice)
            } label: {
                Text(sold.isEmpty ? "Keep all \(keep.formatted())" : keep == 0 ? "Sell all for \(money(gain))"
                     : "Keep \(keep.formatted()), sell \(sold.count.formatted()) for \(money(gain))")
                    .font(.system(size: 17, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .glowButton(Theme.mint, radius: 18)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var hint: String {
        switch choice {
        case .all: return "Every card"
        case .best: return "Hits, and one of each new card"
        case .hits: return "Rare pulls and cards worth $5+"
        case .none: return "Sells everything"
        }
    }
}

// MARK: - How many

/// Quick amounts, and − / + for anything in between
struct AmountPicker: View {
    let kind: String
    let packsEach: Int
    @Binding var amount: Int

    static func most(packsEach: Int) -> Int { max(1, BulkOpening.limit / max(1, packsEach)) }
    private var most: Int { AmountPicker.most(packsEach: packsEach) }
    private var quick: [Int] {
        let list = kind == "pack" ? [1, 10, 36, 100] : kind == "box" ? [1, 3, 5, 10] : [1, 5, 10, 20]
        return list.filter { $0 <= most }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("How many").font(.system(size: 15, weight: .bold))
                    let packs = amount * packsEach
                    Text("\(packs) pack\(packs == 1 ? "" : "s")").font(.system(size: 12)).foregroundStyle(Theme.soft).monospacedDigit()
                }
                Spacer()
                step("minus", "One less", amount > 1) { amount -= 1 }
                Text("\(amount)").font(.system(size: 20, weight: .heavy)).monospacedDigit().frame(minWidth: 46)
                step("plus", "One more", amount < most) { amount += 1 }
            }
            GlowPicker("How many", selection: $amount, quick.map { ($0, "\($0)") }, quiet: true)
        }
        .padding(12)
        .glowCard(radius: 16)
    }

    private func step(_ icon: String, _ label: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button {
            Haptics.select()
            act()
        } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .bold))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.springy)
        .disabled(!on)
        .opacity(on ? 1 : 0.35)
        .accessibilityLabel(label)
    }
}
