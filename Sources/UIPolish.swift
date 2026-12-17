import SwiftUI

// Small pieces that make the whole app feel alive: springy buttons, numbers that roll when they
// change, tabs that ease in, a background that slowly drifts, and cards that fly into your
// Collection when you keep them. Everything calms down when "Reduce Motion" is on.

// MARK: - Springy buttons

/// Presses shrink a little and spring back
struct SpringyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .brightness(configuration.isPressed ? -0.04 : 0)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == SpringyButtonStyle {
    static var springy: SpringyButtonStyle { SpringyButtonStyle() }
}

// MARK: - Rolling numbers

extension View {
    /// Digits roll when the number changes (iOS 17 and up)
    @ViewBuilder
    func rolling(_ value: Double) -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.numericText(value: value))
                .animation(.snappy(duration: 0.45), value: value)
        } else {
            self
        }
    }

    /// The tab's content eases in each time you switch to it
    func tabEnter(_ active: Bool) -> some View { modifier(TabEnter(active: active)) }

    /// A soft coloured glow that breathes behind a card
    func breathingGlow(_ color: Color, strength: Double, on: Bool = true) -> some View {
        modifier(BreathingGlow(color: color, strength: strength, on: on))
    }
}

private struct TabEnter: ViewModifier {
    let active: Bool
    @State private var shown = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0.4)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .scaleEffect(shown || reduceMotion ? 1 : 0.985)
            .onChange(of: active) { now in
                guard now else { return }
                shown = false
                withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) { shown = true }
            }
    }
}

private struct BreathingGlow: ViewModifier {
    let color: Color
    let strength: Double
    let on: Bool
    @State private var big = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .shadow(color: on ? color.opacity(big ? 0.85 * strength : 0.35 * strength) : .clear,
                    radius: on ? (big ? 28 : 14) * strength + 4 : 0)
            .onAppear {
                guard on, !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { big = true }
            }
    }
}

// MARK: - The background

/// The app's background: the dark green glow, with two soft lights slowly drifting behind everything
struct AppBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    var body: some View {
        ZStack {
            RadialGradient(colors: [Theme.bgTop, Theme.bg], center: .top, startRadius: 0, endRadius: 700)
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack {
                    Circle()
                        .fill(Theme.value.opacity(0.10))
                        .frame(width: w * 0.9, height: w * 0.9)
                        .blur(radius: 70)
                        .offset(x: drift ? -w * 0.25 : w * 0.2, y: drift ? -h * 0.28 : -h * 0.12)
                    Circle()
                        .fill(Color(hex: 0x3d6bff).opacity(0.07))
                        .frame(width: w * 0.8, height: w * 0.8)
                        .blur(radius: 80)
                        .offset(x: drift ? w * 0.28 : -w * 0.15, y: drift ? h * 0.3 : h * 0.12)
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

// MARK: - Cards flying into the Collection tab

@MainActor
final class FlyToCollection: ObservableObject {
    static let shared = FlyToCollection()

    struct Flight: Identifiable, Equatable {
        let id = UUID()
        let images: [URL]
        let delay: Double
    }

    @Published var flights: [Flight] = []
    /// New cards since you last looked at the Collection tab (the red number on the tab)
    @Published var unseen = 0

    /// Sends up to 5 card pictures flying down to the Collection tab
    func launch(_ images: [[URL]]) {
        guard !UIAccessibility.isReduceMotionEnabled else {
            unseen += images.count
            return
        }
        let shown = images.prefix(5)
        flights = shown.enumerated().map { Flight(images: $1, delay: Double($0) * 0.09) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75 + Double(shown.count) * 0.09) {
            self.flights = []
            self.unseen += images.count
            Haptics.select()
        }
    }
}

struct FlyingCardsOverlay: View {
    @ObservedObject private var fly = FlyToCollection.shared

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(fly.flights) { f in
                    FlyingCard(flight: f, size: geo.size)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct FlyingCard: View {
    let flight: FlyToCollection.Flight
    let size: CGSize
    @State private var landed = false

    var body: some View {
        // the Collection tab is the 4th of 5 tabs
        let target = CGPoint(x: size.width * 0.7, y: size.height - 46)
        let start = CGPoint(x: size.width / 2, y: size.height * 0.45)
        RemoteImage(urls: flight.images) { RoundedRectangle(cornerRadius: 8).fill(Theme.panel) }
            .frame(width: 120, height: 168)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .shadow(color: .black.opacity(0.5), radius: 10, y: 6)
            .scaleEffect(landed ? 0.14 : 1)
            .rotationEffect(.degrees(landed ? 25 : 0))
            .opacity(landed ? 0.2 : 1)
            .position(landed ? target : start)
            .onAppear {
                withAnimation(.easeIn(duration: 0.65).delay(flight.delay)) { landed = true }
            }
    }
}
