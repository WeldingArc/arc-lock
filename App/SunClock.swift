import Foundation

/// The four sky photos behind Arc Lock.
enum SkyScene: String, CaseIterable {
    case dawn, day, dusk, night
}

/// When the sun rises and sets where the phone is, close enough for a background, and how much of each sky photo to
/// show right now. No location is needed: the phone's time zone stands for a region, and each region has one typical
/// latitude and longitude (its main city). It is a few minutes off in that city and up to about half an hour off at
/// the far ends of a wide zone.
enum SunClock {
    struct Place: Equatable {
        let lat: Double
        let lon: Double
        init(_ lat: Double, _ lon: Double) { self.lat = lat; self.lon = lon }
    }

    /// The sun's times on one day, in minutes after local midnight.
    enum SunDay: Equatable {
        case normal(rise: Double, set: Double)
        /// The sun doesn't come up (winter near the poles).
        case polarNight
        /// The sun doesn't go down (summer near the poles).
        case midnightSun
    }

    // MARK: - Regions

    /// A typical place for each common time zone: the city most of its people live near.
    static let places: [String: Place] = [
        // East Asia
        "Asia/Seoul": Place(37.6, 127.0), "Asia/Pyongyang": Place(39.0, 125.8), "Asia/Tokyo": Place(35.7, 139.7),
        "Asia/Shanghai": Place(31.2, 121.5), "Asia/Hong_Kong": Place(22.3, 114.2), "Asia/Macau": Place(22.2, 113.5),
        "Asia/Taipei": Place(25.0, 121.6), "Asia/Ulaanbaatar": Place(47.9, 106.9), "Asia/Urumqi": Place(43.8, 87.6),
        // Southeast Asia
        "Asia/Singapore": Place(1.35, 103.8), "Asia/Kuala_Lumpur": Place(3.1, 101.7), "Asia/Bangkok": Place(13.8, 100.5),
        "Asia/Ho_Chi_Minh": Place(10.8, 106.7), "Asia/Saigon": Place(10.8, 106.7), "Asia/Jakarta": Place(-6.2, 106.8),
        "Asia/Makassar": Place(-5.1, 119.4), "Asia/Manila": Place(14.6, 121.0), "Asia/Yangon": Place(16.8, 96.2),
        "Asia/Phnom_Penh": Place(11.6, 104.9),
        // South and Central Asia, Middle East
        "Asia/Kolkata": Place(22.0, 78.0), "Asia/Calcutta": Place(22.0, 78.0), "Asia/Karachi": Place(24.9, 67.0),
        "Asia/Dhaka": Place(23.8, 90.4), "Asia/Kathmandu": Place(27.7, 85.3), "Asia/Colombo": Place(6.9, 79.9),
        "Asia/Kabul": Place(34.5, 69.2), "Asia/Tashkent": Place(41.3, 69.2), "Asia/Almaty": Place(43.2, 76.9),
        "Asia/Dubai": Place(25.2, 55.3), "Asia/Riyadh": Place(24.7, 46.7), "Asia/Qatar": Place(25.3, 51.5),
        "Asia/Tehran": Place(35.7, 51.4), "Asia/Baghdad": Place(33.3, 44.4), "Asia/Jerusalem": Place(31.8, 35.2),
        "Asia/Beirut": Place(33.9, 35.5), "Asia/Baku": Place(40.4, 49.9), "Asia/Tbilisi": Place(41.7, 44.8),
        "Asia/Yerevan": Place(40.2, 44.5), "Europe/Istanbul": Place(41.0, 29.0), "Asia/Kuwait": Place(29.4, 48.0),
        "Asia/Bahrain": Place(26.2, 50.6), "Asia/Muscat": Place(23.6, 58.4), "Asia/Amman": Place(31.9, 35.9),
        "Asia/Rangoon": Place(16.8, 96.2), "Asia/Katmandu": Place(27.7, 85.3),
        // Russia
        "Europe/Moscow": Place(55.8, 37.6), "Asia/Yekaterinburg": Place(56.8, 60.6), "Asia/Novosibirsk": Place(55.0, 82.9),
        "Asia/Krasnoyarsk": Place(56.0, 92.9), "Asia/Irkutsk": Place(52.3, 104.3), "Asia/Vladivostok": Place(43.1, 131.9),
        // Europe
        "Europe/London": Place(52.5, -1.5), "Europe/Dublin": Place(53.3, -6.3), "Europe/Lisbon": Place(38.7, -9.1),
        "Europe/Madrid": Place(40.4, -3.7), "Europe/Paris": Place(48.9, 2.4), "Europe/Brussels": Place(50.8, 4.4),
        "Europe/Amsterdam": Place(52.4, 4.9), "Europe/Berlin": Place(51.5, 10.0), "Europe/Zurich": Place(47.4, 8.5),
        "Europe/Vienna": Place(48.2, 16.4), "Europe/Prague": Place(50.1, 14.4), "Europe/Warsaw": Place(52.2, 21.0),
        "Europe/Budapest": Place(47.5, 19.0), "Europe/Rome": Place(41.9, 12.5), "Europe/Athens": Place(38.0, 23.7),
        "Europe/Bucharest": Place(44.4, 26.1), "Europe/Kyiv": Place(50.5, 30.5), "Europe/Kiev": Place(50.5, 30.5),
        "Europe/Copenhagen": Place(55.7, 12.6), "Europe/Oslo": Place(59.9, 10.8), "Europe/Stockholm": Place(59.3, 18.1),
        "Europe/Helsinki": Place(60.2, 24.9), "Atlantic/Reykjavik": Place(64.1, -21.9), "Europe/Tallinn": Place(59.4, 24.8),
        "Europe/Riga": Place(56.9, 24.1), "Europe/Vilnius": Place(54.7, 25.3), "Europe/Minsk": Place(53.9, 27.6),
        "Europe/Chisinau": Place(47.0, 28.9), "Europe/Sofia": Place(42.7, 23.3), "Europe/Belgrade": Place(44.8, 20.5),
        "Europe/Zagreb": Place(45.8, 16.0), "Europe/Ljubljana": Place(46.1, 14.5), "Europe/Bratislava": Place(48.1, 17.1),
        "Europe/Luxembourg": Place(49.6, 6.1), "Europe/Malta": Place(35.9, 14.5),
        // Africa
        "Africa/Cairo": Place(30.0, 31.2), "Africa/Casablanca": Place(33.6, -7.6), "Africa/Algiers": Place(36.8, 3.1),
        "Africa/Lagos": Place(6.5, 3.4), "Africa/Accra": Place(5.6, -0.2), "Africa/Nairobi": Place(-1.3, 36.8),
        "Africa/Addis_Ababa": Place(9.0, 38.7), "Africa/Kinshasa": Place(-4.3, 15.3), "Africa/Johannesburg": Place(-26.2, 28.0),
        // North America
        "America/New_York": Place(40.7, -74.0), "America/Toronto": Place(43.7, -79.4), "America/Chicago": Place(38.0, -90.0),
        "America/Denver": Place(39.7, -105.0), "America/Phoenix": Place(33.4, -112.1), "America/Los_Angeles": Place(37.0, -120.0),
        "America/Vancouver": Place(49.3, -123.1), "America/Edmonton": Place(53.5, -113.5), "America/Winnipeg": Place(49.9, -97.1),
        "America/Montreal": Place(45.5, -73.6), "America/Detroit": Place(42.3, -83.0), "America/Regina": Place(50.4, -104.6),
        "America/Halifax": Place(44.6, -63.6), "America/St_Johns": Place(47.6, -52.7), "America/Anchorage": Place(61.2, -149.9),
        "Pacific/Honolulu": Place(21.3, -157.9), "America/Mexico_City": Place(19.4, -99.1), "America/Havana": Place(23.1, -82.4),
        "America/Puerto_Rico": Place(18.5, -66.1), "America/Panama": Place(9.0, -79.5), "America/Guatemala": Place(14.6, -90.5),
        // South America
        "America/Bogota": Place(4.7, -74.1), "America/Lima": Place(-12.0, -77.0), "America/Caracas": Place(10.5, -66.9),
        "America/Santiago": Place(-33.4, -70.7), "America/Sao_Paulo": Place(-23.5, -46.6), "America/Montevideo": Place(-34.9, -56.2),
        "America/Argentina/Buenos_Aires": Place(-34.6, -58.4), "America/Buenos_Aires": Place(-34.6, -58.4),
        // Oceania
        "Australia/Sydney": Place(-33.9, 151.2), "Australia/Melbourne": Place(-37.8, 145.0), "Australia/Brisbane": Place(-27.5, 153.0),
        "Australia/Adelaide": Place(-34.9, 138.6), "Australia/Perth": Place(-32.0, 115.9), "Australia/Darwin": Place(-12.5, 130.8),
        "Australia/Hobart": Place(-42.9, 147.3), "Pacific/Auckland": Place(-36.9, 174.8), "Pacific/Guam": Place(13.4, 144.8),
        "Pacific/Fiji": Place(-18.1, 178.4),
    ]

    /// Zones not in the list: a latitude for the region, and the longitude the zone's standard offset implies.
    static let regionLatitudes: [(prefix: String, lat: Double)] = [
        ("America/Argentina/", -34), ("Europe/", 50), ("Africa/", 5), ("Asia/", 30), ("Australia/", -30),
        ("Pacific/", -15), ("Atlantic/", 40), ("Indian/", -15), ("Antarctica/", -70), ("Arctic/", 78), ("America/", 35),
    ]

    static func place(for zone: TimeZone, on date: Date) -> Place {
        if let p = places[zone.identifier] { return p }
        let lat = regionLatitudes.first { zone.identifier.hasPrefix($0.prefix) }?.lat ?? 35
        let standardSeconds = Double(zone.secondsFromGMT(for: date)) - zone.daylightSavingTimeOffset(for: date)
        return Place(lat, standardSeconds / 3600 * 15)
    }

    // MARK: - The sun

    /// Sunrise and sunset on the local calendar day of `date`, from the season (day of the year) and the region.
    static func sunDay(on date: Date, in zone: TimeZone) -> SunDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let n = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 172)
        let p = place(for: zone, on: date)
        let b = 2 * Double.pi * (n - 81) / 365
        let declination = 23.44 * Double.pi / 180 * sin(b)
        let equationOfTime = 9.87 * sin(2 * b) - 7.53 * cos(b) - 1.5 * sin(b)      // minutes the sun runs ahead
        let lat = p.lat * Double.pi / 180
        // The sun's top edge on the horizon, with the air's bending: 0.833° below.
        let cosHour = (sin(-0.833 * Double.pi / 180) - sin(lat) * sin(declination)) / (cos(lat) * cos(declination))
        if cosHour >= 1 { return .polarNight }
        if cosHour <= -1 { return .midnightSun }
        let halfDay = acos(cosHour) * 180 / Double.pi * 4                            // minutes
        let offset = Double(zone.secondsFromGMT(for: date)) / 60                    // includes daylight saving
        let noon = 720 - 4 * p.lon - equationOfTime + offset
        return .normal(rise: noon - halfDay, set: noon + halfDay)
    }

    // MARK: - The sky

    /// The photos to show now, at most two, with weights that add up to 1.
    static func mix(at date: Date = Date(), in zone: TimeZone = .current) -> [(scene: SkyScene, weight: Double)] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        let minute = Double(c.hour ?? 0) * 60 + Double(c.minute ?? 0) + Double(c.second ?? 0) / 60
        switch sunDay(on: date, in: zone) {
        case .polarNight: return [(.night, 1)]
        case .midnightSun: return [(.day, 1)]
        case let .normal(rise, set): return blend(minute: minute, rise: rise, set: set)
        }
    }

    /// Night, Dawn, Day, Dusk, Night again. Each change takes about an hour; short days and short nights squeeze
    /// the changes so they never overlap.
    static func blend(minute: Double, rise: Double, set: Double) -> [(scene: SkyScene, weight: Double)] {
        let dayHalf = max(0, set - rise) / 2
        let nightHalf = (1440 - max(0, set - rise)) / 2
        let k = [
            rise - min(90, nightHalf),          // night starts turning to dawn
            rise - min(30, nightHalf / 3),      // all dawn
            rise + min(15, dayHalf / 5),        // dawn starts turning to day
            rise + min(75, dayHalf),            // all day
            set - min(75, dayHalf),             // day starts turning to dusk
            set - min(15, dayHalf / 5),         // all dusk
            set + min(25, nightHalf / 3.5),     // dusk starts turning to night
            set + min(85, nightHalf),           // all night
        ]
        var m = minute
        while m < k[0] { m += 1440 }
        while m >= k[0] + 1440 { m -= 1440 }
        func ramp(_ a: Double, _ b: Double) -> Double { b > a ? min(max((m - a) / (b - a), 0), 1) : 1 }
        let steps: [(SkyScene, SkyScene, Int)] = [(.night, .dawn, 0), (.dawn, .dawn, 1), (.dawn, .day, 2), (.day, .day, 3),
                                                  (.day, .dusk, 4), (.dusk, .dusk, 5), (.dusk, .night, 6)]
        for (from, to, i) in steps where m < k[i + 1] {
            if from == to { return [(from, 1)] }
            let t = ramp(k[i], k[i + 1])
            return [(from, 1 - t), (to, t)].filter { $0.1 > 0.0005 }
        }
        return [(.night, 1)]
    }
}
