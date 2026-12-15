import SwiftUI

// Wishlist: star the cards you're chasing. Pulling one sets off a big celebration,
// and friends can see your list (so they know what to gift you).

struct WishItem: Codable, Hashable, Identifiable {
    let id: String          // "tcg-12345"
    let name: String
    let set: String
    let image: String
    let price: Double

    var imageURL: URL? { pictureURL(image) }
}

@MainActor
final class Wishlist: ObservableObject {
    static let shared = Wishlist()
    @Published private(set) var items: [WishItem] = []
    /// Wishlist cards you've pulled at least once
    @Published private(set) var got: Set<String> = []

    init() {
        if let data = UserDefaults.standard.data(forKey: "wishlist-v1"),
           let saved = try? JSONDecoder().decode([WishItem].self, from: data) { items = saved }
        got = Set(UserDefaults.standard.stringArray(forKey: "wishlist-got") ?? [])
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: "wishlist-v1") }
        UserDefaults.standard.set(Array(got), forKey: "wishlist-got")
    }

    /// "tcg-123-psa9" and 123 both become "tcg-123"
    static func key(_ id: String) -> String {
        guard id.hasPrefix("tcg-") else { return id }
        let digits = id.dropFirst(4).prefix { $0.isNumber }
        return "tcg-" + digits
    }
    static func key(productID: Int) -> String { "tcg-\(productID)" }

    func contains(_ id: String) -> Bool { items.contains { $0.id == Wishlist.key(id) } }

    func toggle(_ card: PoolCard) {
        let k = Wishlist.key(card.id)
        if let i = items.firstIndex(where: { $0.id == k }) {
            items.remove(at: i)
        } else {
            if items.isEmpty { PriceAlerts.askPermission() }
            items.insert(WishItem(id: k, name: card.name, set: card.set, image: card.imageURL ?? "", price: card.price), at: 0)
            Haptics.select()
        }
        save()
    }

    func remove(_ item: WishItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    /// Call when a card is shown to the player: a wishlist card gets the full celebration
    func reveal(id: String, name: String) {
        let k = Wishlist.key(id)
        guard items.contains(where: { $0.id == k }) else { return }
        got.insert(k)
        save()
        Haptics.pull(level: 5)
        AchievementCenter.current?.announce(title: "Wishlist hit!", detail: "You pulled \(name)", icon: "star.circle.fill")
    }
}

// MARK: - Card search

struct CardSearchView: View {
    @EnvironmentObject var pool: PoolStore
    @ObservedObject private var wishlist = Wishlist.shared
    @State private var query = ""

    private var results: [PoolCard] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        var seen = Set<String>()
        let all = pool.cards + WifeCards.shared.cards
        return all.filter { ($0.grade == nil || ($0.id.hasPrefix("grail-") || $0.id.hasPrefix("high-"))) && $0.name.localizedCaseInsensitiveContains(q)
            && seen.insert($0.id).inserted }
            .sorted { $0.price > $1.price }
            .prefix(150).map { $0 }
    }

    var body: some View {
        List {
            if query.count < 2 {
                if wishlist.items.isEmpty {
                    Text("Search any card by name. Tap the star on a card to add it to your wishlist.")
                        .foregroundStyle(Theme.soft).listRowBackground(Color.clear)
                } else {
                    PriceAlertsSection()
                    Section("Your wishlist") {
                        ForEach(wishlist.items) { item in
                            NavigationLink {
                                CardInfoView(card: pool.cards.first { $0.id == item.id } ?? PoolCard(
                                    id: item.id, imageID: item.id, name: item.name, set: item.set, year: 0,
                                    price: item.price, grade: nil, imageURL: item.image))
                            } label: { wishRow(item) }
                            .listRowBackground(Theme.panel)
                        }
                        .onDelete { idx in idx.map { wishlist.items[$0] }.forEach { wishlist.remove($0) } }
                    }
                }
            } else {
                if results.isEmpty { Text("No cards found.").foregroundStyle(Theme.soft).listRowBackground(Color.clear) }
                ForEach(results) { card in
                    NavigationLink { CardInfoView(card: card) } label: { CardRow(card: card) }
                        .listRowBackground(Theme.panel)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Charizard, Gardevoir ex…")
        .autocorrectionDisabled()
        .navigationTitle("Card search")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if let q = UserDefaults.standard.string(forKey: "autoSearch") { query = q } }
    }

    private func wishRow(_ item: WishItem) -> some View {
        HStack(spacing: 12) {
            RemoteImage(urls: item.imageURL.map { [$0] } ?? []).aspectRatio(63.0 / 88.0, contentMode: .fit).frame(width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(item.set).font(.system(size: 11)).foregroundStyle(Theme.soft).lineLimit(1)
            }
            Spacer()
            if wishlist.got.contains(item.id) {
                Label("Got it", systemImage: "checkmark.seal.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.value)
            }
            Text(money(item.price)).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.value)
        }
    }
}

struct CardRow: View {
    let card: PoolCard
    @ObservedObject private var wishlist = Wishlist.shared

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(urls: card.smallImages).aspectRatio(63.0 / 88.0, contentMode: .fit).frame(width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text("\(card.set) · \(String(card.year))").font(.system(size: 11)).foregroundStyle(Theme.soft).lineLimit(1)
            }
            Spacer()
            if wishlist.contains(card.id) { Image(systemName: "star.fill").foregroundStyle(Theme.gold).font(.system(size: 12)) }
            Text(money(card.price)).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.value)
        }
    }
}

struct CardInfoView: View {
    let card: PoolCard
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var online: Online
    @ObservedObject private var wishlist = Wishlist.shared
    @State private var showFacts = false

    private var key: String { Wishlist.key(card.id) }
    private var mine: Int {
        store.pulls.filter { Wishlist.key($0.cardID) == key }.count
            + tycoon.cards.filter { Wishlist.key(productID: $0.cardID) == key }.count
    }
    /// Friends whose showcase has this card
    private var friendsWithIt: [String] {
        online.friends.filter { p in
            p.showcase.contains { item in
                if let pull = item.pull { return Wishlist.key(pull.cardID) == key }
                if let c = item.tycoonCard { return Wishlist.key(productID: c.cardID) == key }
                return false
            }
        }.map { $0.username }
    }
    /// Friends who want this card
    private var friendsWanting: [String] {
        online.friends.filter { ($0.wishlist ?? []).contains { $0.id == key } }.map { $0.username }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                RemoteImage(urls: card.largeImages)
                    .aspectRatio(63.0 / 88.0, contentMode: .fit)
                    .overlay { HoloOverlay(spec: HoloSpec(style: HoloStyle.of(rarity: card.rarity, name: card.name, year: card.year,
                                                                                onePiece: false, price: card.price), year: card.year)) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
                    .frame(maxWidth: 250)
                Text(money(card.price)).font(.system(size: 34, weight: .heavy)).foregroundStyle(Theme.value)
                VStack(spacing: 2) {
                    Text(card.name).font(.system(size: 18, weight: .bold)).multilineTextAlignment(.center)
                    Text("\(card.set)\(card.year > 0 ? " · \(card.year)" : "")").font(.system(size: 12)).foregroundStyle(Theme.soft)
                }
                HStack(spacing: 10) {
                    Button { wishlist.toggle(card) } label: {
                        Label(wishlist.contains(card.id) ? "On your wishlist" : "Add to wishlist",
                              systemImage: wishlist.contains(card.id) ? "star.fill" : "star")
                            .font(.system(size: 15, weight: .bold))
                            .padding(.horizontal, 18).padding(.vertical, 10)
                            .background(Capsule().fill(wishlist.contains(card.id) ? Theme.gold.opacity(0.25) : Theme.panel))
                            .foregroundStyle(wishlist.contains(card.id) ? Theme.gold : .white)
                    }
                    Button { showFacts = true } label: {
                        Label("Fun facts", systemImage: "info.circle.fill")
                            .font(.system(size: 15, weight: .bold))
                            .padding(.horizontal, 18).padding(.vertical, 10)
                            .background(Capsule().fill(Theme.panel))
                            .foregroundStyle(.white)
                    }
                }
                .sheet(isPresented: $showFacts) {
                    CardFactsView(cardID: card.id, name: card.name, set: card.set, year: card.year,
                                  price: card.price, images: card.largeImages)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ownRow("person.fill", mine > 0 ? "You own \(mine)" : "You don't own this one", mine > 0)
                    ForEach(friendsWithIt, id: \.self) { name in ownRow("person.2.fill", "\(name) has it", true) }
                    ForEach(friendsWanting, id: \.self) { name in ownRow("star.fill", "\(name) wants it", true) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
                PriceChart(productID: PriceHistory.productID(from: key))
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle("Card")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func ownRow(_ icon: String, _ text: String, _ on: Bool) -> some View {
        Label(text, systemImage: icon).font(.system(size: 14, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? .white : Theme.soft)
    }
}

/// A friend's wishlist on their profile
struct FriendWishlist: View {
    let items: [WishItem]

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Wishlist", systemImage: "star.fill").font(.system(size: 20, weight: .bold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(items) { item in
                            VStack(spacing: 4) {
                                RemoteImage(urls: item.imageURL.map { [$0] } ?? []).frame(width: 80, height: 112)
                                Text(item.name).font(.system(size: 10)).lineLimit(1).frame(width: 80)
                                Text(money(item.price)).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.value)
                            }
                        }
                    }
                }
            }
        }
    }
}
