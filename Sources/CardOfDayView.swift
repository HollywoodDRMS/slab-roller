import SwiftUI

/// Card of the day: one famous or expensive card each day, with its story, facts and price history
struct CardOfDayView: View {
    @EnvironmentObject var pool: PoolStore
    @ObservedObject private var wishlist = Wishlist.shared
    @Environment(\.dismiss) private var dismiss
    @State private var card: DailyCard?
    @State private var loaded = false

    private var poolCard: PoolCard? { card.flatMap { c in pool.cards.first(where: { $0.id == c.id }) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let card {
                    content(card)
                } else {
                    VStack(spacing: 12) {
                        if loaded {
                            Image(systemName: "wifi.exclamationmark").font(.system(size: 36)).foregroundStyle(Theme.soft)
                            Text("Couldn't load today's card. Check your internet and try again.")
                                .multilineTextAlignment(.center).foregroundStyle(Theme.soft)
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 120)
                }
            }
            .background(AppBackground())
            .navigationTitle("Card of the day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if let list = await CardOfDay.load() { card = CardOfDay.pick(list) }
            loaded = true
        }
    }

    @ViewBuilder
    private func content(_ card: DailyCard) -> some View {
        VStack(spacing: 18) {
            Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                .font(.system(size: 12, weight: .heavy))
                .tracking(1.5)
                .foregroundStyle(Theme.gold)
                .padding(.top, 8)

            ZStack {
                // a soft gold glow behind the card
                RadialGradient(colors: [Theme.gold.opacity(0.35), Color.clear], center: .center, startRadius: 10, endRadius: 190)
                    .frame(height: 330)
                RemoteImage(urls: [pictureURL(card.image)].compactMap { $0 }
                            + [card.webImage].compactMap { $0 })
                    .aspectRatio(63.0 / 88.0, contentMode: .fit)
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.gold.opacity(0.5), lineWidth: 1))
                    .shadow(color: .black.opacity(0.6), radius: 18, y: 12)
            }

            VStack(spacing: 6) {
                Text(card.name)
                    .font(.system(size: 22, weight: .heavy))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(card.year > 0 ? "\(String(card.year)) · \(card.set)" : card.set)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.soft)
                    .multilineTextAlignment(.center)
                HStack(spacing: 8) {
                    Text(money(card.price, cents: card.price < 1000))
                        .font(.system(size: 30, weight: .heavy))
                        .foregroundStyle(Theme.value)
                        .monospacedDigit()
                    if let g = card.grade {
                        Text("PSA \(g)")
                            .font(.system(size: 12, weight: .heavy))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Color(hex: 0xd42b2b)))
                    }
                }
                if let sold = card.sold {
                    Text("Record sale: \(sold)\(card.venue.map { " at \($0)" } ?? "")")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.gold)
                }
            }
            .padding(.horizontal, 20)

            VStack(spacing: 10) {
                if let story = card.story {
                    DailyFact(icon: "book.closed.fill", title: "The story", text: story, tint: Theme.gold)
                }
                if let artist = card.artist {
                    DailyFact(icon: "paintbrush.pointed.fill", title: "Drawn by", text: artist, tint: Color(hex: 0x7aa7ff))
                }
                if let mon = card.pokemon {
                    DailyFact(icon: "book.fill", title: "Pokédex · \(mon)",
                              text: card.entry.map { "\u{201C}\($0)\u{201D}" } ?? "One of the Pokémon you can collect in Slab Roller.",
                              tint: Color(hex: 0xff7a7a))
                }
                if card.id.hasPrefix("tcg-") {
                    PriceChart(productID: PriceHistory.productID(from: card.id))
                }
                if let poolCard {
                    Button { wishlist.toggle(poolCard) } label: {
                        Label(wishlist.contains(poolCard.id) ? "On your wishlist" : "Add to wishlist",
                              systemImage: wishlist.contains(poolCard.id) ? "star.fill" : "star")
                            .font(.system(size: 16, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(wishlist.contains(poolCard.id) ? Theme.gold : Color.white)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.12)))
                    }
                }
                Text("A new card every day. Add the Slab Roller widget to your Home Screen to see it there too.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.soft)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }
}

private struct DailyFact: View {
    let icon: String
    let title: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(Circle().fill(tint.opacity(0.15)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.soft)
                Text(text).font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08)))
    }
}

/// The little button on the Packs screen that opens the card of the day
struct CardOfDayButton: View {
    @State private var show = UserDefaults.standard.bool(forKey: "autoDaily")
    var body: some View {
        Button { show = true } label: {
            Image(systemName: "star.square.on.square.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.gold)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.07)))
                .overlay(Circle().stroke(Theme.gold.opacity(0.4), lineWidth: 1))
        }
        .accessibilityLabel("Card of the day")
        .sheet(isPresented: $show) { CardOfDayView() }
    }
}
