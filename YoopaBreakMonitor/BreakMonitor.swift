import DeviceActivity
import FamilyControls
import Foundation

final class BreakMonitor: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        reconcileShield(for: activity)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        reconcileShield(for: activity)
    }

    private func reconcileShield(for activity: DeviceActivityName) {
        guard activity == BlockingSchedule.activity, let window = BlockingSchedule.window else { return }
        let now = Date.now
        // Reapply only if Yoopa recently confirmed a lock outside the break.
        let shouldLock = !window.contains(now) && BlockingSchedule.lockExpiry > now
            && AuthorizationCenter.shared.authorizationStatus == .approved
        BlockingSchedule.applyShield(shouldLock)
    }
}
