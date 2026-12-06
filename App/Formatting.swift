// Days, times and durations in words, in the reader's language and clock style. tools/run_scenarios.py and
// tools/make_upgrade_fixtures.py copy durationText…minutesText out of this file: keep the two together.
import Foundation

extension Set where Element == Int {
    /// "Every day", "Weekdays", "Weekends", "Mon–Sat" (three or more days in a row; the week wraps) or "Mon, Wed, Fri".
    var dayText: String {
        if count == 7 { return String(localized: "Every day") }
        if self == [2, 3, 4, 5, 6] { return String(localized: "Weekdays") }
        if self == [1, 7] { return String(localized: "Weekends") }
        let cal = Calendar.current
        let order = (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 + 1 }
        let name = { (day: Int) in cal.shortStandaloneWeekdaySymbols[day - 1] }
        // one run of three or more days reads "Mon–Sat", "월~토" (Josh, 2026-12-06: the rows were too word heavy)
        if count >= 3, let start = order.indices.first(where: { contains(order[$0]) && !contains(order[($0 + 6) % 7]) }),
           (0..<count).allSatisfy({ contains(order[(start + $0) % 7]) }) {
            return String(localized: "\(name(order[start]))–\(name(order[(start + count - 1) % 7]))")
        }
        let names = order.filter(contains).map(name)
        // Korean days read "월·수·금", the way Josh writes lists (2026-12-05), held on one line by word joiners.
        return names.joined(separator: names.allSatisfy(Fmt.hasHangul) ? "\u{2060}·\u{2060}" : ", ")
    }
}

extension TimeOfDay {
    var date: Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }
    init(date: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        self.init(c.hour ?? 0, c.minute ?? 0)
    }
    var text: String { Fmt.time(date) }
    /// "9 AM" on the hour, else "9:30 AM" (the reader's clock style).
    var short: String {
        guard minute == 0 else { return text }
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("j")
        return Fmt.whole(f.string(from: date))
    }
}

func durationText(_ seconds: TimeInterval) -> String {
    let f = DateComponentsFormatter()
    f.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute]
    f.unitsStyle = .short
    f.zeroFormattingBehavior = .dropAll
    return Fmt.whole(f.string(from: max(60, seconds.rounded(.up))) ?? "")
}

func minutesText(_ minutes: Int) -> String { durationText(TimeInterval(minutes * 60)) }

/// "11 PM" on the hour, else "11:30 PM" (rows' short times, 1.3).
func shortTime(_ d: Date) -> String {
    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
    return TimeOfDay(c.hour ?? 0, c.minute ?? 0).short
}

/// A moment at the end of a row, in one short line: "11 PM" today, "Mon 9 AM" this week, "midnight", or "Dec 12"
/// further off (Josh, 2026-12-06: every block row the same height).
func shortMoment(_ d: Date, now: Date) -> String {
    let cal = Calendar.current
    if cal.isDate(d, inSameDayAs: now) { return shortTime(d) }
    if d == ScheduleMath.startOfNextDay(after: now, calendar: cal) || d.timeIntervalSince(now) >= 6 * 86400 {
        return Fmt.moment(d, now: now, calendar: cal)
    }
    let day = cal.shortStandaloneWeekdaySymbols[cal.component(.weekday, from: d) - 1]
    return "\(day)\u{00A0}\(shortTime(d))"
}
