import AVFoundation
import UserNotifications

// Sound effects (made from scratch by tools/make_sounds.py) and grading notifications.

enum Sound: String, CaseIterable {
    case tear, flick, whoosh, reveal, ding, coin, unlock, thud, rise
}

@MainActor
enum SFX {
    private static var players: [Sound: [AVAudioPlayer]] = [:]
    private static var ready = false

    /// Off in More if you'd rather play silently. The phone's silent switch also mutes them.
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: "soundOn") as? Bool ?? true
    }

    private static func setUp() {
        guard !ready else { return }
        ready = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        for sound in Sound.allCases {
            guard let url = Bundle.main.url(forResource: sound.rawValue, withExtension: "wav") else { continue }
            var list: [AVAudioPlayer] = []
            for _ in 0..<3 {
                if let p = try? AVAudioPlayer(contentsOf: url) {
                    p.prepareToPlay()
                    list.append(p)
                }
            }
            players[sound] = list
        }
    }

    static func play(_ sound: Sound, volume: Float = 1, pitch: Float = 1) {
        guard enabled else { return }
        setUp()
        guard let list = players[sound], !list.isEmpty else { return }
        let player: AVAudioPlayer = list.first { !$0.isPlaying } ?? list[0]
        player.volume = volume
        player.enableRate = pitch != 1
        player.rate = pitch
        player.currentTime = 0
        player.play()
    }
}

/// Local notifications for when a card is back from grading
enum GradeAlerts {
    static func ask() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func schedule(_ job: GradingJob) {
        guard let sentAt = job.sentAt else { return }
        let wait: Double = max(1, sentAt.addingTimeInterval(job.duration).timeIntervalSinceNow)
        let content = UNMutableNotificationContent()
        content.title = "Back from grading!"
        content.body = "Your \(job.card.name) is back. Open Tycoon and turn the slab over to see the grade."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)
        let request = UNNotificationRequest(identifier: job.id.uuidString, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }

    static func cancel(_ job: GradingJob) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [job.id.uuidString])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [job.id.uuidString])
    }
}
