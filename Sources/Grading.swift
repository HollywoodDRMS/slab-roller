import SwiftUI

// Grading for Tycoon mode, like Pullrates: send a card off, watch it move through the
// grader, then turn the slab over to see the grade. Newer cards usually come back 9 or 10;
// old cards can land anywhere. Slab values are estimates worked out from the raw price.

// MARK: - Grades, odds and values

/// The word printed on a slab label for each grade
func gradeName(_ grade: Int) -> String {
    switch grade {
    case 10: return "GEM MT"
    case 9: return "MINT"
    case 8: return "NM-MT"
    case 7: return "NM"
    case 6: return "EX-MT"
    case 5: return "EX"
    case 4: return "VG-EX"
    case 3: return "VG"
    case 2: return "GOOD"
    case 1: return "POOR"
    default: return ""
    }
}

enum GradeOdds {
    /// Chance of each grade (10, 9, 8, 7, 6, 5) for a card from a set released in that year
    static func table(year: Int) -> [(grade: Int, chance: Double)] {
        let tens: Double
        let nines: Double
        let eights: Double
        if year >= 2020 {
            tens = 0.45; nines = 0.42; eights = 0.09
        } else if year >= 2011 {
            tens = 0.25; nines = 0.45; eights = 0.18
        } else if year >= 2003 {
            tens = 0.10; nines = 0.35; eights = 0.28
        } else {
            tens = 0.04; nines = 0.22; eights = 0.30
        }
        let rest: Double = max(0, 1 - tens - nines - eights)
        return [(10, tens), (9, nines), (8, eights), (7, rest * 0.6), (6, rest * 0.25), (5, rest * 0.15)]
    }

    static func era(year: Int) -> String {
        if year >= 2020 { return "Modern era" }
        if year >= 2011 { return "2010s era" }
        if year >= 2003 { return "2000s era" }
        return "Vintage era"
    }

    static func roll(year: Int) -> Int {
        var r: Double = Double.random(in: 0..<1)
        for row in table(year: year) {
            if r < row.chance { return row.grade }
            r -= row.chance
        }
        return 5
    }
}

enum SlabPricer {
    /// Estimated slab value: cheap cards gain the most from a 10, old 10s are rare and worth more
    static func value(raw: Double, grade: Int, year: Int) -> Double {
        let r: Double = max(raw, 0.25)
        let root: Double = sqrt(r + 4)
        var price: Double
        switch grade {
        case 10:
            var lift: Double = 1.5 + 30 / root
            if year < 2003 { lift *= 2.4 } else if year < 2011 { lift *= 1.6 }
            price = max(r * lift, r + 22)
        case 9:
            var lift: Double = 1.05 + 4 / root
            if year < 2003 { lift *= 1.5 }
            price = max(r * lift, r + 6)
        case 8: price = max(r * (0.85 + 2 / root), r * 0.9 + 3)
        case 7: price = r * 0.75 + 2
        case 6: price = r * 0.6 + 1
        default: price = r * 0.5 + 1
        }
        return (price * 100).rounded() / 100
    }
}

// MARK: - Grading services

enum GradeService: String, Codable, CaseIterable, Identifiable {
    case direct, bulk
    var id: Self { self }

    var fee: Double { self == .direct ? 24.99 : 18.99 }
    var title: String { self == .direct ? "Direct" : "Bulk box" }
    /// Seconds at the grader when the backlog is light
    var baseTime: Double { self == .direct ? 60 : 150 }
    static let boxSize = 10
}

struct GradingJob: Codable, Identifiable, Hashable {
    let id: UUID
    let card: OwnedCard
    let service: GradeService
    /// When it reached the grader; nil while it waits in the bulk box
    var sentAt: Date?
    var duration: Double
    let grade: Int
    let value: Double

    static let stages: [String] = ["Received", "Research & ID", "Grading", "Assembly", "Quality check", "Shipping back"]

    func progress(_ now: Date) -> Double {
        guard let sentAt else { return 0 }
        return min(max(now.timeIntervalSince(sentAt) / max(duration, 1), 0), 1)
    }

    func ready(_ now: Date) -> Bool { sentAt != nil && progress(now) >= 1 }

    func stage(_ now: Date) -> String {
        guard sentAt != nil else { return "In the bulk box" }
        if ready(now) { return "Back from grading" }
        let i: Int = min(Int(progress(now) * Double(GradingJob.stages.count)), GradingJob.stages.count - 1)
        return GradingJob.stages[i]
    }

    func secondsLeft(_ now: Date) -> Int {
        guard let sentAt else { return 0 }
        return max(0, Int((duration - now.timeIntervalSince(sentAt)).rounded(.up)))
    }
}

enum Backlog: String {
    case light = "Light", moderate = "Moderate", heavy = "Heavy"

    var slowdown: Double {
        switch self {
        case .light: return 1
        case .moderate: return 1.6
        case .heavy: return 2.4
        }
    }

    var color: Color {
        switch self {
        case .light: return Color(hex: 0x2fd27a)
        case .moderate: return Color(hex: 0xf5c542)
        case .heavy: return Color(hex: 0xff6b5b)
        }
    }
}

// MARK: - The tycoon's grading actions

extension TycoonStore {
    /// Used only by the screenshot step: grading takes seconds, not minutes
    static var quickGrading: Bool { UserDefaults.standard.integer(forKey: "autoGrade") > 0 }

    func year(of card: OwnedCard, data: TycoonData) -> Int {
        let date: String = card.setDate ?? data.sets.first { $0.id == card.setID }?.date ?? ""
        return Int(date.prefix(4)) ?? 2020
    }

    func atGrader(_ now: Date = Date()) -> Int {
        grading.filter { $0.sentAt != nil && !$0.ready(now) }.count
    }

    var backlog: Backlog {
        let n: Int = atGrader()
        if n < 4 { return .light }
        if n < 10 { return .moderate }
        return .heavy
    }

    var inBox: Int { grading.filter { $0.sentAt == nil }.count }

    func readyCount(_ now: Date = Date()) -> Int { grading.filter { $0.ready(now) }.count }

    /// How long a card sent now would take
    func turnaround(_ service: GradeService) -> Double {
        if TycoonStore.quickGrading { return 6 }
        return service.baseTime * backlog.slowdown
    }

    func canGrade(_ service: GradeService) -> Bool { balance >= service.fee - 0.0001 }

    /// Pays the fee, takes the card out of your binder, and sends it off.
    /// The grade is decided now, so it can't be rerolled by closing the app.
    @discardableResult
    func sendForGrading(_ card: OwnedCard, service: GradeService, year: Int) -> Bool {
        guard canGrade(service), card.grade == nil, let i = cards.firstIndex(of: card) else { return false }
        let grade: Int = GradeOdds.roll(year: year)
        let value: Double = SlabPricer.value(raw: card.price, grade: grade, year: year)
        let job = GradingJob(id: UUID(), card: card, service: service,
                             sentAt: service == .direct ? Date() : nil,
                             duration: turnaround(service), grade: grade, value: value)
        cards.remove(at: i)
        balance -= service.fee
        spent += service.fee
        grading.append(job)
        GradeAlerts.ask()
        if service == .direct { GradeAlerts.schedule(job) }
        if service == .bulk && inBox >= GradeService.boxSize { shipBox() }
        return true
    }

    /// Sends everything waiting in the bulk box
    func shipBox() {
        let now = Date()
        let time: Double = turnaround(.bulk)
        for i in grading.indices where grading[i].sentAt == nil {
            grading[i].sentAt = now
            grading[i].duration = time
            GradeAlerts.schedule(grading[i])
        }
    }

    /// Takes a finished slab out of grading and puts it in your binder
    func collect(_ job: GradingJob) -> OwnedCard {
        var slab: OwnedCard = job.card
        slab.rawPrice = job.card.price
        slab.price = job.value
        slab.grade = job.grade
        slab.cert = String(10_000_000 + Int.random(in: 0..<89_999_999))
        grading.removeAll { $0.id == job.id }
        cards.insert(slab, at: 0)
        GradeAlerts.cancel(job)
        var next = stats
        next.graded += 1
        if job.grade == 10 { next.tens += 1 }
        next.bestPull = max(next.bestPull, slab.price)
        stats = next
        return slab
    }

    var slabs: [OwnedCard] { cards.filter { $0.grade != nil } }

    /// Sells every slab graded 8 or lower; returns how many
    func sellLowSlabs() -> Int {
        let low: [OwnedCard] = cards.filter { ($0.grade ?? 99) <= 8 }
        let gone = Set(low.map { $0.id })
        let gain: Double = sellValue(low.reduce(0) { $0 + $1.price })
        cards.removeAll { gone.contains($0.id) }
        balance += gain
        earned += gain
        return low.count
    }
}

// MARK: - The "Grading" panel on the Tycoon screen

struct GradingPanel: View {
    @EnvironmentObject var tycoon: TycoonStore
    @Binding var revealing: GradingJob?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now: Date = context.date
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Capsule().fill(Color(hex: 0x2fd27a)).frame(width: 4, height: 20)
                    Text("Grading").font(.system(size: 20, weight: .bold))
                    Spacer()
                }
                HStack(spacing: 6) {
                    Circle().fill(tycoon.backlog.color).frame(width: 7, height: 7)
                    Text("BACKLOG: \(tycoon.backlog.rawValue.uppercased()) · \(tycoon.atGrader(now)) AT GRADER")
                        .font(.system(size: 11, weight: .bold)).tracking(0.6)
                        .foregroundStyle(Color.white.opacity(0.75))
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.07)))
                if tycoon.grading.isEmpty {
                    Text("Open your binder, tap a card and choose Grade. Newer cards usually come back a 9 or 10. Vintage can land anywhere.")
                        .font(.system(size: 13)).foregroundStyle(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(tycoon.grading) { job in
                    GradingRow(job: job, now: now)
                        .onTapGesture {
                            if job.ready(now) { revealing = job }
                        }
                }
                if tycoon.inBox > 0 {
                    HStack {
                        Image(systemName: "shippingbox.fill").foregroundStyle(Theme.gold)
                        Text("Bulk box \(tycoon.inBox)/\(GradeService.boxSize) · ships when full")
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button("Ship now") { tycoon.shipBox() }
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                    }
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x141c19)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: 0x24332d)))
        }
        .foregroundStyle(Color.white)
    }
}

private struct GradingRow: View {
    let job: GradingJob
    let now: Date

    var body: some View {
        let ready: Bool = job.ready(now)
        HStack(spacing: 12) {
            RemoteImage(urls: job.card.smallImages)
                .frame(width: 40, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(job.card.name).font(.system(size: 15, weight: .bold)).lineLimit(1)
                    Spacer()
                    if !ready && job.sentAt != nil {
                        Text("\(job.secondsLeft(now))s").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(Theme.soft)
                    }
                }
                Text(ready ? "Back! Tap to turn the slab over" : job.stage(now))
                    .font(.system(size: 12, weight: ready ? .bold : .regular))
                    .foregroundStyle(ready ? Theme.gold : Theme.soft)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule().fill(ready ? Theme.gold : Color(hex: 0x2fd27a))
                            .frame(width: geo.size.width * CGFloat(job.progress(now)))
                    }
                }
                .frame(height: 5)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(ready ? 0.08 : 0.04)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(ready ? Theme.gold.opacity(0.7) : Color.clear, lineWidth: 1.2))
        .shadow(color: ready ? Theme.gold.opacity(0.35) : Color.clear, radius: 10)
    }
}

// MARK: - The grading sheet: odds, values, send it off

struct GradeSheet: View {
    let card: OwnedCard
    var onSent: () -> Void = {}
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var data: TycoonData
    @Environment(\.dismiss) private var dismiss
    @State private var service: GradeService = .direct

    private var year: Int { tycoon.year(of: card, data: data) }
    private var odds: [(grade: Int, chance: Double)] { GradeOdds.table(year: year) }
    private func slab(_ g: Int) -> Double { SlabPricer.value(raw: card.price, grade: g, year: year) }
    private var expected: Double {
        odds.reduce(0) { $0 + $1.chance * slab($1.grade) } - card.price - service.fee
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                summary
                oddsBar
                servicePicker
                valueTable
                HStack(spacing: 6) {
                    Circle().fill(tycoon.backlog.color).frame(width: 8, height: 8)
                    Text("Backlog: \(tycoon.backlog.rawValue) · back in about \(TycoonStore.minutesText(tycoon.turnaround(service)))")
                        .font(.system(size: 13, weight: .medium))
                }
                Button { send() } label: {
                    Text(service == .bulk ? "Add to bulk box · \(money(service.fee))" : "Send for grading · \(money(service.fee))")
                        .font(.system(size: 18, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(Color.white)
                        .background(Capsule().fill(LinearGradient(colors: [Color(hex: 0x2fd27a), Color(hex: 0x17804a)],
                                                                  startPoint: .top, endPoint: .bottom)))
                }
                .disabled(!tycoon.canGrade(service))
                .opacity(tycoon.canGrade(service) ? 1 : 0.5)
                Text("Slab values are estimates based on the raw card's price.")
                    .font(.system(size: 11)).foregroundStyle(Theme.soft)
            }
            .padding(20)
        }
        .background(Color(hex: 0x0f1513).ignoresSafeArea())
        .foregroundStyle(Color.white)
        .task {
            if TycoonStore.quickGrading {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                send()
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text("GRADING").font(.system(size: 11, weight: .bold)).tracking(1).foregroundStyle(Color(hex: 0x2fd27a))
                Text(card.name).font(.system(size: 26, weight: .heavy)).lineLimit(2)
                Text("\(card.setName.uppercased())\(card.number.isEmpty ? "" : " · #" + card.number)")
                    .font(.system(size: 12, weight: .semibold)).tracking(0.5).foregroundStyle(Theme.soft)
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                    .frame(width: 34, height: 34).background(Circle().fill(Color.white.opacity(0.08)))
            }
        }
    }

    private var summary: some View {
        HStack(alignment: .top, spacing: 16) {
            SlabCase(facts: card.slabFacts)
                .frame(width: 110)
            VStack(alignment: .leading, spacing: 6) {
                Text("GRADE 10 VALUE").font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(Theme.soft)
                Text(money(slab(10))).font(.system(size: 30, weight: .heavy)).foregroundStyle(Theme.gold)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("CHANCE OF A 10").font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(Theme.soft)
                    .padding(.top, 4)
                Text("\(Int((odds[0].chance * 100).rounded()))%").font(.system(size: 30, weight: .heavy))
                Text(GradeOdds.era(year: year).uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.6)
                    .foregroundStyle(Theme.soft)
            }
        }
    }

    private var oddsBar: some View {
        let colors: [Color] = [Theme.gold, Color(hex: 0x2fd27a), Color(hex: 0x3d9bff), Color(hex: 0x8a8f99)]
        let parts: [Double] = [odds[0].chance, odds[1].chance, odds[2].chance,
                               odds.dropFirst(3).reduce(0) { $0 + $1.chance }]
        let labels: [String] = ["10", "9", "8", "≤7"]
        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(0..<4, id: \.self) { i in
                        Rectangle().fill(colors[i])
                            .frame(width: max(2, (geo.size.width - 6) * CGFloat(parts[i])))
                    }
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
            HStack(spacing: 12) {
                ForEach(0..<4, id: \.self) { i in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2).fill(colors[i]).frame(width: 9, height: 9)
                        Text("\(labels[i]) \(Int((parts[i] * 100).rounded()))%").font(.system(size: 12, weight: .semibold))
                    }
                }
            }
        }
    }

    private var servicePicker: some View {
        HStack(spacing: 8) {
            ForEach(GradeService.allCases) { s in
                Button { service = s } label: {
                    VStack(spacing: 2) {
                        Text(s.title.uppercased()).font(.system(size: 13, weight: .heavy)).tracking(0.6)
                        Text(s == .bulk ? "\(money(s.fee)) · \(tycoon.inBox)/\(GradeService.boxSize)" : money(s.fee))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(service == s ? Color.black.opacity(0.7) : Theme.soft)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(service == s ? Color.black : Color.white)
                    .background(RoundedRectangle(cornerRadius: 12).fill(service == s ? Color(hex: 0x5ee39b) : Color.white.opacity(0.05)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 15).fill(Color.white.opacity(0.04)))
    }

    private var valueTable: some View {
        VStack(spacing: 0) {
            HStack {
                Text("GRADE").frame(maxWidth: .infinity, alignment: .leading)
                Text("SLAB VALUE").frame(maxWidth: .infinity, alignment: .leading)
                Text("VS SELLING RAW").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .bold)).tracking(0.5).foregroundStyle(Theme.soft)
            .padding(.vertical, 10)
            ForEach([10, 9, 8, 7], id: \.self) { g in
                let gain: Double = slab(g) - card.price - service.fee
                Divider().overlay(Color.white.opacity(0.06))
                HStack {
                    Text("Grade \(g)").frame(maxWidth: .infinity, alignment: .leading)
                    Text(money(slab(g))).frame(maxWidth: .infinity, alignment: .leading)
                    Text((gain >= 0 ? "+" : "−") + money(abs(gain)))
                        .foregroundStyle(gain >= 0 ? Color(hex: 0x2fd27a) : Color(hex: 0xff6b6b))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                .padding(.vertical, 10)
            }
            Divider().overlay(Color.white.opacity(0.06))
            HStack {
                Text("Raw \(money(card.price)) · fee \(money(service.fee))").foregroundStyle(Theme.soft)
                Spacer()
                Text("Expected " + (expected >= 0 ? "+" : "−") + money(abs(expected)))
                    .foregroundStyle(expected >= 0 ? Color(hex: 0x2fd27a) : Color(hex: 0xff6b6b))
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.vertical, 10)
        }
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.04)))
    }

    private func send() {
        if tycoon.sendForGrading(card, service: service, year: year) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onSent()
            dismiss()
        }
    }
}

extension TycoonStore {
    static func minutesText(_ seconds: Double) -> String {
        if seconds < 60 { return "\(Int(seconds.rounded()))s" }
        let m: Int = Int((seconds / 60).rounded())
        return "\(m) min"
    }
}

// MARK: - Turning the slab over

/// 0 (grey) ... 5 (gold) for the reveal effects
func gradeLevel(_ grade: Int) -> Int {
    switch grade {
    case 10: return 5
    case 9: return 3
    case 8: return 2
    case 7: return 1
    default: return 0
    }
}

struct GradeReveal: View {
    let job: GradingJob
    @EnvironmentObject var tycoon: TycoonStore
    @Environment(\.dismiss) private var dismiss
    @State private var slab: OwnedCard?
    @State private var flips = 0
    @State private var revealedAt: Date?
    @State private var sold = false
    @State private var opened = Date()

    private var width: CGFloat { min(UIScreen.main.bounds.width * 0.62, 270) }
    private var level: Int { gradeLevel(job.grade) }
    private var color: Color { Rarity.color(level) }

    var body: some View {
        ZStack {
            ViewerBackdrop(tint: revealedAt == nil ? Color.white : color)
            if let revealedAt {
                RevealBack(start: revealedAt, color: color, rarity: level, width: width)
                    .frame(width: 1, height: 1)
                    .offset(y: -60)
            }
            VStack(spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .bold))
                            .frame(width: 38, height: 38).background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    Spacer()
                    Text("FROM GRADING")
                        .font(.system(size: 12, weight: .bold)).tracking(0.8)
                        .foregroundStyle(Color(hex: 0x2fd27a))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                    Spacer()
                    Color.clear.frame(width: 38, height: 38)
                }
                .padding(.horizontal, 16).padding(.top, 8)
                Spacer(minLength: 10)
                ZStack {
                    if let slab {
                        TiltView(width: width, aspect: SlabCase.aspect, thickness: width * 0.04, corner: width * 0.045,
                                 edge: Color(hex: 0xaeb6bf), holo: 0, glass: true,
                                 entrance: opened, startFlipped: true, flipSignal: flips,
                                 onFace: { front in if front { reveal() } }) {
                            SlabCase(facts: slab.slabFacts).frame(width: width, height: width / SlabCase.aspect)
                        } back: {
                            PlainSlabBack(cert: slab.cert ?? "").frame(width: width, height: width / SlabCase.aspect)
                        }
                    }
                }
                // the effects hang over the slab without pushing the text off the screen
                .frame(width: width, height: width / SlabCase.aspect)
                .overlay {
                    if let revealedAt {
                        ZStack {
                            RevealFront(start: revealedAt, color: color, rarity: level, width: width,
                                        height: width / SlabCase.aspect)
                            if job.grade == 10 {
                                RevealConfetti(start: revealedAt, width: width, height: width / SlabCase.aspect)
                            }
                        }
                        .frame(width: width, height: width / SlabCase.aspect)
                        .allowsHitTesting(false)
                    }
                }
                Spacer(minLength: 36)
                if let revealedAt {
                    resultText(start: revealedAt)
                } else {
                    Text("TAP THE SLAB TO TURN IT OVER")
                        .font(.system(size: 13, weight: .bold)).tracking(1)
                        .foregroundStyle(Color.white.opacity(0.55))
                        .padding(.bottom, 120)
                }
            }
            if let revealedAt {
                FXFlash(start: revealedAt, peak: 0.25 + 0.1 * Double(level))
            }
        }
        .foregroundStyle(Color.white)
        .contentShape(Rectangle())
        .onTapGesture {
            if revealedAt == nil { flips += 1 }
        }
        .onAppear {
            if slab == nil { slab = tycoon.collect(job) }
            if TycoonStore.quickGrading {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { if revealedAt == nil { flips += 1 } }
            }
        }
    }

    private func reveal() {
        SFX.play(.thud); SFX.play(job.grade >= 9 ? .ding : .reveal)
        guard revealedAt == nil else { return }
        revealedAt = Date()
        if job.grade >= 9 {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    private func resultText(start: Date) -> some View {
        let raw: Double = job.card.price
        let gain: Double = job.value - raw
        return VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(gradeName(job.grade)).font(.system(size: 18, weight: .bold)).tracking(1)
                    .foregroundStyle(Color.white.opacity(0.8))
                Text("\(job.grade)").font(.system(size: 40, weight: .heavy))
            }
            CountUp(target: job.value, start: start)
                .foregroundStyle(Color(hex: 0x2fd27a))
            Text((gain >= 0 ? "+" : "−") + money(abs(gain)) + " vs selling it raw")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(gain >= 0 ? Color(hex: 0x2fd27a) : Color(hex: 0xff6b6b))
            Text("CERT \(slab?.cert ?? "") · \(job.card.name.uppercased())")
                .font(.system(size: 11, weight: .semibold)).tracking(0.6).foregroundStyle(Theme.soft)
                .lineLimit(1)
            Button {
                guard let slab, !sold else { return }
                tycoon.sell(slab)
                sold = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } label: {
                Text(sold ? "Sold for \(money(tycoon.sellValue(job.value)))" : "Sell slab · \(money(tycoon.sellValue(job.value)))")
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(Color.black)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(Capsule().fill(LinearGradient(colors: [Color(hex: 0xffd257), Color(hex: 0xf0a81c)],
                                                              startPoint: .top, endPoint: .bottom)))
                    .shadow(color: Theme.gold.opacity(0.45), radius: 12, y: 4)
            }
            .disabled(sold)
            .padding(.top, 10)
            Button { dismiss() } label: {
                Text("Done").font(.system(size: 17, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 10)
    }
}

// MARK: - Your slabs

struct TycoonSlabs: View {
    @EnvironmentObject var tycoon: TycoonStore
    @State private var viewing: OwnedCard?
    @State private var note = ""

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(tycoon.slabs.count) slabs · \(money(tycoon.slabs.reduce(0) { $0 + $1.price }))")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button("Sell 8 & under") {
                        let n: Int = tycoon.sellLowSlabs()
                        note = n == 0 ? "Nothing graded 8 or lower" : "Sold \(n) slab\(n == 1 ? "" : "s")"
                    }
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(Color(hex: 0x17804a)))
                }
                if !note.isEmpty { Text(note).font(.system(size: 12)).foregroundStyle(Theme.soft) }
                if tycoon.slabs.isEmpty {
                    Text("No slabs yet. Send a card for grading from your binder.").foregroundStyle(Theme.soft).padding(.top, 20)
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(tycoon.slabs.sorted { $0.price > $1.price }) { slab in
                        VStack(spacing: 4) {
                            SlabCase(facts: slab.slabFacts)
                            Text(money(slab.price)).font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: 0x2fd27a))
                            Text("\(gradeName(slab.grade ?? 0)) \(slab.grade ?? 0)").font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.soft)
                        }
                        .onTapGesture { viewing = slab }
                    }
                }
            }
            .padding(16)
        }
        .background(AppBackground())
        .foregroundStyle(Color.white)
        .navigationTitle("My slabs")
        .fullScreenCover(item: $viewing) { c in TycoonCardViewer(card: c, owned: true) }
    }
}
