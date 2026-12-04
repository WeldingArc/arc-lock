// Unit tests for App/SunClock.swift and App/SkyMix.swift (the Sky theme's sun times and photo mix) that run on the Mac:
//   swiftc -parse-as-library App/SunClock.swift App/SkyMix.swift Tests/SunClockTests.swift -o build/sunclocktests && build/sunclocktests
// Reference times: NOAA's full solar position algorithm at each zone's main city (exact coordinates), 2026.
import Foundation

var failures = 0
var checks = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FAIL line \(line): \(what)") }
}

func zone(_ id: String) -> TimeZone { TimeZone(identifier: id)! }
/// "2026-12-04 07:30" in the zone.
func at(_ s: String, _ z: TimeZone) -> Date {
    let f = DateFormatter()
    f.timeZone = z
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f.date(from: s)!
}
func times(_ id: String, _ day: String) -> (rise: Double, set: Double)? {
    if case let .normal(rise, set) = SunClock.sunDay(on: at(day + " 12:00", zone(id)), in: zone(id)) { return (rise, set) }
    return nil
}

@main
struct SunClockTests {
    static func main() {
        // 1. Sunrise and sunset near each zone's main city (minutes after local midnight)
        let reference: [(zone: String, day: String, rise: Double, set: Double, within: Double)] = [
            ("Asia/Seoul", "2026-12-04", 450.6, 1033.6, 5),
            ("America/New_York", "2026-03-08", 438.6, 1134.9, 10),     // the day daylight saving starts
            ("America/New_York", "2026-11-01", 386.7, 1012.4, 10),     // the day it ends
            ("Australia/Sydney", "2026-12-21", 340.8, 1205.3, 10),
            ("Australia/Sydney", "2026-06-21", 420.0, 1013.8, 10),
            ("Atlantic/Reykjavik", "2026-12-21", 682.4, 929.3, 10),    // a short day
            ("Europe/Helsinki", "2026-06-21", 234.1, 1370.0, 10),      // a short night
        ]
        for r in reference {
            guard let t = times(r.zone, r.day) else { check(false, "\(r.zone) \(r.day) has a sunrise and a sunset"); continue }
            check(abs(t.rise - r.rise) <= r.within, "\(r.zone) \(r.day) sunrise \(t.rise) vs \(r.rise) ± \(r.within)")
            check(abs(t.set - r.set) <= r.within, "\(r.zone) \(r.day) sunset \(t.set) vs \(r.set) ± \(r.within)")
        }

        // 2. Polar: no sunrise in winter (night all day), no sunset in summer (day all day)
        let svalbard = zone("Arctic/Longyearbyen")
        check(SunClock.sunDay(on: at("2026-12-21 12:00", svalbard), in: svalbard) == .polarNight, "Longyearbyen Dec 21: polar night")
        check(SunClock.sunDay(on: at("2026-06-21 12:00", svalbard), in: svalbard) == .midnightSun, "Longyearbyen Jun 21: midnight sun")
        check(SunClock.mix(at: at("2026-12-21 12:00", svalbard), in: svalbard).map(\.scene) == [.night], "polar night: night at noon")
        check(SunClock.mix(at: at("2026-06-21 00:30", svalbard), in: svalbard).map(\.scene) == [.day], "midnight sun: day after midnight")

        // 3. Every minute of a day: one or two photos, weights adding up to 1, and the scenes in order (no window
        //    overlapping another, even on a 4-hour day or a 5-hour night)
        let days = [("Asia/Seoul", "2026-12-04"), ("America/New_York", "2026-03-08"), ("America/New_York", "2026-11-01"),
                    ("Australia/Sydney", "2026-12-21"), ("Atlantic/Reykjavik", "2026-12-21"), ("Europe/Helsinki", "2026-06-21"),
                    ("UTC", "2026-06-21"), ("America/Indiana/Indianapolis", "2026-09-22")]
        for (id, day) in days {
            let z = zone(id)
            let start = at(day + " 00:00", z)
            var order: [SkyScene] = []
            var bad = 0
            for m in 0..<1440 {
                let mix = SunClock.mix(at: start.addingTimeInterval(Double(m) * 60), in: z)
                let total = mix.reduce(0) { $0 + $1.weight }
                if mix.isEmpty || mix.count > 2 || abs(total - 1) > 0.001 || mix.contains(where: { $0.weight < 0 }) { bad += 1 }
                if let lead = mix.max(by: { $0.weight < $1.weight })?.scene, order.last != lead { order.append(lead) }
            }
            check(bad == 0, "\(id) \(day): \(bad) minutes with a bad mix")
            check(order == [.night, .dawn, .day, .dusk, .night], "\(id) \(day): order \(order.map(\.rawValue))")
        }

        // 4. Seoul, Dec 4 (sunrise 7:32, sunset 17:13 here): which photos show when
        let seoul = zone("Asia/Seoul")
        func scenes(_ hm: String) -> [SkyScene] { SunClock.mix(at: at("2026-12-04 " + hm, seoul), in: seoul).map(\.scene) }
        check(scenes("03:00") == [.night], "Seoul 03:00 night")
        check(scenes("06:30") == [.night, .dawn], "Seoul 06:30 night turning to dawn")
        check(scenes("07:20") == [.dawn], "Seoul 07:20 dawn")
        check(scenes("08:20") == [.dawn, .day], "Seoul 08:20 dawn turning to day")
        check(scenes("12:00") == [.day], "Seoul noon day")
        check(scenes("16:40") == [.day, .dusk], "Seoul 16:40 day turning to dusk")
        check(scenes("17:20") == [.dusk], "Seoul 17:20 dusk")
        check(scenes("18:20") == [.dusk, .night], "Seoul 18:20 dusk turning to night")
        check(scenes("22:30") == [.night], "Seoul 22:30 night")

        // 5. Zones not in the table still get a sensible day (the region's latitude, the offset's longitude)
        for id in ["America/Indiana/Indianapolis", "UTC", "Pacific/Chatham", "Asia/Kathmandu"] {
            if let t = times(id, "2026-03-20") {
                check(t.set - t.rise > 600 && t.set - t.rise < 840, "\(id) equinox: a \(Int(t.set - t.rise))-minute day")
                check(t.rise > 240 && t.set < 1320, "\(id) equinox: sunrise \(Int(t.rise)), sunset \(Int(t.set))")
            } else {
                check(false, "\(id) equinox has a sunrise and a sunset")
            }
        }

        // 6. The spec's windows, to the minute (Seoul, Dec 4: a long day and a long night, nothing squeezed)
        if let t = times("Asia/Seoul", "2026-12-04") {
            let midnight = at("2026-12-04 00:00", seoul)
            func mixAt(_ m: Double) -> [(scene: SkyScene, weight: Double)] { SunClock.mix(at: midnight.addingTimeInterval(m * 60), in: seoul) }
            func only(_ m: Double, _ sc: SkyScene, _ what: String) {
                check(mixAt(m).map(\.scene) == [sc], "\(what): only \(sc.rawValue) at minute \(Int(m)), got \(mixAt(m))")
            }
            func half(_ m: Double, _ a: SkyScene, _ b: SkyScene, _ what: String) {
                let x = mixAt(m)
                check(x.count == 2 && x[0].scene == a && x[1].scene == b && abs(x[1].weight - 0.5) < 0.02,
                      "\(what): halfway from \(a.rawValue) to \(b.rawValue) at minute \(Int(m)), got \(x)")
            }
            let r = t.rise, st = t.set
            only(r - 91, .night, "night before sunrise - 90"); half(r - 60, .night, .dawn, "night into dawn"); only(r - 29, .dawn, "dawn from sunrise - 30")
            only(r + 14, .dawn, "dawn until sunrise + 15"); half(r + 45, .dawn, .day, "dawn into day"); only(r + 76, .day, "day from sunrise + 75")
            only(st - 76, .day, "day until sunset - 75"); half(st - 45, .day, .dusk, "day into dusk"); only(st - 14, .dusk, "dusk from sunset - 15")
            only(st + 24, .dusk, "dusk until sunset + 25"); half(st + 55, .dusk, .night, "dusk into night"); only(st + 86, .night, "night from sunset + 85")
        } else {
            check(false, "Seoul Dec 4 has a sunrise and a sunset")
        }
        // a late sunset's fade into night carries past midnight (Helsinki, Jun 21: sunset 22:50, night by 00:15)
        let helsinki = zone("Europe/Helsinki")
        let wrap = SunClock.mix(at: at("2026-06-21 00:05", helsinki), in: helsinki)
        check(wrap.map(\.scene) == [.dusk, .night], "Helsinki Jun 21 00:05: last night's dusk still fading, got \(wrap)")

        // 7. SkyMix, what the app draws
        let m = SkyMix([(scene: .night, weight: 0.25), (scene: .dawn, weight: 0.75)])
        check(m.base == .night && m.top == .dawn && abs(m.amount - 0.75) < 1e-9, "mix from weights: dawn at 75% over night")
        check(abs(m.weight(.night) - 0.25) < 1e-9 && abs(m.weight(.dawn) - 0.75) < 1e-9 && m.weight(.day) == 0, "mix weights")
        check(m.layers.map(\.scene) == [.night, .dawn] && m.layers[0].opacity == 1 && abs(m.layers[1].opacity - 0.75) < 1e-9,
              "layers: the base at full strength, the top at its weight")
        check(SkyMix([(scene: .day, weight: 1)]) == .only(.day) && SkyMix([]) == .only(.night), "one scene; none is night")
        check(SkyMix.only(.day).distance(to: .only(.night)) == 1 && SkyMix.only(.day).distance(to: .only(.day)) == 0, "distance")
        check(abs(SkyMix.only(.day).bloom - 0.7) < 1e-9 && abs(SkyMix.only(.night).bloom - 1) < 1e-9
              && abs(m.bloom - (0.25 * 1 + 0.75 * 0.85)) < 1e-9, "bloom: 0.7 by day, 1 at night, blended")
        let a = SkyMix(SunClock.mix(at: at("2026-12-04 06:30", seoul), in: seoul))
        let b = SkyMix(SunClock.mix(at: at("2026-12-04 06:31", seoul), in: seoul))
        check(a.distance(to: b) < SkyMix.visibleStep, "a minute of an hour's fade is a quiet step (\(a.distance(to: b)))")
        check(SkyMix.only(.day).distance(to: .only(.night)) > SkyMix.visibleStep, "a jump after hours is a visible one")

        // 8. Sun or moon on Home's dial
        check(SkyMix.at(at("2026-12-04 12:00", seoul), in: seoul).sunUp, "Seoul noon: sun")
        check(!SkyMix.at(at("2026-12-04 22:00", seoul), in: seoul).sunUp, "Seoul 22:00: moon")
        check(!SkyMix.at(at("2026-12-04 07:25", seoul), in: seoul).sunUp, "Seoul 07:25, before sunrise: moon")
        check(!SkyMix.at(at("2026-12-21 12:00", svalbard), in: svalbard).sunUp, "polar night: moon at noon")
        check(SkyMix.at(at("2026-06-21 00:30", svalbard), in: svalbard).sunUp, "midnight sun: sun after midnight")
        let reykjavik = zone("Atlantic/Reykjavik")
        if case let .normal(_, late) = SunClock.sunDay(on: at("2026-06-21 12:00", reykjavik), in: reykjavik), late > 1440 {
            let past = at("2026-06-22 00:00", reykjavik).addingTimeInterval((late - 1440) / 2 * 60)
            check(SkyMix.at(past, in: reykjavik).sunUp, "Reykjavik Jun 22, before its after-midnight sunset: still sun")
        } else {
            check(false, "Reykjavik's Jun 21 sunset falls after midnight")
        }

        print("SunClockTests: \(checks) checks, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
