import SwiftUI
import CoreMotion

/// Tilt to shine: reads how the phone is tilted, so cards and slabs on screen lean with it
/// and their holo shine moves. It slowly gets used to the way you're holding the phone,
/// so only a change in tilt moves the card. Off in Settings ("Tilt phone to shine").
final class MotionTilt {
    static let shared = MotionTilt()

    /// Degrees to add to the card's turn (left/right) and tip (forward/back)
    private(set) var yaw: Double = 0
    private(set) var pitch: Double = 0

    private let manager = CMMotionManager()
    private var users = 0
    private var baseX: Double = 0
    private var baseY: Double = 0
    private var primed = false

    static var enabled: Bool { UserDefaults.standard.object(forKey: "tiltShine") as? Bool ?? true }

    func start() {
        users += 1
        guard users == 1, MotionTilt.enabled, manager.isDeviceMotionAvailable else { return }
        primed = false
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            if !self.primed {
                self.baseX = g.x
                self.baseY = g.y
                self.primed = true
            }
            // the resting position drifts slowly towards how you hold the phone
            self.baseX += (g.x - self.baseX) * 0.015
            self.baseY += (g.y - self.baseY) * 0.015
            let wantYaw: Double = max(-24, min(24, (g.x - self.baseX) * 90))
            let wantPitch: Double = max(-18, min(18, -(g.y - self.baseY) * 70))
            self.yaw += (wantYaw - self.yaw) * 0.25
            self.pitch += (wantPitch - self.pitch) * 0.25
        }
    }

    func stop() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        manager.stopDeviceMotionUpdates()
        yaw = 0
        pitch = 0
    }
}
