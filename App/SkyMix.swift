// The sky at a moment, as plain values (Foundation only, so Tests/SunClockTests.swift checks it on the Mac): which of
// the four photos show and how strongly, and whether the sun is up. App/SkyTime.swift keeps it current; App/SunClock.swift
// gives the sun times and weights.
import Foundation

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

/// One scene, or `top` crossfading over `base` (`amount` 0…1 of `top`). Never more than two.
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

    /// A change this big shows (an hour's fade is a few hundredths a minute): it fades instead of cutting.
    static let visibleStep = 0.08
}

extension SkyMix {
    /// From SunClock's weights (at most two, adding up to 1: the one going first, the one coming second).
    init(_ weights: [(scene: SkyScene, weight: Double)]) {
        guard let first = weights.first else { self = .only(.night); return }
        guard weights.count > 1 else { self = .only(first.scene); return }
        let second = weights[1], total = first.weight + second.weight
        self.init(base: first.scene, top: second.scene, amount: total > 0 ? second.weight / total : 0)
    }

    /// The sky at `date` in `zone`, and whether the sun is up there (Home's dial shows a sun, else a moon).
    static func at(_ date: Date, in zone: TimeZone) -> (mix: SkyMix, sunUp: Bool) {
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
        return (mix, up)
    }
}
