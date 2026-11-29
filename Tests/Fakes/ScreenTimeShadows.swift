// Stand-ins for iOS's Screen Time services, for tests only: the scenario harness (tools/run_scenarios.py) and Arc Lock
// QA in the iOS Simulator (FAKE_SCREEN_TIME, project-qa.yml). Declared in the module under test, they shadow the
// framework types of the same names, so the real engine, monitor extension and app model talk to SimOS instead of iOS.
// No App Store build compiles this file.
#if HARNESS || FAKE_SCREEN_TIME
import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

final class DeviceActivityCenter {
    enum MonitoringError: Error, Equatable {
        case excessiveActivities, intervalTooLong, intervalTooShort, invalidDateComponents, unauthorized
    }
    init() { SimOS.shared.startLive() }
    var activities: [DeviceActivityName] { SimOS.shared.activityNames }
    func startMonitoring(_ activity: DeviceActivityName, during schedule: DeviceActivitySchedule,
                         events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]) throws {
        try SimOS.shared.start(activity, schedule, events)
    }
    func stopMonitoring(_ activities: [DeviceActivityName] = []) { SimOS.shared.stop(activities) }
    func schedule(for activity: DeviceActivityName) -> DeviceActivitySchedule? { SimOS.shared.schedule(for: activity) }
    func events(for activity: DeviceActivityName) -> [DeviceActivityEvent.Name: DeviceActivityEvent] { SimOS.shared.events(for: activity) }
}

final class ManagedSettingsStore {
    struct Name: Hashable, RawRepresentable {
        var rawValue: String
        init(rawValue: String) { self.rawValue = rawValue }
        init(_ rawValue: String) { self.rawValue = rawValue }
    }
    struct Shield {
        var applications: Set<ApplicationToken>?
        var applicationCategories: ShieldSettings.ActivityCategoryPolicy<Application>?
        var webDomains: Set<WebDomainToken>?
        var webDomainCategories: ShieldSettings.ActivityCategoryPolicy<WebDomain>?
    }
    struct WebContent { var blockedByFilter: WebContentSettings.FilterPolicy? }
    struct AppSettings { var denyAppRemoval: Bool? }
    struct DateTime { var requireAutomaticDateAndTime: Bool? }
    struct Settings {
        var shield = Shield()
        var webContent = WebContent()
        var application = AppSettings()
        var dateAndTime = DateTime()
    }
    struct TokenExpiryMessage { static let name = Notification.Name("harness.tokenExpiry") }

    let name: Name
    init(named name: Name = Name("default")) { self.name = name }
    var shield: Shield {
        get { FakeShields.get(name).shield }
        set { FakeShields.edit(name) { $0.shield = newValue } }
    }
    var webContent: WebContent {
        get { FakeShields.get(name).webContent }
        set { FakeShields.edit(name) { $0.webContent = newValue } }
    }
    var application: AppSettings {
        get { FakeShields.get(name).application }
        set { FakeShields.edit(name) { $0.application = newValue } }
    }
    var dateAndTime: DateTime {
        get { FakeShields.get(name).dateAndTime }
        set { FakeShields.edit(name) { $0.dateAndTime = newValue } }
    }
    func clearAllSettings() { FakeShields.clear(name) }
    static func refresh<T>(_ tokens: inout [T]) throws {}
}

final class AuthorizationCenter: ObservableObject, @unchecked Sendable {
    static let shared = AuthorizationCenter()
    @Published var authorizationStatus: AuthorizationStatus = .approved
    private init() {
        #if !HARNESS
        QALive.start()          // Arc Lock QA in the simulator: the fake iOS's clock, the hang meter, the status line
        #endif
    }
    /// The next request is answered "Don't Allow".
    var denyNext = false
    func requestAuthorization(for member: FamilyControlsMember) async throws {
        if denyNext {
            denyNext = false
            throw NSError(domain: "FamilyControls.FamilyControlsError", code: 5)
        }
        await MainActor.run { self.authorizationStatus = .approved }
        SimOS.shared.authorized = true
    }
}
#endif
