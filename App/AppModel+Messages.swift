// AppModel: the texts shown when a change is refused or has to wait, and iOS's monitoring errors in words.
import DeviceActivity
import Foundation

extension AppModel {
    static func lockedMessage(until: Date, reason: LockReason, now: Date) -> String {
        let when = Fmt.moment(until, now: now)
        switch reason {
        case .running, .session: return String(localized: "This block is running. It can't be changed until \(when).")
        case .atPlace: return String(localized: "This block runs until you leave. It can't be changed before then.")
        case .reached: return String(localized: "This limit is used up. It can't be changed until \(when).")
        case .onBreak: return String(localized: "This time-out is on a break. It can't be changed until \(when).")
        case .lockIn: return String(localized: "You're locked in through \(Fmt.lastDay(endingAt: until)). Until then you can only add apps and websites to a block.")
        }
    }

    /// A looser change refused during a lock-in.
    static func lockInLooserMessage(until: Date) -> String {
        String(localized: "You're locked in through \(Fmt.lastDay(endingAt: until)). Until then a block can only get stricter, not looser.")
    }

    /// Deleting refused during a lock-in.
    static func lockInDeleteMessage(until: Date) -> String {
        String(localized: "You're locked in through \(Fmt.lastDay(endingAt: until)). Blocks can't be deleted until then.")
    }

    /// Stopping refused during a lock-in.
    static func lockInStopMessage(until: Date) -> String {
        String(localized: "You're locked in through \(Fmt.lastDay(endingAt: until)). Blocks can't be stopped until then.")
    }

    /// The editor's note on a block during a lock-in.
    static func lockInEditMessage(until: Date) -> String {
        String(localized: "You're locked in through \(Fmt.lastDay(endingAt: until)). Stricter changes apply now. Nothing can be loosened or deleted until then.")
    }

    /// A setting (Strict lock, deletion protection) refused during a lock-in.
    static func lockInSettingMessage(until: Date) -> String {
        String(localized: "You're locked in through \(Fmt.lastDay(endingAt: until)). This setting can't be changed until then.")
    }

    /// The editor's note on a locked block: what can't change until when, and that apps and websites can still be added.
    static func addOnlyMessage(until: Date, reason: LockReason, now: Date) -> String {
        let when = Fmt.moment(until, now: now)
        switch reason {
        case .running, .session: return String(localized: "This block is running. You can add apps and websites now; nothing else can change until \(when).")
        case .atPlace: return String(localized: "This block runs until you leave. You can add apps and websites now; nothing else can change before then.")
        case .reached: return String(localized: "This limit is used up. You can add apps and websites now; nothing else can change until \(when).")
        case .onBreak: return String(localized: "This time-out is on a break. You can add apps and websites now; nothing else can change until \(when).")
        case .lockIn: return String(localized: "You're locked in through \(Fmt.lastDay(endingAt: until)). You can add apps and websites now; nothing else can change until then.")
        }
    }

    static func describe(_ error: Error) -> String {
        if let e = error as? DeviceActivityCenter.MonitoringError {
            switch e {
            case .excessiveActivities: return String(localized: "Too many blocks for iOS to watch. Delete one.")
            case .intervalTooShort: return String(localized: "A block must last at least 15 minutes.")
            case .intervalTooLong: return String(localized: "That block is longer than iOS allows.")
            case .unauthorized: return String(localized: "Screen Time access is off. Turn it on again to keep blocking.")
            default: return error.localizedDescription
            }
        }
        return error.localizedDescription
    }
}
