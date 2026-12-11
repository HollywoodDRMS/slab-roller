import SwiftUI

struct RollView: View {
    @EnvironmentObject var store: Store
    @State private var current: Slab?
    @State private var showFront = false
    @State private var rolling = false
    @State private var shake: CGFloat = 0
    @State private var tilt: Double = -12
    @State private var currentCert: CertSlab?
    @State private var certError: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header

                Group {
                    if let cert = currentCert, showFront {
                        CertSlabView(cert: cert)
                    } else {
                        SlabView(slab: currentCert == nil ? current : nil, showFront: showFront)
                    }
                }
                    .frame(maxWidth: 270)
                    .rotation3DEffect(.degrees(tilt), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                    .modifier(Shake(amount: shake))
                    .shadow(color: .black.opacity(0.6), radius: 18, y: 22)
                    .padding(.top, 6)

                reveal

                Button(action: doRoll) {
                    Text(rolling ? "Rolling…" : "Roll a slab · free")
                        .font(.system(size: 19, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .foregroundStyle(.white)
                        .background(
                            RoundedRectangle(cornerRadius: 16)
                                .fill(LinearGradient(colors: [Color(hex: 0x26b166), Color(hex: 0x178448)],
                                                     startPoint: .top, endPoint: .bottom))
                        )
                }
                .disabled(rolling)
                .opacity(rolling ? 0.7 : 1)

                Button(action: doMystery) {
                    VStack(spacing: 2) {
                        Text("Mystery cert · real PSA slab")
                            .font(.system(size: 17, weight: .bold))
                        Text("\(store.lookupsLeft) PSA lookups left today")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.soft)
                    }
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .foregroundStyle(.white)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Theme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.value.opacity(0.6), lineWidth: 1.5))
                }
                .disabled(rolling)
                .opacity(rolling ? 0.7 : 1)

                if let certError {
                    Text(certError)
                        .font(.system(size: 14))
                        .foregroundStyle(Color(hex: 0xff9a9c))
                        .multilineTextAlignment(.center)
                }

                stats
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(AppBackground())
        .onAppear {
            if current == nil, let last = store.slabs.first {
                current = last
                showFront = true
            }
            withAnimation(.easeInOut(duration: 3).repeatForever(autoreverses: true)) {
                tilt = 10
            }
            // Used only by the screenshot step: "-autoRoll 6" rolls six times on launch
            let auto = UserDefaults.standard.integer(forKey: "autoRoll")
            for i in 0..<auto {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2 + Double(i) * 1.5) { doRoll() }
            }
        }
    }

    private var header: some View {
        HStack {
            Text("Slab roller")
                .font(.system(size: 30, weight: .heavy))
            Spacer()
            HStack(spacing: 0) {
                Text(money(store.totalValue, cents: false))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                Text("Free")
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Theme.green)
            }
            .font(.system(size: 14, weight: .semibold))
            .background(Theme.panel)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Theme.line))
        }
        .padding(.top, 8)
    }

    @ViewBuilder private var reveal: some View {
        VStack(spacing: 4) {
            if let cert = currentCert, showFront, !rolling {
                Text(cert.price.map { money($0) } ?? "No price")
                    .font(.system(size: 44, weight: .bold))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("\(cert.title) · \(cert.gradeText)")
                    .font(.system(size: 17, weight: .medium))
                    .multilineTextAlignment(.center)
                Text("\(cert.year) \(cert.brand.capitalized) #\(cert.cardNumber) · Real PSA cert")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.soft)
                    .multilineTextAlignment(.center)
                HStack(spacing: 6) {
                    if cert.price != nil { SourceTag(text: Catalog.priceSource) }
                    if let link = cert.psaLink {
                        Link(destination: link) { SourceTag(text: "PSA #\(cert.cert) ↗") }
                    }
                }
                .padding(.top, 4)
            } else if let slab = current, let card = slab.card, showFront, !rolling {
                Text(money(slab.price))
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(card.tier == .grail ? Theme.gold : .white)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("\(card.name) · \(gradeWord(slab.grade)) \(slab.grade)")
                    .font(.system(size: 17, weight: .medium))
                Text("\(card.tier == .grail ? "Grail pull! " : "")\(String(card.year)) \(card.set) · \(card.tier.title)")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.soft)
                SourceTag(text: Catalog.priceSource)
                    .padding(.top, 4)
            } else {
                Text(rolling ? "?" : "Tap roll")
                    .font(.system(size: 44, weight: .bold))
                Text(rolling ? "Rolling…" : "Pull your first slab")
                    .font(.system(size: 17, weight: .medium))
                Text(" ").font(.system(size: 13))
                SourceTag(text: Catalog.priceSource).padding(.top, 4).opacity(0)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var stats: some View {
        HStack(spacing: 8) {
            StatBox(value: "\(store.rolls)", label: "rolls")
            StatBox(value: money(store.kept, cents: false), label: "kept in pocket", valueColor: Theme.value)
            StatBox(value: "\(store.grails)", label: "grails")
        }
    }

    private func doMystery() {
        guard !rolling else { return }
        rolling = true
        certError = nil
        showFront = false
        currentCert = nil
        current = nil
        withAnimation(.easeInOut(duration: 0.45)) { shake += 1 }
        Task {
            do {
                let cert = try await store.mysteryRoll()
                currentCert = cert
                withAnimation(.spring(response: 0.6, dampingFraction: 0.72)) { showFront = true }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            } catch {
                certError = (error as? CertError)?.errorDescription ?? "Something went wrong. Try again."
                current = store.slabs.first
                showFront = current != nil
            }
            rolling = false
        }
    }

    private func doRoll() {
        guard !rolling else { return }
        rolling = true
        showFront = false
        currentCert = nil
        certError = nil
        let slab = store.roll()
        current = slab
        withAnimation(.easeInOut(duration: 0.45)) { shake += 1 }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.72)) { showFront = true }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                rolling = false
                if slab.card?.tier == .grail {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            }
        }
    }
}

struct StatBox: View {
    let value: String
    let label: String
    var valueColor: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.soft)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
    }
}

struct SourceTag: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Theme.soft)
            .padding(.horizontal, 9)
            .padding(.vertical, 2)
            .overlay(Capsule().stroke(Theme.line))
    }
}
