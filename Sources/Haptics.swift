import SwiftUI
import UIKit

// Every vibration in the app goes through here, so one switch in More turns them all off.
// Pull reveals buzz harder the better the card.

@MainActor
enum Haptics {
    static var on: Bool {
        UserDefaults.standard.object(forKey: "hapticsOn") as? Bool ?? true
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat = 1) {
        guard on else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: intensity)
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard on else { return }
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }

    static func select() {
        guard on else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// The buzz for a revealed card: 0 (plain) to 5 (the best there is)
    static func pull(level: Int) {
        guard on else { return }
        switch level {
        case ..<1:
            impact(.light, intensity: 0.6)
        case 1:
            impact(.medium)
        case 2:
            impact(.heavy)
        case 3:
            impact(.heavy)
            after(0.12) { impact(.rigid) }
        case 4:
            notify(.success)
            after(0.15) { impact(.heavy) }
            after(0.30) { impact(.heavy) }
        default:
            // a long rumble for the very best pulls
            notify(.success)
            for i in 1...7 { after(Double(i) * 0.09) { impact(i % 2 == 0 ? .rigid : .heavy) } }
            after(0.8) { notify(.success) }
        }
    }

    /// A card's value turned into a pull level, for screens without a rarity
    static func level(price: Double) -> Int {
        switch price {
        case ..<5: return 0
        case ..<25: return 1
        case ..<100: return 2
        case ..<500: return 3
        case ..<2000: return 4
        default: return 5
        }
    }

    private static func after(_ seconds: Double, _ run: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            run()
        }
    }
}

// MARK: - App icon picker

struct IconPicker: View {
    @State private var current: String? = UIApplication.shared.alternateIconName
    @State private var error = ""

    private let icons: [(name: String?, title: String, preview: String)] = [
        (nil, "Classic", "IconPreview-Classic"),
        ("AppIcon-Pink", "Pink", "IconPreview-Pink"),
        ("AppIcon-Gold", "Gold", "IconPreview-Gold"),
        ("AppIcon-Holo", "Holo", "IconPreview-Holo"),
        ("AppIcon-Midnight", "Midnight", "IconPreview-Midnight"),
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 16)], spacing: 18) {
                ForEach(icons, id: \.title) { icon in
                    Button { choose(icon.name) } label: {
                        VStack(spacing: 8) {
                            Image(icon.preview)
                                .resizable().scaledToFit()
                                .frame(width: 88, height: 88)
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .stroke(current == icon.name ? Theme.accentText : Color.white.opacity(0.1),
                                            lineWidth: current == icon.name ? 3 : 1))
                            Text(icon.title).font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(current == icon.name ? Theme.accentText : .white)
                        }
                    }
                    .buttonStyle(.springy)
                }
            }
            .padding(20)
            if !error.isEmpty { Text(error).font(.system(size: 12)).foregroundStyle(Theme.soft).padding(.horizontal, 20) }
        }
        .background(AppBackground())
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choose(_ name: String?) {
        guard UIApplication.shared.supportsAlternateIcons else {
            error = "This iPhone can't change the icon."
            return
        }
        UIApplication.shared.setAlternateIconName(name) { err in
            DispatchQueue.main.async {
                if let err { error = err.localizedDescription } else { current = name; Haptics.select() }
            }
        }
    }
}
