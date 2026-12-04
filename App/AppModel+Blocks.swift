// AppModel: changing a block. A save is checked against the lock policy first (a running or used-up block only takes
// additions, a lock-in only stricter changes, a looser change waits for the block's reset); also delete, stop and
// the changes left waiting for a reset.
import Combine
import FamilyControls
import Foundation

extension AppModel {
    /// Stops a running block that isn't strict, until it would have ended (a schedule's window, a limit's day, a
    /// time-out's break). It comes back on its own next time.
    func stop(_ id: UUID) -> Outcome {
        readClock()
        guard let rule = state.rules.first(where: { $0.id == id }), status(rule).isBlocking else { return .saved }
        guard access(rule) == .free else {
            if case .locked(let u, let reason) = access(rule) { return .refused(Self.lockedMessage(until: u, reason: reason, now: now)) }
            if case .lockedIn(let u) = access(rule) { return .refused(Self.lockInStopMessage(until: u)) }
            return .refused(String(localized: "This block has Strict lock. It can't be stopped while it runs."))
        }
        if demo { return .saved }
        let st = state
        if rule.plan.kind == .place {
            // over for this visit: it starts again the next time you arrive
            PlaceVisits.set(id, PlaceRules.stop(PlaceVisits.get(id), now: now))
            ScreenTimeWork.shields { Engine.reconcile(st) }
            monitors { Monitoring.stopPlaceEnd(id); return [] }
            objectWillChange.send()
            return .saved
        }
        guard let until = status(rule).blockingUntil else { return .saved }
        Stops.set(id, until: until)
        let breakOver = rule.plan.kind == .timeout
        // the break is over now: start counting toward the next one (registered when the monitor queue gets to it,
        // with that moment as the count's start)
        if breakOver { Breaks.set(id, until: now) }
        ScreenTimeWork.shields { Engine.reconcile(st) }
        if breakOver { monitors { var errors: [Error] = []; Monitoring.finishBreaks(st, failed: { errors += $0 }); return errors } }
        objectWillChange.send()
        return .saved
    }

    /// Saves a block: a new one (`id` nil), or a change to block `id`, checked against the lock policy (`access`):
    /// applied now, left waiting for the block's reset, or refused.
    func save(plan: RulePlan, selection: FamilyActivitySelection, id: UUID?) -> Outcome {
        readClock()
        var plan = plan
        plan.name = plan.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let refusal = saveRefusal(plan, id: id) { return .refused(refusal) }
        guard let id, let existing = state.rules.first(where: { $0.id == id }) else {
            commit { $0.rules.append(Rule(plan: plan, selection: selection)) }
            return .saved
        }
        let lost = selection.lost(from: existing.selection), gained = selection.gained(over: existing.selection)
        let dir = Change.direction(from: existing.plan, to: plan, selectionLost: lost, selectionGained: gained)
        switch access(existing) {
        case .locked(let until, let reason):
            // Running with Strict lock, used up, on a break or during a lock-in: more apps and websites still apply
            // at once (only stricter), nothing else does.
            guard Change.onlyAdds(from: existing.plan, to: plan, selectionLost: lost, selectionGained: gained) else {
                return .refused(Self.lockedMessage(until: until, reason: reason, now: now))
            }
            return apply(plan, selection, to: existing, keepPending: true)
        case .lockedIn(let until):
            return saveLockedIn(plan, selection, to: existing, until: until, direction: dir, lost: lost, gained: gained)
        case .stricterOnly(let from) where dir == .looser:
            return saveForReset(plan, selection, to: existing, from: from)
        default:
            return apply(plan, selection, to: existing, keepPending: false)
        }
    }

    /// Why `plan` can't be saved at all, whatever the lock policy says, or nil: schedules must leave a free hour a
    /// day, and iOS lets one app watch only so many blocks and places. `id`: the block being changed (nil: a new one).
    private func saveRefusal(_ plan: RulePlan, id: UUID?) -> String? {
        if plan.kind == .schedule && plan.isOn {
            let others = state.rules.filter { $0.id != id }.map(\.plan)
            guard Coverage.leavesFreeTime(others + [plan]) else {
                return String(localized: "Together your schedules would leave less than an hour a day free. Keep a free hour, so you can always open Arc Lock and change them.")
            }
        }
        // a change waiting for its reset counts too, if it needs more of iOS's monitors than the running version; the
        // widgets' screen time only while it holds a monitor (paused, it gives way: no change is refused for it)
        let others = Capacity.plans(state.rules.filter { $0.id != id })
        let reserved = id == nil ? state.unreadRules.count : 0, tracker = UsageTracker.takesRoom(state)
        guard Capacity.fits(others + [plan], reserved: reserved, tracker: tracker) else {
            if tracker, Capacity.fits(others + [plan], reserved: reserved) {
                return String(localized: "With screen time in widgets on, there can be up to \(Capacity.maxBlocks(tracker: true)) blocks, and a time-out counts as two. Delete one, or turn off screen time in widgets in Settings.")
            }
            return String(localized: "iOS lets one app watch only so many blocks: up to \(Capacity.maxBlocks(tracker: false)), and a time-out counts as two. Delete one first.")
        }
        if plan.kind == .place {
            let elsewhere = state.rules.filter { $0.id != id && $0.plan.kind == .place }.reduce(0) { $0 + $1.plan.places.count }
            guard elsewhere + plan.places.count <= Limits.maxPlaces else {
                return String(localized: "iOS lets one app watch up to \(Limits.maxPlaces) places in all. Remove a place first.")
            }
        }
        return nil
    }

    /// A change during a lock-in: anything stricter applies now; nothing looser until it ends. Only added apps and
    /// websites also join a change waiting for its reset; any other change replaces it (it was looser than this one).
    private func saveLockedIn(_ plan: RulePlan, _ selection: FamilyActivitySelection, to existing: Rule, until: Date,
                              direction dir: ChangeDirection, lost: Bool, gained: Bool) -> Outcome {
        if dir == .looser { return .refused(Self.lockInLooserMessage(until: until)) }
        let adds = Change.onlyAdds(from: existing.plan, to: plan, selectionLost: lost, selectionGained: gained)
        // A change an older version left waiting can be stricter than the running block (1.1.1 and earlier queued a
        // stricter time-out change for its reset). The editor shows the running version during a lock-in, so this
        // edit doesn't include it: the edit applies now, and the waiting change keeps waiting with the edit in it
        // too (the stricter of each), instead of the edit dropping it. Landing early could restart a time-out's
        // count; it lands as it was going to.
        if dir == .stricter, !adds, let waiting = existing.pending, let waitingPlan = waiting.plan {
            let waitingSelection = waiting.selection ?? existing.selection
            if Change.direction(from: existing.plan, to: waitingPlan, selectionLost: waitingSelection.lost(from: existing.selection),
                                selectionGained: waitingSelection.gained(over: existing.selection)) != .looser,
               let both = Change.strictest(waitingPlan, plan) {
                let bothSelection = waitingSelection.adding(selection)
                let stillWaiting = both == plan && bothSelection == selection
                    ? nil : RuleChange(plan: both, selection: bothSelection, effectiveAt: waiting.effectiveAt)
                return apply(plan, selection, to: existing, keepPending: false, replacingPending: .some(stillWaiting))
            }
        }
        if dir == .same, existing.pending != nil {
            // nothing changed but maybe the name: the waiting change stays, under the new name
            let o = apply(plan, selection, to: existing, keepPending: true)
            commit { st in
                guard let i = st.rules.firstIndex(where: { $0.id == existing.id }), var w = st.rules[i].pending?.plan else { return }
                w.name = plan.name
                st.rules[i].pending?.plan = w
            }
            return o
        }
        return apply(plan, selection, to: existing, keepPending: adds)
    }

    /// A looser change while a daily limit or time-out counts: it waits for the block's reset, at `from`. The editor
    /// shows the change waiting for the reset; if this save only adds apps or websites to it, those apply to the
    /// running version now (and the waiting change keeps them), like any addition.
    private func saveForReset(_ plan: RulePlan, _ selection: FamilyActivitySelection, to existing: Rule, from: Date) -> Outcome {
        let id = existing.id
        if let waiting = existing.pending, let waitingPlan = waiting.plan {
            let waitingSelection = waiting.selection ?? existing.selection
            if Change.onlyAdds(from: waitingPlan, to: plan, selectionLost: selection.lost(from: waitingSelection),
                               selectionGained: selection.gained(over: waitingSelection)) {
                let added = selection.subtracting(waitingSelection)
                let addedDomains = plan.domains.filter { !waitingPlan.domains.contains($0) }
                var running = existing.plan
                for d in addedDomains where !running.domains.contains(d) { running.domains.append(d) }
                // (an app the waiting change takes out and you put back stays in it, too)
                return apply(running, existing.selection.adding(added), to: existing, keepPending: true,
                             pendingAdditions: (added, addedDomains))
            }
        }
        commit { st in
            guard let i = st.rules.firstIndex(where: { $0.id == id }) else { return }
            st.rules[i].pending = RuleChange(plan: plan, selection: selection, effectiveAt: from)
        }
        return .scheduled(from)
    }

    /// Applies a saved change now. `keepPending` = only apps or websites were added to a locked block: a change
    /// already waiting for its reset stays queued and gets the same additions (`pendingAdditions`, or else what's new
    /// over the running version), so they aren't undone when it lands.
    /// `replacingPending`: the waiting change afterwards, given as is (`.some(nil)`: none).
    private func apply(_ plan: RulePlan, _ selection: FamilyActivitySelection, to existing: Rule, keepPending: Bool,
                       pendingAdditions: (FamilyActivitySelection, [String])? = nil,
                       replacingPending: RuleChange?? = nil) -> Outcome {
        let id = existing.id
        // iOS silently shields nothing for a set over its cap: neither the running version nor a waiting change that
        // gets the additions may go over it
        let merged = Self.mergedWaitingChange(plan, selection, existing: existing, keepPending: keepPending,
                                              pendingAdditions: pendingAdditions, replacingPending: replacingPending)
        if Self.overCap(selection, plan.domains) || Self.overCap(merged?.selection, merged?.plan?.domains) {
            return .refused(String(localized: "Choose at most \(Limits.maxApps) apps and \(Limits.maxDomains) websites — or pick whole categories instead."))
        }
        let lost = selection.lost(from: existing.selection)
        // A new threshold, new apps or a new reset time make iOS count the block again. A daily limit then counts its
        // whole day, use from before the change included (Monitoring.plan): a stricter limit applies at once, and locks
        // at once if that use already fills it. A time-out — or a limit counting from registration, right after its
        // reset time changed — keeps the use its marks prove (Monitoring.credit): its count goes on, not over.
        let restarts = plan.kind.countsUse && existing.plan.kind == plan.kind &&
            (plan.limitMinutes != existing.plan.limitMinutes || selection != existing.selection || plan.resetAt != existing.plan.resetAt)
        // a block that becomes strict runs again, even if it was stopped by hand
        if !demo && state.isStrict(plan, id: id, now: now) && !state.isStrict(existing.plan, id: id, now: now) { Stops.clear(id) }
        // a place block with another place, ending or days starts over: iOS says again where you are
        let placeRestarts = !demo && existing.plan.kind == .place && PlaceRules.restartsVisit(from: existing.plan, to: plan)
            && !(PlaceRules.onlyDaysAdded(from: existing.plan, to: plan) && PlaceRules.isRunning(PlaceVisits.get(id), now: now))
        if placeRestarts {
            PlaceVisits.clear(id)
            monitors { Monitoring.stopPlaceEnd(id); return [] }
        }
        defer { if placeRestarts { PlaceWatcher.shared.recheck(id) } }
        var breakNow = false
        if restarts && !demo { breakNow = restartCount(plan, existing: existing, lost: lost) }
        // A limit or time-out that starts counting today because of this change (today added to its days): iOS kept
        // counting while it rested, and a threshold it passed then (ignored) isn't reported again today, so it's
        // registered again — a limit then counts today's use at once, a time-out from now.
        var updated = existing
        updated.plan = plan
        let startsCounting = !demo && plan.kind.countsUse && Engine.counts(updated, now: now, calendar: calendar)
            && !Engine.counts(existing, now: now, calendar: calendar)
        commit(force: startsCounting ? [id] : []) { st in
            guard let i = st.rules.firstIndex(where: { $0.id == id }) else { return }
            st.rules[i].plan = plan
            st.rules[i].selection = selection
            if case .some(let given) = replacingPending {
                st.rules[i].pending = given
            } else if keepPending, let p = st.rules[i].pending {
                let more = pendingAdditions ?? (selection.subtracting(existing.selection), plan.domains.filter { !existing.plan.domains.contains($0) })
                st.rules[i].pending = merged ?? p.adding(more.0, domains: more.1)
            } else {
                st.rules[i].pending = nil
            }
        }
        if breakNow, let rule = state.rules.first(where: { $0.id == id }), (Breaks.until(id) ?? .distantPast) <= now {
            startBreakNow(rule)
        }
        return .saved
    }

    /// The change still waiting for the block's reset once this one applies: `replacingPending` as given, or with
    /// `keepPending` the one waiting now plus this change's additions (`pendingAdditions`, or what's new over the
    /// running version).
    private static func mergedWaitingChange(_ plan: RulePlan, _ selection: FamilyActivitySelection, existing: Rule,
                                            keepPending: Bool, pendingAdditions: (FamilyActivitySelection, [String])?,
                                            replacingPending: RuleChange??) -> RuleChange? {
        var merged: RuleChange?
        if case .some(let given) = replacingPending {
            merged = given
        } else if keepPending, let p = existing.pending {
            merged = p.adding(pendingAdditions?.0 ?? selection.subtracting(existing.selection),
                              domains: pendingAdditions?.1 ?? plan.domains.filter { !existing.plan.domains.contains($0) })
        }
        return merged
    }

    /// More apps or websites than iOS shields in one set (it then silently shields nothing).
    private static func overCap(_ s: FamilyActivitySelection?, _ domains: [String]?) -> Bool {
        (s.map { $0.applicationTokens.count > Limits.maxApps || $0.webDomainTokens.count > Limits.maxDomains } ?? false)
            || (domains?.count ?? 0) > Limits.maxDomains
    }

    /// A change that makes iOS count the block again (a new threshold, new apps or a new reset time): the use so far
    /// carries over to the new count as its mark. Returns true when a time-out's carried use already fills its new use
    /// time: its break is due now.
    private func restartCount(_ plan: RulePlan, existing: Rule, lost: Bool) -> Bool {
        let id = existing.id
        var breakNow = false
        let newPeriod = plan.resetAt != existing.plan.resetAt
        // a limit's new reset time: the new day may have begun before now, with use the old day already counted —
        // it counts from now until its first reset under the new time (Monitoring.plan)
        if newPeriod && plan.kind == .limit {
            FreshCounts.set(id, until: Period.end(after: now, resetAt: plan.resetAt, calendar: calendar))
        }
        // the use so far this period (a time-out: this stretch of use), as its marks prove it, goes on counting: the
        // bar shows it until iOS reports the new count, and a count that starts at registration starts from it
        // (Monitoring.credit). Not when an app was taken out (its use may be in there) or a new period begins. The
        // same limit keeps its mark exactly (LimitMath.carriedLevel), so adding apps never hands time out again.
        var level = 0
        if existing.plan.isOn, Engine.counts(existing, now: now, calendar: calendar) {
            level = carriedLevel(plan, existing: existing, lost: lost, newPeriod: newPeriod)
        }
        Marks.clear(id)
        Credits.clear(id)          // carried-over use from versions before 1.1.1: the new count includes it
        if plan.isOn && level > 0 {
            // a time-out made shorter than the use so far: its break is due now
            if plan.kind == .timeout && level >= 10 { breakNow = true }
            else { Marks.raise(id, to: level, now: now, period: periodStart(plan)) }
        }
        return breakNow
    }

    /// The use so far, in tenths, that a restarted count carries over (see `restartCount`).
    private func carriedLevel(_ plan: RulePlan, existing: Rule, lost: Bool, newPeriod: Bool) -> Int {
        let id = existing.id
        // a time-out's use since its last mark isn't known (its marks come every tenth): count it as up to the
        // next mark, so restarting the count by an edit never hands minutes back. At worst the break comes up
        // to a tenth of the old use time early. (Found by the Opus check, 2026-12-01: lowering the use time
        // tap by tap, or adding apps, used to add time; a lock-in now lets anyone make that edit.)
        // a count that began at registration (a time-out's stretch, a limit counting from registration): its
        // use since the last mark counts as the most it can be, so the restarted count hands nothing back
        let fromRegistration = existing.plan.kind == .timeout
            || (existing.plan.kind == .limit && !Monitoring.countsEarlierUse(existing.plan, id: id, now: now))
        if existing.plan.kind == plan.kind && fromRegistration && !lost && !newPeriod {
            let period = periodStart(existing.plan)
            var proven = Marks.get(id).flatMap { abs($0.day.timeIntervalSince(period)) < 1 ? $0.at : nil }
                ?? Monitoring.countingSince(id, resetAt: existing.plan.resetAt, now: now, calendar: calendar)
            // a break that has ended (by its time or End break) before its end was processed: the new stretch
            // began then, whatever the registration still says (found by the Opus recheck, 2026-12-03)
            if existing.plan.kind == .timeout, let ended = Breaks.until(id), ended <= now, ended > proven { proven = ended }
            let minutes = max(0, Int((now.timeIntervalSince(proven) / 60).rounded(.up)))
            return LimitMath.carriedLevelUpward(level: usageLevel(existing), oldLimit: existing.plan.limitMinutes,
                                                newLimit: plan.limitMinutes, minutesSinceProven: minutes,
                                                everyTenth: Monitoring.marksEveryTenth(id))
        } else {
            return LimitMath.carriedLevel(level: usageLevel(existing), oldLimit: existing.plan.limitMinutes,
                                          newLimit: plan.limitMinutes, selectionLost: lost, startsOver: newPeriod)
        }
    }

    /// A time-out made shorter than its use so far: its break starts now.
    private func startBreakNow(_ rule: Rule) {
        let id = rule.id
        // the break shows (and shields) at once; its monitor follows when iOS gets to it
        let at = now
        Monitoring.markBreak(rule, now: at)
        monitors { Monitoring.watchBreak(rule, now: at); return [] }
        // as for a break the monitor starts: a time-out still keeping Strict lock after it was switched off stays
        // strict until this break ends, even past its reset
        let back = now.addingTimeInterval(TimeInterval(rule.plan.breakMinutes * 60))
        if !state.strictLock, let held = state.strictUntil[id.uuidString], held > now, held < back {
            commit { _ = $0.holdThroughBreak(id, until: back, now: now) }
        }
        let st = state
        ScreenTimeWork.shields { Engine.reconcile(st) }
        toast = L("Time for a %@ break. Back at %@.", minutesText(rule.plan.breakMinutes), Fmt.time(back))
    }

    func delete(_ id: UUID) -> Outcome {
        readClock()
        guard let rule = state.rules.first(where: { $0.id == id }) else { return .saved }
        switch access(rule) {
        case .locked(let until, let reason):
            return .refused(Self.lockedMessage(until: until, reason: reason, now: now))
        case .lockedIn(let until):
            return .refused(Self.lockInDeleteMessage(until: until))
        case .stricterOnly(let from):
            commit { st in
                guard let i = st.rules.firstIndex(where: { $0.id == id }) else { return }
                st.rules[i].pending = RuleChange(plan: nil, selection: nil, effectiveAt: from)
            }
            return .scheduled(from)
        case .free:
            let store = Engine.store(for: id, in: state)
            commit { $0.rules.removeAll { $0.id == id } }
            if demo { return .saved }
            Marks.clear(id)
            Credits.clear(id)
            Restarts.clear(id)
            FreshCounts.clear(id)
            Breaks.clear(id)
            Stops.clear(id)
            PlaceVisits.clear(id)
            // the slot in shield order (a new block may take it next); the monitors and the registration record after
            // the queued sync, so a registration of this block still under way can't leave its record behind
            if let store { ScreenTimeWork.shields { Shielding.clear(store) } }
            monitors {
                Monitors.stop([Names.breakActivity(id), Names.placeActivity(id)])
                Monitoring.forget(id)
                return []
            }
            return .saved
        }
    }

    /// When a pending change really takes effect: its own time, or the end of a lock-in that holds it back.
    func effectiveDate(_ p: RuleChange, plan: RulePlan) -> Date {
        Pending.effectiveDate(p.effectiveAt, plan: plan, lockInUntil: state.lockInUntil, now: now, calendar: calendar)
    }

    /// Undoing a pending looser change only makes things stricter, so it's always allowed — even during a lock-in.
    func cancelPending(_ id: UUID) {
        commit { st in
            guard let i = st.rules.firstIndex(where: { $0.id == id }) else { return }
            st.rules[i].pending = nil
        }
    }
}
