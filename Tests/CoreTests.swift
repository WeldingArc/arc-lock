// Unit tests for Core/ArcCore.swift that run on the Mac (no simulator):
//   swiftc -parse-as-library Core/ArcCore.swift Tests/CoreTests.swift -o build/coretests && build/coretests
import Foundation

var failures = 0
var checks = 0
func check(_ ok: Bool, _ what: String, file: String = #file, line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FAIL line \(line): \(what)") }
}

func calendar(_ tz: String) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: tz)!
    return c
}
func date(_ s: String, _ cal: Calendar) -> Date {
    // "2026-10-12 09:30" in the calendar's zone
    let f = DateFormatter()
    f.calendar = cal; f.timeZone = cal.timeZone; f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f.date(from: s)!
}

@main
struct CoreTests {
    static func main() {
        let seoul = calendar("Asia/Seoul")
        // 2026-10-12 is a Monday (weekday 2).
        check(seoul.component(.weekday, from: date("2026-10-12 12:00", seoul)) == 2, "fixture: Oct 12 2026 is Monday")

        // Lengths
        check(ScheduleMath.length(TimeOfDay(9, 0), TimeOfDay(17, 0)) == 480, "9–17 is 8 h")
        check(ScheduleMath.length(TimeOfDay(22, 0), TimeOfDay(7, 0)) == 540, "22–7 is 9 h overnight")
        check(ScheduleMath.length(TimeOfDay(8, 0), TimeOfDay(8, 0)) == 1440, "same start/end = 24 h")

        // Weekday schedule 9–17 Mon–Fri
        let work = RulePlan(name: "Study", kind: .schedule, start: TimeOfDay(9, 0), end: TimeOfDay(17, 0), days: [2, 3, 4, 5, 6])
        let monNoon = date("2026-10-12 12:00", seoul)
        check(Status.of(work, now: monNoon, reachedAt: nil, calendar: seoul) == .running(until: date("2026-10-12 17:00", seoul)), "Mon noon runs until 17:00")
        check(Status.of(work, now: date("2026-10-12 17:00", seoul), reachedAt: nil, calendar: seoul) == .waiting(next: date("2026-10-13 09:00", seoul)), "17:00 sharp has ended; next Tue 9:00")
        check(Status.of(work, now: date("2026-10-12 08:59", seoul), reachedAt: nil, calendar: seoul) == .waiting(next: date("2026-10-12 09:00", seoul)), "8:59 waits for 9:00")
        check(Status.of(work, now: date("2026-10-17 12:00", seoul), reachedAt: nil, calendar: seoul) == .waiting(next: date("2026-10-19 09:00", seoul)), "Saturday off; next Monday")
        var off = work; off.isOn = false
        check(Status.of(off, now: monNoon, reachedAt: nil, calendar: seoul) == .off, "switched off")

        // Overnight 22–07 on Fri only: belongs to Friday, runs into Saturday morning
        let night = RulePlan(name: "Sleep", kind: .schedule, start: TimeOfDay(22, 0), end: TimeOfDay(7, 0), days: [6])
        check(Status.of(night, now: date("2026-10-17 06:30", seoul), reachedAt: nil, calendar: seoul) == .running(until: date("2026-10-17 07:00", seoul)), "Sat 6:30 still in Friday's night")
        check(Status.of(night, now: date("2026-10-16 23:00", seoul), reachedAt: nil, calendar: seoul) == .running(until: date("2026-10-17 07:00", seoul)), "Fri 23:00 runs until Sat 7:00")
        check(Status.of(night, now: date("2026-10-18 06:30", seoul), reachedAt: nil, calendar: seoul) == .waiting(next: date("2026-10-23 22:00", seoul)), "Sun 6:30 not in a window (Sat not selected)")
        check(Status.of(night, now: date("2026-10-16 21:59", seoul), reachedAt: nil, calendar: seoul) == .waiting(next: date("2026-10-16 22:00", seoul)), "Fri 21:59 waits")

        // Daylight saving (New York): spring forward 2026-03-08 02:00 → 03:00, fall back 2026-11-01 02:00 → 01:00
        let ny = calendar("America/New_York")
        let nightNY = RulePlan(name: "Sleep", kind: .schedule, start: TimeOfDay(22, 0), end: TimeOfDay(7, 0), days: Set(1...7))
        let springWin = ScheduleMath.window(startingOn: date("2026-03-07 12:00", ny), plan: nightNY, calendar: ny)!
        check(springWin.end == date("2026-03-08 07:00", ny), "spring-forward night ends 07:00 wall clock")
        check(springWin.duration == 8 * 3600, "spring-forward night is 8 real hours")
        let fallWin = ScheduleMath.window(startingOn: date("2026-10-31 12:00", ny), plan: nightNY, calendar: ny)!
        check(fallWin.duration == 10 * 3600, "fall-back night is 10 real hours")

        // Daily limits
        let social = RulePlan(name: "Social", kind: .limit, days: [2, 3, 4, 5, 6], limitMinutes: 30)
        check(Status.of(social, now: monNoon, reachedAt: nil, calendar: seoul) == .counting, "limit counting on Monday")
        check(Status.of(social, now: monNoon, reachedAt: date("2026-10-12 10:00", seoul), calendar: seoul) == .reached(until: date("2026-10-13 00:00", seoul)), "reached today → until midnight")
        check(Status.of(social, now: monNoon, reachedAt: date("2026-10-11 23:50", seoul), calendar: seoul) == .counting, "reached yesterday → counting again")
        check(Status.of(social, now: date("2026-10-18 12:00", seoul), reachedAt: nil, calendar: seoul) == .resting, "Sunday not selected → resting")

        // Who may edit what
        let runUntil = date("2026-10-12 17:00", seoul)
        check(Policy.access(status: .running(until: runUntil), lockInUntil: nil, now: monNoon, calendar: seoul) == .locked(until: runUntil, reason: .running), "running → locked")
        check(Policy.access(status: .counting, lockInUntil: nil, now: monNoon, calendar: seoul) == .stricterOnly(loosenFrom: date("2026-10-13 00:00", seoul)), "counting → stricter only until midnight")
        check(Policy.access(status: .waiting(next: nil), lockInUntil: nil, now: monNoon, calendar: seoul) == .free, "waiting → free")
        let lockIn = date("2026-10-20 12:00", seoul)
        check(Policy.access(status: .waiting(next: nil), lockInUntil: lockIn, now: monNoon, calendar: seoul) == .lockedIn(until: lockIn), "lock-in → stricter changes only, until it ends")
        check(Policy.access(status: .running(until: runUntil), lockInUntil: date("2026-10-12 13:00", seoul), now: monNoon, calendar: seoul) == .locked(until: runUntil, reason: .running), "later of running/lock-in wins")
        check(Policy.access(status: .counting, lockInUntil: date("2026-10-12 11:00", seoul), now: monNoon, calendar: seoul) == .stricterOnly(loosenFrom: date("2026-10-13 00:00", seoul)), "expired lock-in ignored")

        // Stricter vs looser
        var more = social; more.limitMinutes = 60
        check(Change.direction(from: social, to: more) == .looser, "raising a limit is looser")
        var less = social; less.limitMinutes = 15
        check(Change.direction(from: social, to: less) == .stricter, "lowering a limit is stricter")
        var renamed = social; renamed.name = "Feeds"
        check(Change.direction(from: social, to: renamed) == .same, "renaming changes nothing")
        var fewerDays = social; fewerDays.days = [2, 3]
        check(Change.direction(from: social, to: fewerDays) == .looser, "fewer days is looser")
        var moreDays = social; moreDays.days = Set(1...7)
        check(Change.direction(from: social, to: moreDays) == .stricter, "more days is stricter")
        var turnedOff = social; turnedOff.isOn = false
        check(Change.direction(from: social, to: turnedOff) == .looser, "switching off is looser")
        check(Change.direction(from: turnedOff, to: social) == .stricter, "switching on is stricter")
        check(Change.direction(from: social, to: renamed, selectionLost: true) == .looser, "dropping an app is looser")
        check(Change.direction(from: social, to: renamed, selectionGained: true) == .stricter, "adding an app is stricter")
        check(Change.direction(from: social, to: less, selectionLost: true) == .looser, "mixed change counts as looser")
        var wider = work; wider.start = TimeOfDay(8, 0); wider.end = TimeOfDay(18, 0)
        check(Change.direction(from: work, to: wider) == .stricter, "wider window is stricter")
        var shorter = work; shorter.end = TimeOfDay(12, 0)
        check(Change.direction(from: work, to: shorter) == .looser, "shorter window is looser")
        var moved = work; moved.start = TimeOfDay(10, 0); moved.end = TimeOfDay(18, 0)
        check(Change.direction(from: work, to: moved) == .looser, "moved window is looser")
        var nightWider = night; nightWider.start = TimeOfDay(21, 0); nightWider.end = TimeOfDay(8, 0)
        check(Change.direction(from: night, to: nightWider) == .stricter, "wider overnight window is stricter")
        var asLimit = work; asLimit.kind = .limit
        check(Change.direction(from: work, to: asLimit) == .looser, "changing the kind is looser")
        var withSite = work; withSite.domains = ["youtube.com"]
        check(Change.direction(from: work, to: withSite) == .stricter, "adding a website is stricter")
        check(Change.direction(from: withSite, to: work) == .looser, "removing a website is looser")

        // Typed websites
        check(Domains.normalize("https://www.YouTube.com/watch?v=1") == "youtube.com", "url → domain")
        check(Domains.normalize("  m.facebook.com ") == "m.facebook.com", "subdomain kept")
        check(Domains.normalize("reddit.com:443/r/x") == "reddit.com", "port stripped")
        check(Domains.normalize("naver.com.") == "naver.com", "trailing dot")
        check(Domains.normalize("youtube") == nil, "no dot → nil")
        check(Domains.normalize("you tube.com") == nil, "space → nil")
        check(Domains.normalize("-bad.com") == nil, "leading hyphen → nil")
        check(Domains.normalize("1.2.3.4") == nil, "IP address → nil")
        check(Domains.normalize("네이버.한국") == "네이버.한국", "IDN kept")

        // Pending changes
        var rules = [
            RuleRecord(plan: social, selection: "apps-A",
                       pending: PendingChange(plan: more, selection: nil, effectiveAt: date("2026-10-13 00:00", seoul))),
            RuleRecord(plan: work, selection: "apps-B",
                       pending: PendingChange(plan: nil, selection: nil, effectiveAt: date("2026-10-13 00:00", seoul))),
            RuleRecord(plan: night, selection: "apps-C"),
        ]
        let before = rules
        check(Pending.applyDue(&rules, now: date("2026-10-12 23:59", seoul)).isEmpty && rules == before, "nothing due before midnight")
        let changed = Pending.applyDue(&rules, now: date("2026-10-13 00:00", seoul))
        check(changed.count == 2, "two changes applied at midnight")
        check(rules.count == 2, "deleted rule removed")
        check(rules[0].plan.limitMinutes == 60 && rules[0].pending == nil && rules[0].selection == "apps-A", "edit applied, selection kept")
        check(rules[1].plan.name == "Sleep", "untouched rule kept")

        // Validation
        check(Validate.problems(work, appCount: 3, hasSelection: true).isEmpty, "valid schedule")
        var tiny = work; tiny.end = TimeOfDay(9, 10)
        check(Validate.problems(tiny, appCount: 1, hasSelection: true).contains(.windowTooShort), "10-minute window rejected")
        var noName = work; noName.name = "  "
        check(Validate.problems(noName, appCount: 1, hasSelection: true).isEmpty, "a blank name is fine (the app shows the first app's name)")
        check(Validate.problems(work, appCount: 0, hasSelection: false).contains(.nothingChosen), "nothing chosen rejected")
        check(!Validate.problems(withSite, appCount: 0, hasSelection: false).contains(.nothingChosen), "a typed website alone is enough for a schedule")
        var siteLimit = social; siteLimit.domains = ["youtube.com"]
        check(Validate.problems(siteLimit, appCount: 0, hasSelection: false).contains(.nothingChosen), "a limit needs apps (typed sites can't be measured)")
        var big = social; big.limitMinutes = 500
        check(Validate.problems(big, appCount: 1, hasSelection: true).contains(.limitOutOfRange), "limit over 8 h rejected")
        check(Validate.problems(social, appCount: 51, hasSelection: true).contains(.tooManyApps), "51 apps rejected")
        var badSite = work; badSite.domains = ["YouTube.com"]
        check(Validate.problems(badSite, appCount: 1, hasSelection: true).contains(.badDomain("YouTube.com")), "un-normalized domain flagged")

        // Store slots: bounded pool, stable, reused
        var slots = Slots.assign([:], ruleIDs: ["a", "b", "c"], count: 3)
        check(slots == ["a": 0, "b": 1, "c": 2], "slots handed out lowest first")
        slots = Slots.assign(slots, ruleIDs: ["a", "c", "d"], count: 3)
        check(slots == ["a": 0, "c": 2, "d": 1], "deleted rule's slot is reused, others stay put")
        slots = Slots.assign(slots, ruleIDs: ["a", "c", "d", "e"], count: 3)
        check(slots["e"] == nil && slots.count == 3, "no slot beyond the pool")
        check(Slots.assign(["x": 7], ruleIDs: ["x"], count: 3) == ["x": 0], "out-of-range slot reassigned")

        // Plausibility of usage thresholds (iOS's early-fire bug must never cause a false lock)
        let reg = date("2026-10-12 15:00", seoul)
        check(!Plausibility.thresholdIsReal(minutes: 30, countingSince: reg, now: reg.addingTimeInterval(2)), "fires 2 s after registering → ignored")
        check(!Plausibility.thresholdIsReal(minutes: 30, countingSince: reg, now: reg.addingTimeInterval(29 * 60)), "30-min limit after 29 min → impossible")
        check(Plausibility.thresholdIsReal(minutes: 30, countingSince: reg, now: reg.addingTimeInterval(30 * 60)), "30-min limit after 30 min → real")
        check(Plausibility.thresholdIsReal(minutes: 30, countingSince: reg, now: reg.addingTimeInterval(4 * 3600)), "hours later → real")
        check(!Plausibility.thresholdIsReal(minutes: 1, countingSince: reg, now: reg.addingTimeInterval(50)), "even a 1-min threshold needs a minute")
        check(Plausibility.thresholdIsReal(minutes: 1, countingSince: reg, now: reg.addingTimeInterval(61)), "1-min threshold after 61 s → real")

        // When the count began. A daily limit counts its whole period, use from before it was saved included
        // (Josh, 1.1.1: a limit set after its time was used up never locked until its reset).
        let midnight = date("2026-10-12 00:00", seoul)
        check(Counting.since(periodStart: midnight, registeredAt: reg, includesPast: true, calendar: seoul) == midnight,
              "limit saved at 15:00 counts from midnight")
        check(Counting.since(periodStart: date("2026-10-12 04:30", seoul), registeredAt: reg, includesPast: true, calendar: seoul)
              == date("2026-10-12 04:00", seoul), "4:30 reset: iOS counts from the round hour before it")
        check(Counting.since(periodStart: date("2026-10-12 04:00", seoul), registeredAt: nil, includesPast: true, calendar: seoul)
              == date("2026-10-12 04:00", seoul), "4:00 reset counts from 4:00")
        check(Counting.since(periodStart: midnight, registeredAt: reg, includesPast: false, calendar: seoul) == reg,
              "time-out counts from its registration")
        check(Counting.since(periodStart: midnight, registeredAt: nil, includesPast: false, calendar: seoul) == midnight,
              "never registered: from the period's start")
        check(Counting.since(periodStart: midnight, registeredAt: date("2026-10-11 20:00", seoul), includesPast: false, calendar: seoul) == midnight,
              "registered yesterday: from today's reset")
        // the case Josh hit: 2 h used, a 30-min limit saved at 15:00 — iOS reports it at once, and that's real
        let since = Counting.since(periodStart: midnight, registeredAt: reg, includesPast: true, calendar: seoul)
        check(Plausibility.thresholdIsReal(minutes: 30, countingSince: since, now: reg.addingTimeInterval(2)),
              "limit used up before it was saved: locks seconds after saving")
        check(!Plausibility.thresholdIsReal(minutes: 30, countingSince: reg, now: reg.addingTimeInterval(2)),
              "(the old count from saving ignored it)")
        // the early-fire guard still holds where the clock rules it out: just after the reset
        check(!Plausibility.thresholdIsReal(minutes: 30, countingSince: midnight, now: midnight.addingTimeInterval(2)),
              "a 30-min limit reported 2 s after midnight → ignored")
        check(!Plausibility.thresholdIsReal(minutes: 30, countingSince: midnight, now: midnight.addingTimeInterval(20 * 60)),
              "a 30-min limit reported at 00:20 → ignored")
        check(Plausibility.thresholdIsReal(minutes: 30, countingSince: date("2026-10-12 04:00", seoul), now: date("2026-10-12 04:35", seoul)),
              "4:30 reset: use from 4:00 counts, so 30 min at 4:35 can be real")
        // which limits count their earlier use
        check(Counting.includesPast(resetAt: .midnight, freshUntil: nil, now: reg), "midnight reset counts the whole day")
        check(Counting.includesPast(resetAt: TimeOfDay(4, 0), freshUntil: nil, now: reg), "4:00 reset too")
        check(!Counting.includesPast(resetAt: TimeOfDay(4, 30), freshUntil: nil, now: reg), "4:30 reset (saved by 1.1.0) counts from registration")
        check(!Counting.includesPast(resetAt: .midnight, freshUntil: reg.addingTimeInterval(3600), now: reg),
              "reset time just changed: counts from the change until its first reset")
        check(Counting.includesPast(resetAt: .midnight, freshUntil: reg, now: reg), "from that reset on: the whole day again")
        // the double count a reset change could cause (4:00 → midnight lands Tue 4:00; Tue 0:00–1:00 already counted)
        let tue4 = date("2026-10-13 04:00", seoul)
        let fresh = Period.end(after: tue4, resetAt: .midnight, calendar: seoul)
        check(fresh == date("2026-10-14 00:00", seoul), "fresh count lasts until the new reset (Wed 0:00)")
        let landed = Counting.since(periodStart: Period.start(containing: tue4.addingTimeInterval(5), resetAt: .midnight, calendar: seoul),
                                    registeredAt: tue4,
                                    includesPast: Counting.includesPast(resetAt: .midnight, freshUntil: fresh, now: tue4.addingTimeInterval(5)),
                                    calendar: seoul)
        check(landed == tue4 && !Plausibility.thresholdIsReal(minutes: 60, countingSince: landed, now: tue4.addingTimeInterval(5)),
              "a 60-min limit reported right after the change lands is ignored (no double count)")

        // Never-ending schedules are refused (a block must leave time to be changed)
        let allDay = RulePlan(name: "All", kind: .schedule, start: TimeOfDay(0, 0), end: TimeOfDay(0, 0), days: Set(1...7))
        check(Validate.problems(allDay, appCount: 1, hasSelection: true).contains(.windowTooLong), "00:00→00:00 (24 h) refused")
        var nearlyAllDay = allDay; nearlyAllDay.start = TimeOfDay(7, 0); nearlyAllDay.end = TimeOfDay(6, 59)
        check(Validate.problems(nearlyAllDay, appCount: 1, hasSelection: true).contains(.windowTooLong), "07:00→06:59 refused")
        var twentyThree = allDay; twentyThree.start = TimeOfDay(7, 0); twentyThree.end = TimeOfDay(6, 0)
        check(Validate.problems(twentyThree, appCount: 1, hasSelection: true).contains(.windowTooLong), "23 h refused (DST could eat the gap)")
        var twentyTwo = allDay; twentyTwo.start = TimeOfDay(7, 0); twentyTwo.end = TimeOfDay(5, 0)
        check(Validate.problems(twentyTwo, appCount: 1, hasSelection: true).isEmpty, "exactly 22 h allowed")
        // ...so every valid every-day schedule is editable at least an hour a day
        var editable = 0
        for m in stride(from: 0, to: 24 * 60, by: 1) {
            let t = date("2026-10-12 00:00", seoul).addingTimeInterval(TimeInterval(m * 60))
            if Policy.access(status: Status.of(twentyTwo, now: t, reachedAt: nil, calendar: seoul), lockInUntil: nil, now: t, calendar: seoul) == .free { editable += 1 }
        }
        check(editable == 120, "a 22-hour every-day schedule is editable 120 minutes a day (got \(editable))")
        // daylight saving: the 22-hour cap still leaves real time on the spring-forward day (New York 2026-03-08)
        var dst = RulePlan(name: "Long", kind: .schedule, start: TimeOfDay(3, 0), end: TimeOfDay(1, 0), days: Set(1...7))
        var free = 0
        var tt = date("2026-03-08 00:00", ny)
        while tt < date("2026-03-09 00:00", ny) {
            if Policy.access(status: Status.of(dst, now: tt, reachedAt: nil, calendar: ny), lockInUntil: nil, now: tt, calendar: ny) == .free { free += 1 }
            tt = tt.addingTimeInterval(60)
        }
        check(free >= 60, "spring-forward day keeps at least an hour editable (got \(free) min)")
        dst.isOn = true

        // Lord Howe Island moves its clocks 30 min at 02:00: a skipped end time must stay on the same day
        let lh = calendar("Australia/Lord_Howe")
        let lhPlan = RulePlan(name: "LH", kind: .schedule, start: TimeOfDay(4, 0), end: TimeOfDay(2, 0), days: Set(1...7))
        if let w = ScheduleMath.window(startingOn: date("2026-10-03 12:00", lh), plan: lhPlan, calendar: lh) {
            check(w.duration <= 23 * 3600, "Lord Howe: a window ending in the skipped half hour stays under a day (\(w.duration / 3600) h)")
        } else { check(false, "Lord Howe window exists") }
        var lhFree = 0
        var lt = date("2026-10-04 00:00", lh)
        while lt < date("2026-10-05 00:00", lh) {
            if Policy.access(status: Status.of(lhPlan, now: lt, reachedAt: nil, calendar: lh), lockInUntil: nil, now: lt, calendar: lh) == .free { lhFree += 1 }
            lt = lt.addingTimeInterval(60)
        }
        check(lhFree >= 60, "Lord Howe spring-forward day keeps at least an hour editable (got \(lhFree) min)")

        // All schedules together must leave a free hour every day (or blocks that include Arc Lock could shut it for good)
        func sched(_ s: (Int, Int), _ e: (Int, Int), _ days: Set<Int> = Set(1...7)) -> RulePlan {
            RulePlan(name: "x", kind: .schedule, start: TimeOfDay(s.0, s.1), end: TimeOfDay(e.0, e.1), days: days)
        }
        check(Coverage.leavesFreeTime([]), "no schedules → free")
        check(Coverage.leavesFreeTime([sched((7, 0), (5, 0))]), "one 22 h schedule → free")
        check(Coverage.leavesFreeTime([sched((7, 0), (5, 0)), sched((8, 0), (6, 0))]), "staggered 22 h pair with a shared free hour → ok")
        check(!Coverage.leavesFreeTime([sched((7, 0), (5, 0)), sched((9, 0), (7, 0))]), "two schedules covering the whole day → refused")
        check(Coverage.leavesFreeTime([sched((23, 0), (7, 0)), sched((9, 0), (17, 0))]), "sleep + work → ok")
        check(Coverage.leavesFreeTime([sched((23, 0), (8, 0)), sched((8, 0), (22, 0))]), "exactly one free hour → ok")
        check(!Coverage.leavesFreeTime([sched((23, 0), (8, 0)), sched((8, 0), (22, 30))]), "only 30 free minutes → refused")
        check(!Coverage.leavesFreeTime([sched((7, 0), (5, 0), [2, 3, 4, 5, 6]), sched((9, 0), (7, 0), [2, 3, 4, 5, 6])]),
              "weekday-only full coverage (5 days shut) → refused")
        var offOne = sched((9, 0), (7, 0)); offOne.isOn = false
        check(Coverage.leavesFreeTime([sched((7, 0), (5, 0)), offOne]), "switched-off schedules don't count")
        check(Coverage.leavesFreeTime([sched((7, 0), (5, 0)), RulePlan(name: "l", kind: .limit, limitMinutes: 30)]), "limits don't count")
        check(Limits.maxApps <= 49 && Limits.maxDomains <= 49, "token caps stay under iOS's 50")

        // A lock-in holds queued changes back until it ends
        var held = [RuleRecord(plan: social, selection: "apps-A",
                               pending: PendingChange(plan: nil, selection: nil, effectiveAt: date("2026-10-13 00:00", seoul)))]
        check(Pending.applyDue(&held, now: date("2026-10-14 09:00", seoul), frozenUntil: date("2026-10-20 00:00", seoul)).isEmpty && held.count == 1,
              "a deletion queued before a lock-in waits for it to end")
        check(Pending.applyDue(&held, now: date("2026-10-20 00:00", seoul), frozenUntil: date("2026-10-20 00:00", seoul)).count == 1 && held.isEmpty,
              "...and applies once the lock-in is over")

        // Limit thresholds: tenths, and today's carried-over use
        let t30 = LimitMath.thresholds(limit: 30)
        check(t30.map(\.tenth) == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10] && t30.last!.minutes == 30 && t30.first!.minutes == 3, "30 min → events every 3 min")
        let t5 = LimitMath.thresholds(limit: 5)
        check(Set(t5.map(\.minutes)).count == t5.count && t5.last! == (10, 5) && t5.allSatisfy { $0.minutes >= 1 }, "5 min → no duplicate or zero events")
        let credited = LimitMath.thresholds(limit: 25, credit: 22)
        check(credited.last! == (10, 3) && credited.count == 1, "25-min limit with 22 used → locks after 3 more minutes")
        let over = LimitMath.thresholds(limit: 25, credit: 40)
        check(over.count == 1 && over[0] == (10, 1), "already over → a 1-minute threshold (and the app locks at once)")
        check(LimitMath.usedAtLeast(level: 9, limit: 30) == 27, "level 9 of 30 proves 27 min")
        check(LimitMath.level(forUsed: 27, limit: 25) == 10, "27 min used on a 25-min limit = used up")
        check(LimitMath.level(forUsed: 12, limit: 30) == 4, "12 of 30 = level 4")
        // a stricter edit never grants more time than the marks' rounding (under a tenth of the old limit)
        for old in [30, 45, 60, 120] {
            for usedTrue in stride(from: 0, through: old, by: 1) {
                let level = min(9, usedTrue * 10 / old)                 // what the marks can show before the limit
                let carried = LimitMath.usedAtLeast(level: level, limit: old)
                for new in stride(from: 5, through: old, by: 5) {
                    let more = LimitMath.thresholds(limit: new, credit: carried).last!.minutes
                    let total = carried >= new ? usedTrue : usedTrue + more
                    if total > max(new, usedTrue) + old / 10 + 1 {
                        check(false, "edit \(old)→\(new) with \(usedTrue) used allows \(total) min"); break
                    }
                }
            }
        }

        // 1.0.2: time-outs
        let shorts = RulePlan(name: "Shorts", kind: .timeout, days: [2, 3, 4, 5, 6], limitMinutes: 20, breakMinutes: 10)
        check(Status.of(shorts, now: monNoon, reachedAt: nil, calendar: seoul) == .counting, "time-out counts on its days")
        let breakEnd = date("2026-10-12 12:06", seoul)
        check(Status.of(shorts, now: monNoon, reachedAt: nil, breakUntil: breakEnd, calendar: seoul) == .onBreak(until: breakEnd),
              "time-out on a break blocks until the break ends")
        check(Status.of(shorts, now: date("2026-10-12 12:07", seoul), reachedAt: nil, breakUntil: breakEnd, calendar: seoul) == .counting,
              "after the break it counts again")
        check(Status.of(shorts, now: date("2026-10-11 12:00", seoul), reachedAt: nil, calendar: seoul) == .resting, "not on Sunday")
        check(Status.of(shorts, now: monNoon, reachedAt: monNoon, calendar: seoul) == .counting, "a time-out is never 'used up'")
        check(Validate.problems(shorts, appCount: 2, hasSelection: true).isEmpty, "20 min use / 10 min break is valid")
        var noApps = shorts; noApps.name = "X"
        check(Validate.problems(noApps, appCount: 0, hasSelection: false).contains(.nothingChosen), "time-out needs apps")
        var longBreak = shorts; longBreak.breakMinutes = 121
        check(Validate.problems(longBreak, appCount: 1, hasSelection: true).contains(.limitOutOfRange), "break over 2 h is refused")
        var shortUse = shorts; shortUse.limitMinutes = 4
        check(Validate.problems(shortUse, appCount: 1, hasSelection: true).contains(.limitOutOfRange), "use under 5 min is refused")
        var moreUse = shorts; moreUse.limitMinutes = 30
        check(Change.direction(from: shorts, to: moreUse) == .looser, "more use before a break is looser")
        var shorterBreak = shorts; shorterBreak.breakMinutes = 5
        check(Change.direction(from: shorts, to: shorterBreak) == .looser, "a shorter break is looser")
        var longerBreak = shorts; longerBreak.breakMinutes = 15
        check(Change.direction(from: shorts, to: longerBreak) == .stricter, "a longer break is stricter")
        check(Policy.access(status: .onBreak(until: breakEnd), lockInUntil: nil, now: monNoon, calendar: seoul)
              == .locked(until: breakEnd, reason: .onBreak), "a strict time-out is read-only during its break")
        check(Policy.access(status: .counting, lockInUntil: nil, now: monNoon, calendar: seoul)
              == .stricterOnly(loosenFrom: date("2026-10-13 00:00", seoul)), "a counting strict time-out takes stricter changes only")

        // 1.0.2: Strict lock
        let running = RuleStatus.running(until: date("2026-10-12 17:00", seoul))
        check(Policy.access(status: running, lockInUntil: nil, strict: false, now: monNoon, calendar: seoul) == .free,
              "a running block without Strict lock can be changed")
        check(Policy.access(status: .reached(until: date("2026-10-13 00:00", seoul)), lockInUntil: nil, strict: false, now: monNoon,
                            calendar: seoul) == .free, "a used-up limit without Strict lock can be changed")
        let lockInEnd = date("2026-10-15 00:00", seoul)
        check(Policy.access(status: running, lockInUntil: lockInEnd, strict: false, now: monNoon, calendar: seoul) == .lockedIn(until: lockInEnd),
              "lock-in holds even blocks without Strict lock (stricter changes only)")

        // 1.3 (Josh, 2026-12-01): a lock-in takes anything stricter. Every status × Strict lock × lock-in (none,
        // running, over), against the rule as agreed: a strict block that is running, used up, on a break or at its
        // place takes only added apps and websites until that ends; otherwise a running lock-in takes anything that
        // isn't looser until it ends; otherwise a strict counting block takes stricter changes now and looser ones at
        // its reset; otherwise anything goes.
        let nextMidnight = date("2026-10-13 00:00", seoul)
        let laterRun = date("2026-10-12 17:00", seoul), breakOver = date("2026-10-12 12:20", seoul)
        let placeLatest = date("2026-10-12 20:00", seoul)
        let states: [(String, RuleStatus)] = [
            ("waiting", .waiting(next: nil)), ("counting", .counting), ("running", .running(until: laterRun)),
            ("used up", .reached(until: nextMidnight)), ("on a break", .onBreak(until: breakOver)), ("at its place", .atPlace(latest: placeLatest)),
        ]
        let lockIns: [(String, Date?)] = [("no lock-in", nil), ("locked in", date("2026-10-14 00:00", seoul)),
                                         ("lock-in over", date("2026-10-12 11:00", seoul))]
        var cases = 0
        for (sName, st) in states {
            for strict in [false, true] {
                for (lName, li) in lockIns {
                    let got = Policy.access(status: st, lockInUntil: li, strict: strict, now: monNoon, calendar: seoul)
                    var hold: (Date, LockReason)?
                    if strict {
                        switch st {
                        case .running(let u): hold = (u, .running)
                        case .reached(let u): hold = (u, .reached)
                        case .onBreak(let u): hold = (u, .onBreak)
                        case .atPlace(let l): hold = (l, .atPlace)
                        default: break
                        }
                    }
                    let lockInRuns = (li ?? .distantPast) > monNoon
                    var counting = false
                    if case .counting = st { counting = true }
                    let want: EditAccess = hold.map { .locked(until: $0.0, reason: $0.1) }
                        ?? (lockInRuns ? .lockedIn(until: li!) : (strict && counting ? .stricterOnly(loosenFrom: nextMidnight) : .free))
                    check(got == want, "\(sName), \(strict ? "strict" : "not strict"), \(lName): got \(got), want \(want)")
                    cases += 1
                }
            }
        }
        check(cases == 36, "all 36 status × Strict lock × lock-in cases checked")

        // schedules: stricter only if every minute of the week stays blocked (an overnight window belongs to its start day)
        let weekdaysSet: Set<Int> = [2, 3, 4, 5, 6]
        let morningWin = RulePlan(kind: .schedule, start: TimeOfDay(6, 0), end: TimeOfDay(9, 0), days: weekdaysSet)
        var eveBeforeWin = morningWin; eveBeforeWin.start = TimeOfDay(23, 0)
        check(Change.direction(from: morningWin, to: eveBeforeWin) == .looser,
              "06:00–09:00 → 23:00–09:00 on weekdays frees Monday morning: looser (the Opus check's loophole)")
        var everyDayMorning = morningWin; everyDayMorning.days = Set(1...7)
        var everyDayEve = everyDayMorning; everyDayEve.start = TimeOfDay(23, 0)
        check(Change.direction(from: everyDayMorning, to: everyDayEve) == .stricter,
              "every day 06:00–09:00 → 23:00–09:00: each morning still blocked (by the night before): stricter")
        let nine2five = RulePlan(kind: .schedule, start: TimeOfDay(9, 0), end: TimeOfDay(17, 0), days: weekdaysSet)
        var widerWin = nine2five; widerWin.start = TimeOfDay(8, 0); widerWin.end = TimeOfDay(18, 0)
        check(Change.direction(from: nine2five, to: widerWin) == .stricter, "a wider window: stricter")
        var laterWin = nine2five; laterWin.start = TimeOfDay(10, 0); laterWin.end = TimeOfDay(18, 0)
        check(Change.direction(from: nine2five, to: laterWin) == .looser, "a window moved later: looser")
        let overnight = RulePlan(kind: .schedule, start: TimeOfDay(22, 0), end: TimeOfDay(6, 0), days: weekdaysSet)
        var longerNightWin = overnight; longerNightWin.start = TimeOfDay(21, 0); longerNightWin.end = TimeOfDay(7, 0)
        check(Change.direction(from: overnight, to: longerNightWin) == .stricter, "a longer overnight window: stricter")
        var plusSundayWin = nine2five; plusSundayWin.days.insert(1)
        check(Change.direction(from: nine2five, to: plusSundayWin) == .stricter, "a day added: stricter")
        check(Change.weekMinutes(nine2five).count == 5 * 8 * 60, "weekday 9–5 blocks 40 hours a week")
        // a count restarted by an edit: use since the last mark counts as the most it can be (below the next real mark,
        // no more than the minutes since), rounded up; saving again with no time passed costs nothing
        check(LimitMath.carriedLevelUpward(level: 9, oldLimit: 240, newLimit: 225, minutesSinceProven: 23) == 10,
              "239 of 240 used, lowered to 225: the break is due now")
        check(LimitMath.carriedLevelUpward(level: 2, oldLimit: 20, newLimit: 15, minutesSinceProven: 1) == 4,
              "5 of 20 used (4 proven a minute ago), lowered to 15: 5 counted, 4 tenths")
        check(LimitMath.carriedLevelUpward(level: 7, oldLimit: 25, newLimit: 25, minutesSinceProven: 0) == 7,
              "same limit, no time since the mark: nothing added (no break after many saves)")
        check(LimitMath.carriedLevelUpward(level: 10, oldLimit: 25, newLimit: 30, minutesSinceProven: 5) == 10, "used up stays used up")
        var leak = false, stacks = false
        for old in [5, 10, 15, 20, 25, 30, 45, 60, 90, 120, 240, 480] {
            for lvl in 0...9 {
                let proven = Double(LimitMath.usedAtLeast(level: lvl, limit: old))
                var next = Double(old)
                for k in (lvl + 1)...10 where Double(k * old / 10) > proven { next = Double(k * old / 10); break }
                if LimitMath.carriedLevelUpward(level: lvl, oldLimit: old, newLimit: old, minutesSinceProven: 0) != lvl { stacks = true }
                for new in Swift.stride(from: 5, through: old, by: 5) {
                    // every real use between this mark and the next, with the least time since the mark it needs
                    for u in Swift.stride(from: proven, to: next, by: 0.25) {
                        let m = Int((u - proven).rounded(.up))
                        let lv = LimitMath.carriedLevelUpward(level: lvl, oldLimit: old, newLimit: new, minutesSinceProven: m)
                        let more = lv >= 10 ? 0 : Double(new - LimitMath.usedAtLeast(level: lv, limit: new))
                        if more > 0 && u + more > Double(new) + 1 { leak = true }          // beyond iOS's 1-minute steps
                    }
                }
            }
        }
        check(!leak, "no edited count (5–480 min, every mark and use) gives more than its new limit plus iOS's minute")
        check(!stacks, "saving again with no time passed never raises the mark")
        check(Change.weekMinutes(overnight).count == 5 * 8 * 60 && Change.weekMinutes(overnight).contains(6 * 24 * 60 + 3 * 60),
              "Friday's overnight window runs into Saturday")
        var relaxed = work; relaxed.strict = false
        check(Change.direction(from: work, to: relaxed) == .looser, "switching Strict lock off is looser")
        check(Change.direction(from: relaxed, to: work) == .stricter, "switching Strict lock on is stricter")

        // 1.0.2: stopping a block that isn't strict
        let five = date("2026-10-12 17:00", seoul)
        check(Status.of(work, now: monNoon, reachedAt: nil, stoppedUntil: five, calendar: seoul) == .stopped(until: five),
              "a stopped schedule stays off until its window ends")
        check(Status.of(work, now: date("2026-10-13 10:00", seoul), reachedAt: nil, stoppedUntil: five, calendar: seoul)
              == .running(until: date("2026-10-13 17:00", seoul)), "it runs again in the next window")
        check(Status.of(work, now: monNoon, reachedAt: nil, stoppedUntil: date("2026-10-12 13:00", seoul), calendar: seoul) == running,
              "a stop that ends before the block does not hide it")
        check(Status.of(shorts, now: monNoon, reachedAt: nil, breakUntil: breakEnd, stoppedUntil: breakEnd, calendar: seoul) == .stopped(until: breakEnd),
              "an ended break shows as stopped")
        check(!RuleStatus.stopped(until: five).isBlocking, "a stopped block doesn't block")

        // 1.0.2: older saved plans (no breakMinutes / strict) still load, as strict
        let old = #"{"name":"Social","kind":"limit","isOn":true,"start":{"hour":9,"minute":0},"end":{"hour":17,"minute":0},"days":[1,2,3,4,5,6,7],"limitMinutes":30}"#
        if let p = try? JSONDecoder().decode(RulePlan.self, from: Data(old.utf8)) {
            check(p.strict && p.breakMinutes == 10 && p.domains.isEmpty && p.limitMinutes == 30, "1.0.1 plan decodes as strict")
        } else { check(false, "1.0.1 plan decodes") }
        if let back = try? JSONDecoder().decode(RulePlan.self, from: JSONEncoder().encode(shorts)) {
            check(back == shorts, "time-out round-trips")
        } else { check(false, "time-out round-trips") }

        // 1.0.2: capacity — a time-out needs two monitors
        let limitPlan = RulePlan(name: "L", kind: .limit, limitMinutes: 30)
        check(Capacity.fits(Array(repeating: limitPlan, count: 18)), "18 limits fit")
        check(!Capacity.fits(Array(repeating: limitPlan, count: 19)), "19 don't")
        check(Capacity.fits(Array(repeating: shorts, count: 9)), "9 time-outs fit")
        check(!Capacity.fits(Array(repeating: shorts, count: 10)), "10 time-outs don't")
        var offShorts = shorts; offShorts.isOn = false
        check(Capacity.fits(Array(repeating: shorts, count: 9) + [offShorts]), "a switched-off time-out needs no monitor")
        check(!Capacity.fits(Array(repeating: limitPlan, count: 18) + [offShorts]), "but every block keeps a slot (18 max)")

        // 1.1: a block's own reset time
        let four = TimeOfDay(4, 0)
        check(TimeOfDay.midnight.minuteBefore == TimeOfDay(23, 59) && four.minuteBefore == TimeOfDay(3, 59), "minute before wraps")
        let tue2 = date("2026-10-13 02:00", seoul), tue5 = date("2026-10-13 05:00", seoul)
        check(Period.start(containing: tue2, resetAt: four, calendar: seoul) == date("2026-10-12 04:00", seoul), "2 AM belongs to the period that began at 4 AM yesterday")
        check(Period.end(after: tue2, resetAt: four, calendar: seoul) == date("2026-10-13 04:00", seoul), "…and ends at 4 AM today")
        check(Period.start(containing: tue5, resetAt: four, calendar: seoul) == date("2026-10-13 04:00", seoul), "5 AM is in today's period")
        check(Period.end(after: tue5, resetAt: four, calendar: seoul) == date("2026-10-14 04:00", seoul), "…which ends at 4 AM tomorrow")
        check(Period.start(containing: date("2026-10-13 04:00", seoul), resetAt: four, calendar: seoul) == date("2026-10-13 04:00", seoul), "the reset minute starts the new period")
        check(Period.weekday(containing: tue2, resetAt: four, calendar: seoul) == 2, "2 AM Tuesday counts as Monday")
        check(Period.start(containing: tue2, resetAt: .midnight, calendar: seoul) == date("2026-10-13 00:00", seoul)
              && Period.end(after: tue2, resetAt: .midnight, calendar: seoul) == date("2026-10-14 00:00", seoul), "midnight reset = the calendar day")
        let late = RulePlan(name: "Social", kind: .limit, days: [2], limitMinutes: 60, resetAt: four)   // Mondays only
        check(Status.of(late, now: tue2, reachedAt: nil, calendar: seoul) == .counting, "Monday's limit still counts at 2 AM Tuesday")
        check(Status.of(late, now: tue5, reachedAt: nil, calendar: seoul) == .resting, "…and rests after the 4 AM reset")
        let usedUpAt1 = date("2026-10-13 01:00", seoul)
        check(Status.of(late, now: tue2, reachedAt: usedUpAt1, calendar: seoul) == .reached(until: date("2026-10-13 04:00", seoul)),
              "used up at 1 AM locks until the 4 AM reset")
        var everyDay = late; everyDay.days = Set(1...7)
        check(Status.of(everyDay, now: tue5, reachedAt: usedUpAt1, calendar: seoul) == .counting, "after the reset it counts again")
        check(Status.of(everyDay, now: date("2026-10-12 23:00", seoul), reachedAt: date("2026-10-12 22:00", seoul), calendar: seoul)
              == .reached(until: date("2026-10-13 04:00", seoul)), "used up at 10 PM stays locked past midnight, until 4 AM")
        let lateTimeout = RulePlan(name: "Shorts", kind: .timeout, days: [2], limitMinutes: 20, breakMinutes: 10, resetAt: four)
        check(Status.of(lateTimeout, now: tue2, reachedAt: nil, calendar: seoul) == .counting, "a Monday time-out still counts at 2 AM Tuesday")
        check(Policy.access(status: .counting, lockInUntil: nil, now: tue2, calendar: seoul, nextReset: date("2026-10-13 04:00", seoul))
              == .stricterOnly(loosenFrom: date("2026-10-13 04:00", seoul)), "looser changes wait for the block's own reset")
        var resetLater = everyDay; resetLater.resetAt = TimeOfDay(6, 0)
        check(Change.direction(from: everyDay, to: resetLater) == .looser, "a new reset time waits for the next reset")
        if let p = try? JSONDecoder().decode(RulePlan.self, from: Data(old.utf8)) {
            check(p.resetAt == .midnight, "older saved plans reset at midnight")
        } else { check(false, "older plans decode") }
        if let back = try? JSONDecoder().decode(RulePlan.self, from: JSONEncoder().encode(late)) {
            check(back.resetAt == four, "reset time round-trips")
        } else { check(false, "reset time round-trips") }
        // daylight saving: a 2:30 AM reset on the night the clocks skip 2–3 AM still gives sane, increasing periods
        let nyc = calendar("America/New_York")
        let springNight = date("2026-03-08 01:30", nyc)
        let half2 = TimeOfDay(2, 30)
        let s0 = Period.start(containing: springNight, resetAt: half2, calendar: nyc)
        let e0 = Period.end(after: springNight, resetAt: half2, calendar: nyc)
        check(s0 <= springNight && e0 > springNight && e0.timeIntervalSince(s0) > 20 * 3600 && e0.timeIntervalSince(s0) < 26 * 3600,
              "spring-forward night: the period still contains now and lasts about a day")
        let after = Period.end(after: e0, resetAt: half2, calendar: nyc)
        check(after > e0, "the next reset after the skipped hour comes later")

        // 1.1 review fixes
        let ten = TimeOfDay(22, 0)
        let weekdaysLate = RulePlan(name: "Work apps", kind: .limit, days: [2, 3, 4, 5, 6], limitMinutes: 60, resetAt: ten)
        check(Status.of(weekdaysLate, now: date("2026-10-17 12:00", seoul), reachedAt: nil, calendar: seoul) == .resting,
              "a 10 PM reset: Saturday noon belongs to Saturday (not Friday)")
        check(Status.of(weekdaysLate, now: date("2026-10-12 12:00", seoul), reachedAt: nil, calendar: seoul) == .counting,
              "…and Monday noon to Monday")
        check(Period.weekday(containing: date("2026-10-16 23:00", seoul), resetAt: ten, calendar: seoul) == 7,
              "Friday 11 PM with a 10 PM reset counts as Saturday")
        // a lock-in holds a queued change: it must land on the block's own reset, not on the lock-in's midnight
        var heldLimit: [RuleRecord<[String]>] = [RuleRecord(plan: late, selection: [], pending: PendingChange(
            plan: everyDay, selection: nil, effectiveAt: date("2026-10-13 04:00", seoul)))]
        let lockEnd = date("2026-10-14 00:00", seoul)
        check(Pending.holdForLockIn(&heldLimit, lockInUntil: lockEnd, calendar: seoul), "a held change moves")
        check(heldLimit[0].pending?.effectiveAt == date("2026-10-14 04:00", seoul), "…to the first 4 AM reset after the lock-in")
        check(Pending.applyDue(&heldLimit, now: lockEnd, frozenUntil: nil).isEmpty, "nothing applies at the lock-in's midnight")
        check(Pending.applyDue(&heldLimit, now: date("2026-10-14 04:00", seoul), frozenUntil: nil).count == 1, "it applies at 4 AM")
        var heldMidnight: [RuleRecord<[String]>] = [RuleRecord(plan: RulePlan(name: "M", kind: .limit, limitMinutes: 30), selection: [],
            pending: PendingChange(plan: RulePlan(name: "M", kind: .limit, limitMinutes: 60), selection: nil, effectiveAt: date("2026-10-13 00:00", seoul)))]
        Pending.holdForLockIn(&heldMidnight, lockInUntil: lockEnd, calendar: seoul)
        check(heldMidnight[0].pending?.effectiveAt == lockEnd, "a midnight block's change still lands when the lock-in ends")
        check(Pending.effectiveDate(date("2026-10-13 04:00", seoul), plan: late, lockInUntil: lockEnd, now: date("2026-10-12 12:00", seoul), calendar: seoul)
              == date("2026-10-14 04:00", seoul), "the app shows the real date")

        // 1.1.0 (10): turning Strict lock off frees each block at its own time, never at a shared midnight
        let monday3pm = date("2026-10-12 15:00", seoul)
        let reset4 = date("2026-10-13 04:00", seoul)
        check(StrictHold.until(late, status: .counting, now: monday3pm, calendar: seoul) == reset4,
              "a counting limit stays strict until its own 4 AM reset")
        check(StrictHold.until(late, status: .reached(until: reset4), now: monday3pm, calendar: seoul) == reset4, "…and a used-up one")
        check(StrictHold.until(late, status: .counting, now: date("2026-10-13 02:00", seoul), calendar: seoul) == reset4,
              "switched off at 2 AM: free at 4 AM the same night, not a day later")
        let midnightLimit = RulePlan(name: "M", kind: .limit, limitMinutes: 30)
        check(StrictHold.until(midnightLimit, status: .counting, now: monday3pm, calendar: seoul) == date("2026-10-13 00:00", seoul),
              "a limit that resets at midnight: midnight")
        check(StrictHold.until(work, status: .running(until: date("2026-10-12 17:00", seoul)), now: monday3pm, calendar: seoul)
              == date("2026-10-12 17:00", seoul), "a running schedule stays strict until its window ends")
        check(StrictHold.until(work, status: .waiting(next: date("2026-10-13 09:00", seoul)), now: date("2026-10-12 18:00", seoul), calendar: seoul) == nil,
              "a schedule between windows is free at once")
        check(StrictHold.until(late, status: .resting, now: date("2026-10-14 12:00", seoul), calendar: seoul) == nil,
              "a limit on a day it doesn't count is free at once")
        check(StrictHold.until(late, status: .stopped(until: reset4), now: monday3pm, calendar: seoul) == nil, "a block stopped by hand holds nothing")
        var offLimit = late; offLimit.isOn = false
        check(StrictHold.until(offLimit, status: .off, now: monday3pm, calendar: seoul) == nil, "a block that's switched off holds nothing")
        var looseLimit = late; looseLimit.strict = false
        check(StrictHold.until(looseLimit, status: .counting, now: monday3pm, calendar: seoul) == nil, "a block without Strict lock holds nothing")
        let breaks = RulePlan(name: "Shorts", kind: .timeout, limitMinutes: 30, breakMinutes: 30, resetAt: four)
        check(StrictHold.until(breaks, status: .counting, now: monday3pm, calendar: seoul) == reset4, "a counting time-out: until its reset")
        check(StrictHold.until(breaks, status: .onBreak(until: date("2026-10-12 15:20", seoul)), now: monday3pm, calendar: seoul) == reset4,
              "a time-out on a break: until its reset")
        check(StrictHold.until(breaks, status: .onBreak(until: date("2026-10-13 04:20", seoul)), now: date("2026-10-13 03:55", seoul), calendar: seoul)
              == date("2026-10-13 04:20", seoul), "a break that runs past the reset: until the break ends")
        let sleepHours = RulePlan(name: "Sleep", kind: .schedule, start: TimeOfDay(22, 0), end: TimeOfDay(7, 0))
        check(StrictHold.until(sleepHours, status: .running(until: date("2026-10-13 07:00", seoul)), now: date("2026-10-12 23:00", seoul), calendar: seoul)
              == date("2026-10-13 07:00", seoul), "an overnight schedule: until 7 AM, past midnight")

        // 1.1.0: place blocks
        let library = PlaceSpot(latitude: 37.5665, longitude: 126.9780, radius: 150, name: "Library")
        let atLibrary = RulePlan(name: "Library", kind: .place, days: [2, 3, 4, 5, 6], places: [library], untilLeave: true)
        var timed = atLibrary; timed.untilLeave = false; timed.placeMinutes = 120
        check(!RuleKind.place.countsUse, "a place block doesn't count use")
        check(Validate.problems(atLibrary, appCount: 1, hasSelection: true).isEmpty, "a place block with a place is valid")
        var noSpot = atLibrary; noSpot.places = []
        check(Validate.problems(noSpot, appCount: 1, hasSelection: true).contains(.noPlace), "a place block needs a place")
        var smallCircle = atLibrary; smallCircle.places[0].radius = 50
        check(Validate.problems(smallCircle, appCount: 1, hasSelection: true).contains(.limitOutOfRange), "a 50 m circle is too small")
        var tooLong = timed; tooLong.placeMinutes = 13 * 60
        check(Validate.problems(tooLong, appCount: 1, hasSelection: true).contains(.limitOutOfRange), "13 h is too long")
        let monday9 = date("2026-10-12 09:00", seoul)
        check(Status.of(atLibrary, now: monday9, reachedAt: nil, visit: nil, calendar: seoul) == .away, "no visit: away")
        var lv = PlaceRules.update(nil, plan: atLibrary, inside: true, now: monday9, calendar: seoul)
        check(lv.started == monday9 && lv.ends == nil, "arriving on a selected day starts it, until you leave")
        let safety = monday9.addingTimeInterval(12 * 3600)
        check(Status.of(atLibrary, now: monday9.addingTimeInterval(3 * 3600), reachedAt: nil, visit: lv, calendar: seoul) == .atPlace(latest: safety),
              "it runs while you're there")
        check(Policy.access(status: .atPlace(latest: safety), lockInUntil: nil, strict: true, now: monday9, calendar: seoul)
              == .locked(until: safety, reason: .atPlace), "a strict place block is read-only until you leave")
        check(Policy.access(status: .atPlace(latest: safety), lockInUntil: nil, strict: false, now: monday9, calendar: seoul) == .free,
              "one without Strict lock can be stopped")
        check(Status.of(atLibrary, now: safety.addingTimeInterval(1), reachedAt: nil, visit: lv, calendar: seoul) == .away,
              "a block that ends when you leave ends after 12 hours at the latest")
        check(PlaceRules.latestEnd(lv, now: monday9) == safety, "its latest end is the safety end")
        check(PlaceRules.update(lv, plan: atLibrary, inside: true, now: monday9.addingTimeInterval(60), calendar: seoul) == lv,
              "a repeated 'inside' changes nothing")
        let leftAt = monday9.addingTimeInterval(2 * 3600)
        lv = PlaceRules.update(lv, plan: atLibrary, inside: false, now: leftAt, calendar: seoul)
        check(lv.ends == leftAt && Status.of(atLibrary, now: leftAt.addingTimeInterval(1), reachedAt: nil, visit: lv, calendar: seoul) == .away,
              "leaving ends it")
        let back = leftAt.addingTimeInterval(3600)
        lv = PlaceRules.update(lv, plan: atLibrary, inside: true, now: back, calendar: seoul)
        check(lv.started == back && lv.ends == nil, "coming back starts a new one")
        let sunday = date("2026-10-18 10:00", seoul)
        let sv = PlaceRules.update(nil, plan: atLibrary, inside: true, now: sunday, calendar: seoul)
        check(sv.started == nil && Status.of(atLibrary, now: sunday, reachedAt: nil, visit: sv, calendar: seoul) == .away,
              "arriving on a day it isn't set for doesn't start it")
        var tv = PlaceRules.update(nil, plan: timed, inside: true, now: monday9, calendar: seoul)
        let twoHours = monday9.addingTimeInterval(7200)
        check(tv.ends == twoHours, "'after 2 h' ends two hours after arriving")
        tv = PlaceRules.update(tv, plan: timed, inside: false, now: monday9.addingTimeInterval(1800), calendar: seoul)
        check(Status.of(timed, now: monday9.addingTimeInterval(1801), reachedAt: nil, visit: tv, calendar: seoul) == .running(until: twoHours),
              "leaving early doesn't end a block set to a time")
        tv = PlaceRules.update(tv, plan: timed, inside: true, now: monday9.addingTimeInterval(3600), calendar: seoul)
        check(tv.started == monday9 && tv.ends == twoHours, "coming back while it still runs doesn't restart it")
        let stillThere = PlaceRules.update(PlaceRules.update(nil, plan: timed, inside: true, now: monday9, calendar: seoul),
                                           plan: timed, inside: true, now: twoHours.addingTimeInterval(600), calendar: seoul)
        check(Status.of(timed, now: twoHours.addingTimeInterval(600), reachedAt: nil, visit: stillThere, calendar: seoul) == .away,
              "after its time it's over for this visit, even if you stay")
        let stopped = PlaceRules.stop(PlaceRules.update(nil, plan: atLibrary, inside: true, now: monday9, calendar: seoul), now: monday9.addingTimeInterval(60))
        check(Status.of(atLibrary, now: monday9.addingTimeInterval(61), reachedAt: nil, visit: stopped, calendar: seoul) == .away,
              "stopped by hand: over for this visit")
        check(StrictHold.until(atLibrary, status: .atPlace(latest: safety), now: monday9, calendar: seoul) == safety,
              "Strict lock off: a running place block stays strict until you leave (12 h at most)")
        check(StrictHold.until(timed, status: .running(until: twoHours), now: monday9, calendar: seoul) == twoHours,
              "…or until its set time ends")
        check(StrictHold.until(atLibrary, status: .away, now: monday9, calendar: seoul) == nil, "an idle place block holds nothing")
        var otherSpot = atLibrary; otherSpot.places[0].latitude += 0.01
        check(PlaceRules.restartsVisit(from: atLibrary, to: otherSpot) && !PlaceRules.restartsVisit(from: atLibrary, to: atLibrary),
              "moving the place starts a new visit")
        check(Change.direction(from: atLibrary, to: otherSpot) == .looser, "another place counts as looser")
        check(Capacity.activities(for: [atLibrary, timed]) == 2, "a place block takes one monitor (its end)")
        if let data = try? JSONEncoder().encode(RulePlan(name: "Old", kind: .limit)),
           var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            json.removeValue(forKey: "places"); json.removeValue(forKey: "untilLeave"); json.removeValue(forKey: "placeMinutes")
            let old = try? JSONDecoder().decode(RulePlan.self, from: JSONSerialization.data(withJSONObject: json))
            check(old?.untilLeave == true && old?.placeMinutes == 60 && old?.places == [], "blocks saved before Places still load")
            json["place"] = ["latitude": 1.0, "longitude": 2.0, "radius": 150.0, "name": "Old spot"]
            let single = try? JSONDecoder().decode(RulePlan.self, from: JSONSerialization.data(withJSONObject: json))
            check(single?.places.first?.name == "Old spot" && single?.places.count == 1, "an early 1.2 block's single place loads as a list")
        } else { check(false, "fixture: encode a plan") }
        // several places in one block: there while inside any; leaving the last one ends it
        let cafe = PlaceSpot(latitude: 37.5600, longitude: 126.9400, radius: 150, name: "Cafe")
        let twoSpots = RulePlan(name: "Study spots", kind: .place, days: Set(1...7), places: [library, cafe], untilLeave: true)
        var mv = PlaceRules.update(nil, plan: twoSpots, spot: 0, inside: true, now: monday9, calendar: seoul)
        check(mv.started == monday9 && mv.spots == [0], "arriving at either place starts it")
        mv = PlaceRules.update(mv, plan: twoSpots, spot: 1, inside: true, now: monday9.addingTimeInterval(60), calendar: seoul)
        check(mv.started == monday9 && mv.spots == [0, 1], "reaching the second place (overlapping) doesn't restart it")
        mv = PlaceRules.update(mv, plan: twoSpots, spot: 0, inside: false, now: monday9.addingTimeInterval(120), calendar: seoul)
        check(mv.ends == nil && Status.of(twoSpots, now: monday9.addingTimeInterval(121), reachedAt: nil, visit: mv, calendar: seoul) == .atPlace(latest: monday9.addingTimeInterval(12 * 3600)),
              "leaving one while still at the other keeps it running")
        mv = PlaceRules.update(mv, plan: twoSpots, spot: 1, inside: false, now: monday9.addingTimeInterval(180), calendar: seoul)
        check(mv.ends == monday9.addingTimeInterval(180) && mv.spots.isEmpty, "leaving the last place ends it")
        let legacy = PlaceVisit(inside: true, started: monday9)          // saved before places were told apart
        let left = PlaceRules.update(legacy, plan: twoSpots, spot: 0, inside: false, now: monday9.addingTimeInterval(300), calendar: seoul)
        check(left.ends == monday9.addingTimeInterval(300), "an older visit still ends when you leave")
        // a missed exit (location off, a restart): the next real arrival starts a new block
        var missed = PlaceRules.update(nil, plan: twoSpots, spot: 0, inside: true, now: monday9, calendar: seoul)
        missed = PlaceRules.stop(missed, now: monday9.addingTimeInterval(60))!           // over for that visit
        let nextDay = monday9.addingTimeInterval(24 * 3600)
        let again = PlaceRules.update(missed, plan: twoSpots, spot: 0, inside: true, entered: true, now: nextDay, calendar: seoul)
        check(again.started == nextDay && again.spots == [0], "arriving again after a missed exit starts it")
        let answer = PlaceRules.update(missed, plan: twoSpots, spot: 0, inside: true, now: nextDay, calendar: seoul)
        check(answer.started == missed.started, "a plain 'you're inside' answer doesn't")
        var tooMany = twoSpots; tooMany.places = Array(repeating: library, count: 21)
        check(Validate.problems(tooMany, appCount: 1, hasSelection: true).contains(.tooManyPlaces), "iOS watches at most 20 places")

        // Before the first unlock after a restart the shared data can't be read: the saved state loads as never set
        // up. Nothing changes it or writes it back — only the app, setting itself up while unlocked, writes one that
        // isn't set up.
        struct Saved: Equatable { var setUp = false; var blocks: [String] = [] }
        let real = Saved(setUp: true, blocks: ["Study", "Sleep"])
        var disk: Saved? = real
        var locked = true
        var writes = 0, runs = 0
        let load: () -> Saved = { locked ? Saved() : (disk ?? Saved()) }
        let save: (Saved) -> Void = { disk = $0; writes += 1 }
        var got = SavedState.update(load: load, save: save, isSetUp: \.setUp, settingUp: false) { runs += 1; $0.blocks = [] }
        check(writes == 0 && runs == 0 && disk == real && got == Saved(),
              "before the first unlock: an extension changes and writes nothing; the saved blocks stay")
        got = SavedState.update(load: load, save: save, isSetUp: \.setUp, settingUp: false) { runs += 1; $0.setUp = true }
        check(writes == 0 && runs == 0 && disk == real, "…not even a change that would mark it set up")
        locked = false
        got = SavedState.update(load: load, save: save, isSetUp: \.setUp, settingUp: false) { runs += 1; $0.blocks.append("Gym") }
        check(writes == 1 && runs == 1 && got.blocks == ["Study", "Sleep", "Gym"] && disk == got, "once unlocked: written as usual")
        // a fresh install: nothing saved yet
        disk = nil; writes = 0
        got = SavedState.update(load: load, save: save, isSetUp: \.setUp, settingUp: false) { $0.blocks = ["x"] }
        check(writes == 0 && disk == nil, "an extension never writes a state that isn't set up")
        got = SavedState.update(load: load, save: save, isSetUp: \.setUp, settingUp: true) { $0.blocks = [] }
        check(writes == 1 && disk == Saved(), "the app setting itself up may write before setup is done (e.g. heads-ups off)")
        got = SavedState.update(load: load, save: save, isSetUp: \.setUp, settingUp: true) { $0.setUp = true }
        check(writes == 2 && disk?.setUp == true && got.setUp, "finishing setup is saved")
        got = SavedState.update(load: load, save: save, isSetUp: \.setUp, settingUp: false) { $0.blocks = ["Study"] }
        check(writes == 3 && disk?.blocks == ["Study"], "after setup everything writes as usual")
        // the app's "may I set up?" reads a file: it's only asked when the loaded state isn't set up
        var asked = 0
        got = SavedState.update(load: load, save: save, isSetUp: \.setUp, settingUp: { asked += 1; return false }()) { $0.blocks = [] }
        check(asked == 0 && writes == 4, "a set-up state never asks")
        disk = Saved()
        got = SavedState.update(load: load, save: save, isSetUp: \.setUp, settingUp: { asked += 1; return false }()) { $0.blocks = ["y"] }
        check(asked == 1 && writes == 4 && disk == Saved(), "a state that isn't set up asks, and a no writes nothing")

        // 1.1.2: adding apps or websites applies at any time (Change.onlyAdds) — nothing else does while a block is locked
        do {
            let lim = RulePlan(name: "Social", kind: .limit, limitMinutes: 45, domains: ["reddit.com"])
            var more = lim; more.domains.append("x.com")
            check(Change.onlyAdds(from: lim, to: lim, selectionLost: false, selectionGained: true), "only more apps: an addition")
            check(Change.onlyAdds(from: lim, to: more, selectionLost: false, selectionGained: false), "only a new website: an addition")
            check(!Change.onlyAdds(from: lim, to: lim, selectionLost: false, selectionGained: false), "nothing new: not an addition")
            check(!Change.onlyAdds(from: lim, to: more, selectionLost: true, selectionGained: true), "an app taken out: not an addition")
            var fewerSites = lim; fewerSites.domains = []
            check(!Change.onlyAdds(from: lim, to: fewerSites, selectionLost: false, selectionGained: true), "a website taken out: no")
            var stricterToo = more; stricterToo.limitMinutes = 30
            check(!Change.onlyAdds(from: lim, to: stricterToo, selectionLost: false, selectionGained: true),
                  "anything else changed too: not an addition (even a stricter limit)")
            var renamed = lim; renamed.name = "Feeds"
            check(!Change.onlyAdds(from: lim, to: renamed, selectionLost: false, selectionGained: true), "a new name: no")
            var reordered = more; reordered.domains = ["x.com", "reddit.com"]
            check(Change.onlyAdds(from: lim, to: reordered, selectionLost: false, selectionGained: false), "website order doesn't matter")
            check(Change.direction(from: lim, to: more, selectionLost: false, selectionGained: true) == .stricter, "an addition is stricter")
            let place = RulePlan(kind: .place, places: [PlaceSpot(latitude: 37.5, longitude: 127.0, name: "Library")])
            var otherPlace = place; otherPlace.places = [PlaceSpot(latitude: 37.6, longitude: 127.0, name: "Gym")]
            check(!Change.onlyAdds(from: place, to: otherPlace, selectionLost: false, selectionGained: true), "another place: not an addition")
        }
        // Capacity keeps room for saved blocks this version can't read
        let limits17 = Array(repeating: RulePlan(kind: .limit), count: 17)
        check(Capacity.fits(limits17), "17 limits fit")
        check(!Capacity.fits(limits17, reserved: 1), "…not with an unreadable block kept")
        check(!Capacity.fits(Array(repeating: RulePlan(kind: .limit), count: 15), reserved: 2), "an unreadable block may need two monitors")
        check(Capacity.fits(Array(repeating: RulePlan(kind: .limit), count: 14), reserved: 2), "14 limits + 2 kept fit")

        // A count registered again mid-way keeps the use already proven (time-outs, limits counting from registration)
        check(LimitMath.carried(level: 6, oldLimit: 25, selectionLost: false, startsOver: false) == 15, "6 tenths of 25 min keep 15 min")
        check(LimitMath.carried(level: 6, oldLimit: 25, selectionLost: true, startsOver: false) == 0, "an app taken out: nothing kept")
        check(LimitMath.carried(level: 6, oldLimit: 25, selectionLost: false, startsOver: true) == 0, "a new period: nothing kept")
        let rest = LimitMath.thresholds(limit: 25, credit: 15)
        check(rest.map(\.tenth) == [7, 8, 9, 10] && rest.map(\.minutes) == [2, 5, 7, 10],
              "15 of 25 min used, an app added: the break comes after the 10 minutes left, not a fresh 25")
        let fiveMinute = LimitMath.thresholds(limit: 5)
        check(fiveMinute.map(\.minutes) == [1, 2, 3, 4, 5] && fiveMinute.last?.tenth == 10, "a 5-minute time-out: whole-minute steps, the break at 5")
        // the same limit keeps its mark exactly: no time handed out again with each app added (verifier, 1.1.2)
        for limit in [5, 15, 25, 35, 45, 55, 75, 105, 240] {
            for level in 0...9 {
                var l = level
                for _ in 0..<5 { l = LimitMath.carriedLevel(level: l, oldLimit: limit, newLimit: limit, selectionLost: false, startsOver: false) }
                check(l == level, "\(limit) min at \(level) tenths keeps \(level) after five additions")
            }
        }
        check(LimitMath.carriedLevel(level: 7, oldLimit: 25, newLimit: 20, selectionLost: false, startsOver: false) == 8,
              "25 → 20 min with 17 min proven: 8 tenths in")
        check(LimitMath.carriedLevel(level: 7, oldLimit: 25, newLimit: 25, selectionLost: true, startsOver: false) == 0, "an app taken out: from zero")
        check(LimitMath.carriedLevel(level: 7, oldLimit: 25, newLimit: 25, selectionLost: false, startsOver: true) == 0, "a new period: from zero")
        check(LimitMath.carriedLevel(level: 6, oldLimit: 25, newLimit: 10, selectionLost: false, startsOver: false) == 10,
              "made shorter than the 15 min proven: used up (a time-out's break starts now)")
        check(LimitMath.level(forUsed: 15, limit: 10) == 10, "made shorter than the use so far: due now")
        check(LimitMath.level(forUsed: 15, limit: 20) == 7, "made 20 min with 15 used: 7 tenths in")
        let afternoon = date("2026-10-12 15:00", seoul)
        let todayStart = Period.start(containing: afternoon, resetAt: .midnight, calendar: seoul)
        check(Counting.creditHolds(creditDay: todayStart, resetAt: .midnight, now: afternoon, calendar: seoul), "a credit holds the day it was given")
        check(!Counting.creditHolds(creditDay: todayStart, resetAt: .midnight, now: date("2026-10-13 00:30", seoul), calendar: seoul),
              "…never after the reset")
        check(!Counting.creditHolds(creditDay: nil, resetAt: .midnight, now: afternoon, calendar: seoul), "no credit day: no credit")
        let fourAM = TimeOfDay(4, 0)
        check(Counting.creditHolds(creditDay: Period.start(containing: afternoon, resetAt: fourAM, calendar: seoul), resetAt: fourAM,
                                   now: date("2026-10-13 03:30", seoul), calendar: seoul), "a 4 AM reset: 3:30 the next night is the same period")

        // a time-out registered by 1.1.1 or earlier reports only its break: an edit can't credit tenths it never got
        // (Opus refute check, 2026-12-03: an app added after the update handed out 10 of 20 minutes)
        check(LimitMath.carriedLevelUpward(level: 0, oldLimit: 20, newLimit: 20, minutesSinceProven: 310) == 1,
              "with tenths, nothing proven: up to the next tenth (2 of 20 min)")
        check(LimitMath.carriedLevelUpward(level: 0, oldLimit: 20, newLimit: 20, minutesSinceProven: 310, everyTenth: false) == 10,
              "break event only, 310 min since its count began: it may all be used, the break is due")
        check(LimitMath.carriedLevelUpward(level: 0, oldLimit: 20, newLimit: 20, minutesSinceProven: 7, everyTenth: false) == 4,
              "break event only, 7 min since its count began: at most 7 used (4 tenths, rounded up)")
        check(LimitMath.carriedLevelUpward(level: 0, oldLimit: 20, newLimit: 15, minutesSinceProven: 12, everyTenth: false) == 8,
              "use made 20 → 15 min, 12 min since its count began: 8 tenths of 15")
        for minutes in 0...40 {
            for new in [5, 10, 15, 20] {
                let lvl = LimitMath.carriedLevelUpward(level: 0, oldLimit: 20, newLimit: new, minutesSinceProven: minutes, everyTenth: false)
                // what the new count still allows never exceeds what the old one could have left (20 − the most used)
                let leftNew = new - LimitMath.usedAtLeast(level: lvl, limit: new)
                let leftOld = 20 - min(20, minutes)
                check(lvl >= 10 || leftNew <= leftOld, "break event only, \(minutes) min, 20 → \(new) min: \(leftNew) left, at most \(leftOld)")
            }
        }

        // a stricter change an older version left waiting, together with a stricter edit made during a lock-in
        let waitingTimeout = RulePlan(kind: .timeout, limitMinutes: 15, breakMinutes: 10)
        let editedTimeout = RulePlan(kind: .timeout, limitMinutes: 20, breakMinutes: 15)
        check(Change.strictest(waitingTimeout, editedTimeout).map { ($0.limitMinutes, $0.breakMinutes) } ?? (0, 0) == (15, 15),
              "15/10 waiting with 20/15 edited: 15 of use, a 15-minute break")
        var waitingDays = RulePlan(kind: .limit, days: [2, 3, 4], limitMinutes: 30, domains: ["a.example"], strict: false)
        waitingDays.isOn = true
        let editedDays = RulePlan(kind: .limit, days: [2, 3, 5], limitMinutes: 45, domains: ["b.example"], strict: true)
        if let both = Change.strictest(waitingDays, editedDays) {
            check(both.days == [2, 3, 4, 5] && both.limitMinutes == 30 && both.strict && both.domains == ["b.example", "a.example"],
                  "limits: every day of both, the lower limit, both websites, Strict lock: \(both)")
            check(Change.direction(from: editedDays, to: both) != .looser && Change.direction(from: waitingDays, to: both) != .looser,
                  "the combination is no looser than either")
        } else { check(false, "two limits combine") }
        check(Change.strictest(waitingTimeout, RulePlan(kind: .limit)) == nil, "different kinds don't combine")
        check(Change.strictest(RulePlan(kind: .limit, resetAt: TimeOfDay(4, 0)), RulePlan(kind: .limit)) == nil,
              "different reset times don't combine")
        check(Change.strictest(RulePlan(kind: .schedule), RulePlan(kind: .schedule)) == nil, "schedules don't combine")

        UpgradeFixtureTests.run()

        // MARK: screen time for the widgets (UsageSteps, UsageLog, the tracker's monitor)
        check(UsageSteps.all.count == 192 && UsageSteps.all.first == 5 && UsageSteps.all.last == 960, "192 steps of 5 min, up to 16 h")
        check(UsageSteps.parse(UsageSteps.eventName(135, registration: 3)).map { [$0.registration, $0.minutes] } == [3, 135]
              && UsageSteps.parse("limit") == nil && UsageSteps.parse("u.135") == nil && UsageSteps.parse("u3.x") == nil,
              "step names carry their registration and round-trip; a rule's events (and unnumbered names) aren't steps")
        var usage = UsageLog()
        let registered = date("2026-10-13 14:00", seoul)                                  // a Tuesday
        usage.begin(since: registered)
        check(!usage.record(minutes: 60, since: registered, now: registered.addingTimeInterval(5)),
              "an hour of use 5 s after registering is refused (iOS reports thresholds early)")
        check(usage.record(minutes: 5, since: registered, now: registered.addingTimeInterval(6 * 60)), "5 min of use 6 min in: kept")
        check(usage.record(minutes: 10, since: registered, now: registered.addingTimeInterval(20 * 60)), "10 min 20 min in: kept")
        check(!usage.record(minutes: 30, since: registered, now: registered.addingTimeInterval(25 * 60)), "30 min of use 25 min in: refused")
        check(usage.countingNowSince == registered, "counting now since 14:00")
        let registeredAgain = date("2026-10-13 16:00", seoul)                                     // registered again: counts afresh
        usage.begin(since: registeredAgain)
        check(usage.spans.count == 1 && usage.countingNowSince == registered, "registered again while counting: one span goes on")
        usage.record(minutes: 5, since: registeredAgain, now: registeredAgain.addingTimeInterval(10 * 60))
        check(usage.minutes(on: registered, calendar: seoul) == 15, "a day is the sum of its segments (10 + 5)")
        check(usage.minutes(on: registered, by: date("2026-10-13 15:00", seoul), calendar: seoul) == 10, "by 15:00: only the first segment's 10")
        check(usage.countingSince(registered, calendar: seoul) == registered, "Tuesday counted from 14:00")
        check(usage.today(date("2026-10-13 15:00", seoul), calendar: seoul).before == nil, "Monday wasn't counted: nothing to compare")
        usage.record(minutes: 5, since: date("2026-10-14 00:00", seoul), now: date("2026-10-14 09:00", seoul))
        let wednesday = usage.today(date("2026-10-14 15:30", seoul), calendar: seoul)
        check(wednesday.now == 5 && wednesday.before == nil,
              "Wednesday against a Tuesday counted only from 14:00: no comparison (uncounted isn't no use): \(wednesday)")
        let thursday = usage.today(date("2026-10-15 15:30", seoul), calendar: seoul)
        check(thursday.now == 0 && thursday.before == 5, "Thursday, nothing used yet, against Wednesday by 15:30 (5): \(thursday)")
        check(usage.countingSince(date("2026-10-15 12:00", seoul), calendar: seoul) == date("2026-10-15 00:00", seoul),
              "a day with no use at all is still counted from midnight")
        let friday = usage.today(date("2026-10-16 10:00", seoul), calendar: seoul)
        check(friday.now == 0 && friday.before == 0, "Friday against Thursday, counted all day with no use: 0 against 0: \(friday)")
        usage.end(at: date("2026-10-16 12:00", seoul))                                    // paused Friday noon
        check(usage.today(date("2026-10-16 15:00", seoul), calendar: seoul).before == nil && usage.countingNowSince == nil,
              "paused today: no comparison, not counting now")
        check(usage.countingSince(date("2026-10-17 12:00", seoul), calendar: seoul) == nil, "paused all Saturday: not counted")
        usage.begin(since: date("2026-10-18 09:00", seoul))                               // room again Sunday 9:00
        check(usage.spans.count == 2 && usage.countingSince(date("2026-10-18 12:00", seoul), calendar: seoul) == date("2026-10-18 09:00", seoul)
              && usage.countingNowSince == date("2026-10-18 09:00", seoul),
              "counting again from Sunday 9:00: \(usage.spans.count) spans")
        check(usage.segments.allSatisfy { !$0.steps.isEmpty }, "a registration alone makes no segment (only steps do)")
        usage.end(at: date("2026-10-18 09:00", seoul).addingTimeInterval(-60))            // an end before the start is clamped
        check(usage.spans.last?.end == date("2026-10-18 09:00", seoul), "an end is never before its span's start")
        usage.prune(before: date("2026-10-14 00:00", seoul))
        check(usage.countingSince(registered, calendar: seoul) == nil && usage.minutes(on: date("2026-10-14 10:00", seoul), calendar: seoul) == 5
              && usage.countingSince(date("2026-10-14 10:00", seoul), calendar: seoul) == date("2026-10-14 00:00", seoul),
              "pruning forgets earlier days only")
        let unspanned = try? JSONDecoder().decode(UsageLog.self, from: Data(#"{"segments":[]}"#.utf8))
        check(unspanned != nil && unspanned?.spans.isEmpty == true, "a log saved without spans still reads")

        // weeks: turned on mid-week (Wednesday 10:00), 30 min every day after
        var weeks = UsageLog()
        let on = date("2026-10-14 10:00", seoul)
        weeks.begin(since: on)
        for d in 14...31 {
            let midnight = date("2026-10-\(d) 00:00", seoul)
            weeks.record(minutes: 30, since: d == 14 ? on : midnight, now: date("2026-10-\(d) 10:41", seoul))
        }
        let second = date("2026-10-20 15:00", seoul), third = date("2026-10-27 15:00", seoul)
        let secondIndex = seoul.dateComponents([.day], from: seoul.dateInterval(of: .weekOfYear, for: second)!.start, to: seoul.startOfDay(for: second)).day!
        let w2 = weeks.week(second, calendar: seoul)
        check(w2.total.now == 30 * (secondIndex + 1) && w2.total.before == nil,
              "the second week against one counted only from Wednesday: no comparison: \(w2.total)")
        check(w2.lastDays.compactMap { $0 }.count >= 4 && w2.lastDays.compactMap { $0 }.allSatisfy { $0 == 30 },
              "last week's counted days still show: \(w2.lastDays)")
        let w3 = weeks.week(third, calendar: seoul)
        check(w3.total.before == w3.total.now && w3.total.now == 30 * (secondIndex + 1),
              "the third week against the second, both counted from their start, by the same point: \(w3.total)")
        check(w3.days.compactMap { $0 }.count == secondIndex + 1 && w3.lastDays.allSatisfy { $0 == 30 }, "per day: \(w3.days) / \(w3.lastDays)")
        let firstWeek = weeks.week(date("2026-10-15 15:00", seoul), calendar: seoul)
        check(firstWeek.total.before == nil && firstWeek.lastDays.allSatisfy { $0 == nil }, "the first week: nothing before it")

        let seventeen = Array(repeating: RulePlan(kind: .schedule), count: 17)
        check(Capacity.fits(seventeen + [RulePlan(kind: .schedule)]) && !Capacity.fits(seventeen + [RulePlan(kind: .schedule)], tracker: true),
              "18 blocks fit, but only 17 while the screen-time tracker keeps a monitor")
        check(Capacity.maxBlocks(tracker: true) == 17 && Capacity.maxBlocks(tracker: false) == 18, "max blocks 17 with the tracker, 18 without")
        var tighter = RuleRecord<CoreJSON>(plan: RulePlan(kind: .limit), selection: .null)
        tighter.pending = PendingChange(plan: RulePlan(kind: .timeout), selection: nil, effectiveAt: date("2026-10-15 00:00", seoul))
        var looser = RuleRecord<CoreJSON>(plan: RulePlan(kind: .timeout), selection: .null)
        looser.pending = PendingChange(plan: RulePlan(kind: .schedule), selection: nil, effectiveAt: date("2026-10-15 00:00", seoul))
        check(Capacity.plans([tighter, looser]).map(\.kind) == [.timeout, .timeout],
              "a change waiting for its reset counts if it needs more monitors, never if it needs fewer")
        check(!Capacity.fits(Capacity.plans(Array(repeating: tighter, count: 1)) + Array(repeating: RulePlan(kind: .schedule), count: 16), tracker: true)
              && Capacity.fits(Array(repeating: RulePlan(kind: .schedule), count: 17), tracker: true),
              "16 schedules and a limit turning into a time-out leave no room for the tracker")

        print(failures == 0 ? "OK — \(checks) checks passed" : "\(failures) of \(checks) checks FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}

// MARK: - Upgrades: what released versions saved (Tests/Fixtures/upgrade, made-up apps and places)

/// Any JSON value, kept as it was (the tests' stand-in for Apple's opaque app selection).
enum CoreJSON: Codable, Equatable {
    case null, bool(Bool), number(Double), string(String), array([CoreJSON]), object([String: CoreJSON])
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([CoreJSON].self) { self = .array(a) }
        else { self = .object(try c.decode([String: CoreJSON].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

/// Each released version's saved blocks, read with today's Core: every field as it was written (fields it didn't have
/// come back as the defaults it assumed), and every block's status at the moment of the update the same as that version
/// showed (the fixtures record it). The scenario harness checks the rest on the simulated iPhone (Tests/Harness/
/// Upgrades.swift); fixtures: tools/make_upgrade_fixtures.py.
enum UpgradeFixtureTests {
    typealias Record = RuleRecord<CoreJSON>

    static func run() {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/upgrade")
        let versions = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
        check(versions.count >= 4, "upgrade fixtures for every released version (found \(versions))")
        var files = 0
        for v in versions {
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent(v).path)) ?? [])
                .filter { $0.hasSuffix(".json") }.sorted()
            for name in names {
                files += 1
                guard let data = try? Data(contentsOf: dir.appendingPathComponent(v).appendingPathComponent(name)),
                      let fx = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    check(false, "\(v)/\(name) readable"); continue
                }
                fixture(fx, tag: "\(v)/\(name.dropLast(5))")
            }
        }
        check(files >= 30, "upgrade fixtures: \(files) read")
    }

    static func fixture(_ fx: [String: Any], tag: String) {
        let defaults = fx["defaults"] as? [String: Any] ?? [:]
        guard let stateData = blob(defaults["state.v1"]),
              let raw = try? JSONSerialization.jsonObject(with: stateData) as? [String: Any] else {
            check(false, "\(tag): state.v1 present"); return
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: fx["timeZone"] as? String ?? "Asia/Seoul")!
        let now = Date(timeIntervalSince1970: fx["clock"] as? Double ?? 0)
        let rawRules = raw["rules"] as? [Any] ?? []
        var rules: [Record] = []
        for (i, r) in rawRules.enumerated() {
            DecodeReport.droppedPending = 0
            guard let d = try? JSONSerialization.data(withJSONObject: r), let rec = try? JSONDecoder().decode(Record.self, from: d) else {
                check(false, "\(tag): block \(i) can't be read"); continue
            }
            check(DecodeReport.droppedPending == 0, "\(tag): block \(i)'s waiting change read")
            // written back, nothing it saved is lost or changed
            let again = (try? JSONEncoder().encode(rec)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? [:]
            for p in lost(r, again) { check(false, "\(tag): block \(i) (\(rec.plan.name)) read differently: \(p)") }
            let plan = (r as? [String: Any])?["plan"] as? [String: Any] ?? [:]
            if plan["resetAt"] == nil { check(rec.plan.resetAt == .midnight, "\(tag): \(rec.plan.name) without a reset time resets at midnight") }
            if plan["places"] == nil { check(rec.plan.places.isEmpty && rec.plan.untilLeave && rec.plan.placeMinutes == 60,
                                             "\(tag): \(rec.plan.name) without places reads as no places") }
            rules.append(rec)
        }
        check(rules.count == rawRules.count, "\(tag): \(rawRules.count) blocks saved, \(rules.count) read")

        // place visits, with the field 1.2.0 added (stopped by hand) off when it wasn't saved
        for (key, box) in defaults where key.hasPrefix("visit.") {
            guard let d = blob(box), let v = try? JSONDecoder().decode(PlaceVisit.self, from: d),
                  let rawVisit = try? JSONSerialization.jsonObject(with: d) else { check(false, "\(tag): \(key) can't be read"); continue }
            let again = (try? JSONEncoder().encode(v)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? [:]
            for p in lost(rawVisit, again) { check(false, "\(tag): \(key) read differently: \(p)") }
            if (rawVisit as? [String: Any])?["stoppedByHand"] == nil { check(!v.stoppedByHand, "\(tag): \(key) not stopped by hand") }
        }

        // each block's status at the update, from what was recorded, as the old version showed it when opened then
        guard let looks = (fx["old"] as? [String: Any])?["looks"] as? [[String: Any]],
              let shown = looks.first?["view"] as? [String: Any], let blocks = shown["blocks"] as? [[String: Any]] else {
            check(false, "\(tag): the old version's view is recorded"); return
        }
        for b in blocks {
            guard let id = (b["id"] as? String).flatMap(UUID.init(uuidString:)), let r = rules.first(where: { $0.id == id }) else {
                check(false, "\(tag): shown block \(b["id"] ?? "?") is saved"); continue
            }
            let key = id.uuidString
            let mark = blob(defaults["mark.\(key)"]).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let reached = (mark?["level"] as? Int ?? 0) >= 10 ? (mark?["at"] as? Double).map { Date(timeIntervalSinceReferenceDate: $0) } : nil
            let brk = blob(defaults["break.\(key)"]).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let breakUntil = (brk?["until"] as? Double).map { Date(timeIntervalSinceReferenceDate: $0) }
            let stopped = ((defaults["stopped.\(key)"] as? [String: Any])?["date"] as? Double).map { Date(timeIntervalSince1970: $0) }
            let visit = blob(defaults["visit.\(key)"]).flatMap { try? JSONDecoder().decode(PlaceVisit.self, from: $0) }
            let status = Status.of(r.plan, now: now, reachedAt: reached, breakUntil: breakUntil, stoppedUntil: stopped, visit: visit,
                                   calendar: cal)
            check("\(status)" == b["status"] as? String,
                  "\(tag): \(r.plan.name) shows \(b["status"] ?? "?") as before, Core reads \(status)")
        }
    }

    static func blob(_ box: Any?) -> Data? { ((box as? [String: Any])?["data"] as? String).flatMap { Data(base64Encoded: $0) } }

    /// Every key or element of `old` missing or different in `new` (lists as sets, except blocks, websites and places).
    static func lost(_ old: Any, _ new: Any, path: String = "") -> [String] {
        func canon(_ v: Any) -> String {
            (try? JSONSerialization.data(withJSONObject: ["v": v], options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? "\(v)"
        }
        switch (old, new) {
        case (let o as [String: Any], let n as [String: Any]):
            return o.keys.sorted().flatMap { k in n[k].map { lost(o[k]!, $0, path: "\(path)\(k).") } ?? ["\(path)\(k) missing"] }
        case (let o as [Any], let n as [Any]):
            let key = String(path.dropLast().split(separator: ".").last ?? "")
            if ["rules", "domains", "places"].contains(key) {
                return (o.count == n.count ? [] : ["\(path) \(o.count) → \(n.count) items"])
                    + zip(o, n).enumerated().flatMap { lost($1.0, $1.1, path: "\(path)\($0).") }
            }
            var pool = n.map(canon)
            return o.compactMap { item in
                if let i = pool.firstIndex(of: canon(item)) { pool.remove(at: i); return nil }
                return "\(path) lost \(canon(item).prefix(60))"
            }
        default:
            return canon(old) == canon(new) ? [] : ["\(path.dropLast()): \(canon(old).prefix(60)) → \(canon(new).prefix(60))"]
        }
    }
}
