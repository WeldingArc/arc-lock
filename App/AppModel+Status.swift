// AppModel: what the screens show and what may change now: each block's status and edit access, the holds left
// after Strict lock went off, Block now, places and room for more blocks, read from the shared state.
import Foundation

extension AppModel {
    func status(_ r: Rule) -> RuleStatus {
        #if DEBUG
        if demo {
            return Status.of(r.plan, now: now, reachedAt: reachedAt(r.id), breakUntil: Demo.breakUntil(r.id), visit: Demo.visit(r.id),
                             calendar: calendar)
        }
        #endif
        return Status.of(r.plan, now: now, reachedAt: reachedAt(r.id), breakUntil: Breaks.until(r.id),
                         stoppedUntil: Stops.until(r.id), visit: r.plan.kind == .place ? PlaceVisits.get(r.id) : nil,
                         calendar: calendar)
    }
    private func reachedAt(_ id: UUID) -> Date? {
        #if DEBUG
        if demo { return Demo.reachedAt(id) }
        #endif
        return Marks.reachedAt(id)
    }
    func access(_ r: Rule) -> EditAccess {
        Policy.access(status: status(r), lockInUntil: state.lockInUntil, strict: state.isStrictByItself(r, now: now), now: now, calendar: calendar,
                      nextReset: r.plan.kind.countsUse ? nextReset(r.plan) : nil)
    }
    /// A running block (or break) that may be stopped by hand: not strict, or Strict lock is off in Settings.
    func canStop(_ r: Rule) -> Bool { status(r).isBlocking && access(r) == .free }
    var canStopSession: Bool { activeSession.map { !state.isStrict($0, now: now) } ?? false }
    var strictLockActive: Bool { state.strictLock }
    /// With Strict lock off: until when this block keeps it (it was running or counting when Strict lock went off).
    func strictHold(_ r: Rule) -> Date? {
        guard !state.strictLock, r.plan.strict, let until = state.strictUntil[r.id.uuidString], until > now else { return nil }
        return until
    }
    /// "5:00 PM", or "you leave" for a running place block that ends when you leave.
    func holdText(_ r: Rule, _ until: Date) -> String {
        if r.plan.kind == .place, r.plan.untilLeave, case .atPlace = status(r) { return String(localized: "you leave") }
        return Fmt.moment(until, now: now)
    }
    /// The blocks still keeping Strict lock after it was turned off, soonest first.
    var heldRules: [Rule] {
        state.rules.filter { strictHold($0) != nil }.sorted { (strictHold($0) ?? now) < (strictHold($1) ?? now) }
    }
    /// A Block now keeping Strict lock after it was turned off.
    var sessionHeld: Bool { activeSession.map { !state.strictLock && state.isStrict($0, now: now) } ?? false }
    func usageLevel(_ r: Rule) -> Int {
        #if DEBUG
        if demo { return Demo.level(r.id) }
        #endif
        return Marks.level(r.id, period: periodStart(r.plan))
    }
    var lockInActive: Bool { Policy.lockInActive(state.lockInUntil, now: now) }
    /// When a daily limit's or time-out's current period began, and when it resets next.
    func periodStart(_ p: RulePlan) -> Date { Period.start(containing: now, resetAt: p.resetAt, calendar: calendar) }
    func nextReset(_ p: RulePlan) -> Date { Period.end(after: now, resetAt: p.resetAt, calendar: calendar) }
    var activeSession: FocusSession? { state.session.flatMap { $0.endsAt > now ? $0 : nil } }
    var schedules: [Rule] { state.rules.filter { $0.plan.kind == .schedule } }
    var limits: [Rule] { state.rules.filter { $0.plan.kind == .limit } }
    var timeouts: [Rule] { state.rules.filter { $0.plan.kind == .timeout } }
    var places: [Rule] { state.rules.filter { $0.plan.kind == .place } }
    /// Whether you're at a place block's place right now (as iOS last reported).
    func isAtPlace(_ r: Rule) -> Bool {
        #if DEBUG
        if demo { return Demo.visit(r.id)?.inside ?? false }
        #endif
        return PlaceVisits.get(r.id)?.inside ?? false
    }
    /// Every block keeps a monitor and a store slot; iOS allows an app 20 monitors, so Arc Lock keeps up to 18 blocks.
    var canAddRule: Bool { canAdd(.limit) }
    func canAdd(_ kind: RuleKind) -> Bool {
        Capacity.fits(state.rules.map(\.plan) + [RulePlan(kind: kind)], reserved: state.unreadRules.count, tracker: UsageTracker.takesRoom(state))
    }

    /// Blocks holding something right now, soonest end first. A place block running until you leave has no end:
    /// its `until` is `.distantFuture` (shown as "until you leave").
    var blockingNow: [(name: String, until: Date, kind: RuleKind?, rule: Rule?)] {
        var out = state.rules.compactMap { r -> (String, Date, RuleKind?, Rule?)? in
            let s = status(r)
            if case .atPlace = s { return (r.plan.displayName, .distantFuture, r.plan.kind, r) }
            return s.blockingUntil.map { (r.plan.displayName, $0, r.plan.kind, r) }
        }
        if let s = activeSession { out.append((String(localized: "Block now"), s.endsAt, nil, nil)) }
        return out.sorted { $0.1 < $1.1 }.map { (name: $0.0, until: $0.1, kind: $0.2, rule: $0.3) }
    }

    var nextStart: (rule: Rule, at: Date)? {
        state.rules.compactMap { r -> (Rule, Date)? in
            if case .waiting(let next?) = status(r) { return (r, next) }
            return nil
        }.min { $0.1 < $1.1 }.map { (rule: $0.0, at: $0.1) }
    }
}
