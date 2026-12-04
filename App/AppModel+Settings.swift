// AppModel: setup and Settings: notifications and heads-ups, deletion protection and the global Strict lock.
import Foundation
import UserNotifications

extension AppModel {
    // MARK: setup & notifications

    /// Shows iOS's notification request; a "Don't Allow" there switches heads-ups off (Settings can turn them on again).
    func requestNotifications() async {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        if !granted { setHeadsUp(false) }
    }

    /// Whether iOS's notifications are off for Arc Lock (heads-ups can't arrive then).
    static func notificationsOff() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// Heads-ups switched on in Settings: if iOS never asked about notifications (setup was left early, or an older
    /// version), ask now — without waiting for the answer.
    func headsUpOn() async {
        guard await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined else { return }
        Task { await requestNotifications() }
    }

    func finishOnboarding() { commit { $0.onboarded = true } }

    func setHeadsUp(_ on: Bool) { commit { $0.headsUp = on } }

    // MARK: deletion protection

    /// Switching on applies now. Switching off applies now too, unless a block with Strict lock is running or
    /// counting: then it waits until each such block has reset or ended (its own time, not midnight). Never during a
    /// lock-in.
    func setDeletionProtection(_ on: Bool) -> Outcome {
        readClock()
        if on {
            commit { $0.deletionProtection = true; $0.deletionProtectionOffAt = nil }
            return .saved
        }
        if lockInActive, let until = state.lockInUntil {
            return .refused(Self.lockInSettingMessage(until: until))
        }
        guard let at = state.strictHoldsEnd(now: now, calendar: calendar, status: { self.status($0) }), at > now else {
            commit { $0.deletionProtection = false; $0.deletionProtectionOffAt = nil }
            return .saved
        }
        commit { $0.deletionProtectionOffAt = at }
        return .scheduled(at)
    }

    // MARK: strict lock

    /// The global Strict lock. On: blocks marked Strict lock can't be stopped or loosened while they run. Both ways
    /// apply now; switching off keeps each strict block that is running or counting locked until its own reset, or
    /// until its run ends (see `heldRules`). Never switched off during a lock-in.
    func setStrictLock(_ on: Bool) -> Outcome {
        readClock()
        if on {
            commit { $0.strictLock = true; $0.strictLockOffAt = nil; $0.strictUntil = [:] }
            return .saved
        }
        if lockInActive, let until = state.lockInUntil {
            return .refused(Self.lockInSettingMessage(until: until))
        }
        let at = now
        commit { $0.switchStrictOff(now: at, calendar: calendar, status: { self.status($0) }) }
        return .saved
    }
}
