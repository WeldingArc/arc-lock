// Days, times and durations in words, in the reader's language and clock style. tools/run_scenarios.py and
// tools/make_upgrade_fixtures.py copy durationText…minutesText out of this file: keep the two together.
import Foundation

extension Set where Element == Int {
    /// "Every day", "Weekdays", "Weekends" or "Mon, Wed, Fri".
    var dayText: String {
        if count == 7 { return String(localized: "Every day") }
        if self == [2, 3, 4, 5, 6] { return String(localized: "Weekdays") }
        if self == [1, 7] { return String(localized: "Weekends") }
        let cal = Calendar.current
        let order = (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 + 1 }
        let names = order.filter(contains).map { cal.shortStandaloneWeekdaySymbols[$0 - 1] }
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
