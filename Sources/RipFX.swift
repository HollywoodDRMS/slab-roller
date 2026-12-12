import SwiftUI

// Particle effects for the pack rip, built on Effects.swift.

private let hotWhite = Color(hex: 0xfff8e6)
private let hotGold = Color(hex: 0xffd27a)
private let hotOrange = Color(hex: 0xff9a3c)
private let hotRed = Color(hex: 0xe8452a)

/// Colour of metal cooling down: white hot, then gold, orange, red
private func heatColor(_ heat: Double) -> Color {
    if heat > 0.75 { return hotWhite }
    if heat > 0.45 { return hotGold }
    if heat > 0.2 { return hotOrange }
    return hotRed
}

// MARK: - The cut across the top of the pack

/// Sparks spraying off the cutting light, a glowing edge that cools behind it,
/// embers drifting up, and a puff of glitter when the top comes off.
struct CutSparks: View {
    let start: Date
    /// Width of the pack being cut
    let width: CGFloat

    static let canvas = CGSize(width: 540, height: 600)
    /// Where the cut line sits inside the canvas
    static let lineY: CGFloat = 360
    static let cutTime: Double = 0.42

    var body: some View {
        FXCanvas(start: start, duration: 2.6) { ctx, size, t in
            CutSparks.paint(&ctx, size: size, t: t, width: Double(width))
        }
        .frame(width: CutSparks.canvas.width, height: CutSparks.canvas.height)
    }

    /// Where the cutting light is at time t (measured from the canvas centre)
    static func headX(_ t: Double, width: Double) -> Double {
        width / 2 - width * min(max(t / cutTime, 0), 1)
    }

    static func paint(_ ctx: inout GraphicsContext, size: CGSize, t: Double, width: Double) {
        let cx: Double = Double(size.width) / 2
        let cy: Double = Double(lineY)
        let w: Double = width

        // the edge left behind glows white hot and cools to red
        let pieces = 48
        for k in 0..<pieces {
            let s0: Double = Double(k) / Double(pieces)
            let s1: Double = Double(k + 1) / Double(pieces)
            let passed: Double = s0 * cutTime
            let age: Double = t - passed
            if age < 0 { continue }
            let heat: Double = exp(-age * 2.6)
            if heat < 0.03 { continue }
            let x0: Double = cx + w / 2 - w * s0
            let x1: Double = cx + w / 2 - w * s1
            FX.streak(&ctx, from: CGPoint(x: x0, y: cy), to: CGPoint(x: x1, y: cy),
                      width: 1.2 + 1.6 * heat, color: heatColor(heat), alpha: min(1, heat * 1.3))
        }

        // the cutting light itself
        if t < cutTime + 0.06 {
            let hx: Double = cx + headX(t, width: w)
            let on: Double = min(1, t / 0.05) * min(1, (cutTime + 0.06 - t) / 0.06)
            FX.glow(&ctx, x: hx, y: cy, radius: 46, color: hotGold, alpha: 0.55 * on, core: 0)
            FX.glow(&ctx, x: hx, y: cy, radius: 16, color: hotWhite, alpha: on, core: 0.6)
            FX.star(&ctx, x: hx, y: cy, size: 11 + 3 * sin(t * 60), spin: 0, color: hotWhite, alpha: on)
        }

        let along: (Double) -> CGPoint = { born in
            CGPoint(x: CutSparks.headX(born, width: w), y: 0)
        }

        // fast sparks thrown up and back as the light moves left
        var sparks = FXBurst()
        sparks.kind = .spark
        sparks.count = 110
        sparks.seed = 1
        sparks.delay = 0...cutTime
        sparks.life = 0.32...0.9
        sparks.speed = 170...560
        sparks.angle = -1.85...(-0.2)
        sparks.gravity = 1150
        sparks.drag = 1.7
        sparks.size = 0.8...1.9
        sparks.grow = -0.3
        sparks.colors = [hotWhite, hotGold, hotGold, hotOrange]
        sparks.tail = 0.032
        sparks.origin = along
        sparks.draw(&ctx, t: t, x: cx, y: cy)

        // a few heavy sparks that fall off the front of the pack
        var drips = FXBurst()
        drips.kind = .spark
        drips.count = 26
        drips.seed = 2
        drips.delay = 0...cutTime
        drips.life = 0.5...1.1
        drips.speed = 40...160
        drips.angle = 0.3...2.8
        drips.gravity = 900
        drips.drag = 0.8
        drips.size = 1.2...2.2
        drips.colors = [hotGold, hotOrange]
        drips.tail = 0.05
        drips.origin = along
        drips.draw(&ctx, t: t, x: cx, y: cy)

        // embers that float up and flicker
        var embers = FXBurst()
        embers.kind = .ember
        embers.count = 34
        embers.seed = 3
        embers.delay = 0...(cutTime + 0.4)
        embers.life = 0.9...2.0
        embers.speed = 20...80
        embers.angle = -2.4...(-0.7)
        embers.gravity = -70
        embers.drag = 1.2
        embers.size = 0.7...1.6
        embers.grow = -0.6
        embers.colors = [hotGold, hotOrange]
        embers.flicker = 0.55
        embers.wobble = 9
        embers.origin = along
        embers.draw(&ctx, t: t, x: cx, y: cy)

        // glitter when the top flies off
        var puff = FXBurst()
        puff.kind = .glow
        puff.count = 40
        puff.seed = 4
        puff.delay = 0.47...0.6
        puff.life = 0.5...1.1
        puff.speed = 50...220
        puff.angle = -2.9...(-0.25)
        puff.area = CGSize(width: w / 2, height: 4)
        puff.gravity = 160
        puff.drag = 2
        puff.size = 0.8...2.2
        puff.colors = [hotWhite, hotGold, Color.white]
        puff.draw(&ctx, t: t, x: cx, y: cy)

        var glints = FXBurst()
        glints.kind = .star
        glints.count = 12
        glints.seed = 5
        glints.delay = 0.48...0.75
        glints.life = 0.4...0.8
        glints.speed = 20...90
        glints.angle = -2.6...(-0.5)
        glints.area = CGSize(width: w / 2, height: 10)
        glints.size = 2...4
        glints.colors = [Color.white, hotGold]
        glints.draw(&ctx, t: t, x: cx, y: cy)
    }
}

// MARK: - The covered card rising out of the pack

/// A column of light from the pack's open top, with glitter streaming up
struct RiseBeam: View {
    let start: Date
    let color: Color

    static let canvas = CGSize(width: 420, height: 760)
    /// Where the pack's mouth sits inside the canvas
    static let mouthY: CGFloat = 560

    var body: some View {
        FXCanvas(start: start, duration: 1.6) { ctx, size, t in
            RiseBeam.paint(&ctx, size: size, t: t, color: color)
        }
        .frame(width: RiseBeam.canvas.width, height: RiseBeam.canvas.height)
    }

    static func paint(_ ctx: inout GraphicsContext, size: CGSize, t: Double, color: Color) {
        let cx: Double = Double(size.width) / 2
        let my: Double = Double(mouthY)
        let on: Double = fxWindow(t, 0, 1.25, 0.18)

        // the beam: wide and soft, with a bright narrow middle
        for layer in 0..<3 {
            let half: Double = [120, 62, 22][layer]
            let a: Double = [0.16, 0.22, 0.32][layer] * on
            let top: Double = my - 520
            var beam = Path()
            beam.move(to: CGPoint(x: cx - half * 0.7, y: my))
            beam.addLine(to: CGPoint(x: cx + half * 0.7, y: my))
            beam.addLine(to: CGPoint(x: cx + half, y: top))
            beam.addLine(to: CGPoint(x: cx - half, y: top))
            beam.closeSubpath()
            let ink: Color = layer == 2 ? Color.white : color
            let shade = Gradient(colors: [ink.opacity(a), ink.opacity(a * 0.5), ink.opacity(0)])
            ctx.fill(beam, with: .linearGradient(shade, startPoint: CGPoint(x: cx, y: my), endPoint: CGPoint(x: cx, y: top)))
        }
        FX.glow(&ctx, x: cx, y: my, radius: 120, color: color, alpha: 0.5 * on, core: 0)
        FX.ring(&ctx, x: cx, y: my, radius: 40 + t * 300, width: max(0.5, 5 - t * 7), color: color,
                alpha: max(0, 1 - t / 0.55), squash: 0.25)

        var stream = FXBurst()
        stream.kind = .glow
        stream.count = 70
        stream.seed = 11
        stream.delay = 0...0.8
        stream.life = 0.5...1.1
        stream.speed = 160...520
        stream.angle = (-Double.pi / 2 - 0.22)...(-Double.pi / 2 + 0.22)
        stream.area = CGSize(width: 80, height: 4)
        stream.gravity = 60
        stream.drag = 1.4
        stream.size = 0.7...2.0
        stream.colors = [color, Color.white, Color.white]
        stream.draw(&ctx, t: t, x: cx, y: my)

        var glints = FXBurst()
        glints.kind = .star
        glints.count = 14
        glints.seed = 12
        glints.delay = 0.05...0.9
        glints.life = 0.4...0.8
        glints.speed = 100...300
        glints.angle = (-Double.pi / 2 - 0.3)...(-Double.pi / 2 + 0.3)
        glints.area = CGSize(width: 70, height: 4)
        glints.drag = 1.8
        glints.size = 1.8...3.6
        glints.colors = [Color.white, color]
        glints.draw(&ctx, t: t, x: cx, y: my)
    }
}

// MARK: - The spinning cover

/// Light orbiting the spinning cover, rays building up as it slows, and a pulse every time
/// the colour changes. Draw one copy behind the cover (front: false) and one in front.
struct SpinAura: View {
    let start: Date
    let speedAt: Date?
    let sequence: [Int]
    let width: CGFloat
    let height: CGFloat
    let front: Bool

    static let canvas = CGSize(width: 760, height: 900)

    /// The moments (in spin time) when the cover turns edge-on and changes colour
    static let changes: [Double] = {
        var list: [Double] = []
        var next = 1
        var t: Double = 0
        while t <= SpinningCover.duration + 0.01 && next <= SpinningCover.halfTurns {
            if SpinningCover.angle(at: t) + 90 >= Double(next) * 180 {
                list.append(t)
                next += 1
            }
            t += 0.004
        }
        return list
    }()

    var body: some View {
        TimelineView(.animation) { context in
            let time: Double = SpinningCover.spinTime(now: context.date, start: start, speedAt: speedAt)
            Canvas { ctx, size in
                ctx.blendMode = .plusLighter
                SpinAura.paint(&ctx, size: size, time: time, sequence: sequence,
                               w: Double(width), h: Double(height), front: front)
            }
        }
        .frame(width: SpinAura.canvas.width, height: SpinAura.canvas.height)
        .allowsHitTesting(false)
    }

    static func paint(_ ctx: inout GraphicsContext, size: CGSize, time: Double, sequence: [Int],
                      w: Double, h: Double, front: Bool) {
        let cx: Double = Double(size.width) / 2
        let cy: Double = Double(size.height) / 2
        let p: Double = fxClamp01(time / SpinningCover.duration)
        let angle: Double = SpinningCover.angle(at: time)
        let face: Int = min(Int((angle + 90) / 180), sequence.count - 1)
        let color: Color = Rarity.color(sequence[face])
        let rarityNow: Double = Double(sequence[face]) / 5

        if !front {
            // a soft glow that breathes with the spin
            let breathe: Double = 0.7 + 0.3 * sin(time * 9)
            FX.glow(&ctx, x: cx, y: cy, radius: w * 1.35, color: color, alpha: 0.38 * breathe, core: 0)
            // rays build up as the cover slows down: something is coming
            let build: Double = fxSmooth((p - 0.45) / 0.55)
            if build > 0 {
                FX.rays(&ctx, x: cx, y: cy, length: 420, count: 18, turn: time * 0.35, color: color,
                        alpha: 0.22 * build * (0.6 + 0.4 * rarityNow), seed: 3)
            }
        }

        // particles riding tilted orbits; they speed up and brake with the cover
        let spinRad: Double = angle * Double.pi / 180
        let ramp: Double = fxClamp01(time / 0.35)
        for i in 0..<56 {
            let rx: Double = w * (0.62 + 0.45 * ripUnit(i, 31))
            let ry: Double = rx * (0.18 + 0.16 * ripUnit(i, 32))
            let tilt: Double = (ripUnit(i, 33) - 0.5) * 0.7
            let lift: Double = (ripUnit(i, 34) - 0.5) * h * 0.8
            let rate: Double = 0.32 + 0.3 * ripUnit(i, 35)
            let theta: Double = ripUnit(i, 36) * 6.283 + spinRad * rate
            let depth: Double = sin(theta)
            if (depth > 0) != front { continue }
            let pos = SpinAura.orbit(theta, rx, ry, tilt, cx, cy + lift)
            let back = SpinAura.orbit(theta - 0.22 * rate, rx, ry, tilt, cx, cy + lift)
            let near: Double = 0.55 + 0.45 * (depth + 1) / 2
            let a: Double = ramp * near * (0.55 + 0.45 * sin(time * 7 + Double(i)))
            FX.streak(&ctx, from: back, to: pos, width: 1.0 + 1.4 * near, color: color, alpha: a)
        }

        // a pulse each time the colour changes
        guard front else { return }
        for (f, at) in changes.enumerated() {
            let age: Double = time - at
            if age < 0 || age > 0.6 { continue }
            let index: Int = min(f + 1, sequence.count - 1)
            let ink: Color = Rarity.color(sequence[index])
            let last: Bool = index == sequence.count - 1
            let strength: Double = last ? 1.4 : 0.8
            FX.ring(&ctx, x: cx, y: cy, radius: w * 0.5 + age * 420, width: max(0.6, 6 * (1 - age / 0.6)),
                    color: ink, alpha: strength * (1 - age / 0.6), squash: 1.2)
            var burst = FXBurst()
            burst.kind = .spark
            burst.count = last ? 34 : 16
            burst.seed = 60 + f
            burst.life = 0.25...0.5
            burst.speed = 260...620
            burst.ring = w * 0.42
            burst.drag = 3.5
            burst.size = 0.9...1.8
            burst.colors = [ink, Color.white]
            burst.draw(&ctx, t: age, x: cx, y: cy)
        }
    }

    static func orbit(_ theta: Double, _ rx: Double, _ ry: Double, _ tilt: Double, _ cx: Double, _ cy: Double) -> CGPoint {
        let ex: Double = cos(theta) * rx
        let ey: Double = sin(theta) * ry
        return CGPoint(x: cx + ex * cos(tilt) - ey * sin(tilt), y: cy + ex * sin(tilt) + ey * cos(tilt))
    }
}

// MARK: - The reveal

/// Behind the card: rays of light and a big glow. Better pulls get more.
struct RevealBack: View {
    let start: Date
    let color: Color
    /// 0 (grey) ... 5 (gold)
    let rarity: Int
    let width: CGFloat

    var body: some View {
        FXCanvas(start: start) { ctx, size, t in
            let cx: Double = Double(size.width) / 2
            let cy: Double = Double(size.height) / 2
            let w: Double = Double(width)
            let r: Double = Double(rarity)
            let rise: Double = fxSmooth(t / 0.45)
            let breathe: Double = 0.8 + 0.2 * sin(t * 2.6)
            FX.glow(&ctx, x: cx, y: cy, radius: w * (1.25 + 0.12 * r), color: color,
                    alpha: (0.3 + 0.06 * r) * rise * breathe, core: 0)
            if rarity >= 1 {
                let strength: Double = (0.08 + 0.05 * r) * rise
                FX.rays(&ctx, x: cx, y: cy, length: w * (1.6 + 0.2 * r), count: 12 + 2 * rarity,
                        turn: t * 0.14, color: color, alpha: strength, seed: 7)
                FX.rays(&ctx, x: cx, y: cy, length: w * (1.3 + 0.15 * r), count: 9 + rarity,
                        turn: -t * 0.09 + 0.4, color: Color.white, alpha: strength * 0.45, seed: 8)
            }
        }
        .frame(width: 900, height: 1100)
    }
}

/// In front of the card: the shockwave, sparks, glitter, and confetti for the best pulls
struct RevealFront: View {
    let start: Date
    let color: Color
    let rarity: Int
    let width: CGFloat
    let height: CGFloat

    static let confettiColors: [Color] = [
        Color(hex: 0xff4d6d), Color(hex: 0xffd21f), Color(hex: 0x35d07f),
        Color(hex: 0x3d8bff), Color(hex: 0xa55bff), Color(hex: 0xff8a3a), Color.white,
    ]

    var body: some View {
        FXCanvas(start: start) { ctx, size, t in
            RevealFront.paint(&ctx, size: size, t: t, color: color, rarity: rarity,
                              w: Double(width), h: Double(height))
        }
        .frame(width: 900, height: 1100)
    }

    static func paint(_ ctx: inout GraphicsContext, size: CGSize, t: Double, color: Color,
                      rarity: Int, w: Double, h: Double) {
        let cx: Double = Double(size.width) / 2
        let cy: Double = Double(size.height) / 2
        let r: Double = Double(rarity)
        let light: Color = color.opacity(1)

        // two shockwaves: the colour, then a thin white one
        if t < 0.8 {
            let u: Double = fxClamp01(t / 0.7)
            let reach: Double = w * (0.45 + (2.1 + 0.25 * r) * (1 - pow(1 - u, 3)))
            FX.ring(&ctx, x: cx, y: cy, radius: reach, width: 2 + 12 * (1 - u), color: color, alpha: 1.2 * (1 - u))
            let v: Double = fxClamp01((t - 0.08) / 0.6)
            if v > 0 {
                let reach2: Double = w * (0.4 + 1.7 * (1 - pow(1 - v, 3)))
                FX.ring(&ctx, x: cx, y: cy, radius: reach2, width: 1 + 4 * (1 - v), color: Color.white, alpha: 0.9 * (1 - v))
            }
        }

        // a flash in the middle
        FX.glow(&ctx, x: cx, y: cy, radius: w * 0.9, color: Color.white, alpha: 0.9 * max(0, 1 - t / 0.35), core: 0)

        // sparks flying out from the card
        var sparks = FXBurst()
        sparks.kind = .spark
        sparks.count = 46 + 22 * rarity
        sparks.seed = 21
        sparks.life = 0.45...1.05
        sparks.speed = 380...(980 + 60 * r)
        sparks.ring = w * 0.32
        sparks.drag = 3.0
        sparks.gravity = 480
        sparks.size = 1.0...2.4
        sparks.colors = [light, Color.white, light]
        sparks.tail = 0.045
        sparks.draw(&ctx, t: t, x: cx, y: cy)

        // slower glowing bits that hang in the air
        var bits = FXBurst()
        bits.kind = .glow
        bits.count = 26 + 10 * rarity
        bits.seed = 22
        bits.life = 0.9...1.8
        bits.speed = 90...420
        bits.ring = w * 0.3
        bits.drag = 2.2
        bits.gravity = 160
        bits.size = 1.2...3.2
        bits.colors = [light, Color.white]
        bits.draw(&ctx, t: t, x: cx, y: cy)

        // glitter twinkling around the card, again and again while it is on screen
        let cycle: Double = 2.6
        let loop: Double = max(t - 0.25, 0)
        let lap: Int = Int(loop / cycle)
        for k in max(lap - 1, 0)...lap {
            var glitter = FXBurst()
            glitter.kind = .star
            glitter.count = 14 + 5 * rarity
            glitter.seed = 30 + k
            glitter.delay = 0...cycle
            glitter.life = 0.6...1.2
            glitter.speed = 4...26
            glitter.angle = (-Double.pi / 2 - 0.6)...(-Double.pi / 2 + 0.6)
            glitter.area = CGSize(width: w * 0.64, height: h * 0.6)
            glitter.gravity = -8
            glitter.size = 1.8...(3.6 + 0.4 * r)
            glitter.colors = [Color.white, light, Color.white]
            glitter.draw(&ctx, t: loop - Double(k) * cycle, x: cx, y: cy)
        }

        // golden embers rising for the very best pulls
        if rarity >= 4 {
            for k in max(lap - 1, 0)...lap {
                var embers = FXBurst()
                embers.kind = .ember
                embers.count = 22
                embers.seed = 50 + k
                embers.delay = 0...cycle
                embers.life = 1.4...2.4
                embers.speed = 30...90
                embers.angle = (-Double.pi / 2 - 0.3)...(-Double.pi / 2 + 0.3)
                embers.area = CGSize(width: w * 0.8, height: h * 0.3)
                embers.gravity = -30
                embers.size = 0.8...1.8
                embers.colors = [Color(hex: 0xffd21f), Color(hex: 0xffb347)]
                embers.flicker = 0.4
                embers.wobble = 12
                embers.draw(&ctx, t: loop - Double(k) * cycle, x: cx, y: cy + h * 0.35)
            }
        }
    }
}

/// Paper confetti for red and gold pulls. Drawn without additive light, so the colours stay solid.
struct RevealConfetti: View {
    let start: Date
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        FXCanvas(start: start, duration: 4.5, additive: false) { ctx, size, t in
            let cx: Double = Double(size.width) / 2
            let cy: Double = Double(size.height) / 2
            var pop = FXBurst()
            pop.kind = .confetti
            pop.count = 110
            pop.seed = 70
            pop.delay = 0...0.12
            pop.life = 2.6...3.8
            pop.speed = 520...1150
            pop.angle = (-Double.pi / 2 - 0.95)...(-Double.pi / 2 + 0.95)
            pop.area = CGSize(width: Double(width) * 0.3, height: Double(height) * 0.15)
            pop.gravity = 640
            pop.drag = 1.9
            pop.size = 2.6...4.6
            pop.colors = RevealFront.confettiColors
            pop.wobble = 22
            pop.draw(&ctx, t: t, x: cx, y: cy)
        }
        .frame(width: 900, height: 1300)
    }
}
