// The widgets' screen time (Extensions/Widgets): a monitor of its own ("usage") over what the person chose in Apple's
// picker (All Apps & Categories for all of it), with an event every 5 minutes of use (UsageSteps). Each step iOS
// reports is kept on this iPhone only (UsageLog, in the App Group); nothing leaves it. Off until turned on in Settings
// (App/Views/ScreenTimeCard.swift). It keeps one of iOS's 20 monitors, so while it's on there can be 17 blocks; when
// the blocks need every monitor anyway (an update, a change landing), it pauses for them.
import DeviceActivity
import FamilyControls
import Foundation
#if canImport(WidgetKit) && !HARNESS
import WidgetKit
#endif

enum UsageTracker {
    private static let onKey = "usage.on"
    private static let selectionKey = "usage.selection"
    private static let logKey = "usage.log"
    private static let registeredKey = "usage.registeredAt"
    private static let registrationKey = "usage.registration"
    private static let historyKey = "usage.registrations"
    private static let checkedKey = "usage.checked"
    private static let registeringKey = "usage.registering"
    private static let earlyKey = "usage.early"
    private static let rearmedKey = "usage.rearmed"
    private static let rearmDayKey = "usage.rearmDay"
    private static let rearmCountKey = "usage.rearmCount"

    /// Its own lock, never the blocks' (ActivityMonitor.serial): iOS can report every step at once while a block's
    /// callback is registering this monitor, and waits for each of those callbacks before the call returns. Never held
    /// during an iOS call that registers or stops a monitor.
    private static let lock = NSLock()

    static var isOn: Bool { AppGroup.defaults.bool(forKey: onKey) }

    /// Whether its monitor fits next to the blocks within iOS's 20, counted as a block's save counts them (a change
    /// waiting for its reset that needs more monitors counts as that change). A block always comes first: without room
    /// it doesn't turn on, and once on it pauses while the blocks need every monitor (Monitoring.sync).
    static func hasRoom(_ state: ArcState = StateStore.load()) -> Bool {
        Capacity.fits(Capacity.plans(state.rules), reserved: state.unreadRules.count, tracker: true)
    }

    /// Whether it takes a monitor from the blocks' 20 now: on, and not paused. Paused, it gives way, so a block's
    /// change is never refused for it.
    static func takesRoom(_ state: ArcState) -> Bool { isOn && hasRoom(state) }

    enum Refusal: LocalizedError {
        /// The blocks use every monitor iOS allows an app.
        case noRoom
        var errorDescription: String? {
            String(localized: "Delete a block first: with screen time in widgets on, there can be up to \(Capacity.maxBlocks(tracker: true)) blocks.",
                   table: "Widgets")
        }
    }

    static var selection: FamilyActivitySelection? {
        AppGroup.defaults.data(forKey: selectionKey).flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }
    }

    static var log: UsageLog {
        AppGroup.defaults.data(forKey: logKey).flatMap { try? JSONDecoder().decode(UsageLog.self, from: $0) } ?? UsageLog()
    }

    private static func save(_ log: UsageLog) {
        if let d = try? JSONEncoder().encode(log) { AppGroup.defaults.set(d, forKey: logKey) }
    }

    /// When iOS began counting for the registration it holds (each midnight it begins again by itself).
    static var registeredAt: Date? { AppGroup.defaults.object(forKey: registeredKey) as? Date }

    /// The number of the registration iOS holds (as far as Arc Lock knows): its steps' names carry it (UsageSteps).
    static var registration: Int { AppGroup.defaults.integer(forKey: registrationKey) }

    /// A registration under way: from taking its number (with it, under the lock) until iOS has answered. Wider than
    /// Monitors' mark, which starts only with the call: a late step of the registration before, arriving in between,
    /// would otherwise look like a sign that iOS holds that one.
    private static var registering: Bool {
        guard let at = AppGroup.defaults.object(forKey: registeringKey) as? Date else { return false }
        return (0..<60).contains(Date().timeIntervalSince(at))
    }

    /// A call about this monitor is under way (this process's or the other's).
    static var busy: Bool { registering || Monitors.isEcho(Names.usage) }

    /// When each recent registration was made, by number (the last 8), to go back to one iOS kept.
    private static var history: [String: Date] {
        get { (AppGroup.defaults.dictionary(forKey: historyKey) as? [String: Date]) ?? [:] }
        set { AppGroup.defaults.set(newValue, forKey: historyKey) }
    }

    /// Turns it on for `selection` and registers the monitor: an iOS call that can be slow, so the app runs this
    /// through ScreenTimeWork. If iOS refuses the monitor it stays off and the error is thrown.
    static func enable(selection: FamilyActivitySelection, now: Date = Date()) throws {
        guard hasRoom() else { throw Refusal.noRoom }
        guard let d = try? JSONEncoder().encode(selection) else { return }
        AppGroup.defaults.set(d, forKey: selectionKey)
        // on first: a monitor sync running meanwhile would otherwise stop the new monitor as unknown
        AppGroup.defaults.set(true, forKey: onKey)
        do {
            try register(now: now)
        } catch {
            AppGroup.defaults.removeObject(forKey: onKey)
            AppGroup.defaults.removeObject(forKey: selectionKey)
            stopped(at: now)
            throw error
        }
        ScreenTimeSummary.reload()
    }

    /// Turns it off: the monitor goes (an iOS call: the app runs it through ScreenTimeWork) and the chosen apps are
    /// forgotten. The counts stay for 15 days (`prune`), so turned on again soon, the comparisons pick up.
    static func disable(now: Date = Date()) {
        AppGroup.defaults.removeObject(forKey: onKey)
        AppGroup.defaults.removeObject(forKey: selectionKey)
        Monitors.stop([Names.usage])
        stopped(at: now)
        // when it registered: only the log's counts stay (15 days)
        for key in [registeredKey, historyKey, checkedKey, earlyKey, rearmedKey, rearmDayKey, rearmCountKey, registeringKey] {
            AppGroup.defaults.removeObject(forKey: key)
        }
        ScreenTimeSummary.reload()
    }

    /// Fresh tokens for the same apps (iOS's token refresh): kept, and the monitor registered again with them if it's
    /// counting. The app runs this through ScreenTimeWork.
    static func renew(_ fresh: (FamilyActivitySelection) -> FamilyActivitySelection) throws {
        guard isOn, let sel = selection, let d = try? JSONEncoder().encode(fresh(sel)) else { return }
        AppGroup.defaults.set(d, forKey: selectionKey)
        guard hasRoom(), DeviceActivityCenter().activities.contains(Names.usage) else { return }
        try register()
    }

    /// Counting stopped (turned off, paused while the blocks need every monitor, or its monitor is gone): from here on,
    /// days aren't counted (and so not compared) until it's registered again.
    static func stopped(at now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        var l = log
        guard l.spans.last?.end == nil, !l.spans.isEmpty else { return }
        l.end(at: now)
        save(l)
    }

    /// iOS holds its monitor, so it's counting: a span is open (a call that failed but registered all the same, or a
    /// "monitor gone" that was only a passing empty answer, could have left none). Monitoring.resumeUsage.
    static func counting(at now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        var l = log
        guard l.countingNowSince == nil else { return }
        l.begin(since: now)
        save(l)
        Diag.log("usage: iOS holds its monitor: counting")
    }

    /// Forgets counts older than 15 days, also while it's off (Monitoring.sync at least every midnight, and the app
    /// each time it opens, even without Screen Time access).
    static func prune(now: Date = Date(), calendar: Calendar = .current) {
        lock.lock(); defer { lock.unlock() }
        guard AppGroup.defaults.data(forKey: logKey) != nil else { return }
        let midnight = calendar.startOfDay(for: now)
        var l = log
        let before = l
        l.prune(before: calendar.date(byAdding: .day, value: -15, to: midnight) ?? midnight)
        if l != before { save(l) }
    }

    /// Registers the monitor: midnight to midnight, repeating, one event per step, named for this registration. It counts
    /// from now, not from midnight: iOS sometimes reports every threshold at once right after registering, and with
    /// earlier use counted those couldn't be told from real ones. Counting from now, they're refused as more use than
    /// time passed, and since iOS then won't report those steps again today, it registers once more (`rearm`). Called by
    /// enable(), renew() and Monitoring.resumeUsage; always through Monitors.
    static func register(now: Date = Date(), calendar: Calendar = .current) throws {
        guard let sel = selection else {
            // nothing it could count (the choice can't be read): off, rather than on with nothing counted
            AppGroup.defaults.removeObject(forKey: onKey)
            stopped(at: now)
            Diag.log("usage: the chosen apps can't be read: turned off")
            ScreenTimeSummary.reload()
            return
        }
        // before the call: the steps iOS reports during it are judged against these
        lock.lock()
        let number = registration + 1
        AppGroup.defaults.set(Date(), forKey: registeringKey)
        AppGroup.defaults.set(number, forKey: registrationKey)
        AppGroup.defaults.set(now, forKey: registeredKey)
        var h = history
        h[String(number)] = now
        history = h.filter { (Int($0.key) ?? 0) > number - 8 }
        lock.unlock()
        let day = DeviceActivitySchedule(intervalStart: DateComponents(hour: 0, minute: 0),
                                         intervalEnd: DateComponents(hour: 23, minute: 59), repeats: true)
        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        for minutes in UsageSteps.all {
            events[DeviceActivityEvent.Name(UsageSteps.eventName(minutes, registration: number))] = DeviceActivityEvent(
                applications: sel.applicationTokens, categories: sel.categoryTokens, webDomains: sel.webDomainTokens,
                threshold: DateComponents(hour: minutes / 60, minute: minutes % 60), includesPastActivity: false)
        }
        do {
            try Monitors.start(Names.usage, day, events: events)
        } catch {
            lock.lock(); AppGroup.defaults.removeObject(forKey: registeringKey); lock.unlock()
            Diag.log("usage monitor #\(number) FAILED: \(error)")
            guard settle(afterFailing: number, now: now) else { throw error }
            Diag.log("usage: iOS registered #\(number) all the same")
        }
        lock.lock()
        AppGroup.defaults.removeObject(forKey: registeringKey)
        var l = log
        l.begin(since: now)
        save(l)
        lock.unlock()
        Diag.log("usage monitor registered (\(events.count) events, #\(number)) in \(Diag.seconds(since: now))")
        ScreenTimeSummary.reload()
        // steps iOS reported early during the call: registered again now the call is done (not from those callbacks:
        // iOS waits for them, and a call made in one would wait for iOS)
        if AppGroup.defaults.object(forKey: earlyKey) as? Int == number {
            rearm(after: number, now: Date(), calendar: calendar)
        }
    }

    /// The registration whose steps iOS reports now, read from the monitor iOS holds (nil: it holds none).
    private static func held() -> Int? {
        DeviceActivityCenter().events(for: Names.usage).keys.lazy.compactMap { UsageSteps.parse($0.rawValue)?.registration }.first
    }

    /// After a registration call that failed: true if iOS took it all the same (a dropped reply), so it counts as made.
    /// If iOS kept the one before, counting goes on with that one; if it holds no monitor (asked twice: one answer
    /// right after a dropped connection may be empty), counting has stopped.
    private static func settle(afterFailing number: Int, now: Date) -> Bool {
        let kept = held()
        let none = kept == nil && !DeviceActivityCenter().activities.contains(Names.usage)
        lock.lock(); defer { lock.unlock() }
        guard registration == number else { return false }    // registered again meanwhile: that one decides
        if kept == number { return true }
        if let kept {
            adopt(kept)
        } else if none {
            var l = log
            if l.spans.last?.end == nil, !l.spans.isEmpty { l.end(at: now); save(l) }
        }
        return false
    }

    /// Counts with registration `number` (under the lock): the one iOS holds.
    private static func adopt(_ number: Int) {
        AppGroup.defaults.set(number, forKey: registrationKey)
        if let at = history[String(number)] { AppGroup.defaults.set(at, forKey: registeredKey) }
        // its re-arm, if one was tried, didn't take: the next early steps may try again
        if AppGroup.defaults.object(forKey: rearmedKey) as? Int == number { AppGroup.defaults.removeObject(forKey: rearmedKey) }
        Diag.log("usage: iOS holds registration #\(number): counting with it")
    }

    /// A step of a registration other than the one Arc Lock thinks iOS holds, with no call about the monitor under way:
    /// usually a late step of the one before (ignored), but two processes registering at once can leave iOS holding
    /// the other one. iOS is asked at most once a minute (a burst of late steps asks once).
    private static func checkHeld() {
        lock.lock()
        let mine = registration
        let last = AppGroup.defaults.object(forKey: checkedKey) as? Date
        let asked = last.map { (0..<60).contains(Date().timeIntervalSince($0)) } ?? false
        if !asked { AppGroup.defaults.set(Date(), forKey: checkedKey) }
        lock.unlock()
        guard !asked, let kept = held(), kept != mine else { return }
        lock.lock(); defer { lock.unlock() }
        if registration == mine, !busy { adopt(kept) }
    }

    /// After iOS reported registration `number`'s steps early (and so won't report them again today): registered once
    /// more, counting from now, if that's still the latest registration, it hasn't been tried for it yet, it's on,
    /// there's room, no other call about this monitor is under way, and fewer than 3 were made today.
    private static func rearm(after number: Int, now: Date, calendar: Calendar) {
        lock.lock()
        let go = registration == number && AppGroup.defaults.object(forKey: rearmedKey) as? Int != number && isOn
            && !busy && hasRoom() && takeRearm(now: now, calendar: calendar)
        if go { AppGroup.defaults.set(number, forKey: rearmedKey) }
        lock.unlock()
        guard go else { return }
        Diag.log("usage: iOS reported steps early: registering again")
        do { try register(now: now, calendar: calendar) } catch { Diag.log("usage: registering again FAILED: \(error)") }
    }

    /// One more registration today, if fewer than 3 have been made after early steps (under the lock).
    private static func takeRearm(now: Date, calendar: Calendar) -> Bool {
        let today = calendar.startOfDay(for: now)
        let count = (AppGroup.defaults.object(forKey: rearmDayKey) as? Date) == today ? AppGroup.defaults.integer(forKey: rearmCountKey) : 0
        guard count < 3 else { return false }
        AppGroup.defaults.set(today, forKey: rearmDayKey)
        AppGroup.defaults.set(count + 1, forKey: rearmCountKey)
        return true
    }

    enum Step: Equatable {
        /// Counted: this many minutes since counting began.
        case kept(Int)
        /// More use than time since counting began, reported outside a call about this monitor: registration `Int`.
        case early(Int)
        /// Not counted, nothing to do (off, another registration's step, or early during a call: see `register`).
        case ignored
    }

    /// A step iOS reported (the monitor extension, never under the blocks' lock): counted, and the widget redrawn every
    /// 15 minutes of use (WidgetKit allows only so many redraws a day); after early steps it registers again.
    static func reached(_ event: DeviceActivityEvent.Name, now: Date = Date(), calendar: Calendar = .current) {
        switch record(event: event, now: now, calendar: calendar) {
        case .kept(let minutes): if minutes % 15 == 0 { ScreenTimeSummary.reload() }
        case .early(let number): rearm(after: number, now: now, calendar: calendar)
        case .ignored: break
        }
    }

    @discardableResult
    static func record(event: DeviceActivityEvent.Name, now: Date = Date(), calendar: Calendar = .current) -> Step {
        guard isOn, let step = UsageSteps.parse(event.rawValue) else { return .ignored }
        if step.registration != registration, !busy { checkHeld() }
        lock.lock(); defer { lock.unlock() }
        // a step of an earlier registration, reported late: the latest one counts afresh, and this one is no sign of
        // its use (taken as early, it would make the latest one register again)
        guard step.registration == registration else { return .ignored }
        let midnight = calendar.startOfDay(for: now)
        let since = max(midnight, registeredAt ?? midnight)
        var l = log
        guard l.record(minutes: step.minutes, since: since, now: now) else {
            // more use than time since iOS began counting: early (a line for the first step, not one for each of 192)
            if step.minutes == UsageSteps.step { Diag.log("usage: steps refused as early (counting since \(since))") }
            guard !busy else {
                AppGroup.defaults.set(step.registration, forKey: earlyKey)
                return .ignored
            }
            return .early(step.registration)
        }
        l.prune(before: calendar.date(byAdding: .day, value: -15, to: midnight) ?? midnight)
        save(l)
        // a line an hour, to compare with Settings › Screen Time on an iPhone (the log keeps 400 lines)
        if step.minutes % 60 == 0 { Diag.log("usage \(step.minutes) min counted since \(since), \(l.minutes(on: now, calendar: calendar)) min today") }
        return .kept(step.minutes)
    }
}

/// What the screen-time widget shows.
struct ScreenTimeSnapshot: Sendable {
    var on: Bool
    /// On, but paused while the blocks need every monitor (UsageTracker.hasRoom).
    var paused: Bool
    /// Today so far, and yesterday by the same time of day (nil: not comparable).
    var today: UsageLog.Comparison
    /// Yesterday's whole day (nil: not counted).
    var yesterday: Int?
    /// When the counting going on now began, if after midnight (the first day, or counting again after a pause or off).
    var countingSince: Date?
    /// This week so far, and last week by the same point (nil: not comparable).
    var week: UsageLog.Comparison
    var days: [Int?]
    var lastDays: [Int?]
    /// Which of `days` is today.
    var todayIndex: Int
    /// "M", "T"… starting with the calendar's first weekday.
    var weekdays: [String]
    /// Today is counted from midnight but yesterday only in part (turned on during it, or paused): today is the first
    /// full day to compare.
    var yesterdayPartial = false
    /// This week is counted from its start but last week only in part: this is the first full week.
    var lastWeekPartial = false
    /// When the counting going on now began, if after this week's start (turned on, or counting again, this week).
    var weekSince: Date? = nil
}

enum ScreenTimeSummary {
    /// The screen-time widget's kind, for WidgetKit.
    static let kind = "ScreenTime"

    static func snapshot(now: Date = Date(), calendar: Calendar = .current) -> ScreenTimeSnapshot {
        let log = UsageTracker.log
        let midnight = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
        let week = log.week(now, calendar: calendar)
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? midnight
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let weekdays = (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
        let today = log.today(now, calendar: calendar)
        let counted = log.countingSince(yesterday, calendar: calendar) != nil
        let open = log.countingNowSince
        return ScreenTimeSnapshot(
            on: UsageTracker.isOn,
            paused: UsageTracker.isOn && !UsageTracker.hasRoom(),
            today: today,
            yesterday: counted ? log.minutes(on: yesterday, calendar: calendar) : nil,
            countingSince: open.flatMap { $0 > midnight.addingTimeInterval(60) ? $0 : nil },
            week: week.total, days: week.days, lastDays: week.lastDays,
            todayIndex: max(0, min(6, calendar.dateComponents([.day], from: start, to: midnight).day ?? 0)),
            weekdays: weekdays,
            yesterdayPartial: today.before == nil && counted && log.counted(from: midnight, to: now),
            lastWeekPartial: week.total.before == nil && week.lastDays.contains { $0 != nil } && log.counted(from: start, to: now),
            weekSince: open.flatMap { $0 > start.addingTimeInterval(60) ? $0 : nil })
    }

    /// Asks WidgetKit to redraw the screen-time widget (best effort, see WidgetSummary.reload).
    static func reload() {
        #if canImport(WidgetKit) && !HARNESS
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
        #endif
    }
}
