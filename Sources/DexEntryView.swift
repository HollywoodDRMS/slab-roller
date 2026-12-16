import SwiftUI

// One Pokémon's Pokédex page: artwork, category, types, size, base stats, evolutions,
// its Pokédex entries from every game, and the card you found it on.
// Pokémon you haven't found yet show as a dark shape until you pull a card with them on it
// (or switch on "Show every Pokémon").

struct DexEntryView: View {
    let caught: [Int: AlbumCard]
    @State var number: Int
    @ObservedObject private var dex = Dex.shared
    @AppStorage("dexShowAll") private var showAll = false
    @State private var appeared = false

    private static let regions = ["", "Kanto", "Johto", "Hoenn", "Sinnoh", "Unova", "Kalos", "Alola", "Galar", "Paldea"]
    private static let statNames = ["HP", "Attack", "Defense", "Sp. Atk", "Sp. Def", "Speed"]

    private var card: AlbumCard? { caught[number] }
    private var unlocked: Bool { card != nil || showAll }

    var body: some View {
        ScrollView {
            if let mon = dex.mon(number) {
                page(mon)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Downloading the Pokédex…").foregroundStyle(Theme.soft)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 120)
            }
        }
        .background(AppBackground())
        .preferredColorScheme(.dark)
    }

    // MARK: Page

    @ViewBuilder
    private func page(_ mon: DexMon) -> some View {
        let tint = PokeType.color(mon.types.first ?? "")
        VStack(spacing: 16) {
            hero(mon, tint: tint)
            VStack(spacing: 16) {
                facts(mon)
                if unlocked {
                    latestEntry(mon)
                    stats(mon, tint: tint)
                    evolutions(mon)
                    entries(mon)
                } else {
                    locked(mon)
                }
                if let card { yourCard(card) }
                Text("Pokédex data from PokeAPI (pokeapi.co)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.soft.opacity(0.7))
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 16)
        }
        .id(number)
        .transition(.opacity)
    }

    private func hero(_ mon: DexMon, tint: Color) -> some View {
        VStack(spacing: 6) {
            // the red top of a Pokédex
            HStack(spacing: 8) {
                Circle().fill(LinearGradient(colors: [Color(hex: 0x8fd3ff), Color(hex: 0x2a7fd4)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 22, height: 22)
                    .overlay(Circle().stroke(Color.white.opacity(0.9), lineWidth: 2.5))
                Circle().fill(Color(hex: 0xff5a5a)).frame(width: 8, height: 8)
                Circle().fill(Color(hex: 0xffd447)).frame(width: 8, height: 8)
                Circle().fill(Color(hex: 0x5ad87a)).frame(width: 8, height: 8)
                Spacer()
                Text(mon.number)
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)

            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [tint.opacity(unlocked ? 0.55 : 0.18), .clear], center: .center, startRadius: 4, endRadius: 150))
                    .frame(width: 300, height: 300)
                PokeBallOutline()
                    .stroke(Color.white.opacity(0.07), lineWidth: 10)
                    .frame(width: 210, height: 210)
                    .rotationEffect(.degrees(appeared ? 20 : -10))
                Group {
                    if unlocked {
                        RemoteImage(urls: DexMon.artwork(mon.n)) { ProgressView() }
                    } else {
                        RemoteImage(urls: DexMon.artwork(mon.n)) { Color.clear }
                            .colorMultiply(.black)
                            .colorInvert()
                            .opacity(0.22)
                    }
                }
                .frame(width: 200, height: 200)
                .shadow(color: .black.opacity(0.45), radius: 12, y: 10)
                .scaleEffect(appeared ? 1 : 0.85)
            }
            .frame(height: 230)
            .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { appeared = true } }

            Text(unlocked ? mon.name : "???")
                .font(.system(size: 30, weight: .heavy))
            Text(unlocked ? (mon.genus.isEmpty ? " " : mon.genus) : "Not found yet")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.soft)
            if unlocked {
                HStack(spacing: 6) {
                    ForEach(mon.types, id: \.self) { TypePill(type: $0) }
                    if !mon.tag.isEmpty {
                        Text(mon.tag.capitalized)
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(LinearGradient(colors: [Theme.gold, Color(hex: 0xf5d77a)], startPoint: .leading, endPoint: .trailing)))
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [tint.opacity(unlocked ? 0.35 : 0.12), Color.clear], startPoint: .top, endPoint: .bottom)
        )
        .overlay(alignment: .top) {
            Rectangle().fill(Color(hex: 0xd83a3a)).frame(height: 4)
        }
    }

    private func facts(_ mon: DexMon) -> some View {
        let region = mon.gen > 0 && mon.gen < DexEntryView.regions.count ? DexEntryView.regions[mon.gen] : ""
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            FactTile(icon: "ruler", title: "Height", value: unlocked ? mon.heightText : "???")
            FactTile(icon: "scalemass", title: "Weight", value: unlocked ? mon.weightText : "???")
            FactTile(icon: "map", title: "First seen", value: "Gen \(mon.gen) · \(region)")
            FactTile(icon: "leaf", title: "Habitat", value: unlocked ? (mon.habitat.isEmpty ? "Unknown" : mon.habitat.capitalized) : "???")
        }
    }

    // MARK: Pokédex entries

    /// The newest game's entry, big, near the top
    @ViewBuilder
    private func latestEntry(_ mon: DexMon) -> some View {
        if let entry = mon.entries.max(by: { ($0.games.max() ?? 0) < ($1.games.max() ?? 0) }) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "quote.opening").font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: 0xff8a8a))
                    Text("Pokédex entry").font(.system(size: 17, weight: .bold))
                    Spacer()
                    Text(dex.gameName(entry.games.max() ?? 0))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(GameColor.of(dex.gameName(entry.games.max() ?? 0)).opacity(0.85)))
                }
                Text(entry.text)
                    .font(.system(size: 18, weight: .medium))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(LinearGradient(colors: [Color(hex: 0x2a1c1f), Color(hex: 0x1b2621)], startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: 0xff5a5a).opacity(0.45), lineWidth: 1))
        }
    }

    private func entries(_ mon: DexMon) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(icon: "book.closed.fill", title: "Every game's entry", detail: "\(mon.entries.count) from \(Set(mon.entries.flatMap(\.games)).count) games")
            if mon.entries.isEmpty {
                Text("No Pokédex entries yet.").foregroundStyle(Theme.soft)
            }
            // newest games first
            ForEach(Array(mon.entries.reversed().enumerated()), id: \.offset) { i, entry in
                VStack(alignment: .leading, spacing: 8) {
                    FlowChips(games: entry.games.map { dex.gameName($0) })
                    Text(entry.text)
                        .font(.system(size: false ? 17 : 15, weight: false ? .medium : .regular))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(false ? Color(hex: 0x1d2b26) : Theme.panel)
                )
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(false ? Color(hex: 0xff5a5a) : Color.white.opacity(0.12))
                        .frame(width: 3)
                        .padding(.vertical, 12)
                }
            }
        }
    }

    // MARK: Base stats

    private func stats(_ mon: DexMon, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(icon: "chart.bar.fill", title: "Base stats", detail: "Total \(mon.stats.reduce(0, +))")
            VStack(spacing: 8) {
                ForEach(Array(mon.stats.enumerated()), id: \.offset) { i, value in
                    HStack(spacing: 10) {
                        Text(DexEntryView.statNames[safe: i] ?? "")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.soft)
                            .frame(width: 62, alignment: .leading)
                        Text("\(value)")
                            .font(.system(size: 14, weight: .bold))
                            .monospacedDigit()
                            .frame(width: 34, alignment: .trailing)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.07))
                                Capsule()
                                    .fill(LinearGradient(colors: [statColor(value), statColor(value).opacity(0.7)], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: appeared ? geo.size.width * min(1, CGFloat(value) / 200) : 0)
                                    .animation(.easeOut(duration: 0.8).delay(0.1 + Double(i) * 0.05), value: appeared)
                            }
                        }
                        .frame(height: 9)
                    }
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
        }
    }

    private func statColor(_ v: Int) -> Color {
        switch v {
        case ..<50: return Color(hex: 0xf34444)
        case ..<80: return Color(hex: 0xff9a3c)
        case ..<100: return Color(hex: 0xffd447)
        case ..<130: return Color(hex: 0x7fd65b)
        default: return Color(hex: 0x23cdbf)
        }
    }

    // MARK: Evolutions

    @ViewBuilder
    private func evolutions(_ mon: DexMon) -> some View {
        let stages = dex.family(of: mon)
        if stages.count > 1 || (stages.first?.count ?? 0) > 1 {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(icon: "arrow.triangle.branch", title: "Evolution", detail: "Tap one to open it")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .center, spacing: 6) {
                        ForEach(Array(stages.enumerated()), id: \.offset) { s, stage in
                            if s > 0 {
                                VStack(spacing: 4) {
                                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.soft)
                                }
                            }
                            VStack(spacing: 8) {
                                ForEach(stage) { m in
                                    EvoBubble(mon: m, current: m.n == number, known: caught[m.n] != nil || showAll)
                                        .onTapGesture {
                                            guard m.n != number else { return }
                                            Haptics.select()
                                            appeared = false
                                            withAnimation(.easeInOut(duration: 0.25)) { number = m.n }
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                                withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { appeared = true }
                                            }
                                        }
                                }
                            }
                        }
                    }
                    .padding(12)
                }
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
            }
        }
    }

    // MARK: Locked and your card

    private func locked(_ mon: DexMon) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.fill").font(.system(size: 22)).foregroundStyle(Theme.gold)
            Text("\(mon.entries.count) Pokédex entries to unlock")
                .font(.system(size: 17, weight: .bold))
            Text("Pull any card with this Pokémon on it, from packs or Tycoon, to read its entries, stats and evolutions.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.soft)
                .multilineTextAlignment(.center)
            Toggle("Show every Pokémon", isOn: $showAll)
                .font(.system(size: 14, weight: .semibold))
                .tint(Color(hex: 0xff5a5a))
                .padding(.top, 4)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.gold.opacity(0.35), lineWidth: 1))
    }

    private func yourCard(_ card: AlbumCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(icon: "rectangle.portrait.fill", title: "Your card", detail: "")
            HStack(spacing: 14) {
                RemoteImage(urls: card.smallImages) { Color.white.opacity(0.05) }
                    .frame(width: 84, height: 117)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .shadow(color: .black.opacity(0.4), radius: 6, y: 4)
                VStack(alignment: .leading, spacing: 4) {
                    Text("First found on").font(.system(size: 12)).foregroundStyle(Theme.soft)
                    Text(card.name).font(.system(size: 16, weight: .bold)).lineLimit(2)
                    Text(card.set).font(.system(size: 13)).foregroundStyle(Theme.soft).lineLimit(2)
                    Text(card.date, style: .date).font(.system(size: 12)).foregroundStyle(Theme.soft)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
        }
    }
}

// MARK: - Pieces

private struct SectionTitle: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: 0xff8a8a))
            Text(title).font(.system(size: 17, weight: .bold))
            Spacer()
            Text(detail).font(.system(size: 12)).foregroundStyle(Theme.soft)
        }
    }
}

private struct FactTile: View {
    let icon: String
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(hex: 0xff8a8a))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color(hex: 0xff5a5a).opacity(0.14)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 11)).foregroundStyle(Theme.soft)
                Text(value)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
    }
}

/// Game names as little coloured chips that wrap onto more lines
private struct FlowChips: View {
    let games: [String]

    var body: some View {
        FlowLayout(spacing: 5) {
            ForEach(games, id: \.self) { g in
                Text(g)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(GameColor.of(g).opacity(0.85)))
            }
        }
    }
}

/// Lays out views in rows, wrapping when a row is full
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += s.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, s.height)
        }
        return CGSize(width: min(width, widest), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}

/// A colour for each game, roughly like its box
enum GameColor {
    static func of(_ game: String) -> Color {
        let g = game.lowercased()
        let pairs: [(String, UInt32)] = [
            ("let’s go, pikachu", 0xd9a800), ("let's go, pikachu", 0xd9a800), ("let’s go, eevee", 0xa8743c), ("let's go, eevee", 0xa8743c),
            ("legends", 0x5c7a96), ("brilliant", 0x3a76c9), ("shining", 0xc76b9c),
            ("omega", 0xc0392b), ("alpha", 0x2c63b8), ("ultra sun", 0xe07b18), ("ultra moon", 0x6a4bc4),
            ("heartgold", 0xc9a227), ("soulsilver", 0x8d9aa6), ("firered", 0xd8502b), ("leafgreen", 0x4f9d3a),
            ("black 2", 0x2e2e2e), ("white 2", 0x9aa3a8), ("red", 0xd33a2c), ("blue", 0x2f6fd6), ("yellow", 0xd9a800),
            ("gold", 0xc9a227), ("silver", 0x8d9aa6), ("crystal", 0x3fb6c9), ("ruby", 0xb3263a), ("sapphire", 0x2252a8),
            ("emerald", 0x24965a), ("diamond", 0x5a8fd6), ("pearl", 0xc77ba0), ("platinum", 0x7d8791),
            ("black", 0x2e2e2e), ("white", 0x9aa3a8), ("sun", 0xe08a1e), ("moon", 0x5b47b3),
            ("sword", 0x1f8fc9), ("shield", 0xc0306e), ("scarlet", 0xd2452f), ("violet", 0x7a3fb5),
            ("x", 0x2a5fb0), ("y", 0xc33d4f),
        ]
        for (key, hex) in pairs where key.count > 1 ? g.contains(key) : g == key {
            return Color(hex: hex)
        }
        return Color(hex: 0x4f6b62)
    }
}

private struct EvoBubble: View {
    let mon: DexMon
    let current: Bool
    let known: Bool

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(current ? PokeType.color(mon.types.first ?? "").opacity(0.35) : Color.white.opacity(0.06))
                    .overlay(Circle().stroke(current ? Color(hex: 0xff5a5a) : Color.white.opacity(0.1), lineWidth: current ? 2 : 1))
                if known {
                    RemoteImage(urls: DexMon.smallSprite(mon.n)) { Color.clear }
                        .padding(6)
                } else {
                    RemoteImage(urls: DexMon.smallSprite(mon.n)) { Color.clear }
                        .colorMultiply(.black)
                        .colorInvert()
                        .opacity(0.25)
                        .padding(6)
                }
            }
            .frame(width: 64, height: 64)
            Text(known ? mon.name : "???")
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            if !mon.how.isEmpty {
                Text(mon.how)
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.soft)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(width: 82)
        .contentShape(Rectangle())
    }
}

/// The outline of a Poké Ball, drawn faintly behind the artwork
struct PokeBallOutline: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addEllipse(in: rect)
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.midX - rect.width * 0.14, y: rect.midY))
        p.move(to: CGPoint(x: rect.midX + rect.width * 0.14, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addEllipse(in: CGRect(x: rect.midX - rect.width * 0.14, y: rect.midY - rect.width * 0.14,
                                width: rect.width * 0.28, height: rect.width * 0.28))
        return p
    }
}
