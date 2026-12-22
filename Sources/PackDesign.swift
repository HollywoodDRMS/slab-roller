import SwiftUI

// MARK: - How each tier's pack looks

enum PackPattern { case wedge, lines, facets, chevrons, streaks, hearts }

struct PackStyle {
    let body: [Color]          // foil colours, top-left to bottom-right
    let accent: Color          // crimps, emblem glow, tier word
    let pattern: PackPattern
    let button: [Color]        // buy button gradient (top, bottom)
    let lightFoil: Bool        // pale foils get darker text shadows

    /// The colour of a pack by its name ("Gold Pack"), for cards that came out of it
    static func accent(named name: String) -> Color {
        Packs.tiers.first { $0.name == name }.map { of($0).accent } ?? Theme.accent
    }

    static func of(_ tier: PackTier) -> PackStyle {
        switch tier.id {
        case "starter":
            return PackStyle(body: [Color(hex: 0x232326), Color(hex: 0x111113), Color(hex: 0x1b1b1e)], accent: Color(hex: 0xf26a1b),
                             pattern: .wedge, button: [Color(hex: 0xff6a1f), Color(hex: 0xe8470e)], lightFoil: false)
        case "select":
            return PackStyle(body: [Color(hex: 0x1d1d20), Color(hex: 0x0c0c0d), Color(hex: 0x19191b)], accent: Color(hex: 0xf26a1b),
                             pattern: .lines, button: [Color(hex: 0xff6a1f), Color(hex: 0xe8470e)], lightFoil: false)
        case "basic":
            return PackStyle(body: [Color(hex: 0xf59a4a), Color(hex: 0xb8461a), Color(hex: 0xe8742a)], accent: Color(hex: 0xff9a4a),
                             pattern: .facets, button: [Color(hex: 0xff6a1f), Color(hex: 0xe8470e)], lightFoil: false)
        case "signature":
            return PackStyle(body: [Color(hex: 0x2a1a12), Color(hex: 0x0e0a08), Color(hex: 0x1f140e)], accent: Color(hex: 0xf2742a),
                             pattern: .chevrons, button: [Color(hex: 0xff6a1f), Color(hex: 0xe8470e)], lightFoil: false)
        case "bronze":
            return PackStyle(body: [Color(hex: 0xc98256), Color(hex: 0x5a2a14), Color(hex: 0xa65a34)], accent: Color(hex: 0xe09a6c),
                             pattern: .chevrons, button: [Color(hex: 0x7a3b22), Color(hex: 0x4a1f10)], lightFoil: false)
        case "silver":
            return PackStyle(body: [Color(hex: 0xe4e8ec), Color(hex: 0x6f7780), Color(hex: 0xb9c0c8)], accent: Color(hex: 0xd5dbe2),
                             pattern: .facets, button: [Color(hex: 0x56616e), Color(hex: 0x2c333c)], lightFoil: true)
        case "gold":
            return PackStyle(body: [Color(hex: 0xf6d870), Color(hex: 0x8a5e0c), Color(hex: 0xe0aa34)], accent: Color(hex: 0xf0c050),
                             pattern: .chevrons, button: [Color(hex: 0x8a6a1c), Color(hex: 0x4a3608)], lightFoil: true)
        case "sapphire":
            return PackStyle(body: [Color(hex: 0x4f86f0), Color(hex: 0x0d2470), Color(hex: 0x2a5bd6)], accent: Color(hex: 0x6f9ef8),
                             pattern: .streaks, button: [Color(hex: 0x2d5fd8), Color(hex: 0x14307e)], lightFoil: false)
        case "amethyst":
            return PackStyle(body: [Color(hex: 0xc07af5), Color(hex: 0x3a0f6e), Color(hex: 0x8a3fd8)], accent: Color(hex: 0xc27af8),
                             pattern: .streaks, button: [Color(hex: 0x8a32d8), Color(hex: 0x4a127e)], lightFoil: false)
        case "ruby":
            return PackStyle(body: [Color(hex: 0xff5a64), Color(hex: 0x5e0810), Color(hex: 0xc8222e)], accent: Color(hex: 0xff5f6a),
                             pattern: .streaks, button: [Color(hex: 0xc8222e), Color(hex: 0x6e0a12)], lightFoil: false)
        case "diamond":
            return PackStyle(body: [Color(hex: 0xffffff), Color(hex: 0x93aec4), Color(hex: 0xdcebf6)], accent: Color(hex: 0xd6e8f6),
                             pattern: .facets, button: [Color(hex: 0x6f8aa6), Color(hex: 0x3b4f66)], lightFoil: true)
        case "grail":
            return PackStyle(body: [Color(hex: 0xfff1b8), Color(hex: 0x3a2a05), Color(hex: 0xd9a72a)], accent: Color(hex: 0xffd86a),
                             pattern: .facets, button: [Color(hex: 0xc9971c), Color(hex: 0x6a4c08)], lightFoil: true)
        case "wife":
            return PackStyle(body: [Color(hex: 0xffb8dc), Color(hex: 0xb0135a), Color(hex: 0xff6fb5)], accent: Color(hex: 0xff9fd0),
                             pattern: .hearts, button: [Color(hex: 0xff5fa8), Color(hex: 0xc2185b)], lightFoil: false)
        case "master":
            return PackStyle(body: [Color(hex: 0xc4515d), Color(hex: 0x2a0a0e), Color(hex: 0x8e3540)], accent: Color(hex: 0xd46b76),
                             pattern: .chevrons, button: [Color(hex: 0x8e3540), Color(hex: 0x3e1016)], lightFoil: false)
        default: // grandmaster
            return PackStyle(body: [Color(hex: 0x3fe0a3), Color(hex: 0x04281c), Color(hex: 0x1fae7a)], accent: Color(hex: 0x4ff0b5),
                             pattern: .streaks, button: [Color(hex: 0x15936a), Color(hex: 0x064a34)], lightFoil: false)
        }
    }
}

// MARK: - The pack itself

/// A foil pack: ribbed crimps top and bottom, a patterned foil body,
/// our wordmark, an emblem, and the tier name at the bottom.
struct PackArt: View {
    let tier: PackTier
    var shine = true

    var body: some View {
        GeometryReader { geo in
            PackLayers(tier: tier, style: PackStyle.of(tier), shine: shine,
                       w: geo.size.width, h: geo.size.height)
        }
        .aspectRatio(0.64, contentMode: .fit)
    }
}

private struct PackLayers: View {
    let tier: PackTier
    let style: PackStyle
    let shine: Bool
    let w: CGFloat
    let h: CGFloat

    private var crimp: CGFloat { h * 0.075 }

    var body: some View {
        ZStack {
            FoilBody(style: style, seed: tier.id.count, shine: shine)
                .padding(.horizontal, w * 0.025)
                .padding(.vertical, crimp * 0.8)
            PackPrint(tier: tier, style: style, w: w, h: h, crimp: crimp)
            VStack(spacing: 0) {
                CrimpStrip(accent: style.accent).frame(height: crimp)
                Spacer(minLength: 0)
                CrimpStrip(accent: style.accent).frame(height: crimp)
            }
        }
        .frame(width: w, height: h)
    }
}

private struct FoilBody: View {
    let style: PackStyle
    let seed: Int
    let shine: Bool

    var body: some View {
        ZStack {
            LinearGradient(colors: style.body, startPoint: .topLeading, endPoint: .bottomTrailing)
            PatternLayer(pattern: style.pattern, accent: style.accent, seed: seed)
            // soft edge shading so it reads as a pillow pouch
            LinearGradient(colors: [Color.black.opacity(0.35), Color.clear, Color.clear, Color.black.opacity(0.4)],
                           startPoint: .leading, endPoint: .trailing)
            if shine { SheenLayer() }
        }
        .clipped()
    }
}

private struct PackPrint: View {
    let tier: PackTier
    let style: PackStyle
    let w: CGFloat
    let h: CGFloat
    let crimp: CGFloat

    private var tierWord: String { tier.name.replacingOccurrences(of: " Pack", with: "").uppercased() }
    private var labelInk: Color { style.lightFoil ? Color(hex: 0x111111) : Color.white }
    private var wordInk: Color { style.lightFoil ? Color(hex: 0x111111) : style.accent }
    private var labelBack: Color { style.lightFoil ? Color.white.opacity(0.65) : Color.black.opacity(0.45) }

    var body: some View {
        VStack(spacing: 0) {
            topTag
                .padding(.top, crimp + h * 0.05)
            Spacer(minLength: 0)
            wordmark
            PackEmblem(accent: style.accent, heart: tier.wife)
                .frame(width: w * 0.34, height: w * 0.34)
                .padding(.top, h * 0.035)
            Spacer(minLength: 0)
            tierLabel
                .padding(.bottom, crimp + h * 0.045)
        }
    }

    private var topTag: some View {
        HStack(spacing: w * 0.02) {
            SlabGlyph().fill(Color.white).frame(width: w * 0.05, height: w * 0.07)
            Text("GRADED")
                .font(.system(size: w * 0.035, weight: .heavy))
                .tracking(1)
                .foregroundColor(Color.black.opacity(0.85))
                .padding(.horizontal, w * 0.025)
                .padding(.vertical, w * 0.006)
                .background(Capsule().fill(style.accent))
        }
    }

    private var wordmark: some View {
        let ink = LinearGradient(colors: [Color.white, Color(white: 0.82)], startPoint: .top, endPoint: .bottom)
        let shadowAlpha: Double = style.lightFoil ? 0.55 : 0.4
        return Text("SLAB ROLLER")
            .font(.system(size: w * 0.105, weight: .black))
            .fontWidth(.expanded)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(ink)
            .shadow(color: Color.black.opacity(shadowAlpha), radius: w * 0.012, x: 0, y: w * 0.006)
            .padding(.horizontal, w * 0.07)
    }

    private var tierLabel: some View {
        let word = Text(tierWord + " ").foregroundColor(wordInk)
        let pack = Text("PACK").foregroundColor(labelInk)
        return (word + pack)
            .font(.system(size: w * 0.05, weight: .heavy))
            .tracking(2)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, w * 0.05)
            .padding(.vertical, w * 0.012)
            .background(Capsule().fill(labelBack))
    }
}

/// Our own emblem: a ring with a four-point spark
struct PackEmblem: View {
    let accent: Color
    var heart = false

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width
            ZStack {
                Circle().fill(Color.black.opacity(0.55))
                Circle().stroke(.white, lineWidth: s * 0.09)
                Circle().stroke(accent.opacity(0.9), lineWidth: s * 0.03).padding(s * 0.15)
                if heart {
                    Image(systemName: "heart.fill").resizable().scaledToFit()
                        .foregroundStyle(.white).padding(s * 0.29)
                        .shadow(color: accent, radius: s * 0.08)
                } else {
                    Spark().fill(.white).padding(s * 0.27)
                        .shadow(color: accent, radius: s * 0.08)
                }
            }
            .shadow(color: accent.opacity(0.6), radius: s * 0.12)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct Spark: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY)
        let a = r.width / 2, b = r.width * 0.12
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - a))
        p.addQuadCurve(to: CGPoint(x: c.x + a, y: c.y), control: CGPoint(x: c.x + b, y: c.y - b))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + a), control: CGPoint(x: c.x + b, y: c.y + b))
        p.addQuadCurve(to: CGPoint(x: c.x - a, y: c.y), control: CGPoint(x: c.x - b, y: c.y + b))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - a), control: CGPoint(x: c.x - b, y: c.y - b))
        return p
    }
}

/// Tiny slab outline used in the top tag
struct SlabGlyph: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(roundedRect: r, cornerRadius: r.width * 0.18)
        p.addRect(CGRect(x: r.minX + r.width * 0.18, y: r.minY + r.height * 0.12, width: r.width * 0.64, height: r.height * 0.16))
        p.addRect(CGRect(x: r.minX + r.width * 0.18, y: r.minY + r.height * 0.36, width: r.width * 0.64, height: r.height * 0.5))
        return p
    }
}

/// Metal crimp with fine vertical ribs
struct CrimpStrip: View {
    let accent: Color

    var body: some View {
        Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            ctx.fill(Path(rect), with: .linearGradient(
                Gradient(colors: [accent.opacity(0.75), accent, accent.opacity(0.55)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            var x: CGFloat = 0
            let step = max(2, size.width / 70)
            while x < size.width {
                ctx.fill(Path(CGRect(x: x, y: 0, width: step * 0.45, height: size.height)), with: .color(.black.opacity(0.28)))
                x += step
            }
            // bright lip on the inner edge
            ctx.fill(Path(CGRect(x: 0, y: size.height * 0.42, width: size.width, height: size.height * 0.12)),
                     with: .color(.white.opacity(0.18)))
        }
    }
}

/// The printed pattern on each foil
struct PatternLayer: View {
    let pattern: PackPattern
    let accent: Color
    let seed: Int

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            var s = UInt64(seed * 9973 + 17)
            func rnd() -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(s >> 33) / CGFloat(UInt32.max) }

            switch pattern {
            case .wedge:
                var p = Path()
                p.move(to: CGPoint(x: 0, y: h * 0.66))
                p.addLine(to: CGPoint(x: w, y: h * 0.5))
                p.addLine(to: CGPoint(x: w, y: h))
                p.addLine(to: CGPoint(x: 0, y: h))
                p.closeSubpath()
                ctx.fill(p, with: .linearGradient(Gradient(colors: [accent, accent.opacity(0.75)]),
                                                  startPoint: CGPoint(x: 0, y: h * 0.5), endPoint: CGPoint(x: w, y: h)))
                ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: h * 0.66)); $0.addLine(to: CGPoint(x: w, y: h * 0.5)) },
                           with: .color(.white.opacity(0.35)), lineWidth: 1.5)
            case .lines:
                var x = -h
                while x < w {
                    ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: h)); $0.addLine(to: CGPoint(x: x + h * 0.7, y: 0)) },
                               with: .color(.white.opacity(0.05)), lineWidth: 1)
                    x += w / 9
                }
                ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: h * 0.78)); $0.addLine(to: CGPoint(x: w, y: h * 0.7)) },
                           with: .color(accent.opacity(0.9)), lineWidth: 2)
            case .facets:
                for _ in 0..<26 {
                    let cx = rnd() * w, cy = rnd() * h, r = (0.18 + rnd() * 0.3) * w
                    var p = Path()
                    p.move(to: CGPoint(x: cx, y: cy - r))
                    p.addLine(to: CGPoint(x: cx + r * (0.4 + rnd()), y: cy + r * rnd()))
                    p.addLine(to: CGPoint(x: cx - r * (0.4 + rnd()), y: cy + r * (0.3 + rnd())))
                    p.closeSubpath()
                    let light = rnd() > 0.5
                    ctx.fill(p, with: .color(light ? .white.opacity(0.06 + rnd() * 0.12) : .black.opacity(0.05 + rnd() * 0.12)))
                }
            case .chevrons:
                var glow = ctx
                glow.addFilter(.blur(radius: 3))
                for i in 0..<5 {
                    let y = h * (0.18 + CGFloat(i) * 0.17)
                    let path = Path {
                        $0.move(to: CGPoint(x: -w * 0.1, y: y - h * 0.12))
                        $0.addLine(to: CGPoint(x: w * 0.5, y: y + h * 0.06))
                        $0.addLine(to: CGPoint(x: w * 1.1, y: y - h * 0.12))
                    }
                    let alpha = 0.18 + Double(i % 2) * 0.22
                    glow.stroke(path, with: .color(accent.opacity(alpha)), lineWidth: 5)
                    ctx.stroke(path, with: .color(accent.opacity(alpha + 0.2)), lineWidth: 1.4)
                }
            case .hearts:
                // scattered hearts, big soft ones behind and small bright ones on top
                func heart(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: y + r * 0.9))
                    p.addCurve(to: CGPoint(x: x - r, y: y - r * 0.25),
                               control1: CGPoint(x: x - r * 0.15, y: y + r * 0.55), control2: CGPoint(x: x - r, y: y + r * 0.25))
                    p.addCurve(to: CGPoint(x: x, y: y - r * 0.45),
                               control1: CGPoint(x: x - r, y: y - r * 0.95), control2: CGPoint(x: x - r * 0.05, y: y - r * 0.95))
                    p.addCurve(to: CGPoint(x: x + r, y: y - r * 0.25),
                               control1: CGPoint(x: x + r * 0.05, y: y - r * 0.95), control2: CGPoint(x: x + r, y: y - r * 0.95))
                    p.addCurve(to: CGPoint(x: x, y: y + r * 0.9),
                               control1: CGPoint(x: x + r, y: y + r * 0.25), control2: CGPoint(x: x + r * 0.15, y: y + r * 0.55))
                    p.closeSubpath()
                    return p
                }
                var soft = ctx
                soft.addFilter(.blur(radius: 4))
                for _ in 0..<7 {
                    soft.fill(heart(rnd() * w, rnd() * h, (0.12 + rnd() * 0.12) * w), with: .color(.white.opacity(0.1 + rnd() * 0.1)))
                }
                for _ in 0..<22 {
                    let r = (0.025 + rnd() * 0.05) * w
                    let path = heart(rnd() * w, rnd() * h, r)
                    if rnd() > 0.4 {
                        ctx.fill(path, with: .color(.white.opacity(0.18 + rnd() * 0.25)))
                    } else {
                        ctx.stroke(path, with: .color(accent.opacity(0.7)), lineWidth: 1.2)
                    }
                }
            case .streaks:
                for _ in 0..<9 {
                    let x = rnd() * w * 1.4 - w * 0.2
                    let width = (0.02 + rnd() * 0.08) * w
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x + width, y: 0))
                    p.addLine(to: CGPoint(x: x + width - h * 0.55, y: h))
                    p.addLine(to: CGPoint(x: x - h * 0.55, y: h))
                    p.closeSubpath()
                    ctx.fill(p, with: .color(rnd() > 0.35 ? .white.opacity(0.05 + rnd() * 0.12) : .black.opacity(0.18)))
                }
            }
        }
    }
}

/// A slow diagonal glint across the foil
struct SheenLayer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var move = false

    var body: some View {
        GeometryReader { geo in
            LinearGradient(colors: [.clear, .white.opacity(0.28), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: geo.size.width * 0.45)
                .rotationEffect(.degrees(20))
                .offset(x: move ? geo.size.width * 1.2 : -geo.size.width * 0.8)
                .blendMode(.screen)
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 2.6).delay(0.6).repeatForever(autoreverses: false)) { move = true }
                }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Carousel with neighbouring packs peeking in

struct PackCarousel: View {
    @Binding var index: Int
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.35, dampingFraction: 0.86)))
    private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let packWidth = min(geo.size.width * 0.58, geo.size.height * 0.64 * 0.95, 250)
            let spacing = packWidth * 0.82
            ZStack {
                ForEach(max(0, index - 2)...min(Packs.tiers.count - 1, index + 2), id: \.self) { i in
                    CarouselPack(tier: Packs.tiers[i],
                                 position: CGFloat(i - index) + drag / spacing,
                                 isCurrent: i == index,
                                 width: packWidth,
                                 spacing: spacing)
                        .onTapGesture {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { index = i }
                        }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .updating($drag) { value, state, _ in state = value.translation.width }
                    .onEnded { value in
                        let moved = -(value.predictedEndTranslation.width) / spacing
                        let step = max(-2, min(2, Int(moved.rounded())))
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                            index = min(max(index + step, 0), Packs.tiers.count - 1)
                        }
                        Haptics.select()
                    }
            )
        }
    }
}

/// One pack in the carousel, shrunk and dimmed the further it is from the middle
private struct CarouselPack: View {
    let tier: PackTier
    let position: CGFloat
    let isCurrent: Bool
    let width: CGFloat
    let spacing: CGFloat

    private var distance: CGFloat { abs(position) }
    private var scale: CGFloat { 1 - min(distance, 1.5) * 0.24 }
    private var fade: Double { distance > 1.7 ? 0 : 1 - Double(min(distance, 1)) * 0.3 }
    private var glow: Color { PackStyle.of(tier).accent.opacity(isCurrent ? 0.45 : 0) }

    var body: some View {
        PackArt(tier: tier, shine: isCurrent)
            .frame(width: width)
            .shadow(color: glow, radius: 26, x: 0, y: 12)
            .scaleEffect(scale)
            .offset(x: position * spacing)
            .opacity(fade)
            .zIndex(-Double(distance))
    }
}

/// Dark background with faint diagonal light lines, tinted by the current tier
struct StreakBackground: View {
    let accent: Color

    var body: some View {
        ZStack {
            Theme.bg
            RadialGradient(colors: [accent.opacity(0.26), .clear], center: UnitPoint(x: 0.5, y: 0.32),
                           startRadius: 0, endRadius: 360)
            Canvas { ctx, size in
                let w = size.width, h = size.height
                for (i, x) in [0.08, 0.3, 0.62, 0.86, 1.1].enumerated() {
                    let p = Path {
                        $0.move(to: CGPoint(x: w * x, y: 0))
                        $0.addLine(to: CGPoint(x: w * x - h * 0.6, y: h))
                    }
                    ctx.stroke(p, with: .color(.white.opacity(i % 2 == 0 ? 0.05 : 0.025)), lineWidth: i % 2 == 0 ? 1.2 : 0.8)
                }
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.4), value: accent)
    }
}
