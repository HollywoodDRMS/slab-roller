import SwiftUI

// Pokémon master sets: every card of one Pokémon, from every English and Japanese set.
// The list for each Pokémon is made by the daily GitHub job (tools/make_species.py) and saved on the
// "pool" branch as species/<number>.json. A card fills its spot once you've ever pulled it (same as binders).

struct SpeciesCard: Identifiable, Hashable {
    let setID: String
    let id: Int          // TCGplayer product id
    let name: String
    let number: String
    let rarity: String
    let price: Double
    let image: String
    let game: String     // pokemon or pokemon-jp
    let setName: String
    let date: String     // the set's release date, yyyy-mm-dd

    var japanese: Bool { game == "pokemon-jp" }
    var smallImages: [URL] { tycoonImages(image: image, number: number, name: name, onePiece: false, large: false) }
    var largeImages: [URL] { tycoonImages(image: image, number: number, name: name, onePiece: false, large: true) }
    var year: Int { Int(date.prefix(4)) ?? 0 }
}

/// Which cards count toward a master set
enum MasterScope: String, CaseIterable, Codable, Identifiable {
    case english, japanese, both
    var id: Self { self }
    var title: String {
        switch self {
        case .english: return "English"
        case .japanese: return "Japanese"
        case .both: return "Both"
        }
    }
    func includes(_ card: SpeciesCard) -> Bool {
        switch self {
        case .english: return !card.japanese
        case .japanese: return card.japanese
        case .both: return true
        }
    }
}

@MainActor
final class MasterSets: ObservableObject {
    static let shared = MasterSets()
    nonisolated static let key = "master-sets-v1"
    private let base = "https://raw.githubusercontent.com/HollywoodDRMS/slab-roller/pool/species/"

    struct Tracked: Codable, Hashable, Identifiable {
        let n: Int
        var scope: MasterScope
        /// rewards already claimed (0 to 4: 25%, 50%, 75%, 100%)
        var claimed: Int
        let started: Date
        var id: Int { n }
    }

    @Published private(set) var tracked: [Tracked] = []
    /// Pokémon number -> [English cards, Japanese cards]
    @Published private(set) var counts: [Int: [Int]] = [:]
    @Published private(set) var cards: [Int: [SpeciesCard]] = [:]
    @Published private(set) var failed: Set<Int> = []

    private var folder: URL {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("species")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([Tracked].self, from: data) {
            tracked = saved
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tracked) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    // MARK: Tracking

    func entry(_ n: Int) -> Tracked? { tracked.first { $0.n == n } }

    func start(_ n: Int, scope: MasterScope = .english) {
        guard entry(n) == nil else { return }
        tracked.insert(Tracked(n: n, scope: scope, claimed: 0, started: Date()), at: 0)
        save()
    }

    func stop(_ n: Int) {
        tracked.removeAll { $0.n == n }
        save()
    }

    func setScope(_ n: Int, _ scope: MasterScope) {
        guard let i = tracked.firstIndex(where: { $0.n == n }) else { return }
        tracked[i].scope = scope
        save()
    }

    // MARK: Card lists

    /// How many cards each Pokémon has (for the picker)
    func loadCounts() async {
        guard counts.isEmpty else { return }
        let file = folder.appendingPathComponent("index.json")
        var data: Data? = try? Data(contentsOf: file)
        if let url = URL(string: base + "index.json"),
           let result = try? await URLSession.shared.data(from: url),
           (result.1 as? HTTPURLResponse)?.statusCode == 200 {
            data = result.0
            try? result.0.write(to: file)
        }
        guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["counts"] as? [String: [Int]] else { return }
        var out: [Int: [Int]] = [:]
        for (k, v) in list { if let n = Int(k) { out[n] = v } }
        counts = out
    }

    /// Every card of one Pokémon (from memory, GitHub, or the copy saved on the phone)
    @discardableResult
    func load(_ n: Int) async -> [SpeciesCard]? {
        if let have = cards[n] { return have }
        let file = folder.appendingPathComponent("\(n).json")
        var data: Data? = try? Data(contentsOf: file)
        if let url = URL(string: base + "\(n).json"),
           let result = try? await URLSession.shared.data(from: url),
           (result.1 as? HTTPURLResponse)?.statusCode == 200 {
            data = result.0
            try? result.0.write(to: file)
        }
        guard let data, let list = Self.parse(data) else {
            failed.insert(n)
            return nil
        }
        failed.remove(n)
        cards[n] = list
        return list
    }

    nonisolated static func parse(_ data: Data) -> [SpeciesCard]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["cards"] as? [[Any]] else { return nil }
        return rows.compactMap { r in
            guard r.count >= 10 else { return nil }
            return SpeciesCard(setID: r[0] as? String ?? "", id: (r[1] as? NSNumber)?.intValue ?? 0,
                               name: r[2] as? String ?? "", number: r[3] as? String ?? "",
                               rarity: r[4] as? String ?? "", price: (r[5] as? NSNumber)?.doubleValue ?? 0,
                               image: r[6] as? String ?? "", game: r[7] as? String ?? "pokemon",
                               setName: r[8] as? String ?? "", date: r[9] as? String ?? "")
        }
    }

    // MARK: Progress and rewards (the same play money as set binders)

    func inScope(_ n: Int) -> [SpeciesCard] {
        let scope = entry(n)?.scope ?? .english
        return (cards[n] ?? []).filter { scope.includes($0) }
    }

    func have(_ n: Int, album: Album) -> Int {
        inScope(n).filter { album.has(String($0.id)) }.count
    }

    func reached(have: Int, total: Int) -> Int {
        guard total > 0 else { return 0 }
        let share = Double(have) / Double(total)
        return Album.milestones.filter { share >= $0 - 0.000001 }.count
    }

    func unclaimed(_ n: Int, album: Album) -> Double {
        let total = inScope(n).count
        let done = entry(n)?.claimed ?? 0
        let now = reached(have: have(n, album: album), total: total)
        guard now > done else { return 0 }
        return Album.rewards[done..<now].reduce(0, +)
    }

    func claim(_ n: Int, album: Album, store: Store) -> Double {
        let amount = unclaimed(n, album: album)
        guard amount > 0, let i = tracked.firstIndex(where: { $0.n == n }) else { return 0 }
        tracked[i].claimed = reached(have: have(n, album: album), total: inScope(n).count)
        store.balance += amount
        save()
        return amount
    }
}

// MARK: - In the Binders list

struct MasterSetsSection: View {
    @ObservedObject private var masters = MasterSets.shared
    @ObservedObject private var album = Album.shared
    // "-autoMasterPick 1": screenshot step only
    @State private var picking = UserDefaults.standard.integer(forKey: "autoMasterPick") > 0
    @State private var autoOpen: Int?
    @State private var showAuto = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Pokémon master sets").font(.system(size: 18, weight: .bold))
                Spacer()
                Button { picking = true } label: {
                    Label("Add", systemImage: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Theme.panel))
                }
                .buttonStyle(.springy)
            }
            if masters.tracked.isEmpty {
                Button { picking = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "square.grid.3x3.square")
                            .font(.system(size: 24))
                            .foregroundStyle(Theme.value)
                        Text("Pick a Pokémon and collect every card it's ever been on, from every English and Japanese set.")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.soft)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                }
                .buttonStyle(.springy)
            }
            ForEach(masters.tracked) { t in
                NavigationLink { MasterSetPage(n: t.n) } label: { MasterSetRow(n: t.n) }
                    .buttonStyle(.springy)
            }
        }
        .sheet(isPresented: $picking) { MasterSetPicker() }
        .navigationDestination(isPresented: $showAuto) {
            if let autoOpen { MasterSetPage(n: autoOpen) }
        }
        .task {
            for t in masters.tracked { await masters.load(t.n) }
            // screenshot step only: "-autoMaster 25" starts Pikachu's master set and opens it
            let auto = UserDefaults.standard.integer(forKey: "autoMaster")
            if auto > 0, autoOpen == nil {
                masters.start(auto)
                await masters.load(auto)
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                autoOpen = auto
                showAuto = true
            }
        }
    }
}

private struct MasterSetRow: View {
    let n: Int
    @ObservedObject private var masters = MasterSets.shared
    @ObservedObject private var album = Album.shared
    @ObservedObject private var dex = Dex.shared

    var body: some View {
        let total = masters.inScope(n).count
        let have = masters.have(n, album: album)
        let share = total > 0 ? Double(have) / Double(total) : 0
        let stars = masters.reached(have: have, total: total)
        let reward = masters.unclaimed(n, album: album)
        let tint = PokeType.color(dex.mon(n)?.types.first ?? "")
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.25))
                RemoteImage(urls: DexMon.smallSprite(n)) { Color.clear }
                    .padding(4)
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(dex.mon(n)?.name ?? Facts.shared.speciesName(n))
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    Text(masters.entry(n)?.scope.title ?? "")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .foregroundStyle(Theme.soft)
                }
                HStack(spacing: 6) {
                    Text(masters.cards[n] == nil ? "Loading…" : "\(have) / \(total)")
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                    Spacer()
                    HStack(spacing: 2) {
                        ForEach(0..<4, id: \.self) { i in
                            Image(systemName: i < stars ? "star.fill" : "star")
                                .font(.system(size: 10))
                                .foregroundStyle(i < stars ? Theme.gold : Theme.soft.opacity(0.4))
                        }
                    }
                }
                ProgressView(value: share).tint(share >= 1 ? Theme.gold : Theme.value)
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

// MARK: - Picking a Pokémon

struct MasterSetPicker: View {
    @ObservedObject private var masters = MasterSets.shared
    @ObservedObject private var dex = Dex.shared
    @ObservedObject private var facts = Facts.shared
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var top: Int { dex.ready ? dex.mons.count : facts.speciesCount }
    private func name(_ n: Int) -> String { dex.mon(n)?.name ?? facts.speciesName(n) }

    private var shown: [Int] {
        let all = Array(1...max(1, top)).filter { (masters.counts[$0]?.reduce(0, +) ?? 1) > 0 }
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        if let number = Int(q.filter(\.isNumber)), q.allSatisfy({ $0.isNumber || $0 == "#" }) {
            return all.filter { $0 == number }
        }
        return all.filter { name($0).localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List(shown, id: \.self) { n in
                Button {
                    masters.start(n)
                    Haptics.notify(.success)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        RemoteImage(urls: DexMon.smallSprite(n)) { Color.clear }
                            .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name(n)).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                            if let c = masters.counts[n] {
                                Text("\(c[0]) English · \(c[1]) Japanese cards")
                                    .font(.system(size: 12)).foregroundStyle(Theme.soft)
                            }
                        }
                        Spacer()
                        if masters.entry(n) != nil {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.value)
                        } else {
                            Text(String(format: "#%03d", n))
                                .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(Theme.soft)
                        }
                    }
                    .frame(minHeight: 48)
                }
                .disabled(masters.entry(n) != nil)
                .listRowBackground(Theme.panel)
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Pokémon name or number")
            .navigationTitle("Pick a Pokémon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task { await masters.loadCounts() }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - One Pokémon's master set

struct MasterSetPage: View {
    let n: Int
    @EnvironmentObject var store: Store
    @ObservedObject private var masters = MasterSets.shared
    @ObservedObject private var album = Album.shared
    @ObservedObject private var dex = Dex.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showMissing = false
    @State private var picked: SpeciesCard?
    @State private var claimedAmount: Double = 0
    @State private var confirmStop = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
    private var name: String { dex.mon(n)?.name ?? Facts.shared.speciesName(n) }
    private var scope: MasterScope { masters.entry(n)?.scope ?? .english }

    private var shown: [SpeciesCard] {
        let list = masters.inScope(n)
        return showMissing ? list.filter { !album.has(String($0.id)) } : list
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                if masters.cards[n] == nil {
                    if masters.failed.contains(n) {
                        Text("Couldn't load this Pokémon's cards. Check your internet and try again.")
                            .foregroundStyle(Theme.soft)
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                } else if shown.isEmpty {
                    Text(showMissing ? "You have every card here. Amazing!" : "No \(scope.title) cards for \(name) yet.")
                        .foregroundStyle(Theme.soft)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30)
                }
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(shown) { c in
                        MasterSlot(card: c, owned: album.has(String(c.id)))
                            .onTapGesture { picked = c }
                    }
                }
            }
            .padding(14)
        }
        .background(AppBackground())
        .navigationTitle("\(name) master set")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if masters.entry(n) != nil {
                        Button(role: .destructive) { confirmStop = true } label: {
                            Label("Stop tracking", systemImage: "xmark.circle")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("More")
            }
        }
        .confirmationDialog("Stop tracking \(name)?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop tracking", role: .destructive) {
                masters.stop(n)
                dismiss()
            }
        } message: {
            Text("Your cards stay. Rewards you already claimed stay too.")
        }
        .sheet(item: $picked) { c in
            CardFactsView(cardID: String(c.id), name: c.name, set: c.setName, year: c.year,
                          price: c.price, images: c.largeImages)
        }
        .task {
            masters.start(n)
            await masters.load(n)
        }
    }

    private var header: some View {
        let list = masters.inScope(n)
        let total = list.count
        let have = masters.have(n, album: album)
        let share = total > 0 ? Double(have) / Double(total) : 0
        let reward = masters.unclaimed(n, album: album)
        let value = list.reduce(0) { $0 + $1.price }
        let tint = PokeType.color(dex.mon(n)?.types.first ?? "")
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(RadialGradient(colors: [tint.opacity(0.55), tint.opacity(0.05)], center: .center,
                                                 startRadius: 2, endRadius: 40))
                    RemoteImage(urls: DexMon.artwork(n)) { Color.clear }
                        .padding(6)
                }
                .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(have) / \(total)")
                            .font(.system(size: 30, weight: .bold))
                            .monospacedDigit()
                        Text("· \(Int((share * 100).rounded(.down)))%")
                            .foregroundStyle(Theme.soft)
                    }
                    Text("Whole set worth about \(money(value, cents: false))")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.soft)
                }
                Spacer(minLength: 0)
            }
            Picker("Cards", selection: Binding(get: { scope }, set: { masters.setScope(n, $0) })) {
                ForEach(MasterScope.allCases) { s in
                    let c = masters.cards[n].map { list in list.filter { s.includes($0) }.count }
                    Text(c.map { "\(s.title) \($0)" } ?? s.title).tag(s)
                }
            }
            .pickerStyle(.segmented)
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
                    claimedAmount = masters.claim(n, album: album, store: store)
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
}

private struct MasterSlot: View {
    let card: SpeciesCard
    let owned: Bool

    var body: some View {
        VStack(spacing: 3) {
            ZStack(alignment: .topTrailing) {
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
                if card.japanese {
                    Text("JP")
                        .font(.system(size: 9, weight: .heavy))
                        .padding(.horizontal, 4).padding(.vertical, 2)
                        .background(Capsule().fill(Color(hex: 0xd6262b)))
                        .padding(4)
                }
            }
            .aspectRatio(63.0 / 88.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(owned ? Theme.value.opacity(0.5) : Color.white.opacity(0.08), lineWidth: 1))
            Text(card.setName.replacingOccurrences(of: #"^[A-Za-z0-9]{1,6}[a-z]?:\s*"#, with: "", options: .regularExpression))
                .font(.system(size: 10))
                .foregroundStyle(owned ? Color.white : Theme.soft.opacity(0.7))
                .lineLimit(1)
            Text(card.year > 0 ? "\(card.year) · \(card.rarity)" : card.rarity)
                .font(.system(size: 9))
                .foregroundStyle(Theme.soft.opacity(0.6))
                .lineLimit(1)
        }
    }
}

/// In a Pokédex entry: open (or start) this Pokémon's master set
struct MasterSetDexButton: View {
    let n: Int
    @EnvironmentObject var store: Store
    @ObservedObject private var masters = MasterSets.shared
    @ObservedObject private var album = Album.shared
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.value)
                VStack(alignment: .leading, spacing: 2) {
                    Text(masters.entry(n) == nil ? "Start a master set" : "Open master set")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                    if let c = masters.counts[n] {
                        Text("\(c[0]) English · \(c[1]) Japanese cards")
                            .font(.system(size: 12)).foregroundStyle(Theme.soft)
                    } else {
                        Text("Every card it's ever been on").font(.system(size: 12)).foregroundStyle(Theme.soft)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.soft)
            }
            .padding(14)
            .frame(minHeight: 56)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
        }
        .buttonStyle(.springy)
        .sheet(isPresented: $open) {
            NavigationStack {
                MasterSetPage(n: n)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Done") { open = false } }
                    }
            }
            .environmentObject(store)
            .preferredColorScheme(.dark)
        }
        .task { await masters.loadCounts() }
    }
}
