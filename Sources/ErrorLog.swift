import Foundation

// Keeps the last 200 problems the app ran into (server errors, failed downloads, crashes),
// so the admin panel can show what broke.

struct LogEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    let date: Date
    let source: String
    let text: String
}

enum ErrorLog {
    private static let key = "error-log-v1"

    static var entries: [LogEntry] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([LogEntry].self, from: data)) ?? []
    }

    static func add(_ source: String, _ text: String) {
        guard !text.isEmpty else { return }
        var list = entries
        // don't repeat the same error over and over
        if let last = list.first, last.source == source, last.text == text, Date().timeIntervalSince(last.date) < 60 { return }
        list.insert(LogEntry(date: Date(), source: source, text: String(text.prefix(2000))), at: 0)
        if list.count > 200 { list.removeLast(list.count - 200) }
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }

    // MARK: Crashes

    private static var crashFile: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("last-crash.txt")
    }

    /// Writes down what happened if the app crashes; the next launch moves it into the log
    static func installCrashCatcher() {
        if let text = try? String(contentsOf: crashFile, encoding: .utf8) {
            add("Crash", text)
            try? FileManager.default.removeItem(at: crashFile)
        }
        crashPath = crashFile.path
        NSSetUncaughtExceptionHandler { e in
            let text = "Exception \(e.name.rawValue): \(e.reason ?? "")\n" + e.callStackSymbols.prefix(25).joined(separator: "\n")
            try? text.write(toFile: crashPath, atomically: false, encoding: .utf8)
        }
        for sig in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE] {
            signal(sig) { s in
                let text = "Crashed (signal \(s)) at \(Date())\n" + Thread.callStackSymbols.prefix(25).joined(separator: "\n")
                try? text.write(toFile: crashPath, atomically: false, encoding: .utf8)
                signal(s, SIG_DFL)
                raise(s)
            }
        }
    }
}

/// Where a crash gets written (kept outside the enum so the crash handler can reach it)
private var crashPath: String = ""
