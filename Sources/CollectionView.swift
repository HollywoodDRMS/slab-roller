import SwiftUI

struct CollectionView: View {
    @EnvironmentObject var store: Store
    @State private var sort = SortOrder.newest
    @State private var selected: Slab?
    @State private var selectedCert: CertSlab?
    @State private var section = Shelf.pulls
    @State private var selectedPull: PackPull?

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

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(money(shelfValue, cents: false))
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

                    if section == .pulls {
                        if store.pulls.isEmpty {
                            Text("No pack pulls yet. Open some on the Packs tab.")
                                .foregroundStyle(Theme.soft)
                                .padding(.top, 20)
                        }
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(sortedPulls) { pull in
                                Button { selectedPull = pull } label: { PullTile(pull: pull) }
                                    .buttonStyle(.plain)
                            }
                        }
                    } else if section == .certs {
                        if store.certs.isEmpty {
                            Text("No real certs yet. Tap Mystery cert on the Roll tab.")
                                .foregroundStyle(Theme.soft)
                                .padding(.top, 20)
                        }
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(sortedCerts) { cert in
                                Button { selectedCert = cert } label: { CertTile(cert: cert) }
                                    .buttonStyle(.plain)
                            }
                        }
                    } else {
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
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle("My collection")
            .sheet(item: $selected) { slab in
                SlabDetail(slab: slab)
                    .presentationDetents([.large])
            }
            .sheet(item: $selectedPull) { pull in
                PullDetail(pull: pull)
                    .presentationDetents([.large])
            }
            .sheet(item: $selectedCert) { cert in
                CertDetail(cert: cert)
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

struct CertTile: View {
    let cert: CertSlab

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CertSlabView(cert: cert, compact: true)
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
            Text(cert.title)
                .font(.system(size: 14))
                .lineLimit(1)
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
                CertSlabView(cert: cert)
                    .frame(maxWidth: 300)
                    .shadow(color: .black.opacity(0.6), radius: 18, y: 22)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PullSlabView(pull: pull, compact: true)
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
            Text(pull.name)
                .font(.system(size: 14))
                .lineLimit(1)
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
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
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
