// Unit tests for App/SunClock.swift (the Sky theme's sun times and photo mix) that run on the Mac (no simulator):
//   swiftc -parse-as-library App/SunClock.swift Tests/SunClockTests.swift -o build/sunclocktests && build/sunclocktests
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

        print("SunClockTests: \(checks) checks, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
