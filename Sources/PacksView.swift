import SwiftUI

// MARK: - Shared bits

/// Play-money balance pill with the $50 reset
struct BalancePill: View {
    @EnvironmentObject var store: Store
    @State private var confirmReset = false

    var body: some View {
        Button { confirmReset = true } label: {
            HStack(spacing: 0) {
                Text(money(store.balance))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .monospacedDigit()
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(Theme.green)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .background(Theme.panel)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Theme.line))
        }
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
            GradedSlabView(pull: pull, compact: compact)
        }
    }
}

/// A raw (ungraded) card: just the card, no case
struct RawCardView: View {
    let pull: PackPull
    var compact = false

    var body: some View {
        RemoteImage(urls: compact ? pull.smallImages : pull.largeImages)
            .clipShape(RoundedRectangle(cornerRadius: compact ? 5 : 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 5 : 14, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .aspectRatio(63.0 / 88.0, contentMode: .fit)
    }
}

/// A graded card in its slab, with the grading label on top
private struct GradedSlabView: View {
    let pull: PackPull
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 4 : 8) {
            if compact {
                RoundedRectangle(cornerRadius: 2).fill(.white)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Theme.red, lineWidth: 2))
                    .frame(height: 14)
            } else {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(String(pull.year)) POKÉMON \(pull.set.uppercased())")
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(pull.number.isEmpty ? pull.name.uppercased() : "\(pull.name.uppercased()) #\(pull.number)")
                            .font(.system(size: 13, weight: .heavy))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(pull.tier.uppercased())
                    }
                    .font(.system(size: 10, weight: .semibold))
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 0) {
                        if let g = pull.grade {
                            Text(gradeWord(g)).font(.system(size: 10, weight: .bold))
                            Text("\(g)").font(.system(size: 22, weight: .heavy))
                        } else {
                            Text("TCGPLAYER").font(.system(size: 9, weight: .bold))
                            Text("RAW").font(.system(size: 18, weight: .heavy))
                        }
                    }
                }
                .foregroundStyle(Color(hex: 0x111111))
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 4).fill(.white))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.red, lineWidth: 3))
            }
            ZStack {
                RoundedRectangle(cornerRadius: compact ? 3 : 6).fill(Color(hex: 0x0e1012))
                RemoteImage(urls: compact ? pull.smallImages : pull.largeImages)
                .padding(compact ? 4 : 8)
            }
        }
        .padding(compact ? 5 : 10)
        .background(
            RoundedRectangle(cornerRadius: compact ? 8 : 16)
                .fill(LinearGradient(
                    colors: [Color(hex: 0xc9d0d8), Color(hex: 0x7d8791), Color(hex: 0xaab3bd), Color(hex: 0x59626b)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: compact ? 8 : 16).stroke(.white.opacity(0.35), lineWidth: compact ? 1 : 2))
        .aspectRatio(0.62, contentMode: .fit)
    }
}

// MARK: - Packs tab

struct PacksView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var pool: PoolStore
    /// Starts on Basic ($5); the screenshot step can pick another with "-startPack 6"
    @State private var index = UserDefaults.standard.object(forKey: "startPack") == nil
        ? 2 : min(max(UserDefaults.standard.integer(forKey: "startPack"), 0), Packs.tiers.count - 1)
    @State private var oddsFor: PackTier?
    @State private var opening: PackTier?
    @State private var autoOpened = false

    private var tier: PackTier { Packs.tiers[index] }

    var body: some View {
        let style = PackStyle.of(tier)
        ZStack {
            StreakBackground(accent: style.accent)
            VStack(spacing: 12) {
                HStack {
                    Text("Packs").font(.system(size: 30, weight: .heavy))
                    Spacer()
                    BalancePill()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                PackCarousel(index: $index)
                    .frame(maxHeight: 400)

                Text(tier.name)
                    .font(.system(size: 24, weight: .bold))
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: index)

                HStack(spacing: 8) {
                    Button { oddsFor = tier } label: {
                        Label("What's inside", systemImage: "eye")
                            .font(.system(size: 14, weight: .medium))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(Color.white.opacity(0.06)))
                            .overlay(Capsule().stroke(Color.white.opacity(0.12)))
                    }
                    Text("\(index + 1)/\(Packs.tiers.count)")
                        .font(.system(size: 14, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.12)))
                }
                .foregroundStyle(Color.white.opacity(0.8))

                // Min value | Max pull | Odds, with thin divider lines like a price tag
                VStack(spacing: 2) {
                    HStack(spacing: 10) {
                        Rectangle().fill(Color.white.opacity(0.15)).frame(height: 1)
                        Text("Max Pull").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.soft)
                            .fixedSize()
                        Rectangle().fill(Color.white.opacity(0.15)).frame(height: 1)
                    }
                    HStack(alignment: .lastTextBaseline) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Min Value").font(.system(size: 12)).foregroundStyle(Theme.soft)
                            Text(money(tier.minValue, cents: tier.minValue < 10))
                                .font(.system(size: 18, weight: .semibold))
                        }
                        Spacer()
                        Text(money(tier.maxValue, cents: false))
                            .font(.system(size: 30, weight: .bold))
                            .monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Spacer()
                        Button { oddsFor = tier } label: {
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("Pack odds").font(.system(size: 12)).foregroundStyle(Theme.soft)
                                HStack(spacing: 2) {
                                    Text("Normal").font(.system(size: 18, weight: .semibold))
                                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold))
                                }
                            }
                        }
                        .foregroundStyle(.white)
                    }
                }
                .padding(.horizontal, 22)

                VStack(spacing: 8) {
                    Button { opening = tier } label: {
                        Text(store.canOpen(tier) ? "Open for \(money(tier.price, cents: tier.price < 10))" : "Need \(money(tier.price, cents: tier.price < 10)) play money")
                            .font(.system(size: 18, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .foregroundStyle(.white)
                            .background(
                                Capsule().fill(LinearGradient(colors: style.button, startPoint: .top, endPoint: .bottom))
                            )
                            .overlay(Capsule().stroke(style.accent.opacity(0.7), lineWidth: 1.2))
                            .shadow(color: style.accent.opacity(0.45), radius: 14, y: 4)
                    }
                    .disabled(!store.canOpen(tier) || pool.cards.isEmpty)
                    .opacity(store.canOpen(tier) && !pool.cards.isEmpty ? 1 : 0.5)
                    .animation(.easeInOut(duration: 0.25), value: index)

                    if pool.cards.isEmpty {
                        Text("Loading cards… check your internet.")
                            .font(.system(size: 13)).foregroundStyle(Theme.soft)
                    } else if store.balance < Packs.tiers[0].price {
                        Button("Out of play money? Reset to \(money(store.startBalance))") { store.resetBalance() }
                            .font(.system(size: 14, weight: .semibold))
                    } else {
                        Text("Play money only · \(money(tier.price, cents: tier.price < 10)) kept in your pocket")
                            .font(.system(size: 12)).foregroundStyle(Theme.soft)
                    }
                }
                .padding(.horizontal, 16)
                Spacer(minLength: 6)
            }
        }
        .sheet(item: $oddsFor) { t in OddsSheet(tier: t).presentationDetents([.large]) }
        .fullScreenCover(item: $opening) { t in OpeningView(tier: t) }
        .onAppear {
            // Used only by the screenshot step: "-autoOpen 1" opens a pack on launch
            if !autoOpened, UserDefaults.standard.integer(forKey: "autoOpen") > 0 {
                autoOpened = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) { opening = tier }
            }
        }
    }
}

// MARK: - Odds sheet

struct OddsSheet: View {
    let tier: PackTier
    @EnvironmentObject var pool: PoolStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Estimated payout odds").font(.system(size: 15, weight: .semibold))
                    ForEach(Array(tier.bands.enumerated()), id: \.offset) { i, band in
                        HStack(spacing: 10) {
                            Text("\(money(band.low, cents: band.low < 10)) – \(money(band.high, cents: band.high < 10))")
                                .font(.system(size: 12))
                                .frame(width: 118, alignment: .trailing)
                                .lineLimit(1).minimumScaleFactor(0.7)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 4).fill(Theme.panel)
                                    RoundedRectangle(cornerRadius: 4)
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
                    Text("Card values are TCGplayer market prices (updated daily), plus PriceCharting slab prices for 28 classics.\(pool.updated.isEmpty ? "" : " Prices from \(pool.updated).")")
                        .font(.system(size: 12)).foregroundStyle(Theme.soft)

                    Text("Grails").font(.system(size: 20, weight: .bold)).padding(.top, 8)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(pool.grails(for: tier)) { card in
                            VStack(alignment: .leading, spacing: 4) {
                                RemoteImage(urls: card.smallImages)
                                .frame(height: 170)
                                .frame(maxWidth: .infinity)
                                Text(card.name + (card.grade.map { " · \(gradeWord($0)) \($0)" } ?? ""))
                                    .font(.system(size: 13)).lineLimit(1)
                                Text(money(card.price)).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.value)
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
                        }
                    }
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle(tier.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

// MARK: - Opening a pack

struct OpeningView: View {
    let tier: PackTier
    @EnvironmentObject var store: Store
    @EnvironmentObject var pool: PoolStore
    @Environment(\.dismiss) private var dismiss

    @State private var pull: PackPull?
    @State private var stage = 0         // 0 pack shaking, 1 pack bursting, 2 slab revealed
    @State private var shake: CGFloat = 0
    @State private var flip = 90.0
    @State private var sold = false

    var body: some View {
        ZStack {
            StreakBackground(accent: PackStyle.of(tier).accent)

            VStack(spacing: 18) {
                Spacer()
                ZStack {
                    if stage < 2 {
                        // the pack tears: the top strip rips off, the rest bursts open
                        let w: CGFloat = 230, h: CGFloat = 230 / 0.64, top: CGFloat = h * 0.15
                        ZStack {
                            PackArt(tier: tier)
                                .frame(width: w, height: h)
                                .mask(alignment: .bottom) { Rectangle().frame(height: h - top) }
                                .scaleEffect(stage == 1 ? 1.2 : 1)
                                .opacity(stage == 1 ? 0 : 1)
                            PackArt(tier: tier, shine: false)
                                .frame(width: w, height: h)
                                .mask(alignment: .top) { Rectangle().frame(height: top) }
                                .rotationEffect(.degrees(stage == 1 ? -14 : 0), anchor: .leading)
                                .offset(x: stage == 1 ? 60 : 0, y: stage == 1 ? -140 : 0)
                                .opacity(stage == 1 ? 0 : 1)
                        }
                        .modifier(Shake(amount: shake))
                        .shadow(color: PackStyle.of(tier).accent.opacity(0.5), radius: 26, y: 12)
                    }
                    if let pull, stage == 2 {
                        PullSlabView(pull: pull)
                            .frame(maxWidth: 280)
                            .rotation3DEffect(.degrees(flip), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                            .shadow(color: .black.opacity(0.6), radius: 18, y: 22)
                    }
                }
                .frame(height: 430)

                if let pull, stage == 2 {
                    VStack(spacing: 4) {
                        Text(money(pull.price))
                            .font(.system(size: 42, weight: .bold))
                            .foregroundStyle(pull.price >= tier.price ? Theme.value : .white)
                        Text(pull.name + (pull.grade.map { " · \(gradeWord($0)) \($0)" } ?? ""))
                            .font(.system(size: 17, weight: .medium))
                        Text(pull.price >= tier.price
                             ? "Hit! \(money(pull.price - tier.price)) over the pack price"
                             : "\(money(tier.price - pull.price)) under the pack price")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.soft)
                    }
                    .transition(.opacity)

                    HStack(spacing: 10) {
                        Button {
                            dismiss()
                        } label: {
                            Text(sold ? "Done" : "Keep")
                                .font(.system(size: 17, weight: .bold))
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                        }
                        Button {
                            store.sell(pull)
                            sold = true
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                        } label: {
                            Text(sold ? "Sold ✓" : "Sell for \(money(store.sellValue(pull)))")
                                .font(.system(size: 17, weight: .bold))
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.green))
                        }
                        .disabled(sold)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)

                    if store.canOpen(tier) {
                        Button("Open another · \(money(tier.price, cents: tier.price < 10))") { start() }
                            .font(.system(size: 15, weight: .semibold))
                    }
                } else {
                    Text("Opening \(tier.name)…")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.soft)
                }
                Spacer()
                HStack {
                    Text("Play money: \(money(store.balance))").monospacedDigit()
                    Spacer()
                    Text("Sell gives back 90%")
                }
                .font(.system(size: 12))
                .foregroundStyle(Theme.soft)
                .padding(.horizontal, 20)
            }
        }
        .onAppear { start() }
    }

    private func start() {
        sold = false
        stage = 0
        flip = 90
        guard let p = store.open(tier, pool: pool) else { dismiss(); return }
        pull = p
        withAnimation(.easeInOut(duration: 0.9)) { shake += 2 }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
            withAnimation(.easeOut(duration: 0.35)) { stage = 1 }
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                stage = 2
                withAnimation(.spring(response: 0.7, dampingFraction: 0.72)) { flip = 0 }
                if p.price >= tier.price {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            }
        }
    }
}

extension PackTier: Equatable {
    static func == (a: PackTier, b: PackTier) -> Bool { a.id == b.id }
}
