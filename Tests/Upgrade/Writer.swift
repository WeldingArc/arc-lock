// The upgrade fixtures' writer: compiled with an OLDER release's own code (its Core, Shared, monitor extension, app model
// and place watcher) and today's fake iOS, by tools/make_upgrade_fixtures.py. It sets up blocks the way that release's
// screens do (through its app model), lets the simulated person use their apps, and at the moment of the update saves
// everything an iPhone keeps across it: the App Group's data, iOS's monitors with their counts, the shields. Then it
// carries on with that release for a few hours, recording what it enforces and shows, so the new version can be
// checked against it from the same moment (Tests/Harness/Upgrades.swift). Never part of the app.
//
// Flags: V103, V110, V111 or V112 (the release), PLACES and RESETS (1.1.0 on: place blocks, reset times),
// LOCKIN14 (1.1.1 on: lock-ins of at most 14 days), FRESH (1.1.1 on: limits count the whole day).
import CoreLocation
import FamilyControls
import Foundation

@main
@MainActor
enum Writer {
    static func main() {
        let env = ProcessInfo.processInfo.environment
        guard let out = env["UPGRADE_OUT"], let version = env["UPGRADE_VERSION"] else {
            print("UPGRADE_OUT and UPGRADE_VERSION must be set"); exit(2)
        }
        let filter = CommandLine.arguments.dropFirst().first
        var written = 0
        for world in Worlds.all where filter.map({ world.name.contains($0) }) ?? true {
            let w = OldWorld(world.name)
            guard let steps = world.build(w) else { continue }      // not in this release
            w.finish(steps: steps, version: version, to: "\(out)/\(world.name).json", about: world.about)
            print("wrote \(version)/\(world.name).json  (\(w.rules.count) blocks)")
            written += 1
        }
        print("\(written) fixtures")
        exit(written > 0 ? 0 : 1)
    }
}

struct WorldSpec {
    let name: String
    let about: String
    /// Sets the world up with the old release; returns the steps after the update, or nil if the release can't have it.
    let build: (OldWorld) -> [Step]?
}

/// One simulated iPhone running the old release.
@MainActor
final class OldWorld {
    let name: String
    private(set) var model: AppModel!
    var calendar: Calendar { .autoupdatingCurrent }
    /// The ids of blocks by the names the world gave them (also saved in the fixture, to explain its checks).
    private(set) var ids: [String: UUID] = [:]
    var notes: [String] = []

    init(_ name: String) {
        self.name = name
        for key in AppGroup.defaults.dictionaryRepresentation().keys { AppGroup.defaults.removeObject(forKey: key) }
        SimOS.shared.reset()
        FakeShields.reset()
        UNUserNotificationCenter.shared.reset()
    }

    /// Starts the iPhone at hour:minute on 2026-12-02 (a Wednesday) unless `day` says otherwise, with Arc Lock set up.
    func start(at hour: Int, _ minute: Int = 0, day: Int = 2, strictLock: Bool = true, deletionProtection: Bool = true,
               headsUp: Bool = true) {
        VClock.set(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!)
        var s = ArcState()
        s.onboarded = true
        s.strictLock = strictLock
        s.deletionProtection = deletionProtection
        s.headsUp = headsUp
        StateStore.save(s)
        model = AppModel()
        settle()
    }

    func settle() {
        for _ in 0..<4 {
            SimOS.shared.waitForCallbacks()
            var n = 0
            while n < 100, CFRunLoopRunInMode(.defaultMode, 0, true) == .handledSource { n += 1 }
            _ = CFRunLoopRunInMode(.defaultMode, 0.001, false)
        }
    }

    var rules: [Rule] { StateStore.load().rules }
    func id(_ name: String) -> UUID { ids[name]! }

    /// Lets time pass until hour:minute (today, or tomorrow if that's past), the person trying to use `thing`.
    func until(_ hour: Int, _ minute: Int = 0, using thing: Thing? = nil) {
        let now = VClock.now()
        var target = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now)!
        if target <= now { target = calendar.date(byAdding: .day, value: 1, to: target)! }
        _ = SimOS.shared.advance(to: target, using: thing) { delivered in if delivered { settle() } }
        settle()
    }

    func open() { model.didBecomeActive(); settle() }

    /// Saves a block as the old editor's Save did, under `key` (a name for the fixture's notes).
    @discardableResult
    func save(_ key: String, _ plan: RulePlan, apps: [Int] = [], webs: [Int] = [], cats: [Int] = []) -> UUID? {
        let before = Set(rules.map(\.id))
        let o = model.save(plan: plan, selection: FakeApps.selection(apps: apps, webs: webs, cats: cats), id: nil)
        settle()
        guard case .saved = o, let id = Set(rules.map(\.id)).subtracting(before).first else {
            fatalError("\(name): \(key) wasn't saved: \(o)")
        }
        ids[key] = id
        return id
    }

    /// Edits a block (the old editor's Save on an existing one). Returns the outcome as text.
    @discardableResult
    func edit(_ key: String, _ change: (inout RulePlan) -> Void, apps: [Int]? = nil) -> String {
        guard let r = rules.first(where: { $0.id == id(key) }) else { fatalError("\(name): no \(key)") }
        var p = r.plan
        change(&p)
        let sel = apps.map { FakeApps.selection(apps: $0) } ?? r.selection
        let o = model.save(plan: p, selection: sel, id: r.id)
        settle()
        notes.append("\(key) edited at \(Fmt2.time(VClock.now())): \(o)")
        return "\(o)"
    }

    func delete(_ key: String) {
        let o = model.delete(id(key))
        settle()
        notes.append("\(key) deleted at \(Fmt2.time(VClock.now())): \(o)")
    }

    func stop(_ key: String) {
        let o = model.stop(id(key))
        settle()
        notes.append("\(key) stopped by hand at \(Fmt2.time(VClock.now())): \(o)")
    }

    #if PLACES
    func cross(_ id: UUID, spot: Int, inside: Bool) {
        let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: 37.5665, longitude: 126.978), radius: 150,
                                      identifier: "\(id.uuidString)#\(spot)")
        if inside {
            PlaceWatcher.shared.locationManager(CLLocationManager(), didEnterRegion: region)
        } else {
            PlaceWatcher.shared.locationManager(CLLocationManager(), didExitRegion: region)
        }
        settle()
    }
    #endif

    // MARK: what the old release shows

    func view() -> [String: Any] {
        let m = model!
        let now = VClock.now()
        var blocks: [[String: Any]] = []
        for r in m.state.rules {
            var b: [String: Any] = [
                "id": r.id.uuidString, "kind": r.plan.kind.rawValue, "status": "\(m.status(r))",
                "level": m.usageLevel(r), "access": "\(m.access(r))", "canStop": m.canStop(r),
                "blocking": Engine.isBlocking(r, now: now),
            ]
            #if V103
            b["strict"] = m.state.isStrict(r.plan, now: now)
            #else
            b["strict"] = m.state.isStrict(r, now: now)
            b["hold"] = m.strictHold(r).map { $0.timeIntervalSince1970 as Any } ?? NSNull()
            #endif
            blocks.append(b)
        }
        var v: [String: Any] = [
            "now": now.timeIntervalSince1970, "blocks": blocks, "lockInActive": m.lockInActive,
            "strictLock": m.state.strictLock, "deletionProtection": m.state.deletionProtection,
            "session": m.activeSession.map { ["endsAt": $0.endsAt.timeIntervalSince1970, "canStop": m.canStopSession,
                                               "strict": m.state.isStrict($0, now: now)] as [String: Any] } as Any? ?? NSNull(),
            "blockingNow": m.blockingNow.map { $0.until.timeIntervalSince1970 },
        ]
        #if V103
        v["nextStart"] = m.nextStart.map { $0.at.timeIntervalSince1970 as Any } ?? NSNull()
        #else
        v["nextStart"] = m.nextStart.map { ["id": $0.rule.id.uuidString, "at": $0.at.timeIntervalSince1970] as [String: Any] } as Any? ?? NSNull()
        v["held"] = m.heldRules.map(\.id.uuidString)
        v["sessionHeld"] = m.sessionHeld
        #endif
        return v
    }

    // MARK: the update

    /// The moment of the update: saves what the iPhone keeps, then lets the old release carry on through `steps` (a
    /// fresh start of the app first, as after an update) and records what it does.
    func finish(steps: [Step], version: String, to path: String, about: String) {
        settle()
        var fixture: [String: Any] = [
            "version": version, "world": name, "about": about, "clock": VClock.now().timeIntervalSince1970,
            "timeZone": TimeZone.current.identifier,
            "defaults": GroupSnapshot.dump(), "ios": SimOS.shared.snapshot(), "shields": FakeShields.snapshot(),
            "blocks": ids.mapValues(\.uuidString), "notes": notes, "steps": steps.map(\.json),
        ]
        // the old release, opened again at the same moment, then following the same steps
        model = AppModel()
        settle()
        let rec = Recorder()
        rec.look("update", openAndLook())
        StepRunner.run(steps, recorder: rec, settle: settle, open: { self.openAndLook() }, cross: { id, spot, inside in
            #if PLACES
            self.cross(id, spot: spot, inside: inside)
            #endif
        })
        fixture["old"] = rec.json
        UpgradeJSON.write(fixture, to: path)
    }

    private func openAndLook() -> [String: Any] {
        open()
        return view()
    }
}

// MARK: - Plans, the way each release builds them

func plan(_ kind: RuleKind, name: String = "", from start: (Int, Int) = (9, 0), to end: (Int, Int) = (17, 0),
          days: Set<Int> = Set(1...7), minutes: Int = 30, rest: Int = 10, domains: [String] = [], strict: Bool = true,
          isOn: Bool = true, resetAt: (Int, Int) = (0, 0), places: [PlaceSpec] = [], untilLeave: Bool = true,
          placeMinutes: Int = 60) -> RulePlan {
    #if RESETS
    return RulePlan(name: name, kind: kind, isOn: isOn, start: TimeOfDay(start.0, start.1), end: TimeOfDay(end.0, end.1),
                    days: days, limitMinutes: minutes, domains: domains, breakMinutes: rest, strict: strict,
                    resetAt: TimeOfDay(resetAt.0, resetAt.1),
                    places: places.map { PlaceSpot(latitude: $0.lat, longitude: $0.lon, radius: $0.radius, name: $0.name) },
                    untilLeave: untilLeave, placeMinutes: placeMinutes)
    #else
    return RulePlan(name: name, kind: kind, isOn: isOn, start: TimeOfDay(start.0, start.1), end: TimeOfDay(end.0, end.1),
                    days: days, limitMinutes: minutes, domains: domains, breakMinutes: rest, strict: strict)
    #endif
}

struct PlaceSpec {
    var lat: Double, lon: Double, radius: Double, name: String
}

let weekdays: Set<Int> = [2, 3, 4, 5, 6]
let notWednesday: Set<Int> = [1, 2, 3, 5, 6, 7]

// MARK: - The worlds

@MainActor
enum Worlds {
    static let all: [WorldSpec] = [mixed, places, pending, strictOff, lockIn, lockInShort, settings, overnight, blockNow,
                                   offHour, fresh, full]

    /// Every kind of block in the middle of something, Wednesday 14:10.
    static let mixed = WorldSpec(name: "mixed", about: "schedules running, waiting, stopped and off; limits counting, used up, stopped and resting; time-outs mid-stretch, on a break and after End break; a strict Block now; theme Plum") { w in
        w.start(at: 9, 0)
        AppGroup.defaults.set("plum", forKey: ArcTheme.key)      // by name: 1.2.0 removed Plum (it loads as Sky there)
        w.save("schedule running strict", plan(.schedule, name: "Deep work", from: (14, 0), to: (16, 0), domains: ["example.com"]), apps: [1], webs: [1])
        w.save("schedule overnight weekdays", plan(.schedule, name: "Night", from: (22, 0), to: (7, 0), days: weekdays, strict: false), apps: [2])
        w.save("schedule stopped by hand", plan(.schedule, name: "Lunch", from: (13, 0), to: (15, 0), strict: false), apps: [3], cats: [1])
        w.save("schedule switched off", plan(.schedule, name: "Morning", from: (9, 30), to: (10, 30), isOn: false), cats: [2])
        w.save("limit counting", plan(.limit, name: "Video", minutes: 45), apps: [4])
        w.save("limit used up", plan(.limit, name: "News", minutes: 30, domains: ["news.example"]), apps: [5])
        w.save("limit stopped by hand", plan(.limit, name: "Games", minutes: 60, strict: false), apps: [6])
        w.save("limit resting today", plan(.limit, name: "Weekend shows", days: notWednesday, minutes: 90), apps: [11])
        w.save("time-out mid-stretch", plan(.timeout, name: "Short videos", minutes: 20, rest: 10), apps: [7])
        w.save("time-out on a break", plan(.timeout, name: "Chat", minutes: 15, rest: 5), apps: [8])
        w.save("time-out after End break", plan(.timeout, name: "Feeds", minutes: 10, rest: 30, strict: false), apps: [9])
        w.until(9, 20, using: .app(4))                       // 20 of 45
        w.until(9, 51, using: .app(5))                       // used up at 30
        w.until(10, 52, using: .app(6))                      // used up at 60
        w.stop("limit stopped by hand")
        w.until(13, 20)
        w.stop("schedule stopped by hand")
        w.until(13, 31, using: .app(9))                      // a break of 30 from ~13:30
        w.until(13, 35)
        w.stop("time-out after End break")
        w.until(13, 40)
        w.until(13, 45, using: .app(7))
        _ = w.model.startSession(selection: FakeApps.selection(apps: [10]), domains: ["focus.example"], minutes: 60, strict: true)
        w.settle()
        w.until(13, 52, using: .app(7))                      // 12 of 20
        w.until(14, 8, using: .app(8))                       // a break of 5 from ~14:07
        w.until(14, 10)
        return [
            .use("app8", 15), .use("app7", 15), .look("after the breaks"), .use("app4", 30), .use("app5", 10),
            .use("app1", 41), .look("after the schedule"), .use("app9", 20), .pass(5 * 60 + 40), .use("app2", 10),
            .look("night schedule"), .pass(110), .use("app5", 5), .look("after midnight"),
        ]
    }

    /// Place blocks at, away from and done with their places, Wednesday 14:10.
    static let places = WorldSpec(name: "places", about: "a place block running until you leave (2 places), one running for a set time, one on a day it doesn't start, one whose time is up, one stopped by hand, one switched off") { w in
        #if PLACES
        w.start(at: 13, 0)
        let lib = PlaceSpec(lat: 37.5665, lon: 126.978, radius: 150, name: "Library")
        let gym = PlaceSpec(lat: 37.5700, lon: 126.9820, radius: 300, name: "Gym")
        let cafe = PlaceSpec(lat: 37.5600, lon: 126.9700, radius: 200, name: "Cafe")
        let office = PlaceSpec(lat: 37.5500, lon: 126.9600, radius: 150, name: "Office")
        let park = PlaceSpec(lat: 37.5400, lon: 126.9500, radius: 1000, name: "Park")
        let mall = PlaceSpec(lat: 37.5300, lon: 126.9400, radius: 100, name: "Mall")
        let a = w.save("place until you leave", plan(.place, name: "Study", places: [lib, gym]), apps: [1], webs: [2])!
        let b = w.save("place for a set time", plan(.place, strict: false, places: [cafe], untilLeave: false, placeMinutes: 60), apps: [2])!
        let c = w.save("place not today", plan(.place, name: "Work", days: notWednesday, places: [office]), apps: [3])!
        let d = w.save("place time is up", plan(.place, name: "Walk", places: [park], untilLeave: false, placeMinutes: 30), apps: [4])!
        let e = w.save("place stopped by hand", plan(.place, name: "Shopping", strict: false, places: [mall]), apps: [5])!
        w.save("place switched off", plan(.place, name: "Off", isOn: false, places: [lib]), apps: [6])
        w.cross(d, spot: 0, inside: true)                     // 13:00, ends 13:30
        w.until(13, 30)
        w.cross(a, spot: 0, inside: true)
        w.until(13, 40)
        w.cross(c, spot: 0, inside: true)
        w.until(13, 50)
        w.cross(b, spot: 0, inside: true)                     // until 14:50
        w.cross(e, spot: 0, inside: true)
        w.until(14, 0)
        w.stop("place stopped by hand")
        w.until(14, 10)
        return [
            .pass(20), .look("still there"), .cross(a, spot: 0, inside: false), .pass(5), .look("left the library"),
            .pass(16), .look("set time over"), .cross(d, spot: 0, inside: false), .pass(10), .cross(d, spot: 0, inside: true),
            .pass(5), .look("back at the park"), .cross(e, spot: 0, inside: false), .pass(10), .cross(e, spot: 0, inside: true),
            .pass(5), .look("back at the mall"), .pass(40), .look("later"),
        ]
        #else
        return nil
        #endif
    }

    /// Changes waiting for their reset, and changes made earlier the same day, Wednesday 09:05.
    static let pending = WorldSpec(name: "pending", about: "a looser limit change and a deletion waiting for midnight, a stricter limit change applied mid-day, time-out changes waiting or applied, a schedule changed while free, a reset time change waiting (1.1.0 on)") { w in
        w.start(at: 8, 0)
        w.save("limit made looser", plan(.limit, name: "Video", minutes: 45), apps: [1])
        w.save("limit made stricter", plan(.limit, name: "Social", minutes: 60), apps: [2])
        w.save("limit deleted", plan(.limit, name: "Shop", minutes: 45), apps: [3])
        w.save("time-out made looser", plan(.timeout, name: "Clips", minutes: 20, rest: 10), apps: [4])
        w.save("time-out made stricter", plan(.timeout, name: "Chat", minutes: 20, rest: 10), apps: [5])
        w.save("schedule changed", plan(.schedule, name: "Evening", from: (18, 0), to: (20, 0), strict: false), apps: [6])
        #if RESETS
        w.save("limit reset time changed", plan(.limit, name: "Late", minutes: 60, resetAt: (4, 0)), apps: [7])
        #endif
        w.until(8, 10, using: .app(1))
        w.until(8, 35, using: .app(2))
        w.until(8, 40, using: .app(4))
        w.until(8, 45, using: .app(5))
        #if RESETS
        w.until(8, 55, using: .app(7))
        #endif
        w.until(9, 0)
        w.edit("limit made looser") { $0.limitMinutes = 60 }
        w.edit("limit made stricter") { $0.limitMinutes = 30 }
        w.delete("limit deleted")
        w.edit("time-out made looser") { $0.limitMinutes = 30 }
        w.edit("time-out made stricter") { $0.limitMinutes = 15 }
        w.edit("schedule changed") { $0.start = TimeOfDay(19, 0); $0.end = TimeOfDay(21, 0) }
        #if RESETS
        w.edit("limit reset time changed") { $0.resetAt = TimeOfDay(5, 0) }
        #endif
        #if V112
        w.edit("limit made looser", { _ in }, apps: [1, 8])      // adding only: applies now, and to the waiting change
        #endif
        w.until(9, 5)
        return [
            .use("app2", 10), .use("app1", 45), .look("used up"), .use("app5", 20), .use("app4", 30), .look("time-outs"),
            .pass(9 * 60), .look("evening"), .pass(5 * 60 + 5), .look("after midnight"), .use("app1", 50), .use("app4", 35),
            .use("app3", 10), .pass(95), .use("app7", 20), .look("after 04:00"), .pass(40), .look("after 05:00"),
        ]
    }

    /// Strict lock and deletion protection switched off while strict blocks run, Wednesday 14:10.
    static let strictOff = WorldSpec(name: "strict-off", about: "Strict lock and deletion protection switched off at 14:10 with a schedule running, a later one waiting, limits counting and used up, a time-out on a break and a strict Block now") { w in
        w.start(at: 13, 0)
        w.save("schedule running", plan(.schedule, name: "Focus", from: (14, 0), to: (16, 0)), apps: [1])
        w.save("schedule later", plan(.schedule, name: "Evening", from: (20, 0), to: (21, 0)), apps: [2])
        w.save("limit counting", plan(.limit, name: "Video", minutes: 45), apps: [3])
        w.save("limit used up", plan(.limit, name: "News", minutes: 30), apps: [4])
        w.save("time-out on a break", plan(.timeout, name: "Chat", minutes: 20, rest: 15), apps: [5])
        #if PLACES
        let place = w.save("place until you leave", plan(.place, name: "Library",
                                                           places: [PlaceSpec(lat: 37.5665, lon: 126.978, radius: 150, name: "Library")]), apps: [7])!
        w.cross(place, spot: 0, inside: true)
        #endif
        w.until(13, 10, using: .app(3))         // 10 of 45
        w.until(13, 41, using: .app(4))         // used up at 30
        w.until(14, 2, using: .app(5))          // 20: a break of 15 from ~14:01
        _ = w.model.startSession(selection: FakeApps.selection(apps: [6]), domains: [], minutes: 30, strict: true)
        w.settle()
        w.until(14, 10)
        let s = w.model.setStrictLock(false)
        w.settle()
        let d = w.model.setDeletionProtection(false)
        w.settle()
        w.notes.append("Strict lock off at 14:10: \(s); deletion protection off: \(d)")
        var steps: [Step] = [.pass(25), .look("Block now over")]
        #if PLACES
        steps += [.pass(20), .look("still at the library"), .cross(place, spot: 0, inside: false), .pass(5), .look("left the library"),
                  .pass(65)]
        #else
        steps += [.pass(90)]
        #endif
        return steps + [.look("schedule over"), .pass(4 * 60), .look("later schedule"), .pass(245), .look("after midnight")]
    }

    static let lockIn = WorldSpec(name: "lock-in", about: "a lock-in for the longest the release allowed (30 days before 1.1.1, 14 after) started at 14:10 over a schedule stopped by hand and a limit counting") { w in
        w.start(at: 13, 0)
        w.save("schedule stopped by hand", plan(.schedule, name: "Focus", from: (14, 0), to: (16, 0), strict: false), apps: [1])
        w.save("limit counting", plan(.limit, name: "Video", minutes: 45, strict: false), apps: [2])
        w.save("schedule strict later", plan(.schedule, name: "Night", from: (22, 0), to: (6, 0)), apps: [3])
        w.save("limit with a waiting change", plan(.limit, name: "Games", minutes: 30), apps: [4])
        w.until(13, 10, using: .app(2))
        w.until(13, 20, using: .app(4))
        w.until(14, 5)
        w.edit("limit with a waiting change") { $0.limitMinutes = 90 }         // looser: waits for midnight
        w.stop("schedule stopped by hand")
        w.until(14, 10)
        #if LOCKIN14
        let o = w.model.startLockIn(days: 14)
        #else
        let o = w.model.startLockIn(days: 30)
        #endif
        w.settle()
        w.notes.append("lock-in started at 14:10: \(o)")
        return [
            .pass(10), .look("locked in"), .use("app2", 40), .look("limit used up"), .pass(8 * 60), .look("night"),
            .pass(3 * 60), .look("after midnight"), .use("app4", 40), .look("the waiting change still waits"),
        ]
    }

    static let lockInShort = WorldSpec(name: "lock-in-1-day", about: "a one-day lock-in started at 14:10, followed to its end at Friday midnight") { w in
        w.start(at: 13, 0)
        w.save("limit", plan(.limit, name: "Video", minutes: 45, strict: false), apps: [1])
        w.save("schedule", plan(.schedule, name: "Night", from: (22, 0), to: (6, 0), strict: false), apps: [2])
        w.until(14, 10)
        let o = w.model.startLockIn(days: 1)
        w.settle()
        w.notes.append("lock-in started at 14:10: \(o)")
        return [
            .pass(20), .look("locked in"), .pass(10 * 60), .look("Thursday 00:30"), .pass(23 * 60), .look("Thursday 23:30"),
            .pass(40), .look("Friday 00:10"),
        ]
    }

    static let settings = WorldSpec(name: "settings", about: "no blocks; Strict lock and deletion protection switched off, heads-ups off, theme Paper, a 90-minute Block now used before") { w in
        w.start(at: 13, 0)
        ArcTheme.current = .paper
        w.model.setHeadsUp(false)
        _ = w.model.startSession(selection: FakeApps.selection(apps: [3, 4], webs: [1]), domains: ["a.example", "b.example"],
                                 minutes: 90, strict: false)
        w.settle()
        w.until(13, 30)
        _ = w.model.stopSession()
        w.settle()
        let s = w.model.setStrictLock(false)
        w.settle()
        let d = w.model.setDeletionProtection(false)
        w.settle()
        w.notes.append("Strict lock off: \(s); deletion protection off: \(d)")
        w.until(14, 10)
        return [.pass(60), .look("an hour later"), .pass(9 * 60 + 55), .look("after midnight")]
    }

    static let overnight = WorldSpec(name: "overnight", about: "an overnight schedule running at 23:30, a limit used up before midnight that resets at 04:00 (midnight before 1.1.0), a time-out mid-stretch that resets at 04:00") { w in
        w.start(at: 21, 0)
        w.save("overnight schedule", plan(.schedule, name: "Sleep", from: (22, 0), to: (7, 0)), apps: [1])
        w.save("limit resets 04:00", plan(.limit, name: "Late shows", minutes: 60, resetAt: (4, 0)), apps: [2])
        w.save("time-out resets 04:00", plan(.timeout, name: "Clips", minutes: 30, rest: 15, resetAt: (4, 0)), apps: [3])
        w.until(22, 1, using: .app(2))
        w.until(23, 10, using: .app(3))          // 30 → a break 22:31–22:46, then 24 more by 23:10
        w.until(23, 30)
        return [
            .look("23:30"), .use("app2", 60), .look("after midnight"), .use("app3", 10), .pass(3 * 60), .look("03:40"),
            .pass(20), .use("app2", 30), .use("app3", 40), .look("after 04:00"), .pass(112), .look("07:02"),
        ]
    }

    static let blockNow = WorldSpec(name: "block-now", about: "a Block now without Strict lock, with apps, a picked website and typed addresses, running at 14:10; a schedule without Strict lock") { w in
        w.start(at: 13, 0, strictLock: false, deletionProtection: false)
        w.save("schedule", plan(.schedule, name: "Afternoon", from: (15, 0), to: (17, 0), strict: false), apps: [2])
        _ = w.model.startSession(selection: FakeApps.selection(apps: [1, 3], webs: [1]), domains: ["video.example", "chat.example"],
                                 minutes: 120, strict: false)
        w.settle()
        #if V112
        w.until(13, 30)
        _ = w.model.addToSession(FakeApps.selection(apps: [1, 3, 4], webs: [1]))
        w.settle()
        w.notes.append("app 4 added to the Block now at 13:30")
        #endif
        w.until(14, 10)
        return [.pass(20), .look("running"), .pass(90), .look("ended"), .pass(62), .look("schedule over")]
    }

    /// 1.1.0 let a daily limit reset off the hour (4:30); later releases keep such a value.
    static let offHour = WorldSpec(name: "off-hour-reset", about: "1.1.0 only: a daily limit that resets at 04:30, made stricter mid-day (its count carried as a credit)") { w in
        #if V110
        w.start(at: 9, 0)
        w.save("limit resets 04:30", plan(.limit, name: "Video", minutes: 45, resetAt: (4, 30)), apps: [1])
        w.save("time-out resets 04:30", plan(.timeout, name: "Clips", minutes: 20, rest: 10, resetAt: (4, 30)), apps: [2])
        w.until(9, 20, using: .app(1))
        w.until(9, 28, using: .app(2))
        w.until(10, 0)
        w.edit("limit resets 04:30") { $0.limitMinutes = 40 }
        w.until(10, 30)
        return [.use("app1", 30), .look("used up"), .use("app2", 20), .look("time-out"), .pass(18 * 60 + 10), .look("after 04:30"),
                .use("app1", 45), .look("new day")]
        #else
        return nil
        #endif
    }

    /// 1.1.1 on: a limit whose reset time changed counts afresh until its first new reset (FreshCounts).
    static let fresh = WorldSpec(name: "fresh-count", about: "1.1.1 on: a limit whose reset time moved from 04:00 to 06:00 at its 04:00 reset, counting afresh until 06:00") { w in
        #if FRESH
        w.start(at: 3, 0)
        w.save("limit reset moved", plan(.limit, name: "Video", minutes: 60, resetAt: (4, 0)), apps: [1])
        w.until(3, 20, using: .app(1))
        w.edit("limit reset moved") { $0.resetAt = TimeOfDay(6, 0) }
        w.until(4, 5)
        w.open()
        w.until(4, 25, using: .app(1))
        w.until(4, 30)
        return [.look("04:30"), .use("app1", 50), .look("used up"), .pass(70), .look("after 06:00"), .use("app1", 30), .look("07:00")]
        #else
        return nil
        #endif
    }

    /// As many blocks as iOS allows (18), all schedules.
    static let full = WorldSpec(name: "eighteen-blocks", about: "18 schedules, the most iOS allows, two of them running") { w in
        w.start(at: 13, 0, strictLock: false, deletionProtection: false)
        for i in 0..<18 {
            let h = i % 12 + 8
            w.save("schedule \(i)", plan(.schedule, name: "Block \(i + 1)", from: (h, 0), to: (h, 30), strict: i % 2 == 0), apps: [i + 1])
        }
        w.until(14, 10)
        return [.pass(30), .look("14:40"), .pass(60), .look("15:40")]
    }
}
