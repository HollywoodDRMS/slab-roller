import SwiftUI

// Events run by the admin: announcements, luck boosts, free pack drops and daily challenges.
// They live on the server; every phone checks them when it polls.

struct EventData: Codable, Hashable {
    var multiplier: Double? = nil   // luck boost
    var tier: String? = nil         // free pack drop: a pack tier id
    var count: Int? = nil           // free pack drop: how many
    var target: String? = nil       // challenge: part of a card name
    var reward: Double? = nil       // challenge: Tycoon cash
}

struct GameEvent: Codable, Identifiable, Hashable {
    let id: UUID
    let kind: String                // announcement, boost, drop, challenge
    let title: String
    let message: String
    let data: EventData
    let starts_at: String
    let ends_at: String

    var starts: Date { ServerDate.parse(starts_at) ?? .distantPast }
    var ends: Date { ServerDate.parse(ends_at) ?? .distantPast }
    var live: Bool { Date() >= starts && Date() < ends }

    var icon: String {
        switch kind {
        case "boost": return "bolt.heart.fill"
        case "drop": return "gift.fill"
        case "challenge": return "target"
        default: return "megaphone.fill"
        }
    }
}

/// Read by pack code anywhere (not tied to the main thread), so it's a plain value
enum Luck {
    static var multiplier: Double = 1
}

@MainActor
final class Events: ObservableObject {
    static let shared = Events()
    @Published private(set) var all: [GameEvent] = []
    /// An announcement waiting to be shown
    @Published var announcement: GameEvent?
    weak var tycoon: TycoonStore?

    var active: [GameEvent] { all.filter { $0.live } }
    var boost: GameEvent? { active.first { $0.kind == "boost" } }
    var drops: [GameEvent] { active.filter { $0.kind == "drop" && !claimed($0) } }
    var challenges: [GameEvent] { active.filter { $0.kind == "challenge" } }

    func load(_ online: Online) async {
        guard online.enabled, online.me != nil,
              let d = try? await online.request("/rest/v1/events?select=*&order=created_at.desc&limit=50"),
              let list = try? online.decode([GameEvent].self, d) else { return }
        all = list
        Luck.multiplier = max(1, boost?.data.multiplier ?? 1)
        if announcement == nil, let a = active.first(where: { $0.kind == "announcement" && !seen($0) }) {
            announcement = a
        }
    }

    // Each phone keeps its own "seen" and "claimed" marks
    func seen(_ e: GameEvent) -> Bool { UserDefaults.standard.bool(forKey: "event-seen-\(e.id.uuidString)") }
    func markSeen(_ e: GameEvent) { UserDefaults.standard.set(true, forKey: "event-seen-\(e.id.uuidString)") }
    func claimed(_ e: GameEvent) -> Bool { UserDefaults.standard.bool(forKey: "event-claimed-\(e.id.uuidString)") }
    func markClaimed(_ e: GameEvent) {
        UserDefaults.standard.set(true, forKey: "event-claimed-\(e.id.uuidString)")
        objectWillChange.send()
    }

    /// Call with every card you pull: finishing a challenge pays out once
    func pulled(_ name: String) {
        for c in challenges where !claimed(c) {
            guard let target = c.data.target, !target.isEmpty, name.localizedCaseInsensitiveContains(target) else { continue }
            markClaimed(c)
            let reward = c.data.reward ?? 0
            tycoon?.balance += reward
            AchievementCenter.current?.announce(title: "Challenge complete!",
                                                detail: "\(c.title) · +\(money(reward, cents: false)) Tycoon cash", icon: "target")
        }
    }

    /// The free copy of a pack tier for a drop
    func dropTier(_ e: GameEvent) -> PackTier? {
        guard var t = Packs.tiers.first(where: { $0.id == e.data.tier }) else { return nil }
        t.free = true
        return t
    }

    // Admin

    func create(_ online: Online, kind: String, title: String, message: String, data: EventData, hours: Double) async throws {
        struct New: Codable { let kind: String; let title: String; let message: String; let data: EventData; let ends_at: String }
        let row = New(kind: kind, title: title, message: message, data: data,
                      ends_at: ServerDate.string(Date().addingTimeInterval(hours * 3600)))
        _ = try await online.request("/rest/v1/events", method: "POST", body: try JSONEncoder().encode(row), prefer: "return=minimal")
        await load(online)
    }

    func end(_ online: Online, _ e: GameEvent) async {
        let body = try? JSONSerialization.data(withJSONObject: ["ends_at": ServerDate.string(Date())])
        _ = try? await online.request("/rest/v1/events?id=eq.\(e.id.uuidString)", method: "PATCH", body: body, prefer: "return=minimal")
        await load(online)
    }
}

/// The strip of live events on the Packs page
struct EventStrip: View {
    @ObservedObject private var events = Events.shared
    let onClaim: (PackTier, Int) -> Void

    var body: some View {
        if !events.active.filter({ $0.kind != "announcement" }).isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if let b = events.boost {
                        chip(b.icon, "\(b.title.isEmpty ? "Luck boost" : b.title) ×\(String(format: "%.1f", b.data.multiplier ?? 1))",
                             Color(hex: 0xff5fa8), ends: b.ends)
                    }
                    ForEach(events.drops) { d in
                        Button {
                            if let t = events.dropTier(d) {
                                events.markClaimed(d)
                                onClaim(t, max(1, d.data.count ?? 1))
                            }
                        } label: {
                            chip(d.icon, "Claim \(d.data.count ?? 1) free \(Packs.tiers.first { $0.id == d.data.tier }?.name ?? "pack")",
                                 Theme.green, ends: d.ends)
                        }
                        .buttonStyle(.springy)
                    }
                    ForEach(events.challenges) { c in
                        chip(events.claimed(c) ? "checkmark.seal.fill" : c.icon,
                             events.claimed(c) ? "Done: \(c.title)" : "\(c.title) · +\(money(c.data.reward ?? 0, cents: false))",
                             Color(hex: 0xe0a020), ends: c.ends)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func chip(_ icon: String, _ text: String, _ color: Color, ends: Date) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(text).lineLimit(1)
            Text(ends, style: .relative).opacity(0.75).monospacedDigit()
        }
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Capsule().fill(color.opacity(0.85)))
    }
}

/// A full-screen note for an announcement
struct AnnouncementView: View {
    let event: GameEvent
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "megaphone.fill").font(.system(size: 46)).foregroundStyle(Theme.gold)
            Text(event.title.isEmpty ? "Announcement" : event.title).font(.system(size: 24, weight: .heavy)).multilineTextAlignment(.center)
            Text(event.message).font(.system(size: 16)).multilineTextAlignment(.center).foregroundStyle(Theme.soft)
            Button { dismiss() } label: {
                Text("Got it").font(.system(size: 17, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Theme.green, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(.white)
            }
        }
        .padding(28)
        .presentationDetents([.medium])
        .onAppear { Events.shared.markSeen(event) }
    }
}
