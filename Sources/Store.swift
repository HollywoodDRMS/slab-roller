import SwiftUI

/// Picks one item at random, where items with a bigger weight come up more often
func pickWeighted<T>(_ items: [T], weight: (T) -> Double) -> T {
    let total = items.reduce(0) { $0 + weight($1) }
    var r = Double.random(in: 0..<total)
    for item in items {
        r -= weight(item)
        if r < 0 { return item }
    }
    return items[items.count - 1]
}

/// Holds the collection and stats, and saves them on the phone
@MainActor
final class Store: ObservableObject {
    @Published var slabs: [Slab] = [] { didSet { save() } }
    @Published var certs: [CertSlab] = [] { didSet { save() } }
    @Published var rolls: Int = 0 { didSet { save() } }
    @Published var perRoll: Double = 5 { didSet { save() } }
    @Published private(set) var lookupsUsed: Int = 0 { didSet { save() } }
    @Published var balance: Double = 50 { didSet { save() } }
    @Published var pulls: [PackPull] = [] {
        didSet {
            save()
            noteNewPulls(oldValue)
        }
    }
    /// Real money you would have spent on the packs you opened here
    @Published var packSpend: Double = 0 { didSet { save() } }
    @Published var packsOpened: Int = 0 {
        didSet {
            save()
            if !loading, packsOpened > oldValue { Journal.shared.addPacks(packsOpened - oldValue) }
        }
    }
    @Published var resets: Int = 0 { didSet { save() } }
    @Published var forgeWins: Int = 0 { didSet { save() } }
    @Published var forgeLosses: Int = 0 { didSet { save() } }

    let startBalance: Double = 50
    /// Selling a pull gives back 90% of its price
    let sellRate = 0.9
    private var lookupDay: String = ""

    /// PSA's free limit is 100 lookups a day
    let dailyLookups = 100

    private var loading = true
    private let key = "slab-roller-v1"

    private struct Saved: Codable {
        var slabs: [Slab]
        var rolls: Int
        var perRoll: Double
        var certs: [CertSlab]?
        var lookupsUsed: Int?
        var lookupDay: String?
        var balance: Double?
        var pulls: [PackPull]?
        var packSpend: Double?
        var packsOpened: Int?
        var resets: Int?
        var forgeWins: Int?
        var forgeLosses: Int?
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            slabs = saved.slabs
            rolls = saved.rolls
            perRoll = saved.perRoll
            certs = saved.certs ?? []
            lookupsUsed = saved.lookupsUsed ?? 0
            lookupDay = saved.lookupDay ?? ""
            balance = saved.balance ?? startBalance
            pulls = saved.pulls ?? []
            packSpend = saved.packSpend ?? 0
            packsOpened = saved.packsOpened ?? 0
            resets = saved.resets ?? 0
            forgeWins = saved.forgeWins ?? 0
            forgeLosses = saved.forgeLosses ?? 0
        }
        loading = false
    }

    /// New cards go in the binders, the Pokédex and the weekly recap
    private func noteNewPulls(_ old: [PackPull]) {
        guard !loading, !pulls.isEmpty else { return }
        let known = Set(old.map(\.id))
        let fresh = pulls.filter { !known.contains($0.id) }
        guard !fresh.isEmpty else { return }
        Album.shared.add(pulls: fresh)
        Journal.shared.add(pulls: fresh)
    }

    private func save() {
        guard !loading else { return }
        let saved = Saved(slabs: slabs, rolls: rolls, perRoll: perRoll,
                          certs: certs, lookupsUsed: lookupsUsed, lookupDay: lookupDay,
                          balance: balance, pulls: pulls, packSpend: packSpend, packsOpened: packsOpened,
                          resets: resets, forgeWins: forgeWins, forgeLosses: forgeLosses)
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    // MARK: Normal rolls

    /// Rolls a random card and grade, adds it to the collection and returns it
    func roll() -> Slab {
        let tier = pickWeighted(Tier.allCases) { $0.weight }
        let pool = Catalog.cards.filter { $0.tier == tier }
        let card = pool.randomElement() ?? Catalog.cards[0]
        let grade = pickWeighted(grades) { $0.weight }
        let slab = Slab(
            id: UUID(),
            cardID: card.id,
            grade: grade.value,
            price: card.price(grade: grade.value),
            cert: String(Int.random(in: 10_000_000...99_999_999)),
            date: Date()
        )
        rolls += 1
        slabs.insert(slab, at: 0)
        if slabs.count > 1000 { slabs.removeLast(slabs.count - 1000) }
        return slab
    }

    // MARK: Mystery certs (real PSA slabs)

    private var today: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    var lookupsLeft: Int {
        lookupDay == today ? max(0, dailyLookups - lookupsUsed) : dailyLookups
    }

    private func useLookup() {
        if lookupDay != today {
            lookupDay = today
            lookupsUsed = 0
        }
        lookupsUsed += 1
    }

    var psaKey: String {
        get { Keychain.load(account: "psa-key") ?? "" }
        set {
            Keychain.save(newValue.trimmingCharacters(in: .whitespacesAndNewlines), account: "psa-key")
            objectWillChange.send()
        }
    }

    /// Looks up random cert numbers until it finds a Pokémon slab (up to 8 tries)
    func mysteryRoll() async throws -> CertSlab {
        let key = psaKey
        guard !key.isEmpty else { throw CertError.noKey }
        for _ in 0..<8 {
            guard lookupsLeft > 0 else { throw CertError.limit }
            let number = Int.random(in: 60_000_000...115_000_000)
            useLookup()
            guard let info = try await PSAService.shared.lookup(number, key: key) else { continue }
            let brand = field(info, ["Brand"])
            let category = field(info, ["Category"])
            guard brand.uppercased().contains("POKEMON") || category.uppercased().contains("POKEMON") else { continue }

            var image: String? = field(info, ["ImageURL", "FrontImageURL"])
            if image?.isEmpty ?? true { image = nil }
            if image == nil, lookupsLeft > 0 {
                useLookup()
                image = try? await PSAService.shared.frontImage(number, key: key)
            }

            let year = field(info, ["Year", "YearIssued"])
            let subject = field(info, ["Subject"])
            let cardNumber = field(info, ["CardNumber"])
            let gradeText = field(info, ["CardGrade", "GradeDescription"])
            let cert = CertSlab(
                cert: field(info, ["CertNumber"]).isEmpty ? String(number) : field(info, ["CertNumber"]),
                year: year,
                brand: brand,
                subject: subject,
                cardNumber: cardNumber,
                variety: field(info, ["Variety"]),
                gradeText: gradeText,
                imageURL: image,
                price: matchPrice(year: year, subject: subject, cardNumber: cardNumber, gradeText: gradeText),
                date: Date()
            )
            rolls += 1
            certs.insert(cert, at: 0)
            return cert
        }
        throw CertError.nothingFound
    }

    // MARK: Packs (play money)

    func canOpen(_ tier: PackTier) -> Bool { tier.free || balance >= tier.price - 0.0001 }
    func canOpen(_ tier: PackTier, count: Int) -> Bool { tier.free || balance >= tier.price * Double(count) - 0.0001 }

    /// Admin testing: the next pull is this card (once)
    var forcedNext: PoolCard?

    /// Spends play money on a pack and returns what came out of it
    func open(_ tier: PackTier, pool: PoolStore) -> PackPull? {
        guard canOpen(tier) else { return nil }
        guard let card = draw(tier, pool: pool) else { return nil }
        let cost: Double = tier.free ? 0 : tier.price
        balance -= cost
        packSpend += cost
        packsOpened += 1
        let pull = PackPull(card: card, tier: tier.name)
        pulls.insert(pull, at: 0)
        Online.brag(pull)
        Events.shared.pulled(pull.name)
        if pulls.count > 2000 { pulls.removeLast(pulls.count - 2000) }
        return pull
    }

    /// Picks the card for one opening: first the value band (the pack's odds),
    /// then a graded slab or a raw card at that value (the pack's slab chance)
    func draw(_ tier: PackTier, pool: PoolStore) -> PoolCard? {
        if let forced = forcedNext {
            forcedNext = nil
            return forced
        }
        if tier.wife { return WifeCards.shared.draw(pool: pool) }
        let band = tier.rollBand()
        return pool.randomCard(from: band.low, to: band.high, slabChance: pool.slabChance(for: tier))
    }

    func sellValue(_ pull: PackPull) -> Double { (pull.price * sellRate * 100).rounded() / 100 }

    func sell(_ pull: PackPull) {
        guard let i = pulls.firstIndex(of: pull) else { return }
        pulls.remove(at: i)
        balance += sellValue(pull)
    }

    /// The tycoon reset: back to $50 (pulls are kept)
    func resetBalance() {
        balance = startBalance
        resets += 1
    }

    var pullsValue: Double { pulls.reduce(0) { $0 + $1.price } }

    // MARK: Forge (swap several pulls for one card worth about the same)

    static let forgeMax = 8

    /// What the forged card will be worth: the total, give or take 10%.
    /// Under $10 the ends are rounded inward to the nearest 10 cents.
    nonisolated static func forgeRange(total: Double) -> (low: Double, high: Double) {
        if total <= 0 { return (0, 0) }
        var low: Double = (total * 0.9 * 100).rounded() / 100
        var high: Double = (total * 1.1 * 100).rounded() / 100
        if low < 10 { low = (low * 10 - 0.0001).rounded(.up) / 10 }
        if high < 10 { high = (high * 10 + 0.0001).rounded(.down) / 10 }
        if high < low { high = low }
        return (low, high)
    }

    /// Picks the forged card but changes nothing yet, so the collection can't give it away
    /// while the animation is still getting ready. Call commitForge once the animation covers the screen.
    func forgeDraw(_ inputs: [PackPull], pool: PoolStore) -> PackPull? {
        guard inputs.count >= 2, inputs.count <= Store.forgeMax else { return nil }
        let total: Double = inputs.reduce(0) { $0 + $1.price }
        let range = Store.forgeRange(total: total)
        let slabChance: Double = Packs.slabTarget(price: total)
        guard let card = pool.pick(from: range.low, to: range.high + 0.005, slabChance: slabChance) else { return nil }
        return PackPull(card: card, tier: "Forge")
    }

    /// Swaps the inputs for the forged card (only once; calling it again does nothing)
    func commitForge(_ inputs: [PackPull], result: PackPull) {
        guard !pulls.contains(where: { $0.id == result.id }) else { return }
        let used = Set(inputs.map { $0.id })
        pulls.removeAll { used.contains($0.id) }
        pulls.insert(result, at: 0)
        forgeWins += 1
    }

    /// Swaps the chosen pulls for one random card in that value range
    func forge(_ inputs: [PackPull], pool: PoolStore) -> PackPull? {
        guard inputs.count >= 2, inputs.count <= Store.forgeMax else { return nil }
        let total: Double = inputs.reduce(0) { $0 + $1.price }
        let range = Store.forgeRange(total: total)
        // Only cards inside the promised range count. If there are none, nothing is swapped.
        // Bigger forges give a graded slab more often, the same way dearer packs do.
        let slabChance: Double = Packs.slabTarget(price: total)
        guard let card = pool.pick(from: range.low, to: range.high + 0.005, slabChance: slabChance) else { return nil }
        let used = Set(inputs.map { $0.id })
        pulls.removeAll { used.contains($0.id) }
        let forged = PackPull(card: card, tier: "Forge")
        pulls.insert(forged, at: 0)
        forgeWins += 1
        return forged
    }

    /// Used only by the screenshot step: adds a few cheap pulls so there is something to forge
    func seedPulls(_ count: Int, pool: PoolStore) {
        guard pulls.count < count else { return }
        for _ in pulls.count..<count {
            if let card = pool.randomCard(from: 2, to: 12) {
                pulls.insert(PackPull(card: card, tier: "Basic Pack"), at: 0)
            }
        }
    }

    /// Used only by the screenshot step: free pulls from one pack, picked exactly like a real opening
    func seedPulls(_ count: Int, from tier: PackTier, pool: PoolStore) {
        for _ in 0..<count {
            if let card = draw(tier, pool: pool) {
                pulls.insert(PackPull(card: card, tier: tier.name), at: 0)
            }
        }
    }

    /// Used only by the screenshot step: opens every pack many times (for free, keeping nothing)
    /// and notes how often a slab came out, so the slab odds can be checked against the real code
    func slabReport(pool: PoolStore, draws: Int = 500) -> String {
        var lines: [String] = []
        for tier in Packs.tiers where !tier.wife {
            let chance: Double = pool.slabChance(for: tier)
            var slabs = 0
            for _ in 0..<draws {
                let band = tier.rollBand()
                if let card = pool.randomCard(from: band.low, to: band.high, slabChance: chance), card.grade != nil {
                    slabs += 1
                }
            }
            let got: Double = Double(slabs) / Double(draws) * 100
            let shown: Double = pool.slabOdds(for: tier) * 100
            let line: String = "\(tier.name): \(slabs) of \(draws) pulls were slabs ("
                + String(format: "%.1f", got) + "%), odds shown in the app " + String(format: "%.1f", shown) + "%"
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Totals

    /// Real money not spent: free rolls (at your per-roll amount) plus every pack's real price
    var kept: Double { Double(rolls) * perRoll + packSpend }
    var totalValue: Double { slabs.reduce(0) { $0 + $1.price } + certs.reduce(0) { $0 + ($1.price ?? 0) } }
    var grails: Int { slabs.filter { $0.card?.tier == .grail }.count }

    func clear() {
        slabs = []
        certs = []
        pulls = []
        rolls = 0
        packSpend = 0
        packsOpened = 0
        forgeWins = 0
        forgeLosses = 0
        balance = startBalance
    }
}
