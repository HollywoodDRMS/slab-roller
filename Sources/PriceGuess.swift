import SwiftUI

// "Price Check": look at a real card and guess its market price out of 4 choices.
// 10 rounds. Each right answer adds Tycoon cash, a streak adds a little more.

struct GuessRound: Identifiable {
    let id = UUID()
    let card: PoolCard
    let choices: [Double]   // 4 prices, one of them is card.price
}

enum PriceGuess {
    static let rounds = 10
    static let perRight: Double = 3
    static let perfectBonus: Double = 25

    /// Fake prices that look believable next to the real one
    static func choices(for price: Double) -> [Double] {
        let factors: [[Double]] = [
            [0.25, 0.5, 2.2], [0.4, 1.8, 3.5], [0.3, 0.6, 1.9], [0.5, 2.5, 5], [0.2, 0.45, 0.7], [1.6, 2.6, 4.5]
        ]
        let pick = factors.randomElement() ?? [0.4, 1.8, 3.5]
        var list = [price] + pick.map { tidy(price * $0 * Double.random(in: 0.9...1.1)) }
        // Never two choices that would show the same text
        var seen = Set<String>()
        list = list.filter { seen.insert(money($0, cents: $0 < 20)).inserted }
        while list.count < 4 { list.append(tidy(price * Double(list.count + 2))) }
        return list.shuffled()
    }

    /// Round a fake price the way real prices tend to look
    static func tidy(_ v: Double) -> Double {
        if v < 20 { return max(0.5, (v * 100).rounded() / 100) }
        if v < 200 { return v.rounded() }
        return (v / 5).rounded() * 5
    }

    /// A random raw card with a picture. Prices are spread out so you see cheap and expensive cards.
    @MainActor static func randomCard(_ pool: PoolStore, avoid: Set<String>) -> PoolCard? {
        for _ in 0..<30 {
            let target = exp(Double.random(in: log(1.0)...log(1500.0)))
            let band = pool.cards(from: target * 0.8, to: target * 1.25)
            if let card = band.randomElement(), card.grade == nil, card.imageURL != nil, !avoid.contains(card.id) {
                return card
            }
        }
        return pool.cards.filter { $0.grade == nil && $0.price >= 1 }.randomElement()
    }
}

struct PriceGuessView: View {
    @EnvironmentObject var pool: PoolStore
    @EnvironmentObject var tycoon: TycoonStore
    @AppStorage("guessBest") private var best = 0
    @AppStorage("guessGames") private var games = 0

    @State private var round = 0
    @State private var current: GuessRound?
    @State private var picked: Double?
    @State private var score = 0
    @State private var streak = 0
    @State private var earned: Double = 0
    @State private var used: Set<String> = []
    @State private var finished = false
    @State private var started = false

    var body: some View {
        ZStack {
            AppBackground()
            if !started {
                intro
            } else if finished {
                summary
            } else if let current {
                play(current)
            } else {
                ProgressView().tint(.white)
            }
        }
        .navigationTitle("Price check")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if pool.cards.isEmpty { await pool.refresh() }
            if UserDefaults.standard.bool(forKey: "autoGuess") { start() }
        }
    }

    // MARK: screens

    private var intro: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "tag.fill")
                .font(.system(size: 54)).foregroundStyle(Theme.gold)
            Text("Price check").font(.system(size: 30, weight: .heavy)).foregroundStyle(.white)
            Text("You'll see 10 real cards. Pick the price each one really sells for (raw, ungraded, today's market price).")
                .font(.system(size: 15)).foregroundStyle(Theme.soft)
                .multilineTextAlignment(.center).padding(.horizontal, 30)
            VStack(spacing: 6) {
                Text("+\(money(PriceGuess.perRight, cents: false)) Tycoon cash for each right answer")
                Text("+$1 more for every answer in a row")
                Text("+\(money(PriceGuess.perfectBonus, cents: false)) for a perfect 10")
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.value)
            if best > 0 {
                Text("Your best: \(best)/10").font(.system(size: 13)).foregroundStyle(Theme.soft)
            }
            Spacer()
            Button(action: start) {
                Text("Start").font(.system(size: 18, weight: .bold))
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(Theme.green, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(.white)
            }
            .disabled(pool.cards.isEmpty)
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
    }

    private func play(_ r: GuessRound) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text("Card \(round + 1) of \(PriceGuess.rounds)")
                Spacer()
                if streak >= 2 {
                    Label("\(streak) in a row", systemImage: "flame.fill").foregroundStyle(.orange)
                }
                Text("Score \(score)")
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.soft)
            .padding(.horizontal, 20).padding(.top, 8)

            RemoteImage(urls: r.card.largeImages)
                .aspectRatio(63.0 / 88.0, contentMode: .fit)
                .overlay { HoloOverlay(spec: HoloSpec(style: HoloStyle.of(rarity: r.card.rarity, name: r.card.name, year: r.card.year, onePiece: false, price: r.card.price), year: r.card.year)) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
                .frame(maxHeight: 340)
                .id(r.id)

            VStack(spacing: 2) {
                Text(r.card.name).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                Text("\(r.card.set) · \(String(r.card.year))").font(.system(size: 12)).foregroundStyle(Theme.soft)
            }
            .multilineTextAlignment(.center).lineLimit(2).padding(.horizontal, 20)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(r.choices, id: \.self) { price in
                    choiceButton(price, round: r)
                }
            }
            .padding(.horizontal, 20)

            Group {
                if picked != nil {
                    Button(action: next) {
                        Text(round + 1 == PriceGuess.rounds ? "See results" : "Next card")
                            .font(.system(size: 16, weight: .bold))
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(.white)
                    }
                } else {
                    Color.clear.frame(height: 48)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 12)
        }
    }

    private func choiceButton(_ price: Double, round r: GuessRound) -> some View {
        let isRight = price == r.card.price
        let chosen = picked == price
        let fill: Color = {
            guard picked != nil else { return Theme.panel }
            if isRight { return Theme.green }
            if chosen { return Theme.red }
            return Theme.panel.opacity(0.5)
        }()
        return Button {
            guard picked == nil else { return }
            answer(price, round: r)
        } label: {
            Text(money(price, cents: price < 20))
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .frame(maxWidth: .infinity).padding(.vertical, 16)
                .background(fill, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line, lineWidth: 1))
                .foregroundStyle(.white)
                .scaleEffect(chosen ? 1.04 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: picked)
        }
        .buttonStyle(.springy)
    }

    private var summary: some View {
        VStack(spacing: 16) {
            Spacer()
            Text("\(score)/\(PriceGuess.rounds)")
                .font(.system(size: 64, weight: .heavy, design: .rounded)).foregroundStyle(.white)
            Text(verdict).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.gold)
            Text("+\(money(earned)) Tycoon cash").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.value)
            Text("Best: \(best)/10 · Games played: \(games)").font(.system(size: 13)).foregroundStyle(Theme.soft)
            Spacer()
            Button(action: start) {
                Text("Play again").font(.system(size: 18, weight: .bold))
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(Theme.green, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
    }

    private var verdict: String {
        switch score {
        case 10: return "Perfect! You know your cards."
        case 8...9: return "Sharp eye!"
        case 5...7: return "Not bad at all."
        case 2...4: return "Prices are tricky."
        default: return "Better luck next time."
        }
    }

    // MARK: game logic

    private func start() {
        round = 0; score = 0; streak = 0; earned = 0; used = []
        picked = nil; finished = false; started = true
        deal()
    }

    private func deal() {
        guard let card = PriceGuess.randomCard(pool, avoid: used) else { return }
        used.insert(card.id)
        current = GuessRound(card: card, choices: PriceGuess.choices(for: card.price))
        picked = nil
        if UserDefaults.standard.bool(forKey: "autoGuess") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                if let c = current, picked == nil { answer(c.choices.first ?? 0, round: c) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if picked != nil { next() } }
        }
    }

    private func answer(_ price: Double, round r: GuessRound) {
        picked = price
        if price == r.card.price {
            score += 1
            streak += 1
            let gain = PriceGuess.perRight + Double(max(0, streak - 1))
            earned += gain
            tycoon.balance += gain
            SFX.play(.ding)
        } else {
            streak = 0
            SFX.play(.thud)
        }
    }

    private func next() {
        if round + 1 >= PriceGuess.rounds {
            if score == PriceGuess.rounds {
                earned += PriceGuess.perfectBonus
                tycoon.balance += PriceGuess.perfectBonus
                SFX.play(.unlock)
            }
            best = max(best, score)
            games += 1
            finished = true
        } else {
            round += 1
            deal()
        }
    }
}
