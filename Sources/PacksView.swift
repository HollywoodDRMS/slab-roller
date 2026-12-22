import SwiftUI

// MARK: - Shared bits

/// Play-money balance pill with the $50 reset
struct BalancePill: View {
    @EnvironmentObject var store: Store
    @State private var confirmReset = false

    var body: some View {
        Button { confirmReset = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "dollarsign")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color.black.opacity(0.82))
                    .frame(width: 24, height: 24)
                    .background(LitFill(color: Theme.value, shape: Circle(), glow: 0.4))
                Text(money(store.balance))
                    .monospacedDigit()
                    .rolling(store.balance)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.soft)
            }
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .padding(.leading, 8).padding(.trailing, 12)
            .frame(height: 40)
            .quietButton()
        }
        .accessibilityLabel("Play money \(money(store.balance)). Tap to reset.")
        .confirmationDialog("Reset your play money to \(money(store.startBalance))?",
                            isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset to \(money(store.startBalance))") { store.resetBalance() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your pulls stay in your collection.")
        }
    }
}

/// A pack pull shown in a slab, with the real card picture
/// A pack pull: graded cards sit in a slab, raw cards are shown as the bare card
struct PullSlabView: View {
    let pull: PackPull
    var compact = false

    var body: some View {
        if pull.grade == nil {
            RawCardView(pull: pull, compact: compact)
        } else {
            SlabCase(pull: pull)
        }
    }
}

/// A raw (ungraded) card: just the card, no case
struct RawCardView: View {
    let pull: PackPull
    var compact = false

    var body: some View {
        RemoteImage(urls: compact ? pull.smallImages : pull.largeImages)
            .aspectRatio(63.0 / 88.0, contentMode: .fit)
            .overlay {
                if !compact { HoloOverlay(spec: HoloSpec(pull: pull)) }
            }
            .clipShape(RoundedRectangle(cornerRadius: compact ? 5 : 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 5 : 14, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
    }
}

// MARK: - Packs tab

/// Which pack to open, and how many
struct OpenRequest: Identifiable {
    let id = UUID()
    let tier: PackTier
    let count: Int
}

/// x1 / x3 / x5 / x10 chips above the Open button
struct CountPicker: View {
    @Binding var count: Int
    /// The chosen one is lit in the pack's own colour
    let fill: Color

    static let choices: [Int] = [1, 3, 5, 10]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(CountPicker.choices, id: \.self) { n in
                Button {
                    count = n
                    Haptics.select()
                } label: {
                    Text("×\(n)")
                        .font(.system(size: 15, weight: .bold))
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(count == n ? Color.white : Theme.soft)
                        .background {
                            let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
                            if count == n {
                                LitFill(color: fill, shape: shape, glow: 0.35)
                            } else {
                                shape.fill(Color.white.opacity(0.05))
                                    .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
                            }
                        }
                }
                .buttonStyle(.springy)
            }
        }
    }
}

struct PacksView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var pool: PoolStore
    /// Starts on Basic ($5); the screenshot step can pick another with "-startPack 6"
    @State private var index = UserDefaults.standard.object(forKey: "startPack") == nil
        ? 3 : min(max(UserDefaults.standard.integer(forKey: "startPack"), 0), Packs.tiers.count - 1)
    @State private var oddsFor: PackTier?
    @State private var opening: OpenRequest?
    @State private var autoOpened = false
    /// How many packs the Open button opens
    @State private var count = 1
    @ObservedObject private var wife = WifeCards.shared

    private var total: Double { tier.price * Double(count) }
    private var openLabel: String {
        let cost: String = money(total, cents: total < 10)
        if !store.canOpen(tier, count: count) { return "Need \(cost) play money" }
        return count == 1 ? "Open for \(cost)" : "Open \(count) for \(cost)"
    }

    private var tier: PackTier { Packs.tiers[index] }

    var body: some View {
        let style = PackStyle.of(tier)
        ZStack {
            StreakBackground(accent: style.accent)
            VStack(spacing: 12) {
                HStack {
                    Text("Packs").font(.system(size: 30, weight: .heavy))
                    Spacer()
                    AdventButton { tier, n in opening = OpenRequest(tier: tier, count: n) }
                    CardOfDayButton()
                    BalancePill()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                EventStrip { tier, n in opening = OpenRequest(tier: tier, count: n) }
                PackCarousel(index: $index)
                    .frame(maxHeight: 400)

                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tier.name)
                            .font(.system(size: 25, weight: .heavy))
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("Pack \(index + 1) of \(Packs.tiers.count)")
                            .font(.system(size: 13)).foregroundStyle(Theme.soft).monospacedDigit()
                    }
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: index)
                    Spacer()
                    Button { oddsFor = tier } label: {
                        Label("What's inside", systemImage: "eye.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .quietButton()
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.springy)
                    .foregroundStyle(.white)
                }
                .padding(.horizontal, 20)

                // the most you can pull is the headline; the least and the odds sit either side of it
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("At least").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.soft)
                        let low: Double = tier.wife ? wife.cheapest(pool) : tier.minValue
                        Text(money(low, cents: low < 10))
                            .font(.system(size: 17, weight: .bold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: 84, alignment: .leading)
                    Spacer(minLength: 0)
                    VStack(spacing: 1) {
                        Text("Up to").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.soft)
                        Text(money(tier.wife ? wife.best(pool) : tier.maxValue, cents: false))
                            .font(.system(size: 32, weight: .heavy))
                            .monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .foregroundStyle(style.accent)
                            .shadow(color: style.accent.opacity(0.55), radius: 12)
                    }
                    Spacer(minLength: 0)
                    Button { oddsFor = tier } label: {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("Odds").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.soft)
                            HStack(spacing: 2) {
                                Text(tier.wife ? "Her faves" : "Normal").font(.system(size: 15, weight: .bold))
                                    .lineLimit(1).minimumScaleFactor(0.7)
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                            }
                        }
                        .frame(minHeight: 44, alignment: .bottom)
                        .contentShape(Rectangle())
                    }
                    .frame(maxWidth: 84, alignment: .trailing)
                    .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .glowCard(style.accent)
                .padding(.horizontal, 16)

                VStack(spacing: 8) {
                    CountPicker(count: $count, fill: style.button[0])
                    Button { opening = OpenRequest(tier: tier, count: count) } label: {
                        Text(openLabel)
                            .font(.system(size: 18, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .foregroundStyle(.white)
                            .background(
                                Capsule().fill(LinearGradient(colors: style.button, startPoint: .top, endPoint: .bottom))
                            )
                            .overlay(Capsule().stroke(style.accent.opacity(0.7), lineWidth: 1.2))
                            .shadow(color: style.accent.opacity(0.45), radius: 14, y: 4)
                    }
                    .disabled(!store.canOpen(tier, count: count) || pool.cards.isEmpty)
                    .opacity(store.canOpen(tier, count: count) && !pool.cards.isEmpty ? 1 : 0.5)
                    .animation(.easeInOut(duration: 0.25), value: index)

                    if pool.cards.isEmpty {
                        Text("Loading cards… check your internet.")
                            .font(.system(size: 13)).foregroundStyle(Theme.soft)
                    } else if tier.wife {
                        Text("Free, forever · every Gardevoir, Sylveon, Tinkatink & Tinkaton")
                            .font(.system(size: 12)).foregroundStyle(Color(hex: 0xffb3d9))
                    } else if store.balance < Packs.cheapest.price {
                        Button("Out of play money? Reset to \(money(store.startBalance))") { store.resetBalance() }
                            .font(.system(size: 14, weight: .semibold))
                    } else {
                        Text("Play money only · \(money(total, cents: total < 10)) kept in your pocket")
                            .font(.system(size: 12)).foregroundStyle(Theme.soft)
                    }
                }
                .padding(.horizontal, 16)
                Spacer(minLength: 6)
            }
        }
        .sheet(item: $oddsFor) { t in OddsSheet(tier: t).presentationDetents([.large]) }
        .task { _ = await wife.refresh() }
        .fullScreenCover(item: $opening) { request in OpeningView(tier: request.tier, count: request.count).holdsPopups() }
        .onAppear {
            // Used only by the screenshot step: "-autoOpen 1" opens a pack on launch
            if !autoOpened, UserDefaults.standard.integer(forKey: "autoOpen") > 0 {
                autoOpened = true
                let n: Int = max(UserDefaults.standard.integer(forKey: "autoCount"), 1)
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { opening = OpenRequest(tier: tier, count: n) }
            }
        }
    }
}

// MARK: - Odds sheet

struct OddsSheet: View {
    let tier: PackTier
    @EnvironmentObject var pool: PoolStore
    @Environment(\.dismiss) private var dismiss

    /// How often this pack gives a graded slab instead of a raw card
    private var slabLine: some View {
        let odds: Double = pool.slabOdds(for: tier) * 100
        let shown: String = odds < 0.05 ? "almost 0%" : String(format: odds < 10 ? "%.1f%%" : "%.0f%%", odds)
        return HStack(spacing: 8) {
            Image(systemName: "shield.lefthalf.filled")
                .foregroundStyle(Theme.gold)
            Text("Graded slab chance")
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            Text(shown)
                .font(.system(size: 14, weight: .bold)).monospacedDigit()
                .foregroundStyle(Theme.value)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glowCard(radius: 16)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if tier.wife { WifeOdds() } else {
                    Text("Estimated payout odds").font(.system(size: 15, weight: .semibold))
                    ForEach(Array(tier.bands.enumerated()), id: \.offset) { i, band in
                        HStack(spacing: 10) {
                            Text("\(money(band.low, cents: band.low < 10)) – \(money(band.high, cents: band.high < 10))")
                                .font(.system(size: 12))
                                .frame(width: 118, alignment: .trailing)
                                .lineLimit(1).minimumScaleFactor(0.7)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.07))
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(Packs.bandColors[i % Packs.bandColors.count])
                                        .frame(width: max(4, geo.size.width * band.percent / 60))
                                }
                            }
                            .frame(height: 26)
                            Text(String(format: "%.1f%%", band.percent))
                                .font(.system(size: 12)).monospacedDigit()
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                    if tier.oddsEstimated {
                        Text("This tier's odds weren't in your video, so they follow the pattern of the tiers around it.")
                            .font(.system(size: 12)).foregroundStyle(Theme.soft)
                    }
                    slabLine
                    }
                    Text("Card values are TCGplayer market prices (updated daily), plus PriceCharting slab prices for 28 classics.\(pool.updated.isEmpty ? "" : " Prices from \(pool.updated).")")
                        .font(.system(size: 12)).foregroundStyle(Theme.soft)

                    Text("Grails").font(.system(size: 20, weight: .bold)).padding(.top, 8)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(tier.wife ? Array(WifeCards.shared.list(pool).sorted { $0.price > $1.price }.prefix(6))
                                          : pool.grails(for: tier)) { card in
                            VStack(alignment: .leading, spacing: 4) {
                                RemoteImage(urls: card.smallImages)
                                .frame(height: 170)
                                .frame(maxWidth: .infinity)
                                Text(card.name + (card.grade.map { " · \(gradeWord($0)) \($0)" } ?? ""))
                                    .font(.system(size: 13)).lineLimit(1)
                                Text(money(card.price)).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.value)
                            }
                            .padding(10)
                            .glowCard()
                        }
                    }
                }
                .padding(16)
            }
            .background(AppBackground(PackStyle.of(tier).accent, Theme.accent))
            .navigationTitle(tier.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

extension PackTier: Equatable {
    static func == (a: PackTier, b: PackTier) -> Bool { a.id == b.id }
}
