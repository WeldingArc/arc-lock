// The sky follows the sun (Josh, 2026-12-04: "throughout different time of the day you see the background"): four
// photos (dawn, day, dusk, night) crossfade by today's sunrise and sunset where the iPhone is. Only the phone's time
// zone is used, never its location (Josh: "keep the time zone way, thats really smart actually, no location"): the sun
// times and the mix come from App/SunClock.swift and App/SkyMix.swift.
//
// Nothing moves while you look: the mix is worked out when Arc Lock becomes active, when Sky draws again after another
// theme, and once a minute. A change big enough to see (Arc Lock opened hours later) fades in about 0.8 s, or cuts with
// Reduce Motion (App/Sky.swift, `SkyArt`).
import Combine
import SwiftUI
import UIKit

/// The sky's clock: the mix now, kept up to date while Arc Lock is open.
@MainActor
final class SkyTime: ObservableObject {
    static let shared = SkyTime()

    @Published private(set) var mix: SkyMix
    /// The sun is up now (Home's dial shows a sun, else a moon).
    private(set) var sunUp = true
    /// The rings' bloom now, readable while drawing (canvases draw outside SwiftUI's main-actor bookkeeping).
    nonisolated(unsafe) static var bloom = 1.0
    private var bag = Set<AnyCancellable>()

    private init() {
        let now = Self.now()
        mix = now.mix
        sunUp = now.sunUp
        Self.bloom = now.mix.bloom
        if Palette.isSkyPhoto { SkyArt.shared.show(now.mix) }
        Timer.publish(every: 60, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
    }

    /// Work the sky out again: the rings' light and the sun or moon follow the time of day in every glass look; only
    /// Sky shows the photos (the other looks let them go).
    func refresh() {
        guard Palette.isGlass else { SkyArt.shared.release(); return }
        let now = Self.now()
        sunUp = now.sunUp
        if now.mix != mix {
            Self.bloom = now.mix.bloom
            mix = now.mix
        }
        if Palette.isSkyPhoto { SkyArt.shared.show(mix) } else { SkyArt.shared.release() }
    }

    private static func now() -> (mix: SkyMix, sunUp: Bool) {
        let date = clock, zone = TimeZone.current
        let now = SkyMix.at(date, in: zone)
        #if DEBUG
        log(date, zone, now.mix, now.sunUp)
        #endif
        return now
    }

    /// The time the sky shows: now. In DEBUG, demo screenshots use the demo's clock; `-skyDate yyyy-MM-dd` and
    /// `-skyTime HH:MM` set just the sky's (a season, an hour).
    static var clock: Date {
        #if DEBUG
        let d = UserDefaults.standard
        let day = d.string(forKey: "skyDate"), time = d.string(forKey: "skyTime")
        if day != nil || time != nil {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = .current
            var base = Demo.isOn ? Demo.now : Date()
            if let p = day?.split(separator: "-").compactMap({ Int($0) }), p.count == 3,
               let noon = cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) { base = noon }
            if let p = time?.split(separator: ":").compactMap({ Int($0) }), p.count == 2,
               let at = cal.date(bySettingHour: p[0], minute: p[1], second: 0, of: base) { return at }
            return base
        }
        if Demo.isOn { return Demo.now }
        #endif
        return Date()
    }

    #if DEBUG
    private static var lastLog = ""
    /// One line per change, for checks in other time zones (`SIMCTL_CHILD_TZ=… simctl launch --stdout=…`).
    private static func log(_ date: Date, _ zone: TimeZone, _ mix: SkyMix, _ up: Bool) {
        let f = DateFormatter()
        f.timeZone = zone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        let sun: String
        switch SunClock.sunDay(on: date, in: zone) {
        case let .normal(rise, set): sun = String(format: "rise %02d:%02d set %02d:%02d", Int(rise) / 60, Int(rise) % 60, Int(set) / 60, Int(set) % 60)
        case .polarNight: sun = "polar night"
        case .midnightSun: sun = "midnight sun"
        }
        let parts = mix.scenes.map { "\($0.rawValue) \(Int((mix.weight($0) * 100).rounded()))%" }
        let line = "ARCLOCK sky \(zone.identifier) \(f.string(from: date)) \(sun) \(up ? "sun" : "moon") \(parts.joined(separator: " + "))"
        guard line != lastLog else { return }
        lastLog = line
        print(line)
        fflush(stdout)      // a redirected stdout is buffered
    }
    #endif
}
