import SwiftUI

// MARK: - Binders: one per set

struct BinderListView: View {
    @EnvironmentObject var data: TycoonData
    @EnvironmentObject var pool: PoolStore
    @ObservedObject private var album = Album.shared
    @State private var game = "pokemon"
    @State private var search = ""
    @State private var autoOpen: TycoonSetInfo?
    @State private var showAuto = false

    private var shown: [TycoonSetInfo] {
        let list = data.sets.filter { $0.game == game }
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        // binders you've started first (most complete on top), then the newest sets
        return list.sorted { a, b in
            let pa = progress(a), pb = progress(b)
            if (pa > 0) != (pb > 0) { return pa > 0 }
            if pa > 0, pa != pb { return pa > pb }
            return a.date > b.date
        }
    }

    private func progress(_ s: TycoonSetInfo) -> Double {
        s.count > 0 ? min(1, Double(album.count(in: s.name)) / Double(s.count)) : 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Game", selection: $game) {
                    Text("Pokémon").tag("pokemon")
                    Text("Japanese").tag("pokemon-jp")
                    Text("One Piece").tag("onepiece")
                }
                .pickerStyle(.segmented)
                Text("Every card you pull fills its spot, even if you sell it later. Reach 25%, 50%, 75% and 100% of a set for play money, and 50% or more for a medal.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.soft)
                TogetherSection()
                    .padding(.vertical, 4)
                NavigationLink { BadgeCaseView() } label: {
                    Label("Badge case: medals and card backs", systemImage: "medal.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.gold)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .padding(.horizontal, 12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
                }
                .buttonStyle(.springy)
                if game != "onepiece" {
                    MasterSetsSection()
                        .padding(.vertical, 4)
                    Text("Set binders").font(.system(size: 18, weight: .bold))
                }
                if data.sets.isEmpty {
                    ProgressView("Loading sets…").frame(maxWidth: .infinity).padding(.top, 40)
                }
                LazyVStack(spacing: 10) {
                    ForEach(shown) { s in
                        NavigationLink { BinderPageView(info: s) } label: { BinderRow(info: s) }
                            .buttonStyle(.springy)
                    }
                }
            }
            .padding(16)
        }
        .searchable(text: $search, prompt: "Find a set")
        .background(AppBackground())
        .navigationTitle("Set binders")
        .navigationDestination(isPresented: $showAuto) {
            if let autoOpen { BinderPageView(info: autoOpen) }
        }
        .task {
            if data.sets.isEmpty { await data.refresh() }
            if UserDefaults.standard.bool(forKey: "demoAlbum") {
                await album.demoFill(data: data, pool: pool)
                if UserDefaults.standard.integer(forKey: "autoBinder") == 2 {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    autoOpen = shown.first
                    showAuto = autoOpen != nil
                }
            }
        }
    }
}

private struct BinderRow: View {
    let info: TycoonSetInfo
    @ObservedObject private var album = Album.shared

    var body: some View {
        let have: Int = min(album.count(in: info.name), info.count)
        let share: Double = info.count > 0 ? Double(have) / Double(info.count) : 0
        let stars: Int = album.reached(info.name, total: info.count)
        let reward: Double = album.unclaimed(info.name, total: info.count)
        HStack(spacing: 12) {
            BinderCover(cover: album.coverPerSet[info.name], packArt: info.pack?.imageURLs ?? [], share: share, done: share >= 1)
            VStack(alignment: .leading, spacing: 5) {
                Text(info.name)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(have) / \(info.count)")
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                    Text(info.year)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.soft)
                    Spacer()
                    HStack(spacing: 2) {
                        ForEach(0..<4, id: \.self) { i in
                            Image(systemName: i < stars ? "star.fill" : "star")
                                .font(.system(size: 10))
                                .foregroundStyle(i < stars ? Theme.gold : Theme.soft.opacity(0.4))
                        }
                    }
                }
                ProgressView(value: share)
                    .tint(share >= 1 ? Theme.gold : Theme.value)
                if reward > 0 {
                    Text("\(money(reward, cents: false)) reward ready")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.gold)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(reward > 0 ? Theme.gold.opacity(0.7) : Theme.line, lineWidth: 1))
    }
}

/// A little binder: your newest card from the set on the cover (or the set's booster pack
/// before you have any), ring holes down the spine, and a strip that fills up as the set does
private struct BinderCover: View {
    let cover: AlbumCard?
    let packArt: [URL]
    let share: Double
    let done: Bool

    private let w: CGFloat = 48
    private let h: CGFloat = 66

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x0f1a16))
            Group {
                if let cover {
                    RemoteImage(urls: cover.smallImages) { Color.clear }
                        .scaledToFit()
                        .padding(.leading, 9).padding(.trailing, 3).padding(.vertical, 3)
                } else {
                    PackImage(urls: packArt) { Color.clear }
                        .frame(width: w - 8, height: h)
                        .clipped()
                        .saturation(0.35)
                        .opacity(0.55)
                        .offset(x: 8)
                }
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            // spine: dark band that fills with colour from the bottom
            ZStack(alignment: .bottom) {
                Rectangle().fill(Color.black.opacity(0.55))
                Rectangle()
                    .fill(LinearGradient(colors: done ? [Theme.gold, Color(hex: 0xf5d77a)] : [Theme.green, Theme.value],
                                         startPoint: .bottom, endPoint: .top))
                    .frame(height: h * max(0.04, share))
                VStack(spacing: 7) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle().fill(Color.black.opacity(0.5)).frame(width: 4, height: 4)
                            .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.5))
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(width: 8, height: h)
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6)
            .stroke(done ? Theme.gold.opacity(0.9) : Color.white.opacity(0.14), lineWidth: done ? 1.5 : 1))
        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
    }
}

struct BinderPageView: View {
    let info: TycoonSetInfo
    @EnvironmentObject var data: TycoonData
    @EnvironmentObject var store: Store
    @ObservedObject private var album = Album.shared
    @State private var set: TycoonSet?
    @State private var failed = false
    @State private var showMissing = false
    @State private var picked: TycoonCard?
    @State private var claimedAmount: Double = 0

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    private var cards: [TycoonCard] {
        guard let set else { return [] }
        let sorted = set.cards.sorted { numberOrder($0.number) < numberOrder($1.number) }
        return showMissing ? sorted.filter { !album.has(String($0.id)) } : sorted
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                if set == nil && !failed {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                } else if failed {
                    Text("Couldn't load this set. Check your internet and try again.").foregroundStyle(Theme.soft)
                }
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(cards) { c in
                        BinderSlot(card: c, owned: album.has(String(c.id)))
                            .onTapGesture { picked = c }
                    }
                }
            }
            .padding(14)
        }
        .background(AppBackground())
        .navigationTitle(info.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $picked) { c in
            CardFactsView(cardID: String(c.id), name: c.name, set: info.name, year: Int(info.year) ?? 0,
                          price: c.price, images: c.largeImages)
        }
        .task {
            set = await data.load(info)
            failed = set == nil
        }
    }

    private var header: some View {
        let have: Int = set.map { s in s.cards.filter { album.has(String($0.id)) }.count } ?? album.count(in: info.name)
        let total: Int = set?.cards.count ?? info.count
        let share: Double = total > 0 ? Double(have) / Double(total) : 0
        let reward: Double = album.unclaimed(info.name, total: total)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(have) / \(total)")
                    .font(.system(size: 30, weight: .bold))
                    .monospacedDigit()
                Text("cards · \(Int((share * 100).rounded(.down)))%")
                    .foregroundStyle(Theme.soft)
                Spacer()
            }
            ProgressView(value: share).tint(share >= 1 ? Theme.gold : Theme.value)
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { i in
                    let hit: Bool = share >= Album.milestones[i] - 0.000001
                    VStack(spacing: 2) {
                        Image(systemName: hit ? "star.fill" : "star")
                            .foregroundStyle(hit ? Theme.gold : Theme.soft.opacity(0.5))
                        Text("\(Int(Album.milestones[i] * 100))%")
                            .font(.system(size: 11, weight: .semibold))
                        Text(money(Album.rewards[i], cents: false))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.soft)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
            if reward > 0 {
                Button {
                    claimedAmount = album.claim(info.name, total: total, store: store)
                    Haptics.notify(.success)
                    SFX.play(.coin)
                } label: {
                    Label("Claim \(money(reward, cents: false)) play money", systemImage: "gift.fill")
                        .font(.system(size: 17, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(Color.black)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.gold))
                }
            } else if claimedAmount > 0 {
                Text("Added \(money(claimedAmount, cents: false)) to your Packs money")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.gold)
            }
            Toggle("Only show missing cards", isOn: $showMissing)
                .font(.system(size: 15))
                .tint(Theme.green)
        }
    }

    /// "012/198" -> 12, "TG05" -> after the numbered cards
    private func numberOrder(_ text: String) -> Double {
        let first = text.split(separator: "/").first.map(String.init) ?? text
        let digits = first.filter(\.isNumber)
        let value = Double(digits) ?? 9999
        return first.first?.isNumber == true ? value : 10000 + value
    }
}

private struct BinderSlot: View {
    let card: TycoonCard
    let owned: Bool

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35))
                RemoteImage(urls: card.smallImages) { Color.clear }
                    .aspectRatio(63.0 / 88.0, contentMode: .fit)
                    .saturation(owned ? 1 : 0)
                    .opacity(owned ? 1 : 0.22)
                if !owned {
                    Text(card.number.split(separator: "/").first.map(String.init) ?? card.number)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.75))
                }
            }
            .aspectRatio(63.0 / 88.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(owned ? Theme.value.opacity(0.5) : Color.white.opacity(0.08), lineWidth: 1))
            Text(card.name.components(separatedBy: " - ").first ?? card.name)
                .font(.system(size: 10))
                .foregroundStyle(owned ? Color.white : Theme.soft.opacity(0.6))
                .lineLimit(1)
        }
    }
}

// MARK: - Pokédex

struct PokedexView: View {
    @EnvironmentObject var data: TycoonData
    @EnvironmentObject var store: Store
    @EnvironmentObject var pool: PoolStore
    @ObservedObject private var album = Album.shared
    @ObservedObject private var facts = Facts.shared
    @ObservedObject private var dex = Dex.shared
    @AppStorage("dexShowAll") private var showAll = false
    @State private var gen = 0
    @State private var caught: [Int: AlbumCard] = [:]
    @State private var picked: DexPick?

    static let gens: [ClosedRange<Int>] = [1...151, 152...251, 252...386, 387...493, 494...649,
                                           650...721, 722...809, 810...905, 906...1025]

    private func name(_ n: Int) -> String { dex.mon(n)?.name ?? facts.speciesName(n) }

    private var range: [Int] {
        let top = dex.ready ? dex.mons.count : facts.speciesCount
        if gen == 0 { return Array(1...max(1, top)) }
        let r = PokedexView.gens[gen - 1]
        return Array(r.lowerBound...min(r.upperBound, top))
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(caught.count)")
                        .font(.system(size: 34, weight: .bold))
                        .monospacedDigit()
                    Text("of \(dex.ready ? dex.mons.count : facts.speciesCount) Pokémon found")
                        .foregroundStyle(Theme.soft)
                    Spacer()
                    Toggle(isOn: $showAll) {
                        Text("Show all").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.soft)
                    }
                    .toggleStyle(.switch)
                    .tint(Color(hex: 0xff5a5a))
                    .fixedSize()
                }
                ProgressView(value: Double(caught.count), total: Double(max(1, facts.speciesCount)))
                    .tint(Color(hex: 0xff5a5a))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        GenChip(title: "All", on: gen == 0) { gen = 0 }
                        ForEach(1...9, id: \.self) { g in
                            let r = PokedexView.gens[g - 1]
                            let got = caught.keys.filter { r.contains($0) }.count
                            GenChip(title: "Gen \(g) · \(got)/\(r.count)", on: gen == g) { gen = g }
                        }
                    }
                }
                if !facts.ready && !dex.ready {
                    ProgressView().frame(maxWidth: .infinity)
                }
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(range, id: \.self) { n in
                        DexCell(number: n, name: name(n), card: caught[n], mon: dex.mon(n), showAll: showAll)
                            .onTapGesture { picked = DexPick(number: n) }
                    }
                }
            }
            .padding(14)
        }
        .background(AppBackground())
        .navigationTitle("Pokédex")
        .sheet(item: $picked) { p in
            DexEntryView(caught: caught, number: p.number)
                .environmentObject(store)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .task(id: "\(album.cards.count)-\(facts.ready)") {
            if UserDefaults.standard.bool(forKey: "demoAlbum") { await album.demoFill(data: data, pool: pool) }
            caught = album.caught(facts: facts)
            let auto = UserDefaults.standard.integer(forKey: "autoDexEntry")
            if auto > 0, picked == nil {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                picked = DexPick(number: auto)
            }
        }
    }
}

private struct DexPick: Identifiable { let number: Int; var id: Int { number } }

private struct GenChip: View {
    let title: String
    let on: Bool
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(on ? Color.black : Color.white)
                .background(Capsule().fill(on ? Theme.value : Theme.panel))
                .overlay(Capsule().stroke(Theme.line, lineWidth: on ? 0 : 1))
        }
    }
}

private struct DexCell: View {
    let number: Int
    let name: String
    let card: AlbumCard?
    let mon: DexMon?
    let showAll: Bool

    private var tint: Color { PokeType.color(mon?.types.first ?? "") }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(card == nil ? Color.black.opacity(0.3) : Theme.panel)
                if let card {
                    RemoteImage(urls: card.smallImages) { Color.clear }
                        .padding(4)
                } else if showAll {
                    RadialGradient(colors: [tint.opacity(0.35), .clear], center: .center, startRadius: 2, endRadius: 44)
                    RemoteImage(urls: DexMon.smallSprite(number)) { Color.clear }
                        .padding(6)
                        .saturation(0.85)
                } else {
                    // a dark shape, like "Who's that Pokémon?"
                    RemoteImage(urls: DexMon.smallSprite(number)) {
                        Image(systemName: "questionmark")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.18))
                    }
                    .colorMultiply(.black)
                    .colorInvert()
                    .opacity(0.2)
                    .padding(6)
                }
            }
            .frame(height: 74)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(card == nil ? Color.white.opacity(0.06) : Color(hex: 0xff5a5a).opacity(0.5), lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                if card != nil {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: 0xff5a5a), .white)
                        .padding(3)
                }
            }
            Text(String(format: "#%03d", number))
                .font(.system(size: 10, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(card == nil ? Theme.soft.opacity(0.5) : Color(hex: 0xff8a8a))
            Text(card == nil && !showAll ? "???" : name)
                .font(.system(size: 10))
                .lineLimit(1)
                .foregroundStyle(card == nil ? Theme.soft.opacity(showAll ? 0.9 : 0.5) : Color.white)
        }
        .contentShape(Rectangle())
    }
}

