import SwiftUI

/// A graded slab: the grading label on top and the card inside the clear case.
/// `showFront` flips between the card back and the card.
struct SlabView: View {
    let slab: Slab?
    var showFront: Bool
    var compact = false

    private var card: Card? { slab?.card }
    private var isGrail: Bool { card?.tier == .grail }

    var body: some View {
        VStack(spacing: compact ? 4 : 8) {
            label
            ZStack {
                RoundedRectangle(cornerRadius: compact ? 3 : 6)
                    .fill(Color(hex: 0x0e1012))
                flipper
                    .padding(compact ? 4 : 8)
            }
        }
        .padding(compact ? 5 : 10)
        .background(
            RoundedRectangle(cornerRadius: compact ? 8 : 16)
                .fill(LinearGradient(
                    colors: [Color(hex: 0xc9d0d8), Color(hex: 0x7d8791), Color(hex: 0xaab3bd), Color(hex: 0x59626b)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 8 : 16)
                .stroke(.white.opacity(0.35), lineWidth: compact ? 1 : 2)
        )
        .aspectRatio(0.62, contentMode: .fit)
    }

    private var flipper: some View {
        ZStack {
            Group {
                if let card { CardImage(card: card) } else { CardBack() }
            }
            .opacity(showFront ? 1 : 0)

            CardBack()
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                .opacity(showFront ? 0 : 1)
        }
        .rotation3DEffect(.degrees(showFront ? 0 : 180), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
    }

    @ViewBuilder private var label: some View {
        let border = isGrail ? Theme.gold : Theme.red
        if compact {
            RoundedRectangle(cornerRadius: 2)
                .fill(.white)
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(border, lineWidth: 2))
                .frame(height: 14)
        } else {
            HStack(alignment: .center, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    if let slab, let card, showFront {
                        Text("\(String(card.year)) POKÉMON \(card.set.uppercased())")
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("\(card.name.uppercased()) #\(card.number)")
                            .font(.system(size: 13, weight: .heavy))
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("#\(slab.cert)")
                    } else {
                        Text(" ")
                        Text(" ").font(.system(size: 13, weight: .heavy))
                        Text(" ")
                    }
                }
                .font(.system(size: 10, weight: .semibold))
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    if let slab, showFront {
                        Text(gradeWord(slab.grade)).font(.system(size: 10, weight: .bold))
                        Text("\(slab.grade)").font(.system(size: 22, weight: .heavy))
                    } else {
                        Text(" ").font(.system(size: 10, weight: .bold))
                        Text(" ").font(.system(size: 22, weight: .heavy))
                    }
                }
            }
            .foregroundStyle(Color(hex: 0x111111))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 4).fill(.white))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(border, lineWidth: 3))
            .opacity(showFront || slab == nil ? 1 : 0.3)
        }
    }
}

/// Wobbles side to side while a roll is happening
struct Shake: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 7 * sin(amount * .pi * 6), y: 0))
    }
}
