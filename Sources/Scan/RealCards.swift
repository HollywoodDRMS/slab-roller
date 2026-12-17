import PhotosUI
import SwiftUI

// "My real cards": scan the real cards you own with the camera (the same reader as Lot Scanner)
// and keep them in their own binder with today's TCGplayer prices. They're kept apart from your
// play-money collection and don't count on leaderboards. Saved on the phone and in the cloud save.

struct RealCard: Codable, Identifiable, Hashable {
    var id = UUID()
    let catalogID: Int
    var name: String
    var number: String
    var setName: String
    var year: Int
    var printing: String?
    var price: Double
    var added = Date()
    /// Left/right and top/bottom centering when it was scanned (0.5 is perfect)
    var leftRight: Double?
    var topBottom: Double?

    var smallImage: [URL] { [URL(string: "https://tcgplayer-cdn.tcgplayer.com/product/\(catalogID)_200w.jpg")!] }
    var bigImage: [URL] {
        [URL(string: "https://tcgplayer-cdn.tcgplayer.com/product/\(catalogID)_in_1000x1000.jpg")!,
         URL(string: "https://tcgplayer-cdn.tcgplayer.com/product/\(catalogID)_200w.jpg")!]
    }
    var link: URL? { URL(string: "https://www.tcgplayer.com/product/\(catalogID)") }
}

@MainActor
final class RealCards: ObservableObject {
    static let shared = RealCards()
    nonisolated static let fileName = "real-cards.json"

    @Published var cards: [RealCard] = [] { didSet { save() } }

    private var file: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(RealCards.fileName)
    }

    init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([RealCard].self, from: data) {
            cards = saved
        }
    }

    var total: Double { cards.reduce(0) { $0 + $1.price } }

    private func save() {
        if let data = try? JSONEncoder().encode(cards) { try? data.write(to: file, options: .atomic) }
    }

    @discardableResult
    func add(_ found: FoundCard) -> RealCard? {
        guard let info = found.match.card else { return nil }
        var card = RealCard(catalogID: info.id, name: info.name, number: info.number, setName: info.set.name,
                            year: info.set.year, printing: info.defaultPrinting, price: info.price(nil)?.price ?? 0)
        card.leftRight = found.centering?.leftRight
        card.topBottom = found.centering?.topBottom
        cards.insert(card, at: 0)
        return card
    }

    func remove(_ id: UUID) { cards.removeAll { $0.id == id } }

    func setPrinting(_ id: UUID, _ printing: String) {
        guard let i = cards.firstIndex(where: { $0.id == id }),
              let info = PriceList.shared.index.card(cards[i].catalogID) else { return }
        cards[i].printing = printing
        cards[i].price = info.price(printing)?.price ?? cards[i].price
    }

    /// Today's prices from the downloaded price list
    func reprice() {
        let index = PriceList.shared.index
        var changed = cards
        var any = false
        for i in changed.indices {
            if let info = index.card(changed[i].catalogID), let p = info.price(changed[i].printing)?.price, p != changed[i].price {
                changed[i].price = p
                any = true
            }
        }
        if any { cards = changed }
    }
}

// MARK: - The binder

struct RealCardsView: View {
    @ObservedObject private var real = RealCards.shared
    @ObservedObject private var prices = PriceList.shared
    @State private var scanning = false
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var note = ""
    @State private var byValue = true
    @State private var picked: RealCard?

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    private var sorted: [RealCard] {
        byValue ? real.cards.sorted { $0.price > $1.price } : real.cards
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                summary
                HStack(spacing: 10) {
                    Button { scanning = true } label: {
                        Label("Scan with camera", systemImage: "camera.viewfinder")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.green))
                            .foregroundStyle(.white)
                    }
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label(reading ? "Reading…" : "From a photo", systemImage: "photo.on.rectangle")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
                            .foregroundStyle(.white)
                    }
                    .disabled(reading || !prices.ready)
                }
                .buttonStyle(.springy)
                if !prices.ready {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Getting today's prices for every card…").font(.system(size: 13)).foregroundStyle(Theme.soft)
                    }
                }
                if !note.isEmpty {
                    Text(note).font(.system(size: 13)).foregroundStyle(Theme.soft)
                }
                if real.cards.isEmpty {
                    empty
                } else {
                    Picker("Sort", selection: $byValue) {
                        Text("Most valuable").tag(true)
                        Text("Newest").tag(false)
                    }
                    .pickerStyle(.segmented)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(sorted) { card in
                            Button { picked = card } label: { RealTile(card: card) }
                                .buttonStyle(.springy)
                        }
                    }
                }
                Text("Prices are TCGplayer market prices, updated daily. Real cards are kept apart from your play money and don't count on leaderboards.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.soft)
                    .padding(.top, 6)
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle("My real cards")
        .fullScreenCover(isPresented: $scanning) { RealScanView() }
        .sheet(item: $picked) { card in
            RealCardDetail(card: card)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: photo) { item in
            guard let item else { return }
            Task { await read(item) }
        }
        .task {
            if !prices.ready { await prices.refresh() }
            real.reprice()
        }
    }

    private var summary: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(money(real.total, cents: false))
                .font(.system(size: 34, weight: .heavy))
                .foregroundStyle(Theme.value)
                .monospacedDigit()
            Text("\(real.cards.count) real card\(real.cards.count == 1 ? "" : "s")")
                .foregroundStyle(Theme.soft)
            Spacer()
        }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "rectangle.stack.badge.plus")
                .font(.system(size: 40))
                .foregroundStyle(Theme.value)
            Text("Scan the real cards you own")
                .font(.system(size: 18, weight: .bold))
            Text("Point the camera at your cards on a table, or pick a photo. Each card is read by its name and number and gets today's price.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.soft)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.panel))
    }

    private func read(_ item: PhotosPickerItem) async {
        reading = true
        defer { reading = false; photo = nil }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            note = "Couldn't open that photo."
            return
        }
        let index = prices.index
        let found = await Task.detached(priority: .userInitiated) { CardReader.read(image, index: index) }.value
        var added = 0
        for f in found where f.match.card != nil && f.match.confidence != .none {
            real.add(f)
            added += 1
        }
        note = added == 0 ? "No cards could be read in that photo. Try brighter light, straight from above."
            : "Added \(added) card\(added == 1 ? "" : "s") from the photo."
        if added > 0 { Haptics.notify(.success) }
    }
}

private struct RealTile: View {
    let card: RealCard

    var body: some View {
        VStack(spacing: 5) {
            RemoteImage(urls: card.smallImage) { RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.05)) }
                .aspectRatio(63.0 / 88.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .shadow(color: .black.opacity(0.35), radius: 4, y: 3)
            Text(card.name)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            Text(money(card.price))
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(Theme.value)
                .monospacedDigit()
        }
    }
}

private struct RealCardDetail: View {
    let card: RealCard
    @ObservedObject private var real = RealCards.shared
    @ObservedObject private var prices = PriceList.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var confirmRemove = false

    private var current: RealCard { real.cards.first { $0.id == card.id } ?? card }
    private var info: CardInfo? { prices.index.card(card.catalogID) }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                RemoteImage(urls: current.bigImage) { ProgressView() }
                    .frame(width: 230, height: 230 / 0.716)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
                    .padding(.top, 20)
                Text(current.name).font(.system(size: 24, weight: .heavy)).multilineTextAlignment(.center)
                Text("\(current.setName) · \(current.number) · \(String(current.year))")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.soft)
                    .multilineTextAlignment(.center)
                Text(money(current.price))
                    .font(.system(size: 34, weight: .heavy))
                    .foregroundStyle(Theme.value)
                    .monospacedDigit()
                if let info, info.prices.count > 1 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Which printing is it?").font(.system(size: 15, weight: .bold))
                        ForEach(info.prices, id: \.printing) { p in
                            Button {
                                real.setPrinting(card.id, p.printing)
                                Haptics.select()
                            } label: {
                                HStack {
                                    Image(systemName: (current.printing ?? info.defaultPrinting) == p.printing ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(Theme.value)
                                    Text(p.printing)
                                    Spacer()
                                    Text(money(p.price)).monospacedDigit().foregroundStyle(Theme.soft)
                                }
                                .frame(minHeight: 36)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.springy)
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
                }
                if let lr = current.leftRight, let tb = current.topBottom {
                    HStack {
                        Label("Centering", systemImage: "square.dashed")
                        Spacer()
                        Text("\(Int((lr * 100).rounded()))/\(100 - Int((lr * 100).rounded())) · \(Int((tb * 100).rounded()))/\(100 - Int((tb * 100).rounded()))")
                            .monospacedDigit()
                            .foregroundStyle(Theme.soft)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
                }
                HStack {
                    Label("Added", systemImage: "calendar")
                    Spacer()
                    Text(current.added, style: .date).foregroundStyle(Theme.soft)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
                if let link = current.link {
                    Button { openURL(link) } label: {
                        Label("See it on TCGplayer", systemImage: "safari")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
                    }
                    .buttonStyle(.springy)
                }
                Button(role: .destructive) { confirmRemove = true } label: {
                    Text("Remove from my real cards")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(AppBackground())
        .preferredColorScheme(.dark)
        .confirmationDialog("Remove \(current.name)?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                real.remove(card.id)
                dismiss()
            }
        }
    }
}

// MARK: - Live camera scanning

struct RealScanView: View {
    @ObservedObject private var real = RealCards.shared
    @ObservedObject private var prices = PriceList.shared
    @StateObject private var engine = LiveEngine()
    @Environment(\.dismiss) private var dismiss
    @State private var addedIDs: [UUID] = []
    @State private var lastName: String?

    private var addedValue: Double {
        addedIDs.compactMap { id in real.cards.first { $0.id == id } }.reduce(0) { $0 + $1.price }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { geo in
                let rect = fit(engine.frameSize, in: geo.size)
                ZStack(alignment: .topLeading) {
                    if let frame = engine.fakeFrame {
                        Image(uiImage: frame).resizable().scaledToFit()
                            .frame(width: geo.size.width, height: geo.size.height)
                    } else {
                        CameraPreview(session: engine.session)
                    }
                    ForEach(engine.tracks) { t in TrackOutline(track: t, rect: rect) }
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Button { close() } label: {
                        Text("Done").font(.system(size: 17, weight: .bold))
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(Capsule().fill(Color.black.opacity(0.6)))
                    }
                    Spacer()
                    Picker("Mode", selection: $engine.mode) {
                        ForEach(LiveEngine.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                Spacer()
                VStack(spacing: 10) {
                    Text(engine.mode == .table
                         ? "Move slowly over your cards. Each one is added once, with a beep."
                         : "Hold still over one card at a time. It beeps as each is added.")
                        .font(.system(size: 13))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.white.opacity(0.85))
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(addedIDs.count) added · \(money(addedValue))")
                                .font(.system(size: 20, weight: .heavy))
                                .monospacedDigit()
                            Text(lastName.map { "Last: \($0)" } ?? (prices.ready ? "Nothing added yet" : "Getting prices…"))
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.soft)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            if let last = addedIDs.popLast() {
                                real.remove(last)
                                lastName = addedIDs.last.flatMap { id in real.cards.first { $0.id == id }?.name }
                            }
                        } label: {
                            Label("Undo", systemImage: "arrow.uturn.backward")
                                .font(.system(size: 15, weight: .bold))
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .background(Capsule().fill(Color.white.opacity(0.15)))
                        }
                        .disabled(addedIDs.isEmpty)
                    }
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 20).fill(Color.black.opacity(0.7)))
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            .foregroundStyle(Color.white)

            if let message = engine.message {
                Text(message)
                    .multilineTextAlignment(.center)
                    .padding(20)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Theme.panel))
                    .padding(30)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if !prices.ready { await prices.refresh() }
            var waited = 0
            while !prices.ready && waited < 60 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                waited += 1
            }
            engine.onAdd = { found in
                if let card = real.add(found) {
                    addedIDs.append(card.id)
                    lastName = card.name
                }
            }
            engine.start(index: prices.index)
        }
        .onDisappear { engine.stop() }
    }

    private func close() {
        engine.stop()
        dismiss()
    }

    private func fit(_ frame: CGSize, in box: CGSize) -> CGRect {
        guard frame.width > 0, frame.height > 0 else { return CGRect(origin: .zero, size: box) }
        let scale = min(box.width / frame.width, box.height / frame.height)
        let w = frame.width * scale, h = frame.height * scale
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }
}
