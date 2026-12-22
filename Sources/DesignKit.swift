import SwiftUI

// The look of the whole app, in one place: near-black background, charcoal cards that catch a soft
// coloured light in one corner, bright icon chips, pills and glowing bars.
// Every screen builds from these pieces, so changing one here changes it everywhere.

// MARK: - Colours

/// What each colour is for:
///   accent (indigo)  buttons, what's selected, the app itself
///   value (mint)     money and going up
///   loss (coral)     going down, mistakes, the Pokédex
///   gold (amber)     rewards, slabs, the best pull
///   sky, violet, pink, orange   one each for the different parts of the app
enum Theme {
    static let bg = Color(hex: 0x08080c)
    static let bgTop = Color(hex: 0x12111f)
    /// Cards, from the lit top edge to the bottom
    static let panelTop = Color(hex: 0x212128)
    static let panel = Color(hex: 0x18181d)
    static let panelLow = Color(hex: 0x131317)
    /// Sunken things: text boxes, the track behind a picker
    static let well = Color(hex: 0x0d0d11)
    static let line = Color(hex: 0x2d2d36)
    static let soft = Color(hex: 0xa0a0ad)

    static let accent = Color(hex: 0x6462f3)
    /// The accent, light enough to read as text on black
    static let accentText = Color(hex: 0x9d9bff)
    static let value = Color(hex: 0x2ed8a7)
    /// Mint dark enough for white text on top (sell and buy buttons)
    static let mint = Color(hex: 0x108a67)
    static let loss = Color(hex: 0xff6678)
    static let gold = Color(hex: 0xffb547)
    static let sky = Color(hex: 0x4fb6ff)
    static let violet = Color(hex: 0xb389ff)
    static let pink = Color(hex: 0xff74b8)
    static let orange = Color(hex: 0xff8d52)
    /// The red on a slab's label
    static let red = Color(hex: 0xd6262b)

    /// Corner size of a card
    static let radius: CGFloat = 20
}

// MARK: - Cards

/// A charcoal card. With a colour, that colour glows up from the bottom right corner.
struct CardSurface: View {
    var tint: Color? = nil
    var radius: CGFloat = Theme.radius
    var strength: Double = 1

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [Theme.panelTop, Theme.panel, Theme.panelLow], startPoint: .top, endPoint: .bottom))
            if let tint {
                shape.fill(EllipticalGradient(colors: [tint.opacity(0.36 * strength), tint.opacity(0.13 * strength), .clear],
                                              center: .bottomTrailing, startRadiusFraction: 0, endRadiusFraction: 0.95))
            }
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.13), (tint ?? .white).opacity(tint == nil ? 0.06 : 0.34)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
    }
}

extension View {
    /// Puts the view on a card
    func glowCard(_ tint: Color? = nil, radius: CGFloat = Theme.radius, strength: Double = 1) -> some View {
        background(CardSurface(tint: tint, radius: radius, strength: strength))
    }

    /// A sunken box for typing in
    func fieldWell(radius: CGFloat = 14) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.well))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }

    /// A lit button: a pill, or a rounded box when a radius is given
    @ViewBuilder
    func glowButton(_ color: Color = Theme.accent, radius: CGFloat? = nil, glow: Double = 0.45) -> some View {
        if let radius {
            background(LitFill(color: color, shape: RoundedRectangle(cornerRadius: radius, style: .continuous), glow: glow))
        } else {
            background(LitFill(color: color, shape: Capsule(), glow: glow))
        }
    }

    /// A quiet button next to a lit one
    func quietButton() -> some View {
        background(Capsule().fill(Color.white.opacity(0.07)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.13), lineWidth: 1))
    }
}

/// A coloured shape lit from above, with its own light spilling underneath
struct LitFill<S: InsettableShape>: View {
    let color: Color
    let shape: S
    var glow: Double = 0.45

    var body: some View {
        ZStack {
            shape.fill(color)
            shape.fill(LinearGradient(colors: [Color.white.opacity(0.2), .clear], startPoint: .top, endPoint: .bottom))
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0.04)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .shadow(color: color.opacity(glow), radius: 11, y: 3)
    }
}

// MARK: - Icon chips

/// The bright rounded square with a dark icon
struct IconChip: View {
    let icon: String
    var tint: Color = Theme.accent
    var size: CGFloat = 38

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.44, weight: .bold))
            .foregroundStyle(tint == Theme.accent ? Color.white : Color.black.opacity(0.82))
            .frame(width: size, height: size)
            .background(LitFill(color: tint, shape: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous), glow: 0.5))
            .accessibilityHidden(true)
    }
}

/// `Label` with its icon in a chip, for the rows in More and Admin
struct ChipLabelStyle: LabelStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(tint == Theme.accent ? Color.white : Color.black.opacity(0.82))
                .frame(width: 30, height: 30)
                .background(LitFill(color: tint, shape: RoundedRectangle(cornerRadius: 9, style: .continuous), glow: 0.35))
            configuration.title
                .foregroundStyle(Color.white)
        }
    }
}

extension LabelStyle where Self == ChipLabelStyle {
    static func chip(_ tint: Color) -> ChipLabelStyle { ChipLabelStyle(tint: tint) }
}

// MARK: - Tiles and rows

/// A square-ish card with a chip, a big number and what it means
struct StatTile: View {
    let icon: String
    let value: String
    let label: String
    var detail: String = ""
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            IconChip(icon: icon, tint: tint, size: 36)
            Text(value)
                .font(.system(size: 22, weight: .heavy)).monospacedDigit()
                .foregroundStyle(Color.white)
                .lineLimit(1).minimumScaleFactor(0.55)
                .padding(.top, 12)
            Text(label)
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.soft)
                .lineLimit(1).minimumScaleFactor(0.75)
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(tint == Theme.accent ? Theme.accentText : tint)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.top, 5)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glowCard(tint)
    }
}

/// A wide card that opens another screen: chip, title, a line about it, and an arrow
struct EntryRow: View {
    let icon: String
    let title: String
    let detail: String
    let tint: Color

    var body: some View {
        HStack(spacing: 14) {
            IconChip(icon: icon, tint: tint, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(Color.white)
                Text(detail).font(.system(size: 13)).foregroundStyle(Theme.soft)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 6)
            Image(systemName: "arrow.right")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(tint == Theme.accent ? Theme.accentText : tint)
        }
        .padding(14)
        .glowCard(tint)
    }
}

/// A small outlined pill ("Live", "Last 30 days")
struct GlowTag: View {
    let text: String
    var tint: Color? = nil

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(tint ?? Theme.soft)
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill((tint ?? .white).opacity(tint == nil ? 0.05 : 0.12)))
            .overlay(Capsule().strokeBorder((tint ?? .white).opacity(tint == nil ? 0.12 : 0.4), lineWidth: 1))
    }
}

/// Up or down, with a triangle: "▲ 12%"
struct ChangeText: View {
    let up: Bool
    let text: String
    var size: CGFloat = 13

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill").font(.system(size: size * 0.68))
            Text(text).monospacedDigit()
        }
        .font(.system(size: size, weight: .bold))
        .foregroundStyle(up ? Theme.value : Theme.loss)
    }
}

// MARK: - Bars

/// A progress bar that glows in its `.tint` colour
struct GlowBar: View {
    let value: Double
    var total: Double = 1
    var height: CGFloat = 7

    var body: some View {
        let share = total > 0 ? min(1, max(0, value / total)) : 0
        GeometryReader { geo in
            let w = share > 0 ? max(height, geo.size.width * CGFloat(share)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.09))
                Capsule().fill(.tint).frame(width: w).blur(radius: 5).opacity(0.55)
                Capsule().fill(.tint).frame(width: w)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int((share * 100).rounded(.down))) percent")
    }
}

// MARK: - Pickers

/// Choices in a row; a lit pill slides to the one you tap
struct GlowPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(Value, String)]
    let tint: Color
    /// For a second picker right under another one: the choice is grey instead of lit
    let quiet: Bool
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: String, selection: Binding<Value>, _ options: [(Value, String)], tint: Color = Theme.accent, quiet: Bool = false) {
        self.title = title
        _selection = selection
        self.options = options
        self.tint = tint
        self.quiet = quiet
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                choice(options[i].0, options[i].1)
            }
        }
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Theme.well))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.8), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func choice(_ value: Value, _ name: String) -> some View {
        let on: Bool = value == selection
        return Button {
            guard !on else { return }
            Haptics.select()
            selection = value
        } label: {
            Text(name)
                .font(.system(size: 14, weight: on ? .bold : .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .foregroundStyle(on ? Color.white : Theme.soft)
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if on {
                        LitFill(color: quiet ? Color(hex: 0x33333f) : tint, shape: RoundedRectangle(cornerRadius: 13, style: .continuous), glow: quiet ? 0 : 0.45)
                            .padding(4)
                            .matchedGeometryEffect(id: "lit", in: space)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - The background

/// Near-black, with two soft lights drifting behind everything. Each part of the app has its own pair.
struct AppBackground: View {
    var glow: Color = Theme.accent
    var second: Color = Theme.value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    init(_ glow: Color = Theme.accent, _ second: Color = Theme.value) {
        self.glow = glow
        self.second = second
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.bgTop, Theme.bg, Theme.bg], startPoint: .top, endPoint: .bottom)
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack {
                    Circle()
                        .fill(glow.opacity(0.22))
                        .frame(width: w * 0.95, height: w * 0.95)
                        .blur(radius: 85)
                        .offset(x: drift ? -w * 0.42 : -w * 0.22, y: drift ? -h * 0.40 : -h * 0.34)
                    Circle()
                        .fill(second.opacity(0.10))
                        .frame(width: w * 0.85, height: w * 0.85)
                        .blur(radius: 90)
                        .offset(x: drift ? w * 0.45 : w * 0.25, y: drift ? h * 0.32 : h * 0.18)
                }
                .frame(width: w, height: h)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}
