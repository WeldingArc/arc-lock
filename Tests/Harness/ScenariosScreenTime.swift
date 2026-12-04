// The widgets' screen-time tracker (UsageTracker) on a simulated iPhone: it counts use in 5-minute steps and compares
// with yesterday and last week only when both were counted all along, refuses iOS's early bursts (then registers
// again), and always gives way to blocks: never turned on without room, paused while the blocks need every monitor,
// never in a block's way (no lock, no wait, no refused change).
import Foundation

extension Scenarios {
    static let screenTime: [Scenario] = [
        Scenario(name: "screen time: counts use in 5-minute steps, today against yesterday once yesterday was counted all day") {
            let w = World("screentime-count", at: 9, 0)
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1, 2, 3])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            w.check(UsageTracker.isOn && w.monitors.contains("usage"), "on, with a monitor of its own")
            w.pass(37, using: .app(1))
            var s = ScreenTimeSummary.snapshot()
            w.check(s.today.now == 35 && s.today.before == nil && s.countingSince != nil,
                    "37 min of use counts 35 (5-minute steps), counting since 9:00: \(s.today)")
            w.passUntil(23, 0)
            w.passUntil(10, 0)
            s = ScreenTimeSummary.snapshot()
            w.check(s.today.now == 0 && s.today.before == nil && s.yesterday == 35 && s.yesterdayPartial,
                    "Thursday 10:00: no comparison with a Wednesday counted only from 9:00 (the first full day): \(s.today)")
            w.pass(21, using: .app(2))
            w.check(ScreenTimeSummary.snapshot().today.now == 20, "20 so far")
            w.passUntil(23, 0)
            w.passUntil(10, 30)
            s = ScreenTimeSummary.snapshot()
            w.check(s.today.now == 0 && s.today.before == 20 && s.yesterday == 20 && !s.yesterdayPartial,
                    "Friday 10:30: 0 against Thursday's 20 by 10:30: \(s.today)")
            w.pass(11, using: .app(1))
            s = ScreenTimeSummary.snapshot()
            w.check(s.today.now == 10 && s.today.before == 20, "10 against 20: \(s.today)")
            w.checkNoStalls()
            return w
        },

        Scenario(name: "screen time: a day with no use counts as 0, not as a day it wasn't counting") {
            let w = World("screentime-zero", at: 0, 0)
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            w.passUntil(23, 0)                          // Wednesday: counted from midnight, nothing used
            w.passUntil(10, 0)
            let s = ScreenTimeSummary.snapshot()
            w.check(s.today.before == 0 && s.yesterday == 0 && !s.yesterdayPartial && s.countingSince == nil,
                    "Thursday 10:00 against Wednesday's 0: \(s.today), yesterday \(String(describing: s.yesterday))")
            return w
        },

        Scenario(name: "screen time: iOS's early burst during the call is refused, then it registers again and counts") {
            let w = World("screentime-early", at: 14, 0)
            SimOS.shared.earlyThresholds = true
            SimOS.shared.earlyNext = 1
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            w.check(ScreenTimeSummary.snapshot().today.now == 0, "every step reported at once on registering counted nothing")
            w.check(UsageTracker.registration == 2, "registered again once: #\(UsageTracker.registration)")
            w.pass(12, using: .app(1))
            let now = ScreenTimeSummary.snapshot().today.now
            w.check(now == 10, "registered again, so use still counts: 12 min → 10 (\(now))")
            w.checkNoStalls()
            return w
        },

        Scenario(name: "screen time: iOS's early burst just after the call returned: registers again once, and counts") {
            let w = World("screentime-early-after", at: 14, 0)
            SimOS.shared.earlyThresholds = true
            SimOS.shared.earlyAfterCall = true
            SimOS.shared.earlyNext = 1
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            w.check(ScreenTimeSummary.snapshot().today.now == 0, "the burst counted nothing")
            let starts = SimOS.shared.calls.filter { $0.contains("start usage") }.count
            w.check(starts == 2 && UsageTracker.registration == 2,
                    "registered again once, not once per refused step: \(starts) registrations, #\(UsageTracker.registration)")
            w.pass(12, using: .app(1))
            let now = ScreenTimeSummary.snapshot().today.now
            w.check(now == 10, "12 min after → 10 (\(now))")
            w.checkNoStalls()
            return w
        },

        Scenario(name: "screen time: never on without room, and a block always comes first") {
            let w = World("screentime-room", at: 10, 0)
            var ids: [UUID] = []
            for i in 0..<18 {
                if let id = w.save(World.schedule((1, 0), (2, 0)), apps: [i % 5 + 1]) { ids.append(id) }
            }
            w.check(ids.count == 18, "18 blocks (\(ids.count))")
            do {
                try UsageTracker.enable(selection: FakeApps.selection(apps: [1]))
                w.check(false, "turned on next to 18 blocks")
            } catch {
                w.check(!UsageTracker.isOn && !w.monitors.contains("usage"), "refused next to 18 blocks: \(error.localizedDescription)")
            }
            // as if an update left it on next to 18 blocks: it pauses, and every block keeps its monitor
            AppGroup.defaults.set(try? JSONEncoder().encode(FakeApps.selection(apps: [1])), forKey: "usage.selection")
            AppGroup.defaults.set(true, forKey: "usage.on")
            w.model.refresh()
            w.settle()
            w.check(w.monitors.filter { $0.hasPrefix("rule.") }.count == 18 && !w.monitors.contains("usage"),
                    "18 block monitors and no tracker: \(w.monitors.count) monitors")
            w.check(ScreenTimeSummary.snapshot().paused, "the widget says it's paused")
            w.delete(ids[0])
            w.model.refresh()
            w.settle()
            w.check(w.monitors.contains("usage"), "a block deleted: the tracker's monitor is back")
            let o = w.model.save(plan: World.schedule((3, 0), (4, 0)), selection: FakeApps.selection(apps: [2]), id: nil)
            w.settle()
            if case .refused(let why) = o {
                w.check(why.contains("screen time in widgets"), "an 18th block is refused, saying the tracker is why: \(why)")
            } else {
                w.check(false, "with it on, an 18th block is refused: \(o)")
            }
            w.check(w.rules.count == 17, "17 blocks (\(w.rules.count))")
            w.checkNoStalls()
            return w
        },

        Scenario(name: "screen time: a change waiting for its reset leaves no room, and a paused tracker never stops a block's change") {
            let w = World("screentime-pending", at: 9, 0, strictLock: true)
            var ids: [UUID] = []
            for i in 0..<16 { if let id = w.save(World.schedule((1, 0), (2, 0)), apps: [i % 5 + 1]) { ids.append(id) } }
            let limit = w.save(World.limit(120, strict: true), apps: [7])!
            w.check(w.rules.count == 17, "17 blocks: \(w.rules.count)")
            // a strict limit that's counting turning into a time-out (two monitors) waits for its reset
            let change = w.model.save(plan: World.timeout(use: 30, rest: 10, strict: true), selection: FakeApps.selection(apps: [7]), id: limit)
            w.settle()
            w.check(w.rule(limit)?.pending != nil, "the time-out waits for midnight: \(change)")
            do {
                try UsageTracker.enable(selection: FakeApps.selection(apps: [9]))
                w.check(false, "turned on although the waiting time-out will need its monitor")
            } catch {
                w.check(!UsageTracker.isOn, "refused: the waiting time-out will need the last monitor")
            }
            // left on anyway (an update): paused, and a block's change goes through
            AppGroup.defaults.set(try? JSONEncoder().encode(FakeApps.selection(apps: [9])), forKey: "usage.selection")
            AppGroup.defaults.set(true, forKey: "usage.on")
            w.model.refresh()
            w.settle()
            w.check(!w.monitors.contains("usage") && ScreenTimeSummary.snapshot().paused, "paused")
            w.save(World.schedule((1, 0), (2, 0)), apps: [1, 8], id: ids[0])
            w.passUntil(0, 5)
            w.check(w.rule(limit)?.plan.kind == .timeout && !w.monitors.contains("usage"), "the time-out landed; still paused")
            w.check(w.monitors.filter { $0.hasPrefix("rule.") }.count == 17, "every block has its monitor")
            w.save(World.schedule((1, 0), (2, 0)), apps: [2, 8], id: ids[1])
            w.check(ScreenTimeSummary.snapshot().paused, "the widget still says it's paused")
            w.checkNoStalls()
            return w
        },

        Scenario(name: "screen time: a block's callback brings the tracker back after its shields, never waiting on iOS's early burst") {
            let w = World("screentime-callback", at: 9, 0)
            var ids: [UUID] = []
            ids.append(w.save(World.schedule((10, 0), (11, 0)), apps: [1])!)
            for _ in 1..<18 { if let id = w.save(World.schedule((1, 0), (2, 0)), apps: [4]) { ids.append(id) } }
            w.check(ids.count == 18, "18 blocks")
            AppGroup.defaults.set(try? JSONEncoder().encode(FakeApps.selection(apps: [3])), forKey: "usage.selection")
            AppGroup.defaults.set(true, forKey: "usage.on")
            w.model.refresh()
            w.settle()
            w.check(!w.monitors.contains("usage"), "paused next to 18 blocks")
            // room comes back, but iOS drops the tracker's registration twice (the app's sync and its retry)
            SimOS.shared.dropNext = 2
            w.delete(ids[17])
            w.check(UsageTracker.isOn && !w.monitors.contains("usage") && UsageTracker.log.countingNowSince == nil,
                    "on, its monitor missing: not counting")
            // the 10:00 schedule's start: the monitor extension registers the tracker after the shield, and iOS reports
            // every step at once during that call
            SimOS.shared.earlyThresholds = true
            SimOS.shared.earlyNext = 1
            w.passUntil(10, 1)
            w.check(w.blocked(.app(1)), "the 10:00 schedule shields")
            w.check(w.monitors.contains("usage") && UsageTracker.log.countingNowSince != nil, "the tracker is registered again, counting")
            w.checkNoStalls()
            w.pass(30, using: .app(3))
            let today = ScreenTimeSummary.snapshot().today.now
            w.check(today >= 25, "30 min of use after the burst counted: \(today)")
            return w
        },

        Scenario(name: "screen time: turning it on while a block's callback runs registers it once") {
            let w = World("screentime-race", at: 9, 59)
            _ = w.save(World.schedule((10, 0), (11, 0)), apps: [1])
            VClock.set(VClock.now().addingTimeInterval(30))   // 9:59:30: the call is still under way at 10:00
            SimOS.shared.callDelay = 1.0
            ScreenTimeWork.monitors({
                do { try UsageTracker.enable(selection: FakeApps.selection(apps: [3])) } catch { return [error] }
                return []
            })
            Thread.sleep(forTimeInterval: 0.2)          // the app's call is under way (iOS slow)
            // 10:00, 30 s into the app's call: the schedule's start, in the monitor extension (w.pass would move a whole
            // minute, past the minute a call's mark counts for)
            _ = SimOS.shared.advance(to: Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: VClock.now())!)
            w.settle()
            SimOS.shared.callDelay = 0
            let starts = SimOS.shared.calls.filter { $0.contains("start usage") }.count
            w.check(starts == 1 && w.monitors.contains("usage"),
                    "the tracker's monitor registered \(starts)×: \(SimOS.shared.calls.filter { $0.contains("usage") })")
            w.check(w.blocked(.app(1)), "the 10:00 schedule shields")
            w.checkNoStalls()
            return w
        },

        Scenario(name: "screen time: this week against last week once last week was counted all along") {
            let w = World("screentime-week", at: 8, 0)
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            for _ in 0..<9 {
                w.passUntil(10, 0)
                w.pass(31, using: .app(1))
                w.passUntil(22, 0)
            }
            var s = ScreenTimeSummary.snapshot()
            let week = UsageTracker.log.week(VClock.now(), calendar: Calendar.current)
            w.check(s.week == week.total && s.days == week.days && s.lastDays == week.lastDays, "the widget shows the log's week")
            w.check(s.days.compactMap { $0 }.count == s.todayIndex + 1 && s.days.compactMap { $0 }.allSatisfy { $0 == 30 },
                    "this week: 30 a day so far (\(s.days))")
            w.check(s.lastDays.compactMap { $0 }.count >= 2 && s.lastDays.compactMap { $0 }.allSatisfy { $0 == 30 },
                    "last week: 30 a day from the Wednesday it was turned on (\(s.lastDays))")
            w.check(s.week.now == 30 * (s.todayIndex + 1) && s.week.before == nil && s.lastWeekPartial,
                    "no comparison with a week counted only in part (the first full week): \(s.week)")
            for _ in 0..<7 {
                w.passUntil(10, 0)
                w.pass(31, using: .app(1))
                w.passUntil(22, 0)
            }
            s = ScreenTimeSummary.snapshot()
            w.check(s.week.before == s.week.now && s.week.now == 30 * (s.todayIndex + 1) && !s.lastWeekPartial,
                    "a week later: against last week by the same point: \(s.week)")
            w.checkNoStalls()
            return w
        },

        Scenario(name: "screen time: a re-registration iOS refuses: counting goes on with the one iOS kept") {
            let w = World("screentime-kept", at: 14, 0)
            SimOS.shared.earlyThresholds = true
            SimOS.shared.earlyAfterCall = true
            SimOS.shared.earlyNext = 1
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { w.check(false, "turned on: \(error)") }
            SimOS.shared.dropNext = 3                   // every re-registration today fails (3 at most); iOS keeps #1
            w.settle()
            let holds = SimOS.shared.events(for: Names.usage).keys.compactMap { UsageSteps.parse($0.rawValue)?.registration }.first
            w.check(holds == 1 && UsageTracker.registration == 1 && UsageTracker.log.countingNowSince != nil,
                    "counting with #1, the one iOS holds (#\(String(describing: holds))): #\(UsageTracker.registration)")
            w.passUntil(10, 0)                          // the next day: iOS reports #1's steps afresh
            w.pass(12, using: .app(1))
            let now = ScreenTimeSummary.snapshot().today.now
            w.check(now == 10, "the next day #1's steps count: 12 min → 10 (\(now))")
            w.checkNoStalls()
            return w
        },

        Scenario(name: "screen time: a call whose reply iOS lost after registering counts as made") {
            let w = World("screentime-reply", at: 14, 0)
            SimOS.shared.dropReplyNext = 1
            var turnedOn = true
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { turnedOn = false }
            w.settle()
            w.check(turnedOn && UsageTracker.isOn && w.monitors.contains("usage") && UsageTracker.log.countingNowSince != nil,
                    "on and counting (iOS holds #\(UsageTracker.registration)): \(turnedOn)")
            w.pass(12, using: .app(1))
            let now = ScreenTimeSummary.snapshot().today.now
            w.check(now == 10, "12 min → 10 (\(now))")
            return w
        },

        Scenario(name: "screen time: whenever iOS holds its monitor, the log says it's counting") {
            let w = World("screentime-repair", at: 9, 0)
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            UsageTracker.stopped()                      // as if a passing empty answer from iOS had closed it
            w.check(UsageTracker.log.countingNowSince == nil, "closed")
            w.model.refresh()
            w.settle()
            w.check(UsageTracker.log.countingNowSince != nil && w.monitors.contains("usage"), "the next sync: counting again")
            return w
        },

        Scenario(name: "screen time: turned off and on again today: counting since then, no comparison") {
            let w = World("screentime-again", at: 0, 0)
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            w.passUntil(23, 0)                          // Wednesday, counted all day
            w.passUntil(13, 0)
            UsageTracker.disable()
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [2])) } catch { w.check(false, "on again: \(error)") }
            w.settle()
            w.passUntil(16, 0)
            let s = ScreenTimeSummary.snapshot()
            let one = Calendar.current.date(bySettingHour: 13, minute: 0, second: 0, of: VClock.now())!
            w.check(s.today.before == nil && s.countingSince == one && !s.yesterdayPartial,
                    "counting since 13:00 (not 'first full day'): \(s.today), since \(String(describing: s.countingSince))")
            w.check(s.weekSince == one && !s.lastWeekPartial, "the week too: counting since today")
            return w
        },

        Scenario(name: "screen time: turning it off removes its monitor and keeps the counts") {
            let w = World("screentime-off", at: 9, 0)
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            w.pass(16, using: .app(1))
            UsageTracker.disable()
            w.settle()
            w.check(!UsageTracker.isOn && !w.monitors.contains("usage"), "off: no monitor")
            w.check(UsageTracker.selection == nil && UsageTracker.registeredAt == nil, "the chosen apps and when it registered are forgotten")
            w.check(UsageTracker.log.minutes(on: VClock.now(), calendar: Calendar.current) == 15, "the 15 min counted stay")
            w.model.refresh()
            w.settle()
            w.check(!w.monitors.contains("usage"), "a sync doesn't bring it back")
            w.passUntil(23, 0)
            w.passUntil(10, 0)
            w.check(UsageTracker.log.countingSince(VClock.now(), calendar: Calendar.current) == nil, "the day after: not counted")
            return w
        },

        // MARK: daylight saving (run in America/Los_Angeles)
        Scenario(name: "dst: screen time on the spring-forward day against the day before") {
            let w = World("dst-screentime", at: 0, 0, day: 7, month: 3)
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            w.passUntil(10, 0)
            w.pass(31, using: .app(1))
            w.passUntil(23, 0)
            w.passUntil(10, 0)                          // March 8: 02:00 to 03:00 doesn't exist
            w.pass(31, using: .app(1))
            let s = ScreenTimeSummary.snapshot()
            w.check(s.today.now == 30 && s.today.before == 30 && s.yesterday == 30,
                    "30 against March 7's 30 by 10:31: \(s.today), yesterday \(String(describing: s.yesterday))")
            return w
        },
    ]
}
