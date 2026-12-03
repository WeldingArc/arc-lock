// One scenario's simulated iPhone: a fresh Arc Lock (set up, Screen Time approved), its app model, and helpers to
// add blocks the way the editor's Save does, use apps, let time pass and look at what's shielded.
import CoreLocation
import DeviceActivity
import FamilyControls
import Foundation

@MainActor
final class World {
    let name: String
    private(set) var model: AppModel!
    private(set) var failures: [String] = []
    private(set) var checks = 0
    /// Differences that are expected (each with its reason), printed under the scenario.
    private(set) var notes: [String] = []
    var calendar: Calendar { .autoupdatingCurrent }

    /// `at`: the time the scenario starts (local time on the day 2026-12-02, a Wednesday, unless `day` is given).
    init(_ name: String, at hour: Int, _ minute: Int = 0, day: Int = 2, month: Int = 12, strictLock: Bool = false,
         deletionProtection: Bool = false) {
        self.name = name
        World.wipe()
        var c = DateComponents()
        c.year = 2026; c.month = month; c.day = day; c.hour = hour; c.minute = minute
        VClock.set(Calendar.autoupdatingCurrent.date(from: c)!)
        var s = ArcState()
        s.onboarded = true
        s.strictLock = strictLock
        s.deletionProtection = deletionProtection
        s.headsUp = true
        StateStore.save(s)
        model = AppModel()
        settle()
    }

    /// An iPhone that has just updated (Tests/Harness/Upgrades.swift): the App Group's data, iOS's monitors with their
    /// counts and the shields an older version left (an upgrade fixture), at that moment. The new version isn't started
    /// until `startApp()`, so the data can be read first exactly as the old version left it.
    init(_ name: String, fixture fx: [String: Any]) {
        self.name = name
        World.wipe()
        VClock.set(Date(timeIntervalSince1970: fx["clock"] as? Double ?? 0))
        GroupSnapshot.load(fx["defaults"] as? [String: Any] ?? [:])
        SimOS.shared.restore(fx["ios"] as? [String: Any] ?? [:])
        FakeShields.restore(fx["shields"] as? [String: Any] ?? [:])
    }

    /// The new version opening for the first time after the update.
    func startApp() {
        model = AppModel()
        settle()
    }

    /// What Arc Lock shows (the upgrade fixtures record the same from the old version): each block's status, use, what
    /// may be changed, Strict lock, and what Home lists.
    func view() -> [String: Any] {
        let m = model!
        let now = VClock.now()
        let blocks: [[String: Any]] = m.state.rules.map { r in
            ["id": r.id.uuidString, "kind": r.plan.kind.rawValue, "status": "\(m.status(r))", "level": m.usageLevel(r),
             "access": "\(m.access(r))", "canStop": m.canStop(r), "blocking": Engine.isBlocking(r, now: now),
             "strict": m.state.isStrict(r, now: now),
             "hold": m.strictHold(r).map { $0.timeIntervalSince1970 as Any } ?? NSNull()]
        }
        return [
            "now": now.timeIntervalSince1970, "blocks": blocks, "lockInActive": m.lockInActive,
            "strictLock": m.state.strictLock, "deletionProtection": m.state.deletionProtection,
            "session": m.activeSession.map { ["endsAt": $0.endsAt.timeIntervalSince1970, "canStop": m.canStopSession,
                                               "strict": m.state.isStrict($0, now: now)] as [String: Any] } as Any? ?? NSNull(),
            "blockingNow": m.blockingNow.map { $0.until.timeIntervalSince1970 },
            "nextStart": m.nextStart.map { ["id": $0.rule.id.uuidString, "at": $0.at.timeIntervalSince1970] as [String: Any] } as Any? ?? NSNull(),
            "held": m.heldRules.map(\.id.uuidString),
            "sessionHeld": m.sessionHeld,
        ]
    }

    /// Everything a previous scenario left: saved data, monitors, shields, notifications.
    static func wipe() {
        for key in AppGroup.defaults.dictionaryRepresentation().keys { AppGroup.defaults.removeObject(forKey: key) }
        SimOS.shared.reset()
        FakeShields.reset()
        UNUserNotificationCenter.shared.reset()
        AuthorizationCenter.shared.authorizationStatus = .approved
        AuthorizationCenter.shared.denyNext = false
    }

    // MARK: running

    /// Lets queued work finish: the app's Screen Time queues, the monitor's callbacks, the main thread.
    func settle() {
        for _ in 0..<4 {
            SimOS.shared.waitForCallbacks()
            ScreenTimeWork.shieldQueue.sync {}
            ScreenTimeWork.monitorQueue.sync {}
            SimOS.shared.waitForCallbacks()
            // the main queue's waiting work (results coming back from the Screen Time queues)
            var n = 0
            while n < 100, CFRunLoopRunInMode(.defaultMode, 0, true) == .handledSource { n += 1 }
            _ = CFRunLoopRunInMode(.defaultMode, 0.001, false)
        }
    }

    /// Lets `minutes` pass. `using`: what the person keeps trying to use. `appOpen`: Arc Lock is on screen (its
    /// 15-second tick runs), otherwise only the monitor extension acts. Returns minutes used and minutes blocked.
    @discardableResult
    func pass(_ minutes: Int, using thing: Thing? = nil, appOpen: Bool = false) -> (used: Int, blocked: Int) {
        let r = SimOS.shared.advance(to: VClock.now().addingTimeInterval(TimeInterval(minutes * 60)), using: thing) { delivered in
            if appOpen { model.tick() }
            if delivered || appOpen { settle() }
        }
        settle()
        return r
    }

    /// Lets time pass until the clock reads hour:minute (today, or tomorrow if that's already past).
    @discardableResult
    func passUntil(_ hour: Int, _ minute: Int = 0, using thing: Thing? = nil, appOpen: Bool = false) -> (used: Int, blocked: Int) {
        let now = VClock.now()
        var target = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now)!
        if target <= now { target = calendar.date(byAdding: .day, value: 1, to: target)! }
        return pass(Int(target.timeIntervalSince(now) / 60), using: thing, appOpen: appOpen)
    }

    /// Opening Arc Lock (it refreshes and re-checks everything).
    func openApp() {
        model.didBecomeActive()
        settle()
    }

    // MARK: blocks

    /// Saves a block like the editor's Save. Returns its id when one was saved.
    @discardableResult
    func save(_ plan: RulePlan, apps: [Int] = [], webs: [Int] = [], id: UUID? = nil, expect: String = "saved",
              _ line: Int = #line) -> UUID? {
        let before = Set(StateStore.load().rules.map(\.id))
        let started = Date()
        let o = model.save(plan: plan, selection: FakeApps.selection(apps: apps, webs: webs), id: id)
        let took = Date().timeIntervalSince(started)
        check(took < 0.25, "Save returned in \(Int(took * 1000)) ms (must not wait on iOS)", line)
        settle()
        switch (o, expect) {
        case (.saved, "saved"), (.scheduled, "scheduled"), (.refused, "refused"): break
        default: fail("save: expected \(expect), got \(o)", line)
        }
        if let id { return id }
        return Set(StateStore.load().rules.map(\.id)).subtracting(before).first
    }

    func delete(_ id: UUID, expect: String = "saved", _ line: Int = #line) {
        let o = model.delete(id)
        settle()
        switch (o, expect) {
        case (.saved, "saved"), (.scheduled, "scheduled"), (.refused, "refused"): break
        default: fail("delete: expected \(expect), got \(o)", line)
        }
    }

    func rule(_ id: UUID?) -> Rule? { StateStore.load().rules.first { $0.id == id } }
    var rules: [Rule] { StateStore.load().rules }
    func status(_ id: UUID?) -> RuleStatus? { rule(id).map { Engine.status($0, now: VClock.now()) } }

    static func schedule(_ start: (Int, Int), _ end: (Int, Int), strict: Bool = false, domains: [String] = [],
                         days: Set<Int> = Set(1...7)) -> RulePlan {
        RulePlan(kind: .schedule, start: TimeOfDay(start.0, start.1), end: TimeOfDay(end.0, end.1), days: days,
                 domains: domains, strict: strict)
    }
    static func limit(_ minutes: Int, strict: Bool = false, resetAt: TimeOfDay = .midnight) -> RulePlan {
        RulePlan(kind: .limit, limitMinutes: minutes, strict: strict, resetAt: resetAt)
    }
    static func timeout(use: Int, rest: Int, strict: Bool = false) -> RulePlan {
        RulePlan(kind: .timeout, limitMinutes: use, breakMinutes: rest, strict: strict)
    }

    /// iOS reporting that the iPhone crossed the edge of a place block's place.
    func cross(_ id: UUID, inside: Bool, spot: Int = 0) {
        let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: 37.5665, longitude: 126.978), radius: 150,
                                      identifier: "\(id.uuidString)#\(spot)")
        if inside {
            PlaceWatcher.shared.locationManager(CLLocationManager(), didEnterRegion: region)
        } else {
            PlaceWatcher.shared.locationManager(CLLocationManager(), didExitRegion: region)
        }
        settle()
    }

    /// Arc Lock opening again (a new version after an update, or after being closed).
    func restartApp() {
        model = AppModel()
        settle()
    }

    /// Saved data from a real iPhone (build/harness/fixtures, made from a copy of the App Group; never committed).
    func loadFixture(_ file: String, _ line: Int = #line) -> Bool {
        guard let dir = ProcessInfo.processInfo.environment["HARNESS_FIXTURES"],
              let data = FileManager.default.contents(atPath: dir + "/" + file),
              let all = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else {
            fail("fixture \(file) not found (HARNESS_FIXTURES)", line)
            return false
        }
        for key in AppGroup.defaults.dictionaryRepresentation().keys { AppGroup.defaults.removeObject(forKey: key) }
        for (key, box) in all {
            if let b64 = box["data"] as? String, let d = Data(base64Encoded: b64) { AppGroup.defaults.set(d, forKey: key) }
            else if let t = box["date"] as? Double { AppGroup.defaults.set(Date(timeIntervalSince1970: t), forKey: key) }
            else if let v = box["plain"] { AppGroup.defaults.set(v, forKey: key) }
        }
        return true
    }

    /// The monitors iOS held on that iPhone: every switched-on block's, registered as Arc Lock would have, plus the
    /// daily one — without callbacks (they were registered long before).
    func registerLikePhone() {
        let now = VClock.now()
        for rule in StateStore.load().rules where rule.plan.isOn && rule.plan.kind != .place {
            let p = Monitoring.plan(for: rule, now: now)
            SimOS.shared.preload(Names.activity(rule.id), p.schedule, p.events, registeredAt: Monitoring.registeredAt(rule.id) ?? now)
        }
        SimOS.shared.preload(Names.daily, DeviceActivitySchedule(intervalStart: DateComponents(hour: 0, minute: 0),
                                                                  intervalEnd: DateComponents(hour: 23, minute: 59), repeats: true),
                             [:], registeredAt: now)
    }

    /// Makes a time-out look as version 1.1.1 registered it (what App Store users have before updating): one event
    /// at the break and no checkpoints, in the record and at iOS.
    func registerAs111(_ id: UUID) {
        guard var reg = Monitoring.registration(id), let rule = rule(id) else { return fail("no registration to rewrite", #line) }
        reg.thresholds = [Names.limitEvent.rawValue: rule.plan.limitMinutes]
        reg.credit = nil
        reg.creditDay = nil
        reg.pastActivity = nil
        if let d = try? JSONEncoder().encode(reg) { AppGroup.defaults.set(d, forKey: "registration.\(id.uuidString)") }
        let s = rule.selection
        let event = DeviceActivityEvent(applications: s.applicationTokens, categories: s.categoryTokens, webDomains: s.webDomainTokens,
                                        threshold: DateComponents(minute: rule.plan.limitMinutes), includesPastActivity: false)
        SimOS.shared.preload(Names.activity(id), Monitoring.plan(for: rule, now: VClock.now()).schedule, [Names.limitEvent: event],
                             registeredAt: VClock.now())
    }

    // MARK: looking

    func blocked(_ thing: Thing) -> Bool { FakeShields.blocks(thing) }
    var notifications: [(id: String, title: String, body: String, at: Date)] { UNUserNotificationCenter.shared.posted }
    var stalls: [String] { SimOS.shared.stalls }
    var monitors: [String] { SimOS.shared.activityNames.map(\.rawValue).sorted() }
    func now() -> String { Fmt2.time(VClock.now()) }

    // MARK: checking

    func check(_ ok: Bool, _ what: @autoclosure () -> String, _ line: Int = #line) {
        checks += 1
        if !ok { fail(what(), line) }
    }
    func fail(_ what: String, _ line: Int) { failures.append("line \(line) [\(now())]: \(what)") }
    func note(_ what: String) { notes.append("[\(now())] \(what)") }

    /// The permutation tests run one world per case: this one takes over another's checks and failures.
    func absorb(_ other: World, as label: String) {
        checks += other.checks
        failures += other.failures.map { "\(label): \($0)" }
    }

    /// iOS never had to wait on Arc Lock (each stall would be ~31 s on a real iPhone).
    func checkNoStalls(_ line: Int = #line) {
        check(stalls.isEmpty, "iOS waited on Arc Lock's monitor \(stalls.count)× (~\(stalls.count * 31) s on a phone): \(stalls.prefix(4))", line)
    }
}
