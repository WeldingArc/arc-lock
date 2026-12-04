// AppModel: Lock in. For 1 to 14 days blocks can only get stricter (nothing is loosened, stopped or deleted) and no
// app can be deleted.
import Foundation

extension AppModel {
    /// Why a lock-in of `days` days can't start now, or nil when it can (asked before the warning and the hold).
    func lockInRefusal(days: Int, end: Date? = nil) -> String? {
        guard state.strictLock else {
            return String(localized: "Lock-in needs Strict lock. Turn Strict lock on in Settings first.")
        }
        guard Limits.lockInDays.contains(days) else { return String(localized: "A lock-in lasts 1 to 14 days.") }
        if let current = state.lockInUntil, current >= end ?? lockInEnd(days: days), current > Date() {
            return String(localized: "A lock-in can be made longer, never shorter.")
        }
        return nil
    }

    /// The end of the day `days` days from today (also what the Lock in screens show).
    func lockInEnd(days: Int) -> Date {
        #if QA
        // Arc Lock QA on a real iPhone: launched with `-qaLockInMinutes 3`, a lock-in lasts that long, so a phone test
        // can live through one (a real lock-in lasts at least a day, and no app can be deleted meanwhile). Never in
        // the App Store app: QA builds only.
        let qaMinutes = UserDefaults.standard.integer(forKey: "qaLockInMinutes")
        if qaMinutes > 0 { return Date().addingTimeInterval(TimeInterval(qaMinutes * 60)) }
        #endif
        return calendar.date(byAdding: .day, value: days + 1, to: calendar.startOfDay(for: Date()))!
    }

    /// Locks every rule and stops app deletion through the end of the day `days` days from today (14 at most), or
    /// through `shownEnd` — the end the confirmation screen showed — if midnight passed while it was open: that's
    /// what the person agreed to (never later than allowed).
    func startLockIn(days: Int, shownEnd: Date? = nil) -> Outcome {
        readClock()
        var end = lockInEnd(days: days)
        if let shownEnd, shownEnd > Date(), shownEnd < end { end = shownEnd }
        if let why = lockInRefusal(days: days, end: end) { return .refused(why) }
        commit { $0.lockInUntil = end }
        // a lock-in keeps every block as it is: blocks stopped by hand run again, a place block too while you're there
        if !demo {
            for r in state.rules { Stops.clear(r.id) }
            var restarted: [(id: UUID, from: Date, to: Date)] = []
            for r in state.rules where r.plan.kind == .place {
                guard let v = PlaceRules.restartStopped(PlaceVisits.get(r.id), plan: r.plan, now: now, calendar: calendar) else { continue }
                PlaceVisits.set(r.id, v)
                if let started = v.started, let latest = PlaceRules.latestEnd(v, now: now) { restarted.append((r.id, started, latest)) }
            }
            let st = state
            ScreenTimeWork.shields { Engine.reconcile(st) }
            if !restarted.isEmpty {
                // as on arriving: a one-off monitor lifts it at its set time (or the safety end) with Arc Lock closed
                monitors { for m in restarted { Monitoring.startPlaceEnd(m.id, from: m.from, to: m.to) }; return [] }
            }
        }
        return .saved
    }
}
