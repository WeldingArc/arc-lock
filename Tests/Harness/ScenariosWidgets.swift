// The Home Screen widget's rows (WidgetSummary), on a simulated iPhone: what each kind of block shows while it holds
// something, while it counts, and when it starts or ends, and the moments its timeline must redraw.
import Foundation

extension Scenarios {
    static let widgets: [Scenario] = [
        Scenario(name: "widget: Block now shows its countdown, then drops off at its end") {
            let w = World("widget-blocknow", at: 10, 0)
            _ = w.model.startSession(selection: FakeApps.selection(apps: [1]), domains: [], minutes: 30, strict: false)
            w.settle()
            let rows = WidgetSummary.rows(StateStore.load(), now: VClock.now())
            let end = VClock.now().addingTimeInterval(30 * 60)
            w.check(rows.first?.kind == .blockNow, "Block now first: \(rows.map(\.name))")
            if case .until(let at)? = rows.first?.left {
                w.check(abs(at.timeIntervalSince(end)) < 61, "until its end, \(hm(at))")
            } else { w.check(false, "until its end: \(String(describing: rows.first?.left))") }
            w.check(rows.first?.since != nil && rows.first?.isBlocking == true, "a ring that empties")
            w.pass(31)
            w.check(!WidgetSummary.rows(StateStore.load(), now: VClock.now()).contains { $0.kind == .blockNow },
                    "gone after its end")
            return w
        },

        Scenario(name: "widget: a daily limit counts down in tenths, then shows until its reset") {
            let w = World("widget-limit", at: 10, 0)
            let id = w.save(World.limit(60), apps: [1])!
            func row() -> WidgetRow? {
                WidgetSummary.rows(StateStore.load(), now: VClock.now()).first { $0.id == id.uuidString }
            }
            w.check(row()?.left == .minutesLeft(60) && row()?.used == 0, "fresh: 60 left, \(String(describing: row()?.left))")
            w.pass(19, using: .app(1))
            w.check(row()?.left == .minutesLeft(42) && row()?.used == 3, "18 min used: about 42 left, \(String(describing: row()?.left))")
            w.check(row()?.isBlocking == false, "still counting")
            w.pass(45, using: .app(1))
            w.check(w.blocked(.app(1)), "used up")
            if case .until(let at)? = row()?.left {
                w.check(hm(at) == "00:00", "until its reset at midnight, \(hm(at))")
            } else { w.check(false, "until its reset: \(String(describing: row()?.left))") }
            let changes = WidgetSummary.changes(StateStore.load(), after: VClock.now())
            w.check(changes.contains { hm($0) == "00:00" }, "the timeline redraws at the reset")
            return w
        },

        Scenario(name: "widget: a time-out shows time to its break, then the break's countdown") {
            let w = World("widget-timeout", at: 9, 0)
            let id = w.save(World.timeout(use: 20, rest: 10), apps: [1])!
            func row() -> WidgetRow? {
                WidgetSummary.rows(StateStore.load(), now: VClock.now()).first { $0.id == id.uuidString }
            }
            w.pass(11, using: .app(1))
            w.check(row()?.left == .breakIn(10), "10 of 20 used: break in about 10, \(String(describing: row()?.left))")
            w.pass(10, using: .app(1))
            w.check(w.blocked(.app(1)), "on its break")
            if case .until(let at)? = row()?.left, let since = row()?.since {
                w.check(abs(at.timeIntervalSince(since) - 600) < 61, "a 10-minute break with its start known")
            } else { w.check(false, "break countdown: \(String(describing: row()?.left))") }
            w.pass(11)
            w.check(row()?.left == .breakIn(20), "after the break: a fresh stretch, \(String(describing: row()?.left))")
            return w
        },

        Scenario(name: "widget: blocking rows first by end, then counting, then the next start") {
            let w = World("widget-order", at: 10, 0)
            let study = w.save(World.schedule((9, 0), (17, 0)), apps: [1])!
            let sleep = w.save(World.schedule((23, 0), (7, 0)), apps: [2])!
            let games = w.save(World.limit(60), apps: [3])!
            var plan = RulePlan(kind: .place, places: [PlaceSpot(latitude: 37.5665, longitude: 126.978, name: "Library")])
            plan.untilLeave = true
            let library = w.save(plan, apps: [4])!
            w.cross(library, inside: true)
            let rows = WidgetSummary.rows(StateStore.load(), now: VClock.now())
            let order = rows.map(\.id)
            let want = [study, library, games, sleep].map(\.uuidString)
            w.check(order == want, "order \(rows.map(\.name)) (want Study, Library, Games, Sleep)")
            if case .startsAt(let at)? = rows.last?.left {
                w.check(hm(at) == "23:00", "Sleep starts at 23:00, \(hm(at))")
            } else { w.check(false, "next start: \(String(describing: rows.last?.left))") }
            let changes = WidgetSummary.changes(StateStore.load(), after: VClock.now()).map(hm)
            for t in ["16:00", "17:00", "23:00", "00:00"] { w.check(changes.contains(t), "the timeline redraws at \(t): \(changes)") }
            return w
        },

        Scenario(name: "widget: nothing before setup, nothing switched off") {
            let w = World("widget-empty", at: 10, 0)
            let id = w.save(World.schedule((9, 0), (17, 0)), apps: [1])!
            var state = StateStore.load()
            if let i = state.rules.firstIndex(where: { $0.id == id }) { state.rules[i].plan.isOn = false }
            w.check(WidgetSummary.rows(state, now: VClock.now()).isEmpty, "a block switched off shows nothing")
            w.check(WidgetSummary.rows(ArcState(), now: VClock.now()).isEmpty, "no rows before setup")
            return w
        },
    ]
}

/// "HH:mm" of a date (Fmt2.time also shows the day).
private func hm(_ d: Date) -> String { String(Fmt2.time(d).suffix(5)) }
