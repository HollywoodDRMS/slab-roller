import SwiftUI

// Set completion rewards: a medal for every set you fill (bronze at 50%, silver at 75%, gold when
// it's finished), shown in the badge case, plus card backs you earn: Collector (3 sets to 50%),
// Master Set (finish a set) and Champion (finish 3). The play money for 25/50/75/100% is in Album.

enum Medal: Int, Comparable {
    case none = 0, bronze, silver, gold

    static func < (a: Medal, b: Medal) -> Bool { a.rawValue < b.rawValue }

    /// From the stars a set has reached (0 to 4, at 25/50/75/100%)
    init(stars: Int) {
        switch stars {
        case 4...: self = .gold
        case 3: self = .silver
        case 2: self = .bronze
        default: self = .none
        }
    }

    var title: String {
        switch self {
        case .gold: return "Gold"
        case .silver: return "Silver"
        case .bronze: return "Bronze"
        case .none: return ""
        }
    }

    var colors: [Color] {
        switch self {
        case .gold: return [Color(hex: 0xfff1a8), Color(hex: 0xe5b42a), Color(hex: 0xa8780c)]
        case .silver: return [Color(hex: 0xffffff), Color(hex: 0xc7d0d9), Color(hex: 0x7d8894)]
        case .bronze: return [Color(hex: 0xf4c08e), Color(hex: 0xc27a3e), Color(hex: 0x7f4a1f)]
        case .none: return [Color.gray]
        }
    }
}

struct SetBadge: Identifiable {
    let info: TycoonSetInfo
    let medal: Medal
    let share: Double
    var id: String { info.id }
}

enum SetRewards {
    @MainActor
    static func badges(album: Album, data: TycoonData) -> [SetBadge] {
        data.sets.compactMap { s in
            guard s.count > 0 else { return nil }
            let medal = Medal(stars: album.reached(s.name, total: s.count))
            guard medal != .none else { return nil }
            return SetBadge(info: s, medal: medal, share: min(1, Double(album.count(in: s.name)) / Double(s.count)))
        }
        .sorted { ($0.medal, $0.share) > ($1.medal, $1.share) }
    }

    /// Unlocks earned card backs (and says so). Called whenever the collection changes.
    @MainActor
    static func check(album: Album, data: TycoonData) {
        guard !data.sets.isEmpty else { return }
        let list = badges(album: album, data: data)
        let gold = list.filter { $0.medal == .gold }.count
        let half = list.count
        let goals: [(CardBackStyle, Bool, String)] = [
            (.collector, half >= 3, "3 sets are half full"),
            (.master, gold >= 1, "You finished a set"),
            (.champion, gold >= 3, "You finished 3 sets"),
        ]
        for (style, met, why) in goals where met && CardBackStyle.unlock(style) {
            AchievementCenter.current?.announce(title: "New card back: \(style.title)", detail: "\(why)! Pick it in More > Card backs.",
                                                icon: "rectangle.portrait.on.rectangle.portrait.fill")
        }
    }
}

// MARK: - The badge case

struct BadgeCaseView: View {
    @EnvironmentObject var data: TycoonData
    @ObservedObject private var album = Album.shared
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        let list = SetRewards.badges(album: album, data: data)
        let gold = list.filter { $0.medal == .gold }.count
        let silver = list.filter { $0.medal == .silver }.count
        let bronze = list.filter { $0.medal == .bronze }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    tally(.gold, gold)
                    tally(.silver, silver)
                    tally(.bronze, bronze)
                }
                if list.isEmpty {
                    VStack(spacing: 10) {
                        MedalView(medal: .bronze, art: [], size: 70).opacity(0.35)
                        Text("No medals yet").font(.system(size: 18, weight: .bold))
                        Text("Fill half of any set binder for bronze, three quarters for silver, and all of it for gold.")
                            .font(.system(size: 14)).foregroundStyle(Theme.soft).multilineTextAlignment(.center)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Theme.panel))
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(list) { b in
                            NavigationLink { BinderPageView(info: b.info) } label: {
                                VStack(spacing: 6) {
                                    MedalView(medal: b.medal, art: b.info.pack?.imageURLs ?? [], size: 84)
                                    Text(b.info.name)
                                        .font(.system(size: 11, weight: .semibold))
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2, reservesSpace: true)
                                    Text("\(Int((b.share * 100).rounded(.down)))%")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(b.medal.colors[1])
                                }
                            }
                            .buttonStyle(.springy)
                        }
                    }
                }
                backs(gold: gold, half: list.count)
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle("Badge case")
    }

    private func tally(_ medal: Medal, _ n: Int) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(LinearGradient(colors: medal.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(n)").font(.system(size: 18, weight: .heavy)).monospacedDigit()
                Text(medal.title).font(.system(size: 11)).foregroundStyle(Theme.soft)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
    }

    private func backs(gold: Int, half: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Card backs to earn").font(.system(size: 17, weight: .bold))
            row(.collector, done: half, need: 3, unit: "sets at 50%")
            row(.master, done: gold, need: 1, unit: "set finished")
            row(.champion, done: gold, need: 3, unit: "sets finished")
            row(.holiday, done: CardBackStyle.holiday.unlocked ? 1 : 0, need: 1, unit: "advent calendar")
        }
    }

    private func row(_ style: CardBackStyle, done: Int, need: Int, unit: String) -> some View {
        HStack(spacing: 12) {
            CardBack(style: style)
                .frame(width: 40)
                .saturation(style.unlocked ? 1 : 0.15)
                .opacity(style.unlocked ? 1 : 0.6)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(style.title).font(.system(size: 15, weight: .bold))
                    if style.unlocked {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.value)
                    }
                }
                Text(style.goal ?? "").font(.system(size: 12)).foregroundStyle(Theme.soft)
                ProgressView(value: Double(min(done, need)), total: Double(need))
                    .tint(style.unlocked ? Theme.value : Theme.gold)
            }
            Text("\(min(done, need))/\(need)")
                .font(.system(size: 13, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.soft)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
    }
}

/// A round medal with the set's booster pack inside
struct MedalView: View {
    let medal: Medal
    let art: [URL]
    let size: CGFloat

    var body: some View {
        ZStack {
            // ribbon
            HStack(spacing: size * 0.06) {
                Rectangle().fill(Color(hex: 0xd83a3a)).frame(width: size * 0.16, height: size * 0.4).rotationEffect(.degrees(12))
                Rectangle().fill(Color(hex: 0x2a6fd8)).frame(width: size * 0.16, height: size * 0.4).rotationEffect(.degrees(-12))
            }
            .offset(y: size * 0.42)
            Circle()
                .fill(LinearGradient(colors: medal.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: medal.colors[1].opacity(0.6), radius: size * 0.1)
            Circle()
                .stroke(Color.white.opacity(0.5), lineWidth: size * 0.025)
                .padding(size * 0.07)
            Circle()
                .fill(Color.black.opacity(0.35))
                .padding(size * 0.12)
            RemoteImage(urls: art) {
                Image(systemName: "star.fill").font(.system(size: size * 0.3)).foregroundStyle(.white.opacity(0.8))
            }
            .frame(width: size * 0.42, height: size * 0.6)
            .clipShape(Circle().inset(by: -size * 0.04))
        }
        .frame(width: size, height: size)
        .padding(.bottom, size * 0.18)
    }
}
