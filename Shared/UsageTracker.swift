// The widgets' screen time (Extensions/Widgets): a monitor of its own ("usage") over what the person chose in Apple's
// picker (All Apps & Categories for all of it), with an event every 5 minutes of use (UsageSteps). Each step iOS
// reports is kept on this iPhone only (UsageLog, in the App Group); nothing leaves it. Off until turned on in Settings
// (App/Widgets/ScreenTimeSetup.swift). It keeps one of iOS's 20 monitors, so while it's on there can be 17 blocks.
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
    private static let earlyKey = "usage.early"
    private static let rearmDayKey = "usage.rearmDay"
    private static let rearmCountKey = "usage.rearmCount"

    static var isOn: Bool { AppGroup.defaults.bool(forKey: onKey) }

    /// Whether its monitor fits next to the blocks within iOS's 20 (the same count as adding a block: Capacity). A block
    /// always comes first: without room it doesn't turn on, and once on it pauses while the blocks need every monitor
    /// (Monitoring.sync).
    static func hasRoom(_ state: ArcState = StateStore.load()) -> Bool {
        Capacity.fits(state.rules.map(\.plan), reserved: state.unreadRules.count, tracker: true)
    }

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

    /// When iOS last began counting from a registration (each midnight it begins again by itself).
    static var registeredAt: Date? { AppGroup.defaults.object(forKey: registeredKey) as? Date }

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
            throw error
        }
        ScreenTimeSummary.reload()
    }

    /// Turns it off: the monitor goes (an iOS call: the app runs it through ScreenTimeWork). The log stays, so turned on
    /// again within a week or two, the comparisons pick up.
    static func disable() {
        AppGroup.defaults.removeObject(forKey: onKey)
        Monitors.stop([Names.usage])
        ScreenTimeSummary.reload()
    }

    /// Registers the monitor: midnight to midnight, repeating, one event per step. It counts from now, not from
    /// midnight: iOS sometimes reports every threshold at once right after registering, and with earlier use counted
    /// those couldn't be told from real ones. Counting from now, they're refused as more use than time passed. iOS then
    /// won't report those steps again today, so if that happened during this call it registers once more (at most 3
    /// times a day). Called by enable() and by Monitoring.sync when the monitor is missing; always through Monitors.
    static func register(now: Date = Date(), calendar: Calendar = .current) throws {
        guard let sel = selection else { return }
        let day = DeviceActivitySchedule(intervalStart: DateComponents(hour: 0, minute: 0),
                                         intervalEnd: DateComponents(hour: 23, minute: 59), repeats: true)
        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        for minutes in UsageSteps.all {
            events[DeviceActivityEvent.Name(UsageSteps.eventName(minutes))] = DeviceActivityEvent(
                applications: sel.applicationTokens, categories: sel.categoryTokens, webDomains: sel.webDomainTokens,
                threshold: DateComponents(hour: minutes / 60, minute: minutes % 60), includesPastActivity: false)
        }
        // before the call: the steps iOS reports during it are judged against this
        AppGroup.defaults.set(now, forKey: registeredKey)
        AppGroup.defaults.removeObject(forKey: earlyKey)
        var l = log
        l.begin(since: now)
        save(l)
        try Monitors.start(Names.usage, day, events: events)
        Diag.log("usage monitor registered (\(events.count) events) in \(Diag.seconds(since: now))")
        if AppGroup.defaults.bool(forKey: earlyKey), takeRearm(now: now, calendar: calendar) {
            Diag.log("usage: iOS reported steps early while registering: registering again")
            try register(now: Date(), calendar: calendar)
        }
    }

    /// One more registration today, if fewer than 3 have been made after early steps.
    private static func takeRearm(now: Date, calendar: Calendar) -> Bool {
        let today = calendar.startOfDay(for: now)
        let count = (AppGroup.defaults.object(forKey: rearmDayKey) as? Date) == today ? AppGroup.defaults.integer(forKey: rearmCountKey) : 0
        guard count < 3 else { return false }
        AppGroup.defaults.set(today, forKey: rearmDayKey)
        AppGroup.defaults.set(count + 1, forKey: rearmCountKey)
        return true
    }

    /// A step iOS reported (the monitor extension, under its lock). Returns whether it was kept.
    @discardableResult
    static func record(event: DeviceActivityEvent.Name, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard isOn, let minutes = UsageSteps.minutes(ofEvent: event.rawValue) else { return false }
        let midnight = calendar.startOfDay(for: now)
        let since = max(midnight, registeredAt ?? midnight)
        var l = log
        guard l.record(minutes: minutes, since: since, now: now) else {
            // more use than time since iOS began counting: early. Right after registering, iOS has likely reported every
            // step (and won't again today): register() registers once more.
            if now.timeIntervalSince(registeredAt ?? .distantPast) < 60 { AppGroup.defaults.set(true, forKey: earlyKey) }
            Diag.log("usage \(minutes) min refused: early (counting since \(since))")
            return false
        }
        l.prune(before: calendar.date(byAdding: .day, value: -15, to: midnight) ?? midnight)
        save(l)
        // a line an hour, to compare with Settings › Screen Time on an iPhone (the log keeps 400 lines)
        if minutes % 60 == 0 { Diag.log("usage \(minutes) min counted since \(since), \(l.minutes(on: now, calendar: calendar)) min today") }
        return true
    }
}

/// What the screen-time widget shows.
struct ScreenTimeSnapshot: Sendable {
    var on: Bool
    /// On, but paused while the blocks need every monitor (UsageTracker.hasRoom).
    var paused: Bool
    /// Today so far, and yesterday by the same time of day.
    var today: UsageLog.Comparison
    /// Yesterday's whole day (nil: not tracked).
    var yesterday: Int?
    /// When today's counting began, if after midnight (the first day, or registered again).
    var countingSince: Date?
    /// This week so far, and last week by the same point.
    var week: UsageLog.Comparison
    var days: [Int?]
    var lastDays: [Int?]
    /// Which of `days` is today.
    var todayIndex: Int
    /// "M", "T"… starting with the calendar's first weekday.
    var weekdays: [String]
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
        let since = log.countingSince(now, calendar: calendar) ?? UsageTracker.registeredAt.map { max($0, midnight) }
        return ScreenTimeSnapshot(
            on: UsageTracker.isOn,
            paused: UsageTracker.isOn && !UsageTracker.hasRoom(),
            today: log.today(now, calendar: calendar),
            yesterday: log.countingSince(yesterday, calendar: calendar) == nil ? nil : log.minutes(on: yesterday, calendar: calendar),
            countingSince: since.flatMap { $0 > midnight.addingTimeInterval(60) ? $0 : nil },
            week: week.total, days: week.days, lastDays: week.lastDays,
            todayIndex: max(0, min(6, calendar.dateComponents([.day], from: start, to: midnight).day ?? 0)),
            weekdays: weekdays)
    }

    /// Asks WidgetKit to redraw the screen-time widget (best effort, see WidgetSummary.reload).
    static func reload() {
        #if canImport(WidgetKit) && !HARNESS
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
        #endif
    }
}
