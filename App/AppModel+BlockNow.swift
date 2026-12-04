// AppModel: Block now, a one-off block that starts at once, can take more apps and websites while it runs, and ends
// on its own.
import FamilyControls
import Foundation

extension AppModel {
    func startSession(selection: FamilyActivitySelection, domains: [String], minutes: Int, strict: Bool = true) -> Outcome {
        readClock()
        // iOS shields nothing at all when a set is over its cap — never show "Locked" for a block that isn't
        if selection.applicationTokens.count > Limits.maxApps || selection.webDomainTokens.count > Limits.maxDomains {
            return .refused(String(localized: "Choose at most \(Limits.maxApps) apps and \(Limits.maxDomains) websites — or pick whole categories instead."))
        }
        guard Limits.sessionMinutes.contains(minutes), !selection.isEmpty || !domains.isEmpty else {
            return .refused(String(localized: "Choose what to block and a time from 15 minutes to 12 hours."))
        }
        if let s = activeSession { return .refused(String(localized: "A Block now session is already running until \(Fmt.moment(s.endsAt)).")) }
        let start = Date()
        let session = FocusSession(startedAt: start, endsAt: start.addingTimeInterval(TimeInterval(minutes * 60)),
                                   selection: selection, domains: domains, strict: strict)
        commit { st in
            st.session = session
            st.lastSessionSelection = selection
            st.lastSessionMinutes = minutes
        }
        if demo { return .saved }
        let hold = state.isStrict(session, now: now)
        ScreenTimeWork.shields { Shielding.apply(selection, domains: domains, to: Names.sessionStore, hold: hold) }
        monitors { ScreenTimeWork.retrying { try Monitoring.startSession(session) } }
        return .saved
    }

    /// Adds apps and websites to the running Block now. Always allowed — even with Strict lock or during a lock-in —
    /// since it only blocks more; nothing can be taken out and its end stays.
    func addToSession(_ more: FamilyActivitySelection) -> Outcome {
        readClock()
        guard let s = activeSession else { return .refused(String(localized: "Block now isn't running.")) }
        let merged = s.selection.adding(more)
        if merged.applicationTokens.count > Limits.maxApps || merged.webDomainTokens.count > Limits.maxDomains {
            return .refused(String(localized: "Choose at most \(Limits.maxApps) apps and \(Limits.maxDomains) websites — or pick whole categories instead."))
        }
        guard merged != s.selection else { return .saved }
        commit { st in
            guard st.session?.id == s.id else { return }
            st.session?.selection = merged
            st.lastSessionSelection = merged
        }
        return .saved
    }

    /// Ends a Block-now session that isn't strict.
    func stopSession() -> Outcome {
        readClock()
        guard canStopSession else { return .refused(String(localized: "This Block now has Strict lock. It can't be stopped early.")) }
        commit { $0.session = nil }
        if !demo { monitors { Monitors.stop([Names.session]); return [] } }
        return .saved
    }
}
