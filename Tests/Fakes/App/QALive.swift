// Arc Lock QA in the iOS Simulator (FAKE_SCREEN_TIME, project-qa.yml): starts the fake iOS's clock, measures how long
// the main thread stops answering (Apple's tools count 250 ms and more as a hang) and shows a one-line status the UI
// tests read ("qa.status"). Never in an App Store build.
#if FAKE_SCREEN_TIME && !HARNESS
import UIKit

enum QALive {
    private static let lock = NSLock()
    private static var started = false
    /// Main-thread stalls of 250 ms or more since launch, and the longest one.
    private static var hangs = 0
    private static var worstMs = 0
    /// The longest each named step of saving took (AppModel.commit's parts), so a hang at Save can be pinned on one.
    private static var stepMs: [String: Int] = [:]

    static func timed<T>(_ name: String, _ work: () throws -> T) rethrows -> T {
        let start = DispatchTime.now().uptimeNanoseconds
        defer {
            let ms = Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            lock.lock()
            stepMs[name] = max(stepMs[name] ?? 0, ms)
            lock.unlock()
        }
        return try work()
    }

    static func start() {
        lock.lock()
        let first = !started
        started = true
        lock.unlock()
        guard first else { return }
        SimOS.shared.startLive()
        watchMainThread()
        NotificationCenter.default.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { note in
            if let scene = note.object as? UIWindowScene { StatusWindow.show(in: scene) }
        }
    }

    /// Asks the main thread to answer every 50 ms and records how late each answer comes.
    private static func watchMainThread() {
        let queue = DispatchQueue(label: "qa.hangs")
        func ping() {
            let sent = DispatchTime.now().uptimeNanoseconds
            DispatchQueue.main.async {
                let ms = Int((DispatchTime.now().uptimeNanoseconds - sent) / 1_000_000)
                lock.lock()
                if ms > worstMs { worstMs = ms }
                if ms >= 250 { hangs += 1 }
                lock.unlock()
                queue.asyncAfter(deadline: .now() + 0.05) { ping() }
            }
        }
        // launch work settles first (it isn't a user's tap waiting)
        queue.asyncAfter(deadline: .now() + 3) { ping() }
    }

    static var status: String {
        lock.lock()
        let h = hangs, w = worstMs
        let steps = stepMs.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",")
        lock.unlock()
        return "hangs=\(h) worstMs=\(w) stalls=\(SimOS.shared.stallCount) monitors=\(SimOS.shared.activityNames.count) "
            + "shielding=\(FakeShields.shielding.joined(separator: ",")) calls=\(SimOS.shared.calls.filter { $0.contains(" start ") || $0.contains(" stop ") }.count)"
            + " steps=\(steps)"
    }
}

/// A 2-point window in a corner holding the status line: invisible to people, readable by the UI tests.
private enum StatusWindow {
    static var window: UIWindow?

    static func show(in scene: UIWindowScene) {
        guard window == nil else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .statusBar + 1
        w.frame = CGRect(x: 0, y: scene.screen.bounds.height - 2, width: 2, height: 2)
        w.isUserInteractionEnabled = false
        let vc = UIViewController()
        let label = UILabel(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        label.accessibilityIdentifier = "qa.status"
        label.isAccessibilityElement = true
        label.alpha = 0.02
        vc.view.addSubview(label)
        w.rootViewController = vc
        w.isHidden = false
        window = w
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            let s = QALive.status
            label.text = s
            label.accessibilityLabel = s
        }
    }
}
#endif
