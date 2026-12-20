import SwiftUI

// Forge: pick 2 or more pack pulls in your collection and swap them for one random card
// worth about the same (the total, give or take 10%). It is a guaranteed swap.

// MARK: - Card type, used for the effect that plays after the reveal

enum AuraStyle { case bubbles, embers, leaves, bolts, sparkles }

enum CardElement {
    case water, fire, grass, lightning, psychic, fighting, darkness, metal, fairy, dragon, colorless

    init(_ raw: String?) {
        let s = (raw ?? "").lowercased()
        if s.contains("water") {
            self = .water
        } else if s.contains("fire") {
            self = .fire
        } else if s.contains("grass") {
            self = .grass
        } else if s.contains("lightning") || s.contains("electric") {
            self = .lightning
        } else if s.contains("psychic") {
            self = .psychic
        } else if s.contains("fighting") {
            self = .fighting
        } else if s.contains("dark") {
            self = .darkness
        } else if s.contains("metal") || s.contains("steel") {
            self = .metal
        } else if s.contains("fairy") {
            self = .fairy
        } else if s.contains("dragon") {
            self = .dragon
        } else {
            self = .colorless
        }
    }

    var color: Color {
        switch self {
        case .water: return Color(hex: 0x2f9bff)
        case .fire: return Color(hex: 0xff6a2a)
        case .grass: return Color(hex: 0x3fd46a)
        case .lightning: return Color(hex: 0xffd92e)
        case .psychic: return Color(hex: 0xb04dff)
        case .fighting: return Color(hex: 0xe0782e)
        case .darkness: return Color(hex: 0x7a3fd6)
        case .metal: return Color(hex: 0xb9c6d4)
        case .fairy: return Color(hex: 0xff7fc8)
        case .dragon: return Color(hex: 0xf0b63a)
        case .colorless: return Color(hex: 0xe8eef5)
        }
    }

    var style: AuraStyle {
        switch self {
        case .water: return .bubbles
        case .fire, .fighting, .dragon: return .embers
        case .grass: return .leaves
        case .lightning, .psychic, .darkness: return .bolts
        case .metal, .fairy, .colorless: return .sparkles
        }
    }
}

// MARK: - Pieces shown in the collection

/// Round hammer button that turns forge mode on
struct ForgeFab: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "hammer.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(Color.white)
                .rotationEffect(.degrees(-12))
                .frame(width: 54, height: 54)
                .background(Circle().fill(Color(hex: 0x2c2c38)))
                .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 1.5))
                .shadow(color: Color.black.opacity(0.5), radius: 10, x: 0, y: 6)
        }
        .accessibilityLabel("Forge")
    }
}

/// The little circle on each card while choosing what to forge
struct ForgeMark: View {
    let on: Bool

    var body: some View {
        ZStack {
            Circle().fill(on ? Color(hex: 0x5a5a72) : Color.white.opacity(0.06))
            Circle().stroke(Color.white.opacity(on ? 0.5 : 0.22), lineWidth: 1)
            if on {
                Image(systemName: "hammer.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color.white)
                    .rotationEffect(.degrees(-12))
            }
        }
        .frame(width: 26, height: 26)
    }
}

private struct ShimmerBar: View {
    @State private var bright = false

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Color.white.opacity(bright ? 0.3 : 0.12))
            .frame(width: 96, height: 14)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { bright = true }
            }
    }
}

/// The bar docked at the bottom while choosing cards
struct ForgeBar: View {
    let count: Int
    let low: Double
    let high: Double
    let computing: Bool
    var allPicked = false
    let onNext: () -> Void
    let onClose: () -> Void
    var onSelectAll: (() -> Void)? = nil

    private let soft = Color.white.opacity(0.62)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Forge").font(.system(size: 17, weight: .semibold))
                Spacer()
                if let onSelectAll {
                    Button(allPicked ? "Clear" : "Select all", action: onSelectAll)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.value)
                        .frame(minHeight: 44)
                        .padding(.trailing, 4)
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color.white)
                        .frame(width: 32, height: 28)
                }
                .accessibilityLabel("Close forge")
            }
            if count == 0 {
                Text("Select at least 2 cards to forge into a single, higher-value card.")
                    .font(.system(size: 14))
                    .foregroundColor(soft)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(alignment: .bottom, spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        countLine
                        valueLine
                    }
                    Spacer(minLength: 4)
                    nextButton
                }
            }
        }
        .foregroundColor(Color.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: 0x22222c)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.2), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.5), radius: 12, x: 0, y: 4)
        .padding(.horizontal, 10)
    }

    private var countLine: some View {
        let number = Text("\(count)").foregroundColor(Color.white).fontWeight(.semibold)
        let rest = Text(count == 1 ? " card selected" : " cards selected").foregroundColor(soft)
        return (number + rest).font(.system(size: 15))
    }

    @ViewBuilder private var valueLine: some View {
        if count < 2 {
            Text("Select at least 2 to continue.")
                .font(.system(size: 13))
                .foregroundColor(soft)
        } else if computing {
            HStack(spacing: 6) {
                Text("New card value:").font(.system(size: 13)).foregroundColor(soft)
                ShimmerBar()
            }
        } else {
            HStack(spacing: 5) {
                Text("New card value:").font(.system(size: 13)).foregroundColor(soft)
                Text("\(money(low)) - \(money(high))")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Theme.value)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }

    private var nextButton: some View {
        Button(action: onNext) {
            Text("Next")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(Color.white.opacity(count < 2 || computing ? 0.4 : 1))
                .padding(.horizontal, 26)
                .frame(height: 38)
                .background(Capsule().fill(Color(hex: 0x4a4960)))
        }
        .disabled(count < 2 || computing)
    }
}

/// "Confirm Forge": the cards going in, and what is guaranteed to come out
struct ConfirmForgeSheet: View {
    let pulls: [PackPull]
    let low: Double
    let high: Double
    let onAccept: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var working = false

    private let soft = Color.white.opacity(0.6)

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(spacing: 20) {
                    ForEach(pulls) { pull in
                        ConfirmRow(pull: pull)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            footer
        }
        .background(Color(hex: 0x17171b).ignoresSafeArea())
        .foregroundColor(Color.white)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Confirm Forge").font(.system(size: 22, weight: .semibold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .accessibilityLabel("Close")
            }
            Text("Your selected cards will be exchanged for a random card that has at least the value shown below.")
                .font(.system(size: 14))
                .foregroundColor(soft)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(pulls.count) Cards Selected")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(soft)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 26)
        .padding(.bottom, 12)
    }

    private var footer: some View {
        VStack(spacing: 18) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x1d1d2b))
                    RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.25), lineWidth: 1)
                    Text("?").font(.system(size: 30, weight: .heavy)).foregroundColor(Color.white.opacity(0.85))
                }
                .frame(width: 58, height: 80)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Forged Card").font(.system(size: 16, weight: .semibold))
                    HStack {
                        Text("Guaranteed:").font(.system(size: 14)).foregroundColor(soft)
                        Spacer(minLength: 6)
                        Text("\(money(low)) - \(money(high))")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Theme.value)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
            Button(action: accept) {
                HStack(spacing: 8) {
                    if working {
                        ProgressView().tint(Color.white)
                    } else {
                        Image(systemName: "hammer.fill").rotationEffect(.degrees(-12))
                        Text("Accept")
                    }
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Color.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Capsule().fill(Color(hex: 0x2a2a38)))
                .overlay(Capsule().stroke(Color.white.opacity(0.4), lineWidth: 1.2))
            }
            .disabled(working)
        }
        .padding(.horizontal, 20)
        .padding(.top, 30)
        .padding(.bottom, 16)
        .background(Color(hex: 0x262633).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Image(systemName: "arrow.down")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Color.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color(hex: 0x262633)))
                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                .offset(y: -17)
        }
    }

    private func accept() {
        guard !working else { return }
        working = true
        Haptics.impact(.medium)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { onAccept() }
    }
}

private struct ConfirmRow: View {
    let pull: PackPull

    var body: some View {
        HStack(spacing: 14) {
            RemoteImage(urls: pull.smallImages)
                .frame(width: 56, height: 78)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 3) {
                Text(pull.name + (pull.grade.map { " · \(gradeWord($0)) \($0)" } ?? ""))
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                Text(pull.set)
                    .font(.system(size: 14))
                    .foregroundColor(Color.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(money(pull.price))
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(Theme.value)
        }
    }
}

// MARK: - Timing and layout of the animation

enum ForgeTiming {
    static let vortex: Double = 2.1
    static let spin: Double = 1.2
    static let hold: Double = 0.5
    static let dissolve: Double = 0.8
    static let aura: Double = 2.3
}

/// Reads a value off a line drawn through a list of (time, value) points
func forgeCurve(_ p: Double, _ knots: [(Double, Double)]) -> Double {
    guard let first = knots.first, let last = knots.last else { return 0 }
    if p <= first.0 { return first.1 }
    if p >= last.0 { return last.1 }
    for k in 1..<knots.count where p <= knots[k].0 {
        let a = knots[k - 1]
        let b = knots[k]
        let u: Double = (p - a.0) / max(b.0 - a.0, 0.0001)
        return a.1 + (b.1 - a.1) * u
    }
    return last.1
}

/// A colour as plain numbers, so two colours can be blended smoothly
struct ForgeTone {
    let r: Double
    let g: Double
    let b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xff) / 255
        g = Double((hex >> 8) & 0xff) / 255
        b = Double(hex & 0xff) / 255
    }

    /// The colour at point p along a list of (time, colour) stops
    static func mix(_ stops: [(Double, ForgeTone)], at p: Double) -> Color {
        guard let first = stops.first, let last = stops.last else { return Color.white }
        var from = first
        var to = last
        if p <= first.0 {
            to = first
        } else if p >= last.0 {
            from = last
        } else {
            for k in 1..<stops.count where p <= stops[k].0 {
                from = stops[k - 1]
                to = stops[k]
                break
            }
        }
        let gap: Double = max(to.0 - from.0, 0.0001)
        let u: Double = min(max((p - from.0) / gap, 0), 1)
        let red: Double = from.1.r + (to.1.r - from.1.r) * u
        let green: Double = from.1.g + (to.1.g - from.1.g) * u
        let blue: Double = from.1.b + (to.1.b - from.1.b) * u
        return Color(red: red, green: green, blue: blue)
    }
}

enum ForgeLayout {
    /// How many cards sit in each row of the grid
    static func rows(for count: Int) -> [Int] {
        switch count {
        case 0, 1, 2: return [max(count, 1)]
        case 3: return [3]
        case 4: return [2, 2]
        case 5: return [3, 2]
        case 6: return [3, 3]
        case 7: return [2, 3, 2]
        case 8: return [3, 2, 3]
        default:
            // more than 8: rows of up to 4, the fuller rows first
            let rowCount: Int = (count + 3) / 4
            let base: Int = count / rowCount
            let extra: Int = count % rowCount
            return (0..<rowCount).map { $0 < extra ? base + 1 : base }
        }
    }

    /// The most cards the animation lays out; a bigger forge shows its most valuable ones and "+N more"
    static let maxShown = 16

    /// Card size and each card's centre, measured from the middle of the screen
    static func slots(count: Int, in size: CGSize) -> (card: CGSize, points: [CGPoint]) {
        let plan: [Int] = rows(for: count)
        let widest: Int = plan.max() ?? 1
        let gapX: CGFloat = size.width * 0.057
        let gapY: CGFloat = plan.count > 1 ? size.height * 0.052 : 0
        let ratio: CGFloat = 63.0 / 88.0
        let fit: CGFloat = (size.width - 16 - gapX * CGFloat(widest - 1)) / CGFloat(widest)
        var w: CGFloat = min(fit, size.width * 0.42)
        var h: CGFloat = w / ratio
        let room: CGFloat = size.height * 0.68 - gapY * CGFloat(plan.count - 1)
        let tallest: CGFloat = room / CGFloat(plan.count)
        if h > tallest {
            h = tallest
            w = h * ratio
        }
        let total: CGFloat = h * CGFloat(plan.count) + gapY * CGFloat(plan.count - 1)
        var points: [CGPoint] = []
        for (r, n) in plan.enumerated() {
            let y: CGFloat = -total / 2 + h / 2 + CGFloat(r) * (h + gapY) - size.height * 0.03
            let rowWidth: CGFloat = w * CGFloat(n) + gapX * CGFloat(n - 1)
            for c in 0..<n {
                let x: CGFloat = -rowWidth / 2 + w / 2 + CGFloat(c) * (w + gapX)
                points.append(CGPoint(x: x, y: y))
            }
        }
        return (CGSize(width: w, height: h), points)
    }
}

/// Where one card is, how big, and how far it has turned, at a moment of the vortex
struct ForgePose {
    var x: Double = 0
    var y: Double = 0
    var scale: Double = 1
    var flip: Double = 0
    var spin: Double = 0
    var showFace: Bool = true

    static func at(index i: Int, slot: CGPoint, t: Double, reach: Double) -> ForgePose {
        var pose = ForgePose()
        let sx = Double(slot.x)
        let sy = Double(slot.y)
        pose.x = sx
        pose.y = sy
        if t < 0 { return pose }

        // 1) each card turns over on the spot into a neon chip, one after another, and keeps turning
        let delay: Double = 0.055 * Double(i)
        let since: Double = max(t - delay, 0)
        let turn: Double = min(since / 0.3, 1)
        pose.showFace = turn < 0.5
        pose.flip = turn * 180 + max(since - 0.3, 0) * 500

        // 2) then it lifts off onto a wide orbit, shrinking fast, and spirals into the middle
        let lift: Double = 0.5 + 0.02 * Double(i)
        let span: Double = max(ForgeTiming.vortex - lift, 0.2)
        let p: Double = min(max((t - lift) / span, 0), 1)
        if p <= 0 {
            pose.scale = 1 - 0.14 * turn
            return pose
        }
        let r0: Double = sqrt(sx * sx + sy * sy)
        let a0: Double = atan2(sy, sx)
        let orbit: Double = reach * (0.24 + 0.3 * ripUnit(i, 21))
        let out: Double = forgeCurve(p, [(0, 0), (0.23, 1)])
        let closing: Double = forgeCurve(p, [(0.23, 1), (0.48, 0.92), (0.61, 0.75), (0.74, 0.5), (0.87, 0.2), (1, 0)])
        let r: Double = (r0 + (orbit - r0) * out) * closing
        let angle: Double = a0 + 2 * Double.pi * 1.9 * pow(p, 1.35)
        pose.x = cos(angle) * r
        pose.y = sin(angle) * r
        pose.scale = forgeCurve(p, [(0, 0.86), (0.1, 0.46), (0.23, 0.38), (0.35, 0.16), (0.48, 0.1), (0.61, 0.08), (1, 0.05)])
        pose.spin = p * 620 + Double(i) * 37 * min(p * 4, 1)
        return pose
    }
}

// MARK: - Cards in the grid, then in the vortex

/// The bright card back each card turns into
struct NeonChip: View {
    let color: Color

    static let palette: [Color] = [
        Color(hex: 0xff3fc8), Color(hex: 0x8f5bff), Color(hex: 0x2fe07a),
        Color(hex: 0x3da8ff), Color(hex: 0xf5e13a), Color(hex: 0xff8a3a),
    ]

    var body: some View {
        GeometryReader { geo in
            NeonChipFace(color: color, w: geo.size.width)
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .shadow(color: color.opacity(0.9), radius: 10)
    }
}

private struct NeonChipFace: View {
    let color: Color
    let w: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: w * 0.1, style: .continuous).fill(color)
            RoundedRectangle(cornerRadius: w * 0.07, style: .continuous)
                .stroke(Color.white.opacity(0.75), lineWidth: max(1, w * 0.02))
                .padding(w * 0.07)
            Circle()
                .stroke(Color.white.opacity(0.9), lineWidth: max(1, w * 0.035))
                .frame(width: w * 0.4, height: w * 0.4)
            Spark()
                .fill(Color.white.opacity(0.95))
                .frame(width: w * 0.2, height: w * 0.2)
        }
    }
}

private struct ForgeCard: View {
    let pull: PackPull
    let index: Int
    let slot: CGPoint
    let size: CGSize
    let landed: Bool
    let t: Double
    let reach: Double

    var body: some View {
        let pose = ForgePose.at(index: index, slot: slot, t: t, reach: reach)
        let tint: Color = NeonChip.palette[index % NeonChip.palette.count]
        // before it lands, the card waits up and to the right, slightly tilted
        let offX: Double = landed ? 0 : 46
        let offY: Double = landed ? 0 : -64
        let lean: Double = landed ? 0 : 9
        ZStack {
            PullSlabView(pull: pull, compact: size.width < 150)
                .frame(width: size.width, height: size.height)
                .opacity(pose.showFace ? 1 : 0)
            NeonChip(color: tint)
                .frame(width: size.width * 0.9, height: size.height * 0.94)
                .opacity(pose.showFace ? 0 : 1)
        }
        .rotation3DEffect(.degrees(pose.flip), axis: (x: 0.1, y: 1, z: 0), perspective: 0.5)
        .rotationEffect(.degrees(pose.spin + lean))
        .scaleEffect(pose.scale)
        .offset(x: pose.x + offX, y: pose.y + offY)
        .opacity(landed ? 1 : 0)
        .animation(.spring(response: 0.38, dampingFraction: 0.78), value: landed)
    }
}

/// The grid of cards. Once the vortex starts, the same cards fly into it.
struct ForgeCards: View {
    let inputs: [PackPull]
    let card: CGSize
    let points: [CGPoint]
    let landed: Int
    let vortexStart: Date?
    let reach: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: vortexStart == nil)) { context in
            let t: Double = vortexStart.map { context.date.timeIntervalSince($0) } ?? -1
            ZStack {
                if t >= 0 {
                    VortexGlow(t: t)
                    ChipTrails(count: inputs.count, points: points, t: t, reach: Double(reach))
                }
                ForEach(Array(inputs.enumerated()), id: \.element.id) { i, pull in
                    ForgeCard(pull: pull, index: i, slot: points[i], size: card,
                              landed: i < landed, t: t, reach: Double(reach))
                }
                if t > ForgeTiming.vortex - 0.3 {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 13, height: 13)
                        .blur(radius: 3)
                        .shadow(color: Color(hex: 0xc9a2ff), radius: 12)
                }
            }
        }
    }
}

/// The colour wash behind the first half of the vortex: blue, then magenta, orange and olive
struct VortexHaze: View {
    let start: Date

    static let tones: [(Double, ForgeTone)] = [
        (0.25, ForgeTone(0x1c2cff)), (0.5, ForgeTone(0xc21fc4)),
        (0.72, ForgeTone(0xc8701c)), (0.95, ForgeTone(0x8c9c1c)),
    ]

    var body: some View {
        TimelineView(.animation) { context in
            let t: Double = context.date.timeIntervalSince(start)
            let strength: Double = forgeCurve(t, [(0, 0), (0.22, 0.55), (0.8, 0.5), (1.15, 0)])
            let tone: Color = ForgeTone.mix(VortexHaze.tones, at: t)
            Rectangle()
                .fill(RadialGradient(colors: [tone.opacity(strength), tone.opacity(strength * 0.3)],
                                     center: .center, startRadius: 0, endRadius: 520))
        }
        .allowsHitTesting(false)
    }
}

/// Glowing tails behind each chip as it swirls in
struct ChipTrails: View {
    let count: Int
    let points: [CGPoint]
    let t: Double
    let reach: Double

    var body: some View {
        Canvas { ctx, size in
            ctx.blendMode = .plusLighter
            let cx: Double = Double(size.width) / 2
            let cy: Double = Double(size.height) / 2
            for i in 0..<min(count, points.count) {
                let ink: Color = NeonChip.palette[i % NeonChip.palette.count]
                var last: CGPoint? = nil
                for k in 0..<12 {
                    let when: Double = t - Double(k) * 0.025
                    let pose = ForgePose.at(index: i, slot: points[i], t: when, reach: reach)
                    if pose.showFace { break }
                    let here = CGPoint(x: cx + pose.x, y: cy + pose.y)
                    if let last {
                        let fade: Double = 1 - Double(k) / 12
                        FX.streak(&ctx, from: here, to: last, width: 1 + 5 * pose.scale * fade, color: ink, alpha: 0.7 * fade)
                    }
                    last = here
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Gold sparks, thick neon rings that thin out, and confetti swirling behind the chips
struct VortexGlow: View {
    let t: Double

    static let early: [ForgeTone] = [ForgeTone(0xff3fbf), ForgeTone(0x9b4dff), ForgeTone(0xff2fd6)]
    static let middle: [ForgeTone] = [ForgeTone(0xff4d5e), ForgeTone(0xff8a2e)]
    static let late: [ForgeTone] = [ForgeTone(0xc8f03a), ForgeTone(0xff4d5e)]

    var body: some View {
        Canvas { ctx, size in
            let cx: Double = Double(size.width) / 2
            let cy: Double = Double(size.height) / 2
            let w: Double = Double(size.width)
            let h: Double = Double(size.height)
            ctx.blendMode = .plusLighter
            VortexGlow.sparks(&ctx, t: t, cx: cx, cy: cy, w: w, h: h)
            VortexGlow.rings(&ctx, t: t, cx: cx, cy: cy, w: w)
            VortexGlow.confetti(&ctx, t: t, cx: cx, cy: cy, w: w)
            VortexGlow.implode(&ctx, t: t, cx: cx, cy: cy, w: w)
        }
        .allowsHitTesting(false)
    }

    /// A curved streak that is thick at its head and thin at its tail
    private static func swoosh(cx: Double, cy: Double, radius: Double, head: Double, sweep: Double, width: Double) -> Path {
        let steps = 48
        var outer: [CGPoint] = []
        var inner: [CGPoint] = []
        for s in 0...steps {
            let f: Double = Double(s) / Double(steps)
            let a: Double = head - sweep * f
            let half: Double = max(width * pow(1 - f, 0.8), 0.7) / 2
            outer.append(CGPoint(x: cx + cos(a) * (radius + half), y: cy + sin(a) * (radius + half)))
            inner.append(CGPoint(x: cx + cos(a) * (radius - half), y: cy + sin(a) * (radius - half)))
        }
        var path = Path()
        path.move(to: outer[0])
        for point in outer.dropFirst() { path.addLine(to: point) }
        for point in inner.reversed() { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }

    private static func rings(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double) {
        let p: Double = min(max(t / ForgeTiming.vortex, 0), 1)
        var soft = ctx
        soft.addFilter(.blur(radius: 9))
        // big rings that reach past the edges of the screen
        for k in 0..<7 {
            let begin: Double = 0.3 + 0.035 * Double(k)
            let local: Double = (p - begin) / (0.93 - begin)
            if local <= 0 || local >= 1 { continue }
            let alpha: Double = pow(sin(local * Double.pi), 0.6)
            let radius: Double = w * (0.46 + 0.075 * Double(k))
            let width: Double = 1.4 + 13 * pow(1 - local, 1.6)
            let sweep: Double = min(2 * Double.pi, Double.pi * (0.7 + 2.4 * local))
            let head: Double = Double(k) * 1.9 + t * (3.2 + 0.35 * Double(k))
            let stops: [(Double, ForgeTone)] = [
                (0.35, early[k % early.count]), (0.65, middle[k % middle.count]), (0.9, late[k % late.count]),
            ]
            let ink: Color = ForgeTone.mix(stops, at: local)
            let shape: Path = swoosh(cx: cx, cy: cy, radius: radius, head: head, sweep: sweep, width: width)
            soft.fill(shape, with: .color(ink.opacity(0.7 * alpha)))
            ctx.fill(shape, with: .color(ink.opacity(alpha)))
        }
        // the small ring in the middle
        let local: Double = (p - 0.42) / 0.46
        if local > 0 && local < 1 {
            let alpha: Double = pow(sin(local * Double.pi), 0.6)
            let radius: Double = w * (0.23 - 0.04 * local)
            let width: Double = 1.6 + 12 * pow(1 - local, 1.4)
            let sweep: Double = min(2 * Double.pi, Double.pi * (1 + 3 * local))
            let stops: [(Double, ForgeTone)] = [
                (0.2, ForgeTone(0xff3fbf)), (0.55, ForgeTone(0xff7a2e)), (0.85, ForgeTone(0xf0d83a)),
            ]
            let ink: Color = ForgeTone.mix(stops, at: local)
            let shape: Path = swoosh(cx: cx, cy: cy, radius: radius, head: t * 5, sweep: sweep, width: width)
            soft.fill(shape, with: .color(ink.opacity(0.7 * alpha)))
            ctx.fill(shape, with: .color(ink.opacity(alpha)))
        }
    }

    private static func sparks(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double, h: Double) {
        let level: Double = forgeCurve(t, [(0.05, 0), (0.3, 1), (0.9, 1), (1.4, 0)])
        if level <= 0 { return }
        let gold = Color(hex: 0xffb62e)
        for i in 0..<110 {
            let x: Double = cx + (ripUnit(i, 81) - 0.5) * w * 1.05 + sin(t * 2 + Double(i)) * 6
            let y: Double = cy + (ripUnit(i, 82) - 0.5) * h * 0.95 - t * (12 + ripUnit(i, 83) * 40)
            let r: Double = 0.8 + ripUnit(i, 84) * 2.2
            let twinkle: Double = 0.35 + 0.65 * abs(sin(t * 7 + Double(i) * 1.7))
            let alpha: Double = level * twinkle
            FX.glow(&ctx, x: x, y: y, radius: r * 3.4, color: gold, alpha: alpha, core: 0.45)
            if i % 9 == 0 {
                FX.star(&ctx, x: x, y: y, size: r * 1.6 * twinkle, spin: t, color: gold, alpha: alpha * 0.8)
            }
        }
    }

    /// Light being sucked into the middle just before the cover bursts out
    private static func implode(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double) {
        let begin: Double = ForgeTiming.vortex * 0.62
        let end: Double = ForgeTiming.vortex + 0.1
        if t < begin || t > end { return }
        for i in 0..<70 {
            let born: Double = begin + ripUnit(i, 131) * (end - begin - 0.3)
            let span: Double = 0.28 + ripUnit(i, 132) * 0.2
            let age: Double = t - born
            if age <= 0 || age >= span { continue }
            let u: Double = age / span
            let a: Double = ripUnit(i, 133) * 2 * Double.pi + u * 1.4
            let r0: Double = w * (0.35 + 0.4 * ripUnit(i, 134))
            let r: Double = r0 * pow(1 - u, 2)
            let rb: Double = r0 * pow(1 - max(u - 0.18, 0), 2)
            let ab: Double = a - 0.25
            let ink: Color = NeonChip.palette[i % NeonChip.palette.count]
            FX.streak(&ctx, from: CGPoint(x: cx + cos(ab) * rb, y: cy + sin(ab) * rb),
                      to: CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r),
                      width: 1.4, color: ink, alpha: min(1, u * 3))
        }
        let charge: Double = fxClamp01((t - begin) / (end - begin))
        FX.glow(&ctx, x: cx, y: cy, radius: 30 + 60 * charge, color: Color(hex: 0xc9a2ff), alpha: charge, core: 0.5)
    }

    private static func confetti(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double) {
        let p: Double = min(max(t / ForgeTiming.vortex, 0), 1)
        let level: Double = forgeCurve(p, [(0.28, 0), (0.42, 1), (0.8, 1), (0.95, 0)])
        if level <= 0 { return }
        for i in 0..<46 {
            let orbit: Double = w * (0.18 + ripUnit(i, 111) * 0.62)
            let a: Double = ripUnit(i, 112) * 2 * Double.pi + t * (2.2 + ripUnit(i, 113) * 2.4)
            let x: Double = cx + cos(a) * orbit
            let y: Double = cy + sin(a) * orbit
            let len: Double = 3 + ripUnit(i, 114) * 7
            var path = Path()
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x - sin(a) * len, y: y + cos(a) * len))
            let ink: Color = NeonChip.palette[i % NeonChip.palette.count]
            let alpha: Double = level * (0.5 + 0.5 * ripUnit(i, 115))
            ctx.stroke(path, with: .color(ink.opacity(alpha)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
    }
}

// MARK: - The cover that comes out of the vortex

/// Colour-shifting cover that hides the forged card
struct RainbowCover: View {
    let time: Double
    let corner: CGFloat

    static let colors: [Color] = [
        Color(hex: 0x3d6bff), Color(hex: 0x9b4dff), Color(hex: 0xff4fa8),
        Color(hex: 0xffb13d), Color(hex: 0x5fe07a), Color(hex: 0x35c8ff),
    ]

    var body: some View {
        ZStack {
            LinearGradient(colors: RainbowCover.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                .hueRotation(.degrees(time * 150))
            GeometryReader { geo in
                ChevronPattern()
                    .stroke(Color.white.opacity(0.32), lineWidth: geo.size.width * 0.045)
            }
            GeometryReader { geo in
                Spark()
                    .fill(Color.white.opacity(0.7))
                    .frame(width: geo.size.width * 0.3, height: geo.size.width * 0.3)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(Color.white.opacity(0.5), lineWidth: 1.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// Half of a tilted ring of light around the cover (the back half goes behind it)
private struct LightRing: View {
    let t: Double
    let width: CGFloat
    let front: Bool

    var body: some View {
        let from: CGFloat = front ? 0 : 0.5
        let sweep = AngularGradient(colors: [Color.white, Color(hex: 0xff8fe6), Color(hex: 0xb48bff), Color.white],
                                    center: .center, angle: .degrees(t * 320))
        ZStack {
            Ellipse()
                .trim(from: from, to: from + 0.5)
                .stroke(Color(hex: 0xff4fd8), style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .blur(radius: 9)
                .opacity(0.8)
            Ellipse()
                .trim(from: from, to: from + 0.5)
                .stroke(sweep, style: StrokeStyle(lineWidth: front ? 9 : 6, lineCap: .round))
                .blur(radius: 1.2)
        }
        .frame(width: width, height: width * 0.3)
        .hueRotation(.degrees(t * 110))
        .offset(y: width * 0.16)
    }
}

/// Bright dashes circling the cover
private struct ForgeStreaks: View {
    let t: Double

    static let inks: [Color] = [Color(hex: 0xff5fd8), Color(hex: 0x5fa8ff), Color(hex: 0xffe45f), Color.white]

    var body: some View {
        Canvas { ctx, size in
            let cx: Double = Double(size.width) / 2
            let cy: Double = Double(size.height) / 2
            ctx.blendMode = .plusLighter
            var soft = ctx
            soft.addFilter(.blur(radius: 4))
            for i in 0..<34 {
                let a: Double = ripUnit(i, 31) * 2 * Double.pi + t * (0.9 + ripUnit(i, 32) * 1.6)
                let rx: Double = 120 + ripUnit(i, 33) * 170
                let ry: Double = rx * (0.5 + ripUnit(i, 34) * 0.6)
                let x: Double = cx + cos(a) * rx
                let y: Double = cy + sin(a) * ry
                let dx: Double = -sin(a) * rx
                let dy: Double = cos(a) * ry
                let norm: Double = max(sqrt(dx * dx + dy * dy), 0.001)
                let len: Double = 10 + ripUnit(i, 35) * 26
                let thick: Double = 3 + ripUnit(i, 36) * 3.5
                var path = Path()
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x + dx / norm * len, y: y + dy / norm * len))
                let ink: Color = ForgeStreaks.inks[i % ForgeStreaks.inks.count]
                soft.stroke(path, with: .color(ink.opacity(0.7)), style: StrokeStyle(lineWidth: thick * 2, lineCap: .round))
                ctx.stroke(path, with: .color(ink.opacity(0.95)), style: StrokeStyle(lineWidth: thick, lineCap: .round))
            }
        }
        .frame(width: 520, height: 660)
        .allowsHitTesting(false)
    }
}

/// The cover bursting out of the middle, spinning, then stopping to face you
struct EmergingCover: View {
    let start: Date
    let width: CGFloat
    let aspect: CGFloat

    var body: some View {
        TimelineView(.animation) { context in
            let t: Double = context.date.timeIntervalSince(start)
            EmergingCoverFrame(t: t, width: width, aspect: aspect)
        }
        .allowsHitTesting(false)
    }
}

private struct EmergingCoverFrame: View {
    let t: Double
    let width: CGFloat
    let aspect: CGFloat

    private var progress: Double { min(max(t / ForgeTiming.spin, 0), 1) }
    /// Starts edge-on and makes one and a quarter turns, slowing down, to end facing you
    private var angle: Double { -450 * pow(1 - progress, 2.2) }
    private var grow: Double {
        let g: Double = min(max(t / 0.2, 0), 1)
        return 0.08 + 0.92 * (1 - pow(1 - g, 3))
    }
    /// The big colour glow: strong at first, gone a little before the spin ends
    private var halo: Double { forgeCurve(t, [(0, 0), (0.1, 1), (0.6, 1), (0.9, 0)]) }
    /// The ring and dashes last until the cover has stopped
    private var effects: Double { forgeCurve(t, [(0, 0), (0.1, 1), (0.95, 1), (1.25, 0)]) }
    private var wobble: Double { 4 * sin(t * 5) * (1 - progress) }

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                ctx.blendMode = .plusLighter
                EmergingCoverFrame.burst(&ctx, size: size, t: t, w: Double(width))
            }
            .frame(width: 820, height: 980)
            .allowsHitTesting(false)
            coverStack
        }
    }

    /// The bang when the cover bursts out of the vortex
    static func burst(_ ctx: inout GraphicsContext, size: CGSize, t: Double, w: Double) {
        let cx: Double = Double(size.width) / 2
        let cy: Double = Double(size.height) / 2
        if t < 0.7 {
            let u: Double = fxClamp01(t / 0.6)
            FX.ring(&ctx, x: cx, y: cy, radius: w * (0.2 + 2.2 * (1 - pow(1 - u, 3))), width: 2 + 12 * (1 - u),
                    color: Color(hex: 0xb46bff), alpha: 1.2 * (1 - u))
            FX.ring(&ctx, x: cx, y: cy, radius: w * (0.15 + 1.6 * (1 - pow(1 - u, 2.5))), width: 1 + 4 * (1 - u),
                    color: Color(hex: 0x5fe0ff), alpha: 0.9 * (1 - u))
        }
        var sparks = FXBurst()
        sparks.kind = .spark
        sparks.count = 90
        sparks.seed = 91
        sparks.life = 0.4...0.95
        sparks.speed = 420...1100
        sparks.drag = 3.2
        sparks.gravity = 300
        sparks.size = 1.0...2.4
        sparks.colors = NeonChip.palette + [Color.white, Color.white]
        sparks.tail = 0.05
        sparks.draw(&ctx, t: t, x: cx, y: cy)
        var bits = FXBurst()
        bits.kind = .glow
        bits.count = 40
        bits.seed = 92
        bits.life = 0.8...1.5
        bits.speed = 120...460
        bits.drag = 2.4
        bits.gravity = 120
        bits.size = 1.4...3.2
        bits.colors = NeonChip.palette
        bits.draw(&ctx, t: t, x: cx, y: cy)
    }

    private var coverStack: some View {
        let glow = Color(hex: 0x3d5cff)
        return ZStack {
            Circle()
                .fill(RadialGradient(colors: [glow.opacity(0.9), glow.opacity(0.4), Color.clear],
                                     center: .center, startRadius: 0, endRadius: width * 1.4))
                .frame(width: width * 2.8, height: width * 2.8)
                .hueRotation(.degrees(t * 300))
                .opacity(halo)
            LightRing(t: t, width: width * 1.55, front: false).opacity(effects)
            RainbowCover(time: t, corner: width * 0.06)
                .frame(width: width, height: width / aspect)
                .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
                .rotationEffect(.degrees(wobble))
            LightRing(t: t, width: width * 1.55, front: true).opacity(effects)
            ForgeStreaks(t: t).opacity(effects)
        }
        .scaleEffect(grow)
    }
}

/// Little bright squares that fly off as the cover breaks apart
private struct DissolveSparks: View {
    let progress: Double

    static let inks: [Color] = [Color(hex: 0x6fe6ff), Color.white, Color(hex: 0xfff07a), Color(hex: 0x9fb8ff)]

    var body: some View {
        Canvas { ctx, size in
            let w: Double = Double(size.width)
            let h: Double = Double(size.height)
            ctx.blendMode = .plusLighter
            for i in 0..<44 {
                let along: Double = ripUnit(i, 121)
                let local: Double = (progress - along * 0.85) / 0.4
                if local <= 0 || local >= 1 { continue }
                let side: Double = (ripUnit(i, 122) - 0.5) * 0.9
                let fx: Double = min(max(along + side, 0), 1)
                let fy: Double = min(max(along - side, 0), 1)
                let x: Double = w * (0.19 + 0.62 * fx) + (10 + 60 * ripUnit(i, 123)) * local
                let y: Double = h * (0.81 - 0.62 * fy) - (20 + 70 * ripUnit(i, 124)) * local
                let s: Double = (2.5 + ripUnit(i, 125) * 4) * (1 - 0.5 * local)
                let ink: Color = DissolveSparks.inks[i % DissolveSparks.inks.count]
                let rect = CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s)
                ctx.fill(Path(rect), with: .color(ink.opacity(1 - local)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// The cover breaking apart into blocks to show the forged card
struct ForgeDissolve: View {
    let start: Date
    let coverEpoch: Date
    let width: CGFloat
    let aspect: CGFloat

    var body: some View {
        TimelineView(.animation) { context in
            let raw: Double = context.date.timeIntervalSince(start) / ForgeTiming.dissolve
            let p: Double = min(max(raw, 0), 1.2)
            let age: Double = context.date.timeIntervalSince(coverEpoch)
            ZStack {
                RainbowCover(time: age, corner: width * 0.06)
                    .mask { PixelBlocks(progress: p, glow: false) }
                    .frame(width: width, height: width / aspect)
                PixelBlocks(progress: p, glow: true)
                    .frame(width: width, height: width / aspect)
                DissolveSparks(progress: p)
                    .frame(width: width * 1.6, height: width / aspect * 1.6)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - The effect that matches the card's type

/// Glow and a burst behind the card
struct AuraBack: View {
    let start: Date
    let element: CardElement
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        TimelineView(.animation) { context in
            let t: Double = context.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard t >= 0, t < ForgeTiming.aura else { return }
                let cx: Double = Double(size.width) / 2
                let cy: Double = Double(size.height) / 2
                ctx.blendMode = .plusLighter
                AuraBack.glow(&ctx, t: t, cx: cx, cy: cy, h: Double(height), color: element.color)
                AuraBack.burst(&ctx, t: t, cx: cx, cy: cy, w: Double(width), h: Double(height), color: element.color)
            }
        }
        .frame(width: width * 2.4, height: height * 1.9)
        .allowsHitTesting(false)
    }

    private static func glow(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, h: Double, color: Color) {
        let rise: Double = min(t / 0.18, 1)
        let fall: Double = min(max((1.7 - t) / 0.7, 0), 1)
        let strength: Double = rise * fall
        let reach: Double = h * (0.55 + 0.25 * rise)
        let rect = CGRect(x: cx - reach, y: cy - reach, width: reach * 2, height: reach * 2)
        let shade = Gradient(colors: [color.opacity(0.75 * strength), color.opacity(0.25 * strength), Color.clear])
        ctx.fill(Path(ellipseIn: rect),
                 with: .radialGradient(shade, center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: reach))
    }

    private static func burst(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double, h: Double, color: Color) {
        if t >= 0.7 { return }
        let out: Double = t / 0.7
        for i in 0..<34 {
            let a: Double = ripUnit(i, 41) * 2 * Double.pi
            let far: Double = h * (0.45 + 0.5 * ripUnit(i, 42))
            let r1: Double = w * 0.42 + far * out
            let len: Double = (16 + 26 * ripUnit(i, 43)) * (1 - out)
            var path = Path()
            path.move(to: CGPoint(x: cx + cos(a) * r1, y: cy + sin(a) * r1))
            path.addLine(to: CGPoint(x: cx + cos(a) * (r1 + len), y: cy + sin(a) * (r1 + len)))
            ctx.stroke(path, with: .color(color.opacity(1 - out)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }
}

/// Ribbons of light and floating bits in front of the card
struct AuraFront: View {
    let start: Date
    let element: CardElement
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        TimelineView(.animation) { context in
            let t: Double = context.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard t >= 0, t < ForgeTiming.aura else { return }
                let cx: Double = Double(size.width) / 2
                let cy: Double = Double(size.height) / 2
                let w: Double = Double(width)
                let h: Double = Double(height)
                let color: Color = element.color
                ctx.blendMode = .plusLighter
                AuraFront.ribbons(&ctx, t: t, cx: cx, cy: cy, w: w, h: h, color: color)
                switch element.style {
                case .bubbles:
                    AuraFront.droplets(&ctx, t: t, cx: cx, cy: cy, w: w, h: h, color: color)
                    AuraFront.bubbles(&ctx, t: t, cx: cx, cy: cy, w: w, h: h, color: color)
                case .embers:
                    AuraFront.embers(&ctx, t: t, cx: cx, cy: cy, w: w, h: h, color: color)
                case .leaves:
                    AuraFront.leaves(&ctx, t: t, cx: cx, cy: cy, w: w, h: h, color: color)
                case .bolts:
                    AuraFront.bolts(&ctx, t: t, cx: cx, cy: cy, w: w, h: h, color: color)
                    AuraFront.sparkles(&ctx, t: t, cx: cx, cy: cy, w: w, h: h, color: color)
                case .sparkles:
                    AuraFront.sparkles(&ctx, t: t, cx: cx, cy: cy, w: w, h: h, color: color)
                }
            }
        }
        .frame(width: width * 2.4, height: height * 1.9)
        .allowsHitTesting(false)
    }

    /// Two see-through ribbons that sweep around the card
    private static func ribbons(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double, h: Double, color: Color) {
        let local: Double = (t - 0.15) / 1.0
        if local <= 0 || local >= 1 { return }
        let envelope: Double = sin(local * Double.pi)
        for k in 0..<2 {
            let tilt: Double = k == 0 ? -0.22 : 0.18
            let lift: Double = k == 0 ? -h * 0.16 : h * 0.12
            let rx: Double = w * 0.68
            let ry: Double = h * 0.13
            let head: Double = local * 2 * Double.pi * 1.4 + Double(k) * 2.4
            let sweep: Double = Double.pi * 1.25
            var path = Path()
            for s in 0...36 {
                let a: Double = head - sweep * Double(s) / 36
                let x0: Double = cos(a) * rx
                let y0: Double = sin(a) * ry
                let x: Double = cx + x0 * cos(tilt) - y0 * sin(tilt)
                let y: Double = cy + lift + x0 * sin(tilt) + y0 * cos(tilt)
                if s == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            ctx.stroke(path, with: .color(color.opacity(0.35 * envelope)),
                       style: StrokeStyle(lineWidth: 22, lineCap: .round, lineJoin: .round))
            ctx.stroke(path, with: .color(Color.white.opacity(0.55 * envelope)),
                       style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
        }
    }

    /// Drops of water thrown outward, like a splash
    private static func droplets(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double, h: Double, color: Color) {
        let local: Double = t / 0.85
        if local <= 0 || local >= 1 { return }
        let out: Double = 1 - pow(1 - local, 2)
        let fade: Double = 1 - local
        for i in 0..<32 {
            let a: Double = ripUnit(i, 131) * 2 * Double.pi
            let far: Double = h * (0.22 + 0.45 * ripUnit(i, 132))
            let r: Double = w * 0.48 + far * out
            let x: Double = cx + cos(a) * r
            let y: Double = cy + sin(a) * r * 1.1 + 46 * local * local
            let len: Double = (12 + 24 * ripUnit(i, 133)) * (1 - 0.4 * local)
            let wide: Double = len * 0.42
            let place = CGAffineTransform(translationX: CGFloat(x), y: CGFloat(y)).rotated(by: CGFloat(a))
            let drop = Path(ellipseIn: CGRect(x: -len / 2, y: -wide / 2, width: len, height: wide))
            ctx.fill(drop.applying(place), with: .color(color.opacity(0.8 * fade)))
            let shine = Path(ellipseIn: CGRect(x: -len * 0.1, y: -wide * 0.3, width: len * 0.45, height: wide * 0.3))
            ctx.fill(shine.applying(place), with: .color(Color.white.opacity(0.65 * fade)))
        }
    }

    private static func bubbles(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double, h: Double, color: Color) {
        for i in 0..<28 {
            let born: Double = 0.3 + ripUnit(i, 51) * 0.9
            let life: Double = 0.9 + ripUnit(i, 52) * 0.6
            let local: Double = (t - born) / life
            if local <= 0 || local >= 1 { continue }
            let a: Double = ripUnit(i, 53) * 2 * Double.pi
            let f: Double = 0.95 + ripUnit(i, 54) * 0.4
            let x: Double = cx + cos(a) * w * 0.6 * f + sin(t * 3 + Double(i)) * 4
            let y: Double = cy + sin(a) * h * 0.55 * f - local * (30 + ripUnit(i, 55) * 40)
            let r: Double = 3 + ripUnit(i, 56) * 9
            let alpha: Double = sin(local * Double.pi)
            let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.22 * alpha)))
            ctx.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.8 * alpha)), lineWidth: 1.2)
            let shine = CGRect(x: x - r * 0.45, y: y - r * 0.55, width: r * 0.45, height: r * 0.3)
            ctx.fill(Path(ellipseIn: shine), with: .color(Color.white.opacity(0.7 * alpha)))
        }
    }

    private static func embers(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double, h: Double, color: Color) {
        for i in 0..<44 {
            let born: Double = 0.2 + ripUnit(i, 61) * 1.1
            let life: Double = 0.8 + ripUnit(i, 62) * 0.7
            let local: Double = (t - born) / life
            if local <= 0 || local >= 1 { continue }
            let x: Double = cx + (ripUnit(i, 63) - 0.5) * w * 1.5 + sin(t * 4 + Double(i)) * 6
            let climb: Double = h * 0.9 + ripUnit(i, 64) * 80
            let y: Double = cy + h * 0.5 - local * climb + (ripUnit(i, 65) - 0.5) * 40
            let r: Double = 1.5 + ripUnit(i, 66) * 2.5
            let alpha: Double = sin(local * Double.pi)
            let halo = CGRect(x: x - r * 3, y: y - r * 3, width: r * 6, height: r * 6)
            ctx.fill(Path(ellipseIn: halo), with: .color(color.opacity(0.3 * alpha)))
            let core = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            ctx.fill(Path(ellipseIn: core), with: .color(Color.white.opacity(0.9 * alpha)))
        }
    }

    private static func leaves(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double, h: Double, color: Color) {
        for i in 0..<22 {
            let born: Double = 0.25 + ripUnit(i, 91) * 1.0
            let life: Double = 1.0 + ripUnit(i, 92) * 0.6
            let local: Double = (t - born) / life
            if local <= 0 || local >= 1 { continue }
            let a: Double = ripUnit(i, 93) * 2 * Double.pi
            let f: Double = 1.0 + local * 0.45
            let x: Double = cx + cos(a) * w * 0.62 * f
            let y: Double = cy + sin(a) * h * 0.56 * f + local * 24
            let turn: Double = t * (2 + ripUnit(i, 94) * 3) + Double(i)
            let alpha: Double = sin(local * Double.pi)
            let leaf = Path(ellipseIn: CGRect(x: -7, y: -3.5, width: 14, height: 7))
            let place = CGAffineTransform(translationX: CGFloat(x), y: CGFloat(y)).rotated(by: CGFloat(turn))
            ctx.fill(leaf.applying(place), with: .color(color.opacity(0.9 * alpha)))
        }
    }

    /// Jagged crackles of energy leaping off the card's edge
    private static func bolts(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double, h: Double, color: Color) {
        let local: Double = (t - 0.1) / 1.5
        if local <= 0 || local >= 1 { return }
        let envelope: Double = sin(local * Double.pi)
        let frame: Int = Int(t / 0.09)
        for i in 0..<7 {
            let seed: Int = frame * 13 + i * 7
            let a: Double = ripUnit(seed, 71) * 2 * Double.pi
            var x: Double = cx + cos(a) * w * 0.5
            var y: Double = cy + sin(a) * h * 0.5
            var path = Path()
            path.move(to: CGPoint(x: x, y: y))
            for s in 0..<6 {
                let bend: Double = (ripUnit(seed + s, 72) - 0.5) * 1.3
                let step: Double = 14 + ripUnit(seed + s, 73) * 16
                x += cos(a + bend) * step
                y += sin(a + bend) * step
                path.addLine(to: CGPoint(x: x, y: y))
            }
            ctx.stroke(path, with: .color(color.opacity(0.7 * envelope)),
                       style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            ctx.stroke(path, with: .color(Color.white.opacity(0.9 * envelope)),
                       style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
    }

    private static func sparkles(_ ctx: inout GraphicsContext, t: Double, cx: Double, cy: Double, w: Double, h: Double, color: Color) {
        for i in 0..<26 {
            let born: Double = 0.2 + ripUnit(i, 101) * 1.3
            let local: Double = (t - born) / 0.8
            if local <= 0 || local >= 1 { continue }
            let a: Double = ripUnit(i, 102) * 2 * Double.pi
            let f: Double = 0.95 + ripUnit(i, 103) * 0.45
            let x: Double = cx + cos(a) * w * 0.6 * f
            let y: Double = cy + sin(a) * h * 0.55 * f
            let s: Double = sin(local * Double.pi) * (5 + ripUnit(i, 104) * 9)
            let k: Double = s * 0.15
            var path = Path()
            path.move(to: CGPoint(x: x, y: y - s))
            path.addQuadCurve(to: CGPoint(x: x + s, y: y), control: CGPoint(x: x + k, y: y - k))
            path.addQuadCurve(to: CGPoint(x: x, y: y + s), control: CGPoint(x: x + k, y: y + k))
            path.addQuadCurve(to: CGPoint(x: x - s, y: y), control: CGPoint(x: x - k, y: y + k))
            path.addQuadCurve(to: CGPoint(x: x, y: y - s), control: CGPoint(x: x - k, y: y - k))
            let ink: Color = i % 3 == 0 ? Color.white : color
            ctx.fill(path, with: .color(ink))
        }
    }
}

// MARK: - "FORGED CARD" result

/// The green side of the Sell / Keep bar, with a slanted edge
private struct SlantedSide: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - 16, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private struct ForgedResult: View {
    let pull: PackPull
    let start: Date
    let sold: Bool
    let sellValue: Double
    let cardWidth: CGFloat
    let onSell: () -> Void
    let onKeep: () -> Void

    private var title: String {
        pull.name + (pull.grade.map { " · \(gradeWord($0)) \($0)" } ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 10)
            PullTilt(pull: pull, width: min(cardWidth, 300), entrance: start)
                .padding(.bottom, 20)
            CountUp(target: pull.price, start: start)
                .foregroundColor(Color.white)
                .padding(.top, 18)
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.top, 2)
            Spacer(minLength: 14)
            sellKeep
            Text("Sell gives back 90% (\(money(sellValue)) play money)")
                .font(.system(size: 12))
                .foregroundColor(Theme.soft)
                .padding(.top, 10)
                .padding(.bottom, 12)
        }
        .foregroundColor(Color.white)
        .padding(.horizontal, 16)
    }

    private var topBar: some View {
        VStack(spacing: 2) {
            HStack {
                Button(action: onKeep) {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Color.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                        .overlay(Circle().stroke(Color.white.opacity(0.15), lineWidth: 1))
                }
                .accessibilityLabel("Back")
                Spacer()
            }
            Text("FORGED CARD")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Theme.value)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.12)))
                .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
        }
        .padding(.top, 6)
    }

    private var sellKeep: some View {
        HStack(spacing: 0) {
            Button(action: onSell) {
                Label(sold ? "Sold" : "Sell", systemImage: sold ? "checkmark" : "banknote")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(SlantedSide().fill(Color(hex: 0x17804a)))
            }
            .disabled(sold)
            Button(action: onKeep) {
                Text(sold ? "Done" : "Keep")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 54)
            }
        }
        .foregroundColor(Color.white)
        .background(Color(hex: 0x15171a))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.1), lineWidth: 1))
    }
}

// MARK: - The whole forge animation

enum ForgePhase { case layout, vortex, emerge, hold, dissolve, aura, result }

struct ForgeRitual: View {
    let inputs: [PackPull]
    let result: PackPull
    /// The cards laid out in the animation: all of them, or the most valuable ones in a big forge
    private let shown: [PackPull]
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(inputs: [PackPull], result: PackPull) {
        self.inputs = inputs
        self.result = result
        shown = inputs.count <= ForgeLayout.maxShown ? inputs
            : Array(inputs.sorted { $0.price > $1.price }.prefix(ForgeLayout.maxShown))
    }

    @State private var phase: ForgePhase = .layout
    /// Timers check this number, so old ones stop when the step changes
    @State private var token = 0
    @State private var landed = 0
    @State private var showHint = false
    @State private var vortexStart: Date?
    @State private var coverStart: Date?
    @State private var dissolveStart: Date?
    @State private var auraStart: Date?
    @State private var resultStart = Date()
    @State private var sold = false

    /// The cover and forged card fill about two thirds of the screen's width, like the real thing
    private var cardWidth: CGFloat { min(UIScreen.main.bounds.width * 0.69, 300) }
    private var cardAspect: CGFloat { result.grade == nil ? 63.0 / 88.0 : 0.62 }
    private var cardHeight: CGFloat { cardWidth / cardAspect }
    private var element: CardElement { CardElement(result.element) }
    private var stageScale: CGFloat { UIScreen.main.bounds.height < 740 ? 0.86 : 1 }
    /// Used only by the screenshot step: plays the whole forge by itself
    private var autoRun: Bool { UserDefaults.standard.integer(forKey: "autoForge") > 0 }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                backdrop
                if phase == .layout || phase == .vortex {
                    grid(in: geo.size)
                }
                if phase == .emerge || phase == .hold, let coverStart {
                    EmergingCover(start: coverStart, width: cardWidth, aspect: cardAspect)
                        .scaleEffect(stageScale)
                        .fxShake(coverStart, strength: 5)
                    FXFlash(start: coverStart, color: Color(hex: 0xe8d8ff), peak: 0.45)
                }
                if phase == .dissolve, let dissolveStart {
                    FXFlash(start: dissolveStart, peak: 0.25, length: 0.35)
                }
                if phase == .dissolve || phase == .aura {
                    revealed.scaleEffect(stageScale)
                }
                if phase == .result {
                    ForgedResult(pull: result, start: resultStart, sold: sold,
                                 sellValue: store.sellValue(result), cardWidth: cardWidth,
                                 onSell: { sellNow() }, onKeep: { dismiss() })
                        .transition(.opacity)
                }
                hint
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .contentShape(Rectangle())
        .onTapGesture { tapped() }
        .onAppear { begin() }
    }

    // MARK: Pieces

    @ViewBuilder private var backdrop: some View {
        LinearGradient(colors: [Color(hex: 0x0b0f16), Color(hex: 0x050608)], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        if phase == .vortex, let vortexStart {
            VortexHaze(start: vortexStart).ignoresSafeArea()
        }
        if phase == .result {
            LinearGradient(colors: [Color(hex: 0x2b2e33), Color(hex: 0x131518), Color(hex: 0x0b0c0e)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        } else {
            DustField(color: Color(hex: 0x9fb4ff), count: 36, seed: 70)
        }
    }

    private func grid(in size: CGSize) -> some View {
        let plan = ForgeLayout.slots(count: shown.count, in: size)
        let lowest: CGFloat = plan.points.map { $0.y }.max() ?? 0
        let floor: CGFloat = lowest + plan.card.height / 2 + 24
        return ZStack {
            Ellipse()
                .fill(Color.white.opacity(0.12))
                .frame(width: size.width * 0.7, height: 14)
                .blur(radius: 10)
                .offset(y: floor)
                .opacity(phase == .layout ? 1 : 0)
            if inputs.count > shown.count {
                Text("+\(inputs.count - shown.count) more")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color.white.opacity(0.75))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                    .offset(y: floor + 24)
                    .opacity(phase == .layout && landed >= shown.count ? 1 : 0)
                    .animation(.easeOut(duration: 0.3), value: landed)
            }
            ForgeCards(inputs: shown, card: plan.card, points: plan.points,
                       landed: landed, vortexStart: vortexStart, reach: size.width)
        }
    }

    private var revealed: some View {
        ZStack {
            if let auraStart {
                AuraBack(start: auraStart, element: element, width: cardWidth, height: cardHeight)
            }
            PullSlabView(pull: result)
                .frame(width: cardWidth, height: cardHeight)
            if phase == .dissolve, let dissolveStart, let coverStart {
                ForgeDissolve(start: dissolveStart, coverEpoch: coverStart, width: cardWidth, aspect: cardAspect)
            }
            if let auraStart {
                AuraFront(start: auraStart, element: element, width: cardWidth, height: cardHeight)
            }
        }
    }

    private var hint: some View {
        VStack {
            Spacer()
            if phase == .layout && showHint {
                Text("Tap to forge \(inputs.count) cards")
                    .font(.system(size: 17, weight: .medium))
                    .tracking(0.5)
                    .foregroundColor(Color.white.opacity(0.6))
            }
        }
        .padding(.bottom, 54)
        .allowsHitTesting(false)
    }

    // MARK: Steps

    private func after(_ delay: Double, _ run: Int, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            if run == token { work() }
        }
    }

    /// Cards drop into the grid one by one, then the hint appears
    private func begin() {
        token += 1
        let run = token
        // the swap happens only now, with this screen covering the collection
        store.commitForge(inputs, result: result)
        PictureCache.prefetch(result.largeImages)
        for i in 0..<shown.count {
            after(0.2 + 0.08 * Double(i), run) { landed = i + 1 }
        }
        let ready: Double = 0.2 + 0.08 * Double(shown.count) + 0.5
        after(ready, run) {
            withAnimation(.easeIn(duration: 0.3)) { showHint = true }
        }
        if autoRun {
            after(ready + 2.2, run) { startVortex() }
        }
    }

    private func startVortex() {
        guard phase == .layout, landed >= shown.count else { return }
        if reduceMotion {
            // no swirling or flashing: go straight to the forged card
            showResult()
            return
        }
        token += 1
        let run = token
        showHint = false
        vortexStart = Date()
        SFX.play(.whoosh)
        phase = .vortex
        Haptics.impact(.medium)

        let emergeAt: Double = ForgeTiming.vortex + 0.15
        let holdAt: Double = emergeAt + ForgeTiming.spin
        let dissolveAt: Double = holdAt + ForgeTiming.hold
        let auraAt: Double = dissolveAt + ForgeTiming.dissolve + 0.2

        after(ForgeTiming.vortex * 0.5, run) {
            Haptics.impact(.light)
        }
        after(emergeAt, run) {
            coverStart = Date()
            SFX.play(.rise)
            phase = .emerge
            Haptics.impact(.heavy)
        }
        after(holdAt, run) { phase = .hold }
        after(dissolveAt, run) {
            dissolveStart = Date()
            SFX.play(.reveal)
            phase = .dissolve
            Haptics.impact(.rigid)
        }
        after(auraAt, run) {
            auraStart = Date()
            phase = .aura
            Haptics.notify(.success)
        }
        after(auraAt + ForgeTiming.aura, run) { showResult() }
    }

    private func showResult() {
        guard phase != .result else { return }
        token += 1
        resultStart = Date()
        withAnimation(.easeInOut(duration: 0.35)) { phase = .result }
    }

    private func tapped() {
        if phase == .layout {
            startVortex()
        } else if phase == .aura {
            showResult()
        }
    }

    private func sellNow() {
        SFX.play(.coin)
        guard !sold else { return }
        store.sell(result)
        sold = true
        Haptics.notify(.success)
    }
}
