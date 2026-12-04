// The sky follows the sun (Josh, 2026-12-04: "throughout different time of the day you see the background"): four
// photos (dawn, day, dusk, night) crossfade by today's sunrise and sunset where the iPhone is. Only the phone's time
// zone is used, never its location (Josh: "keep the time zone way, thats really smart actually, no location"): the sun
// times and the mix come from App/SunClock.swift.
//
// Nothing moves while you look: the mix is worked out when Arc Lock becomes active and once a minute. A change big
// enough to see (Arc Lock opened hours later) fades in about 0.8 s, or cuts with Reduce Motion.
import Combine
import SwiftUI
import UIKit

extension SkyScene {
    /// The photo: App/Assets.xcassets/SkyDawn, SkyDay, SkyDusk, SkyNight (data sets, read by `SkyArt`).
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

    /// The photos this sky needs.
    var scenes: [SkyScene] { layers.map(\.scene) }
}

extension SkyMix {
    /// From SunClock's weights (at most two, adding up to 1: the one going first, the one coming second).
    init(_ weights: [(scene: SkyScene, weight: Double)]) {
        guard let first = weights.first else { self = .only(.night); return }
        guard weights.count > 1 else { self = .only(first.scene); return }
        let second = weights[1], total = first.weight + second.weight
        self.init(base: first.scene, top: second.scene, amount: total > 0 ? second.weight / total : 0)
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
        if Palette.isSky { SkyArt.shared.show(m) }
        Timer.publish(every: 60, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
    }

    func refresh() {
        // another theme: let the photos go (they come back when Sky draws again)
        guard Palette.isSky else { SkyArt.shared.release(); return }
        let (m, up) = Self.now()
        sunUp = up
        if m != mix {
            jumped = m.distance(to: mix) > 0.08
            Self.bloom = m.bloom
            mix = m
        }
        SkyArt.shared.show(mix)
    }

    private static func now() -> (SkyMix, Bool) {
        let date = clock, zone = TimeZone.current
        let mix = SkyMix(SunClock.mix(at: date, in: zone))
        var up = false
        switch SunClock.sunDay(on: date, in: zone) {
        case .midnightSun: up = true
        case .polarNight: up = false
        case let .normal(rise, set):
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = zone
            let c = cal.dateComponents([.hour, .minute, .second], from: date)
            let minute = Double((c.hour ?? 0) * 60 + (c.minute ?? 0)) + Double(c.second ?? 0) / 60
            up = minute >= rise && minute < set
            // far north in summer the sun can set after midnight: still up from yesterday
            if !up, case let .normal(_, before) = SunClock.sunDay(on: date.addingTimeInterval(-86400), in: zone), before > 1440 {
                up = minute < before - 1440
            }
        }
        #if DEBUG
        log(date, zone, mix, up)
        #endif
        return (mix, up)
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
