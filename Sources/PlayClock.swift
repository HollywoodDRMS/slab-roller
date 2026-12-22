import SwiftUI
import Charts

// How long the app has been open, per day. Counts only while the app is on screen.

@MainActor
final class PlayClock: ObservableObject {
    static let shared = PlayClock()

    /// "2026-12-14" -> seconds played that day
    @Published private(set) var days: [String: Double] = [:]
    private var since: Date?
    private let key = "play-clock-v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([String: Double].self, from: data) {
            days = saved
        }
    }

    static func day(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    func start() {
        if since == nil { since = Date() }
    }

    func stop() {
        flush()
        since = nil
    }

    /// Adds the time since the last flush (split at midnight) and saves
    func flush() {
        guard let start = since else { return }
        let now = Date()
        var from = start
        let cal = Calendar.current
        while from < now {
            let nextMidnight = cal.startOfDay(for: from).addingTimeInterval(86400)
            let end = min(now, nextMidnight)
            // ignore anything silly (a frozen clock or a phone left open for days)
            let span = min(end.timeIntervalSince(from), 6 * 3600)
            days[PlayClock.day(from), default: 0] += max(0, span)
            from = end
        }
        since = now
        // keep 90 days
        if days.count > 90 {
            for k in days.keys.sorted().dropLast(90) { days[k] = nil }
        }
        if let data = try? JSONEncoder().encode(days) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// Seconds played on a day, including the time since the app was opened
    func seconds(on date: Date) -> Double {
        var total = days[PlayClock.day(date)] ?? 0
        if let since, PlayClock.day(since) == PlayClock.day(date), PlayClock.day(date) == PlayClock.day() {
            total += Date().timeIntervalSince(since)
        }
        return total
    }

    /// The days of a week (Monday first), using the same weeks as the weekly race
    static func daysOf(week: String) -> [Date] {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let parts = week.split(separator: "-")
        guard parts.count == 2, let year = Int(parts[0]), let w = Int(parts[1].dropFirst()) else { return [] }
        var comps = DateComponents()
        comps.yearForWeekOfYear = year
        comps.weekOfYear = w
        comps.weekday = 2
        comps.hour = 12
        guard let monday = cal.date(from: comps) else { return [] }
        return (0..<7).map { monday.addingTimeInterval(Double($0) * 86400) }
    }

    func seconds(week: String) -> Double {
        PlayClock.daysOf(week: week).reduce(0) { $0 + seconds(on: $1) }
    }

    static func words(_ seconds: Double) -> String {
        let m = Int(seconds / 60)
        if m < 1 { return seconds > 0 ? "under a minute" : "0 min" }
        if m < 60 { return "\(m) min" }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h) hr" : "\(h) hr \(r) min"
    }
}

struct TimePlayedView: View {
    @ObservedObject private var clock = PlayClock.shared
    @State private var tick = Date()
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var lastSeven: [Date] {
        (0..<7).reversed().map { Date().addingTimeInterval(-Double($0) * 86400) }
    }

    var body: some View {
        let today = clock.seconds(on: Date())
        let week = clock.seconds(week: Race.week())
        let seven = lastSeven.map { clock.seconds(on: $0) }
        let playedDays = seven.filter { $0 > 0 }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    TimeTile(title: "Today", value: PlayClock.words(today), tint: Theme.sky)
                    TimeTile(title: "This week", value: PlayClock.words(week), tint: Theme.accent)
                }
                TimeTile(title: "Average on days you played (last 7 days)",
                         value: PlayClock.words(playedDays == 0 ? 0 : seven.reduce(0, +) / Double(playedDays)))
                VStack(alignment: .leading, spacing: 8) {
                    Text("Last 7 days")
                        .font(.system(size: 15, weight: .semibold))
                    Chart {
                        ForEach(Array(zip(lastSeven, seven)), id: \.0) { day, secs in
                            BarMark(x: .value("Day", day, unit: .day), y: .value("Minutes", secs / 60))
                                .foregroundStyle(LinearGradient(colors: [Theme.sky, Theme.accent], startPoint: .top, endPoint: .bottom))
                                .cornerRadius(4)
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day)) { _ in
                            AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                        }
                    }
                    .chartYAxisLabel("minutes")
                    .frame(height: 200)
                }
                .padding(14)
                .glowCard()
                Text("Counts only while Slab Roller is open on screen. It's just for you, and isn't shared with friends.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.soft)
            }
            .padding(16)
            .id(tick)
        }
        .background(AppBackground(Theme.sky, Theme.violet))
        .navigationTitle("Time played")
        .onAppear { clock.flush() }
        .onReceive(timer) { _ in
            clock.flush()
            tick = Date()
        }
    }
}

private struct TimeTile: View {
    let title: String
    let value: String
    var tint: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Theme.soft)
            Text(value)
                .font(.system(size: 24, weight: .bold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glowCard(tint)
    }
}
