// The app's view of the shared state, plus every change the user can make — each one checked against the lock
// policy first (Core/ArcCore.swift: running blocks are read-only, looser limits wait for their own reset, lock-in
// freezes everything).
//
// This file holds the model's state and everything that writes it: setup, Screen Time access and keeping iOS in
// step (refresh, the 15-second tick, saving through `commit`). The rest is split by what it's for, in extensions:
// AppModel+Status (what the screens show, and what may change now), +Blocks (save, delete, stop), +BlockNow,
// +LockIn, +Settings and +Messages (the texts for refused changes).
import Combine
import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings
import UIKit

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var state = StateStore.load()
    @Published private(set) var auth = AuthorizationCenter.shared.authorizationStatus
    @Published private(set) var now = Date()
    @Published var toast: String?
    /// The selected tab, kept here so a theme change (which redraws every screen) stays on Settings.
    @Published var tab: AppTab = .home
    /// The setup page, kept here for the same reason (a new text size redraws every screen).
    @Published var setupPage = 0
    @Published var problem: String?
    /// False until this launch has confirmed Screen Time access (a fresh process can read "not determined" at first).
    @Published private(set) var authChecked = false
    /// Set when iOS refuses to monitor because access was switched off in Settings.
    @Published private(set) var accessLost = false
    /// Bumped when the usage lines should ask iOS again (coming back to the app, or after a change).
    @Published private(set) var reportEpoch = 0
    /// This process reads the shared data as empty although a set-up state is saved on disk: it read it before the
    /// first unlock after a restart, and iOS can keep answering empty until Arc Lock starts again. The app asks for
    /// that instead of showing setup (whose last step must never save over the real blocks, so it can't finish).
    @Published private(set) var needsRelaunch = false

    /// Debug screenshots: sample state, fixed clock, no Screen Time calls.
    private(set) var demo = false
    private var bag = Set<AnyCancellable>()
    private var ticker: AnyCancellable?
    /// Follows the iPhone's time zone as it changes (travel), so periods are computed like the extensions do.
    var calendar: Calendar { .autoupdatingCurrent }

    init() {
        #if DEBUG
        if Demo.isOn {
            if let t = UserDefaults.standard.string(forKey: "theme").flatMap(ArcTheme.init(rawValue:)) { ArcTheme.current = t }
            tab = Demo.tab
            demo = true
            state = Demo.state()
            now = Demo.now
            authChecked = true
            return
        }
        #endif
        AuthorizationCenter.shared.$authorizationStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                guard let self else { return }
                let wasAuthorized = self.isAuthorized
                self.auth = status
                if !wasAuthorized && self.isAuthorized { self.refresh() }
            }
            .store(in: &bag)
        ticker = Timer.publish(every: 15, on: .main, in: .common).autoconnect().sink { [weak self] _ in self?.tick() }
        // after a restart nothing could be read before the first unlock: catch up as soon as it can
        NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
        // a place block started or ended (iOS reported arriving or leaving)
        NotificationCenter.default.publisher(for: .placesChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
        if #available(iOS 26.5, *) {
            NotificationCenter.default.publisher(for: ManagedSettingsStore.TokenExpiryMessage.name)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.refreshTokens() }
                .store(in: &bag)
        }
        refresh()
        checkStale()
        Task { await checkAccess() }
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "probe") {
        case "start": Diag.startProbes(state); Diag.dumpMonitors()
        case "stop": Diag.stopProbes(); Diag.dumpMonitors()
        case "events": Diag.probeEventCap(); Diag.dumpMonitors()
        default: break
        }
        #endif
    }

    // MARK: Screen Time access

    var isAuthorized: Bool {
        if demo { return true }
        if accessLost { return false }
        return Self.granted(auth)
    }

    static func granted(_ status: AuthorizationStatus) -> Bool {
        // Only `.approved`: other statuses belong to the separate "App and Website Usage" entitlement, which
        // Arc Lock doesn't use (referencing them makes App Store review reject the build automatically).
        status == .approved
    }

    /// Coming back to the app: is Screen Time access still there? A fresh process can read "not determined" for a
    /// moment, and asking is silent while access is still granted — so Arc Lock asks on its own once per launch,
    /// without waiting for the answer (on iPad it can come back late or never), and reads the status meanwhile. After
    /// that only the "access is off" screen's Continue asks: a "Don't Allow" must not bring iOS's question straight
    /// back every time the app becomes active. (Access switched off in Settings also shows up when monitoring is
    /// refused: `accessLost`.)
    func checkAccess() async {
        defer { authChecked = true }
        if demo { return }
        guard state.onboarded else { return }
        // the logo shows meanwhile; never for long (without an Apple Account iOS's answer never comes)
        let patience = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            self?.authChecked = true
        }
        defer { patience.cancel() }
        guard !isAuthorized || accessLost else { return }
        if !autoAsked {
            autoAsked = true
            askScreenTime()
        }
        guard !accessLost else { return }          // cleared once iOS answers the request (askScreenTime)
        for _ in 0..<12 {
            if recheckScreenTime() { return }       // refreshes once access is back
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    /// Whether this launch has asked for Screen Time access on its own (see checkAccess).
    private var autoAsked = false
    /// When the last request for Screen Time access started (nil once it answered).
    private var askedAt: Date?

    /// Asks iOS for Screen Time access in the background (silent while it's still granted) and re-reads the status
    /// when the answer comes. One request at a time: a new one only after 30 seconds without an answer.
    private func askScreenTime() {
        if let at = askedAt, Date().timeIntervalSince(at) < 30 { return }
        askedAt = Date()
        Task {
            try? await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            askedAt = nil
            recheckScreenTime()
        }
    }

    func requestScreenTime() async -> Bool {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        } catch {
            problem = String(localized: "Screen Time access wasn't granted. Arc Lock can't block anything without it.")
        }
        auth = AuthorizationCenter.shared.authorizationStatus
        if Self.granted(auth) { accessLost = false }
        if isAuthorized { refresh() }
        return isAuthorized
    }

    /// Reads Screen Time access again. iOS's answer can arrive without the request ever returning or the status
    /// publisher firing (as on iPad), so setup looks for it itself.
    @discardableResult func recheckScreenTime() -> Bool {
        if demo { return true }
        let wasAuthorized = isAuthorized
        auth = AuthorizationCenter.shared.authorizationStatus
        if Self.granted(auth) { accessLost = false }
        if !wasAuthorized && isAuthorized { refresh() }
        return isAuthorized
    }

    // MARK: lifecycle

    func refresh() {
        if demo { return }
        // before the first unlock after a restart the shared state can't be read and looks empty: acting on it
        // would lift every block
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        var (s, _) = Engine.housekeep(cleanUp: ScreenTimeWork.cleanUp)
        if s.rules.contains(where: { s.slot(of: $0.id) == nil }) { s = StateStore.update { $0.assignSlots() } }
        state = s
        now = Date()
        checkStale()
        guard isAuthorized else { return }
        PlaceWatcher.shared.sync(s)
        // iOS's part can take half a minute: no screen waits for it (ScreenTimeWork)
        ScreenTimeWork.shields { Engine.reconcile(s) }
        // one monitor refresh waiting to run is enough (it works from the freshest state): a slow iOS doesn't pile
        // them up
        guard refreshesQueued < 2 else { return }
        refreshesQueued += 1
        ScreenTimeWork.monitors({
            var errors = ScreenTimeWork.sync(s)
            // a break that ended meanwhile: its shield comes off in shield order (this job can run after the shield
            // work above), and a failed re-registration counts for the retry
            Monitoring.finishBreaks(s, lift: { ScreenTimeWork.shields { Engine.reconcile(StateStore.load()) } },
                                    failed: { errors += $0 })
            Diag.dumpMonitors()
            return errors
        }, done: { [weak self] errors in
            self?.refreshesQueued -= 1
            self?.monitorsDone(errors)
        })
    }

    /// Refreshes whose monitor part is queued or running (at most one running and one waiting).
    private var refreshesQueued = 0

    /// Hands monitor work (DeviceActivity: registering can take half a minute) to ScreenTimeWork instead of waiting for
    /// it; a screen waiting for it froze with its sheet open. Shields go to ScreenTimeWork.shields, which never waits
    /// for these. Not private only so the actions in AppModel's other files can use it.
    func monitors(_ work: @escaping () -> [Error]) {
        ScreenTimeWork.monitors(work) { [weak self] errors in self?.monitorsDone(errors) }
    }

    /// Monitor work finished: its problems, and the screens redraw (it can end a break or clear a mark).
    private func monitorsDone(_ errors: [Error]) {
        report(errors)
        if errors.contains(where: ScreenTimeWork.dropped), retryAt == nil, retriesLeft > 0 {
            retriesLeft -= 1
            retryAt = Date().addingTimeInterval(20)
        }
        objectWillChange.send()
    }

    /// iOS's helper dropped a monitor call even after ScreenTimeWork's retry (it can, while it's busy): the next tick
    /// after this syncs again, so a new block doesn't wait for the next opening or midnight to be registered. At most
    /// 3 times a launch.
    private var retryAt: Date?
    private var retriesLeft = 3

    /// See `needsRelaunch`: nothing at all comes back from the shared data, yet the file on disk holds a set-up state
    /// (a state that's there but can't be decoded is a different case, kept as `.unreadable`).
    private func checkStale() {
        needsRelaunch = !state.isSetUp && !StateStore.isSaved && StateStore.setUpOnDisk
    }

    private func report(_ errors: [Error]) {
        if errors.contains(where: { ($0 as? DeviceActivityCenter.MonitoringError) == .unauthorized }) {
            accessLost = true
            // reported by background work, after this launch's access check: ask again as that check would have
            Task { await checkAccess() }
            return
        }
        // iOS's helper dropping the connection twice in a row isn't something to act on ("Couldn't communicate with a
        // helper application"), and an alert arriving late could close a sheet opened meanwhile: the next refresh, or
        // the monitor's own midnight check, registers what's missing
        if let e = errors.first(where: { !ScreenTimeWork.dropped($0) }) { problem = Self.describe(e) }
        for e in errors where ScreenTimeWork.dropped(e) { Diag.log("monitor call dropped by iOS: \(e)") }
    }

    /// iOS 26.5+: Apple can expire the opaque app tokens; swap in fresh ones and re-apply.
    private func refreshTokens() {
        guard #available(iOS 26.5, *) else { return }
        func fresh(_ sel: FamilyActivitySelection) -> FamilyActivitySelection {
            var s = sel
            var apps = Array(s.applicationTokens), cats = Array(s.categoryTokens), webs = Array(s.webDomainTokens)
            try? ManagedSettingsStore.refresh(&apps)
            try? ManagedSettingsStore.refresh(&cats)
            try? ManagedSettingsStore.refresh(&webs)
            s.applicationTokens = Set(apps); s.categoryTokens = Set(cats); s.webDomainTokens = Set(webs)
            return s
        }
        // fresh tokens register every limit again: iOS then counts its whole day again, earlier use included
        commit { st in
            for i in st.rules.indices {
                st.rules[i].selection = fresh(st.rules[i].selection)
                if let p = st.rules[i].pending, let sel = p.selection { st.rules[i].pending?.selection = fresh(sel) }
            }
            if let sess = st.session { st.session?.selection = fresh(sess.selection) }
            if let last = st.lastSessionSelection { st.lastSessionSelection = fresh(last) }
        }
        // the widgets' screen time too, registered again with them
        if UsageTracker.isOn {
            ScreenTimeWork.monitors({
                do { try UsageTracker.renew(fresh) } catch { return [error] }
                return []
            })
        }
    }

    /// Coming back to the app: re-check everything and ask iOS for fresh usage minutes.
    func didBecomeActive() {
        reportEpoch += 1
        if !demo { UsageTracker.prune() }       // also without Screen Time access, when no monitor callback runs
        refresh()
        if !demo { PlaceWatcher.shared.recheck() }
    }

    private func tick() {
        if demo { return }
        let before = blockingNow.map(\.until)
        let previous = now
        now = Date()
        if let r = retryAt, r <= now {
            retryAt = nil
            Diag.log("monitors synced again after a dropped call")
            refresh()
            return
        }
        // re-check when a block, a session or a lock-in has just ended, or a pending change is due; a switch-off
        // that has to wait (for a lock-in or a running strict block) is re-checked when that ends
        let ended = before.contains { $0 <= now }
        let due = state.rules.contains { r in r.pending.map { effectiveDate($0, plan: r.plan) <= now } ?? false }
        func newlyDue(_ d: Date?) -> Bool { d.map { $0 > previous && $0 <= now } ?? false }
        let switchDue = newlyDue(state.deletionProtectionOffAt) || state.strictUntil.values.contains(where: newlyDue)
            || places.contains { newlyDue(PlaceRules.latestEnd(PlaceVisits.get($0.id), now: previous)) }
        if ended || due || switchDue || (state.lockInUntil.map { $0 <= now } ?? false) { refresh() }
    }

    // MARK: saving

    enum Outcome: Equatable { case saved, scheduled(Date), refused(String) }

    /// Saves a change and makes the monitors and shields match it. `force` = blocks whose monitors are registered
    /// again even if unchanged (see Monitoring.sync). Not private only so the actions in AppModel's other files can
    /// use it: the screens go through those checked actions, never this.
    func commit(force: Set<UUID> = [], _ change: (inout ArcState) -> Void) {
        if demo {
            change(&state)
            state.assignSlots()
            #if DEBUG
            // `-slow <seconds>`: monitors as slow as on Josh's iPhone (2026-11-30), to check that no screen waits for them
            if Demo.slow > 0 { let s = Demo.slow; monitors { Thread.sleep(forTimeInterval: s); return [] } }
            #endif
            return
        }
        // setting up (onboarding) writes a state that isn't set up yet: only while the iPhone is unlocked, and only if no
        // set-up state is saved on disk — a process that read the shared data before the first unlock after a restart
        // can keep getting it empty after the unlock (shown as onboarding to someone with blocks), and would replace it
        state = timedStep("store") {
            StateStore.update(settingUp: UIApplication.shared.isProtectedDataAvailable && !StateStore.setUpOnDisk) { st in
                change(&st)
                st.assignSlots()
            }
        }
        timedStep("widgets") { WidgetSummary.reload() }          // the Home Screen widget shows the change
        reportEpoch += 1
        timedStep("places") { PlaceWatcher.shared.sync(state) }
        guard isAuthorized else { return }
        // the change is saved: the sheet that made it closes now; shields follow at once, monitors when iOS gets to them
        let saved = state
        ScreenTimeWork.shields { Engine.reconcile(saved) }
        monitors { ScreenTimeWork.sync(saved, force: force) }
    }

    /// Lock decisions always use the real clock, not the 15-second tick (demo mode keeps its fixed clock): every
    /// action starts with this.
    func readClock() {
        if !demo { now = Date() }
    }

    /// Runs one step of `commit`, timed for the release check: is any part of saving a reason Save can hang on the
    /// main thread (WidgetKit's reload is new in 1.2.0)? Arc Lock QA in the simulator shows the slowest of each step in
    /// its status line (`steps=`); a Debug build logs a step of 100 ms or more to the diag log; an App Store build
    /// just runs it.
    @discardableResult
    private func timedStep<T>(_ name: String, _ work: () throws -> T) rethrows -> T {
        #if FAKE_SCREEN_TIME && !HARNESS
        return try QALive.timed(name, work)
        #else
        let start = Date()
        defer { if Date().timeIntervalSince(start) >= 0.1 { Diag.log("save step \(name) took \(Diag.seconds(since: start))") } }
        return try work()
        #endif
    }
}
