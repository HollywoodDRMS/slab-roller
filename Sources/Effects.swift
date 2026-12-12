import SwiftUI

// A small particle engine shared by the rip, the forge and the reveal.
// Every particle's position is worked out from the time alone (no stored state),
// so effects are smooth, never drift, and cost nothing when they are not on screen.
// Bright effects draw with "plus lighter" blending, so overlapping light adds up like real glow.

// MARK: - Maths helpers

func fxClamp01(_ x: Double) -> Double { min(max(x, 0), 1) }

func fxLerp(_ a: Double, _ b: Double, _ u: Double) -> Double { a + (b - a) * u }

func fxSmooth(_ x: Double) -> Double {
    let u: Double = fxClamp01(x)
    return u * u * (3 - 2 * u)
}

/// A value inside a range, picked by u (0...1)
func fxPick(_ range: ClosedRange<Double>, _ u: Double) -> Double {
    range.lowerBound + (range.upperBound - range.lowerBound) * u
}

/// How far something has travelled after t seconds: launched at speed v,
/// pulled by gravity g and slowed by air drag k (bigger k = stops sooner)
func fxTravel(_ v: Double, _ g: Double, _ k: Double, _ t: Double) -> Double {
    if k < 0.0001 { return v * t + 0.5 * g * t * t }
    let settle: Double = g / k
    return settle * t + (v - settle) * (1 - exp(-k * t)) / k
}

/// Brightness over a particle's life: snaps on, then fades out smoothly
func fxFade(_ u: Double) -> Double {
    if u <= 0 || u >= 1 { return 0 }
    return min(1, u / 0.07) * pow(1 - u, 1.25)
}

/// A bump that rises and falls between two times
func fxWindow(_ t: Double, _ a: Double, _ b: Double, _ edge: Double) -> Double {
    if t <= a || t >= b { return 0 }
    return min(1, (t - a) / edge) * min(1, (b - t) / edge)
}

// MARK: - Drawing pieces

enum FX {
    /// Soft round glow with a hot white centre
    static func glow(_ ctx: inout GraphicsContext, x: Double, y: Double, radius: Double,
                     color: Color, alpha: Double, core: Double = 0.3) {
        if alpha < 0.004 || radius < 0.2 { return }
        let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
        let stops: [Gradient.Stop] = [
            Gradient.Stop(color: color.opacity(alpha), location: 0),
            Gradient.Stop(color: color.opacity(alpha * 0.42), location: 0.22),
            Gradient.Stop(color: color.opacity(alpha * 0.1), location: 0.55),
            Gradient.Stop(color: color.opacity(0), location: 1),
        ]
        ctx.fill(Path(ellipseIn: rect),
                 with: .radialGradient(Gradient(stops: stops), center: CGPoint(x: x, y: y),
                                       startRadius: 0, endRadius: radius))
        if core > 0 {
            let r: Double = max(radius * core * 0.32, 0.5)
            let dot = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            ctx.fill(Path(ellipseIn: dot), with: .color(Color.white.opacity(min(1, alpha * 1.1))))
        }
    }

    /// A glowing streak from one point to another (sparks, speed lines)
    static func streak(_ ctx: inout GraphicsContext, from a: CGPoint, to b: CGPoint, width: Double,
                       color: Color, alpha: Double) {
        if alpha < 0.004 { return }
        var path = Path()
        path.move(to: a)
        path.addLine(to: b)
        ctx.stroke(path, with: .color(color.opacity(alpha * 0.16)),
                   style: StrokeStyle(lineWidth: width * 4.2, lineCap: .round))
        ctx.stroke(path, with: .color(color.opacity(alpha * 0.45)),
                   style: StrokeStyle(lineWidth: width * 1.9, lineCap: .round))
        ctx.stroke(path, with: .color(Color.white.opacity(alpha * 0.95)),
                   style: StrokeStyle(lineWidth: max(width * 0.55, 0.6), lineCap: .round))
    }

    /// A four-point star with long thin rays, like light catching glitter
    static func star(_ ctx: inout GraphicsContext, x: Double, y: Double, size: Double, spin: Double,
                     color: Color, alpha: Double) {
        if alpha < 0.004 || size < 0.3 { return }
        glow(&ctx, x: x, y: y, radius: size * 1.3, color: color, alpha: alpha * 0.7, core: 0)
        for k in 0..<4 {
            let a: Double = spin + Double(k) * Double.pi / 2
            let long: Double = k % 2 == 0 ? size * 2.2 : size * 1.5
            let thin: Double = size * 0.13
            let tip = CGPoint(x: x + cos(a) * long, y: y + sin(a) * long)
            let left = CGPoint(x: x + cos(a + Double.pi / 2) * thin, y: y + sin(a + Double.pi / 2) * thin)
            let right = CGPoint(x: x + cos(a - Double.pi / 2) * thin, y: y + sin(a - Double.pi / 2) * thin)
            var ray = Path()
            ray.move(to: left)
            ray.addLine(to: tip)
            ray.addLine(to: right)
            ray.closeSubpath()
            ctx.fill(ray, with: .color(color.opacity(alpha)))
        }
        let r: Double = size * 0.28
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                 with: .color(Color.white.opacity(alpha)))
    }

    /// An expanding ring of light (a shockwave)
    static func ring(_ ctx: inout GraphicsContext, x: Double, y: Double, radius: Double, width: Double,
                     color: Color, alpha: Double, squash: Double = 1) {
        if alpha < 0.004 || radius < 0.5 { return }
        let rect = CGRect(x: x - radius, y: y - radius * squash, width: radius * 2, height: radius * 2 * squash)
        let shape = Path(ellipseIn: rect)
        ctx.stroke(shape, with: .color(color.opacity(alpha * 0.18)), lineWidth: width * 3.5)
        ctx.stroke(shape, with: .color(color.opacity(alpha * 0.5)), lineWidth: width * 1.6)
        ctx.stroke(shape, with: .color(Color.white.opacity(alpha * 0.85)), lineWidth: max(width * 0.45, 0.6))
    }

    /// Beams of light fanning out from a point, slowly turning
    static func rays(_ ctx: inout GraphicsContext, x: Double, y: Double, length: Double, count: Int,
                     turn: Double, color: Color, alpha: Double, seed: Int = 0) {
        if alpha < 0.004 { return }
        let centre = CGPoint(x: x, y: y)
        for k in 0..<count {
            let base: Double = Double(k) / Double(count) * 2 * Double.pi
            let jitter: Double = (ripUnit(k, 401 + seed) - 0.5) * 0.35
            let a: Double = base + jitter + turn
            let half: Double = 0.035 + 0.075 * ripUnit(k, 402 + seed)
            let reach: Double = length * (0.65 + 0.35 * ripUnit(k, 403 + seed))
            let shimmer: Double = 0.55 + 0.45 * sin(turn * 3 + Double(k) * 1.7)
            var wedge = Path()
            wedge.move(to: centre)
            wedge.addLine(to: CGPoint(x: x + cos(a - half) * reach, y: y + sin(a - half) * reach))
            wedge.addLine(to: CGPoint(x: x + cos(a + half) * reach, y: y + sin(a + half) * reach))
            wedge.closeSubpath()
            let shade = Gradient(colors: [color.opacity(alpha * shimmer), color.opacity(alpha * shimmer * 0.25), color.opacity(0)])
            ctx.fill(wedge, with: .radialGradient(shade, center: centre, startRadius: 0, endRadius: reach))
        }
    }

    /// A paper confetti piece that flutters as it turns
    static func confetti(_ ctx: inout GraphicsContext, x: Double, y: Double, size: Double, spin: Double,
                         flip: Double, color: Color, alpha: Double) {
        if alpha < 0.004 { return }
        let facing: Double = cos(flip)
        let w: Double = size * max(abs(facing), 0.08)
        let h: Double = size * 0.55
        let piece = Path(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerRadius: 1)
        let place = CGAffineTransform(translationX: CGFloat(x), y: CGFloat(y)).rotated(by: CGFloat(spin))
        let light: Double = 0.55 + 0.45 * abs(facing)
        ctx.fill(piece.applying(place), with: .color(color.opacity(alpha * light)))
        if facing > 0.85 {
            ctx.fill(piece.applying(place), with: .color(Color.white.opacity(alpha * (facing - 0.85) * 3)))
        }
    }

    /// A small turning square (pixel bits)
    static func square(_ ctx: inout GraphicsContext, x: Double, y: Double, size: Double, spin: Double,
                       color: Color, alpha: Double) {
        if alpha < 0.004 { return }
        let piece = Path(CGRect(x: -size / 2, y: -size / 2, width: size, height: size))
        let place = CGAffineTransform(translationX: CGFloat(x), y: CGFloat(y)).rotated(by: CGFloat(spin))
        glow(&ctx, x: x, y: y, radius: size * 2.2, color: color, alpha: alpha * 0.45, core: 0)
        ctx.fill(piece.applying(place), with: .color(color.opacity(alpha)))
    }
}

// MARK: - A burst of particles

/// Describes a burst of particles. Change the numbers to get sparks, glitter, embers, smoke...
struct FXBurst {
    enum Kind { case glow, spark, star, ember, square, confetti }

    var kind: Kind = .glow
    var count: Int = 40
    var seed: Int = 0
    /// When each particle is born, in seconds after the burst starts
    var delay: ClosedRange<Double> = 0...0
    var life: ClosedRange<Double> = 0.6...1.2
    var speed: ClosedRange<Double> = 80...260
    /// Direction in radians: 0 = right, pi/2 = down, -pi/2 = up
    var angle: ClosedRange<Double> = 0...(2 * Double.pi)
    /// Particles start somewhere inside this box (half width, half height)
    var area: CGSize = .zero
    /// Or on a circle of this radius, already flying outward
    var ring: Double = 0
    var gravity: Double = 0
    var drag: Double = 1.4
    var size: ClosedRange<Double> = 1.5...4
    /// Size change over life: -1 shrinks to nothing, 1 doubles
    var grow: Double = -0.4
    var colors: [Color] = [Color.white]
    var core: Double = 0.35
    var flicker: Double = 0
    /// How long a spark's tail is, in seconds of travel
    var tail: Double = 0.035
    var alpha: Double = 1
    /// Sideways wobble, for things that float (embers, bubbles, leaves)
    var wobble: Double = 0
    /// Optional moving birthplace: where a particle born at this time starts (added to x, y)
    var origin: ((Double) -> CGPoint)? = nil

    func draw(_ ctx: inout GraphicsContext, t: Double, x: Double, y: Double, scale: Double = 1) {
        if t < 0 { return }
        for i in 0..<count {
            let n: Int = i + seed * 997
            let born: Double = fxPick(delay, ripUnit(n, 1))
            let span: Double = fxPick(life, ripUnit(n, 2))
            let age: Double = t - born
            if age <= 0 || age >= span { continue }
            let u: Double = age / span
            let a: Double = fxPick(angle, ripUnit(n, 3))
            let v: Double = fxPick(speed, ripUnit(n, 4)) * scale
            var ox: Double = x + (ripUnit(n, 5) * 2 - 1) * Double(area.width)
            var oy: Double = y + (ripUnit(n, 6) * 2 - 1) * Double(area.height)
            if ring > 0 {
                ox += cos(a) * ring * scale
                oy += sin(a) * ring * scale
            }
            if let origin {
                let o: CGPoint = origin(born)
                ox += Double(o.x)
                oy += Double(o.y)
            }
            let vx: Double = cos(a) * v
            let vy: Double = sin(a) * v
            let g: Double = gravity * scale
            let sway: Double = wobble * sin(age * (2 + ripUnit(n, 8) * 3) + ripUnit(n, 9) * 6.28) * scale
            let px: Double = ox + fxTravel(vx, 0, drag, age) + sway
            let py: Double = oy + fxTravel(vy, g, drag, age)
            var bright: Double = alpha * fxFade(u)
            if flicker > 0 {
                bright *= 1 - flicker * (0.5 + 0.5 * sin(age * 38 + Double(i) * 2.3))
            }
            let s: Double = fxPick(size, ripUnit(n, 7)) * scale * max(0, 1 + grow * u)
            let ink: Color = colors[Int(ripUnit(n, 10) * Double(colors.count)) % colors.count]
            switch kind {
            case .glow:
                FX.glow(&ctx, x: px, y: py, radius: s * 3, color: ink, alpha: bright, core: core)
            case .ember:
                FX.glow(&ctx, x: px, y: py, radius: s * 4, color: ink, alpha: bright * 0.6, core: 0)
                FX.glow(&ctx, x: px, y: py, radius: s, color: Color.white, alpha: bright, core: 0)
            case .spark:
                let back: Double = max(age - tail, 0)
                let tx: Double = ox + fxTravel(vx, 0, drag, back) + sway
                let ty: Double = oy + fxTravel(vy, g, drag, back)
                FX.streak(&ctx, from: CGPoint(x: tx, y: ty), to: CGPoint(x: px, y: py), width: s, color: ink, alpha: bright)
            case .star:
                let spin: Double = ripUnit(n, 11) * 1.2 + age * (ripUnit(n, 12) - 0.5) * 2
                FX.star(&ctx, x: px, y: py, size: s * 2.2 * sin(u * Double.pi), spin: spin, color: ink, alpha: bright)
            case .square:
                let spin: Double = ripUnit(n, 11) * 6 + age * (ripUnit(n, 12) - 0.5) * 10
                FX.square(&ctx, x: px, y: py, size: s * 1.6, spin: spin, color: ink, alpha: bright)
            case .confetti:
                let spin: Double = ripUnit(n, 11) * 6 + age * (ripUnit(n, 12) - 0.5) * 7
                let flip: Double = age * (6 + ripUnit(n, 13) * 9) + ripUnit(n, 14) * 6
                FX.confetti(&ctx, x: px, y: py, size: s * 3.2, spin: spin, flip: flip, color: ink,
                            alpha: min(1, alpha * min(1, u / 0.04) * min(1, (1 - u) / 0.25)))
            }
        }
    }
}

// MARK: - Ready-made views

/// A Canvas that redraws every frame with the time since `start`, with additive light
struct FXCanvas: View {
    let start: Date
    var duration: Double = .infinity
    var additive: Bool = true
    let draw: (inout GraphicsContext, CGSize, Double) -> Void

    var body: some View {
        TimelineView(.animation) { context in
            let t: Double = context.date.timeIntervalSince(start)
            Canvas { ctx, size in
                if t < 0 || t > duration { return }
                if additive { ctx.blendMode = .plusLighter }
                draw(&ctx, size, t)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Shakes whatever it is attached to for half a second after `start`
struct FXShake: ViewModifier {
    let start: Date?
    let strength: Double

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: nil, paused: start == nil)) { context in
            let t: Double = start.map { context.date.timeIntervalSince($0) } ?? 9
            let k: Double = (t < 0 || t > 0.6) ? 0 : strength * exp(-t * 8)
            content.offset(x: k * sin(t * 83), y: k * 0.7 * cos(t * 71))
        }
    }
}

extension View {
    func fxShake(_ start: Date?, strength: Double) -> some View {
        modifier(FXShake(start: start, strength: strength))
    }
}

/// A quick full-screen flash of light
struct FXFlash: View {
    let start: Date
    var color: Color = Color.white
    var peak: Double = 0.8
    var length: Double = 0.45

    var body: some View {
        TimelineView(.animation) { context in
            let t: Double = context.date.timeIntervalSince(start)
            let a: Double = t < 0 || t > length ? 0 : peak * min(1, t / 0.04) * pow(1 - t / length, 2)
            color.opacity(a)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Floating specks of light with depth: tiny sharp motes far away, soft blurry discs up close
struct FXBokeh: View {
    var color: Color = Color(hex: 0xffc75a)
    var count: Int = 60
    var seed: Int = 0
    var strength: Double = 1

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { context in
            let t: Double = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                ctx.blendMode = .plusLighter
                FXBokeh.paint(&ctx, size: size, t: t, color: color, count: count, seed: seed, strength: strength)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    static func paint(_ ctx: inout GraphicsContext, size: CGSize, t: Double, color: Color,
                      count: Int, seed: Int, strength: Double) {
        let w: Double = Double(size.width)
        let h: Double = Double(size.height)
        for n in 0..<count {
            let i: Int = n + seed
            // depth 0 = far away (small, sharp, slow), 1 = close (big, soft, faster, fainter)
            let depth: Double = pow(ripUnit(i, 21), 2.2)
            let speed: Double = 4 + depth * 26 + ripUnit(i, 3) * 6
            let phase: Double = ripUnit(i, 5) * 6.283
            let x: Double = ripUnit(i, 1) * (w + 60) - 30 + sin(t * (0.18 + 0.2 * ripUnit(i, 6)) + phase) * (8 + depth * 22)
            var y: Double = ripUnit(i, 2) * (h + 80) - (t * speed).truncatingRemainder(dividingBy: h + 80)
            if y < -40 { y += h + 80 }
            let twinkle: Double = 0.45 + 0.55 * abs(sin(t * (0.5 + ripUnit(i, 7)) + phase))
            if depth > 0.55 {
                let r: Double = 10 + depth * 26
                let a: Double = 0.07 * twinkle * strength
                let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                let shade = Gradient(stops: [
                    Gradient.Stop(color: color.opacity(a), location: 0),
                    Gradient.Stop(color: color.opacity(a * 0.8), location: 0.7),
                    Gradient.Stop(color: color.opacity(0), location: 1),
                ])
                ctx.fill(Path(ellipseIn: rect), with: .radialGradient(shade, center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
            } else {
                let r: Double = 0.6 + depth * 3.2
                FX.glow(&ctx, x: x, y: y, radius: r * 3.2, color: color, alpha: 0.75 * twinkle * strength, core: 0.5)
            }
        }
    }
}
