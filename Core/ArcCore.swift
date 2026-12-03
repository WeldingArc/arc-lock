// The rules of Arc Lock, free of Apple's Screen Time frameworks so they can be unit-tested on a Mac:
// when a block runs, when a daily limit counts, and what may be changed when.
// The app and every extension compile this file; Tests/CoreTests.swift exercises it.
import Foundation

// MARK: - Plan

public struct TimeOfDay: Codable, Hashable, Comparable, Sendable {
    public var hour: Int
    public var minute: Int
    public init(_ hour: Int, _ minute: Int) { self.hour = hour; self.minute = minute }
    public var minutes: Int { hour * 60 + minute }
    public var components: DateComponents { DateComponents(hour: hour, minute: minute) }
    public static func < (a: TimeOfDay, b: TimeOfDay) -> Bool { a.minutes < b.minutes }
    public static let midnight = TimeOfDay(0, 0)
    /// The minute before this one, wrapping past midnight (a block's "day" ends a minute before its next reset).
    public var minuteBefore: TimeOfDay { let m = (minutes + 24 * 60 - 1) % (24 * 60); return TimeOfDay(m / 60, m % 60) }
}

public enum RuleKind: String, Codable, CaseIterable, Sendable {
    case schedule, limit
    /// After `limitMinutes` of use the apps take a break of `breakMinutes`, then unlock; repeats all day.
    case timeout
    /// Starts when you arrive at a place; ends when you leave, or after `placeMinutes` (the block's choice).
    case place
    /// Kinds that count use (a monitor with a usage threshold) rather than following the clock or a place.
    public var countsUse: Bool { self == .limit || self == .timeout }
}

/// Places: the circle on the map a place block watches.
public struct PlaceSpot: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    /// Meters (Limits.placeRadius). iOS notices arriving and leaving reliably from about 100 m.
    public var radius: Double
    /// What the user calls it ("Library"), or its address.
    public var name: String
    public init(latitude: Double, longitude: Double, radius: Double = Limits.defaultPlaceRadius, name: String = "") {
        self.latitude = latitude; self.longitude = longitude; self.radius = radius; self.name = name
    }
}

/// Everything about a block except the chosen apps (Apple's opaque tokens live next to it, in the app).
public struct RulePlan: Codable, Hashable, Sendable {
    public var name: String
    public var kind: RuleKind
    public var isOn: Bool
    public var start: TimeOfDay
    public var end: TimeOfDay
    /// Calendar weekdays, 1 = Sunday … 7 = Saturday. A window that runs past midnight belongs to the day it starts.
    public var days: Set<Int>
    public var limitMinutes: Int
    /// Websites typed by address (schedules only — Screen Time can't measure time spent on them).
    public var domains: [String]
    /// Time-outs: how long each break lasts.
    public var breakMinutes: Int
    /// Strict lock: while it runs this block can't be stopped or loosened (if Strict lock is on in Settings).
    public var strict: Bool
    /// Daily limits and time-outs: when the count starts over (12:00 AM unless the user picks another time).
    public var resetAt: TimeOfDay
    /// Places: where it starts — arriving at any of them (empty until one is picked).
    public var places: [PlaceSpot]
    /// Places: true = it ends when you leave; false = it ends `placeMinutes` after you arrive, even if you leave sooner.
    public var untilLeave: Bool
    /// Places: how long it lasts when it doesn't end on leaving.
    public var placeMinutes: Int

    public init(name: String = "", kind: RuleKind = .schedule, isOn: Bool = true,
                start: TimeOfDay = TimeOfDay(9, 0), end: TimeOfDay = TimeOfDay(17, 0),
                days: Set<Int> = Set(1...7), limitMinutes: Int = 30, domains: [String] = [],
                breakMinutes: Int = 10, strict: Bool = true, resetAt: TimeOfDay = .midnight,
                places: [PlaceSpot] = [], untilLeave: Bool = true, placeMinutes: Int = 60) {
        self.name = name; self.kind = kind; self.isOn = isOn; self.start = start; self.end = end
        self.days = days; self.limitMinutes = limitMinutes; self.domains = domains
        self.breakMinutes = breakMinutes; self.strict = strict; self.resetAt = resetAt
        self.places = places; self.untilLeave = untilLeave; self.placeMinutes = placeMinutes
    }

    enum CodingKeys: String, CodingKey {
        case name, kind, isOn, start, end, days, limitMinutes, domains, breakMinutes, strict, resetAt
        case places, untilLeave, placeMinutes
    }
    /// Read only: an early test build kept a single place.
    enum OlderKeys: String, CodingKey { case place }

    /// Fields added in later versions fall back to their defaults, so saved blocks always load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decode(RuleKind.self, forKey: .kind)
        isOn = try c.decode(Bool.self, forKey: .isOn)
        start = try c.decode(TimeOfDay.self, forKey: .start)
        end = try c.decode(TimeOfDay.self, forKey: .end)
        days = try c.decode(Set<Int>.self, forKey: .days)
        limitMinutes = try c.decode(Int.self, forKey: .limitMinutes)
        domains = (try? c.decode([String].self, forKey: .domains)) ?? []
        breakMinutes = (try? c.decode(Int.self, forKey: .breakMinutes)) ?? 10
        strict = (try? c.decode(Bool.self, forKey: .strict)) ?? true
        resetAt = (try? c.decode(TimeOfDay.self, forKey: .resetAt)) ?? .midnight
        if let all = try? c.decode([PlaceSpot].self, forKey: .places) {
            places = all
        } else {
            let older = try? decoder.container(keyedBy: OlderKeys.self)
            places = (try? older?.decode(PlaceSpot.self, forKey: .place)).flatMap { $0 }.map { [$0] } ?? []
        }
        untilLeave = (try? c.decode(Bool.self, forKey: .untilLeave)) ?? true
        placeMinutes = (try? c.decode(Int.self, forKey: .placeMinutes)) ?? 60
    }
}

public enum Limits {
    /// DeviceActivity refuses schedules shorter than 15 minutes.
    public static let minimumWindowMinutes = 15
    public static let limitMinutes = 5...480
    /// Time-outs: use allowed before a break, and the break itself.
    public static let timeoutUseMinutes = 5...240
    public static let breakMinutes = 1...120
    public static let sessionMinutes = 15...(12 * 60)
    /// Places: the circle's radius in meters (iOS can't tell smaller circles apart reliably) and how long a block set
    /// to end after a set time lasts (its end is a one-off monitor, so at least 15 minutes).
    public static let placeRadius = 100.0...1000.0
    public static let defaultPlaceRadius = 150.0
    public static let placeMinutes = 15...(12 * 60)
    /// Lock-in: 1 to 14 days (Josh, 1.1.1: a month was too much). A longer one saved by an older version still runs out.
    public static let lockInDays = 1...14
    /// A place block set to end when you leave ends after this long at the latest (location off, a missed exit).
    public static let placeSafetyMinutes = 12 * 60
    /// iOS watches at most 20 places (regions) for an app, across all its place blocks.
    public static let maxPlaces = 20
    /// A schedule must leave time between windows, or it could never be changed again. 22 h leaves a 2-hour gap,
    /// which is still at least an hour on the day the clocks spring forward.
    public static let maxWindowMinutes = 22 * 60
    /// All schedules together must leave a free stretch this long at least once in every day.
    public static let minimumFreeMinutes = 60
    /// iOS shields nothing when a set holds more than 50 tokens (one report says 49); stay safely under.
    public static let maxApps = 49
    public static let maxDomains = 49
    /// DeviceActivity monitors at most 20 activities per app (and its extensions): rules + Block now + housekeeping.
    public static let maxActivities = 20
    public static let reservedActivities = 2
    /// A limit's thresholds can't be real sooner than this after counting starts (iOS sometimes fires right after
    /// a monitor is registered — a known bug — and use can't outrun the clock).
    public static let minimumEventDelay: TimeInterval = 60
}

// MARK: - Time math

public enum ScheduleMath {
    /// Minutes from start to end; an end at or before the start means the window runs past midnight.
    public static func length(_ start: TimeOfDay, _ end: TimeOfDay) -> Int {
        let d = end.minutes - start.minutes
        return d > 0 ? d : d + 24 * 60
    }

    public static func isOvernight(_ plan: RulePlan) -> Bool { plan.end.minutes <= plan.start.minutes }

    /// The window that starts on the day of `day` (any time that day), if that weekday is selected.
    /// Ends are wall-clock times, like DeviceActivity's own schedules (right across daylight-saving changes).
    public static func window(startingOn day: Date, plan: RulePlan, calendar: Calendar) -> DateInterval? {
        let dayStart = calendar.startOfDay(for: day)
        guard plan.days.contains(calendar.component(.weekday, from: dayStart)),
              let s = moment(plan.start, on: dayStart, calendar: calendar)
        else { return nil }
        let endDay = isOvernight(plan) ? calendar.date(byAdding: .day, value: 1, to: dayStart)! : dayStart
        guard let e = moment(plan.end, on: calendar.startOfDay(for: endDay), calendar: calendar), e > s else { return nil }
        return DateInterval(start: s, end: e)
    }

    /// A wall-clock time on a given day. A time the clocks skip that day (e.g. 02:00 when they spring forward)
    /// becomes the same amount of real time after midnight, so it never lands on another day.
    static func moment(_ t: TimeOfDay, on dayStart: Date, calendar: Calendar) -> Date? {
        if let d = calendar.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: dayStart),
           calendar.isDate(d, inSameDayAs: dayStart) { return d }
        return calendar.date(byAdding: .minute, value: t.minutes, to: dayStart)
    }

    /// The schedule window that contains `date`, if any.
    public static func window(containing date: Date, plan: RulePlan, calendar: Calendar) -> DateInterval? {
        for offset in [0, -1] {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)),
                  let w = window(startingOn: day, plan: plan, calendar: calendar) else { continue }
            if w.start <= date && date < w.end { return w }
        }
        return nil
    }

    /// The next window that starts after `date` (within the coming 8 days).
    public static func nextWindow(after date: Date, plan: RulePlan, calendar: Calendar) -> DateInterval? {
        guard !plan.days.isEmpty else { return nil }
        for offset in 0...8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)),
                  let w = window(startingOn: day, plan: plan, calendar: calendar) else { continue }
            if w.start > date { return w }
        }
        return nil
    }

    public static func startOfNextDay(after date: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))!
    }
}

/// A daily limit's or time-out's own day: from its reset time to the next reset (12:00 AM to 12:00 AM by default).
public enum Period {
    /// The reset that started the period containing `date`.
    public static func start(containing date: Date, resetAt: TimeOfDay, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: date)
        if let r = ScheduleMath.moment(resetAt, on: today, calendar: calendar), r <= date { return r }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        return ScheduleMath.moment(resetAt, on: yesterday, calendar: calendar) ?? yesterday
    }
    /// The next reset after `date`.
    public static func end(after date: Date, resetAt: TimeOfDay, calendar: Calendar) -> Date {
        let start = start(containing: date, resetAt: resetAt, calendar: calendar)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: start))!
        let end = ScheduleMath.moment(resetAt, on: nextDay, calendar: calendar) ?? nextDay
        return end > date ? end : calendar.date(byAdding: .day, value: 1, to: end)!
    }
    /// The weekday a period counts as: the day most of it falls on (its middle). A 4 AM reset makes 2 AM Tuesday
    /// part of Monday; a 10 PM reset makes Friday 11 PM part of Saturday.
    public static func weekday(containing date: Date, resetAt: TimeOfDay, calendar: Calendar) -> Int {
        let middle = start(containing: date, resetAt: resetAt, calendar: calendar).addingTimeInterval(12 * 3600)
        return calendar.component(.weekday, from: middle)
    }
}

// MARK: - Status

public enum RuleStatus: Equatable, Sendable {
    case off
    /// A schedule between windows (`next` = when it starts again).
    case waiting(next: Date?)
    case running(until: Date)
    /// A daily limit counting today's use.
    case counting
    /// A daily limit on a day that isn't selected.
    case resting
    case reached(until: Date)
    /// A time-out on its break.
    case onBreak(until: Date)
    /// A block that is not strict, stopped by hand until `until` (when it would have ended anyway).
    case stopped(until: Date)
    /// A place block running until you leave — or, at the latest, `latest` (12 hours after arriving: a safety end
    /// in case leaving is never seen). One set to end after a time is `.running`.
    case atPlace(latest: Date)
    /// A place block that isn't running: you're not there, it's a day it doesn't start, or this visit's block is over.
    case away

    public var isBlocking: Bool {
        switch self { case .running, .reached, .onBreak, .atPlace: return true; default: return false }
    }
    public var blockingUntil: Date? {
        switch self { case .running(let u), .reached(let u), .onBreak(let u): return u; default: return nil }
    }
}

public enum Status {
    /// `reachedAt` is when the monitor extension last saw this limit's threshold, `breakUntil` when a time-out's
    /// current break ends, `stoppedUntil` until when a non-strict block was stopped by hand.
    public static func of(_ plan: RulePlan, now: Date, reachedAt: Date?, breakUntil: Date? = nil,
                          stoppedUntil: Date? = nil, visit: PlaceVisit? = nil, calendar: Calendar) -> RuleStatus {
        if plan.kind == .place { return plan.isOn ? PlaceRules.status(visit, now: now) : .off }
        let s = raw(plan, now: now, reachedAt: reachedAt, breakUntil: breakUntil, calendar: calendar)
        if let until = s.blockingUntil, let stop = stoppedUntil, stop > now, stop >= until.addingTimeInterval(-1) {
            return .stopped(until: until)
        }
        return s
    }

    static func raw(_ plan: RulePlan, now: Date, reachedAt: Date?, breakUntil: Date?, calendar: Calendar) -> RuleStatus {
        guard plan.isOn else { return .off }
        switch plan.kind {
        case .timeout:
            guard plan.days.contains(Period.weekday(containing: now, resetAt: plan.resetAt, calendar: calendar)) else { return .resting }
            if let b = breakUntil, b > now { return .onBreak(until: b) }
            return .counting
        case .schedule:
            if let w = ScheduleMath.window(containing: now, plan: plan, calendar: calendar) { return .running(until: w.end) }
            return .waiting(next: ScheduleMath.nextWindow(after: now, plan: plan, calendar: calendar)?.start)
        case .limit:
            guard plan.days.contains(Period.weekday(containing: now, resetAt: plan.resetAt, calendar: calendar)) else { return .resting }
            if let r = reachedAt, r >= Period.start(containing: now, resetAt: plan.resetAt, calendar: calendar), r <= now {
                return .reached(until: Period.end(after: now, resetAt: plan.resetAt, calendar: calendar))
            }
            return .counting
        case .place:
            return .away       // handled in `of`
        }
    }
}

// MARK: - Places

/// A place block's current visit, kept by the app as iOS reports arriving and leaving.
public struct PlaceVisit: Codable, Equatable, Sendable {
    /// At one of the block's places, as last reported.
    public var inside: Bool
    /// When this visit's block started (nil: it didn't, e.g. on a day the block doesn't start).
    public var started: Date?
    /// When it ends or ended: the set time after arriving, or the moment you left. nil while it runs until you leave.
    public var ends: Date?
    /// Which of the block's places (by position) iOS last reported you inside.
    public var spots: Set<Int>
    /// Stopped by hand (a block without Strict lock), not ended by its time or by leaving: a lock-in starts it again
    /// while you're still there (Lock in's promise: blocks you stopped start again).
    public var stoppedByHand: Bool
    public init(inside: Bool, started: Date? = nil, ends: Date? = nil, spots: Set<Int> = [], stoppedByHand: Bool = false) {
        self.inside = inside; self.started = started; self.ends = ends; self.spots = spots; self.stoppedByHand = stoppedByHand
    }
    enum CodingKeys: String, CodingKey { case inside, started, ends, spots, stoppedByHand }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inside = (try? c.decode(Bool.self, forKey: .inside)) ?? false
        started = try? c.decode(Date.self, forKey: .started)
        ends = try? c.decode(Date.self, forKey: .ends)
        spots = (try? c.decode(Set<Int>.self, forKey: .spots)) ?? []
        stoppedByHand = (try? c.decode(Bool.self, forKey: .stoppedByHand)) ?? false
    }
}

public enum PlaceRules {
    /// The visit after iOS reports being inside (`inside`) or outside the place at `now`. Arriving on a selected day
    /// starts the block — unless one from an earlier arrival is still running; it ends after its set time, or when you
    /// leave. One block per visit: once it's over you have to leave and come back for the next.
    public static func update(_ visit: PlaceVisit?, plan: RulePlan, inside: Bool, now: Date, calendar: Calendar) -> PlaceVisit {
        var v = visit ?? PlaceVisit(inside: false)
        let wasInside = v.inside
        v.inside = inside
        if inside && !wasInside {
            if !isRunning(v, now: now) {
                if plan.days.contains(calendar.component(.weekday, from: now)) {
                    v.started = now
                    v.ends = plan.untilLeave ? nil : now.addingTimeInterval(TimeInterval(plan.placeMinutes * 60))
                    v.stoppedByHand = false
                } else {
                    v.started = nil
                    v.ends = nil
                }
            }
        } else if !inside && wasInside, plan.untilLeave, v.started != nil, v.ends == nil {
            v.ends = now
        }
        return v
    }

    /// The visit after iOS reports being inside (or outside) one of the block's places (`spot` = its position).
    /// You're "there" while inside any of them: arriving at the first starts the block, leaving the last ends it.
    /// `entered` = iOS reported crossing into the place (not just a "you're inside" answer): if this place was still
    /// marked as inside, its exit was missed (location off, a restart) — that visit is over, and this is a new arrival.
    public static func update(_ visit: PlaceVisit?, plan: RulePlan, spot: Int, inside: Bool, entered: Bool = false,
                              now: Date, calendar: Calendar) -> PlaceVisit {
        var visit = visit
        var spots = visit?.spots ?? []
        // a visit saved before places were told apart: being inside counted for the whole block
        if spots.isEmpty, visit?.inside == true { spots = [spot] }
        if entered, inside, spots.contains(spot) {
            spots.remove(spot)
            if spots.isEmpty, let v = visit {
                var left = update(v, plan: plan, inside: false, now: now, calendar: calendar)
                left.spots = []
                visit = left
            }
        }
        if inside { spots.insert(spot) } else { spots.remove(spot) }
        var v = update(visit, plan: plan, inside: !spots.isEmpty, now: now, calendar: calendar)
        v.spots = spots
        return v
    }

    /// Stopped by hand (a block without Strict lock): over for this visit.
    public static func stop(_ visit: PlaceVisit?, now: Date) -> PlaceVisit? {
        guard var v = visit, isRunning(v, now: now) else { return visit }
        v.ends = now
        v.stoppedByHand = true
        return v
    }

    /// A lock-in starting while you're still at a block's place that you stopped by hand: the block runs again until
    /// it would have ended (its set time, or the safety end), not a new full stretch. Nil when there's nothing to run.
    public static func restartStopped(_ visit: PlaceVisit?, plan: RulePlan, now: Date, calendar: Calendar) -> PlaceVisit? {
        guard var v = visit, v.stoppedByHand, v.inside, plan.isOn, !isRunning(v, now: now), let started = v.started else { return nil }
        let end = plan.untilLeave ? safetyEnd(started) : started.addingTimeInterval(TimeInterval(plan.placeMinutes * 60))
        guard end > now else { return nil }          // it would have ended by now anyway
        v.ends = plan.untilLeave ? nil : end
        v.stoppedByHand = false
        return v
    }

    /// The only change that would start a new visit is days added: a running visit then keeps going (adding a day
    /// must not end the block that runs; found by the Opus recheck, 2026-12-01).
    public static func onlyDaysAdded(from old: RulePlan, to new: RulePlan) -> Bool {
        guard new.days.isSuperset(of: old.days), new.days != old.days else { return false }
        var same = new
        same.days = old.days
        return !restartsVisit(from: old, to: same)
    }

    public static func isRunning(_ v: PlaceVisit?, now: Date) -> Bool {
        guard let v, let started = v.started else { return false }
        return (v.ends ?? safetyEnd(started)) > now
    }

    /// When a block that ends when you leave ends at the latest.
    public static func safetyEnd(_ started: Date) -> Date {
        started.addingTimeInterval(TimeInterval(Limits.placeSafetyMinutes * 60))
    }

    /// When the visit's block ends at the latest (its set time, or the safety end); nil when it isn't running.
    public static func latestEnd(_ v: PlaceVisit?, now: Date) -> Date? {
        guard let v, let started = v.started, isRunning(v, now: now) else { return nil }
        return v.ends ?? safetyEnd(started)
    }

    static func status(_ v: PlaceVisit?, now: Date) -> RuleStatus {
        guard let v, let started = v.started, isRunning(v, now: now) else { return .away }
        return v.ends.map { .running(until: $0) } ?? .atPlace(latest: safetyEnd(started))
    }

    /// Whether a change to the plan starts a new visit (the place, how it ends, its days, switched on or off).
    public static func restartsVisit(from old: RulePlan, to new: RulePlan) -> Bool {
        old.kind != new.kind || old.places != new.places || old.untilLeave != new.untilLeave
            || old.placeMinutes != new.placeMinutes || old.days != new.days || old.isOn != new.isOn
    }
}

// MARK: - What may change when

public enum LockReason: String, Codable, Sendable { case running, reached, session, lockIn, onBreak, atPlace }

public enum EditAccess: Equatable, Sendable {
    /// Any change applies now.
    case free
    /// A daily limit or time-out that is counting: stricter changes apply now, looser ones from `loosenFrom` (its next
    /// reset).
    case stricterOnly(loosenFrom: Date)
    /// Read-only until `until`, except that apps and websites can be added (`Change.onlyAdds`).
    case locked(until: Date, reason: LockReason)
    /// During a lock-in, a block that no strict hold covers: stricter changes apply now (`Change.direction` not
    /// `.looser`); anything looser, deleting and stopping are refused until `until`, the lock-in's end.
    case lockedIn(until: Date)
}

public enum Policy {
    /// `strict` = the block is strict right now: its own Strict lock with the global one on, or still held after the
    /// global one went off (see StrictHold). A strict block that is running, used up, on a break or at its place is
    /// locked (only apps and websites can be added) until that ends. A lock-in holds every other block, strict or not:
    /// it can only get stricter until the lock-in ends (Josh, 2026-12-01: "stricter rules can be added"). Otherwise a
    /// block that isn't strict can always be changed, stopped or deleted.
    /// `nextReset` = when a counting limit or time-out starts over (default: the next midnight).
    public static func access(status: RuleStatus, lockInUntil: Date?, strict: Bool = true, now: Date,
                              calendar: Calendar, nextReset: Date? = nil) -> EditAccess {
        let lockIn = lockInActive(lockInUntil, now: now)
        if !strict && !lockIn { return .free }
        if strict {
            var lock: (Date, LockReason)?
            switch status {
            case .running(let u): lock = (u, .running)
            case .reached(let u): lock = (u, .reached)
            case .onBreak(let u): lock = (u, .onBreak)
            case .atPlace(let latest): lock = (latest, .atPlace)      // until you leave (the message says so)
            default: break
            }
            if let (until, reason) = lock { return .locked(until: until, reason: reason) }
        }
        if lockIn, let until = lockInUntil { return .lockedIn(until: until) }
        if case .counting = status {
            return .stricterOnly(loosenFrom: nextReset ?? ScheduleMath.startOfNextDay(after: now, calendar: calendar))
        }
        return .free
    }

    public static func lockInActive(_ until: Date?, now: Date) -> Bool { (until ?? .distantPast) > now }
}

/// Turning Strict lock off applies at once, block by block: a strict block keeps its lock only until its own reset,
/// or until its run ends — never until some shared midnight.
public enum StrictHold {
    /// Until when a block set to Strict lock stays strict if Strict lock is turned off at `now`: a running schedule
    /// until its window ends; a daily limit or time-out that counts this period until its next reset (a break that
    /// runs past the reset, until the break ends). Nil when nothing holds it: switched off, between windows, a day it
    /// doesn't count, or stopped by hand — the same blocks that can be changed freely while Strict lock is on.
    public static func until(_ plan: RulePlan, status: RuleStatus, now: Date, calendar: Calendar) -> Date? {
        guard plan.isOn, plan.strict else { return nil }
        switch (plan.kind, status) {
        case (.schedule, .running(let end)), (.place, .running(let end)):
            return end > now ? end : nil
        case (.place, .atPlace(let latest)):
            return latest > now ? latest : nil      // until you leave: cleared when this visit's block ends
        case (.limit, .counting), (.limit, .reached), (.timeout, .counting):
            return Period.end(after: now, resetAt: plan.resetAt, calendar: calendar)
        case (.timeout, .onBreak(let end)):
            return max(end, Period.end(after: now, resetAt: plan.resetAt, calendar: calendar))
        default:
            return nil
        }
    }
}

public enum ChangeDirection: Equatable, Sendable { case same, stricter, looser }

public enum Change {
    /// Compares two plans; `selectionLost`/`selectionGained` describe the app/website tokens (compared by the app).
    public static func direction(from old: RulePlan, to new: RulePlan,
                                 selectionLost: Bool = false, selectionGained: Bool = false) -> ChangeDirection {
        if old.kind != new.kind { return .looser }           // a different kind of block replaces this one
        var looser = selectionLost, stricter = selectionGained
        if old.isOn && !new.isOn { looser = true }
        if !old.isOn && new.isOn { stricter = true }
        if old.strict && !new.strict { looser = true }
        if !old.strict && new.strict { stricter = true }
        if !new.days.isSuperset(of: old.days) { looser = true }
        if !old.days.isSuperset(of: new.days) { stricter = true }
        let oldDomains = Set(old.domains), newDomains = Set(new.domains)
        if !newDomains.isSuperset(of: oldDomains) { looser = true }
        if !oldDomains.isSuperset(of: newDomains) { stricter = true }
        // a different reset time can start a fresh count sooner: treat it as looser (it waits for the next reset)
        if new.kind.countsUse && new.resetAt != old.resetAt { looser = true }
        switch new.kind {
        case .limit:
            if new.limitMinutes > old.limitMinutes { looser = true }
            if new.limitMinutes < old.limitMinutes { stricter = true }
        case .timeout:
            // more use before a break, or a shorter break, is looser
            if new.limitMinutes > old.limitMinutes || new.breakMinutes < old.breakMinutes { looser = true }
            if new.limitMinutes < old.limitMinutes || new.breakMinutes > old.breakMinutes { stricter = true }
        case .schedule:
            if new.start != old.start || new.end != old.end || new.days != old.days {
                // stricter only when every minute of the week the old version blocked is still blocked. An overnight
                // window belongs to the day it starts, so moving a morning window's start to the evening before
                // (06:00–09:00 → 23:00–09:00) frees that morning, though the clock times seem to cover it
                // (found by the Opus check, 2026-12-01)
                let was = weekMinutes(old), now = weekMinutes(new)
                if !now.isSuperset(of: was) { looser = true } else if now != was { stricter = true }
            }
        case .place:
            // another place, circle or ending can free time somewhere: never counted as stricter
            if new.places != old.places || new.untilLeave != old.untilLeave || new.placeMinutes != old.placeMinutes { looser = true }
        }
        if looser { return .looser }
        return stricter ? .stricter : .same
    }

    /// Whether `new` only adds to `old`: more apps or websites, nothing else changed (`selectionLost`/`selectionGained`
    /// as for `direction`). Adding only makes a block stricter, so it's allowed at any time — while a block with Strict
    /// lock runs, while a limit is used up, during a break or a lock-in.
    public static func onlyAdds(from old: RulePlan, to new: RulePlan, selectionLost: Bool, selectionGained: Bool) -> Bool {
        guard !selectionLost, Set(new.domains).isSuperset(of: old.domains) else { return false }
        var rest = new
        rest.domains = old.domains
        guard rest == old else { return false }
        return selectionGained || Set(new.domains) != Set(old.domains)
    }

    /// Two versions of a daily limit or time-out together, the stricter of each: less use, a longer break, the days,
    /// websites and Strict lock of both. Nil for other kinds, different kinds or different reset times. For a change an
    /// older version left waiting that is stricter than the running block (1.1.1 and earlier queued a stricter time-out
    /// change for its reset): a stricter edit during a lock-in takes it along instead of dropping it (AppModel.save).
    public static func strictest(_ a: RulePlan, _ b: RulePlan) -> RulePlan? {
        guard a.kind == b.kind, a.kind.countsUse, a.resetAt == b.resetAt else { return nil }
        var p = b
        p.limitMinutes = min(a.limitMinutes, b.limitMinutes)
        if p.kind == .timeout { p.breakMinutes = max(a.breakMinutes, b.breakMinutes) }
        p.days = a.days.union(b.days)
        p.domains = b.domains + a.domains.filter { !b.domains.contains($0) }
        p.strict = a.strict || b.strict
        p.isOn = a.isOn || b.isOn
        return p
    }

    /// Every minute of the week a schedule blocks (0 = Sunday 00:00, weekday 1 = Sunday), each window counted from
    /// the day it starts, an overnight one running on into the next day.
    public static func weekMinutes(_ p: RulePlan) -> Set<Int> {
        let n = ScheduleMath.length(p.start, p.end)
        var out = Set<Int>()
        for d in p.days where (1...7).contains(d) {
            let base = (d - 1) * 24 * 60 + p.start.minutes
            for k in 0..<n { out.insert((base + k) % (7 * 24 * 60)) }
        }
        return out
    }

    /// Whether `a`'s daily window contains all of `b`'s (minute-of-day ranges, overnight aware).
    static func covers(_ a: RulePlan, _ b: RulePlan) -> Bool {
        func minutes(_ p: RulePlan) -> Set<Int> {
            let n = ScheduleMath.length(p.start, p.end)
            return Set((0..<n).map { (p.start.minutes + $0) % (24 * 60) })
        }
        return minutes(a).isSuperset(of: minutes(b))
    }
}

// MARK: - Checks shown in the editor

public enum PlanProblem: Equatable, Sendable {
    case noName, nothingChosen, noDays, windowTooShort, windowTooLong, limitOutOfRange, tooManyApps, tooManyDomains, badDomain(String)
    case noPlace, tooManyPlaces
}

public enum Validate {
    public static func problems(_ plan: RulePlan, appCount: Int, hasSelection: Bool, webTokenCount: Int = 0) -> [PlanProblem] {
        var out: [PlanProblem] = []
        // a name is optional: without one, the app shows the block by its first app (see BlockName)
        if !hasSelection && (plan.kind.countsUse || plan.domains.isEmpty) { out.append(.nothingChosen) }
        if plan.days.isEmpty { out.append(.noDays) }
        switch plan.kind {
        case .schedule:
            let length = ScheduleMath.length(plan.start, plan.end)
            if length < Limits.minimumWindowMinutes { out.append(.windowTooShort) }
            if length > Limits.maxWindowMinutes { out.append(.windowTooLong) }
        case .limit:
            if !Limits.limitMinutes.contains(plan.limitMinutes) { out.append(.limitOutOfRange) }
        case .timeout:
            if !Limits.timeoutUseMinutes.contains(plan.limitMinutes) || !Limits.breakMinutes.contains(plan.breakMinutes) {
                out.append(.limitOutOfRange)
            }
        case .place:
            if plan.places.isEmpty { out.append(.noPlace) }
            if plan.places.contains(where: { !Limits.placeRadius.contains($0.radius) }) { out.append(.limitOutOfRange) }
            if plan.places.count > Limits.maxPlaces { out.append(.tooManyPlaces) }
            if !plan.untilLeave && !Limits.placeMinutes.contains(plan.placeMinutes) { out.append(.limitOutOfRange) }
        }
        // iOS silently shields nothing when a set holds more than 50 tokens
        if appCount > Limits.maxApps { out.append(.tooManyApps) }
        if webTokenCount > Limits.maxDomains { out.append(.tooManyDomains) }
        if plan.domains.count > Limits.maxDomains { out.append(.tooManyDomains) }
        for d in plan.domains where Domains.normalize(d) != d { out.append(.badDomain(d)) }
        return out
    }
}

// MARK: - Websites typed by address

public enum Domains {
    /// "https://www.YouTube.com/watch?v=1" → "youtube.com". Returns nil when it doesn't look like a web address.
    public static func normalize(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        if let i = s.firstIndex(where: { "/?#".contains($0) }) { s = String(s[..<i]) }
        if let at = s.lastIndex(of: "@") { s = String(s[s.index(after: at)...]) }
        if let colon = s.firstIndex(of: ":") { s = String(s[..<colon]) }
        while s.hasSuffix(".") { s.removeLast() }
        if s.hasPrefix("www.") { s.removeFirst(4) }
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-.")
        let labels = s.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, s.count <= 253,
              s.allSatisfy({ allowed.contains($0) || !$0.isASCII }),
              labels.allSatisfy({ !$0.isEmpty && $0.count <= 63 && !$0.hasPrefix("-") && !$0.hasSuffix("-") }),
              labels.last!.count >= 2, !labels.last!.allSatisfy(\.isNumber)
        else { return nil }
        return s
    }
}

// MARK: - Rules with Apple's tokens (generic so the Mac tests can use plain strings)

public struct PendingChange<Selection: Codable & Equatable>: Codable, Equatable {
    /// nil = the block is deleted when the change takes effect.
    public var plan: RulePlan?
    public var selection: Selection?
    public var effectiveAt: Date
    public init(plan: RulePlan?, selection: Selection?, effectiveAt: Date) {
        self.plan = plan; self.selection = selection; self.effectiveAt = effectiveAt
    }
}

public struct RuleRecord<Selection: Codable & Equatable>: Codable, Equatable, Identifiable {
    public var id: UUID
    public var plan: RulePlan
    public var selection: Selection
    public var pending: PendingChange<Selection>?
    public var createdAt: Date
    public init(id: UUID = UUID(), plan: RulePlan, selection: Selection, pending: PendingChange<Selection>? = nil,
                createdAt: Date = Date()) {
        self.id = id; self.plan = plan; self.selection = selection; self.pending = pending; self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey { case id, plan, selection, pending, createdAt }

    /// An unreadable queued change is dropped and the rule keeps running as it is (`DecodeReport` counts it, so
    /// the raw data can be kept); the rule itself must be readable.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        plan = try c.decode(RulePlan.self, forKey: .plan)
        selection = try c.decode(Selection.self, forKey: .selection)
        pending = (try? c.decodeIfPresent(PendingChange<Selection>.self, forKey: .pending)) ?? nil
        if pending == nil, c.contains(.pending), (try? c.decodeNil(forKey: .pending)) != true { DecodeReport.droppedPending += 1 }
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
    }
}

/// Counts what lenient decoding had to drop since the last reset (read by the app's state loader).
public enum DecodeReport {
    public static var droppedPending = 0
}

// MARK: - The saved state before the first unlock

/// Before the first unlock after a restart iOS keeps the App Group's data locked: every read comes back empty, so the
/// saved state loads as a fresh one — never set up, no blocks. Acting on that would lift every block and stop every
/// monitor, and writing it back could replace the real state. A real state is always set up (blocks exist only after
/// setup, and nothing un-sets it), so a state that isn't is never acted on (Shared: `ArcState.isSetUp`) and never
/// written back — except by the app while it sets one up, with the iPhone unlocked.
public enum SavedState {
    /// Read-modify-write on the freshest copy. Changes and saves a state that is set up, or any state when
    /// `settingUp` (only asked when the loaded state isn't set up); otherwise `change` isn't run, nothing is saved and
    /// the state comes back as loaded.
    @discardableResult
    public static func update<S>(load: () -> S, save: (S) -> Void, isSetUp: (S) -> Bool, settingUp: @autoclosure () -> Bool,
                                 _ change: (inout S) -> Void) -> S {
        var s = load()
        guard isSetUp(s) || settingUp() else { return s }
        change(&s)
        save(s)
        return s
    }
}

public enum Pending {
    /// A lock-in holds queued changes back. A daily limit's or time-out's change must still land on one of its own
    /// resets, or it would hand out a fresh count mid-period: while a lock-in is set (or has just ended), move such
    /// changes to the first reset at or after the lock-in's end. Returns whether anything moved.
    @discardableResult
    public static func holdForLockIn<S>(_ rules: inout [RuleRecord<S>], lockInUntil: Date?, calendar: Calendar) -> Bool {
        guard let lockIn = lockInUntil else { return false }
        var moved = false
        for i in rules.indices {
            guard var p = rules[i].pending, rules[i].plan.kind.countsUse else { continue }
            let target = Period.end(after: lockIn.addingTimeInterval(-1), resetAt: rules[i].plan.resetAt, calendar: calendar)
            if p.effectiveAt < target {
                p.effectiveAt = target
                rules[i].pending = p
                moved = true
            }
        }
        return moved
    }

    /// When a queued change really takes effect: its own time, or after a lock-in that holds it back (for a daily
    /// limit or time-out: its first reset after the lock-in ends).
    public static func effectiveDate(_ effectiveAt: Date, plan: RulePlan, lockInUntil: Date?, now: Date, calendar: Calendar) -> Date {
        guard let lockIn = lockInUntil, lockIn > now, lockIn > effectiveAt else { return effectiveAt }
        guard plan.kind.countsUse else { return lockIn }
        return Period.end(after: lockIn.addingTimeInterval(-1), resetAt: plan.resetAt, calendar: calendar)
    }

    /// Applies changes whose time has come. Returns the ids of rules that changed or were deleted.
    /// Nothing is applied while a lock-in runs (`frozenUntil` in the future): queued changes wait for it to end.
    @discardableResult
    public static func applyDue<S>(_ rules: inout [RuleRecord<S>], now: Date, frozenUntil: Date? = nil) -> Set<UUID> {
        if let f = frozenUntil, f > now { return [] }
        var changed = Set<UUID>()
        rules = rules.compactMap { rule in
            guard let p = rule.pending, p.effectiveAt <= now else { return rule }
            changed.insert(rule.id)
            guard let plan = p.plan else { return nil }
            var r = rule
            r.plan = plan
            if let s = p.selection { r.selection = s }
            r.pending = nil
            return r
        }
        return changed
    }
}

/// How many DeviceActivity monitors a set of rules needs (one per rule that is switched on).
public enum Capacity {
    /// DeviceActivity monitors the blocks need: one each, plus one more for a time-out's break.
    public static func activities(for plans: [RulePlan]) -> Int {
        plans.filter(\.isOn).reduce(0) { $0 + ($1.kind == .timeout ? 2 : 1) }
    }
    /// Rules that may exist at all (each keeps one store slot).
    public static var maxRules: Int { Limits.maxActivities - Limits.reservedActivities }
    /// Whether these blocks fit in iOS's 20 monitors (with Block now and the midnight housekeeping). `reserved` =
    /// saved blocks this version can't read (kept as they are, see Shared `ArcState.unreadRules`): each may come back
    /// and need a slot and two monitors.
    public static func fits(_ plans: [RulePlan], reserved: Int = 0, tracker: Bool = false) -> Bool {
        plans.count + reserved <= maxRules && activities(for: plans) + 2 * reserved + (tracker ? 1 : 0) <= maxRules
    }
    /// The most blocks there can be (a time-out counts as two): one fewer while the widgets' screen-time tracker,
    /// which keeps a monitor of its own, is on.
    public static func maxBlocks(tracker: Bool) -> Int { maxRules - (tracker ? 1 : 0) }
    /// The blocks' plans as the monitors count them: a change waiting for its reset counts instead of the running
    /// version if it needs more monitors.
    public static func plans<S>(_ rules: [RuleRecord<S>]) -> [RulePlan] {
        rules.map { r in
            guard let p = r.pending?.plan, activities(for: [p]) > activities(for: [r.plan]) else { return r.plan }
            return p
        }
    }
}

public enum Slots {
    /// Keeps existing rules' slots, frees deleted rules' slots, and gives new rules the lowest free slot.
    /// Rules beyond `count` get none (the app refuses to create that many).
    public static func assign(_ current: [String: Int], ruleIDs: [String], count: Int) -> [String: Int] {
        let ids = Set(ruleIDs)
        var out = current.filter { ids.contains($0.key) && (0..<count).contains($0.value) }
        var used = Set(out.values)
        for id in ruleIDs where out[id] == nil {
            guard let free = (0..<count).first(where: { !used.contains($0) }) else { break }
            out[id] = free
            used.insert(free)
        }
        return out
    }
}

public enum Coverage {
    /// Whether the switched-on schedules, together, leave at least `Limits.minimumFreeMinutes` free in every
    /// 24 hours. Otherwise blocks that include Arc Lock itself could keep it shut for good — no rule could ever
    /// be opened and changed again. Works on the week's wall-clock minutes; windows run past midnight.
    public static func leavesFreeTime(_ plans: [RulePlan]) -> Bool {
        let week = 7 * 24 * 60
        var covered = [Bool](repeating: false, count: week)
        for p in plans where p.isOn && p.kind == .schedule {
            let length = ScheduleMath.length(p.start, p.end)
            for day in p.days where (1...7).contains(day) {
                let first = (day - 1) * 24 * 60 + p.start.minutes
                for i in 0..<length { covered[(first + i) % week] = true }
            }
        }
        guard covered.contains(false) else { return false }
        guard covered.contains(true) else { return true }
        // runs around the week, starting at the first minute of a free run
        let start = (0..<week).first { !covered[$0] && covered[($0 + week - 1) % week] }!
        var runs: [(free: Bool, length: Int)] = []
        for i in 0..<week {
            let f = !covered[(start + i) % week]
            if let last = runs.last, last.free == f { runs[runs.count - 1].length += 1 } else { runs.append((f, 1)) }
        }
        // a free gap shorter than the minimum is no real chance to get in
        for i in runs.indices where runs[i].free && runs[i].length < Limits.minimumFreeMinutes { runs[i].free = false }
        var merged: [(free: Bool, length: Int)] = []
        for r in runs {
            if let last = merged.last, last.free == r.free { merged[merged.count - 1].length += r.length } else { merged.append(r) }
        }
        if merged.count > 1, merged[0].free == merged[merged.count - 1].free { merged[0].length += merged.removeLast().length }
        guard merged.contains(where: { $0.free }) else { return false }
        let longestBlocked = merged.filter { !$0.free }.map(\.length).max() ?? 0
        return longestBlocked <= 24 * 60 - Limits.minimumFreeMinutes
    }
}

public enum LimitMath {
    /// Usage events for a daily limit or a time-out's stretch of use: each tenth (1…9) and the limit itself (10), in
    /// minutes after the monitor starts counting. `credit` = minutes already proven used (a monitor registered again
    /// mid-way, see `carried`): tenths already passed are left out and the rest come that much sooner. Every event is
    /// at least 1 minute.
    public static func thresholds(limit: Int, credit: Int = 0) -> [(tenth: Int, minutes: Int)] {
        var out: [(tenth: Int, minutes: Int)] = []
        for k in 1...9 {
            let remaining = limit * k / 10 - credit
            guard remaining >= 1, !out.contains(where: { $0.minutes == remaining }) else { continue }
            out.append((k, remaining))
        }
        out.append((10, max(1, limit - credit)))
        return out
    }

    /// The least usage (minutes) a mark level proves on a limit of `limit` minutes.
    public static func usedAtLeast(level: Int, limit: Int) -> Int { min(level, 10) * limit / 10 }

    /// The mark level `minutes` of use reaches on a limit of `limit` minutes (10 = used up).
    public static func level(forUsed minutes: Int, limit: Int) -> Int { min(10, max(0, minutes) * 10 / max(1, limit)) }

    /// The use (minutes) a block keeps when it's changed mid-way — its period, or a time-out's stretch of use: what its
    /// marks prove (`level` tenths of `oldLimit`). Nothing when an app or website was taken out (its use may be in
    /// there) or the count starts over (a new reset time begins a new period).
    public static func carried(level: Int, oldLimit: Int, selectionLost: Bool, startsOver: Bool) -> Int {
        selectionLost || startsOver ? 0 : usedAtLeast(level: level, limit: oldLimit)
    }

    /// The mark a changed block keeps. With the same limit it keeps its level as it is: turned into minutes and back it
    /// would round down (25 min at 7 tenths → 17 min → 6 tenths), handing time out again with every app added. With
    /// another limit, the level its proven minutes reach on the new one.
    /// The mark a block keeps when an edit starts a count that began at registration again (a time-out's stretch,
    /// or a limit counting from registration): its use since the last proven mark isn't known, so it counts as the
    /// most it can be. That is below the next mark that hasn't come (marks on the same whole minute are merged), and
    /// no more than the minutes since the mark was proven (`minutesSinceProven`: the last mark, or the count's start).
    /// Turned into tenths of `newLimit` rounding up, the new count then never hands minutes back; saving again with
    /// no use in between costs nothing. (Found by the Opus checks, 2026-12-01: lowering the use time tap by tap, or
    /// adding apps, added time; a first fix charged a tenth on every save.)
    /// `everyTenth` false: the count reports nothing before its end (a time-out registered by 1.1.1 or earlier has one
    /// event, at the break), so the next mark that hasn't come is the end itself (found by the Opus refute check,
    /// 2026-12-03: an app added after the update credited a tenth and handed out the rest of that stretch again). Mid-day
    /// that usually starts the break at once; Josh chose that (2026-12-03, "Break starts now") over making such an edit
    /// wait until the reset or warning first.
    public static func carriedLevelUpward(level: Int, oldLimit: Int, newLimit: Int, minutesSinceProven: Int,
                                          everyTenth: Bool = true) -> Int {
        let lvl = min(max(level, 0), 10)
        if lvl >= 10 { return 10 }
        let old = max(1, oldLimit), new = max(1, newLimit)
        let proven = usedAtLeast(level: lvl, limit: old)
        var next = old
        if everyTenth { for k in (lvl + 1)...10 where k * old / 10 > proven { next = k * old / 10; break } }
        let upper = min(next, proven + max(0, minutesSinceProven))
        // never below what's proven: the same limit keeps its level (whole minutes would round it down), another
        // limit at least the level its proven minutes reach
        let base = old == new ? lvl : LimitMath.level(forUsed: proven, limit: new)
        return min(10, max(base, (upper * 10 + new - 1) / new))
    }

    public static func carriedLevel(level: Int, oldLimit: Int, newLimit: Int, selectionLost: Bool, startsOver: Bool) -> Int {
        if selectionLost || startsOver { return 0 }
        if oldLimit == newLimit { return min(max(level, 0), 10) }
        return self.level(forUsed: usedAtLeast(level: level, limit: oldLimit), limit: newLimit)
    }
}

public enum Plausibility {
    /// Whether a usage threshold of `minutes` can really have been reached at `now` when counting began at
    /// `countingSince`: time used can never exceed time passed. Rejects the early callbacks iOS sometimes sends.
    public static func thresholdIsReal(minutes: Int, countingSince: Date, now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(countingSince)
        return elapsed >= max(TimeInterval(minutes * 60) - 15, Limits.minimumEventDelay)
    }
}

/// When iOS's count toward a block's usage thresholds began.
public enum Counting {
    /// Whether a daily limit's monitor counts use from before it's registered — its whole period, so a limit saved or
    /// made stricter after its time is used up locks at once. Not while `freshUntil` is ahead (its reset time just
    /// changed: that new day can overlap the old one, whose use already counted), and not with a reset off the hour
    /// (iOS would count from the round hour before it: use that belongs to the previous day). Those count from
    /// registration, like a time-out.
    public static func includesPast(resetAt: TimeOfDay, freshUntil: Date?, now: Date) -> Bool {
        resetAt.minute == 0 && (freshUntil ?? .distantPast) <= now
    }

    /// `includesPast` = the monitor counts use from before it was registered (a daily limit: its whole period, so one
    /// saved or changed after its time is used up locks at once). iOS counts that from the start of the hour the
    /// period began in (Apple: from "the start of the nearest round hour" when a schedule starts off the hour).
    /// Otherwise (a time-out) the count began at the last (re-)registration, at the earliest at the period's start.
    public static func since(periodStart: Date, registeredAt: Date?, includesPast: Bool, calendar: Calendar) -> Date {
        if includesPast { return calendar.dateInterval(of: .hour, for: periodStart)?.start ?? periodStart }
        return max(periodStart, registeredAt ?? .distantPast)
    }

    /// A monitor registered mid-way counts on from use already proven (`LimitMath.thresholds` with a credit). Its
    /// thresholds are the rest of that period's limit: they hold only in the period the credit was given in
    /// (`creditDay` = that period's start), never after the block resets.
    public static func creditHolds(creditDay: Date?, resetAt: TimeOfDay, now: Date, calendar: Calendar) -> Bool {
        guard let day = creditDay else { return false }
        return abs(day.timeIntervalSince(Period.start(containing: now, resetAt: resetAt, calendar: calendar))) < 1
    }
}

// MARK: - Screen time for the widgets

/// The usage tracker's thresholds: the minutes of use in a day iOS reports to its monitor, every 5 minutes up to 16
/// hours (on an iPhone, 2026-12-01, iOS kept 256 events on one monitor, so 192 fit).
public enum UsageSteps {
    public static let step = 5
    public static let all: [Int] = Array(stride(from: step, through: 16 * 60, by: step))
    /// "u3.25": 25 minutes, in the tracker's 3rd registration. Each registration has names of its own, so a step iOS
    /// reports late for an earlier one is told apart (and ignored) rather than taken as early use of the new one.
    public static func eventName(_ minutes: Int, registration: Int) -> String { "u\(registration).\(minutes)" }
    public static func parse(_ name: String) -> (registration: Int, minutes: Int)? {
        guard name.hasPrefix("u"), let dot = name.firstIndex(of: "."),
              let r = Int(name[name.index(after: name.startIndex)..<dot]), let m = Int(name[name.index(after: dot)...])
        else { return nil }
        return (r, m)
    }
}

/// Screen time as the usage tracker saw it: each step iOS reported and when. iOS counts afresh from each registration
/// of the monitor and from each midnight, so a day is made of segments, each counting from its own start; a day's use
/// is their sum. Spans say when it was counting at all, so a day with no use (no step) still shows as counted. Kept on
/// the iPhone only.
public struct UsageLog: Codable, Equatable, Sendable {
    public struct Segment: Codable, Equatable, Sendable {
        /// When iOS began counting it: a registration, or a midnight.
        public var since: Date
        /// Minutes reached, and when.
        public var steps: [Int: Date] = [:]
        public init(since: Date, steps: [Int: Date] = [:]) { self.since = since; self.steps = steps }
        public var minutes: Int { steps.keys.max() ?? 0 }
        public func minutes(by time: Date) -> Int { steps.filter { $0.value <= time }.keys.max() ?? 0 }
    }
    /// From a registration until it was turned off or paused for the blocks (no end: still counting).
    public struct Span: Codable, Equatable, Sendable {
        public var start: Date
        public var end: Date?
        public init(start: Date, end: Date? = nil) { self.start = start; self.end = end }
    }
    public private(set) var segments: [Segment] = []
    public private(set) var spans: [Span] = []
    public init() {}

    enum CodingKeys: String, CodingKey { case segments, spans }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        segments = try c.decodeIfPresent([Segment].self, forKey: .segments) ?? []
        spans = try c.decodeIfPresent([Span].self, forKey: .spans) ?? []
    }

    /// Records that iOS reported `minutes` of use counted since `since`, at `now`. Refused (false) when it can't be
    /// real: more use than time since `since` (iOS sometimes reports thresholds early, right after registering).
    @discardableResult
    public mutating func record(minutes: Int, since: Date, now: Date) -> Bool {
        guard minutes > 0, TimeInterval(minutes * 60) - 15 <= now.timeIntervalSince(since) else { return false }
        if let i = segments.firstIndex(where: { $0.since == since }) {
            if segments[i].steps[minutes] == nil { segments[i].steps[minutes] = now }
        } else {
            segments.append(Segment(since: since, steps: [minutes: now]))
            segments.sort { $0.since < $1.since }
        }
        return true
    }

    /// Counting began at `since` (a registration iOS accepted): a span, unless one is still open (registered again while
    /// counting). Its steps make segments of their own (`record`).
    public mutating func begin(since: Date) {
        if spans.last.map({ $0.end != nil }) ?? true { spans.append(Span(start: since)) }
    }

    /// When the counting going on now began (nil: not counting).
    public var countingNowSince: Date? { spans.last.flatMap { $0.end == nil ? $0.start : nil } }

    /// Counting stopped at `at` (turned off, or paused while the blocks need every monitor).
    public mutating func end(at: Date) {
        guard let i = spans.indices.last, spans[i].end == nil else { return }
        spans[i].end = max(at, spans[i].start)
    }

    /// Whether it counted all the way from `from` to `to` (a minute's grace at the start: turned on just after midnight
    /// counts the whole day).
    public func counted(from: Date, to: Date) -> Bool {
        spans.contains { $0.start <= from.addingTimeInterval(60) && ($0.end ?? .distantFuture) >= to }
    }

    /// Use on the day containing `day`, by `time` if given.
    public func minutes(on day: Date, by time: Date? = nil, calendar: Calendar) -> Int {
        segments.filter { calendar.isDate($0.since, inSameDayAs: day) }
            .reduce(0) { total, segment in total + (time.map { segment.minutes(by: $0) } ?? segment.minutes) }
    }

    /// When counting began on the day containing `day` (nil: not counted at all that day).
    public func countingSince(_ day: Date, calendar: Calendar) -> Date? {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        let fromSpans = spans.filter { $0.start < end && ($0.end ?? .distantFuture) > start }.map { max($0.start, start) }.min()
        let fromSegments = segments.first { calendar.isDate($0.since, inSameDayAs: day) }?.since
        return [fromSpans, fromSegments].compactMap { $0 }.min()
    }

    public struct Comparison: Equatable, Sendable {
        /// So far.
        public var now: Int
        /// The one before by the same point (nil: not comparable, as it wasn't counted all along, or today isn't).
        public var before: Int?
        public init(now: Int, before: Int?) { self.now = now; self.before = before }
    }

    /// Today so far, and yesterday by the same time of day: compared only when both were counted from their midnight
    /// (otherwise uncounted time would read as no use).
    public func today(_ now: Date, calendar: Calendar) -> Comparison {
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
        let comparable = counted(from: calendar.startOfDay(for: yesterday), to: yesterday)
            && counted(from: calendar.startOfDay(for: now), to: now)
        return Comparison(now: minutes(on: now, by: now, calendar: calendar),
                          before: comparable ? minutes(on: yesterday, by: yesterday, calendar: calendar) : nil)
    }

    /// This week so far (weeks start on the calendar's first weekday) and last week by the same point, compared only
    /// when both were counted from their start; with each day's use for both (nil: not counted that day; this week's
    /// days still to come are nil).
    public func week(_ now: Date, calendar: Calendar) -> (total: Comparison, days: [Int?], lastDays: [Int?]) {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let today = calendar.startOfDay(for: now)
        let lastStart = calendar.date(byAdding: .day, value: -7, to: start)!
        let sameTime = calendar.date(byAdding: .day, value: -7, to: now)!
        var days: [Int?] = [], lastDays: [Int?] = []
        var total = 0, last = 0
        for i in 0..<7 {
            let day = calendar.date(byAdding: .day, value: i, to: start)!
            let lastDay = calendar.date(byAdding: .day, value: i - 7, to: start)!
            lastDays.append(countingSince(lastDay, calendar: calendar) == nil ? nil : minutes(on: lastDay, calendar: calendar))
            if day < today {
                let m = minutes(on: day, calendar: calendar)
                days.append(countingSince(day, calendar: calendar) == nil ? nil : m)
                total += m; last += minutes(on: lastDay, calendar: calendar)
            } else if day == today {
                let m = minutes(on: now, by: now, calendar: calendar)
                days.append(m); total += m
                last += minutes(on: lastDay, by: sameTime, calendar: calendar)
            } else {
                days.append(nil)
            }
        }
        let comparable = counted(from: lastStart, to: sameTime) && counted(from: start, to: now)
        return (Comparison(now: total, before: comparable ? last : nil), days, lastDays)
    }

    /// Forgets days before `day`.
    public mutating func prune(before day: Date) {
        segments.removeAll { $0.since < day }
        spans.removeAll { ($0.end ?? .distantFuture) < day }
        for i in spans.indices where spans[i].start < day { spans[i].start = day }
    }
}
