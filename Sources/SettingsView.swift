import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State private var confirmClear = false
    @State private var keyDraft = ""
    @State private var keySaved = false

    var body: some View {
        NavigationStack {
            Form {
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
                        Text(money(store.kept)).foregroundStyle(Theme.value)
                    }
                } footer: {
                    Text("Money you would have spent on real packs. Every roll here is free.")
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
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("More")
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
