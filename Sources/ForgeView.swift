import SwiftUI

/// Forge: put pulls in, pick a target card, and spin for it.
/// Chance = 90% of (value in ÷ target value), never above 90%.
struct ForgeView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var pool: PoolStore

    @State private var picked: Set<UUID> = []
    @State private var target: PoolCard?
    @State private var choosingTarget = false
    @State private var spinning = false
    @State private var needle: Double = 0
    @State private var result: ForgeResult?

    enum ForgeResult { case win(PackPull), lose(Double) }

    private var inputs: [PackPull] { store.pulls.filter { picked.contains($0.id) } }
    private var inputValue: Double { inputs.reduce(0) { $0 + $1.price } }
    private var chance: Double {
        guard let target else { return 0 }
        return Store.forgeChance(input: inputValue, target: target.price)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Spacer()
                        BalancePill()
                    }

                    dial

                    resultText

                    targetRow

                    Button(action: forge) {
                        Text(spinning ? "Forging…" : "Forge")
                            .font(.system(size: 19, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .foregroundStyle(.white)
                            .background(RoundedRectangle(cornerRadius: 16)
                                .fill(LinearGradient(colors: [Color(hex: 0xf08a2a), Color(hex: 0xc2410c)],
                                                     startPoint: .top, endPoint: .bottom)))
                    }
                    .disabled(target == nil || inputs.isEmpty || spinning)
                    .opacity(target == nil || inputs.isEmpty || spinning ? 0.5 : 1)

                    Text("Pulls you put in are used up, win or lose.")
                        .font(.system(size: 12)).foregroundStyle(Theme.soft)

                    inputGrid
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle("Forge")
            .sheet(isPresented: $choosingTarget) {
                TargetPicker(inputValue: inputValue) { card in
                    target = card
                    result = nil
                }
            }
        }
    }

    // The spinning ring: green arc = your chance
    private var dial: some View {
        ZStack {
            Circle().stroke(Theme.panel, lineWidth: 22)
            Circle()
                .trim(from: 0, to: chance)
                .stroke(Theme.value, style: StrokeStyle(lineWidth: 22, lineCap: .butt))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.3), value: chance)
            // needle
            Rectangle()
                .fill(.white)
                .frame(width: 4, height: 34)
                .offset(y: -96)
                .rotationEffect(.degrees(needle))
                .shadow(radius: 3)
            VStack(spacing: 2) {
                Text(target == nil ? "–" : String(format: "%.1f%%", chance * 100))
                    .font(.system(size: 34, weight: .bold))
                    .monospacedDigit()
                Text("chance").font(.system(size: 13)).foregroundStyle(Theme.soft)
            }
        }
        .frame(width: 210, height: 210)
        .padding(.top, 4)
    }

    @ViewBuilder private var resultText: some View {
        switch result {
        case .win(let pull):
            Text("Forged! You got \(pull.name) (\(money(pull.price)))")
                .font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.value)
                .multilineTextAlignment(.center)
        case .lose(let lost):
            Text("Missed. \(money(lost)) of pulls burned.")
                .font(.system(size: 16, weight: .bold)).foregroundStyle(Color(hex: 0xff9a9c))
        case nil:
            Text("Putting in \(money(inputValue)) from \(inputs.count) pull\(inputs.count == 1 ? "" : "s")")
                .font(.system(size: 15)).foregroundStyle(Theme.soft)
        }
    }

    private var targetRow: some View {
        Button { choosingTarget = true } label: {
            HStack(spacing: 12) {
                if let target {
                    AsyncImage(url: target.smallImage) { phase in
                        if let image = phase.image { image.resizable().scaledToFit() } else { CardBack() }
                    }
                    .frame(width: 54, height: 75)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(target.name + (target.grade.map { " · \(gradeWord($0)) \($0)" } ?? ""))
                            .font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        Text(target.set).font(.system(size: 12)).foregroundStyle(Theme.soft).lineLimit(1)
                        Text(money(target.price)).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.value)
                    }
                } else {
                    Image(systemName: "scope").font(.system(size: 26)).frame(width: 54, height: 75)
                    Text(inputs.isEmpty ? "Pick pulls below first, then a target" : "Pick a target card")
                        .font(.system(size: 15, weight: .semibold))
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.soft)
            }
            .foregroundStyle(.white)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
        }
        .disabled(inputs.isEmpty || spinning)
    }

    private var inputGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your pack pulls").font(.system(size: 20, weight: .bold))
            if store.pulls.isEmpty {
                Text("Open some packs first. Only pack pulls can be forged.")
                    .foregroundStyle(Theme.soft)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(store.pulls.sorted { $0.price > $1.price }) { pull in
                    let on = picked.contains(pull.id)
                    Button {
                        if on { picked.remove(pull.id) } else { picked.insert(pull.id) }
                        result = nil
                        if let t = target, t.price <= inputValue { target = nil }
                    } label: {
                        VStack(spacing: 4) {
                            PullSlabView(pull: pull, compact: true).frame(height: 110)
                            Text(money(pull.price)).font(.system(size: 13, weight: .bold))
                                .foregroundStyle(on ? .black : Theme.value)
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 12).fill(on ? Theme.value : Theme.panel))
                    }
                    .buttonStyle(.plain)
                    .disabled(spinning)
                }
            }
        }
    }

    private func forge() {
        guard let target, !inputs.isEmpty, !spinning else { return }
        spinning = true
        result = nil
        let roll = Double.random(in: 0..<1)
        let chanceNow = chance
        let used = inputs
        let lostValue = inputValue
        // land the needle inside the green arc on a win, outside on a loss
        let landing = roll < chanceNow
            ? Double.random(in: 0.05...0.95) * chanceNow * 360
            : (chanceNow + Double.random(in: 0.05...0.95) * (1 - chanceNow)) * 360
        let start = needle.truncatingRemainder(dividingBy: 360)
        needle = start
        withAnimation(.timingCurve(0.15, 0.85, 0.25, 1, duration: 3.2)) {
            needle = start + 360 * 4 + (landing - start)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.3) {
            if let won = store.forge(inputs: used, target: target, roll: roll) {
                result = .win(won)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                result = .lose(lostValue)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            picked = []
            self.target = nil
            spinning = false
        }
    }
}

/// List of cards worth more than what you're putting in
struct TargetPicker: View {
    let inputValue: Double
    let onPick: (PoolCard) -> Void
    @EnvironmentObject var pool: PoolStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(pool.forgeTargets(above: inputValue)) { card in
                Button {
                    onPick(card)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        AsyncImage(url: card.smallImage) { phase in
                            if let image = phase.image { image.resizable().scaledToFit() } else { CardBack() }
                        }
                        .frame(width: 44, height: 61)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(card.name + (card.grade.map { " · \(gradeWord($0)) \($0)" } ?? ""))
                                .font(.system(size: 15, weight: .semibold)).lineLimit(1)
                            Text("\(card.set) · \(String(card.year))")
                                .font(.system(size: 12)).foregroundStyle(Theme.soft).lineLimit(1)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(money(card.price)).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.value)
                            Text(String(format: "%.1f%%", Store.forgeChance(input: inputValue, target: card.price) * 100))
                                .font(.system(size: 12)).foregroundStyle(Theme.soft)
                        }
                    }
                }
                .listRowBackground(Theme.panel)
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Pick a target")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
