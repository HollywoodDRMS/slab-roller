import SwiftUI

// The holiday advent calendar: Dec 1 to 25, one door a day with a play-money gift behind it.
// Missed a day? Earlier doors can still be opened until Dec 31. Door 25 unlocks the Holiday card back.

enum AdventGift: Equatable {
    case play(Double)
    case tycoon(Double)
    case pack(String, Int)          // pack tier id, how many
    case card(Double, Double)       // a card worth between these
    case finale                     // Holiday card back + Sapphire Pack + $100

    var icon: String {
        switch self {
        case .play: return "dollarsign.circle.fill"
        case .tycoon: return "building.columns.fill"
        case .pack: return "shippingbox.fill"
        case .card: return "rectangle.portrait.fill"
        case .finale: return "star.circle.fill"
        }
    }

    var title: String {
        switch self {
        case let .play(n): return "\(money(n, cents: false)) play money"
        case let .tycoon(n): return "\(money(n, cents: false)) Tycoon cash"
        case let .pack(id, n):
            let name = Packs.tiers.first { $0.id == id }?.name ?? "Pack"
            return n > 1 ? "\(n) free \(name)s" : "A free \(name)"
        case let .card(lo, hi): return "A card worth \(money(lo, cents: false))–\(money(hi, cents: false))"
        case .finale: return "Holiday card back, a Sapphire Pack and $100"
        }
    }
}

@MainActor
final class Advent: ObservableObject {
    static let shared = Advent()

    static let gifts: [AdventGift] = [
        .play(10), .pack("starter", 3), .tycoon(250), .card(5, 25), .play(15),
        .pack("basic", 2), .tycoon(500), .card(10, 40), .pack("signature", 1), .play(25),
        .pack("bronze", 1), .card(20, 60), .tycoon(1000), .pack("select", 5), .play(40),
        .pack("silver", 1), .card(30, 80), .tycoon(1500), .pack("bronze", 2), .play(60),
        .card(50, 120), .pack("gold", 1), .tycoon(2500), .pack("gold", 2), .finale,
    ]

    @Published private(set) var opened: Set<Int> = []

    private var year: Int { Calendar.current.component(.year, from: Date()) }
    private var key: String { "advent-\(year)" }
    nonisolated static var keys: [String] { (2026...2035).map { "advent-\($0)" } }

    init() { load() }

    func load() {
        opened = Set(UserDefaults.standard.array(forKey: key) as? [Int] ?? [])
    }

    /// Showing in December (or for the screenshot step)
    var active: Bool {
        Calendar.current.component(.month, from: Date()) == 12 || UserDefaults.standard.bool(forKey: "autoAdvent")
    }

    /// Today's door (1 to 25), or 25 after Christmas
    var today: Int {
        guard Calendar.current.component(.month, from: Date()) == 12 else { return 25 }
        return min(25, Calendar.current.component(.day, from: Date()))
    }

    var waiting: Int { (1...today).filter { !opened.contains($0) }.count }

    func canOpen(_ day: Int) -> Bool { day <= today && !opened.contains(day) }

    /// Gives the gift. A pack comes back to the caller so the Packs tab can open it.
    func open(_ day: Int, store: Store, tycoon: TycoonStore, pool: PoolStore) -> (PackTier, Int)? {
        guard canOpen(day), day >= 1, day <= Advent.gifts.count else { return nil }
        opened.insert(day)
        UserDefaults.standard.set(Array(opened).sorted(), forKey: key)
        switch Advent.gifts[day - 1] {
        case let .play(n):
            store.balance += n
        case let .tycoon(n):
            tycoon.balance += n
        case let .card(lo, hi):
            let choices = pool.cards.filter { $0.price >= lo && $0.price <= hi && $0.grade == nil }
            if let card = choices.randomElement() ?? pool.cards.last(where: { $0.price <= hi }) {
                Online.add(TradeItem(pull: PackPull(card: card, tier: "Advent")), store: store, tycoon: tycoon)
            }
        case let .pack(id, n):
            if var t = Packs.tiers.first(where: { $0.id == id }) {
                t.free = true
                return (t, n)
            }
        case .finale:
            store.balance += 100
            CardBackStyle.unlock(.holiday)
            if var t = Packs.tiers.first(where: { $0.id == "sapphire" }) {
                t.free = true
                return (t, 1)
            }
        }
        return nil
    }
}

// MARK: - The button on the Packs tab

struct AdventButton: View {
    let onPack: (PackTier, Int) -> Void
    @ObservedObject private var advent = Advent.shared
    @State private var show = UserDefaults.standard.integer(forKey: "autoAdvent") > 0

    var body: some View {
        if advent.active {
            Button { show = true } label: {
                Image(systemName: "gift.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xff6b6b))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.07)))
                    .overlay(Circle().stroke(Color(hex: 0xff6b6b).opacity(0.45), lineWidth: 1))
                    .overlay(alignment: .topTrailing) {
                        if advent.waiting > 0 {
                            Text("\(advent.waiting)")
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(minWidth: 17, minHeight: 17)
                                .background(Circle().fill(Color(hex: 0xd83a3a)))
                                .offset(x: 3, y: -3)
                        }
                    }
            }
            .accessibilityLabel("Advent calendar")
            .sheet(isPresented: $show) {
                AdventView { tier, n in
                    show = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { onPack(tier, n) }
                }
            }
        }
    }
}

// MARK: - The calendar

struct AdventView: View {
    let onPack: (PackTier, Int) -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var pool: PoolStore
    @ObservedObject private var advent = Advent.shared
    @Environment(\.dismiss) private var dismiss
    @State private var revealed: Int?
    @State private var pendingPack: (PackTier, Int)?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x3a0d12), Color(hex: 0x12241a)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            Snowfall().ignoresSafeArea().allowsHitTesting(false)
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(Color.white.opacity(0.1)))
                        }
                        .accessibilityLabel("Close")
                    }
                    Image(systemName: "gift.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(LinearGradient(colors: [Color(hex: 0xff8a8a), Color(hex: 0xd83a3a)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: Color(hex: 0xff6b6b).opacity(0.6), radius: 14)
                    Text("Advent calendar").font(.system(size: 30, weight: .heavy))
                    Text(subtitle)
                        .font(.system(size: 14))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(1...25, id: \.self) { day in
                            Door(day: day, gift: Advent.gifts[day - 1], opened: advent.opened.contains(day),
                                 isToday: day == advent.today, locked: day > advent.today)
                                .onTapGesture { tap(day) }
                        }
                    }
                    .padding(.top, 6)
                    Text("Everything here is play money. Missed a day? You can open earlier doors until Dec 31.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
                .padding(16)
            }

            if let day = revealed {
                GiftReveal(day: day, gift: Advent.gifts[day - 1]) {
                    withAnimation(.spring(response: 0.4)) { revealed = nil }
                    if let pack = pendingPack {
                        pendingPack = nil
                        onPack(pack.0, pack.1)
                    }
                }
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onAppear {
            advent.load()
            // screenshot step: open today's door by itself
            if UserDefaults.standard.integer(forKey: "autoAdvent") == 2 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { tap(advent.today) }
            }
        }
    }

    private var subtitle: String {
        let left = 25 - advent.today
        let waiting = advent.waiting
        let doors = waiting == 0 ? "All caught up" : "\(waiting) door\(waiting == 1 ? "" : "s") to open"
        return left > 0 ? "\(doors) · \(left) day\(left == 1 ? "" : "s") until Christmas" : "\(doors) · Merry Christmas!"
    }

    private func tap(_ day: Int) {
        if day > advent.today {
            Haptics.notify(.warning)
            return
        }
        guard advent.canOpen(day) else { return }
        Haptics.notify(.success)
        SFX.play(.coin)
        pendingPack = advent.open(day, store: store, tycoon: tycoon, pool: pool)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { revealed = day }
    }
}

private struct Door: View {
    let day: Int
    let gift: AdventGift
    let opened: Bool
    let isToday: Bool
    let locked: Bool
    @State private var glow = false

    private var colors: [Color] {
        switch day % 3 {
        case 0: return [Color(hex: 0x2f9e5f), Color(hex: 0x17633a)]
        case 1: return [Color(hex: 0xe04848), Color(hex: 0x9e2222)]
        default: return [Color(hex: 0xe8b84a), Color(hex: 0xa87a14)]
        }
    }

    var body: some View {
        ZStack {
            if opened {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.black.opacity(0.35))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.12), lineWidth: 1))
                VStack(spacing: 3) {
                    Image(systemName: gift.icon).font(.system(size: 18)).foregroundStyle(colors[0])
                    Text("\(day)").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.white.opacity(0.5))
                }
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                // ribbon
                Rectangle().fill(Color.white.opacity(0.22)).frame(width: 6)
                Rectangle().fill(Color.white.opacity(0.22)).frame(height: 6)
                Text("\(day)")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                if locked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(5)
                }
            }
        }
        .aspectRatio(0.8, contentMode: .fit)
        .opacity(locked ? 0.55 : 1)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color(hex: 0xfff1a8), lineWidth: isToday && !opened ? 2.5 : 0)
                .shadow(color: Color(hex: 0xfff1a8), radius: glow ? 10 : 3)
        )
        .scaleEffect(isToday && !opened && glow ? 1.05 : 1)
        .contentShape(Rectangle())
        .accessibilityLabel(opened ? "Day \(day), opened: \(gift.title)" : locked ? "Day \(day), locked" : "Open day \(day)")
        .onAppear {
            guard isToday, !opened else { return }
            withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { glow = true }
        }
    }
}

private struct GiftReveal: View {
    let day: Int
    let gift: AdventGift
    let onDone: () -> Void
    @State private var spin = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea().onTapGesture(perform: onDone)
            VStack(spacing: 16) {
                Text("Day \(day)").font(.system(size: 15, weight: .bold)).foregroundStyle(Color(hex: 0xfff1a8))
                ZStack {
                    ForEach(0..<12, id: \.self) { i in
                        Capsule()
                            .fill(Color(hex: 0xfff1a8).opacity(0.25))
                            .frame(width: 6, height: 150)
                            .rotationEffect(.degrees(Double(i) * 15 + (spin ? 30 : 0)))
                    }
                    Image(systemName: gift.icon)
                        .font(.system(size: 64))
                        .foregroundStyle(LinearGradient(colors: [Color(hex: 0xfff1a8), Color(hex: 0xe5b42a)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: Color(hex: 0xffd76b).opacity(0.7), radius: 16)
                }
                .frame(height: 160)
                Text(gift.title)
                    .font(.system(size: 22, weight: .heavy))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: onDone) {
                    Text(isPack ? "Open it now" : "Nice!")
                        .font(.system(size: 18, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Capsule().fill(Theme.green))
                        .foregroundStyle(.white)
                }
            }
            .padding(24)
            .background(RoundedRectangle(cornerRadius: 24).fill(Color(hex: 0x1d2a24)))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color(hex: 0xfff1a8).opacity(0.4), lineWidth: 1))
            .padding(28)
        }
        .onAppear { withAnimation(.linear(duration: 6).repeatForever(autoreverses: false)) { spin = true } }
    }

    private var isPack: Bool {
        if case .pack = gift { return true }
        if case .finale = gift { return true }
        return false
    }
}

/// Gentle falling snow
private struct Snowfall: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            Canvas { ctx, size in
                let t = context.date.timeIntervalSinceReferenceDate
                for i in 0..<50 {
                    let seed = Double(i) * 12.9898
                    let speed = 18 + (sin(seed) + 1) * 14
                    let x = (fmod(seed * 43.7, 1) + 0.03 * sin(t * 0.6 + seed)) * size.width
                    let y = fmod(t * speed + seed * 97, Double(size.height + 20)) - 10
                    let r = 1.2 + (cos(seed) + 1) * 1.3
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.35 + 0.25 * (sin(seed * 3) + 1) / 2)))
                }
            }
        }
    }
}
