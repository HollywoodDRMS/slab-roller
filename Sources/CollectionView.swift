import SwiftUI

struct CollectionView: View {
    @EnvironmentObject var store: Store
    @State private var sort = SortOrder.newest
    @State private var selected: Slab?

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

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(money(store.totalValue, cents: false))
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(Theme.value)
                        Text("total · \(store.slabs.count) slabs")
                            .foregroundStyle(Theme.soft)
                    }

                    Picker("Sort", selection: $sort) {
                        ForEach(SortOrder.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if store.slabs.isEmpty {
                        Text("Nothing yet. Your slabs will line up here.")
                            .foregroundStyle(Theme.soft)
                            .padding(.top, 20)
                    }

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(sorted) { slab in
                            Button { selected = slab } label: { SlabTile(slab: slab) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle("My collection")
            .sheet(item: $selected) { slab in
                SlabDetail(slab: slab)
                    .presentationDetents([.large])
            }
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
                    .font(.system(size: 14))
                    .lineLimit(1)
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
                SlabView(slab: slab, showFront: true)
                    .frame(maxWidth: 300)
                    .shadow(color: .black.opacity(0.6), radius: 18, y: 22)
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
