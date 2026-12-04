// Applying and lifting blocks. Each rule shields through its own ManagedSettingsStore (a slot from a fixed pool),
// so overlapping blocks never undo each other: iOS combines all stores and keeps the strictest value. While a store
// shields something it also stops app deletion and manual clock changes; those settings vanish with the block.
import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings
import UserNotifications

enum Shielding {
    /// `hold` = a strict block: also stop app deletion and manual clock changes while it shields.
    static func apply(_ selection: FamilyActivitySelection, domains: [String], to name: ManagedSettingsStore.Name, hold: Bool = true) {
        let store = ManagedSettingsStore(named: name)
        let apps = selection.applicationTokens, cats = selection.categoryTokens, webs = selection.webDomainTokens
        store.shield.applications = apps.isEmpty ? nil : apps
        store.shield.applicationCategories = cats.isEmpty ? nil : .specific(cats)
        store.shield.webDomains = webs.isEmpty ? nil : webs
        store.shield.webDomainCategories = cats.isEmpty ? nil : .specific(cats)
        let typed = Set(domains.map { WebDomain(domain: $0) })
        store.webContent.blockedByFilter = typed.isEmpty ? nil : .specific(typed)
        if hold {
            holdDevice(store)
        } else {
            store.application.denyAppRemoval = nil
            store.dateAndTime.requireAutomaticDateAndTime = nil
        }
    }

    /// No deleting apps (including Arc Lock) and no setting the clock by hand.
    static func holdDevice(_ store: ManagedSettingsStore) {
        store.application.denyAppRemoval = true
        store.dateAndTime.requireAutomaticDateAndTime = true
    }

    static func clear(_ name: ManagedSettingsStore.Name) {
        ManagedSettingsStore(named: name).clearAllSettings()
    }

    static func setLockIn(_ on: Bool) {
        let store = ManagedSettingsStore(named: Names.lockInStore)
        if on { holdDevice(store) } else { store.clearAllSettings() }
    }

    static func guardDeletion(_ on: Bool) {
        ManagedSettingsStore(named: Names.guardStore).application.denyAppRemoval = on ? true : nil
    }

    static func holdClock(_ on: Bool) {
        ManagedSettingsStore(named: Names.clockStore).dateAndTime.requireAutomaticDateAndTime = on ? true : nil
    }
}

/// What a rule's monitor was registered with. Compared field by field (sets, not bytes), so an unchanged rule is never
/// registered again — that would restart a time-out's count (a daily limit then counts its whole period again).
struct Registration: Codable, Equatable {
    var kind: RuleKind
    var start: TimeOfDay
    var end: TimeOfDay
    var limit: Int
    /// Event name → minutes after the count starts.
    var thresholds: [String: Int]
    /// With `credit`: the start of the period the credit belongs to (its thresholds hold only then). Versions before
    /// 1.1.1 set it without `credit` (a daily limit's carried-over use): such a registration is registered again to count
    /// the whole day, or, for a limit that counts from registration, kept for the rest of that period (`serves`).
    var creditDay: Date?
    var selection: FamilyActivitySelection
    /// true = the events count use from before the monitor was registered (daily limits: the whole period). nil in
    /// registrations saved before 1.1.1, which count from the registration only.
    var pastActivity: Bool? = nil
    /// Minutes of use already proven when this count began (a time-out, or a limit counting from registration,
    /// registered again mid-way — Monitoring.credit): the thresholds are what's left. nil = none.
    var credit: Int? = nil

    /// Whether this registration serves `wanted`: the same rule, thresholds and apps, counted the same way. A daily limit
    /// that should count its whole day (`wanted.pastActivity` true) but was registered to count from registration — by
    /// 1.1.0 or earlier (nil), or for the rest of the day its reset time changed (false, FreshCounts) — is registered
    /// again: iOS can stop reporting such a count altogether (Josh's iPhone, 2026-11-23: a 45-min limit from the day
    /// before, Instagram well past it, not one report). Registered anew it counts the whole day, so a limit already
    /// used up locks at once; the saved registration then counts the whole day, so this happens once.
    /// A registration with a credit (counting on from use already proven) serves the plain one for the rest of the
    /// period it was given in: its thresholds are the rest of the same limit. After the block's reset it doesn't.
    /// Use already proven when this count began: `credit`, or, in a daily limit's registration saved by 1.1.0 or earlier
    /// with carried-over use (`creditDay` without `credit`), what its limit event leaves out of the limit.
    var carriedMinutes: Int? {
        if let credit, credit > 0 { return credit }
        guard kind == .limit, pastActivity == nil, creditDay != nil, let last = thresholds[Names.limitEvent.rawValue], last < limit else { return nil }
        // at 1 minute (the least an event can be) the whole limit or more may have been carried: used up
        return last <= 1 ? limit : limit - last
    }

    /// A time-out registered by 1.1.1 or earlier: one event, at the break, and no tenths for its marks.
    var breakEventOnly: Bool { kind == .timeout && credit == nil && thresholds == [Names.limitEvent.rawValue: limit] }

    func serves(_ wanted: Registration, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        if pastActivity != true && wanted.pastActivity == true { return false }
        var mine = self
        mine.pastActivity = wanted.pastActivity
        // a schedule's monitor has no events: the apps it blocks don't matter to it (reconcile shields them). Not
        // registering it again for new apps keeps iOS from ending its interval early (ActivityMonitor.intervalDidEnd).
        if kind == .schedule { mine.selection = wanted.selection }
        if let credit = mine.credit, credit > 0 {
            guard Counting.creditHolds(creditDay: mine.creditDay, resetAt: start, now: now, calendar: calendar) else { return false }
            mine.credit = wanted.credit
            mine.creditDay = wanted.creditDay
            mine.thresholds = wanted.thresholds
        }
        // A daily limit made stricter mid-day by 1.1.0 or earlier counts on from the use it carried (its thresholds are
        // the rest of the same limit, `creditDay` its period; the minutes went into `Credits`). One that should count its
        // whole day is registered again above (iOS then counts that use itself). One that counts from registration (a
        // reset off the hour) keeps serving for the rest of that period: registered anew it could carry only the tenths
        // its marks prove and hand out the rest again (found by the upgrade fixtures, 2026-12-03: 2 minutes).
        if kind == .limit, pastActivity == nil, mine.credit == nil, let day = mine.creditDay {
            guard Counting.creditHolds(creditDay: day, resetAt: start, now: now, calendar: calendar) else { return false }
            mine.creditDay = wanted.creditDay
            mine.thresholds = wanted.thresholds
        }
        // A time-out registered by 1.1.1 or earlier has one event, at the break, and no tenths: the same break, so it
        // keeps serving until that break registers it again (Monitoring.finishBreaks). Registering it anew right after
        // the update would start its stretch over, and its break would be read as one from another version — skipped.
        if breakEventOnly, wanted.thresholds[Names.limitEvent.rawValue] == limit {
            mine.thresholds = wanted.thresholds
        }
        return mine == wanted
    }
}

/// Arc Lock's own calls into iOS's monitor service, all made through here so iOS's echoes of them can be recognised.
///
/// iOS reports what a call changes (a monitor's interval starting or ending) to the monitor extension and waits for it
/// to finish, about 31 s at most, before the call returns. When the call came from a callback, that report waited
/// behind the callback's own lock; when it came from the app, the extension registered the same block again inside
/// it. Either way iOS stalled: on Josh's iPhone 31 s at every break's start, 93 s at every break's end and 21–31 s for
/// every block saved (diag.log 2026-11-28…30), with the break's shield waiting too. So a monitor is marked while Arc
/// Lock calls about it, and the extension skips interval callbacks for it meanwhile (`isEcho`): the caller reconciles.
enum Monitors {
    private static func key(_ activity: DeviceActivityName) -> String { "calling.\(activity.rawValue)" }

    static func start(_ name: DeviceActivityName, _ schedule: DeviceActivitySchedule,
                      events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]) throws {
        try calling([name]) { try DeviceActivityCenter().startMonitoring(name, during: schedule, events: events) }
    }

    static func stop(_ names: [DeviceActivityName]) {
        guard !names.isEmpty else { return }
        calling(names) { DeviceActivityCenter().stopMonitoring(names) }
    }

    private static func calling<T>(_ names: [DeviceActivityName], _ call: () throws -> T) rethrows -> T {
        let at = Date()
        for n in names { AppGroup.defaults.set(at, forKey: key(n)) }
        defer { for n in names { AppGroup.defaults.removeObject(forKey: key(n)) } }
        return try call()
    }

    /// A callback about a monitor Arc Lock is registering or stopping right now: iOS reporting that call. A mark left
    /// by a process that ended mid-call counts for a minute at most.
    static func isEcho(_ activity: DeviceActivityName, now: Date = Date()) -> Bool {
        guard let at = AppGroup.defaults.object(forKey: key(activity)) as? Date else { return false }
        return (0..<60).contains(now.timeIntervalSince(at))
    }
}

enum Monitoring {
    struct Plan { let schedule: DeviceActivitySchedule; let events: [DeviceActivityEvent.Name: DeviceActivityEvent]; let registration: Registration }

    /// `credit` = minutes of use already proven in the current period (a time-out: its current stretch), for a count
    /// that starts at registration: the thresholds are then what's left (see `credit(for:)`). A daily limit that
    /// counts its whole day ignores it — iOS counts the earlier use itself.
    static func plan(for rule: Rule, now: Date = Date(), credit: Int = 0, calendar: Calendar = .current) -> Plan {
        let p = rule.plan
        let periodStart = Period.start(containing: now, resetAt: p.resetAt, calendar: calendar)
        switch p.kind {
        case .schedule:
            let schedule = DeviceActivitySchedule(intervalStart: p.start.components, intervalEnd: p.end.components,
                                                  repeats: true, warningTime: DateComponents(minute: 5))
            return Plan(schedule: schedule, events: [:],
                        registration: Registration(kind: .schedule, start: p.start, end: p.end, limit: 0, thresholds: [:],
                                                   creditDay: nil, selection: rule.selection))
        case .limit:
            // the block's own day: from its reset time to the minute before the next one (00:00–23:59 by default).
            // Its events count the whole day, use from before the block was saved or changed included: a limit set
            // (or made stricter) after its time is used up locks at once, not only after its next reset. Right after
            // its reset time changed (FreshCounts), or with a reset off the hour, it counts from registration.
            let past = countsEarlierUse(p, id: rule.id, now: now)
            let carried = past ? 0 : max(0, credit)
            let schedule = DeviceActivitySchedule(intervalStart: p.resetAt.components, intervalEnd: p.resetAt.minuteBefore.components,
                                                  repeats: true,
                                                  warningTime: p.limitMinutes >= 10 ? DateComponents(minute: 5) : nil)
            var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
            var thresholds: [String: Int] = [:]
            for t in LimitMath.thresholds(limit: p.limitMinutes, credit: carried) {
                let name = Names.event(tenth: t.tenth)
                events[name] = event(rule.selection, minutes: t.minutes, past: past)
                thresholds[name.rawValue] = t.minutes
            }
            return Plan(schedule: schedule, events: events,
                        registration: Registration(kind: .limit, start: p.resetAt, end: p.resetAt.minuteBefore, limit: p.limitMinutes,
                                                   thresholds: thresholds, creditDay: carried > 0 ? periodStart : nil,
                                                   selection: rule.selection, pastActivity: past,
                                                   credit: carried > 0 ? carried : nil))
        case .place:
            // never registered (sync skips place blocks: iOS reports places to the app, not to a monitor)
            return Plan(schedule: DeviceActivitySchedule(intervalStart: DateComponents(hour: 0, minute: 0),
                                                         intervalEnd: DateComponents(hour: 23, minute: 59), repeats: true),
                        events: [:],
                        registration: Registration(kind: .place, start: .midnight, end: TimeOfDay(23, 59), limit: 0, thresholds: [:],
                                                   creditDay: nil, selection: rule.selection))
        case .timeout:
            // the use allowed before a break, counted from registration (registered again after each break), in tenths:
            // "limit" starts the break, p1…p9 mark the way, so a time-out registered again mid-stretch (an app added,
            // fresh app tokens) counts on from what's used instead of starting a fresh stretch
            let carried = max(0, credit)
            let schedule = DeviceActivitySchedule(intervalStart: p.resetAt.components, intervalEnd: p.resetAt.minuteBefore.components,
                                                  repeats: true,
                                                  warningTime: p.limitMinutes >= 3 ? DateComponents(minute: 1) : nil)
            var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
            var thresholds: [String: Int] = [:]
            for t in LimitMath.thresholds(limit: p.limitMinutes, credit: carried) {
                let name = Names.event(tenth: t.tenth)
                events[name] = event(rule.selection, minutes: t.minutes, past: false)
                thresholds[name.rawValue] = t.minutes
            }
            return Plan(schedule: schedule, events: events,
                        registration: Registration(kind: .timeout, start: p.resetAt, end: p.resetAt.minuteBefore, limit: p.limitMinutes,
                                                   thresholds: thresholds, creditDay: carried > 0 ? periodStart : nil,
                                                   selection: rule.selection, credit: carried > 0 ? carried : nil))
        }
    }

    /// Use (minutes) already proven, by its marks, in a block's current count when that count starts at registration:
    /// a time-out's stretch of use (its marks are cleared when a break starts and ends), or a daily limit counting from
    /// registration (right after its reset time changed, or off the hour). Registering it again mid-way — an edit,
    /// fresh app tokens, a re-arm — then counts on from there instead of handing out that time again. Zero for a
    /// limit that counts its whole day: iOS counts the earlier use itself.
    static func credit(for rule: Rule, now: Date = Date(), calendar: Calendar = .current) -> Int {
        let p = rule.plan
        guard p.kind.countsUse, !countsEarlierUse(p, id: rule.id, now: now) else { return 0 }
        let level = Marks.level(rule.id, period: Period.start(containing: now, resetAt: p.resetAt, calendar: calendar))
        return LimitMath.usedAtLeast(level: level, limit: p.limitMinutes)
    }

    /// Minutes the usage line adds to what iOS counted since a limit's registration: use proven before it was registered
    /// mid-way (a limit counting from registration, Registration.credit), in the period that credit was given in. It's
    /// part of the count that locks the limit, so it's part of the line too.
    static func usageCredit(for rule: Rule, now: Date = Date(), calendar: Calendar = .current) -> Int {
        guard rule.plan.kind == .limit, let r = registration(rule.id), let c = r.carriedMinutes, c > 0,
              Counting.creditHolds(creditDay: r.creditDay, resetAt: rule.plan.resetAt, now: now, calendar: calendar) else { return 0 }
        return c
    }

    /// Whether a block's count reports its use every tenth, so its marks show how far it got. Not a time-out still
    /// registered by 1.1.1 or earlier (Registration.breakEventOnly): until its next break nothing is known about the
    /// current stretch.
    static func marksEveryTenth(_ id: UUID) -> Bool { !(registration(id)?.breakEventOnly ?? false) }

    /// Whether a daily limit (with this plan) registered now counts its whole period, earlier use included (Core
    /// `Counting.includesPast`). When it doesn't, a restart of its count would hand out time already used.
    static func countsEarlierUse(_ plan: RulePlan, id: UUID, now: Date = Date()) -> Bool {
        plan.kind == .limit && Counting.includesPast(resetAt: plan.resetAt, freshUntil: FreshCounts.until(id), now: now)
    }

    /// `past` = count the use since the interval began, from before registration too (daily limits). Without it the
    /// count starts at registration (and at every interval start after): a time-out's stretch of use, which starts
    /// over after each break.
    private static func event(_ s: FamilyActivitySelection, minutes: Int, past: Bool) -> DeviceActivityEvent {
        DeviceActivityEvent(applications: s.applicationTokens, categories: s.categoryTokens, webDomains: s.webDomainTokens,
                            threshold: DateComponents(minute: minutes), includesPastActivity: past)
    }

    private static func regKey(_ id: UUID) -> String { "registration.\(id.uuidString)" }
    private static func regAtKey(_ id: UUID) -> String { "regat.\(id.uuidString)" }

    static func registration(_ id: UUID) -> Registration? {
        guard let d = AppGroup.defaults.data(forKey: regKey(id)) else { return nil }
        return try? JSONDecoder().decode(Registration.self, from: d)
    }
    /// When a rule's monitor was last (re)registered.
    static func registeredAt(_ id: UUID) -> Date? { AppGroup.defaults.object(forKey: regAtKey(id)) as? Date }

    /// When the count iOS is keeping for a block began: a daily limit's period start (its use from before it was
    /// saved counts too); a time-out's last reset, or a later (re-)registration. Follows what the monitor was really
    /// registered with, so a limit still registered by an older version counts from its registration until then.
    static func countingSince(_ id: UUID, resetAt: TimeOfDay, now: Date = Date(), calendar: Calendar = .current) -> Date {
        Counting.since(periodStart: Period.start(containing: now, resetAt: resetAt, calendar: calendar),
                       registeredAt: registeredAt(id), includesPast: registration(id)?.pastActivity == true, calendar: calendar)
    }

    static func forget(_ id: UUID) {
        AppGroup.defaults.removeObject(forKey: regKey(id))
        AppGroup.defaults.removeObject(forKey: regAtKey(id))
    }

    /// Starts, restarts or stops DeviceActivity monitors to match the state; `force` restarts those rules even if
    /// unchanged. Returns problems worth showing. `usage: true` (only the app's ScreenTimeWork.sync): the widgets' screen
    /// time gets its monitor back here too, last. The monitor extension's callbacks (and the re-arms and break ends that
    /// sync on their behalf) leave that for after the callback has set its shields (`resumeUsage`), so a block never
    /// waits for it; it's still stopped here when the blocks need its monitor.
    @discardableResult
    static func sync(_ given: ArcState, now: Date = Date(), force: Set<UUID> = [], usage: Bool = false) -> [Error] {
        // another process may have saved newer rules since `given` was read (the app while a monitor callback runs, or
        // the other way round): work from the freshest copy, so a block just added isn't stopped again
        let latest = StateStore.load()
        let state = latest.isSetUp ? latest : given
        // a state that isn't set up may be one that couldn't be read (ArcState.isSetUp): every monitor would look
        // unwanted and be stopped
        guard state.isSetUp else { return [] }
        let center = DeviceActivityCenter()
        var errors: [Error] = []
        var wanted: [DeviceActivityName: (Rule, Plan)] = [:]
        for rule in state.rules where rule.plan.isOn && rule.plan.kind != .place {
            wanted[Names.activity(rule.id)] = (rule, plan(for: rule, now: now))
        }

        let have = Set(center.activities)
        // a running break keeps its own monitor (its end lifts the break); anything else not wanted goes
        let liveBreaks = Set(state.rules.filter { $0.plan.isOn && $0.plan.kind == .timeout && (Breaks.until($0.id) ?? .distantPast) > now }
            .map { Names.breakActivity($0.id) })
        // a running place block keeps its one-off end monitor (and gets one if it's missing)
        let runningPlaces = state.rules.filter {
            $0.plan.isOn && $0.plan.kind == .place && PlaceRules.isRunning(PlaceVisits.get($0.id), now: now)
        }
        let livePlaces = Set(runningPlaces.map { Names.placeActivity($0.id) })
        stopStale(have, wanted: wanted, liveBreaks: liveBreaks, livePlaces: livePlaces, state: state, now: now)
        if UsageTracker.isOn, !have.contains(Names.usage), !UsageTracker.busy, !center.activities.contains(Names.usage) {
            // on but without its monitor (iOS dropped it, or registering it failed): not counting until it's back
            UsageTracker.stopped(at: now)
        }
        restoreEndMonitors(state, runningPlaces: runningPlaces, have: have, now: now)

        let (failed, rearmAfter) = registerChanged(wanted, have: have, force: force, now: now)
        errors += failed
        // a limit iOS reported (too early) while its registration was under way: re-armed now it's done
        for rule in rearmAfter { settleRearm(rule, state: state, now: Date()) }     // now: the calls can take a while
        errors += startDailyIfMissing(have)
        UsageTracker.prune(now: now)
        if usage { errors += resumeUsage(state) }
        return errors
    }

    /// Stale monitors go first: at iOS's 20-monitor cap a missing one couldn't start before they're gone. The
    /// widgets' screen time keeps its monitor only while it fits next to every block: a block always comes first, so
    /// when the blocks need all of iOS's 20 (an update, a block back from an older version) it goes, before them.
    private static func stopStale(_ have: Set<DeviceActivityName>, wanted: [DeviceActivityName: (Rule, Plan)],
                                  liveBreaks: Set<DeviceActivityName>, livePlaces: Set<DeviceActivityName>,
                                  state: ArcState, now: Date) {
        let usageFits = UsageTracker.isOn && UsageTracker.hasRoom(state)
        let stale = have.filter { $0 != Names.session && $0 != Names.daily && wanted[$0] == nil && !liveBreaks.contains($0)
            && !livePlaces.contains($0) && !Diag.probeNames.contains($0) && !($0 == Names.usage && usageFits) }
        if !stale.isEmpty {
            Monitors.stop(Array(stale))
            if stale.contains(Names.usage) {
                if UsageTracker.isOn { Diag.log("usage paused: the blocks need every monitor") }
                UsageTracker.stopped(at: now)
                ScreenTimeSummary.reload()
            }
        }
    }

    /// A running place block keeps its one-off end monitor, and a running Block now its end monitor: each gets it back
    /// if it's missing.
    private static func restoreEndMonitors(_ state: ArcState, runningPlaces: [Rule], have: Set<DeviceActivityName>, now: Date) {
        for rule in runningPlaces where !have.contains(Names.placeActivity(rule.id)) {
            let visit = PlaceVisits.get(rule.id)
            if let started = visit?.started, let latest = PlaceRules.latestEnd(visit, now: now) {
                startPlaceEnd(rule.id, from: started, to: latest)
            }
        }
        // a running Block now keeps its end monitor, and gets one if it's missing (its own registration can fail, or
        // the app can be stopped before making it): without it the block would outlast its end until the next
        // callback. Not in its first minute: the app is registering it then.
        if let s = state.session, now.timeIntervalSince(s.startedAt) > 60, s.endsAt.timeIntervalSince(now) > 5 * 60,
           !have.contains(Names.session) {
            do {
                try startSession(s)
                Diag.log("session end monitor registered again")
            } catch {
                Diag.log("session end monitor FAILED again: \(error)")      // the app lifts it when opened, too
            }
        }
    }

    /// Registers each wanted monitor that iOS doesn't hold as wanted (`force`: registered again anyway). Returns the
    /// problems, and the blocks registered (a limit iOS reported meanwhile is re-armed once all are done).
    private static func registerChanged(_ wanted: [DeviceActivityName: (Rule, Plan)], have: Set<DeviceActivityName>,
                                        force: Set<UUID>, now: Date) -> (errors: [Error], registered: [Rule]) {
        var errors: [Error] = []
        var rearmAfter: [Rule] = []
        for (name, (rule, wantedPlan)) in wanted {
            if have.contains(name), !force.contains(rule.id), registration(rule.id)?.serves(wantedPlan.registration, now: now) == true { continue }
            // a count that starts at registration keeps the use its marks prove (credit(for:))
            let given = credit(for: rule, now: now)
            let p = given > 0 ? plan(for: rule, now: now, credit: given) : wantedPlan
            // the record first: a threshold iOS reports while the call is under way (one already passed, for a limit
            // counting the day's earlier use) is judged by what's being registered. Put back if the call fails.
            let written = try? JSONEncoder().encode(p.registration)
            if let written { AppGroup.defaults.set(written, forKey: regKey(rule.id)) }
            AppGroup.defaults.set(now, forKey: regAtKey(rule.id))
            let asked = Date()
            do {
                try Monitors.start(name, p.schedule, events: p.events)
                Diag.log("registered \(name.rawValue) (\(p.events.count) events\(given > 0 ? ", \(given) min used" : "")) in \(Diag.seconds(since: asked))")
                rearmAfter.append(rule)
            } catch {
                // iOS may hold the new registration or the old one (a dropped reply): the record goes, so the next sync
                // registers it again, while the time stays — a threshold then measures from this attempt, never from
                // an older count (no false break). Unless another registration replaced the record meanwhile.
                if AppGroup.defaults.data(forKey: regKey(rule.id)) == written { AppGroup.defaults.removeObject(forKey: regKey(rule.id)) }
                Diag.log("register \(name.rawValue) FAILED: \(error)")
                errors.append(error)
            }
        }
        return (errors, rearmAfter)
    }

    /// Housekeeping at midnight too (a lock-in ends then), even if the app stays closed. Each block's own reset
    /// is its monitor's interval start, so pending changes land on time without this.
    private static func startDailyIfMissing(_ have: Set<DeviceActivityName>) -> [Error] {
        var errors: [Error] = []
        if !have.contains(Names.daily) {
            let daily = DeviceActivitySchedule(intervalStart: DateComponents(hour: 0, minute: 0),
                                               intervalEnd: DateComponents(hour: 23, minute: 59), repeats: true)
            do { try Monitors.start(Names.daily, daily) } catch { errors.append(error) }
        }
        return errors
    }

    /// The widgets' screen time gets its monitor back if it's on, fits next to every block and is missing (not while
    /// a call about it is under way: that call registers or stops it); with its monitor there, the log is made to say
    /// it's counting. Last in `sync` from the app; in the monitor extension after a callback's shields are set and its
    /// lock released, so no block waits for it.
    @discardableResult
    static func resumeUsage(_ given: ArcState? = nil) -> [Error] {
        guard UsageTracker.isOn else { return [] }
        let state = given ?? StateStore.load()
        guard state.isSetUp, UsageTracker.hasRoom(state), !UsageTracker.busy else { return [] }
        // iOS holds it: counting, whatever the log last said
        if DeviceActivityCenter().activities.contains(Names.usage) { UsageTracker.counting(); return [] }
        do { try UsageTracker.register(); return [] } catch {
            Diag.log("register usage FAILED: \(error)")
            return [error]
        }
    }

    /// After iOS reported a limit too early (and so won't report it again this period), register its monitor again
    /// so iOS counts afresh: a daily limit its whole period again, earlier use included; a time-out from now on.
    /// At most 3 times a period, so a device that misfires every time can't loop.
    static func rearm(_ rule: Rule, state: ArcState, now: Date = Date(), calendar: Calendar = .current) {
        let key = rearmKey(rule.id)
        let today = Period.start(containing: now, resetAt: rule.plan.resetAt, calendar: calendar)
        var count = 0
        if let d = AppGroup.defaults.object(forKey: key + ".day") as? Date, abs(d.timeIntervalSince(today)) < 1 {
            count = AppGroup.defaults.integer(forKey: key)
        }
        guard count < 3 else { return }
        AppGroup.defaults.set(today, forKey: key + ".day")
        AppGroup.defaults.set(count + 1, forKey: key)
        sync(state, now: now, force: [rule.id])
    }

    private static func rearmKey(_ id: UUID) -> String { "rearm.\(id.uuidString)" }
    private static func rearmDueKey(_ id: UUID) -> String { "rearm.due.\(id.uuidString)" }

    /// A limit iOS reported too early while Arc Lock was registering this block (iOS 26's known bug can fire at once,
    /// and it won't report that event again): re-armed once that registration is done (`settleRearm`) — by whoever
    /// made it, or by the callback itself if that call has already returned. Tied to that registration only.
    static func rearmAfterCall(_ id: UUID) {
        AppGroup.defaults.set(registeredAt(id), forKey: rearmDueKey(id))
    }

    static func settleRearm(_ rule: Rule, state: ArcState, now: Date = Date()) {
        let key = rearmDueKey(rule.id)
        guard let due = AppGroup.defaults.object(forKey: key) as? Date else { return }
        AppGroup.defaults.removeObject(forKey: key)
        guard due == registeredAt(rule.id) else { return }          // registered again since: that count is fresh
        Diag.log("re-arm \(rule.id.uuidString.prefix(8)): iOS reported its limit during the registration")
        rearm(rule, state: state, now: now)
    }
    /// A time-out re-registers after every break, so each stretch of use gets its own budget of 3 re-arms.
    static func resetRearms(_ id: UUID) {
        AppGroup.defaults.removeObject(forKey: rearmKey(id))
        AppGroup.defaults.removeObject(forKey: rearmKey(id) + ".day")
    }

    /// Starts a time-out's break: shields until `now + breakMinutes`, with a one-off monitor whose end lifts the break.
    /// iOS wants monitors of at least 15 minutes, so a shorter break's monitor starts in the past.
    static func startBreak(_ rule: Rule, now: Date = Date(), calendar: Calendar = .current) {
        markBreak(rule, now: now)
        watchBreak(rule, now: now, calendar: calendar)
    }

    /// A break's own records, which the screens and `Engine.reconcile` go by. The app writes them at once and leaves
    /// the monitor (`watchBreak`, an iOS call that can be slow) to ScreenTimeWork.
    static func markBreak(_ rule: Rule, now: Date = Date()) {
        Breaks.set(rule.id, until: breakEnd(rule, now: now))
        Stops.clear(rule.id)          // a stop belonged to an earlier break; this one blocks
        Marks.clear(rule.id)          // this stretch of use is over; the next one starts after the break
    }

    private static func breakEnd(_ rule: Rule, now: Date) -> Date {
        now.addingTimeInterval(TimeInterval(rule.plan.breakMinutes * 60))
    }

    /// A break's one-off monitor: its end lifts the break.
    static func watchBreak(_ rule: Rule, now: Date = Date(), calendar: Calendar = .current) {
        let end = breakEnd(rule, now: now)
        let start = min(now.addingTimeInterval(-60), end.addingTimeInterval(-16 * 60))
        let comps: Set<Calendar.Component> = [.hour, .minute, .second]
        let schedule = DeviceActivitySchedule(intervalStart: calendar.dateComponents(comps, from: start),
                                              intervalEnd: calendar.dateComponents(comps, from: end), repeats: false)
        Monitors.stop([Names.breakActivity(rule.id)])
        let asked = Date()
        do {
            try Monitors.start(Names.breakActivity(rule.id), schedule)
            Diag.log("break monitor until \(end) in \(Diag.seconds(since: asked))")
        } catch {
            Diag.log("break monitor FAILED: \(error)")
        }
    }

    /// Ends breaks whose time is up and restarts their count from now, so the next break comes after the full use
    /// time again. Safe to call from any callback or when the app opens (a missed break-end heals here). `slack`
    /// also ends breaks that are due within that time (a break monitor's end can come a moment early); the count
    /// still restarts at the real `now`, which the next threshold's plausibility check measures from.
    /// `lift` runs once the breaks are over and before iOS is asked anything: the monitor extension lifts their shields
    /// there, so they don't wait for the next stretch's registration (the app's own shield work does this already).
    @discardableResult
    static func finishBreaks(_ state: ArcState, now: Date = Date(), slack: TimeInterval = 0, lift: () -> Void = {},
                             failed: ([Error]) -> Void = { _ in }) -> Bool {
        let due = now.addingTimeInterval(slack)
        let done = state.rules.filter { $0.plan.kind == .timeout && (Breaks.until($0.id).map { $0 <= due } ?? false) }
        guard !done.isEmpty else { return false }
        for r in done {
            // the new stretch's count begins at the break's end: recorded before any iOS call (stopping the break's
            // monitor and registering the next stretch can take half a minute), so an edit meanwhile measures from it
            if let ended = Breaks.until(r.id), ended > (registeredAt(r.id) ?? .distantPast) {
                AppGroup.defaults.set(min(ended, now), forKey: regAtKey(r.id))
            }
            Breaks.clear(r.id)
            Marks.clear(r.id)         // a new stretch of use: its count starts at zero (Monitoring.credit)
            resetRearms(r.id)
            Diag.log("break over for \(r.id.uuidString.prefix(8))")
        }
        lift()
        Monitors.stop(done.map { Names.breakActivity($0.id) })
        failed(sync(state, now: now, force: Set(done.filter(\.plan.isOn).map(\.id))))
        return true
    }

    /// One-off monitor whose end lifts a running place block at its latest end — its set time, or the 12-hour safety
    /// end of one that ends when you leave — even if Arc Lock stays closed (like a Block-now session). Leaving itself
    /// needs none: iOS wakes the app for that.
    static func startPlaceEnd(_ id: UUID, from start: Date, to end: Date, calendar: Calendar = .current) {
        let comps: Set<Calendar.Component> = [.hour, .minute, .second]
        // iOS wants at least 15 minutes; a block set to a time lasts that long, so starting a minute early is enough
        let begin = min(start.addingTimeInterval(-60), end.addingTimeInterval(-16 * 60))
        let schedule = DeviceActivitySchedule(intervalStart: calendar.dateComponents(comps, from: begin),
                                              intervalEnd: calendar.dateComponents(comps, from: end), repeats: false)
        Monitors.stop([Names.placeActivity(id)])
        do {
            try Monitors.start(Names.placeActivity(id), schedule)
        } catch {
            Diag.log("place monitor FAILED: \(error)")
        }
    }

    static func stopPlaceEnd(_ id: UUID) {
        Monitors.stop([Names.placeActivity(id)])
    }

    /// One-off monitor whose end lifts a Block-now session even if the app is never opened again. The start is a
    /// minute in the past and only clock components are used: a start of exactly "now" can slip to tomorrow.
    static func startSession(_ s: FocusSession, calendar: Calendar = .current) throws {
        let comps: Set<Calendar.Component> = [.hour, .minute, .second]
        let schedule = DeviceActivitySchedule(intervalStart: calendar.dateComponents(comps, from: s.startedAt.addingTimeInterval(-60)),
                                              intervalEnd: calendar.dateComponents(comps, from: s.endsAt), repeats: false)
        let asked = Date()
        Monitors.stop([Names.session])
        try Monitors.start(Names.session, schedule)
        Diag.log("session monitor registered in \(Diag.seconds(since: asked))")
    }
}

/// A block a waiting deletion just removed (Engine.housekeep), with the slot its shield was in.
struct DeletedBlock {
    let id: UUID
    let slot: Int?
}

enum Engine {
    /// A block whose end is this close counts as over, and one whose start is this close counts as started, so a
    /// callback that comes a little early or late never leaves a shield behind (or misses a start).
    static let edge: TimeInterval = 60

    /// Makes the shields match the rules at `now`. Idempotent; the app calls it whenever it opens, the monitor
    /// extension after every callback. The rules are the source of truth, so a missed callback heals at the next one.
    static func reconcile(_ given: ArcState, now: Date = Date(), calendar: Calendar = .current, skip: Set<UUID> = []) {
        // another process may have saved newer rules since `given` was read: act on the freshest copy, so a block just
        // added isn't lifted and the apps of one just deleted aren't shielded in its old slot
        let latest = StateStore.load()
        let state = latest.isSetUp ? latest : given
        // a state that isn't set up may be one that couldn't be read (ArcState.isSetUp): clearing every store for it
        // would lift every block, the lock-in and deletion protection. Everything stays as it is until a real read.
        guard state.isSetUp else { return }
        for slot in 0..<Names.slotCount {
            let name = Names.store(slot: slot)
            guard let rule = state.rules.first(where: { state.slot(of: $0.id) == slot }) else {
                Shielding.clear(name)
                continue
            }
            if skip.contains(rule.id) { continue }
            if isBlocking(rule, now: now, calendar: calendar) {
                Shielding.apply(rule.selection, domains: rule.plan.domains, to: name, hold: state.isStrict(rule, now: now))
            } else {
                Shielding.clear(name)
            }
        }
        let sessionOn = state.session.map { $0.endsAt.timeIntervalSince(now) > edge && $0.startedAt <= now.addingTimeInterval(edge) } ?? false
        if let s = state.session, sessionOn {
            Shielding.apply(s.selection, domains: s.domains, to: Names.sessionStore, hold: state.isStrict(s, now: now))
        } else {
            Shielding.clear(Names.sessionStore)
        }
        let lockIn = (state.lockInUntil?.timeIntervalSince(now) ?? 0) > edge
        Shielding.setLockIn(lockIn)
        let strictSession = sessionOn && (state.session.map { state.isStrict($0, now: now) } ?? false)
        Shielding.holdClock(lockIn || strictSession
                            || state.rules.contains { ($0.plan.isOn && state.isStrict($0, now: now)) || $0.pending != nil })
        Shielding.guardDeletion(state.onboarded && state.deletionProtection)
    }

    /// A rule's status at `now`, from what was recorded (use, breaks, stops, a place block's visit).
    static func status(_ rule: Rule, now: Date, calendar: Calendar = .current) -> RuleStatus {
        Status.of(rule.plan, now: now, reachedAt: Marks.reachedAt(rule.id), breakUntil: Breaks.until(rule.id),
                  stoppedUntil: Stops.until(rule.id), visit: rule.plan.kind == .place ? PlaceVisits.get(rule.id) : nil,
                  calendar: calendar)
    }

    /// Whether a rule should shield at `now` (see `edge`).
    static func isBlocking(_ rule: Rule, now: Date, calendar: Calendar = .current) -> Bool {
        let status = Engine.status(rule, now: now, calendar: calendar)
        // A break can be as short as a minute, so no edge here: `finishBreaks` ends it (allowing for an early callback).
        if case .onBreak(let until) = status { return until > now }
        if case .atPlace(let latest) = status { return latest.timeIntervalSince(now) > edge }   // until you leave, or the safety end
        if let until = status.blockingUntil { return until.timeIntervalSince(now) > edge }
        if case .waiting(let next?) = status, next.timeIntervalSince(now) <= edge { return true }
        return false
    }

    static func store(for id: UUID, in state: ArcState) -> ManagedSettingsStore.Name? {
        state.slot(of: id).map { Names.store(slot: $0) }
    }

    /// A deleted block's shield, place-end monitor and registration record. The extensions clear them right away; the
    /// app hands them to ScreenTimeWork (its iOS calls can be slow).
    static func cleanUp(_ gone: [DeletedBlock]) {
        for g in gone {
            if let slot = g.slot { Shielding.clear(Names.store(slot: slot)) }
            Monitoring.stopPlaceEnd(g.id)
            Monitoring.forget(g.id)
        }
    }

    /// Ends an expired lock-in and Block-now session, then applies pending (looser) changes whose time has come —
    /// never during a lock-in. Writes only when something changed (the app may be writing too). Blocks a waiting
    /// deletion removes go to `cleanUp` once the state is saved.
    @discardableResult
    static func housekeep(now: Date = Date(), cleanUp: ([DeletedBlock]) -> Void = Engine.cleanUp) -> (ArcState, Bool) {
        var st = StateStore.load()
        // nothing to tidy in a state that isn't set up — and one that couldn't be read must not be written back
        guard st.isSetUp else { return (st, false) }
        var probe = st
        let (due, moved) = tidy(&probe, now: now)
        guard !due.isEmpty || moved || probe.session != st.session || probe.lockInUntil != st.lockInUntil
              || probe.deletionProtection != st.deletionProtection || probe.strictLock != st.strictLock
              || probe.strictUntil != st.strictUntil else { return (st, false) }
        // deleted blocks: their slot's shield, place monitor and registration go once the state is saved
        var gone: [DeletedBlock] = []
        st = StateStore.update { fresh in
            let before = fresh.rules
            let (ids, _) = tidy(&fresh, now: now)
            gone = settleLanded(ids, before: before, fresh: fresh, now: now)
            fresh.assignSlots()
        }
        if !gone.isEmpty { cleanUp(gone) }
        return (st, st.isSetUp)          // not set up: the fresh read failed and nothing was written
    }

    /// The housekeeping itself, run on a copy first (to see whether anything changes) and then on the state being
    /// saved. Returns the blocks whose waiting change (or deletion) landed, and whether a lock-in moved a waiting change.
    private static func tidy(_ s: inout ArcState, now: Date) -> (Set<UUID>, Bool) {
        // a lock-in holds queued changes; a limit's or time-out's change still lands on its own reset (checked
        // before an ended lock-in is cleared, so the moment it ends can't apply one mid-period)
        let moved = Pending.holdForLockIn(&s.rules, lockInUntil: s.lockInUntil, calendar: .autoupdatingCurrent)
        if let l = s.lockInUntil, l <= now { s.lockInUntil = nil }
        // the time the strict blocks needed (their own resets or ends); a callback a moment early still counts
        if let off = s.deletionProtectionOffAt, off.timeIntervalSince(now) <= edge, (s.lockInUntil ?? .distantPast) <= now {
            s.deletionProtection = false
            s.deletionProtectionOffAt = nil
        }
        // a switch-off saved by an older version (it waited for midnight) applies the new way: each strict block
        // keeps its lock until its own reset or the end of its run
        if s.strictLock, s.strictLockOffAt != nil, (s.lockInUntil ?? .distantPast) <= now {
            s.switchStrictOff(now: now, calendar: .autoupdatingCurrent) { Engine.status($0, now: now, calendar: .autoupdatingCurrent) }
        }
        // a hold ending this close counts as over (see `edge`), so a callback a moment early still frees the clock
        if s.strictUntil.contains(where: { $0.value.timeIntervalSince(now) <= edge }) {
            s.strictUntil = s.strictUntil.filter { $0.value.timeIntervalSince(now) > edge }
        }
        // a place block's hold lasts as long as its visit's block: gone once that's over (left, or its time is up)
        let idlePlaces = Set(s.rules.filter { $0.plan.kind == .place && !PlaceRules.isRunning(PlaceVisits.get($0.id), now: now) }
            .map(\.id.uuidString))
        if s.strictUntil.keys.contains(where: idlePlaces.contains) { s.strictUntil = s.strictUntil.filter { !idlePlaces.contains($0.key) } }
        if let sess = s.session, sess.endsAt <= now { s.session = nil }
        return (Pending.applyDue(&s.rules, now: now, frozenUntil: s.lockInUntil), moved)
    }

    /// Waiting changes just landed (`ids`; `before`: the rules until then, `fresh`: the state they landed in): each
    /// block starts its count clean, and one a waiting deletion removed loses its records too. Returns those deleted
    /// blocks, with the slot their shield was in.
    private static func settleLanded(_ ids: Set<UUID>, before: [Rule], fresh: ArcState, now: Date) -> [DeletedBlock] {
        var gone: [DeletedBlock] = []
        for id in ids {
            // the change restarts the count; old marks or credit would mean a different limit (e.g. after a
            // time-zone change applied it mid-day, or a new reset time) — start clean rather than risk a false lock
            Marks.clear(id)
            Credits.clear(id)
            // a new reset time: its new day may have begun before now, with use the old day already counted —
            // count from now until its first reset under the new time
            if let old = before.first(where: { $0.id == id }), let new = fresh.rules.first(where: { $0.id == id }),
               new.plan.kind == .limit, old.plan.resetAt != new.plan.resetAt {
                FreshCounts.set(id, until: Period.end(after: now, resetAt: new.plan.resetAt, calendar: .autoupdatingCurrent))
            }
            guard !fresh.rules.contains(where: { $0.id == id }) else { continue }
            FreshCounts.clear(id)
            gone.append(DeletedBlock(id: id, slot: fresh.slot(of: id)))
            Restarts.clear(id)
            Breaks.clear(id)
            Stops.clear(id)
            PlaceVisits.clear(id)
        }
        return gone
    }

    /// Whether `now` falls in a period (day, from the block's reset time) this limit or time-out counts.
    static func counts(_ rule: Rule, now: Date, calendar: Calendar = .current) -> Bool {
        rule.plan.isOn && rule.plan.kind.countsUse
            && rule.plan.days.contains(Period.weekday(containing: now, resetAt: rule.plan.resetAt, calendar: calendar))
    }
}

enum Notify {
    static func post(id: String, title: String, body: String) {
        guard StateStore.load().headsUp else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }
}
