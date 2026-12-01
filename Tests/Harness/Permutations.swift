// Every edit rule × every kind of block in every state × every kind of change, over simulated days (Josh, 2026-12-01:
// "test all permutations of usage cases to see if it works well without breaking", after Lock in started taking
// stricter changes). Each case is its own simulated iPhone: the block is made and brought into its state the way a
// person gets there (time passing, apps used, arriving at a place), Strict lock and Lock in are set, then one change
// is tried. What should happen is written out here from the rule as agreed (`expected`), separately from the app's
// code. Each case checks what really happened: the answer, the saved block, a waiting change, what's blocked, and
// that Save never waited on iOS. Cases with a running lock-in then live on past its end.
//   python3 tools/run_scenarios.py perm
import CoreLocation
import FamilyControls
import Foundation

@MainActor
enum Permutations {
    enum Phase { case none, running, over }

    struct Setting {
        let name: String
        let strictLock: Bool
        let ownStrict: Bool
        let lockIn: Phase
    }

    static let settings: [Setting] = [
        Setting(name: "Strict lock off", strictLock: false, ownStrict: false, lockIn: .none),
        Setting(name: "Strict lock off, block marked strict", strictLock: false, ownStrict: true, lockIn: .none),
        Setting(name: "Strict lock on, block not strict", strictLock: true, ownStrict: false, lockIn: .none),
        Setting(name: "Strict lock on, block strict", strictLock: true, ownStrict: true, lockIn: .none),
        Setting(name: "locked in, block not strict", strictLock: true, ownStrict: false, lockIn: .running),
        Setting(name: "locked in, block strict", strictLock: true, ownStrict: true, lockIn: .running),
        Setting(name: "lock-in over, block not strict", strictLock: true, ownStrict: false, lockIn: .over),
        Setting(name: "lock-in over, block strict", strictLock: true, ownStrict: true, lockIn: .over),
    ]

    enum State: String, CaseIterable {
        case scheduleWaiting = "schedule between windows"
        case scheduleRunning = "schedule running"
        case limitCounting = "limit counting"
        case limitUsedUp = "limit used up"
        case timeoutCounting = "time-out counting"
        case timeoutBreak = "time-out on a break"
        case placeAway = "place block, away"
        case placeThere = "place block, there"

        /// Strict lock holds a strict block in this state: only apps and websites can be added until it ends.
        var holds: Bool { [.scheduleRunning, .limitUsedUp, .timeoutBreak, .placeThere].contains(self) }
        /// A limit or time-out counting today's use.
        var counts: Bool { [.limitCounting, .timeoutCounting].contains(self) }
        /// App 1 is blocked in this state.
        var blocking: Bool { holds }

        @MainActor func plan(strict: Bool) -> RulePlan {
            let days = Set(2...7)               // Monday to Saturday: Sunday can be added, Saturday taken out
            switch self {
            case .scheduleWaiting:
                return RulePlan(name: "Evening", kind: .schedule, start: TimeOfDay(14, 0), end: TimeOfDay(16, 0), days: days,
                                domains: ["example.com"], strict: strict)
            case .scheduleRunning:
                return RulePlan(name: "Work", kind: .schedule, start: TimeOfDay(9, 0), end: TimeOfDay(17, 0), days: days,
                                domains: ["example.com"], strict: strict)
            case .limitCounting:
                return RulePlan(name: "Games", kind: .limit, days: days, limitMinutes: 45, domains: ["example.com"], strict: strict)
            case .limitUsedUp:
                return RulePlan(name: "Games", kind: .limit, days: days, limitMinutes: 15, domains: ["example.com"], strict: strict)
            case .timeoutCounting, .timeoutBreak:
                return RulePlan(name: "Shorts", kind: .timeout, days: days, limitMinutes: 20, domains: ["example.com"],
                                breakMinutes: 10, strict: strict)
            case .placeAway, .placeThere:
                return RulePlan(name: "Library", kind: .place, days: days, domains: ["example.com"], strict: strict,
                                places: [Permutations.library(radius: 150)], untilLeave: true)
            }
        }

        /// Brings a just-saved block into this state the way a person gets there.
        @MainActor func reach(_ w: World, _ id: UUID) {
            switch self {
            case .scheduleWaiting, .scheduleRunning, .placeAway: break
            case .limitCounting: w.pass(10, using: .app(1))
            case .limitUsedUp: w.pass(16, using: .app(1))
            case .timeoutCounting: w.pass(5, using: .app(1))
            case .timeoutBreak: w.pass(21, using: .app(1))
            case .placeThere: w.cross(id, inside: true)
            }
        }
    }

    static func library(radius: Double) -> PlaceSpot {
        PlaceSpot(latitude: 37.5665, longitude: 126.978, radius: radius, name: "Library")
    }

    struct Edit {
        let name: String
        /// What the rule calls this change (written out here, not asked of the app).
        let dir: ChangeDirection
        /// Only apps or websites added.
        let onlyAdds: Bool
        let change: (inout RulePlan, inout [Int]) -> Void
        /// Once saved, app 1 should be blocked (true) or free (false) at once; nil: no change expected.
        var blocksApp1: Bool? = nil
        /// Once saved, the added app 3 should be blocked at once (the block is blocking).
        var blocksApp3 = false
        /// Once saved, app 1 must be blocked after this many more minutes of use: the stricter limit really holds.
        var blockedAfterMoreUse: Int? = nil
    }

    static func edits(for state: State, strict: Bool) -> [Edit] {
        var list: [Edit] = [
            Edit(name: "add an app", dir: .stricter, onlyAdds: true, change: { _, apps in apps.append(3) },
                 blocksApp3: state.blocking),
            Edit(name: "add a website", dir: .stricter, onlyAdds: true, change: { p, _ in p.domains.append("example.org") }),
            Edit(name: "take out an app", dir: .looser, onlyAdds: false, change: { _, apps in apps = [1] }),
            Edit(name: "add Sunday", dir: .stricter, onlyAdds: false, change: { p, _ in _ = p.days.insert(1) }),
            Edit(name: "take out Saturday", dir: .looser, onlyAdds: false, change: { p, _ in _ = p.days.remove(7) }),
            strict ? Edit(name: "switch its Strict lock off", dir: .looser, onlyAdds: false, change: { p, _ in p.strict = false })
                   : Edit(name: "switch its Strict lock on", dir: .stricter, onlyAdds: false, change: { p, _ in p.strict = true }),
            Edit(name: "switch it off", dir: .looser, onlyAdds: false, change: { p, _ in p.isOn = false },
                 blocksApp1: state.blocking ? false : nil),
            Edit(name: "rename it", dir: .same, onlyAdds: false, change: { p, _ in p.name = "Renamed" }),
        ]
        switch state {
        case .scheduleWaiting:
            list += [
                Edit(name: "end an hour later", dir: .stricter, onlyAdds: false, change: { p, _ in p.end = TimeOfDay(17, 0) }),
                Edit(name: "end an hour sooner", dir: .looser, onlyAdds: false, change: { p, _ in p.end = TimeOfDay(15, 0) }),
                Edit(name: "start it now (9:00)", dir: .stricter, onlyAdds: false, change: { p, _ in p.start = TimeOfDay(9, 0) },
                     blocksApp1: true),
                // by the clock this covers the old window, but an overnight window belongs to the day it starts, and
                // Sunday isn't one: Monday's window is gone (the Opus check's loophole)
                Edit(name: "start the evening before (23:00)", dir: .looser, onlyAdds: false, change: { p, _ in p.start = TimeOfDay(23, 0) }),
            ]
        case .scheduleRunning:
            list += [
                Edit(name: "end an hour later", dir: .stricter, onlyAdds: false, change: { p, _ in p.end = TimeOfDay(18, 0) }),
                Edit(name: "end an hour sooner", dir: .looser, onlyAdds: false, change: { p, _ in p.end = TimeOfDay(16, 0) }),
                Edit(name: "start the evening before (23:00)", dir: .looser, onlyAdds: false, change: { p, _ in p.start = TimeOfDay(23, 0) }),
            ]
        case .limitCounting:
            list += [
                Edit(name: "lower the limit to 30 min", dir: .stricter, onlyAdds: false, change: { p, _ in p.limitMinutes = 30 },
                     blockedAfterMoreUse: 20),
                Edit(name: "lower it below today's use (5 min)", dir: .stricter, onlyAdds: false,
                     change: { p, _ in p.limitMinutes = 5 }, blocksApp1: true),
                Edit(name: "raise the limit to 60 min", dir: .looser, onlyAdds: false, change: { p, _ in p.limitMinutes = 60 }),
            ]
        case .limitUsedUp:
            list += [
                Edit(name: "lower the limit to 10 min", dir: .stricter, onlyAdds: false, change: { p, _ in p.limitMinutes = 10 }),
                Edit(name: "raise the limit to 30 min", dir: .looser, onlyAdds: false, change: { p, _ in p.limitMinutes = 30 },
                     blocksApp1: false),
            ]
        case .timeoutCounting, .timeoutBreak:
            list += [
                Edit(name: "less use before a break (15 min)", dir: .stricter, onlyAdds: false, change: { p, _ in p.limitMinutes = 15 },
                     blockedAfterMoreUse: state == .timeoutCounting ? 10 : nil),
                Edit(name: "a longer break (15 min)", dir: .stricter, onlyAdds: false, change: { p, _ in p.breakMinutes = 15 }),
                Edit(name: "more use before a break (25 min)", dir: .looser, onlyAdds: false, change: { p, _ in p.limitMinutes = 25 }),
                Edit(name: "a shorter break (5 min)", dir: .looser, onlyAdds: false, change: { p, _ in p.breakMinutes = 5 }),
            ]
        case .placeAway, .placeThere:
            list += [
                Edit(name: "a bigger circle", dir: .looser, onlyAdds: false, change: { p, _ in p.places = [Permutations.library(radius: 300)] }),
            ]
        }
        return list
    }

    // MARK: the rule as agreed

    enum Access { case locked, lockedIn, stricterOnly, free }

    /// A strict block that Strict lock holds right now takes only added apps and websites; otherwise a running
    /// lock-in takes anything that isn't looser; otherwise a strict block counting today takes stricter changes now
    /// and looser ones at its reset; otherwise anything goes. (A block is strict when its own Strict lock and the one
    /// in Settings are both on.)
    static func access(strictNow: Bool, holds: Bool, counts: Bool, lockedIn: Bool) -> Access {
        if strictNow && holds { return .locked }
        if lockedIn { return .lockedIn }
        if strictNow && counts { return .stricterOnly }
        return .free
    }

    static func expected(_ a: Access, _ e: Edit) -> String {
        switch a {
        case .locked: return e.onlyAdds ? "saved" : "refused"
        case .lockedIn: return e.dir == .looser ? "refused" : "saved"
        case .stricterOnly: return e.dir == .looser ? "scheduled" : "saved"
        case .free: return "saved"
        }
    }

    static func expectedDelete(_ a: Access) -> String {
        switch a {
        case .locked, .lockedIn: return "refused"
        case .stricterOnly: return "scheduled"
        case .free: return "saved"
        }
    }

    // MARK: running the cases

    enum Action {
        case edit(Edit), delete, stop
        var name: String {
            switch self { case .edit(let e): e.name; case .delete: "delete it"; case .stop: "stop it" }
        }
    }

    /// One case on its own simulated iPhone.
    static func run(_ s: Setting, _ st: State, _ action: Action) -> World {
        let w = World("perm", at: 10, 0, strictLock: s.strictLock)
        if s.lockIn == .over {
            let o = w.model.startLockIn(days: 1)
            w.settle()
            w.check(o == .saved, "the lock-in started: \(o)")
            if let end = StateStore.load().lockInUntil { w.pass(Int(end.timeIntervalSince(VClock.now()) / 60) + 1) }
            w.openApp()                         // the app's clock moves on when it's opened (or its 15-second tick)
            w.check(!w.model.lockInActive, "the lock-in is over")
            w.passUntil(10, 0)                      // Friday 10:00, two days later
        }
        guard let id = w.save(st.plan(strict: s.ownStrict), apps: [1, 2]) else { w.fail("the block wasn't saved", #line); return w }
        st.reach(w, id)
        w.check(w.blocked(.app(1)) == st.blocking, "in its state: app 1 \(st.blocking ? "blocked" : "free") (status \(String(describing: w.status(id))))")
        if s.lockIn == .running {
            let o = w.model.startLockIn(days: 1)
            w.settle()
            w.check(o == .saved && w.model.lockInActive, "the lock-in started: \(o)")
            w.check(w.blocked(.app(1)) == st.blocking, "starting the lock-in changed nothing that's blocked")
        }
        let strictNow = s.ownStrict && s.strictLock
        let a = access(strictNow: strictNow, holds: st.holds, counts: st.counts, lockedIn: s.lockIn == .running)
        guard let before = w.rule(id) else { w.fail("the block is gone", #line); return w }
        var outcome = "saved"
        var edited: (plan: RulePlan, apps: [Int])?

        switch action {
        case .edit(let e):
            var p = before.plan
            var apps = [1, 2]
            e.change(&p, &apps)
            outcome = expected(a, e)
            w.save(p, apps: apps, id: id, expect: outcome)
            let after = w.rule(id)
            switch outcome {
            case "saved":
                w.check(after?.plan == p, "saved as changed")
                w.check(after?.selection == FakeApps.selection(apps: apps), "its apps saved as changed")
                if let b = e.blocksApp1 { w.check(w.blocked(.app(1)) == b, "app 1 \(b ? "blocked" : "free") at once") }
                if e.blocksApp3 { w.check(w.blocked(.app(3)), "the added app 3 blocked at once") }
                if let m = e.blockedAfterMoreUse {
                    w.pass(m, using: .app(1))
                    w.check(w.blocked(.app(1)), "blocked after \(m) more minutes of use: the stricter limit really holds")
                }
                edited = (p, apps)
            case "scheduled":
                w.check(after?.plan == before.plan, "the running version is unchanged until the reset")
                w.check(after?.pending?.plan == p, "the change waits for the reset")
                if st.blocking { w.check(w.blocked(.app(1)), "app 1 still blocked") }
            default:
                w.check(after?.plan == before.plan && after?.selection == before.selection, "refused: nothing changed")
                w.check(after?.pending == before.pending, "refused: no change waiting")
                if st.blocking { w.check(w.blocked(.app(1)), "app 1 still blocked") }
            }
        case .delete:
            outcome = expectedDelete(a)
            w.delete(id, expect: outcome)
            switch outcome {
            case "saved":
                w.check(w.rule(id) == nil, "deleted")
                if st.blocking { w.check(!w.blocked(.app(1)), "app 1 free once deleted") }
            case "scheduled":
                w.check(w.rule(id) != nil && w.rule(id)?.pending != nil && w.rule(id)?.pending?.plan == nil,
                        "the deletion waits for the reset")
            default:
                w.check(w.rule(id)?.plan == before.plan, "refused: still there, unchanged")
                if st.blocking { w.check(w.blocked(.app(1)), "app 1 still blocked") }
            }
        case .stop:
            // only blocks that are blocking can be stopped; anything Strict lock holds or a lock-in can't
            outcome = a == .free ? "saved" : "refused"
            let o = w.model.stop(id)
            w.settle()
            switch (o, outcome) {
            case (.saved, "saved"), (.refused, "refused"): break
            default: w.fail("stop: expected \(outcome), got \(o)", #line)
            }
            w.check(w.blocked(.app(1)) == (outcome != "saved"), "app 1 \(outcome == "saved" ? "free once stopped" : "still blocked")")
        }
        w.checkNoStalls()

        // over the days: the lock-in ends by itself, keeps what was made stricter, and lets go
        if s.lockIn == .running, let end = StateStore.load().lockInUntil {
            w.pass(Int(end.timeIntervalSince(VClock.now()) / 60) + 5)
            w.openApp()                         // the app's clock moves on when it's opened (or its 15-second tick)
            w.check(!w.model.lockInActive, "the lock-in ended by itself")
            w.check(!FakeShields.deniesAppRemoval, "apps can be deleted again")
            if let edited { w.check(w.rule(id)?.plan == edited.plan, "a change made during the lock-in is still in place after it") }
            if let r = w.rule(id) {
                let strictAfter = r.plan.strict && s.strictLock
                var holds = false, counts = false
                switch w.status(id) {
                case .running?, .reached?, .onBreak?, .atPlace?: holds = true
                case .counting?: counts = true
                default: break
                }
                let after = access(strictNow: strictAfter, holds: holds, counts: counts, lockedIn: false)
                w.delete(id, expect: expectedDelete(after))
            }
            w.checkNoStalls()
        }
        return w
    }

    /// Every setting as one scenario: all states × all changes, deleting and stopping, each on its own iPhone.
    static var all: [Scenario] {
        settings.map { s in
            Scenario(name: "perm: \(s.name): every block state × every change") {
                var results: [(String, World)] = []
                for st in State.allCases {
                    var actions = edits(for: st, strict: s.ownStrict).map { Action.edit($0) }
                    actions.append(.delete)
                    if st.blocking { actions.append(.stop) }
                    for act in actions { results.append(("\(st.rawValue), \(act.name)", run(s, st, act))) }
                }
                let summary = World("perm-summary", at: 10, 0)
                for (label, w) in results { summary.absorb(w, as: label) }
                summary.check(results.count >= 90, "\(results.count) cases ran")
                return summary
            }
        } + sequences
    }

    // MARK: sequences over days (what the single cases can't show)

    static let sequences: [Scenario] = [
        Scenario(name: "perm: Lock in can't start with Strict lock off") {
            let w = World("perm-seq-nostrict", at: 10, 0, strictLock: false)
            let o = w.model.startLockIn(days: 1)
            w.check(o != .saved && !w.model.lockInActive, "refused: \(o)")
            return w
        },
        Scenario(name: "perm: a strict schedule running during a lock-in: only additions until its window ends, then anything stricter") {
            let w = World("perm-seq-hold", at: 10, 0, strictLock: true)
            let work = World.schedule((9, 0), (17, 0), strict: true)
            let id = w.save(work, apps: [1])!
            _ = w.model.startLockIn(days: 2)
            w.settle()
            var later = work; later.end = TimeOfDay(18, 0)
            w.save(later, apps: [1], id: id, expect: "refused")        // Strict lock holds it while it runs
            w.save(work, apps: [1, 2], id: id)                          // adding still works
            w.check(w.blocked(.app(2)), "the added app is blocked at once")
            w.passUntil(17, 5)
            w.check(!w.blocked(.app(1)), "the window ended")
            w.save(later, apps: [1, 2], id: id)                         // now the lock-in rule: stricter applies
            var shorter = later; shorter.end = TimeOfDay(16, 0)
            w.save(shorter, apps: [1, 2], id: id, expect: "refused")
            w.passUntil(10, 0)                                          // the next day, inside the new window
            w.check(w.blocked(.app(1)) && w.rule(id)?.plan.end == TimeOfDay(18, 0), "the longer window runs")
            w.passUntil(17, 30)
            w.check(w.blocked(.app(1)), "still blocked at 17:30: the stricter end held")
            w.checkNoStalls()
            return w
        },
        Scenario(name: "perm: a block added during a lock-in is held at once, then free after it") {
            let w = World("perm-seq-new", at: 10, 0, strictLock: true)
            _ = w.model.startLockIn(days: 1)
            w.settle()
            let id = w.save(World.limit(60, strict: false), apps: [1])!
            w.save(World.limit(90, strict: false), apps: [1], id: id, expect: "refused")
            w.delete(id, expect: "refused")
            w.save(World.limit(30, strict: false), apps: [1], id: id)
            if let end = StateStore.load().lockInUntil { w.pass(Int(end.timeIntervalSince(VClock.now()) / 60) + 5) }
            w.save(World.limit(90, strict: false), apps: [1], id: id)  // not strict: free again
            w.delete(id)
            w.check(w.rule(id) == nil, "deleted once the lock-in ended")
            return w
        },
        Scenario(name: "perm: a looser change waiting from before a lock-in: a stricter change replaces it, an addition joins it") {
            let w = World("perm-seq-pending", at: 10, 0, strictLock: true)
            let a = w.save(World.limit(45, strict: true), apps: [1])!
            let b = w.save(World.limit(45, strict: true), apps: [1])!
            w.pass(5, using: .app(1))
            w.save(World.limit(60, strict: true), apps: [1], id: a, expect: "scheduled")   // waits for midnight
            w.save(World.limit(60, strict: true), apps: [1], id: b, expect: "scheduled")
            _ = w.model.startLockIn(days: 1)
            w.settle()
            w.save(World.limit(30, strict: true), apps: [1], id: a)                       // stricter: applies now
            w.check(w.rule(a)?.plan.limitMinutes == 30 && w.rule(a)?.pending == nil, "the stricter change replaced the waiting one")
            w.save(World.limit(45, strict: true), apps: [1, 2], id: b)                    // only adds an app
            w.check(w.rule(b)?.pending?.plan?.limitMinutes == 60 && w.rule(b)?.pending?.selection == FakeApps.selection(apps: [1, 2]),
                    "the waiting change stays, with the added app")
            if let end = StateStore.load().lockInUntil { w.pass(Int(end.timeIntervalSince(VClock.now()) / 60) + 5) }
            w.openApp()
            w.check(w.rule(a)?.plan.limitMinutes == 30, "after the lock-in the stricter limit stays")
            w.check(w.rule(b)?.plan.limitMinutes == 60 && w.rule(b)?.selection == FakeApps.selection(apps: [1, 2]),
                    "the waiting change landed after the lock-in, with the added app")
            return w
        },
        Scenario(name: "perm: a morning window can't move its start to the evening before during a lock-in") {
            // the Opus check's loophole: 06:00–09:00 → 23:00–09:00 on weekdays seems to cover it, but frees Monday
            let w = World("perm-seq-overnight", at: 20, 0, day: 6, strictLock: true)          // Sunday 20:00
            let weekdays: Set<Int> = [2, 3, 4, 5, 6]
            let id = w.save(World.schedule((6, 0), (9, 0), strict: true, days: weekdays), apps: [1])!
            _ = w.model.startLockIn(days: 3)
            w.settle()
            w.save(World.schedule((23, 0), (9, 0), strict: true, days: weekdays), apps: [1], id: id, expect: "refused")
            w.passUntil(7, 0)                                                                  // Monday 07:00
            w.check(w.blocked(.app(1)), "Monday 07:00 still blocked")
            // a block that isn't strict and runs right now: refused too, and it stays on
            let w2 = World("perm-seq-overnight-2", at: 7, 0, day: 7, strictLock: true)        // Monday 07:00
            let id2 = w2.save(World.schedule((6, 0), (9, 0), strict: false, days: weekdays), apps: [1])!
            _ = w2.model.startLockIn(days: 1)
            w2.settle()
            w2.save(World.schedule((23, 0), (9, 0), strict: false, days: weekdays), apps: [1], id: id2, expect: "refused")
            w2.check(w2.blocked(.app(1)), "still blocked after the refused change")
            w.absorb(w2, as: "not strict, running")
            return w
        },
        Scenario(name: "perm: lowering a time-out's use never hands minutes back, at once or tap by tap") {
            let w = World("perm-seq-timeout-less", at: 9, 0, strictLock: true)
            let id = w.save(World.timeout(use: 240, rest: 10, strict: true), apps: [1])!
            _ = w.model.startLockIn(days: 1)
            w.settle()
            w.pass(239, using: .app(1))
            w.save(World.timeout(use: 225, rest: 10, strict: true), apps: [1], id: id)
            w.check(w.blocked(.app(1)), "239 minutes used, lowered to 225: on a break at once")
            // tap by tap from 60 with 50 used: the break never comes later than the use allows
            let w2 = World("perm-seq-timeout-taps", at: 9, 0, strictLock: true)
            let id2 = w2.save(World.timeout(use: 60, rest: 10, strict: true), apps: [1])!
            _ = w2.model.startLockIn(days: 1)
            w2.settle()
            w2.pass(50, using: .app(1))
            var used = 50
            for use in [55, 52] {
                w2.save(World.timeout(use: use, rest: 10, strict: true), apps: [1], id: id2)
                if w2.blocked(.app(1)) { break }
                w2.pass(use - used, using: .app(1))
                used = use
                if w2.blocked(.app(1)) { break }
            }
            w2.check(w2.blocked(.app(1)), "on a break by \(used) minutes of use (lowered to 55, then 52)")
            w.absorb(w2, as: "tap by tap")
            return w
        },
        Scenario(name: "perm: during a lock-in, a save with no real change keeps a waiting change (and takes the new name)") {
            let w = World("perm-seq-same", at: 10, 0, strictLock: true)
            let id = w.save(World.limit(45, strict: true), apps: [1])!
            w.pass(5, using: .app(1))
            w.save(World.limit(60, strict: true), apps: [1], id: id, expect: "scheduled")
            _ = w.model.startLockIn(days: 1)
            w.settle()
            var renamed = World.limit(45, strict: true); renamed.name = "Games"
            w.save(renamed, apps: [1], id: id)
            w.check(w.rule(id)?.plan.name == "Games", "renamed")
            w.check(w.rule(id)?.pending?.plan?.limitMinutes == 60 && w.rule(id)?.pending?.plan?.name == "Games",
                    "the waiting change stays, under the new name")
            return w
        },
        Scenario(name: "perm: a place block's days can be added during a lock-in; its circle can't change") {
            let w = World("perm-seq-place", at: 10, 0, strictLock: true)
            var place = RulePlan(name: "Library", kind: .place, days: Set(2...7), strict: false, places: [Permutations.library(radius: 150)])
            place.untilLeave = true
            let id = w.save(place, apps: [1])!
            _ = w.model.startLockIn(days: 1)
            w.settle()
            var sunday = place; sunday.days.insert(1)
            w.save(sunday, apps: [1], id: id)
            var bigger = sunday; bigger.places = [Permutations.library(radius: 300)]
            w.save(bigger, apps: [1], id: id, expect: "refused")
            return w
        },
        Scenario(name: "perm: a place block stopped by hand starts again when a lock-in starts while you're there") {
            let w = World("perm-seq-place-stop", at: 10, 0, strictLock: true)
            var place = RulePlan(name: "Library", kind: .place, days: Set(1...7), strict: false, places: [Permutations.library(radius: 150)])
            place.untilLeave = true
            let id = w.save(place, apps: [1])!
            w.cross(id, inside: true)
            w.check(w.blocked(.app(1)), "blocked on arriving")
            let stop = w.model.stop(id)
            w.settle()
            w.check(stop == .saved && !w.blocked(.app(1)), "stopped by hand: \(stop)")
            _ = w.model.startLockIn(days: 1)
            w.settle()
            w.check(w.blocked(.app(1)), "the lock-in starts it again (you're still there)")
            w.cross(id, inside: false)
            w.check(!w.blocked(.app(1)), "leaving ends it, as usual")
            w.checkNoStalls()
            return w
        },
        Scenario(name: "perm: adding a day to a place block that runs (timed, after you left) doesn't end it") {
            let w = World("perm-seq-place-days-running", at: 10, 0, strictLock: true)
            var place = RulePlan(name: "Gym", kind: .place, days: Set(2...7), strict: false, places: [Permutations.library(radius: 150)])
            place.untilLeave = false
            place.placeMinutes = 180
            let id = w.save(place, apps: [1])!
            w.cross(id, inside: true)
            w.pass(10)
            w.cross(id, inside: false)
            w.check(w.blocked(.app(1)), "a timed block keeps running after you leave")
            _ = w.model.startLockIn(days: 1)
            w.settle()
            w.check(w.model.stop(id) != .saved, "it can't be stopped during the lock-in")
            var plusSunday = place; plusSunday.days.insert(1)
            w.save(plusSunday, apps: [1], id: id)
            w.check(w.blocked(.app(1)), "adding Sunday didn't end it (the Opus recheck's loophole)")
            return w
        },
        Scenario(name: "perm: a limit counting from its registration hands nothing back when lowered") {
            let w = World("perm-seq-limit-fresh", at: 9, 0, strictLock: true)
            let id = w.save(World.limit(60, strict: false), apps: [1])!
            w.save(World.limit(60, strict: false, resetAt: TimeOfDay(8, 0)), apps: [1], id: id)   // new reset time: counts from now
            _ = w.model.startLockIn(days: 1)
            w.settle()
            w.pass(59, using: .app(1))
            w.save(World.limit(55, strict: false, resetAt: TimeOfDay(8, 0)), apps: [1], id: id)
            w.check(w.blocked(.app(1)), "59 minutes used, lowered to 55: used up at once")
            return w
        },
        Scenario(name: "perm: saving a time-out again and again with no use doesn't bring its break") {
            let w = World("perm-seq-timeout-saves", at: 9, 0, strictLock: true)
            let id = w.save(World.timeout(use: 240, rest: 10, strict: true), apps: [1])!
            _ = w.model.startLockIn(days: 1)
            w.settle()
            for n in 2...11 { w.save(World.timeout(use: 240, rest: 10, strict: true), apps: Array(1...n), id: id) }
            w.check(!w.blocked(.app(1)), "no break after ten saves with no use (the first fix charged a tenth each)")
            w.pass(5, using: .app(1))
            w.check(!w.blocked(.app(1)), "and none after 5 minutes of use")
            return w
        },
        Scenario(name: "perm: a place block stopped by hand comes back only until its own end") {
            let w = World("perm-seq-place-stop-late", at: 9, 0, strictLock: true)
            var place = RulePlan(name: "Gym", kind: .place, days: Set(1...7), strict: false, places: [Permutations.library(radius: 150)])
            place.untilLeave = false
            place.placeMinutes = 60
            let id = w.save(place, apps: [1])!
            w.cross(id, inside: true)
            _ = w.model.stop(id)
            w.settle()
            w.passUntil(14, 0)
            _ = w.model.startLockIn(days: 1)
            w.settle()
            w.check(!w.blocked(.app(1)), "its hour ended at 10:00: the lock-in doesn't start a new one")
            let w2 = World("perm-seq-place-stop-early", at: 9, 0, strictLock: true)
            let id2 = w2.save(place, apps: [1])!
            w2.cross(id2, inside: true)
            _ = w2.model.stop(id2)
            w2.settle()
            w2.pass(20)
            _ = w2.model.startLockIn(days: 1)
            w2.settle()
            w2.check(w2.blocked(.app(1)), "within its hour: back on at 09:20")
            w2.passUntil(10, 1)
            w2.check(!w2.blocked(.app(1)), "and off at its own end, 10:00")
            w.absorb(w2, as: "within its time")
            return w
        },
        Scenario(name: "perm: settings and Block now during a lock-in") {
            let w = World("perm-seq-settings", at: 10, 0, strictLock: true)
            _ = w.model.startLockIn(days: 1)
            w.settle()
            w.check(w.model.setStrictLock(false) != .saved && w.model.state.strictLock, "Strict lock can't be switched off")
            w.check(w.model.setDeletionProtection(true) == .saved, "deletion protection can be switched on")
            w.check(w.model.setDeletionProtection(false) != .saved, "deletion protection can't be switched off")
            w.check(w.model.startLockIn(days: 1) != .saved, "a lock-in can't be made shorter or the same")
            w.check(w.model.startLockIn(days: 3) == .saved, "a lock-in can be made longer")
            w.model.setHeadsUp(false)
            w.check(!w.model.state.headsUp, "heads-up can still be switched")
            let start = w.model.startSession(selection: FakeApps.selection(apps: [4]), domains: [], minutes: 30, strict: false)
            w.settle()
            w.check(start == .saved && w.blocked(.app(4)), "Block now can start: \(start)")
            w.check(w.model.stopSession() != .saved, "a Block now can't be stopped during a lock-in, even without Strict lock")
            let more = w.model.addToSession(FakeApps.selection(apps: [5]))
            w.settle()
            w.check(more == .saved && w.blocked(.app(5)), "apps can be added to it")
            w.pass(31)
            w.check(!w.blocked(.app(4)) && !w.blocked(.app(5)), "it ends on time")
            w.checkNoStalls()
            return w
        },
    ]
}
