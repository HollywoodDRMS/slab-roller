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

/// An original pack design, coloured per tier
struct PackArt: View {
    let tier: PackTier

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: w * 0.04)
                    .fill(LinearGradient(colors: tier.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                // diagonal shine
                LinearGradient(colors: [.white.opacity(0), .white.opacity(0.28), .white.opacity(0)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: w * 0.04))
                    .blendMode(.screen)
                // crimped top and bottom
                VStack {
                    Crimp().fill(.black.opacity(0.35)).frame(height: h * 0.06)
                    Spacer()
                    Crimp().fill(.black.opacity(0.35)).frame(height: h * 0.06)
                }
                VStack(spacing: h * 0.03) {
                    Text("SLAB ROLLER")
                        .font(.system(size: w * 0.06, weight: .heavy))
                        .tracking(2)
                        .opacity(0.85)
                    Spacer()
                    ZStack {
                        Circle().stroke(.white.opacity(0.9), lineWidth: w * 0.035)
                        Circle().stroke(.white.opacity(0.5), lineWidth: w * 0.015).padding(w * 0.07)
                        Image(systemName: "star.fill").font(.system(size: w * 0.12))
                    }
                    .frame(width: w * 0.42, height: w * 0.42)
                    Spacer()
                    Text(tier.name.uppercased())
                        .font(.system(size: w * 0.075, weight: .black))
                        .tracking(1)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.vertical, h * 0.12)
                .padding(.horizontal, w * 0.08)
                .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
            }
        }
        .aspectRatio(0.66, contentMode: .fit)
    }
}

struct Crimp: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let teeth = 18
        let step = rect.width / CGFloat(teeth)
        p.move(to: CGPoint(x: 0, y: 0))
        for i in 0..<teeth {
            let x = CGFloat(i) * step
            p.addLine(to: CGPoint(x: x + step / 2, y: rect.height))
            p.addLine(to: CGPoint(x: x + step, y: 0))
        }
        p.closeSubpath()
        return p
    }
}

/// A pack pull shown in a slab, with the real card picture
struct PullSlabView: View {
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
                AsyncImage(url: compact ? pull.smallImage : pull.largeImage) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        CardBack()
                    }
                }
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
    @State private var index = 2          // starts on Basic ($5)
    @State private var oddsFor: PackTier?
    @State private var opening: PackTier?
    @State private var autoOpened = false

    private var tier: PackTier { Packs.tiers[index] }

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 14) {
                HStack {
                    Text("Packs").font(.system(size: 30, weight: .heavy))
                    Spacer()
                    BalancePill()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                TabView(selection: $index) {
                    ForEach(Array(Packs.tiers.enumerated()), id: \.offset) { i, t in
                        PackArt(tier: t)
                            .frame(maxWidth: 230)
                            .shadow(color: t.colors.last!.opacity(0.45), radius: 24, y: 10)
                            .padding(.vertical, 10)
                            .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(maxHeight: 380)

                Text(tier.name)
                    .font(.system(size: 24, weight: .bold))

                Button { oddsFor = tier } label: {
                    Label("What's inside & odds", systemImage: "eye")
                        .font(.system(size: 14, weight: .medium))
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(Theme.panel))
                        .overlay(Capsule().stroke(Theme.line))
                }
                .foregroundStyle(Theme.soft)

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Min value").font(.system(size: 12)).foregroundStyle(Theme.soft)
                        Text(money(tier.minValue, cents: tier.minValue < 10)).font(.system(size: 17, weight: .semibold))
                    }
                    Spacer()
                    VStack(spacing: 0) {
                        Text("Max pull").font(.system(size: 13)).foregroundStyle(Theme.soft)
                        Text(money(tier.maxValue, cents: false)).font(.system(size: 28, weight: .bold))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("Pack").font(.system(size: 12)).foregroundStyle(Theme.soft)
                        Text("\(index + 1) of \(Packs.tiers.count)").font(.system(size: 17, weight: .semibold))
                    }
                }
                .padding(.horizontal, 24)

                VStack(spacing: 8) {
                    Button { opening = tier } label: {
                        Text(store.canOpen(tier) ? "Open for \(money(tier.price, cents: tier.price < 10))" : "Need \(money(tier.price, cents: tier.price < 10)) play money")
                            .font(.system(size: 18, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .foregroundStyle(.white)
                            .background(
                                RoundedRectangle(cornerRadius: 16)
                                    .fill(LinearGradient(colors: [tier.colors.last!, tier.colors.first!],
                                                         startPoint: .top, endPoint: .bottom))
                            )
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.25)))
                    }
                    .disabled(!store.canOpen(tier) || pool.cards.isEmpty)
                    .opacity(store.canOpen(tier) && !pool.cards.isEmpty ? 1 : 0.5)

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
                                AsyncImage(url: card.smallImage) { phase in
                                    if let image = phase.image { image.resizable().scaledToFit() } else { CardBack() }
                                }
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
            AppBackground()
            RadialGradient(colors: [tier.colors.last!.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 400)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                Spacer()
                ZStack {
                    if stage < 2 {
                        PackArt(tier: tier)
                            .frame(maxWidth: 230)
                            .modifier(Shake(amount: shake))
                            .scaleEffect(stage == 1 ? 1.25 : 1)
                            .opacity(stage == 1 ? 0 : 1)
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
            withAnimation(.easeOut(duration: 0.25)) { stage = 1 }
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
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
