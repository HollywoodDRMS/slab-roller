import Charts
import SwiftUI

// Your collection's worth over time, like a stock chart. One point a day (today's point updates
// as you play). Days from before this was added are filled in from when each card was pulled.

struct ValuePoint: Codable, Hashable, Identifiable {
    let day: String          // "2026-12-16"
    var cards: Double        // pack pulls you own
    var tycoon: Double       // Tycoon net worth
    var real: Double = 0     // your real cards

    var id: String { day }
    var date: Date { ValueHistory.dayFormat.date(from: day) ?? Date() }
}

@MainActor
final class ValueHistory: ObservableObject {
    static let shared = ValueHistory()
    nonisolated static let key = "value-history-v1"

    @Published private(set) var points: [ValuePoint] = []

    nonisolated(unsafe) static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    init() {
        if let data = UserDefaults.standard.data(forKey: ValueHistory.key),
           let saved = try? JSONDecoder().decode([ValuePoint].self, from: data) {
            points = saved
        }
    }

    /// Notes today's values (called when anything changes)
    func record(store: Store, tycoon: TycoonStore) {
        if UserDefaults.standard.bool(forKey: "demoAlbum") && points.count < 5 { demo(store: store, tycoon: tycoon) }
        let today = ValueHistory.dayFormat.string(from: Date())
        let now = ValuePoint(day: today, cards: store.pullsValue, tycoon: tycoon.netWorth, real: RealCards.shared.total)
        if points.isEmpty { backfill(store: store) }
        if let last = points.last, last.day == today {
            guard last != now else { return }
            points[points.count - 1] = now
        } else {
            points.append(now)
        }
        // keep two years
        if points.count > 730 { points.removeFirst(points.count - 730) }
        if let data = try? JSONEncoder().encode(points) { UserDefaults.standard.set(data, forKey: ValueHistory.key) }
    }

    /// Before the first saved day: what your pack pulls were worth as you pulled them, day by day
    private func backfill(store: Store) {
        let pulls = store.pulls.sorted { $0.date < $1.date }
        guard let first = pulls.first, Date().timeIntervalSince(first.date) > 86400 else { return }
        var day = Calendar.current.startOfDay(for: first.date)
        let today = Calendar.current.startOfDay(for: Date())
        var running = 0.0
        var i = 0
        var filled: [ValuePoint] = []
        while day < today {
            let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? today
            while i < pulls.count, pulls[i].date < end {
                running += pulls[i].price
                i += 1
            }
            filled.append(ValuePoint(day: ValueHistory.dayFormat.string(from: day), cards: running, tycoon: 0))
            day = end
        }
        points = filled
    }

    /// Screenshot step only: a made-up month so the chart has a shape
    private func demo(store: Store, tycoon: TycoonStore) {
        var made: [ValuePoint] = []
        var cards = max(50, store.pullsValue * 0.55), ty = max(200, tycoon.netWorth * 0.7)
        for back in stride(from: 40, through: 1, by: -1) {
            guard let d = Calendar.current.date(byAdding: .day, value: -back, to: Date()) else { continue }
            cards *= 1 + Double((back * 37) % 11 - 4) / 100
            ty *= 1 + Double((back * 53) % 9 - 3) / 100
            made.append(ValuePoint(day: ValueHistory.dayFormat.string(from: d), cards: cards, tycoon: ty))
        }
        points = made
    }
}

enum ValueSeries: String, CaseIterable, Identifiable {
    case cards = "Pack cards", tycoon = "Tycoon", real = "Real cards"
    var id: String { rawValue }

    func value(_ p: ValuePoint) -> Double {
        switch self {
        case .cards: return p.cards
        case .tycoon: return p.tycoon
        case .real: return p.real
        }
    }
}

enum ValueRange: String, CaseIterable, Identifiable {
    case week = "1W", month = "1M", quarter = "3M", all = "All"
    var id: String { rawValue }
    var days: Int? {
        switch self {
        case .week: return 7
        case .month: return 30
        case .quarter: return 90
        case .all: return nil
        }
    }
}

// MARK: - Small card on the Collection tab

struct ValueChartCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @ObservedObject private var history = ValueHistory.shared

    private var recent: [ValuePoint] { Array(history.points.suffix(30)) }

    var body: some View {
        // today's number is always live; the line behind it is the saved days
        let first = recent.first?.cards ?? 0, last = store.pullsValue
        let change = last - first
        let up = change >= 0
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Collection value").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.soft)
                Spacer()
                GlowTag(text: "Live", tint: Theme.value)
            }
            Text(money(last, cents: false))
                .font(.system(size: 42, weight: .heavy)).monospacedDigit()
                .rolling(last)
                .lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(Theme.accentText)
                .shadow(color: Theme.accent.opacity(0.65), radius: 14)
                .padding(.top, 6)
            HStack(spacing: 6) {
                if recent.count > 1 {
                    ChangeText(up: up, text: money(abs(change), cents: false))
                    Text("in 30 days").font(.system(size: 13)).foregroundStyle(Theme.soft)
                } else {
                    Text("Grows a point every day").font(.system(size: 13)).foregroundStyle(Theme.soft)
                }
                Spacer()
                Text("See chart").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accentText)
                Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.accentText)
            }
            .padding(.top, 2)
            if recent.count > 1 {
                Chart(recent) { p in
                    AreaMark(x: .value("Day", p.date), y: .value("Value", p.cards))
                        .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.45), Theme.accent.opacity(0)],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Day", p.date), y: .value("Value", p.cards))
                        .foregroundStyle(Theme.accentText)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 62)
                .shadow(color: Theme.accent.opacity(0.5), radius: 8)
                .padding(.top, 12)
            }
        }
        .foregroundStyle(Color.white)
        .padding(18)
        .glowCard(Theme.accent)
        .onAppear { history.record(store: store, tycoon: tycoon) }
    }
}

// MARK: - The full chart

struct ValueChartView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @ObservedObject private var history = ValueHistory.shared
    @State private var series = ValueSeries.cards
    @State private var range = ValueRange.month
    @State private var touched: ValuePoint?

    private var shown: [ValuePoint] {
        guard let days = range.days else { return history.points }
        return Array(history.points.suffix(days))
    }

    var body: some View {
        let first = shown.first.map(series.value) ?? 0
        let last = shown.last.map(series.value) ?? 0
        let change = last - first
        let up = change >= 0
        let tint = up ? Theme.value : Theme.loss
        let focus = touched.map(series.value) ?? last
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GlowPicker("Show", selection: $series, ValueSeries.allCases.map { ($0, $0.rawValue) })

                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(series.rawValue).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.soft)
                            Spacer()
                            GlowTag(text: range == .all ? "All time" : "Last \(range.days ?? 0) days")
                        }
                        Text(money(focus)).font(.system(size: 38, weight: .heavy)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .foregroundStyle(tint)
                            .shadow(color: tint.opacity(0.5), radius: 14)
                        if let touched {
                            Text(touched.date, style: .date).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.soft)
                        } else if shown.count > 1 {
                            HStack(spacing: 6) {
                                ChangeText(up: up, text: "\(money(abs(change))) (\(first > 0 ? String(format: "%.1f", abs(change) / first * 100) : "0")%)", size: 14)
                                Text("since the start").font(.system(size: 14)).foregroundStyle(Theme.soft)
                            }
                        }
                    }

                if shown.count < 2 {
                    Text("Your chart starts today and grows a point every day you play.")
                        .foregroundStyle(Theme.soft)
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    Chart {
                        ForEach(shown) { p in
                            AreaMark(x: .value("Day", p.date), y: .value("Value", series.value(p)))
                                .foregroundStyle(LinearGradient(colors: [tint.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.monotone)
                            LineMark(x: .value("Day", p.date), y: .value("Value", series.value(p)))
                                .foregroundStyle(tint)
                                .lineStyle(StrokeStyle(lineWidth: 2.5))
                                .interpolationMethod(.monotone)
                        }
                        if let touched {
                            RuleMark(x: .value("Day", touched.date))
                                .foregroundStyle(Color.white.opacity(0.4))
                            PointMark(x: .value("Day", touched.date), y: .value("Value", series.value(touched)))
                                .foregroundStyle(tint)
                                .symbolSize(90)
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartYAxis {
                        AxisMarks(position: .trailing) { v in
                            AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                            AxisValueLabel {
                                if let d = v.as(Double.self) { Text(money(d, cents: false)).font(.system(size: 10)) }
                            }
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                            AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        }
                    }
                    .chartOverlay { proxy in
                        GeometryReader { geo in
                            Rectangle().fill(Color.clear).contentShape(Rectangle())
                                .gesture(DragGesture(minimumDistance: 0)
                                    .onChanged { g in
                                        let x = g.location.x - geo[proxy.plotAreaFrame].origin.x
                                        if let d: Date = proxy.value(atX: x) {
                                            touched = shown.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) }
                                        }
                                    }
                                    .onEnded { _ in touched = nil })
                        }
                    }
                    .frame(height: 260)
                }
                }
                .padding(16)
                .glowCard(tint)

                GlowPicker("Range", selection: $range, ValueRange.allCases.map { ($0, $0.rawValue) })

                if let best = shown.max(by: { series.value($0) < series.value($1) }), let low = shown.min(by: { series.value($0) < series.value($1) }) {
                    HStack(spacing: 10) {
                        stat("Highest", money(series.value(best), cents: false), best.date, Theme.value)
                        stat("Lowest", money(series.value(low), cents: false), low.date, Theme.loss)
                    }
                }
                Text("Drag across the chart to see any day. Card values use today's prices, so a price change moves the whole line.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.soft)
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle("Value over time")
        .onAppear { history.record(store: store, tycoon: tycoon) }
    }

    private func stat(_ title: String, _ value: String, _ date: Date, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.soft)
            Text(value).font(.system(size: 18, weight: .bold)).monospacedDigit()
            Text(date, style: .date).font(.system(size: 11)).foregroundStyle(Theme.soft)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glowCard(tint)
    }
}
