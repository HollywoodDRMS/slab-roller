import SwiftUI

// Signing back in on a fresh copy of the app.
// Some installers (like Signulous) give each install a new app ID, so the new copy can't see the old one's
// sign-in. With a 4-digit PIN, the new copy can take the whole account over: cards, money, friends and the save.

/// Four digit boxes for typing a PIN. Shows the numbers (no dots), so it's easy to check what was typed.
struct PinField: View {
    @Binding var pin: String
    var label = "PIN"
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            // the real text box sits underneath; the boxes just show what's in it
            TextField("", text: $pin)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($focused)
                .opacity(0.02)
                .onChange(of: pin) { value in
                    let digits = String(value.filter(\.isNumber).prefix(4))
                    if digits != value { pin = digits }
                }
                .accessibilityLabel(label)
            HStack(spacing: 12) {
                ForEach(0..<4, id: \.self) { i in
                    let chars = Array(pin)
                    Text(i < chars.count ? String(chars[i]) : "")
                        .font(.system(size: 28, weight: .bold)).monospacedDigit()
                        .frame(width: 56, height: 64)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .stroke(focused && i == min(chars.count, 3) ? Theme.value : Theme.line, lineWidth: 2))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }
}

/// "Already have an account?" on a fresh copy: username + PIN moves that account here
struct SignBackInView: View {
    @EnvironmentObject var online: Online
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var pin = ""
    @State private var error = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Playing on another copy of Slab Roller? Type that account's username and PIN. Its cards, money, friends and cloud save move to this copy.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                    TextField("username", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 20, weight: .semibold))
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
                    Text("PIN").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.soft)
                    PinField(pin: $pin).frame(maxWidth: .infinity)
                    if !error.isEmpty {
                        Text(error).font(.system(size: 13)).foregroundStyle(Color(hex: 0xff6b6b))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        Task { await signIn() }
                    } label: {
                        Text(busy ? "Signing in…" : "Sign back in")
                            .font(.system(size: 18, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Capsule().fill(Theme.green))
                            .foregroundStyle(Color.white)
                    }
                    .buttonStyle(.springy)
                    .disabled(busy || name.count < 2 || pin.count < 4)
                    .opacity(busy || name.count < 2 || pin.count < 4 ? 0.5 : 1)
                    Text("No PIN on your old copy? Ask Brenden to move your account with the admin tool.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
            .background(AppBackground())
            .navigationTitle("Sign back in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func signIn() async {
        busy = true
        defer { busy = false }
        do {
            try await online.reclaim(username: name, pin: pin)
            Haptics.notify(.success)
            dismiss()
            // once this sheet is gone, the moved cloud save shows up as "Welcome back! Restore my data"
            let online = online
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                await CloudSave.shared.checkWaiting(online: online)
            }
        } catch {
            Haptics.notify(.error)
            pin = ""
            self.error = error.localizedDescription
        }
    }
}

/// Set or change the PIN (typed twice so a slip of the finger can't lock you out)
struct SetPinView: View {
    @EnvironmentObject var online: Online
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var again = ""
    @State private var error = ""
    @State private var busy = false

    private var ready: Bool { pin.count == 4 && again.count == 4 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("If you ever install a fresh copy of Slab Roller, tap \"Sign back in\" and type your username and this PIN. Everything moves to the new copy.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("New PIN").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.soft)
                    PinField(pin: $pin, label: "New PIN").frame(maxWidth: .infinity)
                    Text("Type it again").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.soft)
                    PinField(pin: $again, label: "PIN again").frame(maxWidth: .infinity)
                    if !error.isEmpty {
                        Text(error).font(.system(size: 13)).foregroundStyle(Color(hex: 0xff6b6b))
                    }
                    Button {
                        Task { await save() }
                    } label: {
                        Text(busy ? "Saving…" : "Save PIN")
                            .font(.system(size: 18, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Capsule().fill(Theme.green))
                            .foregroundStyle(Color.white)
                    }
                    .buttonStyle(.springy)
                    .disabled(busy || !ready)
                    .opacity(busy || !ready ? 0.5 : 1)
                    Text("Write it down somewhere safe. Nobody else can see it, not even Brenden.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.soft)
                }
                .padding(20)
            }
            .background(AppBackground())
            .navigationTitle(online.hasPin == true ? "Change PIN" : "Set a PIN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() async {
        guard pin == again else {
            error = "The two PINs don't match."
            again = ""
            Haptics.notify(.error)
            return
        }
        busy = true
        defer { busy = false }
        do {
            try await online.setPin(pin)
            Haptics.notify(.success)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// A one-time nudge in the Friends tab until a PIN is set
struct PinReminderCard: View {
    @EnvironmentObject var online: Online
    // "-autoSetPin 1": screenshot step only
    @State private var setting = UserDefaults.standard.integer(forKey: "autoSetPin") > 0

    var body: some View {
        if online.hasPin == false {
            HStack(spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.value)
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set a sign-in PIN").font(.system(size: 15, weight: .bold))
                    Text("So a fresh copy of the app can get your account back")
                        .font(.system(size: 12)).foregroundStyle(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button { setting = true } label: {
                    Text("Set PIN")
                        .font(.system(size: 14, weight: .bold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Theme.green))
                        .foregroundStyle(.white)
                        .contentShape(Capsule())
                }
                .buttonStyle(.springy)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
            .sheet(isPresented: $setting) { SetPinView().environmentObject(online) }
        }
    }
}
