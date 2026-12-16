import SwiftUI

// Holo foil that copies how each kind of card really shines:
// classic holos shine only in the picture box, reverse holos everywhere except the picture,
// full arts have a ridged texture across the whole card, rainbow rares shift through colours,
// gold cards glitter gold, old WOTC holos have a starry sparkle, and so on.
// The foil follows the card's tilt when you hold it, and sweeps by itself everywhere else.

enum HoloStyle: String {
    case none        // commons and uncommons: plain card, just glare
    case vintage     // WOTC-era holo: starlight sparkle in the picture box
    case holo        // modern holo rare: rainbow beams in the picture box
    case reverse     // reverse holo: foil everywhere except the picture
    case fullArt     // V / ex / ultra rare: ridged texture across the whole card
    case illustration // illustration rare: soft glitter over the whole picture
    case special     // special illustration / secret: textured and glittering
    case rainbow     // rainbow rare: strong colour shift
    case gold        // hyper / gold secret: gold glitter
    case radiant     // radiant / amazing: criss-cross lattice

    /// Works out the foil from the card's rarity, name, year and game
    static func of(rarity: String?, name: String, year: Int, onePiece: Bool, price: Double) -> HoloStyle {
        let r: String = (rarity ?? "").lowercased()
        let n: String = name.lowercased()
        if onePiece {
            if n.contains("manga") || r == "sec" || n.contains("wanted poster") { return .gold }
            if n.contains("(sp)") || r == "sp" { return .rainbow }
            if n.contains("parallel") || n.contains("alternate art") || n.contains("textured foil") { return .special }
            if n.contains("jolly roger") || n.contains("full art") { return .fullArt }
            if r == "sr" { return .fullArt }
            if r == "l" { return .holo }
            if r == "r" { return .reverse }
            if r == "tr" { return .rainbow }
            return .none
        }
        if r.isEmpty {
            // older saves have no rarity: guess from the price
            if price >= 60 { return .special }
            if price >= 15 { return .fullArt }
            if price >= 4 { return year < 2003 ? .vintage : .holo }
            return .none
        }
        // 30th Celebration: RGB Mew shines like a rainbow, Futuristic Rares like specials,
        // Classic Collection cards are gold-bordered holos, Pikachu Rares are plain holos
        if r.contains("rgb") { return .rainbow }
        if r.contains("futuristic") { return .special }
        if r.contains("classic collection") { return .gold }
        if r.contains("pikachu rare") { return .holo }
        if r.contains("hyper") || r.contains("gold") { return .gold }
        if r.contains("rainbow") { return .rainbow }
        if r.contains("special illustration") || r.contains("secret") || r.contains("shiny ultra") { return .special }
        if r.contains("radiant") || r.contains("amazing") { return .radiant }
        if r.contains("illustration") || r.contains("trainer gallery") || r.contains("character") || r.contains("shiny") {
            return .illustration
        }
        if r.contains("ultra") || r.contains("full art") || r.contains("double") || r.contains("holo v")
            || r.contains("vmax") || r.contains("vstar") || r.contains("holo ex") || r.contains("holo gx")
            || r.contains("ace spec") { return .fullArt }
        if r.contains("holo") || r.contains("prime") || r.contains("legend") || r.contains("lv.x") || r.contains("star") {
            return year < 2003 ? .vintage : .holo
        }
        if r == "rare" && year < 2003 { return .none }
        return .none
    }

    /// Classic and vintage holos only shine inside the picture box; reverse holos everywhere but there
    var area: HoloArea {
        switch self {
        case .holo, .vintage: return .art
        case .reverse: return .notArt
        default: return .whole
        }
    }
}

enum HoloArea { case art, notArt, whole }

/// Everything needed to draw a card's foil
struct HoloSpec: Equatable {
    var style: HoloStyle
    var year: Int
    var onePiece: Bool

    /// Where the picture box sits on the card, as fractions of its size
    var artBox: CGRect {
        if onePiece { return CGRect(x: 0.05, y: 0.04, width: 0.9, height: 0.6) }
        if year < 2003 { return CGRect(x: 0.105, y: 0.105, width: 0.79, height: 0.385) }
        return CGRect(x: 0.075, y: 0.11, width: 0.85, height: 0.4)
    }

    init(style: HoloStyle, year: Int, onePiece: Bool = false) {
        self.style = style
        self.year = year
        self.onePiece = onePiece
    }

    init(pull: PackPull) {
        style = pull.grade != nil && pull.rarity == nil
            ? (pull.price >= 200 ? .vintage : .none)
            : HoloStyle.of(rarity: pull.rarity, name: pull.name, year: pull.year, onePiece: false, price: pull.price)
        year = pull.year
        onePiece = false
    }

    init(card: OwnedCard) {
        let y: Int = Int((card.setDate ?? "2024").prefix(4)) ?? 2024
        // Japanese rarity names, said the English way
        var rarity: String = card.rarity
        if card.game == "pokemon-jp" {
            switch RarityClass.japanese(card.rarity, name: card.name) {
            case .hyper: rarity = "Hyper Rare"
            case .special: rarity = "Special Illustration Rare"
            case .ultra: rarity = "Ultra Rare"
            case .illustration: rarity = "Illustration Rare"
            case .double: rarity = "Double Rare"
            default: break
            }
        }
        style = HoloStyle.of(rarity: rarity, name: card.name, year: y, onePiece: card.game == "onepiece", price: card.price)
        year = y
        onePiece = card.game == "onepiece"
    }
}

// MARK: - Passing the tilt down to the foil

private struct TiltPoseKey: EnvironmentKey {
    static let defaultValue: TiltPose? = nil
}

private struct HoloSweepKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    /// Set by TiltView so the foil inside a card can follow the tilt
    var tiltPose: TiltPose? {
        get { self[TiltPoseKey.self] }
        set { self[TiltPoseKey.self] = newValue }
    }

    /// Turn on to make every foil inside sweep by itself (the pack reveal)
    var holoSweep: Bool {
        get { self[HoloSweepKey.self] }
        set { self[HoloSweepKey.self] = newValue }
    }
}

// MARK: - The foil

/// Put this on top of a card picture. Inside a TiltView it follows the tilt;
/// elsewhere it sweeps by itself when `sweep` is on, or sits still.
struct HoloOverlay: View {
    let spec: HoloSpec
    var sweep: Bool = false
    @Environment(\.tiltPose) private var tilt
    @Environment(\.holoSweep) private var sweepAll

    var body: some View {
        if spec.style == .none {
            Color.clear
        } else if let tilt {
            HoloFrame(spec: spec, pose: tilt)
        } else if sweep || sweepAll {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { context in
                let t: Double = context.date.timeIntervalSinceReferenceDate
                HoloFrame(spec: spec, pose: TiltPose(yaw: 16 * sin(t * 0.9), pitch: 9 * sin(t * 0.7 + 1)))
            }
        } else {
            HoloFrame(spec: spec, pose: TiltPose(yaw: 8, pitch: -4))
        }
    }
}

/// One frame of foil for a given angle
private struct HoloFrame: View {
    let spec: HoloSpec
    let pose: TiltPose

    var body: some View {
        GeometryReader { geo in
            let size: CGSize = geo.size
            let shift: Double = pose.yaw / 40 + pose.pitch / 70
            ZStack {
                colour(shift: shift)
                texture(size: size)
            }
            .mask(HoloMask(area: spec.style.area, box: spec.artBox))
            .allowsHitTesting(false)
        }
    }

    /// The colour layer: rainbow beams, gold, or a soft wash depending on the style
    @ViewBuilder
    private func colour(shift: Double) -> some View {
        let s = spec.style
        switch s {
        case .gold:
            HoloBands(colors: [Color(hex: 0xfff2b0), Color(hex: 0xd9a11e), Color(hex: 0xfff8d6), Color(hex: 0xb07a10), Color(hex: 0xffe58a)],
                      shift: shift, repeats: 2, angle: 60)
                .blendMode(.overlay)
                .opacity(0.75)
        case .rainbow:
            HoloBands(colors: HoloBands.rainbow, shift: shift, repeats: 2, angle: 125)
                .blendMode(.overlay)
                .opacity(0.6)
        case .holo:
            HoloBands(colors: HoloBands.rainbow, shift: shift * 1.6, repeats: 4, angle: 95)
                .blendMode(.colorDodge)
                .opacity(0.45)
        case .vintage:
            HoloBands(colors: HoloBands.rainbow, shift: shift * 1.3, repeats: 3, angle: 135)
                .blendMode(.colorDodge)
                .opacity(0.38)
        case .reverse:
            HoloBands(colors: HoloBands.rainbow, shift: shift * 1.4, repeats: 3, angle: 110)
                .blendMode(.colorDodge)
                .opacity(0.45)
        case .fullArt, .radiant:
            HoloBands(colors: HoloBands.rainbow, shift: shift * 1.2, repeats: 3, angle: 120)
                .blendMode(.colorDodge)
                .opacity(0.3)
        case .illustration:
            HoloBands(colors: HoloBands.rainbow, shift: shift, repeats: 2, angle: 140)
                .blendMode(.softLight)
                .opacity(0.5)
        case .special:
            HoloBands(colors: HoloBands.rainbow, shift: shift * 1.2, repeats: 3, angle: 130)
                .blendMode(.colorDodge)
                .opacity(0.26)
        case .none:
            Color.clear
        }
    }

    /// The surface texture: sparkles, ridges, lattice
    private func texture(size: CGSize) -> some View {
        Canvas { ctx, canvas in
            ctx.blendMode = .plusLighter
            HoloTexture.paint(&ctx, size: canvas, style: spec.style, pose: pose)
        }
    }
}

/// Repeating bands of colour that slide as the card tilts
private struct HoloBands: View {
    let colors: [Color]
    let shift: Double
    let repeats: Int
    let angle: Double

    private var stops: [Color] {
        var list: [Color] = []
        for _ in 0..<max(repeats, 1) { list += colors }
        list.append(colors[0])
        return list
    }

    static let rainbow: [Color] = [
        Color(hex: 0xff6b9a), Color(hex: 0xffc56b), Color(hex: 0xf4ff7a), Color(hex: 0x7affb0),
        Color(hex: 0x6bd8ff), Color(hex: 0x9a7bff), Color(hex: 0xff6bde),
    ]

    var body: some View {
        GeometryReader { geo in
            let w: CGFloat = geo.size.width
            let h: CGFloat = geo.size.height
            let long: CGFloat = sqrt(w * w + h * h) * 2.2
            let travel: Double = shift.truncatingRemainder(dividingBy: 1)
            LinearGradient(colors: stops, startPoint: .leading, endPoint: .trailing)
                .frame(width: long, height: long)
                .offset(x: CGFloat(travel) * long / CGFloat(max(repeats, 1)))
                .rotationEffect(.degrees(angle))
                .frame(width: w, height: h)
                .clipped()
        }
    }
}

/// Where the foil shows: the picture box, everything but the picture box, or the whole card
private struct HoloMask: View {
    let area: HoloArea
    let box: CGRect

    var body: some View {
        GeometryReader { geo in
            let w: CGFloat = geo.size.width
            let h: CGFloat = geo.size.height
            let rect = CGRect(x: box.minX * w, y: box.minY * h, width: box.width * w, height: box.height * h)
            switch area {
            case .whole:
                Rectangle()
            case .art:
                Path(rect)
            case .notArt:
                Path { p in
                    p.addRect(CGRect(x: 0, y: 0, width: w, height: h))
                    p.addRect(rect)
                }
                .fill(style: FillStyle(eoFill: true))
            }
        }
    }
}

enum HoloTexture {
    static func paint(_ ctx: inout GraphicsContext, size: CGSize, style: HoloStyle, pose: TiltPose) {
        let w: Double = Double(size.width)
        let h: Double = Double(size.height)
        let tilt: Double = pose.yaw / 30 + pose.pitch / 45
        // where the light hits: sparkles near this line shine brightest
        let lightX: Double = w * (0.5 - pose.yaw / 60)
        switch style {
        case .vintage:
            stars(&ctx, w: w, h: h, tilt: tilt, lightX: lightX, count: 150, seed: 11, size: 1.7, strength: 0.9)
        case .holo:
            beams(&ctx, w: w, h: h, tilt: tilt)
            stars(&ctx, w: w, h: h, tilt: tilt, lightX: lightX, count: 40, seed: 12, size: 1.2, strength: 0.6)
        case .reverse:
            dots(&ctx, w: w, h: h, tilt: tilt, lightX: lightX, spacing: 5, strength: 0.32)
        case .fullArt:
            ridges(&ctx, w: w, h: h, tilt: tilt, lightX: lightX, spacing: 4.5, strength: 0.28)
        case .illustration:
            stars(&ctx, w: w, h: h, tilt: tilt, lightX: lightX, count: 90, seed: 13, size: 1.1, strength: 0.55)
        case .special:
            ridges(&ctx, w: w, h: h, tilt: tilt, lightX: lightX, spacing: 5, strength: 0.13)
            stars(&ctx, w: w, h: h, tilt: tilt, lightX: lightX, count: 110, seed: 14, size: 1.3, strength: 0.5)
        case .rainbow:
            ridges(&ctx, w: w, h: h, tilt: tilt, lightX: lightX, spacing: 4, strength: 0.22)
            stars(&ctx, w: w, h: h, tilt: tilt, lightX: lightX, count: 70, seed: 15, size: 1.3, strength: 0.6)
        case .gold:
            stars(&ctx, w: w, h: h, tilt: tilt, lightX: lightX, count: 220, seed: 16, size: 1.3, strength: 0.85,
                  tint: Color(hex: 0xfff0b8))
        case .radiant:
            lattice(&ctx, w: w, h: h, tilt: tilt, lightX: lightX)
        case .none:
            break
        }
    }

    /// Brightness of a spot: strong near the light, twinkling as the card turns
    private static func shine(x: Double, lightX: Double, w: Double, phase: Double, tilt: Double) -> Double {
        let near: Double = exp(-pow((x - lightX) / (w * 0.32), 2))
        let twinkle: Double = 0.5 + 0.5 * sin(phase * 6.283 + tilt * 3)
        return near * twinkle
    }

    /// Tiny four-point glints (vintage starlight, glitter)
    static func stars(_ ctx: inout GraphicsContext, w: Double, h: Double, tilt: Double, lightX: Double, count: Int,
                      seed: Int, size: Double, strength: Double, tint: Color = Color.white) {
        for i in 0..<count {
            let x: Double = ripUnit(i, seed * 10 + 1) * w
            let y: Double = ripUnit(i, seed * 10 + 2) * h
            let a: Double = strength * shine(x: x, lightX: lightX, w: w, phase: ripUnit(i, seed * 10 + 3), tilt: tilt)
            if a < 0.05 { continue }
            let s: Double = size * (0.6 + ripUnit(i, seed * 10 + 4) * 1.4) * (0.6 + a)
            var star = Path()
            star.move(to: CGPoint(x: x - s * 2.2, y: y))
            star.addLine(to: CGPoint(x: x, y: y - s * 0.3))
            star.addLine(to: CGPoint(x: x + s * 2.2, y: y))
            star.addLine(to: CGPoint(x: x, y: y + s * 0.3))
            star.closeSubpath()
            star.move(to: CGPoint(x: x, y: y - s * 2.2))
            star.addLine(to: CGPoint(x: x + s * 0.3, y: y))
            star.addLine(to: CGPoint(x: x, y: y + s * 2.2))
            star.addLine(to: CGPoint(x: x - s * 0.3, y: y))
            star.closeSubpath()
            ctx.fill(star, with: .color(tint.opacity(a)))
        }
    }

    /// The tall soft beams of a modern holo
    static func beams(_ ctx: inout GraphicsContext, w: Double, h: Double, tilt: Double) {
        for k in 0..<9 {
            let base: Double = (Double(k) / 9 + tilt * 0.12).truncatingRemainder(dividingBy: 1)
            let x: Double = (base < 0 ? base + 1 : base) * w * 1.2 - w * 0.1
            let width: Double = w * (0.02 + 0.03 * ripUnit(k, 801))
            let rect = CGRect(x: x - width / 2, y: 0, width: width, height: h)
            let shade = Gradient(colors: [Color.white.opacity(0), Color.white.opacity(0.22), Color.white.opacity(0)])
            ctx.fill(Path(rect), with: .linearGradient(shade, startPoint: CGPoint(x: x - width / 2, y: 0),
                                                       endPoint: CGPoint(x: x + width / 2, y: 0)))
        }
    }

    /// A fine grid of shiny dots (reverse holo texture)
    static func dots(_ ctx: inout GraphicsContext, w: Double, h: Double, tilt: Double, lightX: Double,
                     spacing: Double, strength: Double) {
        var y: Double = 0
        var row = 0
        while y < h {
            var x: Double = row % 2 == 0 ? 0 : spacing / 2
            var col = 0
            while x < w {
                let a: Double = strength * shine(x: x, lightX: lightX, w: w,
                                                 phase: ripUnit(row * 131 + col, 811), tilt: tilt)
                if a > 0.04 {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 0.7, y: y - 0.7, width: 1.4, height: 1.4)),
                             with: .color(Color.white.opacity(a)))
                }
                x += spacing
                col += 1
            }
            y += spacing
            row += 1
        }
    }

    /// Diagonal ridges crossing each other (full art texture)
    static func ridges(_ ctx: inout GraphicsContext, w: Double, h: Double, tilt: Double, lightX: Double,
                       spacing: Double, strength: Double) {
        let band = Gradient(colors: [Color.white.opacity(0), Color.white.opacity(strength), Color.white.opacity(0)])
        let from = CGPoint(x: lightX - w * 0.45, y: 0)
        let to = CGPoint(x: lightX + w * 0.45, y: 0)
        var lines = Path()
        var x: Double = -h
        while x < w + h {
            lines.move(to: CGPoint(x: x, y: 0))
            lines.addLine(to: CGPoint(x: x + h * 0.7, y: h))
            x += spacing
        }
        ctx.stroke(lines, with: .linearGradient(band, startPoint: from, endPoint: to), lineWidth: 0.6)
        var cross = Path()
        x = -h
        while x < w + h {
            cross.move(to: CGPoint(x: x + h * 0.7, y: 0))
            cross.addLine(to: CGPoint(x: x, y: h))
            x += spacing * 1.6
        }
        let shifted = Gradient(colors: [Color.white.opacity(0), Color.white.opacity(strength * 0.6), Color.white.opacity(0)])
        let swing: Double = tilt * w * 0.08
        ctx.stroke(cross, with: .linearGradient(shifted, startPoint: CGPoint(x: from.x + swing, y: 0),
                                                endPoint: CGPoint(x: to.x + swing, y: 0)), lineWidth: 0.5)
    }

    /// A criss-cross diamond lattice (radiant and amazing rares)
    static func lattice(_ ctx: inout GraphicsContext, w: Double, h: Double, tilt: Double, lightX: Double) {
        let step: Double = 9
        var path = Path()
        var x: Double = -h
        while x < w + h {
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x + h, y: h))
            path.move(to: CGPoint(x: x + h, y: 0))
            path.addLine(to: CGPoint(x: x, y: h))
            x += step
        }
        let band = Gradient(colors: [Color.white.opacity(0), Color.white.opacity(0.4), Color.white.opacity(0)])
        ctx.stroke(path, with: .linearGradient(band, startPoint: CGPoint(x: lightX - w * 0.35, y: 0),
                                               endPoint: CGPoint(x: lightX + w * 0.35, y: h * 0.3)), lineWidth: 0.8)
        stars(&ctx, w: w, h: h, tilt: tilt, lightX: lightX, count: 30, seed: 17, size: 1.4, strength: 0.7)
    }
}
