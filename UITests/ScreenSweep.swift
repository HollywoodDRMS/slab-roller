import XCTest

/// Opens every screen of the app on the test iPhone, scrolls each one down, takes screenshots, and checks:
/// - every button fits inside the screen's width (nothing pokes off the side)
/// - Apple's own layout audit: text that's cut off, and buttons too small to tap
final class ScreenSweep: XCTestCase {
    struct Screen {
        let name: String
        let args: [String]
        var wait: UInt32 = 6
        var pages = 4
    }

    static let screens: [Screen] = [
        Screen(name: "packs", args: ["-startTab", "0"]),
        Screen(name: "advent", args: ["-startTab", "0", "-autoAdvent", "1"], wait: 8, pages: 2),
        Screen(name: "advent-open", args: ["-startTab", "0", "-autoAdvent", "2"], wait: 10, pages: 1),
        Screen(name: "card-of-day", args: ["-startTab", "0", "-autoDaily", "1"], wait: 10, pages: 3),
        Screen(name: "pack-wife", args: ["-startTab", "0", "-startPack", "0"], pages: 2),
        Screen(name: "pack-grail", args: ["-startTab", "0", "-startPack", "14"], pages: 2),
        // 5 packs at once: pages are taken mid-reveal, where the "1 of 5" and Skip buttons show
        Screen(name: "rip-five", args: ["-startTab", "0", "-startPack", "2", "-autoOpen", "1", "-autoCount", "5", "-ciBalance", "5000"], wait: 9, pages: 1),
        Screen(name: "rip-five-late", args: ["-startTab", "0", "-startPack", "2", "-autoOpen", "1", "-autoCount", "5", "-ciBalance", "5000"], wait: 14, pages: 1),
        Screen(name: "rip-wait", args: ["-startTab", "0", "-startPack", "5", "-autoOpen", "1", "-ciSlowPictures", "1", "-ciBalance", "5000"], wait: 8, pages: 1),
        Screen(name: "rip", args: ["-startTab", "0", "-startPack", "5", "-autoOpen", "1", "-ciBalance", "5000"], wait: 22, pages: 2),
        Screen(name: "roll", args: ["-startTab", "0", "-autoRoll", "1"], wait: 10, pages: 2),
        Screen(name: "friends", args: ["-startTab", "1", "-demoVersus", "1"]),
        Screen(name: "friends-live", args: ["-startTab", "1", "-demoVersus", "1", "-autoLive", "1"], wait: 10),
        Screen(name: "ladder", args: ["-startTab", "1", "-demoVersus", "1", "-autoLadder", "1"], wait: 10),
        Screen(name: "friends-play", args: ["-startTab", "1", "-demoVersus", "1", "-autoPlayTab", "1"], wait: 9, pages: 2),
        Screen(name: "join", args: ["-startTab", "1"], pages: 1),
        Screen(name: "sign-back-in", args: ["-startTab", "1", "-autoSignBackIn", "1"], wait: 7, pages: 1),
        Screen(name: "set-pin", args: ["-startTab", "1", "-demoVersus", "1", "-autoSetPin", "1"], wait: 8, pages: 1),
        Screen(name: "gift", args: ["-startTab", "1", "-demoGift", "1"], wait: 10, pages: 1),
        Screen(name: "collection", args: ["-startTab", "2", "-seedPack", "9"]),
        Screen(name: "card-viewer", args: ["-startTab", "2", "-seedPack", "9", "-autoTilt", "1"], wait: 9, pages: 1),
        Screen(name: "fun-facts", args: ["-startTab", "2", "-seedPack", "9", "-autoTilt", "1", "-autoFacts", "1"], wait: 12, pages: 2),
        Screen(name: "forge", args: ["-startTab", "2", "-seedPack", "9", "-autoForge", "1"], wait: 10),
        Screen(name: "forge-big-pick", args: ["-startTab", "2", "-autoForge", "20"], wait: 13, pages: 1),
        Screen(name: "forge-big", args: ["-startTab", "2", "-autoForge", "20"], wait: 21, pages: 1),
        Screen(name: "together", args: ["-startTab", "2", "-demoAlbum", "1", "-autoBinder", "1", "-demoTogether", "1"], wait: 16, pages: 1),
        Screen(name: "together-page", args: ["-startTab", "2", "-demoAlbum", "1", "-autoBinder", "1", "-demoTogether", "2"], wait: 22, pages: 2),
        Screen(name: "binders", args: ["-startTab", "2", "-demoAlbum", "1", "-autoBinder", "1"], wait: 12),
        Screen(name: "binder-page", args: ["-startTab", "2", "-demoAlbum", "1", "-autoBinder", "2"], wait: 16, pages: 2),
        Screen(name: "master-pick", args: ["-startTab", "2", "-demoAlbum", "1", "-autoBinder", "1", "-autoMasterPick", "1"], wait: 12, pages: 1),
        Screen(name: "master-set", args: ["-startTab", "2", "-demoAlbum", "1", "-autoBinder", "1", "-autoMaster", "25"], wait: 18, pages: 3),
        Screen(name: "value-chart", args: ["-startTab", "2", "-seedPack", "9", "-demoAlbum", "1", "-autoValueChart", "1"], wait: 10, pages: 2),
        Screen(name: "badges", args: ["-startTab", "2", "-demoAlbum", "1", "-autoBadges", "1"], wait: 14, pages: 3),
        Screen(name: "real-cards", args: ["-startTab", "2", "-autoRealCards", "1"], wait: 20, pages: 1),
        Screen(name: "pokedex", args: ["-startTab", "2", "-demoAlbum", "1", "-autoDex", "1"], wait: 12, pages: 2),
        Screen(name: "dex-entry", args: ["-startTab", "2", "-demoAlbum", "1", "-autoDex", "1", "-dexShowAll", "1", "-autoDexEntry", "25"], wait: 16, pages: 5),
        Screen(name: "dex-eevee", args: ["-startTab", "2", "-demoAlbum", "1", "-autoDex", "1", "-dexShowAll", "1", "-autoDexEntry", "133"], wait: 16, pages: 4),
        Screen(name: "dex-locked", args: ["-startTab", "2", "-demoAlbum", "1", "-autoDex", "1", "-autoDexEntry", "1025"], wait: 16, pages: 2),
        Screen(name: "more", args: ["-startTab", "3"]),
        Screen(name: "updates", args: ["-startTab", "3", "-autoUpdates", "1"], wait: 12, pages: 1),
        Screen(name: "search", args: ["-startTab", "3", "-autoSearch", "Pikachu"], wait: 10, pages: 2),
        Screen(name: "higher-lower", args: ["-startTab", "3", "-autoHL", "1"], wait: 9, pages: 2),
        Screen(name: "guess", args: ["-startTab", "3", "-autoGuess", "1"], wait: 9, pages: 2),
        Screen(name: "icons", args: ["-startTab", "3", "-autoIcons", "1"], pages: 2),
        Screen(name: "recap", args: ["-startTab", "3", "-demoAlbum", "1", "-autoRecap", "1"], wait: 9, pages: 1),
        Screen(name: "time-played", args: ["-startTab", "3", "-autoTime", "1"], pages: 2),
        Screen(name: "card-backs", args: ["-startTab", "3", "-autoBacks", "1"], pages: 2),
        Screen(name: "admin", args: ["-startTab", "3", "-demoAdmin", "1"], wait: 8, pages: 6),
        Screen(name: "tycoon", args: ["-startTab", "4"]),
        Screen(name: "tycoon-shop", args: ["-startTab", "4", "-autoShop", "1"], wait: 9),
        Screen(name: "mystery", args: ["-startTab", "4", "-autoMystery", "1"], wait: 9, pages: 2),
        Screen(name: "tycoon-open", args: ["-startTab", "4", "-autoTycoon", "1", "-ciBalance", "5000"], wait: 16, pages: 2),
        Screen(name: "tycoon-30th", args: ["-startTab", "4", "-autoTycoon", "1", "-autoTycoonSet", "30th Celebration", "-ciBalance", "5000"], wait: 16, pages: 2),
        Screen(name: "tycoon-onepiece", args: ["-startTab", "4", "-autoTycoon", "2", "-ciBalance", "5000"], wait: 18, pages: 2),
        Screen(name: "tycoon-manga", args: ["-startTab", "4", "-autoTycoon", "2", "-autoTycoonSet", "Romance Dawn", "-ciManga", "1",
                                            "-ciBalance", "5000"], wait: 18, pages: 2),
        Screen(name: "tycoon-japan", args: ["-startTab", "4", "-autoTycoon", "3", "-ciBalance", "5000"], wait: 16, pages: 2),
        Screen(name: "vintage-shop", args: ["-startTab", "4", "-autoTycoon", "1", "-autoTycoonSet", "Unseen Forces", "-ciBalance", "100"], wait: 14, pages: 2),
        Screen(name: "vintage-open", args: ["-startTab", "4", "-autoTycoon", "1", "-autoTycoonSet", "Unseen Forces", "-ciBalance", "5000"], wait: 16, pages: 2),
        Screen(name: "bulk-amount", args: ["-startTab", "4", "-autoTycoon", "1", "-autoBulk", "10", "-autoBulkLook", "1", "-ciBalance", "50000"], wait: 14, pages: 2),
        Screen(name: "bulk-opening", args: ["-startTab", "4", "-autoTycoon", "1", "-autoBulk", "10", "-ciBalance", "50000"], wait: 16, pages: 1),
        Screen(name: "bulk-results", args: ["-startTab", "4", "-autoTycoon", "1", "-autoBulk", "10", "-ciBalance", "50000"], wait: 34, pages: 4),
        Screen(name: "bulk-onepiece", args: ["-startTab", "4", "-autoTycoon", "2", "-autoBulk", "3", "-ciBalance", "50000"], wait: 34, pages: 2),
        Screen(name: "vault", args: ["-startTab", "4", "-autoVault", "1", "-ciBalance", "50000"], wait: 10, pages: 3),
        Screen(name: "grading", args: ["-startTab", "4", "-autoGrade", "1"], wait: 12, pages: 2),
        Screen(name: "ar-slab", args: ["-startTab", "2", "-seedPack", "9", "-autoTilt", "1", "-autoAR", "1"], wait: 14, pages: 1),  // last: the AR view can stop the whole check on the simulator
    ]

    /// The screens are checked in small groups, one test each, with a time limit per test:
    /// if one screen freezes, only its own group stops and the rest still get checked
    static let groupSize = 7

    func test01() { sweep(group: 0) }
    func test02() { sweep(group: 1) }
    func test03() { sweep(group: 2) }
    func test04() { sweep(group: 3) }
    func test05() { sweep(group: 4) }
    func test06() { sweep(group: 5) }
    func test07() { sweep(group: 6) }
    func test08() { sweep(group: 7) }
    func test09() { sweep(group: 8) }
    func test10() { sweep(group: 9) }

    private func sweep(group: Int) {
        continueAfterFailure = true
        var problems: [String] = []
        let only = ProcessInfo.processInfo.environment["SWEEP_ONLY"].map { Set($0.split(separator: ",").map(String.init)) }
        let mine = Self.screens.enumerated().filter { $0.offset / Self.groupSize == group }.map(\.element)
        if mine.isEmpty { return }
        for screen in mine where only == nil || only!.contains(screen.name) {
            let app = XCUIApplication()
            // skip the startup download (its bar comes and goes and confuses the checks), except on the Updates screen
            app.launchArguments = screen.args + (screen.name == "updates" ? [] : ["-noUpdateCheck", "1"])
            app.launch()
            // the simulator sometimes fails to start the app right after closing it: try once more
            if !app.wait(for: .runningForeground, timeout: 15) {
                sleep(3)
                app.launch()
            }
            sleep(screen.wait)
            // the "you've kept $1,000" popup covers the screen: close it like a player would
            let bulk = screen.name.hasPrefix("bulk") || screen.name == "vault"
            for _ in 0..<4 where bulk && app.buttons["Nice!"].waitForExistence(timeout: 2) {
                app.buttons["Nice!"].tap()
                sleep(1)
            }
            let width = app.windows.firstMatch.frame.width
            let height = app.windows.firstMatch.frame.height
            var lastLook = ""
            for page in 0..<screen.pages {
                // stop when scrolling didn't move anything
                // read the whole screen once (asking for each button one by one is slow and can miss ones that just disappeared)
                var buttons: [(String, CGRect)] = []
                var texts: [String] = []
                if let root = try? app.snapshot() {
                    var stack: [XCUIElementSnapshot] = [root]
                    while let e = stack.popLast() {
                        if e.elementType == .button { buttons.append((e.label, e.frame)) }
                        if e.elementType == .staticText && texts.count < 12 { texts.append("\(e.label)@\(Int(e.frame.minY))") }
                        stack.append(contentsOf: e.children.reversed())
                    }
                }
                let look = texts.joined(separator: "|")
                if page > 0 && look == lastLook { break }
                lastLook = look
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "\(screen.name)-\(page)"
                shot.lifetime = .keepAlways
                add(shot)
                for (label, f) in buttons {
                    if f.isEmpty || f.maxY < 0 || f.minY > height { continue }
                    if f.minX < -1 || f.maxX > width + 1 {
                        problems.append("\(screen.name) p\(page): button '\(label)' goes off the side (x \(Int(f.minX)) to \(Int(f.maxX)), screen \(Int(width)))")
                    }
                }
                if #available(iOS 17.0, *) {
                    do {
                        try app.performAccessibilityAudit(for: [.textClipped, .hitRegion]) { issue in
                            let kind = issue.auditType == .textClipped ? "text cut off" : "too small to tap"
                            // read the element through a snapshot: if it just disappeared, this fails quietly
                            let snap = try? issue.element?.snapshot()
                            let label = snap?.label ?? issue.compactDescription
                            let frame = snap.map { "x \(Int($0.frame.minX))-\(Int($0.frame.maxX)) y \(Int($0.frame.minY))" } ?? ""
                            problems.append("\(screen.name) p\(page): \(kind): '\(label)' \(frame)")
                            return true
                        }
                    } catch {
                        problems.append("\(screen.name) p\(page): audit didn't run (\(error.localizedDescription))")
                    }
                }
                if page < screen.pages - 1 {
                    if bulk {
                        // from low on the screen: the pack at the top turns when it's dragged
                        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
                    } else {
                        app.swipeUp()
                    }
                    sleep(1)
                }
            }
            // close the app; if the simulator won't, note it and carry on with the next screen
            XCTExpectFailure("closing the app sometimes fails on the simulator", strict: false) {
                app.terminate()
            }
            _ = app.wait(for: .notRunning, timeout: 15)
            sleep(2)
        }
        print("SWEEP-REPORT-START")
        for p in problems { print("SWEEP: \(p)") }
        print("SWEEP-REPORT-END (\(problems.count) problems)")
        let report = XCTAttachment(string: problems.joined(separator: "\n"))
        report.name = "report-\(group + 1)"
        report.lifetime = .keepAlways
        add(report)
    }
}
