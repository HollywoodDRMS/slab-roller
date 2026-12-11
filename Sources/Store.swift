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
        }
        loading = false
    }

    private func save() {
        guard !loading else { return }
        let saved = Saved(slabs: slabs, rolls: rolls, perRoll: perRoll,
                          certs: certs, lookupsUsed: lookupsUsed, lookupDay: lookupDay)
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

    // MARK: Totals

    var kept: Double { Double(rolls) * perRoll }
    var totalValue: Double { slabs.reduce(0) { $0 + $1.price } + certs.reduce(0) { $0 + ($1.price ?? 0) } }
    var grails: Int { slabs.filter { $0.card?.tier == .grail }.count }

    func clear() {
        slabs = []
        certs = []
        rolls = 0
    }
}
