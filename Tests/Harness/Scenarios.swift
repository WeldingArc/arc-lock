// Arc Lock end to end on a simulated iPhone: every kind of block added, used, edited and deleted through the real
// app model, with the real monitor extension answering iOS's callbacks. Run with `python3 tools/run_scenarios.py`.
import FamilyControls
import Foundation

@MainActor
struct Scenario {
    let name: String
    let run: () -> World
}

@MainActor
enum Scenarios {
    static let all: [Scenario] = [
        // MARK: schedules
        Scenario(name: "schedule: saved during its window blocks at once and lifts at its end") {
            let w = World("schedule-now", at: 14, 10)
            let id = w.save(World.schedule((14, 0), (16, 0), domains: ["example.com"]), apps: [1])
            w.check(w.rules.count == 1, "one block saved, found \(w.rules.count)")
            w.check(w.blocked(.app(1)), "app blocked right after Save")
            w.check(FakeShields.blocks(domain: "example.com"), "typed website blocked right after Save")
            w.check(w.monitors.contains("rule.\(id!.uuidString)"), "its monitor is registered")
            w.passUntil(15, 59)
            w.check(w.blocked(.app(1)), "still blocked at 15:59")
            w.passUntil(16, 1)
            w.check(!w.blocked(.app(1)), "lifted after 16:00 with Arc Lock closed")
            w.check(!FakeShields.blocks(domain: "example.com"), "typed website lifted after 16:00")
            w.passUntil(14, 1)
            w.check(w.blocked(.app(1)), "blocked again the next day at 14:00")
            w.delete(id!)
            w.check(!w.blocked(.app(1)), "deleting it (Strict lock off) lifts it at once")
            w.check(!w.monitors.contains("rule.\(id!.uuidString)"), "its monitor is gone")
            w.check(w.rules.isEmpty, "no block left")
            w.checkNoStalls()
            return w
        },
        Scenario(name: "schedule: saved before its window starts on time with Arc Lock closed") {
            let w = World("schedule-later", at: 10, 0)
            w.save(World.schedule((14, 0), (16, 0)), apps: [1])
            w.check(!w.blocked(.app(1)), "not blocked at 10:00")
            w.passUntil(13, 57)
            w.check(!w.blocked(.app(1)), "not blocked at 13:57")
            w.passUntil(14, 1)
            w.check(w.blocked(.app(1)), "blocked by 14:01")
            w.check(w.notifications.contains { $0.body.contains("Starts in 5 minutes") || $0.id.hasPrefix("soon.") },
                    "a 'starts in 5 minutes' heads-up came")
            w.passUntil(16, 1)
            w.check(!w.blocked(.app(1)), "lifted after 16:00")
            w.checkNoStalls()
            return w
        },
        Scenario(name: "schedule: overnight window runs across midnight") {
            let w = World("schedule-overnight", at: 21, 0)
            w.save(World.schedule((22, 0), (7, 0)), apps: [1])
            w.passUntil(22, 1)
            w.check(w.blocked(.app(1)), "blocked at 22:01")
            w.passUntil(0, 30)
            w.check(w.blocked(.app(1)), "still blocked at 00:30")
            w.passUntil(6, 59)
            w.check(w.blocked(.app(1)), "still blocked at 06:59")
            w.passUntil(7, 1)
            w.check(!w.blocked(.app(1)), "lifted after 07:00")
            return w
        },

        // MARK: daily limits
        Scenario(name: "limit: 45 minutes a day blocks at 45 and unlocks at midnight") {
            let w = World("limit-basic", at: 9, 0)
            w.save(World.limit(45), apps: [1])
            let r1 = w.pass(44, using: .app(1))
            w.check(r1.used == 44 && !w.blocked(.app(1)), "44 minutes usable, got \(r1)")
            w.check(w.notifications.contains { $0.body.contains("5 minutes left") }, "a '5 minutes left' heads-up came")
            let r2 = w.pass(30, using: .app(1))
            w.check(r2.used == 1 || r2.used == 2, "only the 45th minute (±1) was usable, used \(r2.used)")
            w.check(w.blocked(.app(1)), "blocked once 45 minutes were used")
            w.passUntil(23, 58)
            w.check(w.blocked(.app(1)), "still blocked at 23:58")
            w.passUntil(0, 2)
            w.check(!w.blocked(.app(1)), "usable again after midnight")
            let r3 = w.pass(30, using: .app(1))
            w.check(r3.used == 30, "a fresh 45 minutes the next day, used \(r3.used) of 30")
            w.checkNoStalls()
            return w
        },
        Scenario(name: "limit: set after its time is used up locks at once") {
            let w = World("limit-already-used", at: 9, 0)
            w.pass(50, using: .app(1))
            w.save(World.limit(45), apps: [1])
            w.pass(2, using: .app(1))
            w.check(w.blocked(.app(1)), "blocked within 2 minutes of saving (use from earlier today counts)")
            return w
        },

        // MARK: time-outs
        Scenario(name: "time-out: 20 min of use, then a 10-min break, again and again") {
            let w = World("timeout-cycle", at: 9, 0)
            w.save(World.timeout(use: 20, rest: 10), apps: [1])
            let r = w.pass(65, using: .app(1))
            // 20 used, 10 blocked, 20 used, 10 blocked, 5 used
            w.check(abs(r.used - 45) <= 2, "used about 45 of 65 minutes, got \(r.used)")
            w.check(abs(r.blocked - 20) <= 2, "blocked about 20 minutes, got \(r.blocked)")
            let breaks = w.notifications.filter { $0.id.hasPrefix("break.") }
            w.check(breaks.count == 2, "two break heads-ups, got \(breaks.count)")
            w.checkNoStalls()
            return w
        },
        Scenario(name: "time-out: use of all its apps and sites adds up, and all are blocked together") {
            let w = World("timeout-combined", at: 9, 0)
            w.save(World.timeout(use: 20, rest: 10), apps: [1, 2, 3], webs: [1])
            w.pass(8, using: .app(1))
            w.pass(7, using: .app(2))
            let r = w.pass(10, using: .web(1))
            w.check(abs(r.used - 5) <= 1, "the site was usable only for the last 5 minutes of the 20, got \(r.used)")
            w.check(w.blocked(.app(1)) && w.blocked(.app(2)) && w.blocked(.app(3)) && w.blocked(.web(1)),
                    "all three apps and the site are on the break")
            w.pass(6)
            w.check(!w.blocked(.app(1)) && !w.blocked(.app(3)) && !w.blocked(.web(1)), "all usable again after the 10-min break")
            return w
        },
        Scenario(name: "time-out: two time-outs on the same app count separately") {
            let w = World("timeout-separate", at: 9, 0)
            let a = w.save(World.timeout(use: 20, rest: 10), apps: [1])
            let b = w.save(World.timeout(use: 30, rest: 5), apps: [1])
            w.pass(20, using: .app(1))
            w.check(w.blocked(.app(1)), "the 20-min one starts its break")
            w.check(w.status(a).map { if case .onBreak = $0 { true } else { false } } == true, "A is on a break")
            w.check(w.status(b).map { if case .onBreak = $0 { false } else { true } } == true, "B isn't")
            w.pass(10, using: .app(1))
            let r = w.pass(12, using: .app(1))
            w.check(w.status(b).map { if case .onBreak = $0 { true } else { false } } == true || r.blocked > 0,
                    "B reached its 30 minutes of use and took its break")
            return w
        },

        // MARK: edits and deletions
        Scenario(name: "edit: a looser limit waits for the reset, a stricter one applies now") {
            let w = World("edit-direction", at: 10, 0, strictLock: true)
            let id = w.save(World.limit(45, strict: true), apps: [1])!
            w.save(World.limit(60, strict: true), apps: [1], id: id, expect: "scheduled")
            w.check(w.rule(id)?.plan.limitMinutes == 45, "still 45 until midnight")
            w.check(w.rule(id)?.pending?.plan?.limitMinutes == 60, "60 is waiting")
            w.save(World.limit(30, strict: true), apps: [1], id: id)
            w.check(w.rule(id)?.plan.limitMinutes == 30, "30 applies at once")
            w.passUntil(0, 2)
            w.check(w.rule(id)?.pending == nil, "nothing waiting after midnight")
            return w
        },
        Scenario(name: "delete: a strict block counting waits for its reset, then goes") {
            let w = World("delete-strict", at: 10, 0, strictLock: true)
            let id = w.save(World.limit(45, strict: true), apps: [1])!
            w.pass(10, using: .app(1))
            w.delete(id, expect: "scheduled")
            w.check(w.rule(id) != nil, "still there before midnight")
            w.pass(40, using: .app(1))
            w.check(w.blocked(.app(1)), "still enforced while waiting to be deleted")
            w.passUntil(0, 2)
            w.check(w.rule(id) == nil, "deleted at midnight")
            w.check(!w.blocked(.app(1)), "its shield is gone")
            w.check(!w.monitors.contains("rule.\(id.uuidString)"), "its monitor is gone")
            return w
        },

        // MARK: Block now
        Scenario(name: "Block now: blocks at once and ends by itself") {
            let w = World("blocknow", at: 10, 0)
            let o = w.model.startSession(selection: FakeApps.selection(apps: [2]), domains: [], minutes: 30, strict: false)
            w.settle()
            w.check(o == .saved, "started: \(o)")
            w.check(w.blocked(.app(2)), "blocked at once")
            w.check(w.monitors.contains("session"), "its end monitor is registered")
            w.pass(29)
            w.check(w.blocked(.app(2)), "still blocked at 29 min")
            w.pass(3)
            w.check(!w.blocked(.app(2)), "lifted at its end with Arc Lock closed")
            w.checkNoStalls()
            return w
        },

        // MARK: iOS misbehaving
        Scenario(name: "iOS: thresholds firing right after registration never block early") {
            let w = World("ios-early", at: 9, 0)
            // the false alarms come during the registration and use up its events (iOS sends each once)
            SimOS.shared.earlyThresholds = true
            SimOS.shared.earlyNext = 1
            let id = w.save(World.timeout(use: 20, rest: 10), apps: [1])!
            w.check(!w.blocked(.app(1)), "no break from the false alarms")
            w.check((AppGroup.defaults.stringArray(forKey: "diag.log") ?? []).contains { $0.contains("re-arm \(id.uuidString.prefix(8))") }
                    || SimOS.shared.calls.filter { $0.contains("start rule.\(id.uuidString.prefix(8))") }.count >= 2,
                    "re-armed once the registration was done")
            let r = w.pass(25, using: .app(1))
            w.check(abs(r.used - 20) <= 2, "the real 20 minutes still end in a break, used \(r.used)")
            w.checkNoStalls()
            return w
        },
        Scenario(name: "iOS: one dropped connection is retried") {
            let w = World("ios-dropped", at: 9, 0)
            SimOS.shared.dropNext = 1
            let id = w.save(World.limit(45), apps: [1])!
            w.check(w.monitors.contains("rule.\(id.uuidString)"), "registered after the retry")
            return w
        },
        Scenario(name: "iOS: two dropped connections are tried again soon") {
            let w = World("ios-dropped-twice", at: 9, 0)
            SimOS.shared.dropNext = 2
            let id = w.save(World.limit(45), apps: [1])!
            w.pass(2, appOpen: true)
            w.check(w.monitors.contains("rule.\(id.uuidString)"), "registered within 2 minutes with Arc Lock open")
            return w
        },

        // MARK: capacity
        Scenario(name: "capacity: 18 blocks fit, a 19th is refused") {
            let w = World("capacity", at: 9, 0)
            for i in 0..<18 { w.save(World.limit(30 + i), apps: [i + 1]) }
            w.check(w.rules.count == 18, "18 saved, got \(w.rules.count)")
            w.save(World.limit(60), apps: [40], expect: "refused")
            w.check(w.monitors.count <= 20, "iOS's 20-monitor cap kept: \(w.monitors.count)")
            return w
        },
    ]
}

@main
@MainActor
enum Harness {
    static func main() {
        let filter = CommandLine.arguments.dropFirst().first
        var failed = 0, passed = 0, checks = 0
        let started = Date()
        print("Arc Lock scenarios — simulated iPhone, time zone \(TimeZone.current.identifier)")
        // daylight-saving scenarios run in a time zone that has it (tools/run_scenarios.py runs them separately)
        let dstZone = TimeZone.current.identifier == "America/Los_Angeles"
        for s in Scenarios.all + Scenarios.more + Permutations.all + Scenarios.upgrades + Scenarios.upgradeEdits + Scenarios.widgets + Scenarios.screenTime where s.name.hasPrefix("dst:") == dstZone
            && (filter.map({ s.name.localizedCaseInsensitiveContains($0) }) ?? true) {
            let w = s.run()
            checks += w.checks
            if w.failures.isEmpty {
                passed += 1
                print("PASS  \(s.name)  (\(w.checks) checks)")
                if ProcessInfo.processInfo.environment["HARNESS_VERBOSE"] != nil {
                    for n in w.notes { print("      · \(n)") }
                } else if !w.notes.isEmpty {
                    print("      · \(w.notes.count) expected differences, each with its reason (HARNESS_VERBOSE=1 lists them)")
                }
            } else {
                failed += 1
                print("FAIL  \(s.name)")
                for f in w.failures { print("      - \(f)") }
                for n in w.notes { print("      · \(n)") }
                if ProcessInfo.processInfo.environment["HARNESS_VERBOSE"] != nil {
                    for l in SimOS.shared.calls.suffix(40) { print("        os: \(l)") }
                    for l in (AppGroup.defaults.stringArray(forKey: "diag.log") ?? []).suffix(30) { print("        log: \(l)") }
                }
            }
        }
        print("\n\(passed) passed, \(failed) failed, \(checks) checks, \(Int(Date().timeIntervalSince(started))) s")
        exit(failed == 0 ? 0 : 1)
    }
}
