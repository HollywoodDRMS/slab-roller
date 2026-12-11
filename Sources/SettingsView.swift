import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State private var confirmClear = false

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
                    Button("Clear collection and stats", role: .destructive) { confirmClear = true }
                }

                Section("About") {
                    Text("Prices are PriceCharting market prices for each card at grades 7 to 10, copied on Dec 11, 2026. They don't update by themselves.")
                    Text("Card pictures come from the free Pokémon TCG API.")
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
            .confirmationDialog("Clear every slab and reset your stats?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear everything", role: .destructive) { store.clear() }
                Button("Keep them", role: .cancel) {}
            }
        }
    }
}
