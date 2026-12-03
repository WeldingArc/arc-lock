// The simulated iPhone behind Arc Lock's scenario tests (tools/run_scenarios.py): a clock that moves only when a
// test moves it, opaque app tokens, iOS's Screen Time agent (monitors, their callbacks, counting use) and the shields.
// The real engine, monitor extension and app model run against it, compiled from copies whose `Date()` reads
// `VClock.now()`.
//
// How the agent is modelled (from Josh's iPhone log, 2026-11-28…30, and Apple-forum reports of startMonitoring
// freezing or deadlocking inside a monitor callback):
// - It handles one call at a time.
// - A call delivers the callbacks it causes (intervalDidStart of a monitor whose interval is in progress, intervalDidEnd
//   of one that was running) to the monitor extension, and waits for each to finish. It waits ~31 s at most, scaled
//   here to `agentWait`; every wait that runs out is recorded as a stall.
// - Callbacks that come with time (an interval's start or end, use reaching a threshold) are delivered without
//   holding the agent.
#if HARNESS || FAKE_SCREEN_TIME
import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

// MARK: - Clock

/// The time the code under test sees. In the harness it's frozen and moves only when a scenario moves it; in Arc Lock
/// QA it's the real clock.
public enum VClock {
    private static let lock = NSLock()
    private static var current = Date(timeIntervalSince1970: 1_800_000_000)
    public static func now() -> Date {
        #if HARNESS
        lock.lock(); defer { lock.unlock() }; return current
        #else
        return Date()
        #endif
    }
    public static func set(_ d: Date) { lock.lock(); current = d; lock.unlock() }
}

// MARK: - Apps and websites

/// A thing the simulated person uses: app n, or picked website n.
enum Thing: Hashable, CustomStringConvertible {
    case app(Int), web(Int)
    var description: String { switch self { case .app(let n): "app\(n)"; case .web(let n): "web\(n)" } }
}

enum FakeApps {
    /// App token n, made the way iOS stores one (opaque bytes in a {"data": …} box).
    static func app(_ n: Int) -> ApplicationToken { token(n, kind: 1) }
    static func web(_ n: Int) -> WebDomainToken { token(n, kind: 2) }
    /// App category token n (the upgrade fixtures pick whole categories too; nothing is counted against them here).
    static func category(_ n: Int) -> ActivityCategoryToken { token(n, kind: 3) }

    private static func token<T: Decodable>(_ n: Int, kind: UInt8) -> T {
        var bytes = [UInt8](repeating: 0, count: 128)
        bytes[0] = kind; bytes[1] = UInt8(n & 0xff); bytes[2] = UInt8((n >> 8) & 0xff)
        for i in 3..<128 { bytes[i] = UInt8((i * 31 + n * 7 + Int(kind) * 13) & 0xff) }
        let json = "{\"data\":\"\(Data(bytes).base64EncodedString())\"}"
        do { return try JSONDecoder().decode(T.self, from: Data(json.utf8)) } catch { fatalError("token: \(error)") }
    }

    static func selection(apps: [Int] = [], webs: [Int] = [], cats: [Int] = []) -> FamilyActivitySelection {
        var s = FamilyActivitySelection()
        s.applicationTokens = Set(apps.map(app))
        s.webDomainTokens = Set(webs.map(web))
        s.categoryTokens = Set(cats.map(category))
        return s
    }

    /// "a3", "w1" or "c2" for a token made here (app, website, category n); the raw base64 for any other token.
    static func label<T: Encodable>(_ token: T) -> String {
        guard let json = try? JSONEncoder().encode(token),
              let box = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let b64 = box["data"] as? String, let bytes = Data(base64Encoded: b64).map(Array.init) else { return "?" }
        guard bytes.count == 128, (1...3).contains(bytes[0]) else { return b64 }
        let n = Int(bytes[1]) | Int(bytes[2]) << 8
        guard Data(bytes) == Data(base64Encoded: rawData(n, kind: bytes[0])) else { return b64 }
        return ["", "a", "w", "c"][Int(bytes[0])] + "\(n)"
    }
    /// The token a `label` stands for.
    static func token<T: Decodable>(label: String) -> T {
        if let kind = ["a": UInt8(1), "w": 2, "c": 3][String(label.prefix(1))], let n = Int(label.dropFirst()) {
            return token(n, kind: kind)
        }
        let json = "{\"data\":\"\(label)\"}"
        do { return try JSONDecoder().decode(T.self, from: Data(json.utf8)) } catch { fatalError("token: \(error)") }
    }
    private static func rawData(_ n: Int, kind: UInt8) -> String {
        var bytes = [UInt8](repeating: 0, count: 128)
        bytes[0] = kind; bytes[1] = UInt8(n & 0xff); bytes[2] = UInt8((n >> 8) & 0xff)
        for i in 3..<128 { bytes[i] = UInt8((i * 31 + n * 7 + Int(kind) * 13) & 0xff) }
        return Data(bytes).base64EncodedString()
    }

    static func matches(_ thing: Thing, _ e: DeviceActivityEvent) -> Bool {
        switch thing {
        case .app(let n): e.applications.contains(app(n))
        case .web(let n): e.webDomains.contains(web(n))
        }
    }
}

// MARK: - Shields

/// Every ManagedSettingsStore's settings, by store name. iOS combines all stores and keeps the strictest value.
enum FakeShields {
    private static let lock = NSLock()
    private static var stores: [String: ManagedSettingsStore.Settings] = [:]

    static func get(_ n: ManagedSettingsStore.Name) -> ManagedSettingsStore.Settings {
        lock.lock(); defer { lock.unlock() }
        return stores[n.rawValue] ?? .init()
    }
    static func edit(_ n: ManagedSettingsStore.Name, _ change: (inout ManagedSettingsStore.Settings) -> Void) {
        lock.lock(); defer { lock.unlock() }
        var s = stores[n.rawValue] ?? .init()
        change(&s)
        stores[n.rawValue] = s
    }
    static func clear(_ n: ManagedSettingsStore.Name) { lock.lock(); stores[n.rawValue] = nil; lock.unlock() }
    static func reset() { lock.lock(); stores = [:]; lock.unlock() }

    private static func all() -> [String: ManagedSettingsStore.Settings] { lock.lock(); defer { lock.unlock() }; return stores }

    static func blocks(_ thing: Thing) -> Bool {
        all().values.contains { s in
            switch thing {
            case .app(let n): s.shield.applications?.contains(FakeApps.app(n)) == true
            case .web(let n): s.shield.webDomains?.contains(FakeApps.web(n)) == true
            }
        }
    }
    /// A website typed by address, blocked in every browser.
    static func blocks(domain: String) -> Bool {
        all().values.contains { s in
            if case .specific(let set)? = s.webContent.blockedByFilter { return set.contains(WebDomain(domain: domain)) }
            return false
        }
    }
    static var deniesAppRemoval: Bool { all().values.contains { $0.application.denyAppRemoval == true } }
    static var holdsClock: Bool { all().values.contains { $0.dateAndTime.requireAutomaticDateAndTime == true } }
    /// Store names that shield something right now.
    static var shielding: [String] {
        all().filter { ($0.value.shield.applications?.isEmpty == false) || ($0.value.shield.webDomains?.isEmpty == false)
            || $0.value.webContent.blockedByFilter != nil }.keys.sorted()
    }
}

// MARK: - The Screen Time agent

final class SimOS: @unchecked Sendable {
    static let shared = SimOS()

    // knobs a scenario can turn
    /// How long the agent waits for a callback it delivered as part of a call (a real iPhone: ~31 s), scaled 1:100.
    var agentWait: TimeInterval = 0.31
    /// iOS 26's known bug: every threshold fires right after a monitor is registered, while the call is still under
    /// way, and iOS doesn't report those events again for that registration.
    var earlyThresholds = false
    /// …only for the next n registrations (0 = every registration while `earlyThresholds` is on).
    var earlyNext = 0
    /// …reported just after the call has returned instead (not waited for), as iOS may also do.
    var earlyAfterCall = false
    /// The next n start calls fail the way iOS's dropped connection does (NSCocoaErrorDomain 4097).
    var dropNext = 0
    /// …but register first: the reply is what's lost.
    var dropReplyNext = 0
    /// Screen Time access (off: every call is refused as unauthorized).
    var authorized = true
    /// iOS just being slow: every start or stop call takes this long (real seconds), holding the agent.
    var callDelay: TimeInterval = 0

    struct Activity {
        var schedule: DeviceActivitySchedule
        var events: [DeviceActivityEvent.Name: DeviceActivityEvent]
        var registeredAt: Date
        var interval: DateInterval?
        var running = false
        var fired: Set<DeviceActivityEvent.Name> = []
        var warned: Set<DeviceActivityEvent.Name> = []
        var startWarned = false
        var endWarned = false
    }

    enum Callback: CustomStringConvertible {
        case start(DeviceActivityName), end(DeviceActivityName), willStart(DeviceActivityName), willEnd(DeviceActivityName)
        case threshold(DeviceActivityEvent.Name, DeviceActivityName), warning(DeviceActivityEvent.Name, DeviceActivityName)
        var description: String {
            switch self {
            case .start(let a): "intervalDidStart(\(a.rawValue.prefix(13)))"
            case .end(let a): "intervalDidEnd(\(a.rawValue.prefix(13)))"
            case .willStart(let a): "intervalWillStartWarning(\(a.rawValue.prefix(13)))"
            case .willEnd(let a): "intervalWillEndWarning(\(a.rawValue.prefix(13)))"
            case .threshold(let e, let a): "eventDidReachThreshold(\(e.rawValue), \(a.rawValue.prefix(13)))"
            case .warning(let e, let a): "eventWillReachThresholdWarning(\(e.rawValue), \(a.rawValue.prefix(13)))"
            }
        }
    }

    private let lock = NSRecursiveLock()          // guards the records below
    private var acts: [DeviceActivityName: Activity] = [:]
    private var used: [(thing: Thing, at: Date)] = []
    private(set) var stalls: [String] = []
    private(set) var calls: [String] = []
    /// One call at a time.
    private let agent = NSLock()
    private let pending = DispatchGroup()
    private var calendar: Calendar { .autoupdatingCurrent }

    /// Arc Lock QA: time passes by itself, so the agent looks at its monitors every second.
    private var live: DispatchSourceTimer?
    func startLive() {
        #if !HARNESS
        lock.lock(); defer { lock.unlock() }
        guard live == nil else { return }
        if let slow = ProcessInfo.processInfo.environment["QA_SLOW"].flatMap(Double.init) { callDelay = slow }
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "qa.simos"))
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in self?.tick(VClock.now()) }
        t.resume()
        live = t
        #endif
    }

    var stallCount: Int { lock.lock(); defer { lock.unlock() }; return stalls.count }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        acts = [:]; used = []; stalls = []; calls = []
        agentWait = 0.31; earlyThresholds = false; earlyNext = 0; earlyAfterCall = false; dropNext = 0; dropReplyNext = 0
        authorized = true; callDelay = 0
    }

    // MARK: API (DeviceActivityCenter)

    var activityNames: [DeviceActivityName] { lock.lock(); defer { lock.unlock() }; return Array(acts.keys) }
    func schedule(for a: DeviceActivityName) -> DeviceActivitySchedule? { lock.lock(); defer { lock.unlock() }; return acts[a]?.schedule }
    func events(for a: DeviceActivityName) -> [DeviceActivityEvent.Name: DeviceActivityEvent] {
        lock.lock(); defer { lock.unlock() }; return acts[a]?.events ?? [:]
    }

    func start(_ name: DeviceActivityName, _ schedule: DeviceActivitySchedule,
               _ events: [DeviceActivityEvent.Name: DeviceActivityEvent]) throws {
        agent.lock(); defer { agent.unlock() }
        let now = VClock.now()
        note("start \(name.rawValue.prefix(13))")
        if callDelay > 0 { Thread.sleep(forTimeInterval: callDelay) }
        guard authorized else { throw DeviceActivityCenter.MonitoringError.unauthorized }
        if dropNext > 0 {
            dropNext -= 1
            throw NSError(domain: NSCocoaErrorDomain, code: 4097,
                          userInfo: [NSDebugDescriptionErrorKey: "connection to service named com.apple.UsageTrackingAgent"])
        }
        guard let iv = interval(schedule, after: now, first: true) else { throw DeviceActivityCenter.MonitoringError.invalidDateComponents }
        if iv.duration < 15 * 60 { throw DeviceActivityCenter.MonitoringError.intervalTooShort }
        lock.lock()
        let old = acts[name]
        if old == nil && acts.count >= 20 { lock.unlock(); throw DeviceActivityCenter.MonitoringError.excessiveActivities }
        var a = Activity(schedule: schedule, events: events, registeredAt: now, interval: iv)
        a.running = iv.start <= now && now < iv.end
        acts[name] = a
        lock.unlock()
        if old?.running == true { deliverWaiting(.end(name)) }
        if a.running { deliverWaiting(.start(name)) }
        if earlyThresholds && (earlyNext == 0 || earlyNext > 0) {
            let last = earlyNext == 1
            if earlyNext > 0 { earlyNext -= 1 }
            if last { earlyThresholds = false }
            lock.lock(); for e in events.keys { acts[name]?.fired.insert(e) }; lock.unlock()
            if earlyAfterCall {
                for e in events.keys { deliverAfterCall(.threshold(e, name)) }
            } else {
                for e in events.keys { deliverWaiting(.threshold(e, name)) }
            }
        }
        if dropReplyNext > 0 {
            dropReplyNext -= 1
            throw NSError(domain: NSCocoaErrorDomain, code: 4097,
                          userInfo: [NSDebugDescriptionErrorKey: "connection to service named com.apple.UsageTrackingAgent"])
        }
    }

    /// A monitor registered earlier (an upgrade scenario's starting point): no call, no callbacks.
    func preload(_ name: DeviceActivityName, _ schedule: DeviceActivitySchedule,
                 _ events: [DeviceActivityEvent.Name: DeviceActivityEvent], registeredAt: Date) {
        lock.lock(); defer { lock.unlock() }
        let now = VClock.now()
        guard let iv = interval(schedule, after: now, first: true) else { return }
        var a = Activity(schedule: schedule, events: events, registeredAt: registeredAt, interval: iv)
        a.running = iv.start <= now && now < iv.end
        acts[name] = a
    }

    func stop(_ names: [DeviceActivityName]) {
        agent.lock(); defer { agent.unlock() }
        if callDelay > 0 { Thread.sleep(forTimeInterval: callDelay) }
        lock.lock()
        let targets = names.isEmpty ? Array(acts.keys) : names
        var ended: [DeviceActivityName] = []
        for n in targets {
            guard let a = acts.removeValue(forKey: n) else { continue }
            // iOS reports an end for a monitor whose interval had begun (also one that just ran out, as a break's)
            if a.running || (a.interval.map { $0.start <= VClock.now() } ?? false) { ended.append(n) }
        }
        lock.unlock()
        note("stop \(targets.map { String($0.rawValue.prefix(13)) }.joined(separator: ","))")
        for n in ended { deliverWaiting(.end(n)) }
    }

    // MARK: time and use

    /// Moves the clock to `target` a minute at a time. `using`: what the person tries to use all along (only while
    /// nothing shields it). `eachMinute` runs after every minute's callbacks (the app's 15-second tick when open).
    @MainActor func advance(to target: Date, using thing: Thing? = nil, eachMinute: (Bool) -> Void = { _ in }) -> (used: Int, blocked: Int) {
        var used = 0, blocked = 0
        var t = VClock.now()
        while t < target {
            let next = min(target, t.addingTimeInterval(60))
            if let thing, next.timeIntervalSince(t) >= 59 {
                if FakeShields.blocks(thing) { blocked += 1 } else {
                    lock.lock(); self.used.append((thing, t)); lock.unlock()
                    used += 1
                }
            }
            VClock.set(next)
            let delivered = tick(next)
            waitForCallbacks()
            eachMinute(delivered)
            t = next
        }
        return (used, blocked)
    }

    /// Delivers what's due at `now`: interval ends, starts and their warnings, then use thresholds.
    /// Returns whether anything was delivered.
    @discardableResult
    private func tick(_ now: Date) -> Bool {
        lock.lock()
        var due: [Callback] = []
        for (name, var a) in acts {
            guard var iv = a.interval else { continue }
            let warn = TimeInterval(((a.schedule.warningTime?.hour ?? 0) * 60 + (a.schedule.warningTime?.minute ?? 0)) * 60)
            if a.running, now >= iv.end {
                a.running = false
                due.append(.end(name))
                if a.schedule.repeats, let nextIv = interval(a.schedule, after: iv.end, first: false) {
                    iv = nextIv; a.interval = nextIv
                    a.fired = []; a.warned = []; a.startWarned = false; a.endWarned = false
                } else {
                    a.interval = nil
                }
            }
            if let iv2 = a.interval {
                if warn > 0, !a.running, !a.startWarned, now >= iv2.start.addingTimeInterval(-warn), now < iv2.start {
                    a.startWarned = true; due.append(.willStart(name))
                }
                if !a.running, iv2.start <= now, now < iv2.end {
                    a.running = true
                    due.append(.start(name))
                }
                if warn > 0, a.running, !a.endWarned, now >= iv2.end.addingTimeInterval(-warn) {
                    a.endWarned = true; due.append(.willEnd(name))
                }
                if a.running {
                    for (ename, e) in a.events where !a.fired.contains(ename) {
                        let need = (e.threshold.hour ?? 0) * 60 + (e.threshold.minute ?? 0)
                        let since = e.includesPastActivity ? iv2.start : max(iv2.start, a.registeredAt)
                        let have = self.used.filter { $0.at >= since && $0.at < now && FakeApps.matches($0.thing, e) }.count
                        if have >= need {
                            a.fired.insert(ename); due.append(.threshold(ename, name))
                        } else if warn > 0, !a.warned.contains(ename), need - Int(warn / 60) > 0, have >= need - Int(warn / 60) {
                            a.warned.insert(ename); due.append(.warning(ename, name))
                        }
                    }
                }
            }
            acts[name] = a
        }
        lock.unlock()
        // ends first, then starts, then the rest, as iOS reports them
        let order: (Callback) -> Int = { switch $0 { case .end: 0; case .start: 1; default: 2 } }
        for cb in due.sorted(by: { order($0) < order($1) }) { deliver(cb) }
        return !due.isEmpty
    }

    // MARK: delivery

    /// A callback that comes with time: the agent doesn't wait for it.
    private func deliver(_ cb: Callback) {
        pending.enter()
        DispatchQueue.global().async { self.run(cb); self.pending.leave() }
    }

    /// A callback a call caused, reported once the call has returned (a moment later): the agent doesn't wait for it.
    private func deliverAfterCall(_ cb: Callback) {
        pending.enter()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { self.run(cb); self.pending.leave() }
    }

    /// A callback a call caused: the agent waits for it (`agentWait` at most), still holding the call.
    private func deliverWaiting(_ cb: Callback) {
        let done = DispatchSemaphore(value: 0)
        pending.enter()
        DispatchQueue.global().async { self.run(cb); done.signal(); self.pending.leave() }
        if done.wait(timeout: .now() + agentWait) == .timedOut {
            lock.lock(); stalls.append("\(cb) at \(Fmt2.time(VClock.now()))"); lock.unlock()
        }
    }

    private func run(_ cb: Callback) {
        note("→ \(cb)")
        let m = ActivityMonitor()
        switch cb {
        case .start(let a): m.intervalDidStart(for: a)
        case .end(let a): m.intervalDidEnd(for: a)
        case .willStart(let a): m.intervalWillStartWarning(for: a)
        case .willEnd(let a): m.intervalWillEndWarning(for: a)
        case .threshold(let e, let a): m.eventDidReachThreshold(e, activity: a)
        case .warning(let e, let a): m.eventWillReachThresholdWarning(e, activity: a)
        }
    }

    /// Waits until every delivered callback has finished (the scenario's next step sees their effects).
    func waitForCallbacks(timeout: TimeInterval = 20) {
        _ = pending.wait(timeout: .now() + timeout)
    }

    private func note(_ s: String) { lock.lock(); calls.append("\(Fmt2.time(VClock.now())) \(s)"); lock.unlock() }

    // MARK: schedules

    /// The interval of `s` in progress at `after`, or the next one (`first`: at registration, a one-off schedule's
    /// clock times are read as today's, so one that began a minute ago is in progress).
    private func interval(_ s: DeviceActivitySchedule, after: Date, first: Bool) -> DateInterval? {
        func at(_ c: DateComponents, on day: Date) -> Date? {
            calendar.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: c.second ?? 0, of: day)
        }
        let today = calendar.startOfDay(for: after)
        for offset in -1...2 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let start = at(s.intervalStart, on: day), var end = at(s.intervalEnd, on: day) else { return nil }
            if end <= start { end = calendar.date(byAdding: .day, value: 1, to: end) ?? end }
            if first ? end > after : start >= after { return DateInterval(start: start, end: end) }
        }
        return nil
    }
}

enum Fmt2 {
    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        f.timeZone = .autoupdatingCurrent
        return f.string(from: d)
    }
}

#if HARNESS
// MARK: - Snapshots (upgrade fixtures)

/// What iOS holds for Arc Lock at a moment (its monitors with their counts, the use it counted, every store's
/// settings), as JSON: an older version's run on the simulated iPhone is saved with its App Group (tools/
/// make_upgrade_fixtures.py), and the new version starts from both, as on an iPhone that updates.
extension SimOS {
    func snapshot() -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        func comps(_ c: DateComponents?) -> Any {
            guard let c else { return NSNull() }
            var d: [String: Int] = [:]
            if let h = c.hour { d["h"] = h }
            if let m = c.minute { d["m"] = m }
            if let s = c.second { d["s"] = s }
            return d
        }
        let monitors: [[String: Any]] = acts.keys.sorted { $0.rawValue < $1.rawValue }.map { name in
            let a = acts[name]!
            let events: [[String: Any]] = a.events.keys.sorted { $0.rawValue < $1.rawValue }.map { en in
                let e = a.events[en]!
                return ["name": en.rawValue,
                        "apps": e.applications.map(FakeApps.label).sorted(),
                        "cats": e.categories.map(FakeApps.label).sorted(),
                        "webs": e.webDomains.map(FakeApps.label).sorted(),
                        "minutes": (e.threshold.hour ?? 0) * 60 + (e.threshold.minute ?? 0),
                        "past": e.includesPastActivity]
            }
            return ["name": name.rawValue, "start": comps(a.schedule.intervalStart), "end": comps(a.schedule.intervalEnd),
                    "repeats": a.schedule.repeats, "warning": comps(a.schedule.warningTime), "events": events,
                    "registeredAt": a.registeredAt.timeIntervalSince1970,
                    "interval": a.interval.map { [$0.start.timeIntervalSince1970, $0.end.timeIntervalSince1970] } as Any? ?? NSNull(),
                    "running": a.running, "fired": a.fired.map(\.rawValue).sorted(), "warned": a.warned.map(\.rawValue).sorted(),
                    "startWarned": a.startWarned, "endWarned": a.endWarned]
        }
        return ["monitors": monitors,
                "usage": used.map { [$0.thing.description, $0.at.timeIntervalSince1970] as [Any] }]
    }

    /// Puts back what `snapshot` saved (no calls, no callbacks: it was all registered before).
    func restore(_ snap: [String: Any]) {
        lock.lock(); defer { lock.unlock() }
        func comps(_ v: Any?) -> DateComponents? {
            guard let d = v as? [String: Int] else { return nil }
            return DateComponents(hour: d["h"], minute: d["m"], second: d["s"])
        }
        acts = [:]
        for m in snap["monitors"] as? [[String: Any]] ?? [] {
            let schedule = DeviceActivitySchedule(intervalStart: comps(m["start"]) ?? DateComponents(),
                                                  intervalEnd: comps(m["end"]) ?? DateComponents(),
                                                  repeats: m["repeats"] as? Bool ?? false, warningTime: comps(m["warning"]))
            var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
            for e in m["events"] as? [[String: Any]] ?? [] {
                let apps: [ApplicationToken] = (e["apps"] as? [String] ?? []).map { FakeApps.token(label: $0) }
                let cats: [ActivityCategoryToken] = (e["cats"] as? [String] ?? []).map { FakeApps.token(label: $0) }
                let webs: [WebDomainToken] = (e["webs"] as? [String] ?? []).map { FakeApps.token(label: $0) }
                events[.init(e["name"] as? String ?? "")] = DeviceActivityEvent(
                    applications: Set(apps), categories: Set(cats), webDomains: Set(webs),
                    threshold: DateComponents(minute: e["minutes"] as? Int ?? 0), includesPastActivity: e["past"] as? Bool ?? false)
            }
            var a = Activity(schedule: schedule, events: events,
                             registeredAt: Date(timeIntervalSince1970: m["registeredAt"] as? Double ?? 0),
                             interval: (m["interval"] as? [Double]).map { DateInterval(start: Date(timeIntervalSince1970: $0[0]),
                                                                                         end: Date(timeIntervalSince1970: $0[1])) })
            a.running = m["running"] as? Bool ?? false
            a.fired = Set((m["fired"] as? [String] ?? []).map { DeviceActivityEvent.Name($0) })
            a.warned = Set((m["warned"] as? [String] ?? []).map { DeviceActivityEvent.Name($0) })
            a.startWarned = m["startWarned"] as? Bool ?? false
            a.endWarned = m["endWarned"] as? Bool ?? false
            acts[.init(m["name"] as? String ?? "")] = a
        }
        used = (snap["usage"] as? [[Any]] ?? []).compactMap { pair in
            guard let label = pair.first as? String, let t = pair.last as? Double,
                  let n = Int(label.drop { !$0.isNumber }) else { return nil }
            return (label.hasPrefix("web") ? .web(n) : .app(n), Date(timeIntervalSince1970: t))
        }
    }
}

extension FakeShields {
    static func snapshot() -> [String: Any] {
        var out: [String: Any] = [:]
        for (name, s) in all() {
            var d: [String: Any] = [:]
            if let a = s.shield.applications { d["apps"] = a.map(FakeApps.label).sorted() }
            if case .specific(let cats, _)? = s.shield.applicationCategories { d["cats"] = cats.map(FakeApps.label).sorted() }
            if let w = s.shield.webDomains { d["webs"] = w.map(FakeApps.label).sorted() }
            if case .specific(let cats, _)? = s.shield.webDomainCategories { d["webCats"] = cats.map(FakeApps.label).sorted() }
            if case .specific(let set)? = s.webContent.blockedByFilter { d["domains"] = set.compactMap(\.domain).sorted() }
            if let v = s.application.denyAppRemoval { d["denyRemoval"] = v }
            if let v = s.dateAndTime.requireAutomaticDateAndTime { d["autoTime"] = v }
            out[name] = d
        }
        return out
    }

    static func restore(_ snap: [String: Any]) {
        reset()
        for (name, any) in snap {
            guard let d = any as? [String: Any] else { continue }
            edit(ManagedSettingsStore.Name(name)) { s in
                if let a = d["apps"] as? [String] { s.shield.applications = Set(a.map { FakeApps.token(label: $0) as ApplicationToken }) }
                if let c = d["cats"] as? [String] { s.shield.applicationCategories = .specific(Set(c.map { FakeApps.token(label: $0) as ActivityCategoryToken })) }
                if let w = d["webs"] as? [String] { s.shield.webDomains = Set(w.map { FakeApps.token(label: $0) as WebDomainToken }) }
                if let c = d["webCats"] as? [String] { s.shield.webDomainCategories = .specific(Set(c.map { FakeApps.token(label: $0) as ActivityCategoryToken })) }
                if let dom = d["domains"] as? [String] { s.webContent.blockedByFilter = .specific(Set(dom.map { WebDomain(domain: $0) })) }
                if let v = d["denyRemoval"] as? Bool { s.application.denyAppRemoval = v }
                if let v = d["autoTime"] as? Bool { s.dateAndTime.requireAutomaticDateAndTime = v }
            }
        }
    }

    /// What all the stores together do (iOS combines them): every item shielded anywhere, every address filtered,
    /// whether apps can be deleted and the clock set — the stores' names left out.
    static func effect() -> [String: Any] {
        var apps = Set<String>(), cats = Set<String>(), webs = Set<String>(), webCats = Set<String>(), domains = Set<String>()
        var deny = false, auto = false
        for s in all().values {
            apps.formUnion(s.shield.applications.map { $0.map(FakeApps.label) } ?? [])
            if case .specific(let c, _)? = s.shield.applicationCategories { cats.formUnion(c.map(FakeApps.label)) }
            webs.formUnion(s.shield.webDomains.map { $0.map(FakeApps.label) } ?? [])
            if case .specific(let c, _)? = s.shield.webDomainCategories { webCats.formUnion(c.map(FakeApps.label)) }
            if case .specific(let set)? = s.webContent.blockedByFilter { domains.formUnion(set.compactMap(\.domain)) }
            deny = deny || s.application.denyAppRemoval == true
            auto = auto || s.dateAndTime.requireAutomaticDateAndTime == true
        }
        return ["apps": apps.sorted(), "cats": cats.sorted(), "webs": webs.sorted(), "webCats": webCats.sorted(),
                "domains": domains.sorted(), "denyRemoval": deny, "autoTime": auto]
    }
}

/// The App Group's saved data, every key, in the fixture format World.loadFixture reads: {"data": base64} for data,
/// {"date": seconds since 1970} for dates, {"plain": value} for the rest.
enum GroupSnapshot {
    static func dump(_ defaults: UserDefaults = AppGroup.defaults) -> [String: Any] {
        var out: [String: Any] = [:]
        // only what Arc Lock wrote (the full dictionary also holds the global domain's keys)
        let own = defaults.persistentDomain(forName: AppGroup.id) ?? [:]
        for (key, value) in own {
            if key.hasPrefix("diag.") || key.hasPrefix("calling.") { continue }      // the debug log; in-flight call marks
            switch value {
            case let d as Data: out[key] = ["data": d.base64EncodedString()]
            case let t as Date: out[key] = ["date": t.timeIntervalSince1970]
            default: out[key] = ["plain": value]
            }
        }
        return out
    }

    static func load(_ all: [String: Any], into defaults: UserDefaults = AppGroup.defaults) {
        for key in defaults.dictionaryRepresentation().keys { defaults.removeObject(forKey: key) }
        for (key, any) in all {
            guard let box = any as? [String: Any] else { continue }
            if let b64 = box["data"] as? String, let d = Data(base64Encoded: b64) { defaults.set(d, forKey: key) }
            else if let t = box["date"] as? Double { defaults.set(Date(timeIntervalSince1970: t), forKey: key) }
            else if let v = box["plain"] { defaults.set(v, forKey: key) }
        }
    }
}
#endif
#endif
