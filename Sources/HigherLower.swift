import SwiftUI

// Higher or Lower: the left card shows its price. Is the right one worth more or less?
// Keep going until you miss. Each right answer adds $1 Tycoon cash.

struct HigherLowerView: View {
    @EnvironmentObject var pool: PoolStore
    @EnvironmentObject var tycoon: TycoonStore
    @AppStorage("hlBest") private var best = 0

    @State private var left: PoolCard?
    @State private var right: PoolCard?
    @State private var streak = 0
    @State private var revealed = false
    @State private var wasRight = false
    @State private var over = false
    @State private var used: Set<String> = []

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 14) {
                HStack {
                    Label("\(streak)", systemImage: "flame.fill").foregroundStyle(streak > 0 ? .orange : Theme.soft)
                    Spacer()
                    Text("Best \(best)").foregroundStyle(Theme.soft)
                }
                .font(.system(size: 16, weight: .bold))
                .padding(.horizontal, 20)

                if let left, let right {
                    HStack(alignment: .top, spacing: 14) {
                        cardSide(left, price: money(left.price), color: .white)
                        cardSide(right, price: revealed ? money(right.price) : "?",
                                 color: revealed ? (wasRight ? Theme.value : Color(hex: 0xff6b6b)) : Theme.soft)
                    }
                    .padding(.horizontal, 16)
                    .id(left.id + right.id)
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
                    Spacer(minLength: 4)
                    if over {
                        gameOver
                    } else if revealed {
                        Text(wasRight ? "Nice! +$1" : "").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.value)
                    } else {
                        Text("Is \(right.name) worth more or less?")
                            .font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center).padding(.horizontal, 20)
                        HStack(spacing: 12) {
                            guessButton("Higher", "arrow.up", Theme.green) { guess(higher: true) }
                            guessButton("Lower", "arrow.down", Color(hex: 0xd6262b)) { guess(higher: false) }
                        }
                        .padding(.horizontal, 16)
                    }
                } else {
                    Spacer()
                    ProgressView().tint(.white)
                }
                Spacer(minLength: 8)
            }
            .padding(.top, 10)
        }
        .navigationTitle("Higher or lower")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if pool.cards.isEmpty { await pool.refresh() }
            if left == nil { start() }
            if UserDefaults.standard.bool(forKey: "autoHL") { autoPlay() }
        }
    }

    private func cardSide(_ card: PoolCard, price: String, color: Color) -> some View {
        VStack(spacing: 6) {
            RemoteImage(urls: card.largeImages)
                .aspectRatio(63.0 / 88.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.45), radius: 10, y: 6)
            Text(card.name).font(.system(size: 12, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center).frame(height: 32)
            Text(card.set).font(.system(size: 10)).foregroundStyle(Theme.soft).lineLimit(1)
            Text(price).font(.system(size: 24, weight: .heavy, design: .rounded)).foregroundStyle(color)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
    }

    private func guessButton(_ title: String, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 18, weight: .bold))
                .frame(maxWidth: .infinity).padding(.vertical, 16)
                .background(color, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(.white)
        }
    }

    private var gameOver: some View {
        VStack(spacing: 10) {
            Text(streak > 0 && streak >= best ? "New best: \(streak)!" : "Streak over at \(streak)")
                .font(.system(size: 20, weight: .heavy))
            Button(action: start) {
                Text("Play again").font(.system(size: 17, weight: .bold))
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(Theme.green, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(.white)
            }
            .padding(.horizontal, 16)
        }
    }

    private func start() {
        streak = 0; over = false; revealed = false; used = []
        left = PriceGuess.randomCard(pool, avoid: used)
        if let left { used.insert(left.id) }
        right = nextCard(after: left)
    }

    /// A card near enough in price to make it a real guess
    private func nextCard(after card: PoolCard?) -> PoolCard? {
        guard let card else { return nil }
        for _ in 0..<40 {
            let target = card.price * exp(Double.random(in: -1.2...1.2))
            if let c = pool.cards(from: target * 0.85, to: target * 1.15).randomElement(),
               c.grade == nil, c.imageURL != nil, !used.contains(c.id), abs(c.price - card.price) > 0.01 {
                used.insert(c.id)
                return c
            }
        }
        return PriceGuess.randomCard(pool, avoid: used)
    }

    private func guess(higher: Bool) {
        guard let left, let right, !revealed else { return }
        wasRight = higher ? right.price >= left.price : right.price <= left.price
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { revealed = true }
        if wasRight {
            streak += 1
            best = max(best, streak)
            tycoon.balance += 1
            SFX.play(.ding)
            Haptics.impact(.medium)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation(.easeInOut(duration: 0.35)) {
                    self.left = right
                    self.right = nextCard(after: right)
                    revealed = false
                }
            }
        } else {
            SFX.play(.thud)
            Haptics.notify(.warning)
            withAnimation { over = true }
        }
    }

    /// Screenshot step only
    private func autoPlay() {
        for k in 0..<8 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2 + Double(k) * 2.6) {
                if !over { guess(higher: Bool.random()) }
            }
        }
    }
}
