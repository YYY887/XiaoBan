import AudioToolbox
@preconcurrency import CoreMotion
import Combine
import Foundation

@MainActor
final class FallDetector: ObservableObject {
    @Published var isEnabled = true
    @Published var fallAlertActive = false
    @Published var countdownSeconds = 15
    @Published var lastImpactG: Double = 0.0

    private let motionManager = CMMotionManager()
    private var countdownTask: Task<Void, Never>?
    private var onConfirmedFall: ((Double) -> Void)?
    private var lastFreeFallAt: CFAbsoluteTime = 0
    private var cooldownUntil: CFAbsoluteTime = 0

    func startMonitoring(onConfirmedFall: @escaping @MainActor (Double) -> Void) {
        self.onConfirmedFall = onConfirmedFall
        guard isEnabled, motionManager.isAccelerometerAvailable else { return }
        motionManager.accelerometerUpdateInterval = 0.05
        motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let self, let acc = data?.acceleration else { return }
            guard !self.fallAlertActive, self.isEnabled else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now >= self.cooldownUntil else { return }

            let g = sqrt(acc.x * acc.x + acc.y * acc.y + acc.z * acc.z)
            if g < 0.55 {
                self.lastFreeFallAt = now
            }
            let hadRecentFreeFall = (now - self.lastFreeFallAt) <= 0.8
            // 结合“失重后撞击 (>= 2.9g)”或“剧烈撞击 (>= 3.6g)”判定，避免日常拿放/走路误触
            if (hadRecentFreeFall && g >= 2.9) || g >= 3.6 {
                self.lastFreeFallAt = 0
                self.triggerFallCountdown(gForce: g)
            }
        }
    }

    func stopMonitoring() {
        motionManager.stopAccelerometerUpdates()
    }

    func triggerFallCountdown(gForce: Double = 2.8) {
        guard !fallAlertActive else { return }
        lastImpactG = gForce
        fallAlertActive = true
        countdownSeconds = 15

        countdownTask?.cancel()
        countdownTask = Task { [weak self] in
            while let self, self.fallAlertActive, self.countdownSeconds > 0, !Task.isCancelled {
                AudioServicesPlaySystemSound(1005)
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                try? await Task.sleep(for: .seconds(1.0))
                if self.fallAlertActive {
                    self.countdownSeconds -= 1
                }
            }
            if let self, self.fallAlertActive, self.countdownSeconds <= 0 {
                self.confirmFallNow()
            }
        }
    }

    func cancelFall() {
        countdownTask?.cancel()
        countdownTask = nil
        fallAlertActive = false
        countdownSeconds = 15
        cooldownUntil = CFAbsoluteTimeGetCurrent() + 10.0
    }

    func confirmFallNow() {
        countdownTask?.cancel()
        countdownTask = nil
        fallAlertActive = false
        onConfirmedFall?(lastImpactG)
    }
}
