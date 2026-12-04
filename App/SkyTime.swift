// The sky follows the real sun (Josh, 2026-12-04: "throughout different time of the day you see the background"): four
// photos (dawn, day, dusk, night) crossfade by today's sunrise and sunset where the iPhone is. No location access: the
// place is the time zone's principal city (App/SkyZones.swift), the sun times come from NOAA's solar formula.
//
// Nothing moves while you look: the mix is worked out when Arc Lock becomes active and once a minute. A change big
// enough to see (Arc Lock opened hours later) fades in about 0.8 s, or cuts with Reduce Motion.
import Combine
import SwiftUI
import UIKit

enum SkyScene: String, CaseIterable, Sendable {
    case dawn, day, dusk, night

    /// The photo: App/Assets.xcassets/SkyDawn, SkyDay, SkyDusk, SkyNight.
    var asset: String { "Sky" + rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// How strong the rings' bloom is in this light: softer by day (the light colors stay the same).
    var bloom: Double {
        switch self {
        case .day: 0.7
        case .dawn, .dusk: 0.85
        case .night: 1
        }
    }
}

/// The sky at a moment: one scene, or `top` crossfading over `base` (`amount` 0…1 of `top`). Never more than two.
struct SkyMix: Equatable, Sendable {
    var base: SkyScene
    var top: SkyScene?
    var amount: Double

    static func only(_ s: SkyScene) -> SkyMix { SkyMix(base: s, top: nil, amount: 0) }

    func weight(_ s: SkyScene) -> Double {
        var w = 0.0
        if base == s { w += top == nil ? 1 : 1 - amount }
        if top == s { w += amount }
        return w
    }

    var bloom: Double { base.bloom * (1 - amount) + (top ?? base).bloom * amount }

    /// How different two skies look, 0 (the same) to 1 (nothing shared).
    func distance(to o: SkyMix) -> Double {
        SkyScene.allCases.reduce(0) { $0 + abs(weight($1) - o.weight($1)) } / 2
    }

    /// The photos to draw, bottom first: the base at full strength, the top over it at `amount`.
    var layers: [(scene: SkyScene, opacity: Double)] {
        guard let top, amount > 0.001 else { return [(base, 1)] }
        return amount > 0.999 ? [(top, 1)] : [(base, 1), (top, amount)]
    }
}

/// Sunrise and sunset, NOAA's "General Solar Position Calculations" (accurate to a minute or two).
enum SunTimes {
    /// Minutes after local midnight on `date`, or nil when the sun doesn't rise or set (polar day or night).
    static func minutes(on date: Date, latitude: Double, longitude: Double, timeZone: TimeZone) -> (rise: Double, set: Double)? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let doy = Double(cal.ordinality(of: .day, in: .year, for: date) ?? 1)
        let daysInYear = Double(cal.range(of: .day, in: .year, for: date)?.count ?? 365)
        let g = 2 * Double.pi / daysInYear * (doy - 1)          // the fractional year at noon
        let eqTime = 229.18 * (0.000075 + 0.001868 * cos(g) - 0.032077 * sin(g) - 0.014615 * cos(2 * g) - 0.040849 * sin(2 * g))
        let decl = 0.006918 - 0.399912 * cos(g) + 0.070257 * sin(g) - 0.006758 * cos(2 * g) + 0.000907 * sin(2 * g)
            - 0.002697 * cos(3 * g) + 0.00148 * sin(3 * g)
        let lat = latitude * .pi / 180
        let cosHA = cos(90.833 * .pi / 180) / (cos(lat) * cos(decl)) - tan(lat) * tan(decl)
        guard (-1...1).contains(cosHA) else { return nil }
        let ha = acos(cosHA) * 180 / .pi
        let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        let offset = Double(timeZone.secondsFromGMT(for: noon)) / 60
        return (720 - 4 * (longitude + ha) - eqTime + offset, 720 - 4 * (longitude - ha) - eqTime + offset)
    }

    /// Today's sunrise and sunset where the iPhone is (from its time zone); 06:00 and 18:00 when there are none.
    static func today(_ date: Date, in zone: TimeZone = .current) -> (rise: Double, set: Double) {
        let place = SkyZones.coordinates[zone.identifier]
            // a zone not in the table: on its own meridian, at the equator
            ?? (latitude: 0, longitude: Double(zone.secondsFromGMT(for: date)) / 3600 * 15)
        return minutes(on: date, latitude: place.latitude, longitude: place.longitude, timeZone: zone) ?? (6 * 60, 18 * 60)
    }
}

enum SkySchedule {
    /// The mix at `minute` after midnight: Night until sunrise − 90 min, Dawn by sunrise − 30; Dawn until sunrise + 15,
    /// Day by + 75; Day until sunset − 75, Dusk by − 15; Dusk until sunset + 25, Night by + 85 (the design thread's spec,
    /// 2026-12-04). On a very short day the windows squeeze together in order.
    static func mix(at minute: Double, rise: Double, set: Double) -> SkyMix {
        var keys: [(t: Double, s: SkyScene)] = [(rise - 90, .night), (rise - 30, .dawn), (rise + 15, .dawn), (rise + 75, .day),
                                                (set - 75, .day), (set - 15, .dusk), (set + 25, .dusk), (set + 85, .night)]
        for i in 1..<keys.count where keys[i].t < keys[i - 1].t { keys[i].t = keys[i - 1].t }
        var t = minute
        // just after midnight, still in last night's fade (sunset late on a long summer day)
        if t < keys[0].t, t + 1440 < keys[keys.count - 1].t { t += 1440 }
        guard t > keys[0].t, t < keys[keys.count - 1].t else { return .only(.night) }
        for i in 0..<(keys.count - 1) where t >= keys[i].t && t < keys[i + 1].t {
            let a = keys[i], b = keys[i + 1]
            if a.s == b.s || b.t - a.t < 0.01 { return .only(a.s == b.s ? a.s : b.s) }
            return SkyMix(base: a.s, top: b.s, amount: (t - a.t) / (b.t - a.t))
        }
        return .only(.night)
    }
}

/// The sky's clock: the mix now, kept up to date while Arc Lock is open.
@MainActor
final class SkyTime: ObservableObject {
    static let shared = SkyTime()

    @Published private(set) var mix: SkyMix
    /// The last change was big enough to see: it fades (unless Reduce Motion).
    private(set) var jumped = false
    /// The sun is up now (Home's dial shows a sun, else a moon).
    private(set) var sunUp = true
    /// The rings' bloom now, readable while drawing (canvases draw outside SwiftUI's main-actor bookkeeping).
    nonisolated(unsafe) static var bloom = 1.0
    private var bag = Set<AnyCancellable>()

    private init() {
        let (m, up) = Self.now()
        mix = m
        sunUp = up
        Self.bloom = m.bloom
        Timer.publish(every: 60, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
    }

    func refresh() {
        let (m, up) = Self.now()
        sunUp = up
        guard m != mix else { return }
        jumped = m.distance(to: mix) > 0.08
        Self.bloom = m.bloom
        mix = m
    }

    private static func now() -> (SkyMix, Bool) {
        let date = clock
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let minute = Double((c.hour ?? 0) * 60 + (c.minute ?? 0)) + Double(c.second ?? 0) / 60
        let sun = SunTimes.today(date)
        return (SkySchedule.mix(at: minute, rise: sun.rise, set: sun.set), minute >= sun.rise && minute < sun.set)
    }

    /// The time the sky shows: now; in DEBUG screenshots the demo's clock, and `-skyTime HH:MM` sets just the sky's.
    static var clock: Date {
        #if DEBUG
        if let s = UserDefaults.standard.string(forKey: "skyTime") {
            let p = s.split(separator: ":").compactMap { Int($0) }
            let base = Demo.isOn ? Demo.now : Date()
            if p.count == 2, let d = Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: base) { return d }
        }
        if Demo.isOn { return Demo.now }
        #endif
        return Date()
    }
}
