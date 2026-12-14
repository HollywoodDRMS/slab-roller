import SwiftUI
import Charts

// Price history charts. The daily GitHub job keeps a history of every card worth $1+
// (back about six months), split into 64 small files by product id.

struct PricePoint: Identifiable {
    let id: Int
    let date: Date
    let price: Double
}

@MainActor
final class PriceHistory: ObservableObject {
    static let shared = PriceHistory()
    private var shards: [Int: (days: [String], p: [String: [Int?]])] = [:]
    private let base = "https://raw.githubusercontent.com/HollywoodDRMS/slab-roller/pool/history/"

    private struct Shard: Decodable {
        let days: [String]
        let p: [String: [Int?]]
    }

    /// The price history of one TCGplayer product, oldest first
    func points(for productID: Int) async -> [PricePoint] {
        let n: Int = productID % 64
        if shards[n] == nil, let url = URL(string: base + "\(n).json") {
            if let result = try? await URLSession.shared.data(from: url),
               (result.1 as? HTTPURLResponse)?.statusCode == 200,
               let shard = try? JSONDecoder().decode(Shard.self, from: result.0) {
                shards[n] = (shard.days, shard.p)
            }
        }
        guard let shard = shards[n], let series = shard.p[String(productID)] else { return [] }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        var list: [PricePoint] = []
        for (i, cents) in series.enumerated() where i < shard.days.count {
            guard let cents, let date = f.date(from: shard.days[i]) else { continue }
            list.append(PricePoint(id: i, date: date, price: Double(cents) / 100))
        }
        return list
    }

    /// "tcg-12345" -> 12345
    static func productID(from id: String) -> Int? {
        id.hasPrefix("tcg-") ? Int(id.dropFirst(4)) : nil
    }
}

/// A small price chart with 1M / 3M / 6M choices
struct PriceChart: View {
    let productID: Int?
    @State private var points: [PricePoint] = []
    @State private var loaded = false
    @State private var range = 180

    private var shown: [PricePoint] {
        guard let last = points.last?.date else { return [] }
        let start: Date = last.addingTimeInterval(-Double(range) * 86400)
        return points.filter { $0.date >= start }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Price history").font(.system(size: 13, weight: .bold))
                if let first = shown.first, let last = shown.last, first.price > 0 {
                    let change: Double = (last.price - first.price) / first.price * 100
                    Text((change >= 0 ? "▲ " : "▼ ") + String(format: "%.0f%%", abs(change)))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(change >= 0 ? Color(hex: 0x2fd27a) : Color(hex: 0xff6b6b))
                }
                Spacer()
                Picker("Range", selection: $range) {
                    Text("1M").tag(30)
                    Text("3M").tag(90)
                    Text("6M").tag(180)
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
            }
            if shown.count >= 2 {
                Chart(shown) { p in
                    AreaMark(x: .value("Day", p.date), y: .value("Price", p.price))
                        .foregroundStyle(LinearGradient(colors: [Color(hex: 0x2fd27a).opacity(0.35), Color.clear],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Day", p.date), y: .value("Price", p.price))
                        .foregroundStyle(Color(hex: 0x2fd27a))
                        .interpolationMethod(.monotone)
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { value in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel {
                            if let v = value.as(Double.self) { Text(money(v, cents: v < 10)).font(.system(size: 10)) }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: false)
                    }
                }
                .frame(height: 120)
            } else {
                Text(productID == nil ? "No price history for this card."
                     : (loaded ? "Price history starts building from today. Check back in a few days."
                               : "Loading…"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.soft)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.05)))
        .task {
            if let productID { points = await PriceHistory.shared.points(for: productID) }
            loaded = true
        }
    }
}
