import SwiftUI

// The pack rip, step by step:
// choose a pack from the row -> a light cuts the top off -> a covered card rises ->
// it spins and changes colour -> the cover dissolves -> tap -> value counts up.

enum RipPhase { case choose, cut, rise, spin, reveal, result }

// MARK: - Rarity colours (same order as the odds bars: grey, green, blue, purple, red, gold)

enum Rarity {
    static let colors: [Color] = [
        Color(hex: 0xc4c9d2), Color(hex: 0x35d07f), Color(hex: 0x3d8bff),
        Color(hex: 0xa55bff), Color(hex: 0xff4d4d), Color(hex: 0xffd21f),
    ]

    static func color(_ index: Int) -> Color {
        colors[min(max(index, 0), colors.count - 1)]
    }

    /// Which odds band a price falls in. The top band is always gold.
    static func index(for price: Double, in tier: PackTier) -> Int {
        // the Wife Pack has no bands: colour by value instead (grey under $1 ... gold from $500)
        if tier.wife {
            let steps: [Double] = [1, 5, 25, 100, 500]
            return steps.firstIndex { price < $0 } ?? colors.count - 1
        }
        let bands = tier.bands
        var found = bands.count - 1
        for (i, band) in bands.enumerated() where price < band.high {
            found = i
            break
        }
        if found == bands.count - 1 { return colors.count - 1 }
        return min(found, colors.count - 2)
    }

    /// Colours the cover shows on each half turn: starts grey, flickers, ends on the real one
    static func teaseSequence(ending: Int, faces: Int) -> [Int] {
        var seq: [Int] = [0]
        while seq.count < faces - 1 {
            var next = Int.random(in: 0..<colors.count)
            if next == seq[seq.count - 1] { next = (next + 1) % colors.count }
            seq.append(next)
        }
        seq.append(ending)
        return seq
    }
}

/// Small repeatable random number (0...1) so particles stay put between frames
func ripUnit(_ i: Int, _ salt: Int) -> Double {
    let x = sin(Double(i * 127 + salt * 311) * 12.9898) * 43758.5453
    return x - floor(x)
}

// MARK: - Background dust

struct DustField: View {
    var color: Color = Color(hex: 0xffc75a)
    var count: Int = 70
    var seed: Int = 0

    var body: some View {
        FXBokeh(color: color, count: count, seed: seed)
    }
}

// MARK: - Row of packs to choose from

struct PackRow: View {
    let tier: PackTier
    let start: Date
    let paused: Bool
    let hidden: Int?
    let onPick: (Int) -> Void

    static let count = 5
    static let packWidth: CGFloat = 150
    static let packHeight: CGFloat = 150 / 0.64
    static let spacing: CGFloat = 22
    static let reflection: CGFloat = 110

    /// How far the row has drifted sideways at a moment in time
    static func drift(at date: Date, since start: Date) -> CGFloat {
        let t: Double = date.timeIntervalSince(start)
        return CGFloat(sin(t * 0.55) * 46)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: paused)) { context in
            PackRowContent(tier: tier, hidden: hidden, onPick: onPick)
                .offset(x: PackRow.drift(at: context.date, since: start))
        }
    }
}

private struct PackRowContent: View {
    let tier: PackTier
    let hidden: Int?
    let onPick: (Int) -> Void

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: PackRow.spacing) {
                ForEach(0..<PackRow.count, id: \.self) { i in
                    PackArt(tier: tier, shine: false)
                        .frame(width: PackRow.packWidth, height: PackRow.packHeight)
                        .opacity(hidden == i ? 0 : 1)
                        .onTapGesture { onPick(i) }
                }
            }
            mirror
        }
        .fixedSize()
    }

    /// Faint upside-down copy under the packs, like a glossy floor
    private var mirror: some View {
        HStack(spacing: PackRow.spacing) {
            ForEach(0..<PackRow.count, id: \.self) { i in
                PackArt(tier: tier, shine: false)
                    .frame(width: PackRow.packWidth, height: PackRow.packHeight)
                    .opacity(hidden == i ? 0 : 1)
            }
        }
        .scaleEffect(x: 1, y: -1)
        .mask {
            LinearGradient(colors: [Color.white.opacity(0.4), Color.clear], startPoint: .top, endPoint: .center)
        }
        .frame(height: PackRow.reflection, alignment: .top)
        .clipped()
        .allowsHitTesting(false)
    }
}

// MARK: - The chosen pack getting cut open

struct HeroPack: View {
    let tier: PackTier
    let cutProgress: CGFloat
    let topOff: Bool

    static let width: CGFloat = 230
    static let height: CGFloat = 230 / 0.64
    /// Where the cut happens, measured from the top (just under the crimp)
    static let cutY: CGFloat = (230 / 0.64) * 0.085

    var body: some View {
        ZStack {
            bottomPart
            topPart
            CutLine(progress: cutProgress, width: HeroPack.width)
                .offset(y: -HeroPack.height / 2 + HeroPack.cutY)
                .opacity(topOff ? 0 : 1)
        }
        .frame(width: HeroPack.width, height: HeroPack.height)
    }

    private var bottomPart: some View {
        PackArt(tier: tier, shine: false)
            .frame(width: HeroPack.width, height: HeroPack.height)
            .mask(alignment: .bottom) {
                Rectangle().frame(height: HeroPack.height - HeroPack.cutY)
            }
            .brightness(topOff ? -0.22 : 0)
    }

    private var topPart: some View {
        PackArt(tier: tier, shine: false)
            .frame(width: HeroPack.width, height: HeroPack.height)
            .mask(alignment: .top) {
                Rectangle().frame(height: HeroPack.cutY)
            }
            .rotationEffect(.degrees(topOff ? -16 : 0), anchor: .bottomLeading)
            .offset(x: topOff ? 46 : 0, y: topOff ? -170 : 0)
            .opacity(topOff ? 0 : 1)
    }
}

/// The white light that slices across the top of the pack, right to left
private struct CutLine: View {
    let progress: CGFloat
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .trailing) {
            Rectangle()
                .fill(Color.white)
                .frame(width: max(0, width * progress), height: 2)
                .shadow(color: Color.white, radius: 4)
            Capsule()
                .fill(Color.white)
                .frame(width: 44, height: 5)
                .blur(radius: 2)
                .shadow(color: Color.white, radius: 8)
                .offset(x: 22 - width * progress)
                .opacity(progress < 1 ? 1 : 0)
        }
        .frame(width: width, alignment: .trailing)
        .opacity(progress > 0 ? 1 : 0)
    }
}

/// Sparks that fan upward from the cut
struct SparkBurst: View {
    let start: Date
    let color: Color

    var body: some View {
        TimelineView(.animation) { context in
            let t: Double = context.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard t >= 0, t < 1.2 else { return }
                let ox = Double(size.width) / 2
                let oy = Double(size.height) / 2
                for i in 0..<46 {
                    let life: Double = 0.5 + ripUnit(i, 4) * 0.6
                    let p: Double = t / life
                    if p >= 1 { continue }
                    let a: Double = ripUnit(i, 1) * Double.pi
                    let speed: Double = 120 + ripUnit(i, 2) * 300
                    let side: Double = (ripUnit(i, 3) - 0.5) * 200
                    let head = SparkBurst.point(ox + side, oy, a, speed, t)
                    let tail = SparkBurst.point(ox + side, oy, a, speed, max(0, t - 0.035))
                    var path = Path()
                    path.move(to: tail)
                    path.addLine(to: head)
                    let ink: Color = i % 3 == 0 ? Color.white : color
                    ctx.stroke(path, with: .color(ink.opacity(1 - p)), lineWidth: 1.6)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private static func point(_ x: Double, _ y: Double, _ angle: Double, _ speed: Double, _ t: Double) -> CGPoint {
        let px: Double = x + cos(angle) * speed * t
        let py: Double = y - sin(angle) * speed * t + 260 * t * t
        return CGPoint(x: px, y: py)
    }
}

// MARK: - The mystery cover

/// Zig-zag lines printed on the cover
struct ChevronPattern: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let step = rect.width * 0.13
        let dip = rect.width * 0.18
        var y = rect.minY - dip
        while y < rect.maxY + dip {
            p.move(to: CGPoint(x: rect.minX, y: y + dip))
            p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.25, y: y))
            p.addLine(to: CGPoint(x: rect.midX, y: y + dip))
            p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.75, y: y))
            p.addLine(to: CGPoint(x: rect.maxX, y: y + dip))
            y += step
        }
        return p
    }
}

/// The coloured cover that hides the card until the reveal
struct CoverCard: View {
    let color: Color
    let corner: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(color)
            GeometryReader { geo in
                ChevronPattern()
                    .stroke(Color.white.opacity(0.3), lineWidth: geo.size.width * 0.045)
            }
            LinearGradient(colors: [Color.white.opacity(0.35), Color.clear, Color.black.opacity(0.18)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { geo in
                Spark()
                    .fill(Color.white.opacity(0.65))
                    .frame(width: geo.size.width * 0.3, height: geo.size.width * 0.3)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(Color.white.opacity(0.55), lineWidth: 1.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// The cover spinning around, changing colour each time it turns edge-on
struct SpinningCover: View {
    let start: Date
    let speedAt: Date?
    let sequence: [Int]
    let width: CGFloat
    let aspect: CGFloat

    static let halfTurns = 10
    static let duration: Double = 4.0

    /// Time used by the spin. After a "speed up" tap it runs three times faster.
    static func spinTime(now: Date, start: Date, speedAt: Date?) -> Double {
        let elapsed: Double = now.timeIntervalSince(start)
        guard let speedAt else { return elapsed }
        let tap: Double = speedAt.timeIntervalSince(start)
        if elapsed <= tap { return elapsed }
        return tap + (elapsed - tap) * 3
    }

    /// Steady spin for the first 70%, then it brakes to a stop facing the front
    static func angle(at time: Double) -> Double {
        let p: Double = min(max(time / duration, 0), 1)
        let total: Double = 180 * Double(halfTurns)
        let steady: Double = 0.7
        let speed: Double = 2 * total / (1 + steady)
        if p <= steady { return speed * p }
        let q: Double = p - steady
        let braking: Double = speed * q * q / (2 * (1 - steady))
        return speed * steady + speed * q - braking
    }

    var body: some View {
        TimelineView(.animation) { context in
            let time = SpinningCover.spinTime(now: context.date, start: start, speedAt: speedAt)
            let angle = SpinningCover.angle(at: time)
            let face = min(Int((angle + 90) / 180), sequence.count - 1)
            CoverFace(color: Rarity.color(sequence[face]), angle: angle, width: width, aspect: aspect)
        }
        .allowsHitTesting(false)
    }
}

private struct CoverFace: View {
    let color: Color
    let angle: Double
    let width: CGFloat
    let aspect: CGFloat

    var body: some View {
        let facing: Double = abs(cos(angle * Double.pi / 180))
        ZStack {
            CoverCard(color: color, corner: width * 0.06)
                .frame(width: width, height: width / aspect)
                .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            // the thin bright edge you see when the card is side-on
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.white)
                .frame(width: 7, height: width / aspect)
                .opacity(facing < 0.12 ? 1 : 0)
        }
        .shadow(color: color.opacity(0.8), radius: 30)
    }
}

// MARK: - Reveal

/// Square blocks used for the dissolve. `glow` draws the bright blocks at the dissolving edge.
struct PixelBlocks: View {
    let progress: Double
    let glow: Bool

    var body: some View {
        Canvas { ctx, size in
            let cols = 12
            let cell: Double = Double(size.width) / Double(cols)
            let rows = Int((Double(size.height) / cell).rounded(.up))
            for r in 0..<rows {
                for c in 0..<cols {
                    let across: Double = Double(c) / Double(cols)
                    let up: Double = Double(rows - 1 - r) / Double(rows)
                    let noise: Double = ripUnit(r * 31 + c, 7)
                    // bottom-left goes first, top-right last
                    let threshold: Double = (across + up) / 2 * 0.78 + noise * 0.22
                    let rect = CGRect(x: Double(c) * cell, y: Double(r) * cell, width: cell + 0.5, height: cell + 0.5)
                    if glow {
                        let d: Double = progress - threshold
                        if d > -0.02 && d < 0.1 {
                            let tint: Color = noise > 0.5 ? Color.white : Color(hex: 0x5aa8ff)
                            ctx.fill(Path(rect), with: .color(tint.opacity(min(1, 1 - d * 8))))
                        }
                    } else if progress < threshold {
                        ctx.fill(Path(rect), with: .color(Color.white))
                    }
                }
            }
        }
    }
}

/// The cover breaking apart into blocks to show what's underneath
struct DissolvingCover: View {
    let start: Date
    let color: Color
    let width: CGFloat
    let aspect: CGFloat

    static let duration: Double = 0.85

    var body: some View {
        TimelineView(.animation) { context in
            let raw: Double = context.date.timeIntervalSince(start) / DissolvingCover.duration
            let p: Double = min(max(raw, 0), 1.2)
            ZStack {
                CoverCard(color: color, corner: width * 0.06)
                    .mask { PixelBlocks(progress: p, glow: false) }
                PixelBlocks(progress: p, glow: true)
            }
            .frame(width: width, height: width / aspect)
        }
        .allowsHitTesting(false)
    }
}

/// Soft coloured glow, plus a white light that runs around the edge on bigger hits
private struct RevealGlow: View {
    let color: Color
    let width: CGFloat
    let height: CGFloat
    let pulse: Bool
    let tracePhase: CGFloat
    let showTrace: Bool

    var body: some View {
        let corner: CGFloat = width * 0.06
        let lap: CGFloat = 2 * (width + height)
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(color, lineWidth: 6)
                .blur(radius: 10)
                .opacity(pulse ? 1 : 0.4)
            if showTrace {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(Color.white,
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round,
                                               dash: [lap * 0.22, lap * 0.78], dashPhase: tracePhase))
                    .shadow(color: Color.white, radius: 4)
            }
        }
        .frame(width: width + 8, height: height + 8)
        .allowsHitTesting(false)
    }
}

/// A wide flash of light across the card (0 hidden, 1 bright, 2 faded out)
private struct Flare: View {
    let stage: Int

    private var wide: CGFloat {
        if stage == 0 { return 0.05 }
        return stage == 1 ? 1 : 1.3
    }
    private var tall: CGFloat { stage == 1 ? 1 : 0.4 }
    private var alpha: Double { stage == 1 ? 0.95 : 0 }

    var body: some View {
        Ellipse()
            .fill(Color.white)
            .frame(width: 520, height: 10)
            .blur(radius: 6)
            .scaleEffect(x: wide, y: tall)
            .opacity(alpha)
            .allowsHitTesting(false)
    }
}

/// Little four-point sparkles that pop around the card
private struct Twinkles: View {
    let start: Date
    let color: Color

    var body: some View {
        TimelineView(.animation) { context in
            let t: Double = context.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard t < 2.6 else { return }
                for i in 0..<22 {
                    let local: Double = (t - 0.3 - ripUnit(i, 11) * 1.3) / 0.8
                    if local <= 0 || local >= 1 { continue }
                    let x: Double = ripUnit(i, 12) * Double(size.width)
                    let y: Double = ripUnit(i, 13) * Double(size.height)
                    let s: Double = sin(local * Double.pi) * (5 + ripUnit(i, 14) * 9)
                    let ink: Color = i % 3 == 0 ? color : Color.white
                    ctx.fill(Twinkles.star(x, y, s), with: .color(ink))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private static func star(_ x: Double, _ y: Double, _ s: Double) -> Path {
        let k: Double = s * 0.15
        var path = Path()
        path.move(to: CGPoint(x: x, y: y - s))
        path.addQuadCurve(to: CGPoint(x: x + s, y: y), control: CGPoint(x: x + k, y: y - k))
        path.addQuadCurve(to: CGPoint(x: x, y: y + s), control: CGPoint(x: x + k, y: y + k))
        path.addQuadCurve(to: CGPoint(x: x - s, y: y), control: CGPoint(x: x - k, y: y + k))
        path.addQuadCurve(to: CGPoint(x: x, y: y - s), control: CGPoint(x: x - k, y: y - k))
        return path
    }
}

/// "12x PULL" label: how many times the pack price the pull is worth
private struct PullBadge: View {
    let multiple: Double

    var body: some View {
        Text(PullBadge.label(multiple))
            .font(.system(size: 22, weight: .heavy))
            .foregroundColor(Color.black)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white))
            .shadow(color: Color.white.opacity(0.6), radius: 8)
    }

    static func label(_ m: Double) -> String {
        if m >= 10 { return "\(Int(m.rounded()))x PULL" }
        return String(format: "%.1fx PULL", m)
    }
}

/// Everything on screen during the reveal
private struct RevealStack: View {
    let pull: PackPull
    let color: Color
    let rarity: Int
    let start: Date
    let revealed: Bool
    let badgeIn: Bool
    let flare: Int
    let ring: Bool
    let pulse: Bool
    let tracePhase: CGFloat
    let multiple: Double
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            RevealBack(start: start, color: color, rarity: rarity, width: width)
            RevealGlow(color: color, width: width, height: height, pulse: pulse,
                       tracePhase: tracePhase, showTrace: multiple >= 2)
                .opacity(revealed ? 1 : 0)
            PullSlabView(pull: pull)
                .frame(width: width, height: height)
                .environment(\.holoSweep, true)
                .shadow(color: color.opacity(0.55), radius: 30)
            if !revealed {
                DissolvingCover(start: start, color: color, width: width, aspect: width / height)
            }
            Flare(stage: flare)
            RevealFront(start: start, color: color, rarity: rarity, width: width, height: height)
            if rarity >= 4 {
                RevealConfetti(start: start, width: width, height: height)
            }
            if multiple >= 2 {
                PullBadge(multiple: multiple)
                    .scaleEffect(badgeIn ? 1 : 0.3)
                    .opacity(badgeIn ? 1 : 0)
                    .offset(y: -height / 2 - 30)
            }
        }
    }
}

// MARK: - Result

/// The value ticking up from $0
struct CountUp: View {
    let target: Double
    let start: Date

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { context in
            let raw: Double = context.date.timeIntervalSince(start) / 1.1
            let p: Double = min(max(raw, 0), 1)
            let eased: Double = 1 - pow(1 - p, 3)
            Text(money(target * eased))
                .font(.system(size: 42, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

private struct RipResult: View {
    let pull: PackPull
    let tier: PackTier
    let start: Date
    let sold: Bool
    let sellValue: Double
    let balance: Double
    let canOpenAgain: Bool
    let onSell: () -> Void
    let onKeep: () -> Void
    let onAgain: () -> Void

    private var hit: Bool { pull.price >= tier.price }
    private var title: String {
        pull.name + (pull.grade.map { " · \(gradeWord($0)) \($0)" } ?? "")
    }
    private var verdict: String {
        hit ? "Hit! \(money(pull.price - tier.price)) over the pack price"
            : "\(money(tier.price - pull.price)) under the pack price"
    }
    private var packPrice: String { money(tier.price, cents: tier.price < 10) }

    var body: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            PullTilt(pull: pull, width: min(UIScreen.main.bounds.width * 0.6, 250), entrance: start)
                .padding(.bottom, 26)
            CountUp(target: pull.price, start: start)
                .foregroundColor(hit ? Theme.value : Color.white)
                .padding(.top, 6)
            Text(title)
                .font(.system(size: 17, weight: .medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text(verdict)
                .font(.system(size: 13))
                .foregroundColor(Theme.soft)
            buttons
            if canOpenAgain {
                Button(action: onAgain) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .bold))
                        Text("Open another").font(.system(size: 15, weight: .semibold))
                        Text(packPrice).font(.system(size: 13, weight: .bold)).monospacedDigit()
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Theme.value.opacity(0.18)))
                    }
                    .foregroundStyle(Theme.value)
                    .padding(.horizontal, 20).frame(height: 44)
                    .background(Capsule().stroke(Theme.value.opacity(0.45), lineWidth: 1.5))
                    .contentShape(Capsule())
                }
                .buttonStyle(.springy)
            }
            Spacer(minLength: 0)
            footer
        }
        .padding(.horizontal, 16)
    }

    private var buttons: some View {
        SplitActionBar(sold: sold, sellTitle: "Sell \(money(sellValue))", onSell: onSell, onKeep: onKeep)
            .padding(.top, 4)
    }

    private var footer: some View {
        HStack {
            Text("Play money: \(money(balance))").monospacedDigit()
            Spacer()
            Text("Sell gives back 90%")
        }
        .font(.system(size: 12))
        .foregroundColor(Theme.soft)
        .padding(.horizontal, 4)
    }
}

/// Summary after opening several packs: every card, the total, sell all or keep all
private struct MultiResult: View {
    let pulls: [PackPull]
    let tier: PackTier
    let start: Date
    /// Ids still in the collection (the rest were sold)
    let owned: Set<UUID>
    let balance: Double
    let canOpenAgain: Bool
    let sellValue: (PackPull) -> Double
    let onSellAll: () -> Void
    let onKeep: () -> Void
    let onAgain: () -> Void
    let onOpen: (PackPull) -> Void

    private var total: Double { pulls.reduce(0) { $0 + $1.price } }
    private var spent: Double { tier.price * Double(pulls.count) }
    private var best: UUID? { pulls.max { $0.price < $1.price }?.id }
    private var unsold: [PackPull] { pulls.filter { owned.contains($0.id) } }
    private var sellAllValue: Double { unsold.reduce(0) { $0 + sellValue($1) } }
    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(spacing: 8) {
            Text("\(pulls.count) packs opened")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.soft)
                .padding(.top, 14)
            CountUp(target: total, start: start)
                .foregroundColor(total >= spent ? Theme.value : Color.white)
            Text(total >= spent ? "\(money(total - spent)) over the \(money(spent)) you spent"
                                : "\(money(spent - total)) under the \(money(spent)) you spent")
                .font(.system(size: 13))
                .foregroundColor(Theme.soft)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Array(pulls.enumerated()), id: \.element.id) { i, pull in
                        MultiTile(pull: pull, index: i, best: pull.id == best, sold: !owned.contains(pull.id))
                            .onTapGesture { onOpen(pull) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            SplitActionBar(sold: unsold.isEmpty, sellTitle: "Sell all \(money(sellAllValue))",
                           keepTitle: "Keep all", onSell: onSellAll, onKeep: onKeep)
                .padding(.horizontal, 16)
            if canOpenAgain {
                Button("Open \(pulls.count) more · \(money(spent, cents: spent < 10))", action: onAgain)
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.top, 2)
            }
            HStack {
                Text("Play money: \(money(balance))").monospacedDigit()
                Spacer()
                Text("Tap a card to hold it")
            }
            .font(.system(size: 12))
            .foregroundColor(Theme.soft)
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
        }
        .foregroundColor(Color.white)
    }
}

/// One card in the summary grid; they deal in one after another
private struct MultiTile: View {
    let pull: PackPull
    let index: Int
    let best: Bool
    let sold: Bool
    @State private var shown = false

    var body: some View {
        VStack(spacing: 4) {
            PullSlabView(pull: pull, compact: true)
                .frame(height: 130)
                .shadow(color: best ? Theme.gold.opacity(0.7) : Color.black.opacity(0.5), radius: best ? 12 : 6, y: 4)
                .overlay(alignment: .topTrailing) {
                    if best {
                        Text("BEST")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundColor(Color.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.gold))
                            .offset(x: 6, y: -6)
                    }
                }
            Text(money(pull.price))
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(sold ? Theme.soft : Theme.value)
                .monospacedDigit()
            Text(sold ? "Sold" : pull.name)
                .font(.system(size: 11))
                .foregroundColor(Theme.soft)
                .lineLimit(1)
        }
        .opacity(sold ? 0.45 : 1)
        .scaleEffect(shown ? 1 : 0.6)
        .opacity(shown ? 1 : 0)
        .rotation3DEffect(.degrees(shown ? 0 : 60), axis: (x: 0, y: 1, z: 0))
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.72).delay(0.06 * Double(index))) { shown = true }
        }
    }
}

// MARK: - The whole opening

struct OpeningView: View {
    let tier: PackTier
    /// How many packs to open in one go
    var count: Int = 1
    @EnvironmentObject var store: Store
    @EnvironmentObject var pool: PoolStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var phase: RipPhase = .choose
    @State private var pull: PackPull?
    /// Every card from this opening (more than one when opening several packs)
    @State private var pulls: [PackPull] = []
    /// Which of them is being revealed now
    @State private var current = 0
    @State private var viewing: PackPull?
    /// Timers check this number, so old ones stop when a new rip starts
    @State private var token = 0

    // choosing
    @State private var chooseStart = Date()
    @State private var rowOpacity: Double = 1
    @State private var pickedIndex: Int?

    // the chosen pack
    @State private var showHero = false
    @State private var heroX: CGFloat = 0
    @State private var heroY: CGFloat = 0
    @State private var heroScale: CGFloat = 1
    @State private var heroOpacity: Double = 1
    @State private var cutProgress: CGFloat = 0
    /// The card pictures are still downloading: the pack waits before it can be ripped
    @State private var gettingReady = false
    /// What to do once the pictures are ready
    @State private var whenReady: (() -> Void)?
    /// Swipe to rip: waiting for a finger to drag across the pack
    @State private var waitingForTear = false
    @State private var tearStartX: CGFloat?
    @State private var tearTicks = 0
    @State private var tearSound = false
    @State private var topOff = false
    @State private var sparkStart: Date?
    @State private var riseStart: Date?
    /// Where the beam of light starts (the pack's open top, or the bottom of the screen)
    @State private var beamY: CGFloat = 0

    // the cover
    @State private var coverY: CGFloat = 0
    @State private var coverScale: CGFloat = 0.62
    @State private var spinStart: Date?
    @State private var speedAt: Date?
    @State private var sequence: [Int] = [0, 0]

    // the reveal
    @State private var revealStart: Date?
    @State private var revealed = false
    @State private var badgeIn = false
    @State private var flare = 0
    @State private var ring = false
    @State private var glowPulse = false
    @State private var tracePhase: CGFloat = 0

    // the result
    @State private var resultStart = Date()
    @State private var sold = false

    // Layout (measured from the middle of the screen)
    private let cardWidth: CGFloat = 250
    private let cardY: CGFloat = -20
    private let rowY: CGFloat = 30
    private let heroRestY: CGFloat = 70

    private var cardAspect: CGFloat { pull?.grade == nil ? 63.0 / 88.0 : SlabCase.aspect }
    private var rarity: Int { sequence[sequence.count - 1] }
    private var multi: Bool { pulls.count > 1 }
    private var cardHeight: CGFloat { cardWidth / cardAspect }
    private var finalColor: Color { Rarity.color(sequence[sequence.count - 1]) }
    /// The free Wife Pack has no price to compare with, so it gets no "x PULL" badge
    private var multiple: Double { tier.wife ? 0 : (pull?.price ?? 0) / max(tier.price, 0.01) }
    private var stageScale: CGFloat { UIScreen.main.bounds.height < 740 ? 0.86 : 1 }
    /// Used only by the screenshot step: plays the whole rip by itself
    private var autoRun: Bool { UserDefaults.standard.integer(forKey: "autoOpen") > 0 }
    private var glowColor: Color {
        (phase == .reveal || phase == .result) ? finalColor : PackStyle.of(tier).accent
    }

    var body: some View {
        ZStack {
            // The glow, beams and packs behind the card are wider than the phone. Drawing them in an
            // overlay of a screen-sized view stops them from widening the screen, which used to push
            // the top buttons ("1 of 5", Skip) off the edges.
            Color.clear
                .overlay {
                    ZStack {
                        backdrop
                        if phase != .result {
                            stage
                                .scaleEffect(stageScale)
                                .transition(.opacity)
                        }
                        if phase == .reveal, let revealStart {
                            FXFlash(start: revealStart, peak: 0.22 + 0.09 * Double(rarity))
                        }
                    }
                }
                .clipped()
                .ignoresSafeArea()
            if phase == .result, multi {
                MultiResult(pulls: pulls, tier: tier, start: resultStart,
                            owned: Set(store.pulls.map { $0.id }),
                            balance: store.balance, canOpenAgain: !tier.free && store.canOpen(tier, count: count),
                            sellValue: { store.sellValue($0) },
                            onSellAll: { sellAll() }, onKeep: { keepAndFly(pulls) }, onAgain: { begin() },
                            onOpen: { viewing = $0 })
                    .transition(.opacity)
            } else if phase == .result, let pull {
                RipResult(pull: pull, tier: tier, start: resultStart, sold: sold,
                          sellValue: store.sellValue(pull), balance: store.balance,
                          canOpenAgain: !tier.free && store.canOpen(tier),
                          onSell: { sellNow(pull) }, onKeep: { keepAndFly([pull]) }, onAgain: { begin() })
                    .transition(.opacity)
            }
            hints
            if phase == .choose { topBar }
            if multi && phase != .choose && phase != .result { multiBar }
        }
        .contentShape(Rectangle())
        .onTapGesture { stageTapped() }
        .simultaneousGesture(
            DragGesture(minimumDistance: 6)
                .onChanged { v in tearDragged(v.location.x) }
                .onEnded { _ in tearEnded() }
        )
        .onAppear { begin() }
        .fullScreenCover(item: $viewing) { p in PullViewer(pull: p) }
    }

    /// Close, and send the kept cards flying into the Collection tab
    private func keepAndFly(_ kept: [PackPull]) {
        let owned = Set(store.pulls.map(\.id))
        let pictures = kept.filter { owned.contains($0.id) }
            .sorted { $0.price > $1.price }
            .map { cardImages(imageID: $0.imageID, imageURL: $0.imageURL, large: false) }
        dismiss()
        if !pictures.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { FlyToCollection.shared.launch(pictures) }
        }
    }

    /// "2 of 5" and a Skip button while opening several packs
    private var multiBar: some View {
        VStack {
            HStack {
                Text("\(current + 1) of \(pulls.count)")
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                Spacer()
                Button { skipToSummary() } label: {
                    HStack(spacing: 4) {
                        Text("Skip")
                        Image(systemName: "forward.fill").font(.system(size: 11))
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
                }
            }
            .foregroundColor(Color.white)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    // MARK: Pieces

    @ViewBuilder private var backdrop: some View {
        Color.black.ignoresSafeArea()
        RadialGradient(colors: [glowColor.opacity(0.26), Color.clear],
                       center: .center, startRadius: 0, endRadius: 380)
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.4), value: phase)
        if phase == .result {
            LinearGradient(colors: [Color(hex: 0x1c2630), Color(hex: 0x0a0d10)], startPoint: .top, endPoint: .bottom)
                .opacity(0.85)
                .ignoresSafeArea()
        }
        DustField(count: 70, seed: 0)
        if phase == .spin || phase == .reveal {
            DustField(count: 90, seed: 40)
        }
    }

    @ViewBuilder private var stage: some View {
        stageContent
            .fxShake(phase == .reveal && rarity >= 3 ? revealStart : nil,
                     strength: 3 + 2.5 * Double(max(rarity - 3, 0)))
    }

    @ViewBuilder private var stageContent: some View {
        ZStack {
            if let riseStart, phase == .rise || phase == .spin {
                RiseBeam(start: riseStart, color: PackStyle.of(tier).accent)
                    .offset(y: beamY - (RiseBeam.mouthY - RiseBeam.canvas.height / 2))
            }
            if phase == .choose || phase == .cut {
                PackRow(tier: tier, start: chooseStart, paused: phase != .choose,
                        hidden: pickedIndex, onPick: { i in pick(i) })
                    .offset(y: rowY)
                    .opacity(rowOpacity)
            }
            if phase == .rise {
                risingCover
            }
            if showHero {
                HeroPack(tier: tier, cutProgress: cutProgress, topOff: topOff)
                    .scaleEffect(heroScale)
                    .offset(x: heroX, y: heroY)
                    .opacity(heroOpacity)
            }
            if let sparkStart, phase == .cut || phase == .rise || phase == .spin {
                CutSparks(start: sparkStart, width: HeroPack.width)
                    .offset(y: heroRestY - HeroPack.height / 2 + HeroPack.cutY
                            - (CutSparks.lineY - CutSparks.canvas.height / 2))
            }
            if phase == .spin, let spinStart {
                SpinAura(start: spinStart, speedAt: speedAt, sequence: sequence,
                         width: cardWidth, height: cardHeight, front: false)
                    .offset(y: cardY)
                SpinningCover(start: spinStart, speedAt: speedAt, sequence: sequence,
                              width: cardWidth, aspect: cardAspect)
                    .offset(y: cardY)
                SpinAura(start: spinStart, speedAt: speedAt, sequence: sequence,
                         width: cardWidth, height: cardHeight, front: true)
                    .offset(y: cardY)
            }
            if phase == .reveal, let pull, let revealStart {
                RevealStack(pull: pull, color: finalColor, rarity: rarity, start: revealStart, revealed: revealed,
                            badgeIn: badgeIn, flare: flare, ring: ring, pulse: glowPulse, tracePhase: tracePhase,
                            multiple: multiple, width: cardWidth, height: cardHeight)
                    .offset(y: cardY)
            }
        }
    }

    private var risingCover: some View {
        CoverCard(color: Rarity.color(sequence[0]), corner: cardWidth * 0.06)
            .frame(width: cardWidth, height: cardHeight)
            .scaleEffect(coverScale)
            .offset(y: coverY)
            .shadow(color: Rarity.color(sequence[0]).opacity(0.8), radius: 30)
    }

    private var hints: some View {
        VStack {
            if phase == .choose {
                Text("Tap a pack to open it").padding(.top, 78)
            }
            Spacer()
            if phase == .cut && gettingReady {
                GettingReady()
            }
            if phase == .cut && waitingForTear && cutProgress < 0.05 {
                VStack(spacing: 8) {
                    SwipeHint()
                    Text("Swipe across the pack to rip it open")
                }
            }
            if phase == .spin {
                Text("Tap to speed up")
            }
            if phase == .reveal && revealed {
                Text("Tap to continue")
            }
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundColor(Color.white.opacity(0.55))
        .padding(.bottom, 44)
        .allowsHitTesting(false)
    }

    private var topBar: some View {
        VStack {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Color.white)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                Spacer()
                Text(money(store.balance))
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                    .rolling(store.balance)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    // MARK: Steps

    private func after(_ delay: Double, _ run: Int, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            if run == token { work() }
        }
    }

    /// Back to the row of packs, ready to choose
    private func begin() {
        token += 1
        let run = token
        phase = .choose
        pull = nil
        pulls = []
        current = 0
        riseStart = nil
        sold = false
        chooseStart = Date()
        rowOpacity = 1
        pickedIndex = nil
        showHero = false
        heroOpacity = 1
        cutProgress = 0
        topOff = false
        waitingForTear = false
        tearStartX = nil
        tearTicks = 0
        tearSound = false
        sparkStart = nil
        spinStart = nil
        speedAt = nil
        revealStart = nil
        revealed = false
        badgeIn = false
        flare = 0
        ring = false
        glowPulse = false
        tracePhase = 0
        gettingReady = false
        whenReady = nil
        if autoRun {
            after(6, run) { pick(2) }
        }
    }

    /// Runs now if the card pictures are ready, otherwise as soon as they are
    private func afterReady(_ work: @escaping () -> Void) {
        if gettingReady { whenReady = work } else { work() }
    }

    /// A pack was tapped: pay for it, decide the pull, start the cut
    private func pick(_ i: Int) {
        guard phase == .choose, pull == nil else { return }
        var opened: [PackPull] = []
        for _ in 0..<max(count, 1) {
            if let p = store.open(tier, pool: pool) { opened.append(p) }
        }
        guard let p = opened.first else {
            dismiss()
            return
        }
        pulls = opened
        current = 0
        pull = p
        let run = token
        // download every card picture before the rip goes on, so no card shows up blank
        gettingReady = true
        let lists = opened.map(\.largeImages)
        Task { @MainActor in
            await PictureCache.ready(lists)
            guard run == token else { return }
            gettingReady = false
            let next = whenReady
            whenReady = nil
            next?()
        }
        if opened.count > 1 { for each in opened { PictureCache.prefetch(each.smallImages) } }
        let landing = Rarity.index(for: p.price, in: tier)
        sequence = Rarity.teaseSequence(ending: landing, faces: SpinningCover.halfTurns + 1)

        if reduceMotion {
            // no spinning or flashing: go straight to the card
            afterReady {
                phase = .reveal
                revealStart = Date.distantPast
                revealed = true
                badgeIn = true
            }
            return
        }

        let drift = PackRow.drift(at: Date(), since: chooseStart)
        heroX = (CGFloat(i) - 2) * (PackRow.packWidth + PackRow.spacing) + drift
        heroY = rowY - (PackRow.reflection + 4) / 2
        heroScale = PackRow.packWidth / HeroPack.width
        heroOpacity = 1
        pickedIndex = i
        showHero = true
        phase = .cut
        Haptics.impact(.light)

        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) {
                heroX = 0
                heroY = heroRestY
                heroScale = 1
                rowOpacity = 0
            }
        }
        // swipe across the pack to rip it (or tap); the screenshot step and multi-pack opening rip by themselves
        if autoRun || UserDefaults.standard.object(forKey: "swipeToRip") as? Bool == false {
            after(0.65, run) { afterReady { finishCut() } }
        } else {
            after(0.6, run) { afterReady { waitingForTear = true } }
        }
    }

    /// The finger moved across the pack: the tear follows it, with a click every bit of the way
    private func tearDragged(_ x: CGFloat) {
        guard phase == .cut, waitingForTear else { return }
        if tearStartX == nil { tearStartX = x }
        let p: CGFloat = min(1, max(cutProgress, (x - (tearStartX ?? x)) / (HeroPack.width * 0.85)))
        guard p > cutProgress else { return }
        if !tearSound && p > 0.04 {
            tearSound = true
            SFX.play(.tear)
            sparkStart = Date()
        }
        cutProgress = p
        let ticks = Int(p * 12)
        if ticks > tearTicks {
            tearTicks = ticks
            Haptics.impact(.light, intensity: 0.5 + 0.5 * p)
        }
        if p >= 0.97 { finishCut() }
    }

    /// The finger let go: far enough rips it the rest of the way, otherwise it springs back
    private func tearEnded() {
        guard phase == .cut, waitingForTear else { return }
        tearStartX = nil
        if cutProgress >= 0.55 {
            finishCut()
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { cutProgress = 0 }
            tearTicks = 0
            tearSound = false
        }
    }

    /// Finishes the tear, pops the top off and starts the card rising
    private func finishCut() {
        guard phase == .cut, !topOff else { return }
        waitingForTear = false
        let run = token
        let left: Double = 0.42 * Double(1 - cutProgress)
        withAnimation(.linear(duration: max(0.08, left))) { cutProgress = 1 }
        if !tearSound {
            SFX.play(.tear)
            sparkStart = Date()
        }
        Haptics.impact(.rigid)
        after(left + 0.05, run) {
            withAnimation(.easeOut(duration: 0.4)) { topOff = true }
            Haptics.impact(.heavy)
        }
        after(left + 0.38, run) { rise() }
    }

    /// The covered card comes up out of the pack while the pack drops away
    private func rise() {
        SFX.play(.rise, volume: 0.8)
        let run = token
        coverY = heroRestY
        coverScale = 0.62
        beamY = heroRestY - HeroPack.height / 2 + HeroPack.cutY
        riseStart = Date()
        phase = .rise
        Haptics.impact(.medium)
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.75)) {
                coverY = cardY
                coverScale = 1
                heroY = 560
                heroOpacity = 0
            }
        }
        after(0.8, run) { spin() }
    }

    private func spin() {
        let run = token
        showHero = false
        speedAt = nil
        spinStart = Date()
        SFX.play(.whoosh, volume: 0.7)
        phase = .spin
        after(SpinningCover.duration + 0.05, run) { reveal() }
        // little clicks you can feel, slowing down as the spin slows (they stop if you tap to speed up)
        var t = 0.05, gap = 0.055
        while t < SpinningCover.duration - 0.15 {
            after(t, run) { Haptics.impact(.soft, intensity: 0.6) }
            t += gap
            gap *= 1.14
        }
    }

    /// Tapping during the spin makes the rest of it run three times faster
    private func speedUp() {
        guard phase == .spin, speedAt == nil, let started = spinStart else { return }
        let now = Date()
        speedAt = now
        let done: Double = now.timeIntervalSince(started)
        let left: Double = max(0, SpinningCover.duration - done) / 3
        token += 1
        let run = token
        after(left + 0.05, run) { reveal() }
    }

    private func reveal() {
        guard phase == .spin else { return }
        let run = token
        let lap: CGFloat = 2 * (cardWidth + cardHeight)
        let bigHit = (pull?.price ?? 0) >= tier.price
        revealStart = Date()
        SFX.play(.reveal); if rarity >= 4 { SFX.play(.ding, volume: 0.8) }
        phase = .reveal
        Haptics.pull(level: rarity)
        if let pull { Wishlist.shared.reveal(id: pull.cardID, name: pull.name) }
        after(0.05, run) {
            withAnimation(.easeOut(duration: 0.75)) { ring = true }
        }
        after(0.15, run) {
            withAnimation(.easeOut(duration: 0.18)) { flare = 1 }
        }
        after(0.36, run) {
            withAnimation(.easeOut(duration: 0.7)) { flare = 2 }
        }
        after(DissolvingCover.duration, run) {
            revealed = true
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { badgeIn = true }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { glowPulse = true }
            withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) { tracePhase = -lap }
            if bigHit { Haptics.notify(.success) }
        }
        if autoRun {
            after(7, run) { showResult() }
        }
    }

    private func showResult() {
        guard phase == .reveal else { return }
        if multi && current < pulls.count - 1 {
            nextCard()
            return
        }
        token += 1
        resultStart = Date()
        withAnimation(.easeInOut(duration: 0.35)) { phase = .result }
    }

    /// Opening several packs: the next covered card comes up from below and spins
    private func nextCard() {
        token += 1
        let run = token
        current += 1
        let next: PackPull = pulls[current]
        pull = next
        let landing = Rarity.index(for: next.price, in: tier)
        sequence = Rarity.teaseSequence(ending: landing, faces: SpinningCover.halfTurns + 1)
        revealStart = nil
        revealed = false
        badgeIn = false
        flare = 0
        ring = false
        glowPulse = false
        tracePhase = 0
        speedAt = nil
        coverY = 460
        coverScale = 0.7
        beamY = 430
        riseStart = Date()
        phase = .rise
        Haptics.impact(.medium)
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.82)) {
                coverY = cardY
                coverScale = 1
            }
        }
        after(0.75, run) { spin() }
    }

    /// Jump past the rest of the reveals to the summary
    private func skipToSummary() {
        token += 1
        current = max(pulls.count - 1, 0)
        resultStart = Date()
        withAnimation(.easeInOut(duration: 0.3)) { phase = .result }
    }

    private func sellAll() {
        SFX.play(.coin)
        let owned = Set(store.pulls.map { $0.id })
        var any = false
        for p in pulls where owned.contains(p.id) {
            store.sell(p)
            any = true
        }
        if any { Haptics.notify(.success) }
    }

    private func stageTapped() {
        if phase == .cut && waitingForTear {
            finishCut()
        } else if phase == .spin {
            speedUp()
        } else if phase == .reveal && revealed {
            showResult()
        }
    }

    private func sellNow(_ pull: PackPull) {
        SFX.play(.coin)
        guard !sold else { return }
        store.sell(pull)
        sold = true
        Haptics.notify(.success)
    }
}


/// Shown under the pack while the card pictures finish downloading
struct GettingReady: View {
    @State private var shown = false

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().tint(.white)
            Text("Getting your cards ready")
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(Color.white.opacity(0.7))
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Capsule().fill(Color.white.opacity(0.1)))
        // only show up if it takes a moment, so a fast connection never sees it flash
        .opacity(shown ? 1 : 0)
        .task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            withAnimation(.easeOut(duration: 0.25)) { shown = true }
        }
    }
}

/// A finger sliding left to right, for "swipe to rip"
private struct SwipeHint: View {
    @State private var go = false
    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.35)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 150, height: 4)
            Image(systemName: "hand.point.up.left.fill")
                .font(.system(size: 26))
                .foregroundStyle(Color.white.opacity(0.9))
                .offset(x: go ? 130 : -10, y: 12)
        }
        .frame(width: 160, height: 44)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: false)) { go = true }
        }
    }
}
