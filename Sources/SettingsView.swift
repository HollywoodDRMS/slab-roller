import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tycoon: TycoonStore
    @EnvironmentObject var center: AchievementCenter
    @EnvironmentObject var online: Online
    @AppStorage("soundOn") private var soundOn = true
    @AppStorage("hapticsOn") private var hapticsOn = true
    @AppStorage("swipeToRip") private var swipeToRip = true
    @AppStorage("tiltShine") private var tiltShine = true
    @ObservedObject private var clock = PlayClock.shared
    @ObservedObject private var alerts = PriceAlerts.shared
    @ObservedObject private var updates = Updates.shared
    @State private var autoRecap = UserDefaults.standard.integer(forKey: "autoRecap") > 0
    @State private var autoTime = UserDefaults.standard.bool(forKey: "autoTime")
    @State private var autoBacks = UserDefaults.standard.bool(forKey: "autoBacks")
    @State private var confirmClear = false
    @State private var keyDraft = ""
    @State private var keySaved = false
    @State private var rolling = false
    @State private var autoGuess = UserDefaults.standard.bool(forKey: "autoGuess")
    @State private var autoHL = UserDefaults.standard.bool(forKey: "autoHL")
    @State private var autoSearch = UserDefaults.standard.string(forKey: "autoSearch") != nil
    @State private var autoIcons = UserDefaults.standard.bool(forKey: "autoIcons")
    @State private var autoUpdates = UserDefaults.standard.bool(forKey: "autoUpdates")
    @State private var autoAdmin = UserDefaults.standard.bool(forKey: "demoAdmin")

    var body: some View {
        NavigationStack {
            Form {
                if online.isAdmin {
                    Section {
                        NavigationLink { AdminPanel() } label: {
                            Label("Admin panel", systemImage: "wrench.and.screwdriver.fill").labelStyle(.chip(Theme.gold))
                        }
                    }
                }
                Group {
                Section("Your progress") {
                    NavigationLink {
                        AchievementsView()
                    } label: {
                        HStack {
                            Label("Achievements", systemImage: "trophy.fill").labelStyle(.chip(Theme.gold))
                            Spacer()
                            Text("\(center.unlocked.count)/\(Feats.all.count)").foregroundStyle(Theme.soft)
                        }
                    }
                    NavigationLink {
                        RecapView()
                    } label: {
                        Label("Weekly recap", systemImage: "sparkles.rectangle.stack.fill").labelStyle(.chip(Theme.pink))
                    }
                    NavigationLink {
                        TimePlayedView()
                    } label: {
                        HStack {
                            Label("Time played", systemImage: "clock.fill").labelStyle(.chip(Theme.sky))
                            Spacer()
                            Text("\(PlayClock.words(clock.seconds(on: Date()))) today").foregroundStyle(Theme.soft)
                        }
                    }
                }
                Section("Cards and games") {
                    NavigationLink {
                        CardSearchView()
                    } label: {
                        HStack {
                            Label("Card search & wishlist", systemImage: "magnifyingglass").labelStyle(.chip(Theme.accent))
                            Spacer()
                            if alerts.unseen > 0 {
                                Text("\(alerts.unseen)")
                                    .font(.system(size: 13, weight: .bold))
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .background(Capsule().fill(Theme.loss))
                            }
                        }
                    }
                    NavigationLink {
                        HigherLowerView()
                    } label: {
                        Label("Higher or lower", systemImage: "arrow.up.arrow.down").labelStyle(.chip(Theme.value))
                    }
                    NavigationLink {
                        PriceGuessView()
                    } label: {
                        Label("Price check (guess the price)", systemImage: "tag.fill").labelStyle(.chip(Theme.orange))
                    }
                    Button {
                        rolling = true
                    } label: {
                        Label("Free roll & Mystery cert", systemImage: "sparkles").labelStyle(.chip(Theme.violet))
                    }
                }
                Section("Sound and feel") {
                    Toggle(isOn: $soundOn) {
                        Label("Sound effects", systemImage: "speaker.wave.2.fill").labelStyle(.chip(Theme.loss))
                    }
                    Toggle(isOn: $swipeToRip) {
                        Label("Swipe to rip packs", systemImage: "hand.draw.fill").labelStyle(.chip(Theme.orange))
                    }
                    Toggle(isOn: $hapticsOn) {
                        Label("Vibration on pulls", systemImage: "iphone.radiowaves.left.and.right").labelStyle(.chip(Theme.pink))
                    }
                    Toggle(isOn: $tiltShine) {
                        Label("Tilt phone to shine", systemImage: "rotate.3d").labelStyle(.chip(Theme.sky))
                    }
                }
                Section("Looks") {
                    NavigationLink {
                        CardBackPicker()
                    } label: {
                        Label("Card backs", systemImage: "rectangle.portrait.fill").labelStyle(.chip(Theme.accent))
                    }
                    NavigationLink {
                        IconPicker()
                    } label: {
                        Label("App icon", systemImage: "app.badge.fill").labelStyle(.chip(Theme.violet))
                    }
                }
                Section("Account") {
                    NavigationLink {
                        CloudSaveView()
                    } label: {
                        Label("Account & cloud save", systemImage: "icloud.fill").labelStyle(.chip(Theme.sky))
                    }
                    NavigationLink {
                        UpdatesView()
                    } label: {
                        HStack {
                            Label("Updates", systemImage: "arrow.down").labelStyle(.chip(Theme.value))
                            Spacer()
                            if updates.latestBuild > Updates.installedBuild, Updates.installedBuild > 0 {
                                Text("New build")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Capsule().fill(Theme.value))
                            }
                        }
                    }
                }

                }

                Section {
                    HStack {
                        Text("Each roll stands in for")
                        Spacer()
                        TextField("5", value: $store.perRoll, format: .currency(code: "USD"))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Kept in pocket")
                        Spacer()
                        Text(money(Feats.kept(store, tycoon))).foregroundStyle(Theme.value)
                    }
                } footer: {
                    Text("Money you would have spent on real packs (slab packs, free rolls and Tycoon). Every rip here is free.")
                }

                Section {
                    SecureField("Paste your PSA key", text: $keyDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(keySaved ? "Saved ✓" : "Save key") {
                        store.psaKey = keyDraft
                        keySaved = true
                    }
                    .disabled(keyDraft.isEmpty)
                    HStack {
                        Text("Lookups left today")
                        Spacer()
                        Text("\(store.lookupsLeft) / \(store.dailyLookups)").foregroundStyle(Theme.soft)
                    }
                    if let link = URL(string: "https://www.psacard.com/publicapi") {
                        Link("Get a key from PSA", destination: link)
                    }
                } header: {
                    Text("Mystery certs (PSA)")
                } footer: {
                    Text("Sign in at psacard.com/publicapi and make a key, then paste it here. It's stored only in this iPhone's Keychain. Each Mystery cert uses 1–9 of PSA's 100 free daily lookups.")
                }

                Section {
                    Button("Clear collection and stats", role: .destructive) { confirmClear = true }
                }

                Section("About") {
                    Text("Prices are PriceCharting market prices for each card at grades 7 to 10, copied on Dec 11, 2026. They don't update by themselves.")
                    Text("Card pictures come from the free Pokémon TCG API. Mystery certs are real slabs looked up from PSA.")
                }

                Section {
                    Text("If gambling ever feels hard to stop, the US Problem Gambling Helpline is free and open 24/7. Call or text 1-800-GAMBLER (1-800-426-2537).")
                    if let call = URL(string: "tel:18004262537") {
                        Link("Call 1-800-GAMBLER", destination: call)
                    }
                }

                Section {
                    LoveNote()
                        .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground(Theme.accent, Theme.pink))
            .navigationTitle("More")
            .navigationDestination(isPresented: $autoGuess) { PriceGuessView() }
            .navigationDestination(isPresented: $autoHL) { HigherLowerView() }
            .navigationDestination(isPresented: $autoSearch) { CardSearchView() }
            .navigationDestination(isPresented: $autoIcons) { IconPicker() }
            .navigationDestination(isPresented: $autoUpdates) { UpdatesView() }
            .navigationDestination(isPresented: $autoAdmin) { AdminPanel() }
            .navigationDestination(isPresented: $autoRecap) { RecapView() }
            .navigationDestination(isPresented: $autoTime) { TimePlayedView() }
            .navigationDestination(isPresented: $autoBacks) { CardBackPicker() }
            .fullScreenCover(isPresented: $rolling) {
                ZStack(alignment: .topTrailing) {
                    RollView()
                    Button { rolling = false } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color.white)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.white.opacity(0.15)))
                    }
                    .padding(.trailing, 16)
                    .padding(.top, 6)
                }
            }
            .onAppear {
                keyDraft = store.psaKey
                keySaved = !keyDraft.isEmpty
            }
            .onChange(of: keyDraft) { newValue in keySaved = !newValue.isEmpty && newValue == store.psaKey }
            .confirmationDialog("Clear every slab and reset your stats?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear everything", role: .destructive) { store.clear() }
                Button("Keep them", role: .cancel) {}
            }
        }
    }
}

/// A little note at the bottom of More. Tap it for hearts.
struct LoveNote: View {
    @State private var burst: Date?

    var body: some View {
        ZStack {
            VStack(spacing: 4) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Color(hex: 0xff5d8f))
                Text("I love my wife")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            if let burst {
                FXCanvas(start: burst, duration: 2.4, additive: false) { ctx, size, t in
                    LoveNote.hearts(&ctx, size: size, t: t)
                }
                .frame(height: 220)
                .offset(y: -70)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            burst = Date()
            Haptics.impact(.soft)
        }
    }

    static func hearts(_ ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let cx: Double = Double(size.width) / 2
        let cy: Double = Double(size.height) * 0.75
        let pinks: [Color] = [Color(hex: 0xff5d8f), Color(hex: 0xff8fb1), Color(hex: 0xffc2d4), Color(hex: 0xe8336b)]
        for i in 0..<18 {
            let born: Double = ripUnit(i, 701) * 0.5
            let life: Double = 1.4 + ripUnit(i, 702) * 0.8
            let age: Double = t - born
            if age <= 0 || age >= life { continue }
            let u: Double = age / life
            let x: Double = cx + (ripUnit(i, 703) - 0.5) * 160 + sin(age * 3 + Double(i)) * 10
            let y: Double = cy - fxTravel(90 + ripUnit(i, 704) * 120, -20, 0.9, age)
            let s: Double = 8 + ripUnit(i, 705) * 10
            let heart = Path { p in
                p.move(to: CGPoint(x: 0, y: s * 0.35))
                p.addCurve(to: CGPoint(x: -s * 0.5, y: -s * 0.15), control1: CGPoint(x: -s * 0.2, y: s * 0.15), control2: CGPoint(x: -s * 0.5, y: s * 0.1))
                p.addArc(center: CGPoint(x: -s * 0.25, y: -s * 0.15), radius: s * 0.25, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                p.addArc(center: CGPoint(x: s * 0.25, y: -s * 0.15), radius: s * 0.25, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                p.addCurve(to: CGPoint(x: 0, y: s * 0.35), control1: CGPoint(x: s * 0.5, y: s * 0.1), control2: CGPoint(x: s * 0.2, y: s * 0.15))
            }
            let tilt: Double = (ripUnit(i, 706) - 0.5) * 0.6 + sin(age * 2) * 0.15
            let place = CGAffineTransform(translationX: CGFloat(x), y: CGFloat(y)).rotated(by: CGFloat(tilt))
            let ink: Color = pinks[i % pinks.count]
            ctx.fill(heart.applying(place), with: .color(ink.opacity(fxFade(u))))
        }
    }
}
