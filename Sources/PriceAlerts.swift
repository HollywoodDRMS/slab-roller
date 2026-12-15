import SwiftUI
import UserNotifications
import BackgroundTasks

/// A wishlist card's price moved
struct PriceAlert: Codable, Identifiable, Hashable {
    let id: UUID
    let cardID: String
    let name: String
    let old: Double
    let new: Double
    let date: Date

    var change: Double { old > 0 ? (new - old) / old : 0 }
    var words: String {
        let pct = Int((abs(change) * 100).rounded())
        return new < old ? "dropped \(pct)% to \(money(new))" : "went up \(pct)% to \(money(new))"
    }
}

/// Wishlist price alerts: when today's prices come in, any wishlist card that moved 10% or more
/// (and at least 50¢) gets an alert, and a phone notification if those are on.
@MainActor
final class PriceAlerts: ObservableObject {
    static let shared = PriceAlerts()

    @Published private(set) var alerts: [PriceAlert] = []
    @Published private(set) var unseen = 0
    /// The price each wishlist card had last time we looked
    private var last: [String: Double] = [:]
    nonisolated static let taskID = "com.slabroller.app.prices"

    init() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "price-alerts"), let saved = try? JSONDecoder().decode([PriceAlert].self, from: data) {
            alerts = saved
        }
        last = (d.dictionary(forKey: "price-alert-last") as? [String: Double]) ?? [:]
        unseen = d.integer(forKey: "price-alert-unseen")
    }

    private func save() {
        let d = UserDefaults.standard
        if let data = try? JSONEncoder().encode(Array(alerts.prefix(40))) { d.set(data, forKey: "price-alerts") }
        d.set(last, forKey: "price-alert-last")
        d.set(unseen, forKey: "price-alert-unseen")
    }

    nonisolated static var notificationsOn: Bool { UserDefaults.standard.object(forKey: "priceAlertsOn") as? Bool ?? true }

    /// Asks once for permission to send notifications (called when the first card goes on the wishlist)
    nonisolated static func askPermission() {
        guard notificationsOn else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// Compares today's prices with last time. `prices` is card id -> price.
    func check(_ prices: [String: Double]) {
        var fresh: [PriceAlert] = []
        for item in Wishlist.shared.items {
            guard let now = prices[item.id], now > 0 else { continue }
            let before = last[item.id] ?? item.price
            let moved = abs(now - before)
            if before > 0, moved / before >= 0.10, moved >= 0.5 {
                fresh.append(PriceAlert(id: UUID(), cardID: item.id, name: item.name, old: before, new: now, date: Date()))
            }
            last[item.id] = now
        }
        guard !fresh.isEmpty else { save(); return }
        alerts.insert(contentsOf: fresh, at: 0)
        unseen += fresh.count
        save()
        notify(fresh)
    }

    func markSeen() {
        unseen = 0
        save()
    }

    func clear() {
        alerts = []
        unseen = 0
        save()
    }

    private func notify(_ list: [PriceAlert]) {
        guard PriceAlerts.notificationsOn else { return }
        let content = UNMutableNotificationContent()
        if list.count == 1, let a = list.first {
            content.title = "Wishlist price alert"
            content.body = "\(a.name) \(a.words)."
        } else {
            content.title = "\(list.count) wishlist cards changed price"
            content.body = list.prefix(3).map { "\($0.name) \($0.words)" }.joined(separator: "\n")
        }
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: Checking in the background (a few times a day, when iPhone allows it)

    nonisolated static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            schedule()
            let work = Task {
                let prices = await PriceAlerts.downloadWishlistPrices()
                await MainActor.run {
                    if !prices.isEmpty { PriceAlerts.shared.check(prices) }
                }
                task.setTaskCompleted(success: !prices.isEmpty)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    nonisolated static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date().addingTimeInterval(4 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Today's prices for just the wishlist cards, straight from GitHub
    nonisolated static func downloadWishlistPrices() async -> [String: Double] {
        let wanted: Set<String> = await MainActor.run { Set(Wishlist.shared.items.map(\.id)) }
        guard !wanted.isEmpty,
              let url = URL(string: "https://raw.githubusercontent.com/HollywoodDRMS/slab-roller/pool/pool.json"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["cards"] as? [[Any]] else { return [:] }
        var out: [String: Double] = [:]
        for row in rows where row.count >= 5 {
            guard let id = row[0] as? String, wanted.contains(id) else { continue }
            out[id] = (row[4] as? NSNumber)?.doubleValue
        }
        return out
    }
}

/// The alerts list (shown above the wishlist in Card search)
struct PriceAlertsSection: View {
    @ObservedObject private var alerts = PriceAlerts.shared
    @AppStorage("priceAlertsOn") private var on = true

    var body: some View {
        Section {
            Toggle(isOn: $on) {
                Label("Price alerts", systemImage: "bell.badge.fill")
            }
            .tint(Theme.value)
            .onChange(of: on) { now in if now { PriceAlerts.askPermission() } }
            if alerts.alerts.isEmpty {
                Text("When a wishlist card's price moves 10% or more, it shows up here\(on ? " and you get a notification" : "").")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.soft)
            }
            ForEach(alerts.alerts.prefix(8)) { a in
                HStack(spacing: 10) {
                    Image(systemName: a.new < a.old ? "arrow.down.right.circle.fill" : "arrow.up.right.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(a.new < a.old ? Theme.value : Color(hex: 0xff6b6b))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        Text("\(money(a.old)) → \(money(a.new)) · \(a.date.formatted(.relative(presentation: .named)))")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.soft)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                    Text("\(a.new < a.old ? "-" : "+")\(Int((abs(a.change) * 100).rounded()))%")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(a.new < a.old ? Theme.value : Color(hex: 0xff6b6b))
                }
            }
            if !alerts.alerts.isEmpty {
                Button("Clear alerts", role: .destructive) { alerts.clear() }
                    .font(.system(size: 14))
            }
        } header: {
            Text("Wishlist price alerts")
        }
        .listRowBackground(Theme.panel)
        .onAppear { alerts.markSeen() }
    }
}
