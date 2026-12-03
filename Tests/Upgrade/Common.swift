// Shared by the upgrade fixtures' writer (an older version's own code, built by tools/make_upgrade_fixtures.py) and
// the scenarios that read them (Tests/Harness/Upgrades.swift): the steps both versions follow after the update, and
// how what iOS enforces is recorded along the way. Compiled against either version, so it uses only what every
// version has (the fake iOS in Tests/Fakes, `StateStore`, `RuleStatus`'s printed form).
import Foundation

enum UpgradeJSON {
    static func write(_ obj: Any, to path: String) {
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) else {
            fatalError("upgrade fixture: not JSON")
        }
        FileManager.default.createFile(atPath: path, contents: d)
    }
    static func read(_ path: String) -> [String: Any]? {
        FileManager.default.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
    /// The same JSON written the same way (sorted keys), to compare two values.
    static func canonical(_ obj: Any) -> String {
        guard JSONSerialization.isValidJSONObject(["v": obj]),
              let d = try? JSONSerialization.data(withJSONObject: ["v": obj], options: [.sortedKeys]) else { return "\(obj)" }
        return String(decoding: d, as: UTF8.self)
    }
}

/// One thing the person does after the update. Both versions follow the same steps, from the same moment.
enum Step {
    /// Tries to use an app or website ("app4", "web1") for this many minutes (only minutes it isn't shielded count).
    case use(String, Int)
    /// This many minutes go by with nothing used.
    case pass(Int)
    /// iOS reports arriving at (true) or leaving (false) place `spot` of a place block.
    case cross(UUID, spot: Int, inside: Bool)
    /// Arc Lock is opened and what it shows is recorded (a checkpoint); it's closed again after.
    case look(String)

    var json: [String: Any] {
        switch self {
        case .use(let t, let m): ["do": "use", "thing": t, "minutes": m]
        case .pass(let m): ["do": "pass", "minutes": m]
        case .cross(let id, let spot, let inside): ["do": "cross", "block": id.uuidString, "spot": spot, "inside": inside]
        case .look(let label): ["do": "look", "label": label]
        }
    }

    init?(json j: [String: Any]) {
        switch j["do"] as? String {
        case "use": self = .use(j["thing"] as? String ?? "", j["minutes"] as? Int ?? 0)
        case "pass": self = .pass(j["minutes"] as? Int ?? 0)
        case "cross":
            guard let id = (j["block"] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
            self = .cross(id, spot: j["spot"] as? Int ?? 0, inside: j["inside"] as? Bool ?? false)
        case "look": self = .look(j["label"] as? String ?? "")
        default: return nil
        }
    }

    static func thing(_ s: String) -> Thing? {
        guard let n = Int(s.drop { !$0.isNumber }) else { return nil }
        return s.hasPrefix("web") ? .web(n) : .app(n)
    }
}

/// What happens after the update: every change in what iOS enforces (shields, filtered addresses, app deletion, the
/// clock), and what Arc Lock shows at each checkpoint.
@MainActor
final class Recorder {
    private(set) var effects: [[String: Any]] = []
    private(set) var looks: [[String: Any]] = []
    private var last: String?

    func note() {
        let e = FakeShields.effect()
        let key = UpgradeJSON.canonical(e)
        guard key != last else { return }
        last = key
        effects.append(["t": VClock.now().timeIntervalSince1970, "effect": e])
    }

    func look(_ label: String, _ view: [String: Any]) {
        looks.append(["label": label, "t": VClock.now().timeIntervalSince1970, "view": view])
    }

    var json: [String: Any] { ["effects": effects, "looks": looks] }
}

/// Runs the steps: `settle` lets callbacks and queued work finish, `open` opens Arc Lock and returns what it shows,
/// `cross` delivers a place crossing to the app.
@MainActor
enum StepRunner {
    static func run(_ steps: [Step], recorder: Recorder, settle: () -> Void, open: () -> [String: Any],
                    cross: (UUID, Int, Bool) -> Void) {
        recorder.note()
        for step in steps {
            switch step {
            case .use(let t, let m): advance(m, using: Step.thing(t), recorder: recorder, settle: settle)
            case .pass(let m): advance(m, using: nil, recorder: recorder, settle: settle)
            case .cross(let id, let spot, let inside):
                cross(id, spot, inside)
                settle()
                recorder.note()
            case .look(let label):
                recorder.look(label, open())
                recorder.note()
            }
        }
    }

    private static func advance(_ minutes: Int, using thing: Thing?, recorder: Recorder, settle: () -> Void) {
        _ = SimOS.shared.advance(to: VClock.now().addingTimeInterval(TimeInterval(minutes * 60)), using: thing) { delivered in
            if delivered { settle() }
            recorder.note()
        }
        settle()
        recorder.note()
    }
}
