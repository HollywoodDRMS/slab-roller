import SwiftUI
import WidgetKit

// Updates: every time the app opens (and when you come back to it after a while), it reads a
// tiny list on GitHub (manifest.json) that says when each data file last changed, and downloads
// only the ones that are new: card prices, Tycoon sets, the Pokédex, fun facts, the Wife Pack
// and the card of the day. It also checks whether a newer build of the app itself is out.
// (iPhone doesn't let an app replace its own code, so new features still need a reinstall
// with Sideloadly. Everything else arrives by itself.)

struct ContentManifest: Decodable {
    let updated: String
    let files: [String: String]   // file -> fingerprint (changes whenever the file does)
}

struct AppRelease: Identifiable, Equatable {
    let build: Int
    let notes: String
    let page: URL
    let date: Date?
    var id: Int { build }
}

@MainActor
final class Updates: ObservableObject {
    static let shared = Updates()

    enum Phase: Equatable {
        case idle
        case downloading(step: Int, of: Int, what: String)
        case done(summary: String)
        case failed
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lastCheck: Date? = UserDefaults.standard.object(forKey: "updatesLastCheck") as? Date
    @Published private(set) var lastChanged: [String] = UserDefaults.standard.stringArray(forKey: "updatesLastChanged") ?? []
    @Published var newBuild: AppRelease?
    @Published private(set) var latestBuild: Int = UserDefaults.standard.integer(forKey: "updatesLatestBuild")
    private var running = false

    static let base = "https://raw.githubusercontent.com/HollywoodDRMS/slab-roller/pool/"
    static let releaseAPI = URL(string: "https://api.github.com/repos/HollywoodDRMS/slab-roller/releases/tags/latest")!
    static let releasePage = URL(string: "https://github.com/HollywoodDRMS/slab-roller/releases/latest")!

    /// This app's build number (set by GitHub when it builds the app)
    static var installedBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    }

    private var savedPrints: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "updatesPrints") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "updatesPrints") }
    }

    /// The data files, in the order they're downloaded, with the name shown while downloading
    private struct Item {
        let file: String
        let title: String
        let run: () async -> Bool
    }

    private func items(pool: PoolStore, data: TycoonData) -> [Item] {
        [
            Item(file: "pool.json", title: "Card prices") { await pool.refresh() },
            Item(file: "sets/index.json", title: "Tycoon sets") { await data.refresh() },
            Item(file: "dex.json", title: "Pokédex") { await Dex.shared.refresh() },
            Item(file: "facts.json", title: "Fun facts") { await Facts.shared.refresh() },
            Item(file: "wife.json", title: "Wife Pack") { await WifeCards.shared.refresh() },
            Item(file: "daily.json", title: "Card of the day") {
                WidgetCenter.shared.reloadAllTimelines()
                return true
            },
        ]
    }

    /// Checks for new data and downloads what changed. `force` checks even if it just did.
    func check(pool: PoolStore, data: TycoonData, force: Bool = false) async {
        guard !running else { return }
        // the screen checker turns this off so the bar doesn't come and go while it looks at screens
        if UserDefaults.standard.bool(forKey: "noUpdateCheck") { return }
        if !force, let lastCheck, Date().timeIntervalSince(lastCheck) < 20 * 60 { return }
        running = true
        defer { running = false }

        async let release = fetchRelease()
        let manifest = await fetchManifest()
        let all = items(pool: pool, data: data)
        var prints = savedPrints
        let todo: [Item]
        if let manifest {
            todo = all.filter { item in
                guard let print = manifest.files[item.file] else { return false }
                return prints[item.file] != print || !haveLocalCopy(item.file)
            }
        } else {
            // no list (offline, or GitHub hiccup): at least try today's prices once in a while
            todo = all.filter { $0.file == "pool.json" || (!Dex.shared.ready && $0.file == "dex.json") }
        }

        var changed: [String] = []
        var anyFailed = false
        for (i, item) in todo.enumerated() {
            withAnimation(.easeOut(duration: 0.2)) {
                phase = .downloading(step: i + 1, of: todo.count, what: item.title)
            }
            if await item.run() {
                changed.append(item.title)
                if let p = manifest?.files[item.file] { prints[item.file] = p }
            } else {
                anyFailed = true
            }
        }
        savedPrints = prints

        lastCheck = Date()
        UserDefaults.standard.set(lastCheck, forKey: "updatesLastCheck")
        if !changed.isEmpty {
            lastChanged = changed
            UserDefaults.standard.set(changed, forKey: "updatesLastChanged")
        }

        if let found = await release {
            latestBuild = found.build
            UserDefaults.standard.set(found.build, forKey: "updatesLatestBuild")
            let dismissed = UserDefaults.standard.integer(forKey: "updatesDismissedBuild")
            if Updates.installedBuild > 0, found.build > Updates.installedBuild, found.build > dismissed {
                newBuild = found
            }
        }

        if todo.isEmpty {
            phase = .idle
            return
        }
        withAnimation(.easeOut(duration: 0.25)) {
            phase = changed.isEmpty && anyFailed ? .failed : .done(summary: changed.isEmpty ? "Already up to date" : "Updated " + Updates.list(changed))
        }
        try? await Task.sleep(nanoseconds: 2_600_000_000)
        withAnimation(.easeIn(duration: 0.3)) { phase = .idle }
    }

    func dismissNewBuild() {
        if let newBuild { UserDefaults.standard.set(newBuild.build, forKey: "updatesDismissedBuild") }
        newBuild = nil
    }

    /// "card prices, Pokédex and fun facts"
    static func list(_ names: [String]) -> String {
        let lower = names.map { $0 == "Pokédex" || $0 == "Tycoon sets" || $0 == "Wife Pack" ? $0 : $0.lowercased() }
        if lower.count <= 1 { return lower.first ?? "" }
        return lower.dropLast().joined(separator: ", ") + " and " + (lower.last ?? "")
    }

    private func haveLocalCopy(_ file: String) -> Bool {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        switch file {
        case "daily.json": return true
        default: return FileManager.default.fileExists(atPath: docs.appendingPathComponent(file).path)
        }
    }

    private func fetchManifest() async -> ContentManifest? {
        guard let url = URL(string: Updates.base + "manifest.json?t=\(Int(Date().timeIntervalSince1970 / 60))") else { return nil }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(ContentManifest.self, from: data)
    }

    /// The newest app build on GitHub ("Slab Roller build 72")
    private func fetchRelease() async -> AppRelease? {
        var request = URLRequest(url: Updates.releaseAPI)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = json["name"] as? String else { return nil }
        let digits = name.split(whereSeparator: { !$0.isNumber }).last.flatMap { Int($0) } ?? 0
        guard digits > 0 else { return nil }
        let page = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? Updates.releasePage
        let date = (json["published_at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        return AppRelease(build: digits, notes: (json["body"] as? String) ?? "", page: page, date: date)
    }
}

// MARK: - The little bar at the top while updating

struct UpdateBanner: View {
    @ObservedObject var updates = Updates.shared

    var body: some View {
        Group {
            switch updates.phase {
            case .idle:
                EmptyView()
            case let .downloading(step, total, what):
                pill {
                    ProgressView().controlSize(.small).tint(Theme.value)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Downloading updates · \(what)")
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.12))
                                Capsule().fill(Theme.value)
                                    .frame(width: geo.size.width * CGFloat(step - 1) / CGFloat(max(total, 1)) + geo.size.width / CGFloat(max(total, 1)) * 0.5)
                                    .animation(.easeOut(duration: 0.4), value: step)
                            }
                        }
                        .frame(height: 3)
                    }
                    Text("\(step)/\(total)")
                        .font(.system(size: 12, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.soft)
                }
            case let .done(summary):
                pill {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.value)
                    Text(summary)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                }
            case .failed:
                pill {
                    Image(systemName: "wifi.exclamationmark").foregroundStyle(Theme.gold)
                    Text("Couldn't download updates. Trying again later.")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                }
            }
        }
        .transition(.move(edge: .top).combined(with: .opacity))
        .allowsHitTesting(false)
    }

    private func pill<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 10) { content() }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: 360)
            .background(
                Capsule().fill(Color(hex: 0x14201c).opacity(0.97))
                    .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
            )
            .overlay(Capsule().stroke(Theme.value.opacity(0.35), lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, 4)
    }
}

// MARK: - A newer app build is out

struct NewBuildView: View {
    let release: AppRelease
    @ObservedObject private var updates = Updates.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(systemName: "arrow.down.app.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(Theme.value)
                        .frame(width: 60, height: 60)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.value.opacity(0.14)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("New version out").font(.system(size: 22, weight: .heavy))
                        Text("Build \(release.build) · you have build \(Updates.installedBuild)")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.soft)
                    }
                }
                .padding(.top, 24)

                if !release.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("What's new").font(.system(size: 15, weight: .bold))
                        Text(release.notes)
                            .font(.system(size: 14))
                            .foregroundStyle(Color.white.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("How to update").font(.system(size: 15, weight: .bold))
                    step(1, "On your computer, download SlabRoller.ipa from the GitHub page.")
                    step(2, "Open Sideloadly, plug in your iPhone and install it, the same way as before.")
                    step(3, "Don't delete the app first. Installing over the top keeps your collection, money and friends.")
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))

                Text("New cards, prices, Pokédex entries and events already download by themselves when you open the app. Only new features need this.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.soft)

                Button {
                    openURL(release.page)
                } label: {
                    Label("Open the GitHub page", systemImage: "safari")
                        .font(.system(size: 17, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.green))
                        .foregroundStyle(.white)
                }
                Button {
                    updates.dismissNewBuild()
                } label: {
                    Text("Later")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(Theme.soft)
                }
            }
            .padding(.horizontal, 20)
        }
        .background(AppBackground())
        .preferredColorScheme(.dark)
        // closing it any way counts as "later": it won't pop up again for this build
        .onDisappear { UserDefaults.standard.set(release.build, forKey: "updatesDismissedBuild") }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.system(size: 13, weight: .heavy))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Theme.value.opacity(0.2)))
                .foregroundStyle(Theme.value)
            Text(text)
                .font(.system(size: 14))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - The "Updates" screen in More

struct UpdatesView: View {
    @EnvironmentObject var pool: PoolStore
    @EnvironmentObject var data: TycoonData
    @ObservedObject private var updates = Updates.shared
    @ObservedObject private var dex = Dex.shared

    var body: some View {
        List {
            Section {
                HStack {
                    Label("App build", systemImage: "iphone")
                    Spacer()
                    Text("\(Updates.installedBuild)").foregroundStyle(Theme.soft).monospacedDigit()
                }
                if updates.latestBuild > Updates.installedBuild, Updates.installedBuild > 0 {
                    Link(destination: Updates.releasePage) {
                        Label("Build \(updates.latestBuild) is out: how to update", systemImage: "arrow.down.app.fill")
                            .foregroundStyle(Theme.value)
                    }
                } else if updates.latestBuild > 0 {
                    Label("You have the newest build", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(Theme.value)
                }
            } header: {
                Text("App")
            } footer: {
                Text("iPhone doesn't let apps replace their own code, so new features still need a reinstall with Sideloadly.")
            }

            Section {
                row("Card prices", icon: "dollarsign.circle", value: pool.updated)
                row("Tycoon sets", icon: "building.columns", value: data.updated)
                row("Pokédex", icon: "book.closed", value: dex.updated)
                HStack {
                    Label("Last check", systemImage: "clock")
                    Spacer()
                    if let last = updates.lastCheck {
                        (Text(last, style: .relative) + Text(" ago")).foregroundColor(Theme.soft)
                    } else {
                        Text("Never").foregroundStyle(Theme.soft)
                    }
                }
                if !updates.lastChanged.isEmpty {
                    HStack(alignment: .top) {
                        Label("Last download", systemImage: "arrow.down.circle")
                        Spacer()
                        Text(Updates.list(updates.lastChanged))
                            .foregroundStyle(Theme.soft)
                            .multilineTextAlignment(.trailing)
                    }
                }
                Button {
                    Task { await updates.check(pool: pool, data: data, force: true) }
                } label: {
                    Label("Check for updates now", systemImage: "arrow.clockwise")
                }
            } header: {
                Text("Cards and data")
            } footer: {
                Text("Every time you open Slab Roller it checks GitHub and downloads only what changed: prices (daily), new sets, the Pokédex, fun facts, the Wife Pack and the card of the day.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Updates")
    }

    private func row(_ title: String, icon: String, value: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text(Updates.niceDate(value)).foregroundStyle(Theme.soft)
        }
    }
}

extension Updates {
    /// "2026-12-16" -> "Dec 16, 2026"
    static func niceDate(_ text: String) -> String {
        guard text.count >= 10 else { return text.isEmpty ? "–" : text }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        guard let d = f.date(from: String(text.prefix(10))) else { return text }
        let out = DateFormatter()
        out.dateStyle = .medium
        return out.string(from: d)
    }
}
