// What the Home Screen widget shows (Extensions/Widgets): the blocks holding something now, soonest end first, then
// the ones counting use, then what starts next. Built from the shared state and what the monitor recorded (use marks,
// breaks, stops, place visits); it never calls Screen Time, so the widget needs no Family Controls entitlement.
import Foundation
#if canImport(WidgetKit) && !HARNESS
import WidgetKit
#endif

struct WidgetRow: Hashable, Sendable {
    enum Kind: Hashable, Sendable { case blockNow, schedule, limit, timeout, place }
    enum Left: Hashable, Sendable {
        /// Holding something until a known time.
        case until(Date)
        /// A place block with no set end.
        case untilYouLeave
        /// A daily limit still counting: about this many minutes left today (iOS reports use in tenths).
        case minutesLeft(Int)
        /// A time-out still counting: about this many minutes of use before its next break.
        case breakIn(Int)
        /// Not running yet: when it starts.
        case startsAt(Date)
    }
    var id: String
    var name: String
    var kind: Kind
    var left: Left
    var strict: Bool
    /// When what it's doing now began, if known: a schedule's window start, a break's or Block now's start (a ring
    /// can show how far along it is).
    var since: Date?
    /// For a limit or time-out still counting: how much of it is used, in tenths.
    var used: Int = 0
    /// For a daily limit still counting: when it resets.
    var resets: Date? = nil
    /// For a time-out still counting: its stretch of use and its break, in minutes.
    var stretch: (use: Int, rest: Int)? = nil

    static func == (a: WidgetRow, b: WidgetRow) -> Bool {
        a.id == b.id && a.name == b.name && a.kind == b.kind && a.left == b.left && a.strict == b.strict
            && a.since == b.since && a.used == b.used && a.resets == b.resets
            && a.stretch?.use == b.stretch?.use && a.stretch?.rest == b.stretch?.rest
    }
    func hash(into h: inout Hasher) { h.combine(id); h.combine(left); h.combine(used) }

    var isBlocking: Bool {
        switch left {
        case .until, .untilYouLeave: true
        case .minutesLeft, .breakIn, .startsAt: false
        }
    }
}

enum WidgetSummary {
    /// The widget's kind, for WidgetKit.
    static let kind = "Blocks"

    /// The rows at `now`: blocking first (soonest end first, "until you leave" last), then the ones counting (least
    /// left first), then the next to start.
    static func rows(_ state: ArcState, now: Date, calendar: Calendar = .current) -> [WidgetRow] {
        var blocking: [(end: Date, row: WidgetRow)] = []
        var counting: [(left: Int, row: WidgetRow)] = []
        var next: (at: Date, row: WidgetRow)?
        if let s = state.session, s.endsAt > now {
            let row = WidgetRow(id: "session", name: L("Block now"), kind: .blockNow, left: .until(s.endsAt),
                                strict: state.isStrict(s, now: now), since: s.startedAt)
            blocking.append((s.endsAt, row))
        }
        for rule in state.rules where rule.plan.isOn {
            let plan = rule.plan
            let strict = state.isStrict(rule, now: now)
            func row(_ left: WidgetRow.Left, since: Date? = nil, used: Int = 0) -> WidgetRow {
                WidgetRow(id: rule.id.uuidString, name: plan.displayName, kind: rowKind(plan.kind), left: left,
                          strict: strict, since: since, used: used)
            }
            switch Engine.status(rule, now: now, calendar: calendar) {
            case .running(let until):
                let began = plan.kind == .schedule ? windowStart(plan.start, before: now, calendar: calendar)
                                                   : PlaceVisits.get(rule.id)?.started
                blocking.append((until, row(.until(until), since: began)))
            case .reached(let until):
                blocking.append((until, row(.until(until), since: Marks.reachedAt(rule.id))))
            case .onBreak(let until):
                let began = until.addingTimeInterval(-TimeInterval(plan.breakMinutes * 60))
                blocking.append((until, row(.until(until), since: began)))
            case .atPlace:
                blocking.append((.distantFuture, row(.untilYouLeave, since: PlaceVisits.get(rule.id)?.started)))
            case .counting:
                let period = Period.start(containing: now, resetAt: plan.resetAt, calendar: calendar)
                let level = min(10, max(0, Marks.level(rule.id, period: period)))
                let left = plan.limitMinutes * (10 - level) / 10
                var shown = row(plan.kind == .timeout ? .breakIn(left) : .minutesLeft(left), used: level)
                if plan.kind == .timeout {
                    shown.stretch = (plan.limitMinutes, plan.breakMinutes)
                } else {
                    shown.resets = Period.end(after: now, resetAt: plan.resetAt, calendar: calendar)
                }
                counting.append((left, shown))
            case .waiting(let at?):
                if next.map({ at < $0.at }) ?? true { next = (at, row(.startsAt(at))) }
            case .waiting(nil), .off, .resting, .stopped, .away:
                break
            }
        }
        return blocking.sorted { $0.end < $1.end }.map(\.row)
            + counting.sorted { $0.left < $1.left }.map(\.row)
            + (next.map { [$0.row] } ?? [])
    }

    /// When the rows change by the clock alone, after `now` and within `horizon`: ends, starts, resets, and the
    /// moment an end comes within the hour (the widget switches from the time to a countdown). The widget's timeline.
    static func changes(_ state: ArcState, after now: Date, horizon: TimeInterval = 24 * 3600,
                        calendar: Calendar = .current) -> [Date] {
        var out = Set<Date>()
        for row in rows(state, now: now, calendar: calendar) {
            switch row.left {
            case .until(let end):
                out.insert(end)
                out.insert(end.addingTimeInterval(-countdownWindow))
            case .startsAt(let at):
                out.insert(at)
            case .untilYouLeave, .minutesLeft, .breakIn:
                break
            }
        }
        for rule in state.rules where rule.plan.isOn && (rule.plan.kind == .limit || rule.plan.kind == .timeout) {
            out.insert(Period.end(after: now, resetAt: rule.plan.resetAt, calendar: calendar))
        }
        return out.filter { $0 > now && $0.timeIntervalSince(now) <= horizon }.sorted()
    }

    /// The latest `start` at or before `now`: when a running schedule's window began (yesterday for one that crossed
    /// midnight).
    static func windowStart(_ start: TimeOfDay, before now: Date, calendar: Calendar) -> Date? {
        guard let today = calendar.date(bySettingHour: start.hour, minute: start.minute, second: 0, of: now) else { return nil }
        return today <= now ? today : calendar.date(byAdding: .day, value: -1, to: today)
    }

    /// Ends this close are shown as a live countdown, later ones as a time of day.
    static let countdownWindow: TimeInterval = 60 * 60

    static func rowKind(_ kind: RuleKind) -> WidgetRow.Kind {
        switch kind {
        case .schedule: .schedule
        case .limit: .limit
        case .timeout: .timeout
        case .place: .place
        }
    }

    /// Asks WidgetKit to redraw the widget. Best effort: iOS may delay or skip it, so the widget's own timeline
    /// covers every change the clock can predict.
    static func reload() {
        #if canImport(WidgetKit) && !HARNESS
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
        #endif
    }
}
