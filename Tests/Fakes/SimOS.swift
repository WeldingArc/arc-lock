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

    private static func token<T: Decodable>(_ n: Int, kind: UInt8) -> T {
        var bytes = [UInt8](repeating: 0, count: 128)
        bytes[0] = kind; bytes[1] = UInt8(n & 0xff); bytes[2] = UInt8((n >> 8) & 0xff)
        for i in 3..<128 { bytes[i] = UInt8((i * 31 + n * 7 + Int(kind) * 13) & 0xff) }
        let json = "{\"data\":\"\(Data(bytes).base64EncodedString())\"}"
        do { return try JSONDecoder().decode(T.self, from: Data(json.utf8)) } catch { fatalError("token: \(error)") }
    }

    static func selection(apps: [Int] = [], webs: [Int] = []) -> FamilyActivitySelection {
        var s = FamilyActivitySelection()
        s.applicationTokens = Set(apps.map(app))
        s.webDomainTokens = Set(webs.map(web))
        return s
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
    /// The next n start calls fail the way iOS's dropped connection does (NSCocoaErrorDomain 4097).
    var dropNext = 0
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
        agentWait = 0.31; earlyThresholds = false; earlyNext = 0; dropNext = 0; authorized = true; callDelay = 0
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
            for e in events.keys { deliverWaiting(.threshold(e, name)) }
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
#endif
