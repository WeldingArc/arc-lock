// More of Arc Lock on a simulated iPhone: a slow iOS, Lock in, Strict lock and deletion protection, places, Screen
// Time switched off, the clock and daylight saving, and an upgrade from Josh's real iPhone data.
import CoreLocation
import FamilyControls
import Foundation

extension Scenarios {
    static let more: [Scenario] = [
        // MARK: a slow iOS (the 1.1.2 freeze)
        Scenario(name: "slow iOS: saving never waits, shields don't wait for monitors, no duplicates") {
            let w = World("slow-ios", at: 14, 10)
            w.save(World.timeout(use: 20, rest: 10), apps: [5])           // others already in effect
            w.save(World.limit(45), apps: [6])
            SimOS.shared.callDelay = 0.6                                  // ~30 s on a phone, scaled
            let started = Date()
            let o1 = w.model.save(plan: World.schedule((14, 0), (16, 0)), selection: FakeApps.selection(apps: [1]), id: nil)
            let o2 = w.model.save(plan: World.timeout(use: 20, rest: 10), selection: FakeApps.selection(apps: [2]), id: nil)
            let took = Date().timeIntervalSince(started)
            w.check(o1 == .saved && o2 == .saved, "both saved: \(o1), \(o2)")
            w.check(took < 0.3, "two saves returned in \(Int(took * 1000)) ms while iOS takes 0.6 s a call")
            ScreenTimeWork.shieldQueue.sync {}
            w.check(w.blocked(.app(1)), "the schedule shields before its monitor is registered")
            w.settle()
            w.check(w.rules.count == 4, "exactly 4 blocks, found \(w.rules.count)")
            let starts = SimOS.shared.calls.filter { $0.contains("start rule.") }
            let ids = Set(w.rules.map { "rule.\($0.id.uuidString.prefix(8))" })
            for id in ids {
                let n = starts.filter { $0.contains(id.prefix(13)) }.count
                w.check(n == 1, "\(id) registered once, \(n)×")
            }
            w.checkNoStalls()
            return w
        },
        Scenario(name: "edits: three quick saves of one block leave one block, registered for the last version") {
            let w = World("quick-edits", at: 9, 0)
            let id = w.save(World.limit(45), apps: [1])!
            for m in [40, 35, 30] { _ = w.model.save(plan: World.limit(m), selection: FakeApps.selection(apps: [1]), id: id) }
            w.settle()
            w.check(w.rules.count == 1, "one block, found \(w.rules.count)")
            w.check(w.rule(id)?.plan.limitMinutes == 30, "the last version (30) won")
            w.check(Monitoring.registration(id)?.limit == 30, "registered for 30, got \(String(describing: Monitoring.registration(id)?.limit))")
            w.pass(31, using: .app(1))
            w.check(w.blocked(.app(1)), "blocks at 30")
            return w
        },
        Scenario(name: "two blocks on one app: deleting one keeps the other's shield") {
            let w = World("two-on-one", at: 10, 0)
            let a = w.save(World.schedule((9, 0), (12, 0)), apps: [1])!
            w.save(World.schedule((9, 30), (11, 0)), apps: [1])
            w.check(w.blocked(.app(1)), "blocked by both")
            w.delete(a)
            w.check(w.blocked(.app(1)), "still blocked by the other")
            w.passUntil(11, 1)
            w.check(!w.blocked(.app(1)), "free after the second ends")
            return w
        },

        // MARK: time-outs in detail
        Scenario(name: "time-out: the break starts on the minute and ends when it said") {
            let w = World("timeout-timing", at: 9, 0)
            w.save(World.timeout(use: 20, rest: 10), apps: [1])
            let r = w.pass(21, using: .app(1))
            w.check(r.used == 20 && w.blocked(.app(1)), "20 minutes, then blocked: \(r)")
            let note = w.notifications.last { $0.id.hasPrefix("break.") }
            w.check(note?.body.contains("09:30") == true || note?.body.contains("9:30") == true,
                    "the heads-up says back at 9:30: \(note?.body ?? "none")")
            w.passUntil(9, 29)
            w.check(w.blocked(.app(1)), "still on the break at 9:29")
            w.passUntil(9, 31)
            w.check(!w.blocked(.app(1)), "free again by 9:31 with Arc Lock closed")
            w.checkNoStalls()
            return w
        },
        Scenario(name: "time-out with Arc Lock open: one heads-up per break") {
            let w = World("timeout-open", at: 9, 0)
            w.save(World.timeout(use: 20, rest: 10), apps: [1])
            w.pass(65, using: .app(1), appOpen: true)
            let breaks = w.notifications.filter { $0.id.hasPrefix("break.") }
            w.check(breaks.count == 2, "two break heads-ups, got \(breaks.count)")
            return w
        },
        Scenario(name: "time-out: End break frees the apps and the next stretch starts") {
            let w = World("timeout-endbreak", at: 9, 0)
            let id = w.save(World.timeout(use: 20, rest: 10), apps: [1])!
            w.pass(21, using: .app(1))
            w.check(w.blocked(.app(1)), "on a break")
            let o = w.model.stop(id)
            w.settle()
            w.check(o == .saved, "End break: \(o)")
            w.check(!w.blocked(.app(1)), "free at once")
            let r = w.pass(22, using: .app(1))
            w.check(abs(r.used - 20) <= 1, "a full new stretch before the next break, used \(r.used)")
            return w
        },

        // MARK: limits in detail
        Scenario(name: "limit: a 04:00 reset unlocks at 04:00, not midnight") {
            let w = World("limit-reset", at: 22, 0)
            w.save(World.limit(30, resetAt: TimeOfDay(4, 0)), apps: [1])
            w.pass(31, using: .app(1))
            w.check(w.blocked(.app(1)), "blocked at 30")
            w.passUntil(0, 30)
            w.check(w.blocked(.app(1)), "still blocked after midnight")
            w.passUntil(4, 2)
            w.check(!w.blocked(.app(1)), "free after 04:00")
            return w
        },

        // MARK: Strict lock, deletion protection, Lock in
        Scenario(name: "Strict lock on: a running strict block can't be deleted or loosened, only added to") {
            let w = World("strict-running", at: 10, 0, strictLock: true)
            let id = w.save(World.schedule((9, 0), (12, 0), strict: true), apps: [1])!
            w.check(w.blocked(.app(1)), "running")
            w.delete(id, expect: "refused")
            w.save(World.schedule((9, 0), (11, 0), strict: true), apps: [1], id: id, expect: "refused")
            w.save(World.schedule((9, 0), (12, 0), strict: true), apps: [1, 2], id: id)
            w.check(w.blocked(.app(2)), "an added app is blocked at once")
            w.check(FakeShields.deniesAppRemoval, "no deleting apps while it runs")
            w.check(FakeShields.holdsClock, "the clock stays automatic while it runs")
            w.passUntil(12, 1)
            w.check(!w.blocked(.app(1)), "lifted at its end")
            w.delete(id)
            w.check(w.rule(id) == nil, "deletable once it ended")
            return w
        },
        Scenario(name: "Strict lock switched off: a running strict block keeps it until its end") {
            let w = World("strict-off", at: 10, 0, strictLock: true)
            let id = w.save(World.schedule((9, 0), (12, 0), strict: true), apps: [1])!
            let o = w.model.setStrictLock(false)
            w.settle()
            w.check(o != .refused(""), "switching off is accepted: \(o)")
            w.delete(id, expect: "refused")
            w.passUntil(12, 1)
            w.save(World.schedule((9, 0), (10, 0)), apps: [1], id: id)
            w.check(w.rule(id)?.plan.end == TimeOfDay(10, 0), "freely editable after its end")
            return w
        },
        Scenario(name: "deletion protection: on, Arc Lock can't be deleted; off again at once with nothing strict") {
            let w = World("deletion-protection", at: 10, 0)
            let on = w.model.setDeletionProtection(true)
            w.settle()
            w.check(on == .saved && FakeShields.deniesAppRemoval, "on: \(on)")
            let off = w.model.setDeletionProtection(false)
            w.settle()
            w.check(off == .saved && !FakeShields.deniesAppRemoval, "off: \(off)")
            return w
        },
        Scenario(name: "Lock in: one day of no changes, then free") {
            let w = World("lockin", at: 10, 0, strictLock: true)          // Lock in needs Strict lock on
            let id = w.save(World.limit(45, strict: false), apps: [1])!
            let o = w.model.startLockIn(days: 1)
            w.settle()
            w.check(o == .saved, "started: \(o)")
            w.save(World.limit(60, strict: false), apps: [1], id: id, expect: "refused")
            w.delete(id, expect: "refused")
            w.check(FakeShields.deniesAppRemoval, "no deleting apps during it")
            w.pass(23 * 60)
            w.delete(id, expect: "refused")
            if let end = StateStore.load().lockInUntil {
                w.pass(Int(end.timeIntervalSince(VClock.now()) / 60) + 3)
            }
            w.delete(id)
            w.check(w.rule(id) == nil, "free once it ended")
            w.check(!FakeShields.deniesAppRemoval, "apps deletable again")
            return w
        },

        // MARK: Block now in detail
        Scenario(name: "Block now: apps added while it runs are blocked; a strict one can't be stopped") {
            let w = World("blocknow-more", at: 10, 0, strictLock: true)
            _ = w.model.startSession(selection: FakeApps.selection(apps: [1]), domains: [], minutes: 60, strict: true)
            w.settle()
            let add = w.model.addToSession(FakeApps.selection(apps: [1, 2]))
            w.settle()
            w.check(add == .saved && w.blocked(.app(2)), "added app blocked: \(add)")
            let stop = w.model.stopSession()
            w.check(stop != .saved, "a strict Block now can't be stopped: \(stop)")
            w.pass(61)
            w.check(!w.blocked(.app(1)) && !w.blocked(.app(2)), "both free at its end")
            return w
        },
        Scenario(name: "Block now: a non-strict one stops at once") {
            let w = World("blocknow-stop", at: 10, 0)
            _ = w.model.startSession(selection: FakeApps.selection(apps: [1]), domains: ["example.com"], minutes: 60, strict: false)
            w.settle()
            w.check(w.blocked(.app(1)) && FakeShields.blocks(domain: "example.com"), "app and site blocked")
            let stop = w.model.stopSession()
            w.settle()
            w.check(stop == .saved && !w.blocked(.app(1)) && !FakeShields.blocks(domain: "example.com"), "stopped: \(stop)")
            w.check(!w.monitors.contains("session"), "its end monitor is gone")
            return w
        },

        // MARK: places
        Scenario(name: "place: arriving blocks, leaving lifts") {
            let w = World("place-leave", at: 10, 0)
            var plan = RulePlan(kind: .place, places: [PlaceSpot(latitude: 37.5665, longitude: 126.978, name: "Library")])
            plan.untilLeave = true
            let id = w.save(plan, apps: [1])!
            w.check(!w.blocked(.app(1)), "not blocked before arriving")
            w.cross(id, inside: true)
            w.check(w.blocked(.app(1)), "blocked on arriving")
            w.pass(30)
            w.check(w.blocked(.app(1)), "still blocked while there")
            w.cross(id, inside: false)
            w.check(!w.blocked(.app(1)), "lifted on leaving")
            return w
        },
        Scenario(name: "place: one that lasts 30 minutes ends by itself with Arc Lock closed") {
            let w = World("place-timed", at: 10, 0)
            var plan = RulePlan(kind: .place, places: [PlaceSpot(latitude: 37.5665, longitude: 126.978, name: "Gym")])
            plan.untilLeave = false
            plan.placeMinutes = 30
            let id = w.save(plan, apps: [1])!
            w.cross(id, inside: true)
            w.check(w.blocked(.app(1)), "blocked on arriving")
            w.check(w.monitors.contains("plc.\(id.uuidString)"), "its end monitor is registered")
            w.pass(29)
            w.check(w.blocked(.app(1)), "still blocked at 29 min")
            w.pass(3)
            w.check(!w.blocked(.app(1)), "ended after 30 min")
            return w
        },

        // MARK: permissions
        Scenario(name: "Screen Time switched off in Settings: Arc Lock notices, then recovers") {
            let w = World("access-lost", at: 10, 0)
            SimOS.shared.authorized = false
            AuthorizationCenter.shared.authorizationStatus = .denied
            AuthorizationCenter.shared.denyNext = true
            let id = w.save(World.limit(45), apps: [1])!
            w.check(w.model.accessLost || !w.model.isAuthorized, "the app knows access is gone")
            SimOS.shared.authorized = true
            AuthorizationCenter.shared.authorizationStatus = .approved
            w.settle()
            // back from Settings: the "Screen Time access is off" screen checks again as the app becomes active
            w.model.recheckScreenTime()
            w.openApp()
            w.check(w.model.isAuthorized, "authorized again")
            w.check(w.monitors.contains("rule.\(id.uuidString)"), "the block is registered once access is back")
            return w
        },

        // MARK: the clock
        Scenario(name: "clock: a strict block keeps the clock automatic; a non-strict one doesn't") {
            let w = World("clock-hold", at: 10, 0, strictLock: true)
            w.save(World.schedule((9, 0), (11, 0), strict: false), apps: [1])
            w.check(!FakeShields.holdsClock, "non-strict: the clock can be set")
            w.save(World.schedule((9, 0), (12, 0), strict: true), apps: [2])
            w.check(FakeShields.holdsClock, "strict: the clock stays automatic")
            w.passUntil(12, 2)
            // by design the clock stays automatic while any strict block exists, so it can't be wound past one
            w.check(FakeShields.holdsClock, "still held while the strict block exists")
            if let strictOne = w.rules.first(where: { $0.plan.strict })?.id { w.delete(strictOne) }
            w.check(!FakeShields.holdsClock, "free once no strict block is left")
            return w
        },

        // MARK: daylight saving (run in America/Los_Angeles: tools/run_scenarios.py does)
        Scenario(name: "dst: a limit resets at midnight on the spring-forward day") {
            let w = World("dst-spring", at: 21, 0, day: 7, month: 3)
            w.save(World.limit(30), apps: [1])
            w.pass(31, using: .app(1))
            w.check(w.blocked(.app(1)), "blocked at 30 on March 7")
            w.passUntil(0, 2)
            w.check(!w.blocked(.app(1)), "free after midnight on March 8")
            w.pass(30, using: .app(1))
            w.pass(1, using: .app(1))
            w.check(w.blocked(.app(1)), "a fresh 30 minutes, then blocked")
            return w
        },
        Scenario(name: "dst: a 01:00–04:00 schedule on the spring-forward day blocks and ends") {
            let w = World("dst-schedule", at: 23, 0, day: 7, month: 3)
            w.save(World.schedule((1, 0), (4, 0)), apps: [1])
            w.passUntil(1, 30)
            w.check(w.blocked(.app(1)), "blocked at 01:30")
            w.passUntil(3, 30)
            w.check(w.blocked(.app(1)), "blocked at 03:30 (02:00–03:00 doesn't exist)")
            w.passUntil(4, 2)
            w.check(!w.blocked(.app(1)), "free after 04:00")
            return w
        },
        Scenario(name: "dst: a limit resets once on the fall-back day (25 hours)") {
            let w = World("dst-fall", at: 22, 0, day: 31, month: 10)
            w.save(World.limit(30), apps: [1])
            w.pass(31, using: .app(1))
            w.check(w.blocked(.app(1)), "blocked at 30 on October 31")
            w.passUntil(0, 2)
            w.check(!w.blocked(.app(1)), "free after midnight on November 1")
            w.pass(31, using: .app(1))
            w.check(w.blocked(.app(1)), "blocked again at 30 on November 1")
            w.pass(3 * 60)
            w.check(w.blocked(.app(1)), "still blocked through the repeated hour")
            return w
        },

        // MARK: upgrade from 1.1.1 (what App Store users have now)
        Scenario(name: "upgrade: a 1.1.1 time-out keeps its stretch through the update, then registers the new way") {
            let w = World("upgrade-111", at: 10, 0)
            let id = w.save(World.timeout(use: 20, rest: 10), apps: [1])!
            w.registerAs111(id)
            w.pass(5, using: .app(1))                           // used under 1.1.1
            let before = SimOS.shared.calls.count
            w.restartApp()                                      // the update opens
            let again = SimOS.shared.calls.dropFirst(before).filter { $0.contains("start rule.\(id.uuidString.prefix(8))") }
            w.check(again.isEmpty, "not registered again on opening: its 5 minutes still count")
            let r = w.pass(16, using: .app(1))
            w.check(abs(r.used - 15) <= 1 && w.blocked(.app(1)), "the break comes at 20 minutes in all (5 + 15), used \(r.used)")
            w.pass(11)
            w.check(!w.blocked(.app(1)), "free after the break")
            w.check(SimOS.shared.events(for: Names.activity(id)).count == 10, "registered the new way (10 checkpoints) after its break")
            w.checkNoStalls()
            return w
        },

        // MARK: upgrade from real data
        Scenario(name: "upgrade: Josh's iPhone data (2026-11-30) loads intact and its waiting deletions land at midnight") {
            let w = World("upgrade-phone", at: 3, 30, day: 30, month: 11)
            guard w.loadFixture("phone-2026-11-30.json") else { return w }
            let state = StateStore.load()
            w.check(state.rules.count == 5, "5 blocks read, got \(state.rules.count)")
            w.check(state.unreadRules.isEmpty, "nothing unreadable")
            let pending = state.rules.filter { $0.pending != nil }.count
            w.check(pending == 3, "3 deletions waiting, got \(pending)")
            let youtube = state.rules.first { $0.plan.name == "YouTube" }
            w.check(youtube?.selection.applicationTokens.count == 6, "the YouTube time-out still has its 6 apps")
            // what iOS held on the phone, then the new version opens
            w.registerLikePhone()
            let before = SimOS.shared.calls.count
            w.restartApp()
            let restarts = SimOS.shared.calls.dropFirst(before).filter { $0.contains("start rule.66ADFCFE") }
            w.check(restarts.isEmpty, "opening the new version doesn't restart the YouTube time-out's count")
            w.passUntil(0, 3)
            let after = StateStore.load()
            w.check(after.rules.count == 2, "2 blocks left after midnight, got \(after.rules.count)")
            w.check(Set(after.rules.map(\.plan.name)) == ["YouTube", "Instagram"], "YouTube and Instagram stay")
            w.check(!w.monitors.contains { $0.hasPrefix("rule.F37FF041") || $0.hasPrefix("rule.CFA50551") || $0.hasPrefix("rule.B3866410") },
                    "the deleted ones' monitors are gone: \(w.monitors)")
            return w
        },
        Scenario(name: "looks: Dusk until one is picked; a saved Navy, Graphite or Paper loads as Midnight, Forest or Plum as Dusk") {
            let w = World("themes", at: 10, 0)
            let before = AppGroup.defaults.string(forKey: ArcTheme.key)
            for (saved, expect) in [("forest", ArcTheme.dusk), ("plum", .dusk), ("navy", .midnight), ("graphite", .midnight),
                                    ("paper", .midnight), ("sky", .sky), ("dusk", .dusk), ("midnight", .midnight), ("aurora", .aurora)] {
                AppGroup.defaults.set(saved, forKey: ArcTheme.key)
                w.check(ArcTheme.current == expect, "saved \"\(saved)\" loads as \(expect.rawValue), found \(ArcTheme.current.rawValue)")
            }
            AppGroup.defaults.removeObject(forKey: ArcTheme.key)
            w.check(ArcTheme.current == .dusk, "nothing saved loads as Dusk")
            w.check(ArcTheme.looks == [.dusk, .midnight, .aurora, .sky] && ArcTheme.looks.allSatisfy(\.isGlass) && !ArcTheme.current.isLight,
                    "the four looks, all glass, none light")
            w.check(ArcTheme.iconThemes == [.navy, .graphite, .paper] && ArcTheme.looks.allSatisfy { $0.iconName == nil },
                    "the app icons stay Navy (primary), Graphite and Paper; the looks keep the primary icon")
            w.check(!ArcTheme.iconThemes.contains { $0.iconName == "AppIcon-Forest" || $0.iconName == "AppIcon-Plum" },
                    "no theme offers the removed icons")
            if let before { AppGroup.defaults.set(before, forKey: ArcTheme.key) }
            return w
        },
    ]
}
