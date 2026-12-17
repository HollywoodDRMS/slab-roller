import SwiftUI

// Shared binders: you and a friend (your wife!) pick a set and fill it together. Every card either
// of you pulls from that set fills its spot, shown in your color or theirs. Whoever found a card
// first keeps the spot. Cards you already had count too.

struct SharedBinder: Codable, Identifiable, Hashable {
    let id: UUID
    let set_id: String
    let set_name: String
    let owner_id: UUID
    let partner_id: UUID
    var accepted: Bool

    func other(than me: UUID) -> UUID { owner_id == me ? partner_id : owner_id }
}

struct SharedSlot: Codable, Hashable {
    let binder_id: UUID
    let card_id: String
    let player_id: UUID
    let found_at: String
}

private struct NameRow: Codable { let id: UUID; let username: String }

enum Together {
    static let me = Color(hex: 0x4aa8ff)
    static let them = Color(hex: 0xff6fae)
}

@MainActor
final class SharedBinders: ObservableObject {
    static let shared = SharedBinders()

    @Published private(set) var binders: [SharedBinder] = []
    @Published private(set) var names: [UUID: String] = [:]
    /// binder -> card id -> who found it
    @Published private(set) var slots: [UUID: [String: SharedSlot]] = [:]
    @Published var error = ""
    private var lastContribute: Date?

    func invites(me: UUID?) -> [SharedBinder] { binders.filter { !$0.accepted && $0.partner_id == me } }
    func waiting(me: UUID?) -> [SharedBinder] { binders.filter { !$0.accepted && $0.owner_id == me } }
    func active() -> [SharedBinder] { binders.filter(\.accepted) }

    func name(_ id: UUID) -> String { names[id] ?? "Friend" }

    /// Screenshot step only: a made-up shared binder and an invite
    func demo(online: Online, data: TycoonData, pool: PoolStore) async {
        if online.me == nil { await online.demo(pool: pool) }
        guard let me = online.me, let her = online.friends.first else { return }
        let sets = data.sets.filter { $0.game == "pokemon" && $0.count > 40 }
        guard let info = sets.first(where: { $0.name.contains("151") }) ?? sets.first,
              let set = await data.load(info) else { return }
        let b = SharedBinder(id: UUID(), set_id: info.id, set_name: info.name, owner_id: me.id, partner_id: her.id, accepted: true)
        let other = sets.dropFirst(3).first
        let invite = other.map { SharedBinder(id: UUID(), set_id: $0.id, set_name: $0.name, owner_id: her.id, partner_id: me.id, accepted: false) }
        names[me.id] = me.username
        names[her.id] = her.username
        var map: [String: SharedSlot] = [:]
        for (i, c) in set.cards.enumerated() where i % 3 != 2 {
            map[String(c.id)] = SharedSlot(binder_id: b.id, card_id: String(c.id), player_id: i % 2 == 0 ? me.id : her.id, found_at: "")
        }
        slots[b.id] = map
        binders = [b] + (invite.map { [$0] } ?? [])
    }

    func load(online: Online) async {
        if (UserDefaults.standard.integer(forKey: "demoTogether") > 0) { return }
        guard online.signedIn else { return }
        guard let data = try? await online.request("/rest/v1/shared_binders?select=id,set_id,set_name,owner_id,partner_id,accepted&order=created_at.desc"),
              let list = try? online.decode([SharedBinder].self, data) else { return }
        binders = list
        let ids = Set(list.flatMap { [$0.owner_id, $0.partner_id] }).filter { names[$0] == nil }
        if !ids.isEmpty {
            let joined = ids.map(\.uuidString).joined(separator: ",")
            if let d = try? await online.request("/rest/v1/players?id=in.(\(joined))&select=id,username"),
               let rows = try? online.decode([NameRow].self, d) {
                for r in rows { names[r.id] = r.username }
            }
        }
    }

    func loadSlots(_ binder: SharedBinder, online: Online) async {
        if (UserDefaults.standard.integer(forKey: "demoTogether") > 0) { return }
        guard let data = try? await online.request("/rest/v1/shared_slots?binder_id=eq.\(binder.id.uuidString)&select=binder_id,card_id,player_id,found_at"),
              let list = try? online.decode([SharedSlot].self, data) else { return }
        var map: [String: SharedSlot] = [:]
        for s in list { map[s.card_id] = s }
        slots[binder.id] = map
    }

    func start(set: TycoonSetInfo, with partner: Player, online: Online) async -> Bool {
        guard let me = online.me else { return false }
        let body = try? JSONSerialization.data(withJSONObject: [
            "set_id": set.id, "set_name": set.name, "owner_id": me.id.uuidString, "partner_id": partner.id.uuidString,
        ])
        do {
            _ = try await online.request("/rest/v1/shared_binders", method: "POST", body: body, prefer: "return=minimal")
            names[partner.id] = partner.username
            await load(online: online)
            return true
        } catch {
            self.error = "Couldn't start it: \(error.localizedDescription)"
            return false
        }
    }

    func accept(_ binder: SharedBinder, online: Online, data: TycoonData) async {
        let body = try? JSONSerialization.data(withJSONObject: ["accepted": true])
        _ = try? await online.request("/rest/v1/shared_binders?id=eq.\(binder.id.uuidString)", method: "PATCH", body: body, prefer: "return=minimal")
        await load(online: online)
        await contribute(online: online, data: data, force: true)
    }

    func leave(_ binder: SharedBinder, online: Online) async {
        _ = try? await online.request("/rest/v1/shared_binders?id=eq.\(binder.id.uuidString)", method: "DELETE", prefer: "return=minimal")
        binders.removeAll { $0.id == binder.id }
        slots[binder.id] = nil
    }

    /// Sends your cards from each shared set (with when you found them) to the server
    func contribute(online: Online, data: TycoonData, force: Bool = false) async {
        if (UserDefaults.standard.integer(forKey: "demoTogether") > 0) { return }
        guard online.signedIn, let me = online.me else { return }
        if !force, let lastContribute, Date().timeIntervalSince(lastContribute) < 120 { return }
        lastContribute = Date()
        if binders.isEmpty { await load(online: online) }
        let album = Album.shared
        let stamp = ISO8601DateFormatter()
        for b in active() {
            guard let info = data.sets.first(where: { $0.id == b.set_id }), let set = await data.load(info) else { continue }
            let mine = slots[b.id] ?? [:]
            var cards: [[String: String]] = []
            for c in set.cards {
                let key = String(c.id)
                guard let found = album.cards[key] else { continue }
                if let slot = mine[key], slot.player_id == me.id { continue }
                cards.append(["id": key, "at": stamp.string(from: found.date)])
            }
            if !cards.isEmpty, let body = try? JSONSerialization.data(withJSONObject: ["binder": b.id.uuidString, "cards": cards]) {
                _ = try? await online.request("/rest/v1/rpc/add_shared_cards", method: "POST", body: body)
            }
            await loadSlots(b, online: online)
        }
    }
}

// MARK: - The "Together" section in Set binders

struct TogetherSection: View {
    @EnvironmentObject var online: Online
    @EnvironmentObject var data: TycoonData
    @EnvironmentObject var pool: PoolStore
    @ObservedObject private var shared = SharedBinders.shared
    @State private var starting = false
    @State private var autoOpen: (SharedBinder, TycoonSetInfo)?

    var body: some View {
        if online.me != nil || (UserDefaults.standard.integer(forKey: "demoTogether") > 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill").foregroundStyle(Together.them)
                    Text("Together").font(.system(size: 18, weight: .bold))
                    Spacer()
                    Button { starting = true } label: {
                        Label("New", systemImage: "plus")
                            .font(.system(size: 14, weight: .bold))
                            .padding(.horizontal, 14).frame(minHeight: 36)
                            .background(Capsule().fill(Together.them.opacity(0.18)))
                            .foregroundStyle(Together.them)
                    }
                    .buttonStyle(.springy)
                }
                ForEach(shared.invites(me: online.me?.id)) { b in
                    InviteRow(binder: b)
                }
                ForEach(shared.active()) { b in
                    if let info = data.sets.first(where: { $0.id == b.set_id }) {
                        NavigationLink { SharedBinderPage(binder: b, info: info) } label: {
                            SharedBinderRow(binder: b, info: info)
                        }
                        .buttonStyle(.springy)
                    }
                }
                ForEach(shared.waiting(me: online.me?.id)) { b in
                    HStack {
                        Image(systemName: "hourglass").foregroundStyle(Theme.soft)
                        Text("Waiting for \(shared.name(b.partner_id)) to join \(b.set_name)")
                            .font(.system(size: 13)).foregroundStyle(Theme.soft)
                        Spacer()
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
                }
                if shared.binders.isEmpty {
                    Text("Pick a set and fill it with a friend. Every card either of you pulls counts.")
                        .font(.system(size: 13)).foregroundStyle(Theme.soft)
                }
            }
            .sheet(isPresented: $starting) { StartSharedBinder() }
            // runs again once the list of sets has loaded
            .task(id: data.sets.count) {
                guard !data.sets.isEmpty else { return }
                if (UserDefaults.standard.integer(forKey: "demoTogether") > 0) {
                    await shared.demo(online: online, data: data, pool: pool)
                    if UserDefaults.standard.integer(forKey: "demoTogether") == 2, let b = shared.active().first,
                       let info = data.sets.first(where: { $0.id == b.set_id }) {
                        autoOpen = (b, info)
                    }
                } else {
                    await shared.load(online: online)
                }
            }
            .navigationDestination(isPresented: Binding(get: { autoOpen != nil }, set: { if !$0 { autoOpen = nil } })) {
                if let autoOpen { SharedBinderPage(binder: autoOpen.0, info: autoOpen.1) }
            }
        }
    }
}

private struct InviteRow: View {
    let binder: SharedBinder
    @EnvironmentObject var online: Online
    @EnvironmentObject var data: TycoonData
    @ObservedObject private var shared = SharedBinders.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "envelope.open.fill").foregroundStyle(Together.them)
                Text("\(shared.name(binder.owner_id)) wants to fill \(binder.set_name) with you")
                    .font(.system(size: 14, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button {
                    Task { await shared.accept(binder, online: online, data: data) }
                    Haptics.notify(.success)
                } label: {
                    Text("Join").font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().fill(Together.them))
                        .foregroundStyle(.white)
                }
                Button {
                    Task { await shared.leave(binder, online: online) }
                } label: {
                    Text("No thanks").font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().stroke(Color.white.opacity(0.2)))
                        .foregroundStyle(Theme.soft)
                }
            }
            .buttonStyle(.springy)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Together.them.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Together.them.opacity(0.4), lineWidth: 1))
    }
}

private struct SharedBinderRow: View {
    let binder: SharedBinder
    let info: TycoonSetInfo
    @EnvironmentObject var online: Online
    @ObservedObject private var shared = SharedBinders.shared

    var body: some View {
        let me = online.me?.id
        let spots = shared.slots[binder.id] ?? [:]
        let mine = spots.values.filter { $0.player_id == me }.count
        let theirs = spots.count - mine
        let total = max(info.count, 1)
        HStack(spacing: 12) {
            RemoteImage(urls: info.pack?.imageURLs ?? []) { RoundedRectangle(cornerRadius: 6).fill(Theme.panel) }
                .frame(width: 44, height: 64)
            VStack(alignment: .leading, spacing: 6) {
                Text(binder.set_name).font(.system(size: 15, weight: .bold)).lineLimit(1)
                Text("with \(shared.name(binder.other(than: me ?? binder.owner_id)))")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft)
                SplitBar(mine: mine, theirs: theirs, total: total)
                    .frame(height: 8)
            }
            Text("\(Int((Double(spots.count) / Double(total) * 100).rounded(.down)))%")
                .font(.system(size: 16, weight: .heavy))
                .monospacedDigit()
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.soft)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(LinearGradient(colors: [Together.me.opacity(0.5), Together.them.opacity(0.5)],
                                                                          startPoint: .leading, endPoint: .trailing), lineWidth: 1))
        .task { await shared.loadSlots(binder, online: online) }
    }
}

/// Your part in blue, theirs in pink, the rest empty
struct SplitBar: View {
    let mine: Int
    let theirs: Int
    let total: Int
    @State private var grown = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let t = CGFloat(max(total, 1))
            HStack(spacing: 0) {
                Rectangle().fill(Together.me).frame(width: grown ? w * CGFloat(mine) / t : 0)
                Rectangle().fill(Together.them).frame(width: grown ? w * CGFloat(theirs) / t : 0)
                Spacer(minLength: 0)
            }
            .background(Color.white.opacity(0.08))
            .clipShape(Capsule())
        }
        .onAppear { withAnimation(.easeOut(duration: 0.9).delay(0.1)) { grown = true } }
    }
}

// MARK: - Starting one

private struct StartSharedBinder: View {
    @EnvironmentObject var online: Online
    @EnvironmentObject var data: TycoonData
    @ObservedObject private var shared = SharedBinders.shared
    @Environment(\.dismiss) private var dismiss
    @State private var partner: Player?
    @State private var search = ""
    @State private var busy = false

    private var sets: [TycoonSetInfo] {
        let all = data.sets.filter { $0.count > 0 }
        guard !search.isEmpty else { return Array(all.prefix(60)) }
        return all.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Who with?") {
                    if online.friends.isEmpty {
                        Text("Add a friend in the Friends tab first.").foregroundStyle(Theme.soft)
                    }
                    ForEach(online.friends) { f in
                        Button { partner = f } label: {
                            HStack {
                                Image(systemName: partner?.id == f.id ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(Together.them)
                                Text(f.username).foregroundStyle(.white)
                                Spacer()
                            }
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                        }
                    }
                }
                Section("Which set?") {
                    ForEach(sets) { s in
                        Button {
                            guard let partner, !busy else { return }
                            busy = true
                            Task {
                                if await shared.start(set: s, with: partner, online: online) {
                                    Haptics.notify(.success)
                                    dismiss()
                                }
                                busy = false
                            }
                        } label: {
                            HStack(spacing: 12) {
                                RemoteImage(urls: s.pack?.imageURLs ?? []) { RoundedRectangle(cornerRadius: 4).fill(Theme.panel) }
                                    .frame(width: 30, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.name).foregroundStyle(.white)
                                    Text("\(s.count) cards · \(s.year)").font(.system(size: 12)).foregroundStyle(Theme.soft)
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill").foregroundStyle(partner == nil ? Theme.soft : Together.them)
                            }
                        }
                        .disabled(partner == nil || busy)
                    }
                }
                if !shared.error.isEmpty {
                    Text(shared.error).foregroundStyle(Color(hex: 0xff6b6b))
                }
            }
            .searchable(text: $search, prompt: "Search sets")
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("New shared binder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { if online.friends.count == 1 { partner = online.friends.first } }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - The shared binder page

struct SharedBinderPage: View {
    let binder: SharedBinder
    let info: TycoonSetInfo
    @EnvironmentObject var online: Online
    @EnvironmentObject var data: TycoonData
    @ObservedObject private var shared = SharedBinders.shared
    @State private var set: TycoonSet?
    @State private var filter = 0
    @State private var picked: TycoonCard?
    @State private var confirmLeave = false
    @Environment(\.dismiss) private var dismiss

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        let me = online.me?.id
        let spots = shared.slots[binder.id] ?? [:]
        let all = (set?.cards ?? []).sorted { SharedBinderPage.order($0.number) < SharedBinderPage.order($1.number) }
        let shown: [TycoonCard] = all.filter { c in
            let s = spots[String(c.id)]
            switch filter {
            case 1: return s == nil
            case 2: return s?.player_id == me
            case 3: return s != nil && s?.player_id != me
            default: return true
            }
        }
        let mine = spots.values.filter { $0.player_id == me }.count
        let theirs = spots.count - mine
        let total = max(all.count, info.count, 1)
        let partner = shared.name(binder.other(than: me ?? binder.owner_id))
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(spots.count) / \(total)").font(.system(size: 30, weight: .bold)).monospacedDigit()
                    Text("together · \(Int((Double(spots.count) / Double(total) * 100).rounded(.down)))%").foregroundStyle(Theme.soft)
                    Spacer()
                }
                SplitBar(mine: mine, theirs: theirs, total: total).frame(height: 12)
                HStack(spacing: 10) {
                    tally("You", mine, Together.me)
                    tally(partner, theirs, Together.them)
                }
                Text(mine == theirs ? "Neck and neck!" : mine > theirs ? "You've found \(mine - theirs) more" : "\(partner) has found \(theirs - mine) more")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(mine >= theirs ? Together.me : Together.them)
                Picker("Show", selection: $filter) {
                    Text("All").tag(0)
                    Text("Missing").tag(1)
                    Text("Yours").tag(2)
                    Text("Theirs").tag(3)
                }
                .pickerStyle(.segmented)
                if set == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 30)
                }
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(shown) { c in
                        SharedSlotView(card: c, slot: spots[String(c.id)], me: me, partnerName: partner)
                            .onTapGesture { if spots[String(c.id)] != nil { picked = c } }
                    }
                }
                Button(role: .destructive) { confirmLeave = true } label: {
                    Text("Leave this shared binder").font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(.top, 10)
            }
            .padding(14)
        }
        .background(AppBackground())
        .overlay {
            if spots.count >= total && total > 1 {
                GeometryReader { geo in
                    RevealConfetti(start: Date(), width: geo.size.width, height: geo.size.height)
                }
                .allowsHitTesting(false)
            }
        }
        .navigationTitle(binder.set_name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $picked) { c in
            CardFactsView(cardID: String(c.id), name: c.name, set: info.name, year: Int(info.year) ?? 0,
                          price: c.price, images: c.largeImages)
        }
        .confirmationDialog("Leave \(binder.set_name)? It's removed for both of you.", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) {
                Task {
                    await shared.leave(binder, online: online)
                    dismiss()
                }
            }
        }
        .task {
            set = await data.load(info)
            await shared.contribute(online: online, data: data, force: true)
        }
        .refreshable {
            await shared.contribute(online: online, data: data, force: true)
        }
    }

    /// "12/165" -> 12, so cards sort in set order
    static func order(_ text: String) -> Double {
        let head = text.split(separator: "/").first.map(String.init) ?? text
        let digits = head.filter(\.isNumber)
        return Double(digits) ?? 99_999
    }

    private func tally(_ who: String, _ n: Int, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 12, height: 12)
            Text(who).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 0)
            Text("\(n)").font(.system(size: 18, weight: .heavy)).monospacedDigit()
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.14)))
    }
}

private struct SharedSlotView: View {
    let card: TycoonCard
    let slot: SharedSlot?
    let me: UUID?
    let partnerName: String

    var body: some View {
        let filled = slot != nil
        let color = slot?.player_id == me ? Together.me : Together.them
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35))
                RemoteImage(urls: card.smallImages) { Color.clear }
                    .aspectRatio(63.0 / 88.0, contentMode: .fit)
                    .saturation(filled ? 1 : 0)
                    .opacity(filled ? 1 : 0.22)
                if !filled {
                    Text(card.number.split(separator: "/").first.map(String.init) ?? card.number)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.75))
                }
            }
            .aspectRatio(63.0 / 88.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(filled ? color : Color.white.opacity(0.08), lineWidth: filled ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                if filled {
                    Text(slot?.player_id == me ? "You" : String(partnerName.prefix(1)).uppercased())
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Capsule().fill(color))
                        .padding(4)
                }
            }
            Text(card.name.components(separatedBy: " - ").first ?? card.name)
                .font(.system(size: 10))
                .foregroundStyle(filled ? Color.white : Theme.soft.opacity(0.6))
                .lineLimit(1)
        }
    }
}
