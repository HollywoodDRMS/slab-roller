import Foundation

// Card of the day: one famous or expensive card each day, the same one in the app and the Home Screen widget.
// The list (daily.json) is made every day on GitHub by tools/make_daily.py.

struct DailyCard: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let set: String
    let year: Int
    let price: Double
    let image: String
    var grade: Int?
    var story: String?
    var artist: String?
    var sold: String?
    var venue: String?
    var pokemon: String?
    var entry: String?

    /// A picture on the internet (nil for the ones cut from photos, which are inside the app)
    var webImage: URL? { image.hasPrefix("https://") ? URL(string: image.replacingOccurrences(of: "_200w", with: "_in_1000x1000")) : nil }
    var smallWebImage: URL? { image.hasPrefix("https://") ? URL(string: image) : nil }
    /// "bundle:photo-illustrator" -> "photo-illustrator"
    var bundledName: String? { image.hasPrefix("bundle:") ? String(image.dropFirst(7)) : nil }
}

struct DailyList: Codable {
    let updated: String
    let famous: [DailyCard]
    let chase: [DailyCard]
}

enum CardOfDay {
    static let remote = URL(string: "https://raw.githubusercontent.com/HollywoodDRMS/slab-roller/pool/daily.json")

    /// Days since 1 Jan 2026 in New York time, so everyone's day changes together
    static func dayNumber(_ date: Date = Date()) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let start = cal.date(from: DateComponents(year: 2026, month: 1, day: 1)) ?? Date(timeIntervalSince1970: 0)
        return cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: date)).day ?? 0
    }

    /// Even days: a famous card with a story. Odd days: an expensive card from the shop list.
    static func pick(_ list: DailyList, date: Date = Date()) -> DailyCard? {
        let day = dayNumber(date)
        let group = (day % 2 == 0 && !list.famous.isEmpty) || list.chase.isEmpty ? list.famous : list.chase
        guard !group.isEmpty else { return nil }
        // walk through the list in a mixed-up order that repeats only after every card was shown
        let n = group.count
        let step = coprimeStep(n)
        return group[((day / 2) * step) % n]
    }

    private static func coprimeStep(_ n: Int) -> Int {
        func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
        var s = 7919 % max(n, 1)
        if s == 0 { s = 1 }
        while gcd(s, n) != 1 { s += 1 }
        return s
    }

    static func decode(_ data: Data) -> DailyList? { try? JSONDecoder().decode(DailyList.self, from: data) }

    /// The list inside the app (or widget)
    static func bundled() -> DailyList? {
        guard let url = Bundle.main.url(forResource: "daily", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }

    /// Today's list from GitHub, or the one inside the app
    static func load() async -> DailyList? {
        if let remote {
            var request = URLRequest(url: remote)
            request.timeoutInterval = 15
            if let (data, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200, let list = decode(data) {
                return list
            }
        }
        return bundled()
    }
}

/// A pull saved on the server so the Home Screen widget can show it (yours or a friend's)
struct PullStamp: Codable, Hashable {
    let name: String
    let set: String
    let price: Double
    var grade: Int?
    /// A picture on the internet
    let image: String
    let date: String
}

/// What the widget reads about a player from the server (player rows are public)
struct WidgetPlayer: Codable {
    let username: String
    var latest_pull: PullStamp?
    var best_pull: PullStamp?
}
