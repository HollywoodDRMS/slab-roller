import SwiftUI

/// The cards waiting on the "Confirm Forge" sheet
struct ForgePlan: Identifiable {
    let id = UUID()
    let pulls: [PackPull]

    var range: (low: Double, high: Double) {
        let total: Double = pulls.reduce(0) { $0 + $1.price }
        return Store.forgeRange(total: total)
    }
}

/// One forge in progress: the cards that went in and the card that came out
struct ForgeJob: Identifiable {
    let id = UUID()
    let inputs: [PackPull]
    let result: PackPull
}

struct CollectionView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var pool: PoolStore
    @State private var sort = SortOrder.newest
    @State private var selected: Slab?
    @State private var selectedCert: CertSlab?
    @State private var section = Shelf.pulls
    @State private var selectedPull: PackPull?

    // Forge mode (the hammer button)
    @State private var forging = false
    /// The cards chosen so far, in the order they were tapped
    @State private var picked: [UUID] = []
    @State private var computing = false
    @State private var computeToken = 0
    /// Set while the "Confirm Forge" sheet is open
    @State private var plan: ForgePlan?
    @State private var pending: ForgeJob?
    @State private var job: ForgeJob?
    @State private var failed = false
    @State private var noMatch = false
    @State private var autoStarted = false
    @State private var openBinders = UserDefaults.standard.integer(forKey: "autoBinder") > 0
    @State private var openDex = UserDefaults.standard.bool(forKey: "autoDex")
    @State private var openChart = UserDefaults.standard.bool(forKey: "autoValueChart")
    @State private var openBadges = UserDefaults.standard.bool(forKey: "autoBadges")
    @State private var openReal = UserDefaults.standard.bool(forKey: "autoRealCards")
    @ObservedObject private var real = RealCards.shared
    @ObservedObject private var album = Album.shared

    enum Shelf: Hashable { case pulls, rolls, certs }

    enum SortOrder: String, CaseIterable, Identifiable {
        case newest = "Newest", price = "Price", grade = "Grade"
        var id: Self { self }
    }

    private var sorted: [Slab] {
        switch sort {
        case .newest: return store.slabs
        case .price: return store.slabs.sorted { $0.price > $1.price }
        case .grade: return store.slabs.sorted { ($0.grade, $0.price) > ($1.grade, $1.price) }
        }
    }

    private var shelfValue: Double {
        switch section {
        case .pulls: return store.pullsValue
        case .rolls: return store.slabs.reduce(0) { $0 + $1.price }
        case .certs: return store.certs.reduce(0) { $0 + ($1.price ?? 0) }
        }
    }

    private var sortedPulls: [PackPull] {
        switch sort {
        case .newest: return store.pulls
        case .price: return store.pulls.sorted { $0.price > $1.price }
        case .grade: return store.pulls.sorted { ($0.grade ?? 0, $0.price) > ($1.grade ?? 0, $1.price) }
        }
    }

    private var sortedCerts: [CertSlab] {
        switch sort {
        case .newest: return store.certs
        case .price: return store.certs.sorted { ($0.price ?? 0) > ($1.price ?? 0) }
        case .grade: return store.certs.sorted { (Double($0.gradeNumber) ?? 0) > (Double($1.gradeNumber) ?? 0) }
        }
    }

    private var pickedPulls: [PackPull] {
        picked.compactMap { id in store.pulls.first { $0.id == id } }
    }

    private var pickedRange: (low: Double, high: Double) {
        let total: Double = pickedPulls.reduce(0) { $0 + $1.price }
        return Store.forgeRange(total: total)
    }

    private var showFab: Bool { section == .pulls && !forging && !store.pulls.isEmpty }

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            shelves
                .sheet(item: $selected) { slab in
                    SlabDetail(slab: slab)
                        .presentationDetents([.large])
                }
                .fullScreenCover(item: $selectedPull) { pull in
                    PullViewer(pull: pull)
                }
                .sheet(item: $selectedCert) { cert in
                    CertDetail(cert: cert)
                        .presentationDetents([.large])
                }
                .sheet(item: $plan, onDismiss: afterConfirm) { plan in
                    ConfirmForgeSheet(pulls: plan.pulls, low: plan.range.low, high: plan.range.high,
                                      onAccept: { accept(plan.pulls) })
                        .presentationDetents([.large])
                        .presentationDragIndicator(.visible)
                }
                .fullScreenCover(item: $job) { job in
                    ForgeRitual(inputs: job.inputs, result: job.result).holdsPopups()
                }
                .alert("No card in that range", isPresented: $noMatch) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("There is no card worth that much in the pool right now, so nothing was swapped. Try a different mix of cards.")
                }
        }
    }

    // MARK: Pieces of the screen

    private var shelves: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if section == .pulls {
                    pullShelf
                } else if section == .certs {
                    certShelf
                } else {
                    rollShelf
                }
            }
            .padding(16)
            .padding(.bottom, showFab ? 64 : 0)
        }
        .background(AppBackground())
        .navigationTitle("My collection")
        .navigationDestination(isPresented: $openBinders) { BinderListView() }
        .navigationDestination(isPresented: $openDex) { PokedexView() }
        .navigationDestination(isPresented: $openChart) { ValueChartView() }
        .navigationDestination(isPresented: $openBadges) { BadgeCaseView() }
        .navigationDestination(isPresented: $openReal) { RealCardsView() }
        .overlay(alignment: .bottomTrailing) { fab }
        .safeAreaInset(edge: .bottom, spacing: 0) { forgeBar }
        .onChange(of: section) { _ in
            if forging { closeForge() }
        }
        .onAppear {
            seedPackIfAsked()
            autoForgeIfAsked()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink { ValueChartView() } label: { ValueChartCard() }
                .buttonStyle(.springy)
            HStack(spacing: 10) {
                NavigationLink { BinderListView() } label: {
                    AlbumButton(icon: "books.vertical.fill", title: "Set binders",
                                detail: "\(album.perSet.count) sets started", tint: Theme.value)
                }
                NavigationLink { PokedexView() } label: {
                    AlbumButton(icon: "circle.grid.cross.fill", title: "Pokédex",
                                detail: "Find all \(Facts.shared.speciesCount)", tint: Color(hex: 0xff6b6b))
                }
            }
            .buttonStyle(.springy)
            HStack(spacing: 10) {
                NavigationLink { RealCardsView() } label: {
                    AlbumButton(icon: "camera.viewfinder", title: "My real cards",
                                detail: real.cards.isEmpty ? "Scan what you own" : "\(real.cards.count) · \(money(real.total, cents: false))",
                                tint: Color(hex: 0x6bc8ff))
                }
                NavigationLink { BadgeCaseView() } label: {
                    AlbumButton(icon: "medal.fill", title: "Badge case", detail: "Medals & backs", tint: Theme.gold)
                }
            }
            .buttonStyle(.springy)
            HStack(alignment: .firstTextBaseline) {
                Text(money(shelfValue, cents: false)).rolling(shelfValue)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Theme.value)
                Text(section == .pulls ? "pack pulls · sellable" : "showcase · not sellable")
                    .foregroundStyle(Theme.soft)
            }

            Picker("Show", selection: $section) {
                Text("Packs (\(store.pulls.count))").tag(Shelf.pulls)
                Text("Free (\(store.slabs.count))").tag(Shelf.rolls)
                Text("Certs (\(store.certs.count))").tag(Shelf.certs)
            }
            .pickerStyle(.segmented)

            Picker("Sort", selection: $sort) {
                ForEach(SortOrder.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder private var pullShelf: some View {
        if store.pulls.isEmpty {
            Text("No pack pulls yet. Open some on the Packs tab.")
                .foregroundStyle(Theme.soft)
                .padding(.top, 20)
        }
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(sortedPulls) { pull in
                Button { tapPull(pull) } label: {
                    PullTile(pull: pull, forgeMark: forging ? picked.contains(pull.id) : nil)
                }
                .buttonStyle(.springy)
            }
        }
    }

    @ViewBuilder private var certShelf: some View {
        if store.certs.isEmpty {
            Text("No real certs yet. Tap Mystery cert on the Roll tab.")
                .foregroundStyle(Theme.soft)
                .padding(.top, 20)
        }
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(sortedCerts) { cert in
                Button { selectedCert = cert } label: { CertTile(cert: cert) }
                    .buttonStyle(.springy)
            }
        }
    }

    @ViewBuilder private var rollShelf: some View {
        if store.slabs.isEmpty {
            Text("Nothing yet. Your slabs will line up here.")
                .foregroundStyle(Theme.soft)
                .padding(.top, 20)
        }
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(sorted) { slab in
                Button { selected = slab } label: { SlabTile(slab: slab) }
                    .buttonStyle(.springy)
            }
        }
    }

    @ViewBuilder private var fab: some View {
        if showFab {
            ForgeFab { openForge() }
                .padding(.trailing, 18)
                .padding(.bottom, 16)
        }
    }

    @ViewBuilder private var forgeBar: some View {
        if forging {
            ForgeBar(count: picked.count, low: pickedRange.low, high: pickedRange.high,
                     computing: computing, allPicked: !sortedPulls.isEmpty && Set(picked).isSuperset(of: sortedPulls.map(\.id)),
                     onNext: next, onClose: closeForge, onSelectAll: toggleAll)
                .padding(.bottom, 8)
        }
    }

    // MARK: Forge steps

    private func tapPull(_ pull: PackPull) {
        if forging {
            toggle(pull)
        } else {
            selectedPull = pull
        }
    }

    private func openForge() {
        picked = []
        computing = false
        Haptics.impact(.light)
        withAnimation(.easeOut(duration: 0.2)) { forging = true }
    }

    private func closeForge() {
        withAnimation(.easeOut(duration: 0.2)) { forging = false }
        picked = []
    }

    /// Adds a card to the forge, or takes it back out. There's no limit on how many.
    private func toggle(_ pull: PackPull) {
        if let i = picked.firstIndex(of: pull.id) {
            picked.remove(at: i)
        } else {
            picked.append(pull.id)
        }
        Haptics.select()
        showComputing()
    }

    /// Picks every card on the shelf, or clears them all if they're all picked already
    private func toggleAll() {
        let all: [UUID] = sortedPulls.map(\.id)
        if !all.isEmpty && Set(picked).isSuperset(of: all) {
            picked = []
        } else {
            let have = Set(picked)
            picked += all.filter { !have.contains($0) }
        }
        Haptics.impact(.light)
        showComputing()
    }

    private func showComputing() {
        // a short shimmer while the new value range "works out", like the real thing
        computeToken += 1
        let run = computeToken
        computing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if run == computeToken { computing = false }
        }
    }

    private func next() {
        let chosen: [PackPull] = pickedPulls
        guard chosen.count >= 2 else { return }
        plan = ForgePlan(pulls: chosen)
    }

    /// "Accept" was tapped: do the swap, close the sheet, then play the animation
    private func accept(_ inputs: [PackPull]) {
        // the card is picked now but only added to the collection once the animation covers the screen
        if let forged = store.forgeDraw(inputs, pool: pool) {
            pending = ForgeJob(inputs: inputs, result: forged)
            picked = []
            forging = false
        } else {
            failed = true
        }
        plan = nil
    }

    /// Runs once the confirm sheet has fully closed
    private func afterConfirm() {
        if let nextJob = pending {
            pending = nil
            job = nextJob
        } else if failed {
            failed = false
            noMatch = true
        }
    }

    /// Used only by the screenshot step ("-seedPack 7"): fills the shelf with free pulls
    /// from that pack (1 = the cheapest), so a screenshot shows its mix of raw cards and slabs
    private func seedPackIfAsked() {
        let wanted: Int = UserDefaults.standard.integer(forKey: "seedPack")
        guard wanted >= 1, wanted <= Packs.tiers.count, !autoStarted else { return }
        autoStarted = true
        let tier: PackTier = Packs.tiers[wanted - 1]
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            store.seedPulls(8, from: tier, pool: pool)
            section = .pulls
            // "-autoTilt 1" opens the first slab, "-autoTilt 2" the first raw card, to film the 3D view
            let tilt: Int = UserDefaults.standard.integer(forKey: "autoTilt")
            if tilt > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let wantSlab: Bool = tilt == 1
                    selectedPull = store.pulls.first { ($0.grade != nil) == wantSlab } ?? store.pulls.first
                }
            }
            if UserDefaults.standard.bool(forKey: "slabReport") {
                let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let report: String = store.slabReport(pool: pool)
                try? report.write(to: folder.appendingPathComponent("slab-check.txt"), atomically: true, encoding: .utf8)
            }
        }
    }

    /// Used only by the screenshot step ("-autoForge 8"): plays a whole forge with no taps
    private func autoForgeIfAsked() {
        let wanted: Int = UserDefaults.standard.integer(forKey: "autoForge")
        guard wanted > 0, !autoStarted else { return }
        autoStarted = true
        let count: Int = max(wanted, 2)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            store.seedPulls(count + 2, pool: pool)
            section = .pulls
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { openForge() }
        for i in 0..<count {
            let at: Double = 4.5 + 0.5 * Double(i)
            DispatchQueue.main.asyncAfter(deadline: .now() + at) {
                let list: [PackPull] = sortedPulls
                if i < list.count { toggle(list[i]) }
            }
        }
        let showSheet: Double = 4.5 + 0.5 * Double(count) + 1.2
        let pressAccept: Double = showSheet + 2.5
        DispatchQueue.main.asyncAfter(deadline: .now() + showSheet) { next() }
        DispatchQueue.main.asyncAfter(deadline: .now() + pressAccept) {
            if let waiting = plan { accept(waiting.pulls) }
        }
    }
}

struct SlabTile: View {
    let slab: Slab

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SlabView(slab: slab, showFront: true, compact: true)
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
            if let card = slab.card {
                Text(card.name)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(2, reservesSpace: true)
                    .fixedSize(horizontal: false, vertical: true)
                Text(money(slab.price))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(card.tier == .grail ? Theme.gold : Theme.value)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("\(gradeWord(slab.grade)) \(slab.grade) · \(card.set)")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.soft)
                    .lineLimit(1)
                SourceTag(text: "PriceCharting").padding(.top, 2)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(colors: [Color(hex: 0x1a2a24), Color(hex: 0x111b17)], startPoint: .top, endPoint: .bottom))
        )
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
    }
}

struct SlabDetail: View {
    let slab: Slab
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 16) {
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.system(size: 17, weight: .semibold))
                }
                TiltView(width: 270, aspect: 0.62, thickness: 11, corner: 16, edge: Color(hex: 0xaeb6bf),
                         holo: 0.4, glass: true) {
                    SlabView(slab: slab, showFront: true)
                } back: {
                    SlabView(slab: slab, showFront: false)
                }
                .padding(.vertical, 24)
                if let card = slab.card {
                    Text(money(slab.price))
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(card.tier == .grail ? Theme.gold : .white)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text("\(card.name) · \(gradeWord(slab.grade)) \(slab.grade)")
                        .font(.system(size: 17, weight: .medium))
                    Text("\(String(card.year)) \(card.set) #\(card.number) · \(card.tier.title)")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.soft)
                    SourceTag(text: Catalog.priceSource)
                }
                Spacer()
            }
            .padding(20)
        }
    }
}

struct CertTile: View {
    let cert: CertSlab

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CertSlabView(cert: cert, compact: true)
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
            Text(cert.title)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
            Text(cert.price.map { money($0) } ?? "No price")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(cert.price == nil ? Theme.soft : Theme.value)
                .lineLimit(1)
            Text("\(cert.gradeText) · \(cert.year)")
                .font(.system(size: 12))
                .foregroundStyle(Theme.soft)
                .lineLimit(1)
            SourceTag(text: "PSA cert").padding(.top, 2)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(colors: [Color(hex: 0x1a2a24), Color(hex: 0x111b17)], startPoint: .top, endPoint: .bottom))
        )
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
    }
}

struct CertDetail: View {
    let cert: CertSlab
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 16) {
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.system(size: 17, weight: .semibold))
                }
                TiltView(width: 270, aspect: 0.62, thickness: 11, corner: 12, edge: Color(hex: 0xaeb6bf),
                         holo: 0.3, glass: true) {
                    CertSlabView(cert: cert)
                } back: {
                    PlainSlabBack(cert: String(cert.cert))
                        .frame(width: 270, height: 270 / 0.62)
                }
                .padding(.vertical, 24)
                Text(cert.price.map { money($0) } ?? "No price")
                    .font(.system(size: 40, weight: .bold))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("\(cert.title) · \(cert.gradeText)")
                    .font(.system(size: 17, weight: .medium))
                    .multilineTextAlignment(.center)
                Text("\(cert.year) \(cert.brand.capitalized) #\(cert.cardNumber)")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.soft)
                    .multilineTextAlignment(.center)
                if let link = cert.psaLink {
                    Link("See it on PSA (#\(cert.cert))", destination: link)
                        .font(.system(size: 15, weight: .semibold))
                }
                Spacer()
            }
            .padding(20)
        }
    }
}

struct PullTile: View {
    let pull: PackPull
    /// nil = normal. While choosing cards to forge: true if this one is picked, false if not.
    var forgeMark: Bool? = nil

    var body: some View {
        let on: Bool = forgeMark ?? false
        VStack(alignment: .leading, spacing: 4) {
            PullSlabView(pull: pull, compact: true)
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
            Text(pull.name)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
            Text(money(pull.price))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.value)
                .lineLimit(1)
            Text(pull.tier)
                .font(.system(size: 12))
                .foregroundStyle(Theme.soft)
                .lineLimit(1)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(colors: [Color(hex: 0x1a2a24), Color(hex: 0x111b17)], startPoint: .top, endPoint: .bottom))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(on ? Color.white.opacity(0.75) : Theme.line, lineWidth: on ? 2 : 1)
        )
        .overlay(alignment: .bottomTrailing) {
            if let forgeMark {
                ForgeMark(on: forgeMark).padding(10)
            }
        }
    }
}

struct PullDetail: View {
    let pull: PackPull
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 16) {
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.system(size: 17, weight: .semibold))
                }
                PullSlabView(pull: pull)
                    .frame(maxWidth: 300)
                    .shadow(color: .black.opacity(0.6), radius: 18, y: 22)
                Text(money(pull.price))
                    .font(.system(size: 40, weight: .bold))
                Text(pull.name + (pull.grade.map { " · \(gradeWord($0)) \($0)" } ?? ""))
                    .font(.system(size: 17, weight: .medium))
                Text("\(String(pull.year)) \(pull.set)\(pull.number.isEmpty ? "" : " #" + pull.number) · from \(pull.tier)")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.soft)
                    .multilineTextAlignment(.center)
                Button {
                    store.sell(pull)
                    dismiss()
                } label: {
                    Text("Sell for \(money(store.sellValue(pull))) play money")
                        .font(.system(size: 17, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(.white)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.green))
                }
                Spacer()
            }
            .padding(20)
        }
    }
}

/// The Binders and Pokédex buttons at the top of the collection
private struct AlbumButton: View {
    let icon: String
    let title: String
    let detail: String
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle()
                    .stroke(LinearGradient(colors: [Color.white.opacity(0.35), tint.opacity(0.2)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(LinearGradient(colors: [Color.white, tint], startPoint: .top, endPoint: .bottom))
            }
            .frame(width: 38, height: 38)
            .shadow(color: tint.opacity(0.35), radius: 6)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 15, weight: .bold))
                Text(detail).font(.system(size: 11)).foregroundStyle(Theme.soft).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14).fill(Theme.panel)
                .overlay(alignment: .topLeading) {
                    RadialGradient(colors: [tint.opacity(0.16), .clear], center: .topLeading, startRadius: 0, endRadius: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
        )
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
    }
}
