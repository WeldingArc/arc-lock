// The widgets' screen-time tracker (UsageTracker) on a simulated iPhone: it counts use in 5-minute steps and compares
// with yesterday and last week, refuses iOS's early burst on registering (then registers again), and always gives
// way to blocks: never turned on without room, paused while the blocks need every monitor.
import Foundation

extension Scenarios {
    static let screenTime: [Scenario] = [
        Scenario(name: "screen time: counts use in 5-minute steps, today against yesterday by the same hour") {
            let w = World("screentime-count", at: 9, 0)
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1, 2, 3])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            w.check(UsageTracker.isOn && w.monitors.contains("usage"), "on, with a monitor of its own")
            w.pass(37, using: .app(1))
            var s = ScreenTimeSummary.snapshot()
            w.check(s.today.now == 35 && s.today.before == nil, "37 min of use counts 35 (5-minute steps), no yesterday yet: \(s.today)")
            w.passUntil(23, 0)
            w.passUntil(10, 0)
            s = ScreenTimeSummary.snapshot()
            w.check(s.today.now == 0 && s.today.before == 35 && s.yesterday == 35, "the next day at 10:00: 0 against 35: \(s.today)")
            w.pass(21, using: .app(2))
            s = ScreenTimeSummary.snapshot()
            w.check(s.today.now == 20 && s.today.before == 35, "20 against yesterday's 35 by this hour: \(s.today)")
            w.checkNoStalls()
            return w
        },

        Scenario(name: "screen time: iOS's early burst on registering is refused, then it registers again and counts") {
            let w = World("screentime-early", at: 14, 0)
            SimOS.shared.earlyThresholds = true
            SimOS.shared.earlyNext = 1
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            w.check(ScreenTimeSummary.snapshot().today.now == 0, "every step reported at once on registering counted nothing")
            w.pass(12, using: .app(1))
            let now = ScreenTimeSummary.snapshot().today.now
            w.check(now == 10, "registered again, so use still counts: 12 min → 10 (\(now))")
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
            _ = w.save(World.schedule((3, 0), (4, 0)), apps: [2], expect: "refused")
            w.check(w.rules.count == 17, "with it on, an 18th block is refused (\(w.rules.count) blocks)")
            return w
        },

        Scenario(name: "screen time: this week against last week by the same point") {
            let w = World("screentime-week", at: 8, 0)
            do { try UsageTracker.enable(selection: FakeApps.selection(apps: [1])) } catch { w.check(false, "turned on: \(error)") }
            w.settle()
            for _ in 0..<9 {
                w.passUntil(10, 0)
                w.pass(31, using: .app(1))
                w.passUntil(22, 0)
            }
            let s = ScreenTimeSummary.snapshot()
            let week = UsageTracker.log.week(VClock.now(), calendar: Calendar.current)
            w.check(s.week == week.total && s.days == week.days && s.lastDays == week.lastDays, "the widget shows the log's week")
            w.check(s.days.compactMap { $0 }.allSatisfy { $0 == 30 } && !s.days.compactMap { $0 }.isEmpty,
                    "this week: 30 a day so far (\(s.days))")
            w.check(s.lastDays.compactMap { $0 }.count >= 2 && s.lastDays.compactMap { $0 }.allSatisfy { $0 == 30 },
                    "last week: 30 a day (\(s.lastDays))")
            // last week was tracked from its middle (turned on Wednesday): by this point it had only those days
            let lastByNow = s.lastDays.prefix(s.todayIndex + 1).compactMap { $0 }.reduce(0, +)
            w.check(s.week.now == s.days.compactMap { $0 }.reduce(0, +), "this week so far is its days: \(s.week.now)")
            w.check(s.week.before == lastByNow, "last week by this point: \(String(describing: s.week.before)) (want \(lastByNow))")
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
            w.check(UsageTracker.log.minutes(on: VClock.now(), calendar: Calendar.current) == 15, "the 15 min counted stay")
            w.model.refresh()
            w.settle()
            w.check(!w.monitors.contains("usage"), "a sync doesn't bring it back")
            return w
        },
    ]
}
