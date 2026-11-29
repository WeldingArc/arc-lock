// Stand-ins the scenario harness needs besides Screen Time: it runs as a plain process in the simulator, without
// the app object or notification service a real app has.
import Foundation
import UIKit
import UserNotifications

/// Notifications Arc Lock posts (heads-ups, breaks), kept for the scenarios to read.
final class UNUserNotificationCenter: @unchecked Sendable {
    static let shared = UNUserNotificationCenter()
    static func current() -> UNUserNotificationCenter { shared }
    private let lock = NSLock()
    private(set) var posted: [(id: String, title: String, body: String, at: Date)] = []
    func add(_ request: UNNotificationRequest, withCompletionHandler completion: ((Error?) -> Void)? = nil) {
        lock.lock()
        posted.append((request.identifier, request.content.title, request.content.body, VClock.now()))
        lock.unlock()
        completion?(nil)
    }
    func reset() { lock.lock(); posted = []; lock.unlock() }
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool { true }
    struct Settings { var authorizationStatus: UNAuthorizationStatus = .authorized }
    func notificationSettings() async -> Settings { Settings() }
    func removeDeliveredNotifications(withIdentifiers ids: [String]) {}
    func removePendingNotificationRequests(withIdentifiers ids: [String]) {}
}

/// The app object, for code that asks for background time or the lock state.
final class UIApplication: @unchecked Sendable {
    static let shared = UIApplication()
    static let protectedDataDidBecomeAvailableNotification = Notification.Name("harness.protectedDataDidBecomeAvailable")
    static let backgroundRefreshStatusDidChangeNotification = Notification.Name("harness.backgroundRefreshStatusDidChange")
    var isProtectedDataAvailable = true
    var backgroundRefreshStatus: UIBackgroundRefreshStatus = .available
    private var next = 1
    func beginBackgroundTask(withName name: String?, expirationHandler: (() -> Void)?) -> UIBackgroundTaskIdentifier {
        next += 1
        return UIBackgroundTaskIdentifier(rawValue: next)
    }
    func endBackgroundTask(_ id: UIBackgroundTaskIdentifier) {}
}

/// Declared by a screen the scenario build doesn't compile.
enum AppTab: Hashable { case home, blocks, settings }
