import SwiftUI

// Achievements, set completion bonuses and "money kept" milestones.
// Unlocking one shows a banner (with a sound); money milestones get a full celebration.

struct Feat: Identifiable {
    let id: String
    let title: String
    let detail: String
    let icon: String
    /// Tycoon money added when it unlocks
    let reward: Double
    let goal: Double
    let progress: @MainActor (Store, TycoonStore) -> Double
}

@MainActor
enum Feats {
    static let all: [Feat] = [
        Feat(id: "rip1", title: "First rip", detail: "Open your first pack", icon: "shippingbox.fill", reward: 10, goal: 1,
             progress: { s, _ in Double(s.packsOpened) }),
        Feat(id: "rip100", title: "Ripping machine", detail: "Open 100 slab packs", icon: "flame.fill", reward: 50, goal: 100,
             progress: { s, _ in Double(s.packsOpened) }),
        Feat(id: "rip1000", title: "Thousand club", detail: "Open 1,000 slab packs", icon: "bolt.fill", reward: 250, goal: 1000,
             progress: { s, _ in Double(s.packsOpened) }),
        Feat(id: "hit100", title: "Big hit", detail: "Own a pack pull worth $100+", icon: "star.fill", reward: 25, goal: 100,
             progress: { s, _ in s.pulls.map { $0.price }.max() ?? 0 }),
        Feat(id: "hit1000", title: "Grail hunter", detail: "Own a pack pull worth $1,000+", icon: "crown.fill", reward: 100, goal: 1000,
             progress: { s, _ in s.pulls.map { $0.price }.max() ?? 0 }),
        Feat(id: "slabpull", title: "Slabbed!", detail: "Pull a graded slab from a pack", icon: "seal.fill", reward: 15, goal: 1,
             progress: { s, _ in Double(s.pulls.filter { $0.grade != nil }.count) }),
        Feat(id: "forge1", title: "Blacksmith", detail: "Forge for the first time", icon: "hammer.fill", reward: 15, goal: 1,
             progress: { s, _ in Double(s.forgeWins) }),
        Feat(id: "forge10", title: "Master smith", detail: "Forge 10 times", icon: "hammer.circle.fill", reward: 60, goal: 10,
             progress: { s, _ in Double(s.forgeWins) }),
        Feat(id: "ty1", title: "Open for business", detail: "Rip your first Tycoon pack", icon: "building.columns.fill", reward: 10, goal: 1,
             progress: { _, t in Double(t.packsOpened) }),
        Feat(id: "ty500", title: "Bulk buyer", detail: "Rip 500 Tycoon packs", icon: "cart.fill", reward: 150, goal: 500,
             progress: { _, t in Double(t.packsOpened) }),
        Feat(id: "box1", title: "Box breaker", detail: "Open a whole booster box", icon: "archivebox.fill", reward: 40, goal: 1,
             progress: { _, t in Double(t.stats.boxes) }),
        Feat(id: "op1", title: "Set sail", detail: "Rip a One Piece pack", icon: "sailboat.fill", reward: 10, goal: 1,
             progress: { _, t in Double(t.stats.onePiecePacks) }),
        Feat(id: "grade1", title: "Sent off", detail: "Get a card back from grading", icon: "checkmark.seal.fill", reward: 15, goal: 1,
             progress: { _, t in Double(t.stats.graded) }),
        Feat(id: "ten1", title: "Gem mint", detail: "Get a 10 from grading", icon: "10.circle.fill", reward: 50, goal: 1,
             progress: { _, t in Double(t.stats.tens) }),
        Feat(id: "ten5", title: "Perfect five", detail: "Get five 10s from grading", icon: "sparkles", reward: 200, goal: 5,
             progress: { _, t in Double(t.stats.tens) }),
        Feat(id: "set1", title: "Completionist", detail: "Complete any set", icon: "books.vertical.fill", reward: 100, goal: 1,
             progress: { _, t in Double(t.stats.completedSets.count) }),
        Feat(id: "sealed1", title: "Long game", detail: "Keep a product sealed", icon: "lock.fill", reward: 10, goal: 1,
             progress: { _, t in Double(t.sealed.count) }),
        Feat(id: "nw1k", title: "Four figures", detail: "Reach $1,000 Tycoon net worth", icon: "chart.line.uptrend.xyaxis", reward: 50, goal: 1000,
             progress: { _, t in t.netWorth }),
        Feat(id: "nw10k", title: "High roller", detail: "Reach $10,000 Tycoon net worth", icon: "chart.bar.fill", reward: 250, goal: 10000,
             progress: { _, t in t.netWorth }),
        Feat(id: "nw100k", title: "Tycoon", detail: "Reach $100,000 Tycoon net worth", icon: "building.2.fill", reward: 1000, goal: 100_000,
             progress: { _, t in t.netWorth }),
        Feat(id: "guess8", title: "Sharp eye", detail: "Score 8 or more in Price check", icon: "tag.fill", reward: 30, goal: 8,
             progress: { _, _ in Double(UserDefaults.standard.integer(forKey: "guessBest")) }),
        Feat(id: "guess10", title: "Walking price guide", detail: "Score 10/10 in Price check", icon: "eye.fill", reward: 100, goal: 10,
             progress: { _, _ in Double(UserDefaults.standard.integer(forKey: "guessBest")) }),
        Feat(id: "shop1", title: "First customer", detail: "Sell a card in your shop", icon: "storefront.fill", reward: 15, goal: 1,
             progress: { _, _ in Double(UserDefaults.standard.integer(forKey: "shopSales")) }),
        Feat(id: "shop100", title: "Regulars", detail: "Sell 100 cards in your shop", icon: "person.3.fill", reward: 150, goal: 100,
             progress: { _, _ in Double(UserDefaults.standard.integer(forKey: "shopSales")) }),
        Feat(id: "shoplv5", title: "Local favorite", detail: "Get your shop to level 5", icon: "star.square.fill", reward: 100, goal: 5,
             progress: { _, _ in Double(UserDefaults.standard.integer(forKey: "shopLevel")) }),
        Feat(id: "battle1", title: "Battle winner", detail: "Win a pack battle", icon: "flame.fill", reward: 25, goal: 1,
             progress: { _, _ in Double(UserDefaults.standard.integer(forKey: "battleWins")) }),
        Feat(id: "ladder1", title: "Top of the ladder", detail: "Win a trade-up", icon: "arrow.up.right.circle.fill", reward: 25, goal: 1,
             progress: { _, _ in Double(UserDefaults.standard.integer(forKey: "ladderWins")) }),
        Feat(id: "race1", title: "Champion of the week", detail: "Win a weekly race", icon: "flag.checkered", reward: 50, goal: 1,
             progress: { _, _ in Double(UserDefaults.standard.integer(forKey: "raceWins")) }),
        Feat(id: "gift1", title: "Thoughtful", detail: "Gift a card to a friend", icon: "gift.fill", reward: 20, goal: 1,
             progress: { _, _ in Double(UserDefaults.standard.integer(forKey: "giftsSent")) }),
        Feat(id: "tyhit500", title: "Chase card", detail: "Pull a $500+ card in Tycoon", icon: "diamond.fill", reward: 75, goal: 500,
             progress: { _, t in t.stats.bestPull }),
    ]

    /// Real money you'd otherwise have spent: slab packs, free rolls, and Tycoon spending
    static func kept(_ s: Store, _ t: TycoonStore) -> Double { s.kept + t.spent }

    static let milestones: [Double] = [50, 100, 250, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000]
}

/// Something to pop up: a banner, or a money milestone
enum Pop {
    case banner(title: String, detail: String, icon: String)
    case milestone(Double)
}

@MainActor
final class AchievementCenter: ObservableObject {
    /// Unlocked achievement ids, with when
    @Published private(set) var unlocked: [String: Date] = [:]
    /// Screens that would be spoiled by a pop-up (a rip, a forge, a grade reveal) hold checks until they close
    @Published private(set) var holds = 0
    private var queue: [Pop] = []
    private var showing = false
    private var bestMilestone: Double

    /// The app's one center, so other screens can announce things (like a wishlist hit)
    static weak var current: AchievementCenter?

    /// Shows a banner right away, even over a pack rip
    func announce(title: String, detail: String, icon: String) {
        enqueue(.banner(title: title, detail: detail, icon: icon))
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: "feats-v1"),
           let saved = try? JSONDecoder().decode([String: Date].self, from: data) {
            unlocked = saved
        }
        bestMilestone = UserDefaults.standard.double(forKey: "kept-milestone")
        AchievementCenter.current = self
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(unlocked) { UserDefaults.standard.set(data, forKey: "feats-v1") }
    }

    // Admin testing
    func unlockAll() {
        for f in Feats.all { unlocked[f.id] = unlocked[f.id] ?? Date() }
        persist()
    }
    func resetAll() {
        unlocked = [:]
        bestMilestone = 0
        UserDefaults.standard.set(0, forKey: "kept-milestone")
        persist()
    }
    func testMilestone(_ amount: Double) { enqueue(.milestone(amount)) }

    func hold() { holds += 1 }
    func release() { holds = max(0, holds - 1) }

    /// Looks for anything newly earned
    func check(store: Store, tycoon: TycoonStore, data: TycoonData) {
        guard holds == 0 else { return }
        for set in tycoon.checkCompletions(data) {
            enqueue(.banner(title: "Set complete!", detail: "\(set.name) · +\(money(TycoonStore.setReward(set))) bonus",
                            icon: "books.vertical.fill"))
        }
        var changed = false
        for feat in Feats.all where unlocked[feat.id] == nil {
            if feat.progress(store, tycoon) >= feat.goal {
                unlocked[feat.id] = Date()
                changed = true
                tycoon.balance += feat.reward
                enqueue(.banner(title: feat.title, detail: "\(feat.detail) · +\(money(feat.reward, cents: false)) Tycoon cash",
                                icon: feat.icon))
            }
        }
        if changed { persist() }
        let kept: Double = Feats.kept(store, tycoon)
        if let reached = Feats.milestones.last(where: { kept >= $0 }), reached > bestMilestone {
            bestMilestone = reached
            UserDefaults.standard.set(reached, forKey: "kept-milestone")
            enqueue(.milestone(reached))
        }
    }

    private func enqueue(_ pop: Pop) {
        queue.append(pop)
        if !showing { next() }
    }

    /// Shows the next pop-up in its own window, so it appears even over a pack rip
    private func next() {
        guard !queue.isEmpty else {
            showing = false
            OverlayWindow.hide()
            return
        }
        showing = true
        let pop: Pop = queue.removeFirst()
        switch pop {
        case let .banner(title, detail, icon):
            SFX.play(.unlock)
            Haptics.notify(.success)
            OverlayWindow.show(BannerHost(title: title, detail: detail, icon: icon) { [weak self] in self?.next() },
                               interactive: false)
        case let .milestone(amount):
            SFX.play(.ding)
            Haptics.notify(.success)
            OverlayWindow.show(MilestoneView(amount: amount) { [weak self] in self?.next() }, interactive: true)
        }
    }
}

/// A see-through window above everything else, for pop-ups
@MainActor
enum OverlayWindow {
    private static var window: UIWindow?

    static func show<V: View>(_ view: V, interactive: Bool) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w: UIWindow = window ?? UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        let host = UIHostingController(rootView: AnyView(view))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.isUserInteractionEnabled = interactive
        w.isHidden = false
        window = w
    }

    static func hide() {
        window?.isHidden = true
        window?.rootViewController = nil
    }
}

/// Slides the banner in, holds it, slides it out
struct BannerHost: View {
    let title: String
    let detail: String
    let icon: String
    let onFinish: () -> Void
    @State private var shown = false

    var body: some View {
        VStack {
            if shown {
                AchievementBanner(title: title, detail: detail, icon: icon)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer()
        }
        .padding(.top, 6)
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { shown = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.9) {
                withAnimation(.easeIn(duration: 0.25)) { shown = false }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.3) { onFinish() }
        }
    }
}

// MARK: - On screen

/// The banner that slides down when you unlock something
struct AchievementBanner: View {
    let title: String
    let detail: String
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(hex: 0xffd257), Color(hex: 0xe39a12)], startPoint: .top, endPoint: .bottom))
                Image(systemName: icon).font(.system(size: 18, weight: .bold)).foregroundStyle(Color.black.opacity(0.8))
            }
            .frame(width: 42, height: 42)
            .shadow(color: Theme.gold.opacity(0.6), radius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text("ACHIEVEMENT").font(.system(size: 10, weight: .heavy)).tracking(1).foregroundStyle(Theme.gold)
                Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(Color.white)
                Text(detail).font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.7)).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.panelTop))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.gold.opacity(0.6), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.5), radius: 14, y: 6)
        .padding(.horizontal, 12)
    }
}

/// Full-screen celebration for real money kept in your pocket
struct MilestoneView: View {
    let amount: Double
    let onDone: () -> Void
    @State private var start = Date()

    var body: some View {
        ZStack {
            Color.black.opacity(0.82).ignoresSafeArea()
            FXCanvas(start: start, duration: 5, additive: false) { ctx, size, t in
                var pop = FXBurst()
                pop.kind = .confetti
                pop.count = 140
                pop.seed = 300
                pop.delay = 0...0.25
                pop.life = 3...4.5
                pop.speed = 500...1100
                pop.angle = (-Double.pi / 2 - 1.1)...(-Double.pi / 2 + 1.1)
                pop.gravity = 520
                pop.drag = 1.7
                pop.size = 2.6...4.4
                pop.colors = [Theme.value, Color(hex: 0xffd257), Color.white, Color(hex: 0x5ee39b)]
                pop.wobble = 20
                pop.draw(&ctx, t: t, x: Double(size.width) / 2, y: Double(size.height) * 0.62)
            }
            .ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "banknote.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(Theme.value)
                    .shadow(color: Theme.value.opacity(0.6), radius: 18)
                Text("You've kept").font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.white.opacity(0.8))
                Text(money(amount, cents: false))
                    .font(.system(size: 56, weight: .heavy))
                    .foregroundStyle(Color.white)
                Text("in your pocket")
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.white.opacity(0.8))
                Text("That's real money you didn't spend on packs. Every rip here was free.")
                    .font(.system(size: 15))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.white.opacity(0.7))
                    .padding(.horizontal, 30)
                    .padding(.top, 6)
                Button(action: onDone) {
                    Text("Nice!")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 200, height: 52)
                        .glowButton(Theme.mint)
                }
                .padding(.top, 14)
            }
        }
    }
}

/// The list of every achievement, in More
struct AchievementsView: View {
    @EnvironmentObject var center: AchievementCenter
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore

    var body: some View {
        List {
            Section {
                let kept: Double = Feats.kept(store, tycoon)
                let next: Double = Feats.milestones.first { $0 > kept } ?? kept
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Kept in your pocket")
                        Spacer()
                        Text(money(kept)).foregroundStyle(Theme.value).bold()
                    }
                    GlowBar(value: min(kept, next), total: max(next, 1)).tint(Theme.value)
                    Text("Next celebration at \(money(next, cents: false))").font(.system(size: 12)).foregroundStyle(Theme.soft)
                }
            }
            Section("\(center.unlocked.count) of \(Feats.all.count) unlocked") {
                ForEach(Feats.all) { feat in
                    let done: Bool = center.unlocked[feat.id] != nil
                    let value: Double = feat.progress(store, tycoon)
                    HStack(spacing: 12) {
                        Image(systemName: feat.icon)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(done ? Color.black.opacity(0.8) : Color.white.opacity(0.35))
                            .frame(width: 38, height: 38)
                            .background {
                                let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                                if done { LitFill(color: Theme.gold, shape: shape, glow: 0.35) } else { shape.fill(Color.white.opacity(0.07)) }
                            }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(feat.title).font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(done ? Color.white : Color.white.opacity(0.6))
                            Text(feat.detail).font(.system(size: 12)).foregroundStyle(Theme.soft)
                            if !done && feat.goal > 1 {
                                GlowBar(value: min(value, feat.goal), total: feat.goal).tint(Theme.gold)
                            }
                        }
                        Spacer()
                        Text(done ? "✓" : "+\(money(feat.reward, cents: false))")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(done ? Theme.gold : Theme.soft)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground(Theme.gold, Theme.accent))
        .navigationTitle("Achievements")
    }
}

/// Keeps pop-ups away while a rip, forge or grade reveal is on screen (so they can't spoil it)
struct HoldPopups: ViewModifier {
    @EnvironmentObject var center: AchievementCenter

    func body(content: Content) -> some View {
        content
            .onAppear { center.hold() }
            .onDisappear { center.release() }
    }
}

extension View {
    func holdsPopups() -> some View { modifier(HoldPopups()) }
}
