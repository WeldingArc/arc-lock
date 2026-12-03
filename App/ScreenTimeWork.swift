// iOS's Screen Time calls from the app — registering monitors, setting shields — run here, never on the main thread.
// iOS can take half a minute to answer: on Josh's iPhone (2026-11-29/30) registering a new time-out took 21, 22 and
// 31 seconds, the 22-second one ending in "connection interrupted". A screen that waited for it froze with its sheet
// open after Save, and taps made meanwhile ran afterwards (Save again: a second, identical time-out).
//
// Two queues, each running one job at a time in the order asked: shields (ManagedSettings, quick) never wait behind a
// slow monitor registration (DeviceActivity), so a block saved or started shields as soon as it would have before.
// Jobs act on the freshest saved state and records (Engine.reconcile, Monitoring.sync read them themselves), as the
// monitor extension's callbacks do, so a job that runs a little late still does the right thing.
import Foundation
import UIKit

enum ScreenTimeWork {
    private static let shieldQueue = DispatchQueue(label: "io.github.weldingarc.arclock.shields", qos: .userInitiated)
    private static let monitorQueue = DispatchQueue(label: "io.github.weldingarc.arclock.monitors", qos: .userInitiated)

    /// Shield work (Engine.reconcile, Shielding.*). It may finish after Arc Lock went to the background (iOS allows it
    /// about half a minute).
    static func shields(_ work: @escaping () -> Void) {
        let hold = BackgroundHold()
        shieldQueue.async {
            work()
            DispatchQueue.main.async { MainActor.assumeIsolated { hold.end() } }
        }
    }

    /// Monitor work (DeviceActivityCenter, Monitoring.*); `done` gets its problems back on the main thread.
    static func monitors(_ work: @escaping () -> [Error], done: @escaping @MainActor ([Error]) -> Void = { _ in }) {
        let hold = BackgroundHold()
        monitorQueue.async {
            let errors = work()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    done(errors)
                    hold.end()
                }
            }
        }
    }

    /// Engine.housekeep's clean-up of blocks a waiting deletion just removed: the slot's shield in shield order (a new
    /// block may take that slot next), the place-end monitor and the registration record after any registration of
    /// that block still under way.
    static func cleanUp(_ gone: [DeletedBlock]) {
        shields { for g in gone { if let slot = g.slot { Shielding.clear(Names.store(slot: slot)) } } }
        monitors({
            for g in gone {
                Monitoring.stopPlaceEnd(g.id)
                Monitoring.forget(g.id)
            }
            return []
        })
    }

    /// Monitoring.sync, tried once more when iOS's helper dropped the connection (it can, while it's busy): what was left
    /// unregistered is registered now, not at the next app open or midnight. A block that registered fine the first
    /// time isn't registered again (a time-out's stretch would start over).
    static func sync(_ state: ArcState, force: Set<UUID> = []) -> [Error] {
        let first = Date()
        let errors = Monitoring.sync(state, now: first, force: force, usage: true)
        guard !errors.isEmpty, errors.allSatisfy(dropped) else { return errors }
        Thread.sleep(forTimeInterval: 2)
        return Monitoring.sync(state, force: force.filter { Monitoring.registeredAt($0) != first }, usage: true)
    }

    /// A single monitor call (a Block now's end), tried once more after a dropped connection, like `sync`.
    static func retrying(_ call: () throws -> Void) -> [Error] {
        do { try call(); return [] } catch {
            guard dropped(error) else { return [error] }
        }
        Thread.sleep(forTimeInterval: 2)
        do { try call(); return [] } catch { return [error] }
    }

    /// iOS's Screen Time helper went away mid-call (NSXPCConnectionInterrupted / Invalid).
    static func dropped(_ error: Error) -> Bool {
        let e = error as NSError
        return e.domain == NSCocoaErrorDomain
            && (e.code == CocoaError.Code.xpcConnectionInterrupted.rawValue || e.code == CocoaError.Code.xpcConnectionInvalid.rawValue)
    }
}

/// Keeps Arc Lock running in the background until a job is done (or iOS's time for it is up).
private final class BackgroundHold {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "screen time") { [weak self] in self?.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
