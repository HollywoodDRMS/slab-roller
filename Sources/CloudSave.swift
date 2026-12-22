import CryptoKit
import SwiftUI

// Cloud save: once you have a username, the app keeps a copy of your whole save on the server
// (packs, collection, Tycoon, binders, achievements, wishlist, play time...). Only you and the admin
// can read it. If a phone is lost or the app gets deleted, the admin can move that copy to your new
// account (Admin > Move a player's data), and the new phone offers to restore it.

struct CloudSaveRow: Codable {
    let player_id: UUID
    var data: String?
    var size: Int?
    var restore_ready: Bool?
    var restore_from: String?
    var updated_at: String?
}

@MainActor
final class CloudSave: ObservableObject {
    static let shared = CloudSave()

    /// Moved data waiting on this phone: the old username it came from
    @Published var waiting: String?
    @Published private(set) var lastSaved: Date? = UserDefaults.standard.object(forKey: "cloudSavedAt") as? Date
    @Published private(set) var lastSize: Int = UserDefaults.standard.integer(forKey: "cloudSavedSize")
    @Published private(set) var busy = false
    @Published var message = ""
    private var checked = false

    private var lastPrint: String {
        get { UserDefaults.standard.string(forKey: "cloudSavedPrint") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "cloudSavedPrint") }
    }

    /// Looks for moved data waiting for this phone
    func checkWaiting(online: Online) async {
        guard online.signedIn, let me = online.me else { return }
        guard let data = try? await online.request("/rest/v1/saves?player_id=eq.\(me.id.uuidString)&select=player_id,restore_ready,restore_from,size"),
              let rows = try? online.decode([CloudSaveRow].self, data) else { return }
        checked = true
        if let row = rows.first, row.restore_ready == true {
            waiting = (row.restore_from ?? "").isEmpty ? "your old account" : row.restore_from
        } else {
            waiting = nil
        }
    }

    /// Uploads the save if it changed. Never runs while moved data is waiting to be restored.
    /// `force` uploads even if nothing changed; `now` skips the few-minutes wait (used when leaving the app)
    func upload(online: Online, force: Bool = false, now: Bool = false) async {
        guard online.signedIn, let me = online.me, !busy else { return }
        if UserDefaults.standard.bool(forKey: "demoVersus") || UserDefaults.standard.bool(forKey: "noUpdateCheck") { return }
        if !checked { await checkWaiting(online: online) }
        guard checked, waiting == nil else { return }
        if !force, !now, let lastSaved, Date().timeIntervalSince(lastSaved) < 3 * 60 { return }
        guard let raw = BackupView.snapshot(stamped: false) else { return }
        let print = SHA256.hash(data: raw).map { String(format: "%02x", $0) }.joined()
        if !force, print == lastPrint { return }
        guard let packed = try? (raw as NSData).compressed(using: .zlib) as Data else { return }
        busy = true
        defer { busy = false }
        let row = CloudSaveRow(player_id: me.id, data: packed.base64EncodedString(), size: raw.count,
                               restore_ready: nil, restore_from: nil, updated_at: ISO8601DateFormatter().string(from: Date()))
        do {
            let body = try JSONEncoder().encode(row)
            _ = try await online.request("/rest/v1/saves?on_conflict=player_id", method: "POST", body: body,
                                         prefer: "resolution=merge-duplicates,return=minimal")
            lastPrint = print
            lastSaved = Date()
            lastSize = packed.count
            UserDefaults.standard.set(lastSaved, forKey: "cloudSavedAt")
            UserDefaults.standard.set(lastSize, forKey: "cloudSavedSize")
            message = ""
        } catch {
            message = "Couldn't save to the cloud: \(error.localizedDescription)"
            ErrorLog.add("Cloud save", message)
        }
    }

    /// Downloads the moved data and puts it on this phone. The app restarts afterwards.
    func restore(online: Online) async -> Bool {
        guard let me = online.me else { return false }
        busy = true
        defer { busy = false }
        do {
            let data = try await online.request("/rest/v1/saves?player_id=eq.\(me.id.uuidString)&select=player_id,data")
            guard let row = try online.decode([CloudSaveRow].self, data).first, let text = row.data,
                  let packed = Data(base64Encoded: text),
                  let raw = try? (packed as NSData).decompressed(using: .zlib) as Data,
                  BackupView.apply(raw) else {
                message = "The saved data couldn't be read."
                return false
            }
            _ = try await online.request("/rest/v1/rpc/finish_restore", method: "POST", body: Data("{}".utf8), prefer: "return=minimal")
            waiting = nil
            lastPrint = ""
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }
}

extension Online {
    /// Change your own username
    func rename(to raw: String) async throws {
        guard let me else { throw OnlineError.off }
        let name = try Online.checkedName(raw)
        let body = try JSONSerialization.data(withJSONObject: ["username": name])
        _ = try await request("/rest/v1/players?id=eq.\(me.id.uuidString)", method: "PATCH", body: body, prefer: "return=minimal")
        await loadMe()
    }

    /// Admin: rename anyone
    func adminRename(_ player: Player, to raw: String) async throws {
        let name = try Online.checkedName(raw)
        let body = try JSONSerialization.data(withJSONObject: ["username": name])
        _ = try await request("/rest/v1/players?id=eq.\(player.id.uuidString)", method: "PATCH", body: body, prefer: "return=minimal")
    }

    /// Admin: move everything from one player to another, then remove the old one
    func adminTransfer(from: String, to: String, keepOldName: Bool) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["from_name": from.trimmingCharacters(in: .whitespaces),
                                                               "to_name": to.trimmingCharacters(in: .whitespaces),
                                                               "keep_old_name": keepOldName])
        let data = try await request("/rest/v1/rpc/admin_transfer", method: "POST", body: body)
        return (try? JSONDecoder().decode(String.self, from: data)) ?? "Done."
    }

    /// Sets (or changes) the 4-digit PIN used to sign back in on a fresh copy of the app
    func setPin(_ pin: String) async throws {
        guard pin.count == 4, pin.allSatisfy(\.isNumber) else { throw OnlineError.server("The PIN is 4 numbers.") }
        let body = try JSONSerialization.data(withJSONObject: ["pin": pin])
        _ = try await request("/rest/v1/rpc/set_pin", method: "POST", body: body, prefer: "return=minimal")
        hasPin = true
    }

    /// Asks the server whether this account has a PIN yet
    func checkPin() async {
        guard signedIn, me != nil,
              let data = try? await request("/rest/v1/rpc/has_pin", method: "POST", body: Data("{}".utf8)) else { return }
        hasPin = (try? JSONDecoder().decode(Bool.self, from: data)) ?? hasPin
    }

    /// Sign back in on a fresh copy: the username and PIN move that whole account into this copy.
    /// Returns true when a cloud save came along (the restore screen then shows up).
    @discardableResult
    func reclaim(username raw: String, pin: String) async throws -> Bool {
        let name = try Online.checkedName(raw)
        guard pin.count == 4, pin.allSatisfy(\.isNumber) else { throw OnlineError.server("The PIN is 4 numbers.") }
        try await ensureSession()
        let body = try JSONSerialization.data(withJSONObject: ["name": name, "pin": pin])
        let data = try await request("/rest/v1/rpc/reclaim_account", method: "POST", body: body)
        let answer: String = (try? JSONDecoder().decode(String.self, from: data)) ?? ""
        guard answer.hasPrefix("ok") else { throw OnlineError.server(answer.isEmpty ? "Couldn't sign back in." : answer) }
        await loadMe()
        hasPin = true
        return answer.contains("save")
    }

    static func checkedName(_ raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespaces)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        guard (2...20).contains(name.count), name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw OnlineError.badName
        }
        return name
    }
}

// MARK: - "Your data is ready" on the new phone

struct RestoreWaitingView: View {
    let from: String
    @EnvironmentObject var online: Online
    @ObservedObject private var cloud = CloudSave.shared
    @Environment(\.dismiss) private var dismiss
    @State private var done = false

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: done ? "checkmark.circle.fill" : "icloud.and.arrow.down.fill")
                .font(.system(size: 56))
                .foregroundStyle(Theme.accentText)
            Text(done ? "All back!" : "Welcome back!")
                .font(.system(size: 28, weight: .heavy))
            Text(done
                 ? "Your cards, money and progress are on this phone again. Close Slab Roller and open it once more to see everything."
                 : "Your saved data from \(from) is ready: packs, collection, Tycoon, binders, achievements and more. Restoring replaces what's on this phone now.")
                .font(.system(size: 16))
                .foregroundStyle(Color.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if !cloud.message.isEmpty {
                Text(cloud.message).font(.system(size: 13)).foregroundStyle(Theme.loss)
            }
            Spacer()
            if done {
                Button {
                    exit(0)
                } label: {
                    Text("Close the app")
                        .font(.system(size: 18, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .glowButton()
                        .foregroundStyle(.white)
                }
            } else {
                Button {
                    Task {
                        if await cloud.restore(online: online) {
                            Haptics.notify(.success)
                            withAnimation { done = true }
                        }
                    }
                } label: {
                    Text(cloud.busy ? "Restoring…" : "Restore my data")
                        .font(.system(size: 18, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .glowButton()
                        .foregroundStyle(.white)
                }
                .disabled(cloud.busy)
                Button("Not now") { dismiss() }
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.soft)
                    .frame(minHeight: 44)
            }
        }
        .padding(24)
        .background(AppBackground())
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(done)
    }
}

// MARK: - Change your username

struct RenameView: View {
    @EnvironmentObject var online: Online
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var error = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Friends see your new name right away. Your cards, money and friends stay the same.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.soft)
                TextField("new username", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 20, weight: .semibold))
                    .padding(14)
                    .fieldWell()
                Text("2–20 letters, numbers or _")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.soft)
                if !error.isEmpty {
                    Text(error).font(.system(size: 13)).foregroundStyle(Theme.loss)
                }
                Button {
                    Task {
                        busy = true
                        defer { busy = false }
                        do {
                            try await online.rename(to: name)
                            Haptics.notify(.success)
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                } label: {
                    Text(busy ? "Saving…" : "Save")
                        .font(.system(size: 18, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .glowButton()
                        .foregroundStyle(.white)
                }
                .disabled(busy || name.trimmingCharacters(in: .whitespaces).count < 2)
                Spacer()
            }
            .padding(20)
            .background(AppBackground())
            .navigationTitle("Change username")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear { name = online.me?.username ?? "" }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - The cloud save screen in More

struct CloudSaveView: View {
    @EnvironmentObject var online: Online
    @ObservedObject private var cloud = CloudSave.shared
    @State private var renaming = false
    @State private var settingPin = false
    @State private var signingBackIn = false

    var body: some View {
        List {
            Section {
                if let me = online.me {
                    HStack {
                        Label("Username", systemImage: "person.fill").labelStyle(.chip(Theme.accent))
                        Spacer()
                        Text(me.username).foregroundStyle(Theme.soft)
                    }
                    Button { renaming = true } label: { Label("Change username", systemImage: "pencil").labelStyle(.chip(Theme.sky)) }
                    Button { settingPin = true } label: {
                        HStack {
                            Label(online.hasPin == true ? "Change sign-in PIN" : "Set a sign-in PIN", systemImage: "lock.shield").labelStyle(.chip(Theme.gold))
                            Spacer()
                            if online.hasPin == true { Text("On").foregroundStyle(Theme.value) }
                        }
                    }
                    Button { signingBackIn = true } label: {
                        Label("Move my old account here", systemImage: "arrow.down.to.line").labelStyle(.chip(Theme.violet))
                    }
                } else {
                    Text("Pick a username in the Friends tab first. The cloud save is tied to it.")
                        .foregroundStyle(Theme.soft)
                }
            } header: {
                Text("Account")
            }
            if online.me != nil {
                Section {
                    HStack {
                        Label("Last saved", systemImage: "icloud.fill").labelStyle(.chip(Theme.sky))
                        Spacer()
                        if let last = cloud.lastSaved {
                            (Text(last, style: .relative) + Text(" ago")).foregroundColor(Theme.soft)
                        } else {
                            Text("Not yet").foregroundStyle(Theme.soft)
                        }
                    }
                    if cloud.lastSize > 0 {
                        HStack {
                            Label("Size", systemImage: "internaldrive").labelStyle(.chip(Theme.orange))
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: Int64(cloud.lastSize), countStyle: .file)).foregroundStyle(Theme.soft)
                        }
                    }
                    Button {
                        Task { await cloud.upload(online: online, force: true) }
                    } label: {
                        Label(cloud.busy ? "Saving…" : "Save now", systemImage: "arrow.up").labelStyle(.chip(Theme.value))
                    }
                    .disabled(cloud.busy || cloud.waiting != nil)
                    if let from = cloud.waiting {
                        Label("Data from \(from) is waiting: open the app again to restore it", systemImage: "icloud.and.arrow.down").labelStyle(.chip(Theme.gold))
                            .foregroundStyle(Theme.accentText)
                    }
                    if !cloud.message.isEmpty {
                        Text(cloud.message).font(.system(size: 13)).foregroundStyle(Theme.loss)
                    }
                } header: {
                    Text("Cloud save")
                } footer: {
                    Text("Saves by itself every few minutes while you play and when you leave the app. On a fresh copy of the app, tap \"Sign back in\" in the Friends tab with your username and PIN to get everything back.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground(Theme.sky, Theme.accent))
        .navigationTitle("Account & cloud save")
        .sheet(isPresented: $renaming) { RenameView() }
        .sheet(isPresented: $settingPin) { SetPinView().environmentObject(online) }
        .sheet(isPresented: $signingBackIn) { SignBackInView().environmentObject(online) }
        .task {
            await cloud.checkWaiting(online: online)
            await online.checkPin()
        }
    }
}

// MARK: - Admin: move a player's data

struct AdminTransferView: View {
    @EnvironmentObject var online: Online
    @State var from: String = ""
    @State private var to = ""
    @State private var keepName = true
    @State private var confirming = false
    @State private var busy = false
    @State private var status = ""

    var body: some View {
        List {
            Section {
                TextField("Old username (lost phone)", text: $from)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("New username (new phone)", text: $to)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Toggle("Give the new account the old name", isOn: $keepName)
            } footer: {
                Text("Moves the cloud save, stats, showcase, friends, feed, trades, gifts and battles to the new account, then removes the old one. The new phone offers to restore everything next time it opens.")
            }
            Section {
                Button {
                    confirming = true
                } label: {
                    Label(busy ? "Moving…" : "Move the data", systemImage: "arrow.right.arrow.left.circle.fill")
                }
                .disabled(busy || from.count < 2 || to.count < 2)
                if !status.isEmpty { Text(status).foregroundStyle(Theme.soft) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Move a player's data")
        .confirmationDialog("Move everything from \(from) to \(to)? \(from) will be removed. This can't be undone.",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Move and remove \(from)", role: .destructive) {
                Task {
                    busy = true
                    defer { busy = false }
                    do {
                        status = try await online.adminTransfer(from: from, to: to, keepOldName: keepName)
                        Haptics.notify(.success)
                    } catch {
                        status = error.localizedDescription
                    }
                }
            }
        }
    }
}
