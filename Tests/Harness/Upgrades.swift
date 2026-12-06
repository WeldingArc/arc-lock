// Updating from every released version keeps every block and every time exactly as it was (Josh, 2026-12-03: "make sure
// past blocks and times carry over accurately for those who update").
//
// Each fixture in Tests/Fixtures/upgrade/<version>/ was made by that version's own code on the simulated iPhone
// (tools/make_upgrade_fixtures.py): the App Group's saved data, iOS's monitors with their counts and the shields at the
// moment of the update, then what that version enforced and showed over the next hours. Here the new version starts
// from the same moment and must:
//  1. read every saved field as the old version wrote it (blocks, waiting changes, use marks, breaks, place visits,
//     registrations, settings), with nothing it can't read;
//  2. show every block the same way (running until, minutes used, on a break until, locked until, Strict lock);
//  3. keep it all when it saves (an unrelated change, then a fresh start);
//  4. enforce the same shields, at the same minutes, as the old version would have over the following hours (a daily
//     count never restarts mid-day, no extra free time), and show the same at each checkpoint.
// Differences that follow from a decision Josh made since are listed in `expected`, each with its reason.
import FamilyControls
import Foundation

extension Scenarios {
    /// One scenario per upgrade fixture ($HARNESS_UPGRADE, set by tools/run_scenarios.py).
    static var upgrades: [Scenario] {
        guard let dir = ProcessInfo.processInfo.environment["HARNESS_UPGRADE"],
              let versions = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
        var out: [Scenario] = []
        for v in versions.sorted() {
            let files = ((try? FileManager.default.contentsOfDirectory(atPath: "\(dir)/\(v)")) ?? []).filter { $0.hasSuffix(".json") }
            for f in files.sorted() {
                let world = String(f.dropLast(5))
                out.append(Scenario(name: "upgrade \(v) → now: \(world)") { Upgrade.check("\(dir)/\(v)/\(f)", version: v, world: world) })
            }
        }
        return out
    }
}

@MainActor
enum Upgrade {
    /// A difference from the old version that follows from a decision made since. `what` is the check ("view.access",
    /// "saved.strictLock", "key.registration", "effects.looser.a2"…, matched as a prefix), `versions`/`worlds` limit it
    /// (empty: any), `when` looks at the old and new values. Anything else that differs fails.
    struct Allowance {
        var versions: Set<String> = []
        var worlds: Set<String> = []
        let what: String
        var when: (_ old: String, _ new: String) -> Bool = { _, _ in true }
        let why: String
    }

    static let expected: [Allowance] = [
        // Lock in takes stricter changes (branch lockin-stricter)
        Allowance(worlds: ["lock-in", "lock-in-1-day"], what: "view.access", when: { o, n in
            (o.contains("reason: LockReason.lockIn") || o.contains("reason: LockReason.running"))
                && (n.hasPrefix("lockedIn(") || (n.hasPrefix("locked(") && !n.contains("lockIn")))
        }, why: "during a lock-in a block can now be made stricter (Josh, 2026-12-01); loosening, deleting and stopping are still refused, and a block strict by itself stays locked while it runs"),
        Allowance(worlds: ["lock-in"], what: "saved.rules.*.pending.effectiveAt", when: { line, _ in
            let n = line.split(separator: " ").compactMap { Double($0) }
            return n.count == 2 && n[1] > n[0]
        }, why: "a change waiting for its reset is held by a lock-in and lands at the first reset after it ends (since 1.1.0; 1.0.3 held it until then too): the saved date now says when, and it lands at the same moment"),
        // time-out progress, recorded since 1.1.2
        Allowance(versions: ["1.0.3", "1.1.0", "1.1.1"], what: "view.level.timeout", when: { o, _ in o == "0" },
                  why: "time-outs show how far into a stretch you are since 1.1.2 (older versions recorded nothing); shown once the time-out registers the new way, after its next break"),
        // limits from 1.1.0 and earlier count their whole day (1.1.1, build 18)
        Allowance(versions: ["1.0.3", "1.1.0"], what: "key.registration.limit", when: { o, n in
            !o.contains("pastActivity") && n.contains("\"pastActivity\":true")
        }, why: "a daily limit registered by 1.1.0 or earlier counted only from its registration (iOS can stop reporting such a count, Josh's iPhone 2026-11-23); registered again to count its whole day, earlier use included (1.1.1's fix): its count can only go up"),
        Allowance(versions: ["1.0.3", "1.1.0"], what: "update.start.rule.limit", when: { o, _ in
            !o.contains("pastActivity") && o.range(of: #""start":\{"hour":\d+,"minute":0\}"#, options: .regularExpression) != nil
        },
                  why: "a daily limit registered by 1.1.0 or earlier is registered again to count its whole day (1.1.1's fix): its count can only go up"),
        Allowance(versions: ["1.0.3", "1.1.0"], what: "key.regat.limit.wholeday",
                  why: "registered again to count its whole day (1.1.1's fix for limits from 1.1.0 and earlier)"),
        Allowance(versions: ["1.0.3", "1.1.0"], worlds: ["pending"], what: "effects.stricter.a2",
                  why: "1.0.3 and 1.1.0 carried a stricter limit's earlier use rounded down to a tenth (24 of 25 minutes); counting the whole day since 1.1.1 is exact, so it locks a minute sooner"),
        // a Strict lock switch-off saved by 1.0.3 (it waited for midnight) is applied the 1.1.0 way
        Allowance(versions: ["1.0.3"], worlds: ["settings", "strict-off"], what: "view.strictLock",
                  why: "1.0.3 kept Strict lock on until midnight after it was switched off; since 1.1.0 (Josh, 2026-10-28) it goes off at once and each strict block running or counting keeps it until its own end or reset. 1.1.0 converts a 1.0.3 switch-off that way, and so does the new version (Josh, 2026-12-03: keep as is)"),
        Allowance(versions: ["1.0.3"], worlds: ["settings", "strict-off"], what: "saved.strictLock",
                  why: "Strict lock switch-off from 1.0.3 applied the 1.1.0 way (strictLock off, holds in strictUntil)"),
        Allowance(versions: ["1.0.3"], worlds: ["strict-off"], what: "view.strict.schedule", when: { o, n in o == "true" && n == "false" },
                  why: "with Strict lock switched off, a strict schedule not running at the update isn't held (1.1.0's rule); 1.0.3 would have kept it strict until midnight. Josh, 2026-12-03: keep as is"),
        Allowance(versions: ["1.0.3"], worlds: ["strict-off"], what: "view.access.schedule", when: { o, n in o.hasPrefix("locked(") && n == "free" },
                  why: "the evening schedule starts without Strict lock (1.1.0's switch-off rule), so it can be stopped; 1.0.3 kept it strict until midnight. Josh, 2026-12-03: keep as is"),
        Allowance(versions: ["1.0.3"], worlds: ["strict-off"], what: "view.canStop.schedule",
                  why: "the evening schedule starts without Strict lock (1.1.0's switch-off rule). Josh, 2026-12-03: keep as is"),
        Allowance(versions: ["1.0.3"], worlds: ["settings", "strict-off"], what: "effects.looser.no-deleting-apps", when: { span, _ in span.hasSuffix("23:59–00:00") },
                  why: "switch-offs and strict holds take effect within a minute of their time since 1.1.0 (Engine.edge), so deleting apps is allowed from 23:59, not 00:00"),
        Allowance(versions: ["1.0.3"], worlds: ["strict-off"], what: "effects.looser.automatic-clock", when: { span, _ in span.hasSuffix("23:59–00:00") },
                  why: "strict holds end within a minute of their time since 1.1.0 (Engine.edge): the clock is free from 23:59, not 00:00"),
    ]

    static func check(_ file: String, version: String, world: String) -> World {
        guard let fx = UpgradeJSON.read(file) else {
            let w = World("upgrade-\(version)-\(world)", fixture: [:])
            w.fail("fixture \(file) unreadable", #line)
            return w
        }
        let w = World("upgrade-\(version)-\(world)", fixture: fx)
        let defaults = fx["defaults"] as? [String: Any] ?? [:]
        let oldState = json(defaults["state.v1"]) as? [String: Any] ?? [:]
        let tag = "\(version)/\(world)"

        // 1. read as saved, before the new version does anything
        readChecks(w, defaults: defaults, oldState: oldState, tag: tag)

        // 2. the new version opens (the update), and shows what the old one showed at that moment
        let callsBefore = SimOS.shared.calls.count
        w.startApp()
        w.openApp()
        updateCalls(w, calls: Array(SimOS.shared.calls.dropFirst(callsBefore)), defaults: defaults, tag: tag)
        compareStores(w, old: fx["shields"] as? [String: Any] ?? [:], tag: tag)
        let old = fx["old"] as? [String: Any] ?? [:]
        let oldLooks = old["looks"] as? [[String: Any]] ?? []
        if let first = oldLooks.first { compareView(w, old: first["view"] as? [String: Any] ?? [:], new: w.view(), at: "update", tag: tag) }

        // 3. nothing is lost when it saves: an unrelated change (heads-ups off and on again), then a fresh start
        let afterOpen = savedState()
        compareSaved(w, old: oldState, new: afterOpen, when: "after opening", tag: tag)
        let heads = w.model.state.headsUp
        w.model.setHeadsUp(!heads)
        w.settle()
        w.model.setHeadsUp(heads)
        w.settle()
        w.restartApp()
        let afterSave = savedState()
        // written again in full by the save: nothing lost, and read back the same (fields it adds are its defaults)
        let changed = JSONDiff.lost(afterOpen, afterSave)
        w.check(changed.isEmpty, "an unrelated save changed the saved blocks: \(changed.prefix(6))")
        w.check(decoded(afterOpen) == decoded(afterSave), "an unrelated save changed what the saved blocks read as")
        compareSaved(w, old: oldState, new: afterSave, when: "after a save and a fresh start", tag: tag)
        compareKeys(w, old: defaults, tag: tag)
        let keysAfterUpdate = GroupSnapshot.dump()

        // 4. the same steps as the old version, from the same moment: the same shields at the same minutes
        let steps = (fx["steps"] as? [[String: Any]] ?? []).compactMap(Step.init(json:))
        let rec = Recorder()
        rec.look("update", w.view())
        StepRunner.run(steps, recorder: rec, settle: { w.settle() }, open: { w.openApp(); return w.view() },
                       cross: { id, spot, inside in w.cross(id, inside: inside, spot: spot) })
        compareEffects(w, old: old["effects"] as? [[String: Any]] ?? [], new: rec.effects, tag: tag)
        for (o, n) in zip(oldLooks.dropFirst(), rec.looks.dropFirst()) {
            compareView(w, old: o["view"] as? [String: Any] ?? [:], new: n["view"] as? [String: Any] ?? [:],
                        at: o["label"] as? String ?? "?", tag: tag)
        }
        w.check(oldLooks.count == rec.looks.count, "checkpoints: \(oldLooks.count) old, \(rec.looks.count) new")
        // $HARNESS_UPGRADE_DUMP: what the new version saved, showed and enforced, for checking these comparisons
        // independently (each file next to its fixture's name)
        if let out = ProcessInfo.processInfo.environment["HARNESS_UPGRADE_DUMP"] {
            UpgradeJSON.write(["version": version, "world": world, "savedAfterOpen": afterOpen, "savedAfterSave": afterSave,
                               "keysAfterUpdate": keysAfterUpdate, "new": rec.json, "notes": w.notes],
                              to: "\(out)/\(version)-\(world).json")
        }
        return w
    }

    // MARK: 1. reading

    static func readChecks(_ w: World, defaults: [String: Any], oldState: [String: Any], tag: String) {
        DecodeReport.droppedPending = 0
        let s = StateStore.load()
        w.check(s.isSetUp, "the saved state reads as set up")
        w.check(s.unreadRules.isEmpty && !s.hadUnreadable, "every block can be read (\(s.unreadRules.count) can't)")
        w.check(DecodeReport.droppedPending == 0, "no waiting change dropped (\(DecodeReport.droppedPending))")
        let oldRules = oldState["rules"] as? [[String: Any]] ?? []
        w.check(s.rules.count == oldRules.count, "\(oldRules.count) blocks saved, \(s.rules.count) read")
        let reencoded = (try? JSONEncoder().encode(s)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? [:]
        for p in JSONDiff.lost(oldState, reencoded) { w.fail("read differently: \(p)", #line) }
        // fields an older version didn't save come back as what it assumed
        for (r, raw) in zip(s.rules, oldRules) {
            let plan = raw["plan"] as? [String: Any] ?? [:]
            if plan["resetAt"] == nil { w.check(r.plan.resetAt == .midnight, "\(r.plan.name): no reset time saved → midnight") }
            if plan["places"] == nil { w.check(r.plan.places.isEmpty, "\(r.plan.name): no places saved → none") }
            if plan["untilLeave"] == nil { w.check(r.plan.untilLeave, "\(r.plan.name): untilLeave defaults to true") }
            if plan["strict"] == nil { w.check(r.plan.strict, "\(r.plan.name): Strict lock defaults to on") }
        }
        // the other saved records, each read with today's type and written back the same
        for (key, box) in defaults {
            let family = String(key.prefix { $0 != "." })
            guard let raw = json(box) else { continue }
            var again: Any?
            switch family {
            case "mark": again = reread(UsageMark.self, box)
            case "break": again = reread(BreakMark.self, box)
            case "visit": again = reread(PlaceVisit.self, box)
            case "registration": again = reread(Registration.self, box)
            default: continue
            }
            guard let again else { w.fail("\(key) can't be read", #line); continue }
            for p in JSONDiff.lost(raw, again) { w.fail("\(key) read differently: \(p)", #line) }
        }
        if let theme = (defaults["theme"] as? [String: Any])?["plain"] as? String {
            // 1.2.0: Dusk, Midnight, Aurora and Sky are the looks. A saved Navy, Graphite or Paper loads as Midnight
            // (Josh, 2026-12-06); Forest and Plum (removed 2026-12-04) load as Dusk, the look until one is picked.
            let expect: ArcTheme = ["navy", "graphite", "paper"].contains(theme) ? .midnight
                : ["forest", "plum"].contains(theme) ? .dusk : ArcTheme(rawValue: theme) ?? .dusk
            w.check(ArcTheme.current == expect, "saved theme \(theme) loads as \(expect.rawValue), found \(ArcTheme.current.rawValue)")
        }
    }

    static func reread<T: Codable>(_ type: T.Type, _ box: Any?) -> Any? {
        guard let d = data(box), let v = try? JSONDecoder().decode(T.self, from: d), let e = try? JSONEncoder().encode(v) else { return nil }
        return try? JSONSerialization.jsonObject(with: e)
    }

    // MARK: 2. showing

    static func compareView(_ w: World, old: [String: Any], new: [String: Any], at label: String, tag: String) {
        let newBlocks = Dictionary((new["blocks"] as? [[String: Any]] ?? []).map { ($0["id"] as? String ?? "", $0) }) { a, _ in a }
        let oldBlocks = old["blocks"] as? [[String: Any]] ?? []
        w.check(oldBlocks.count == newBlocks.count, "[\(label)] \(oldBlocks.count) blocks shown before, \(newBlocks.count) now")
        for o in oldBlocks {
            let id = o["id"] as? String ?? ""
            guard let n = newBlocks[id] else { w.fail("[\(label)] block \(id.prefix(8)) no longer shown", #line); continue }
            let kind = o["kind"] as? String ?? ""
            for key in o.keys.sorted() where key != "id" {
                let ov = text(o[key]), nv = text(n[key])
                w.check(true, "")
                guard ov != nv else { continue }
                if let why = allowed(tag, "view.\(key).\(kind)", old: ov, new: nv) {
                    w.note("[\(label)] \(kind) \(id.prefix(8)) \(key): \(ov) → \(nv) — \(why)"); continue
                }
                w.fail("[\(label)] \(kind) \(id.prefix(8)) \(key): was \(ov), now \(nv)", #line)
            }
        }
        for key in old.keys.sorted() where key != "blocks" && key != "now" {
            var ov = old[key] as Any, nv = new[key] as Any
            // 1.0.3 recorded only the next start's time
            if key == "nextStart", ov is Double || ov is NSNumber, let d = nv as? [String: Any] { nv = d["at"] as Any }
            if key == "blockingNow", let a = ov as? [Double], let b = nv as? [Double] { ov = a.sorted(); nv = b.sorted() }
            let os = text(ov), ns = text(nv)
            w.check(true, "")
            guard os != ns else { continue }
            if let why = allowed(tag, "view.\(key)", old: os, new: ns) { w.note("[\(label)] \(key): \(os) → \(ns) — \(why)"); continue }
            w.fail("[\(label)] \(key): was \(os), now \(ns)", #line)
        }
    }

    /// A shown value as text, the same whichever program printed it (the writer is another module).
    static func text(_ v: Any?) -> String {
        guard let v, !(v is NSNull) else { return "none" }
        if let s = v as? String { return s.replacingOccurrences(of: "ArcWriter.", with: "").replacingOccurrences(of: "ArcHarness.", with: "") }
        if let n = v as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
        if let d = v as? Double, d > 1_000_000_000 { return Fmt2.time(Date(timeIntervalSince1970: d)) }
        if let a = v as? [Any] { return "[" + a.map { text($0) }.joined(separator: ", ") + "]" }
        if let o = v as? [String: Any] { return "{" + o.keys.sorted().map { "\($0): \(text(o[$0]))" }.joined(separator: ", ") + "}" }
        return "\(v)"
    }

    /// What the new version asked iOS when it opened: no block's monitor registered again (its count would start over
    /// mid-day) or stopped, unless the old registration can't serve (a limit from 1.1.0 or earlier, registered again to
    /// count its whole day: its count only goes up).
    static func updateCalls(_ w: World, calls: [String], defaults: [String: Any], tag: String) {
        let rules = StateStore.load().rules
        for call in calls {
            guard let r = call.range(of: #"(start|stop) [^ ]+"#, options: .regularExpression) else { continue }
            let words = call[r].split(separator: " ")
            let verb = String(words[0])
            for name in words[1].split(separator: ",") where name.hasPrefix("rule.") || name.hasPrefix("brk.") || name.hasPrefix("plc.") {
                let prefix = name.drop { $0 != "." }.dropFirst()
                guard let rule = rules.first(where: { $0.id.uuidString.hasPrefix(prefix) }) else { continue }
                let oldReg = describe(defaults["registration.\(rule.id.uuidString)"])
                let what = "update.\(verb).\(name.prefix { $0 != "." }).\(rule.plan.kind.rawValue)"
                w.check(true, "")
                if let why = allowed(tag, what, old: oldReg, new: "") { w.note("\(verb) \(name) at the update — \(why)"); continue }
                w.fail("the update made iOS \(verb) \(rule.plan.kind.rawValue) \(rule.plan.name)'s monitor \(name) (a count could start over)", #line)
            }
        }
    }

    /// Every store shields what it shielded before (the same block in the same slot: the usage line's "slot.N" follows it).
    static func compareStores(_ w: World, old: [String: Any], tag: String) {
        let now = FakeShields.snapshot()
        for name in Set(old.keys).union(now.keys).sorted() {
            let o = text(old[name]), n = text(now[name])
            w.check(true, "")
            guard o != n else { continue }
            if let why = allowed(tag, "store.\(name)", old: o, new: n) { w.note("store \(name): \(o) → \(n) — \(why)"); continue }
            w.fail("store \(name) after the update: was \(o), now \(n)", #line)
        }
    }

    // MARK: 3. keeping

    static func decoded(_ json: [String: Any]) -> ArcState? {
        (try? JSONSerialization.data(withJSONObject: json)).flatMap { try? JSONDecoder().decode(ArcState.self, from: $0) }
    }

    static func savedState() -> [String: Any] {
        AppGroup.defaults.data(forKey: "state.v1").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }

    static func compareSaved(_ w: World, old: [String: Any], new: [String: Any], when: String, tag: String) {
        for p in JSONDiff.lost(old, new) {
            if let why = allowed(tag, "saved.\(p.prefix { $0 != ":" })", old: p, new: "") { w.note("saved \(when): \(p) — \(why)"); continue }
            w.fail("saved \(when): \(p)", #line)
        }
    }

    /// The other records: kept unless the new version has a reason to rewrite them (a monitor registered again, an old
    /// record it only clears). "what" for an allowance: "key.<family>.<kind of block>".
    static func compareKeys(_ w: World, old: [String: Any], tag: String) {
        let now = GroupSnapshot.dump()
        let kinds = Dictionary(StateStore.load().rules.map { ($0.id.uuidString, $0.plan.kind.rawValue) }) { a, _ in a }
        for (key, box) in old where key != "state.v1" {
            let family = String(key.prefix { $0 != "." })
            let id = String(key.drop { $0 != "." }.dropFirst())
            var detail = "key.\(family).\(kinds[id] ?? "-")"
            // a registration time may change only with a re-registration the old record can't serve: a limit from 1.1.0
            // or earlier, registered again to count its whole day
            if family == "regat", let oldReg = json(old["registration.\(id)"]) as? [String: Any], oldReg["pastActivity"] == nil,
               Monitoring.registration(UUID(uuidString: id) ?? UUID())?.pastActivity == true {
                detail += ".wholeday"
            }
            let oldText = describe(box)
            w.check(true, "")
            guard let nb = now[key] else {
                if let why = allowed(tag, detail, old: oldText, new: "") { w.note("\(key) gone — \(why)"); continue }
                w.fail("\(key) is gone after the update (was \(oldText))", #line)
                continue
            }
            guard !same(box, nb) else { continue }
            if let a = json(box), let b = json(nb), JSONDiff.lost(a, b).isEmpty { continue }
            if let why = allowed(tag, detail, old: oldText, new: describe(nb)) { w.note("\(key) changed — \(why)"); continue }
            w.fail("\(key) changed after the update: \(oldText) → \(describe(nb))", #line)
        }
    }

    // MARK: 4. enforcing

    /// Compares what iOS enforced minute by minute: an item shielded by the old version and not the new one is freed
    /// early ("looser": extra free time), one shielded only by the new one is held extra ("stricter").
    static func compareEffects(_ w: World, old: [[String: Any]], new: [[String: Any]], tag: String) {
        func steps(_ events: [[String: Any]]) -> [(t: Double, items: Set<String>)] {
            events.map { e in
                let x = e["effect"] as? [String: Any] ?? [:]
                var items = Set(["apps", "cats", "webs"].flatMap { x[$0] as? [String] ?? [] })
                items.formUnion((x["webCats"] as? [String] ?? []).map { "web\($0)" })
                items.formUnion((x["domains"] as? [String] ?? []).map { "site:\($0)" })
                if x["denyRemoval"] as? Bool == true { items.insert("no-deleting-apps") }
                if x["autoTime"] as? Bool == true { items.insert("automatic-clock") }
                return (e["t"] as? Double ?? 0, items)
            }
        }
        let o = steps(old), n = steps(new)
        func at(_ s: [(t: Double, items: Set<String>)], _ t: Double) -> Set<String> { s.last { $0.t <= t }?.items ?? [] }
        let times = Set(o.map(\.t) + n.map(\.t)).sorted()
        // runs of time with the same difference
        var runs: [(from: Double, to: Double, looser: Set<String>, stricter: Set<String>)] = []
        for (i, t) in times.enumerated() {
            let a = at(o, t), b = at(n, t)
            w.check(true, "")
            let looser = a.subtracting(b), stricter = b.subtracting(a)
            let to = i + 1 < times.count ? times[i + 1] : t
            if looser.isEmpty && stricter.isEmpty { continue }
            if let last = runs.last, last.to == t, last.looser == looser, last.stricter == stricter { runs[runs.count - 1].to = to }
            else { runs.append((t, to, looser, stricter)) }
        }
        for r in runs {
            let span = "\(Fmt2.time(Date(timeIntervalSince1970: r.from)))–\(Fmt2.time(Date(timeIntervalSince1970: r.to)).suffix(5))"
            var unexplained: [String] = []
            for item in r.looser.sorted() {
                if let why = allowed(tag, "effects.looser.\(item)", old: span, new: "") { w.note("\(span) \(item) free in the new version, held in the old — \(why)") }
                else { unexplained.append("\(item) freed (held by the old version)") }
            }
            for item in r.stricter.sorted() {
                if let why = allowed(tag, "effects.stricter.\(item)", old: span, new: "") { w.note("\(span) \(item) held in the new version, free in the old — \(why)") }
                else { unexplained.append("\(item) held (free in the old version)") }
            }
            if !unexplained.isEmpty { w.fail("enforced differently \(span): \(unexplained.joined(separator: ", "))", #line) }
        }
    }

    // MARK: helpers

    static func allowed(_ tag: String, _ what: String, old: String, new: String) -> String? {
        let parts = tag.split(separator: "/").map(String.init)
        let version = parts.first ?? "", world = parts.dropFirst().first ?? ""
        func matches(_ pattern: String) -> Bool {
            guard pattern.contains("*") else { return what.hasPrefix(pattern) }
            let rx = "^" + NSRegularExpression.escapedPattern(for: pattern).replacingOccurrences(of: "\\*", with: "[^.]+")
            return what.range(of: rx, options: .regularExpression) != nil
        }
        for a in expected where matches(a.what) && (a.versions.isEmpty || a.versions.contains(version))
            && (a.worlds.isEmpty || a.worlds.contains(world)) && a.when(old, new) {
            return a.why
        }
        return nil
    }

    static func data(_ box: Any?) -> Data? {
        ((box as? [String: Any])?["data"] as? String).flatMap { Data(base64Encoded: $0) }
    }
    static func json(_ box: Any?) -> Any? { data(box).flatMap { try? JSONSerialization.jsonObject(with: $0) } }
    static func describe(_ box: Any?) -> String {
        if let j = json(box) { return String(UpgradeJSON.canonical(j).dropFirst(5).dropLast()) }
        if let d = (box as? [String: Any])?["date"] as? Double { return Fmt2.time(Date(timeIntervalSince1970: d)) }
        if let v = (box as? [String: Any])?["plain"] { return "\(v)" }
        return "\(box ?? "nil")"
    }
    static func same(_ a: Any, _ b: Any) -> Bool { UpgradeJSON.canonical(a) == UpgradeJSON.canonical(b) }
}

/// What a JSON value lost on the way to another: every key or element of `old` missing or different in `new`. Lists are
/// compared as sets (Swift writes a Set in any order), except the ones whose order means something.
enum JSONDiff {
    static let ordered: Set<String> = ["rules", "domains", "places"]

    static func lost(_ old: Any, _ new: Any, path: String = "") -> [String] {
        switch (old, new) {
        case (let o as [String: Any], let n as [String: Any]):
            return o.keys.sorted().flatMap { k -> [String] in
                guard let nv = n[k] else { return ["\(path)\(k): missing (was \(short(o[k]!)))"] }
                return lost(o[k]!, nv, path: "\(path)\(k).")
            }
        case (let o as [Any], let n as [Any]):
            let key = String(path.dropLast().split(separator: ".").last ?? "")
            if ordered.contains(key) {
                var out = o.count == n.count ? [] : ["\(path.dropLast()): \(o.count) items, now \(n.count)"]
                for (i, (a, b)) in zip(o, n).enumerated() { out += lost(a, b, path: "\(path)\(i).") }
                return out
            }
            var pool = n.map(UpgradeJSON.canonical)
            var out: [String] = []
            for item in o {
                let c = UpgradeJSON.canonical(item)
                if let i = pool.firstIndex(of: c) { pool.remove(at: i) } else { out.append("\(path.dropLast()): lost \(short(item))") }
            }
            return out
        default:
            return UpgradeJSON.canonical(old) == UpgradeJSON.canonical(new) ? [] : ["\(path.dropLast()): \(short(old)) → \(short(new))"]
        }
    }

    static func short(_ v: Any) -> String { String(UpgradeJSON.canonical(v).dropFirst(5).dropLast().prefix(80)) }
}

// MARK: - Edits after the update (found by the Opus refute check, 2026-12-03)

extension Scenarios {
    /// Changes made after the update to blocks an older version saved: they must hand out no time and lose nothing.
    static var upgradeEdits: [Scenario] {
        guard let dir = ProcessInfo.processInfo.environment["HARNESS_UPGRADE"] else { return [] }
        var out: [Scenario] = []
        for v in ["1.0.3", "1.1.0", "1.1.1", "1.1.2"] {
            out.append(Scenario(name: "upgrade \(v) then edit: a time-out mid-stretch given one more app hands out no time") {
                UpgradeEdits.timeoutStricter("\(dir)/\(v)/mixed.json", version: v, addApp: true)
            })
            out.append(Scenario(name: "upgrade \(v) then edit: a time-out mid-stretch given less use time hands out no time") {
                UpgradeEdits.timeoutStricter("\(dir)/\(v)/mixed.json", version: v, addApp: false)
            })
            out.append(Scenario(name: "upgrade \(v) then lock in and edit: a stricter change waiting from before isn't lost") {
                UpgradeEdits.lockInKeepsWaiting("\(dir)/\(v)/pending.json", version: v)
            })
        }
        for v in ["1.0.3", "1.1.0", "1.1.1"] {
            out.append(Scenario(name: "upgrade \(v) then lock in and save unchanged: the waiting change still waits, no break") {
                UpgradeEdits.lockInSaveUnchanged("\(dir)/\(v)/pending.json", version: v, rename: false)
            })
            out.append(Scenario(name: "upgrade \(v) then lock in and rename: the waiting change still waits, no break") {
                UpgradeEdits.lockInSaveUnchanged("\(dir)/\(v)/pending.json", version: v, rename: true)
            })
            out.append(Scenario(name: "upgrade \(v) then End break and add an app: a new stretch, not a new break") {
                UpgradeEdits.editAfterEndBreak("\(dir)/\(v)/mixed.json", version: v)
            })
            out.append(Scenario(name: "upgrade \(v) then edit just after a break ends: a new stretch, not a new break") {
                UpgradeEdits.editAsBreakEnds("\(dir)/\(v)/mixed.json", version: v)
            })
        }
        out.append(Scenario(name: "upgrade 1.1.0: the usage line counts an off-hour limit's carried minutes") {
            UpgradeEdits.carriedOnUsageLine("\(dir)/1.1.0/off-hour-reset.json")
        })
        return out
    }
}

@MainActor
enum UpgradeEdits {
    /// The new version just opened on a fixture's iPhone; nil (and a failure) if the fixture can't be read.
    static func opened(_ file: String, _ name: String) -> (World, [String: Any]) {
        guard let fx = UpgradeJSON.read(file) else {
            let w = World(name, fixture: [:])
            w.fail("fixture \(file) unreadable", #line)
            return (w, [:])
        }
        let w = World(name, fixture: fx)
        w.startApp()
        w.openApp()
        return (w, fx)
    }

    static func block(_ fx: [String: Any], _ key: String) -> UUID? {
        ((fx["blocks"] as? [String: String])?[key]).flatMap(UUID.init(uuidString:))
    }

    /// Minutes the person can use `thing` before something shields it (at most `limit`).
    static func minutesUntilBlocked(_ w: World, _ thing: Thing, limit: Int = 40) -> Int {
        var used = 0, waited = 0
        while !w.blocked(thing) && waited < limit {
            used += w.pass(1, using: thing).used
            waited += 1
        }
        return used
    }

    /// "time-out mid-stretch": 20 minutes of use, 12 used by the update, so 8 left. Made stricter after the update (an
    /// app added, or the use time 20 → 15), the break must come no later than those 8 (3) minutes. A time-out registered
    /// by 1.1.1 or earlier has no tenths for its marks: what it used since its count began isn't known, so mid-day the
    /// break starts at once (Josh, 2026-12-03: "Break starts now", over making the edit wait until the reset).
    static func timeoutStricter(_ file: String, version: String, addApp: Bool) -> World {
        let (w, fx) = opened(file, "upgrade-edit-timeout-\(version)")
        guard let id = block(fx, "time-out mid-stretch"), let rule = w.rule(id) else { w.fail("no time-out in \(file)", #line); return w }
        var plan = rule.plan
        var selection = rule.selection
        if addApp { selection = selection.adding(FakeApps.selection(apps: [12])) } else { plan.limitMinutes = 15 }
        let o = w.model.save(plan: plan, selection: selection, id: id)
        w.settle()
        w.check(o == .saved, "the stricter change applies now: \(o)")
        let left = addApp ? 8 : 3
        let used = minutesUntilBlocked(w, .app(7))
        w.check(used <= left, "at most \(left) more minutes before the break (no time handed out), got \(used)")
        return w
    }

    /// "time-out made stricter": 1.1.1 and earlier queued 20 → 15 minutes of use for midnight. During a lock-in the editor
    /// shows the running version; a stricter edit there (a longer break) must not drop the 15 minutes waiting.
    static func lockInKeepsWaiting(_ file: String, version: String) -> World {
        let (w, fx) = opened(file, "upgrade-lockin-edit-\(version)")
        guard let id = block(fx, "time-out made stricter"), let rule = w.rule(id) else { w.fail("no time-out in \(file)", #line); return w }
        let lock = w.model.startLockIn(days: 1)
        w.settle()
        w.check(lock == .saved, "locked in: \(lock)")
        var plan = rule.plan          // what the editor shows during a lock-in: the running version
        plan.breakMinutes = 15
        let o = w.model.save(plan: plan, selection: rule.selection, id: id)
        w.settle()
        w.check(o == .saved || o == .scheduled(rule.pending?.effectiveAt ?? .distantPast), "the longer break is accepted: \(o)")
        guard let after = w.rule(id) else { w.fail("the time-out is gone", #line); return w }
        let use = min(after.plan.limitMinutes, after.pending?.plan?.limitMinutes ?? Int.max)
        let rest = max(after.plan.breakMinutes, after.pending?.plan?.breakMinutes ?? 0)
        w.check(use == 15, "15 minutes of use, now or waiting (was \(rule.plan.limitMinutes), waiting \(rule.pending?.plan?.limitMinutes ?? 0)): got \(after.plan.limitMinutes), waiting \(after.pending?.plan?.limitMinutes.description ?? "none")")
        w.check(rest == 15, "the 15-minute break: got \(after.plan.breakMinutes), waiting \(after.pending?.plan?.breakMinutes.description ?? "none")")
        if let p = after.pending?.plan {
            w.check(p.breakMinutes == 15 && p.limitMinutes == 15, "a change still waiting has both: \(p.limitMinutes)/\(p.breakMinutes)")
        }
        // a longer break doesn't restart the count: no break starts because of this edit
        w.check((Breaks.until(id) ?? .distantPast) <= VClock.now(), "no break starts (until \(Breaks.until(id).map(Fmt2.time) ?? "-"))")
        return w
    }

    /// The same waiting change; during the lock-in the editor's Save with nothing changed (or only a new name) changes
    /// nothing else: the waiting change keeps waiting, nothing applies early, no break starts.
    static func lockInSaveUnchanged(_ file: String, version: String, rename: Bool) -> World {
        let (w, fx) = opened(file, "upgrade-lockin-same-\(version)")
        guard let id = block(fx, "time-out made stricter"), let rule = w.rule(id), let waiting = rule.pending else {
            w.fail("no waiting time-out change in \(file)", #line); return w
        }
        let lock = w.model.startLockIn(days: 1)
        w.settle()
        w.check(lock == .saved, "locked in: \(lock)")
        guard let held = w.rule(id) else { w.fail("the time-out is gone", #line); return w }
        var plan = held.plan
        if rename { plan.name = "Chat later" }
        let o = w.model.save(plan: plan, selection: held.selection, id: id)
        w.settle()
        w.check(o == .saved, "saved: \(o)")
        guard let after = w.rule(id) else { w.fail("the time-out is gone", #line); return w }
        w.check(after.plan.limitMinutes == rule.plan.limitMinutes && after.plan.breakMinutes == rule.plan.breakMinutes,
                "the running version is unchanged: \(after.plan.limitMinutes)/\(after.plan.breakMinutes)")
        w.check(after.pending?.plan?.limitMinutes == waiting.plan?.limitMinutes && after.pending?.plan?.breakMinutes == waiting.plan?.breakMinutes,
                "the change still waits: \(after.pending?.plan.map { "\($0.limitMinutes)/\($0.breakMinutes)" } ?? "none")")
        w.check((Breaks.until(id) ?? .distantPast) <= VClock.now(), "no break starts (until \(Breaks.until(id).map(Fmt2.time) ?? "-"))")
        return w
    }

    /// "time-out after End break" (10 min of use, 30 min breaks, no Strict lock), still registered the old way: used up
    /// after the update, its break ended by hand, then an app added at once (before the monitor queue gets to the
    /// break's end): the new stretch has had no use, so no new break starts and nearly all of it is left.
    static func editAfterEndBreak(_ file: String, version: String) -> World {
        let (w, fx) = opened(file, "upgrade-endbreak-edit-\(version)")
        guard let id = block(fx, "time-out after End break") else { w.fail("no time-out in \(file)", #line); return w }
        w.pass(11, using: .app(9))
        w.check((Breaks.until(id) ?? .distantPast) > VClock.now(), "on its break after 10 minutes of use")
        let stop = w.model.stop(id)
        w.check(stop == .saved, "End break: \(stop)")
        guard let rule = w.rule(id) else { w.fail("the time-out is gone", #line); return w }
        let o = w.model.save(plan: rule.plan, selection: rule.selection.adding(FakeApps.selection(apps: [12])), id: id)
        w.settle()
        w.check(o == .saved, "the app is added: \(o)")
        w.check((Breaks.until(id) ?? .distantPast) <= VClock.now(), "no new break (until \(Breaks.until(id).map(Fmt2.time) ?? "-"))")
        let used = minutesUntilBlocked(w, .app(9), limit: 20)
        w.check(used >= 9, "a new stretch: at least 9 of 10 minutes before the next break, got \(used)")
        return w
    }

    /// "time-out on a break" (15 min of use, a 5-minute break until 14:12), still registered the old way: an app added
    /// at 14:12:30, before the break's end has been processed (no callback yet): a new stretch began at 14:12.
    static func editAsBreakEnds(_ file: String, version: String) -> World {
        let (w, fx) = opened(file, "upgrade-breakend-edit-\(version)")
        guard let id = block(fx, "time-out on a break"), let end = Breaks.until(id) else { w.fail("no break in \(file)", #line); return w }
        VClock.set(end.addingTimeInterval(30))          // past the break's end, nothing delivered yet
        guard let rule = w.rule(id) else { w.fail("the time-out is gone", #line); return w }
        let o = w.model.save(plan: rule.plan, selection: rule.selection.adding(FakeApps.selection(apps: [12])), id: id)
        w.settle()
        w.check(o == .saved, "the app is added: \(o)")
        w.check((Breaks.until(id) ?? .distantPast) <= VClock.now(), "no new break (until \(Breaks.until(id).map(Fmt2.time) ?? "-"))")
        let used = minutesUntilBlocked(w, .app(8), limit: 20)
        w.check(used >= 13, "a new stretch: at least 13 of 15 minutes before the next break, got \(used)")
        return w
    }

    /// 1.1.0's off-hour limit "Video" (40 min, reset 04:30) carried 18 minutes into its registration when it was made
    /// stricter. The update keeps that registration for the rest of its day, so the usage line must count the 18 too.
    static func carriedOnUsageLine(_ file: String) -> World {
        let (w, fx) = opened(file, "upgrade-usage-line")
        guard let id = block(fx, "limit resets 04:30"), let rule = w.rule(id) else { w.fail("no limit in \(file)", #line); return w }
        let carried = Monitoring.usageCredit(for: rule, now: VClock.now())
        w.check(carried == 18, "the usage line adds the 18 minutes carried by 1.1.0, got \(carried)")
        // made stricter below what was used: 1.1.0's limit event sits at 1 minute, the whole limit is carried
        if var reg = Monitoring.registration(id) {
            reg.thresholds = [Names.limitEvent.rawValue: 1]
            w.check(reg.carriedMinutes == reg.limit, "a limit carried in full reads as used up, got \(reg.carriedMinutes ?? -1) of \(reg.limit)")
        } else { w.fail("no registration", #line) }
        return w
    }
}
