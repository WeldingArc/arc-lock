#if DEBUG
import SwiftUI
import WidgetKit

/// Debug builds only: the Home Screen widget's views at their real sizes (6.9-inch iPhone), for screenshots and
/// checks in the simulator. `-demo YES -shot widgets` (page 1), `-shot widgets2` (page 2); screen time: `-shot
/// widgets3`, `-shot widgets4`.
struct WidgetGallery: View {
    let page: Int

    static var page: Int? {
        switch Demo.shot {
        case "widgets": 1
        case "widgets2": 2
        case "widgets3": 3
        case "widgets4": 4
        default: nil
        }
    }

    /// `-widgetMode accented`: draw as on a tinted or clear Home Screen (lines without their glow). The system's own
    /// tint only shows on a real Home Screen.
    static var renderingMode: WidgetRenderingMode {
        UserDefaults.standard.string(forKey: "widgetMode") == "accented" ? .accented : .fullColor
    }

    var body: some View {
        let s = Self.samples
        ZStack {
            Color(white: 0.07).ignoresSafeArea()
            VStack(spacing: 18) {
                if page == 1 {
                    HStack(spacing: 18) { small(s[0]); small(s[1]) }
                    medium(s[0])
                    medium(s[1])
                } else if page == 3 {
                    let t = Self.screenTime
                    HStack(spacing: 18) { screen(t[0], .systemSmall); screen(t[1], .systemSmall) }
                    screen(t[0], .systemMedium)
                    screen(t[2], .systemMedium)
                    HStack(spacing: 18) { screen(t[3], .systemSmall); screen(t[4], .systemSmall) }
                } else if page == 4 {
                    let t = Self.screenTime
                    HStack(spacing: 18) { screen(t[6], .systemSmall); screen(t[7], .systemSmall) }
                    screen(t[5], .systemMedium)
                    screen(t[7], .systemMedium)
                } else {
                    HStack(spacing: 18) { small(s[2]); small(s[3]) }
                    medium(s[2])
                    medium(s[3])
                    HStack(spacing: 18) { small(s[4]); small(s[5]) }
                }
            }
            .environment(\.widgetRenderingMode, Self.renderingMode)
        }
    }

    private func small(_ e: BlocksEntry) -> some View { tile(e, .systemSmall).frame(width: 170, height: 170) }
    private func medium(_ e: BlocksEntry) -> some View { tile(e, .systemMedium).frame(width: 364, height: 170) }

    private func screen(_ e: ScreenTimeEntry, _ family: WidgetFamily) -> some View {
        ScreenTimeWidgetView(entry: e, family: family)
            .padding(16)
            .frame(width: family == .systemMedium ? 364 : 170, height: 170)
            .background { WidgetBackground(c: WidgetPalette(e.theme)).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)) }
    }

    /// Screen time: under yesterday, over it, a first week counting since this afternoon, off, paused; then the first
    /// full week (last week counted from its Friday), the first full day, and 10 hours over (the longest line).
    static var screenTime: [ScreenTimeEntry] {
        let now = SkyTime.clock      // the demo's clock (-skyTime for a sun or a moon)
        let t = ArcTheme.current
        let days = Calendar.current.veryShortStandaloneWeekdaySymbols
        func snap(_ today: Int, _ before: Int?, yesterday: Int?, since: Date? = nil, week: Int, lastWeek: Int?,
                  days d: [Int?], last: [Int?], on: Bool = true, paused: Bool = false, partDay: Bool = false,
                  partWeek: Bool = false) -> ScreenTimeEntry {
            ScreenTimeEntry(date: now, snapshot: ScreenTimeSnapshot(on: on, paused: paused, today: .init(now: today, before: before),
                yesterday: yesterday, countingSince: since, week: .init(now: week, before: lastWeek), days: d, lastDays: last,
                todayIndex: 3, weekdays: days, yesterdayPartial: partDay, lastWeekPartial: partWeek, weekSince: since), theme: t)
        }
        return [
            snap(130, 150, yesterday: 245, week: 860, lastWeek: 985, days: [190, 210, 175, 130, nil, nil, nil],
                 last: [230, 200, 240, 245, 260, 180, 150]),
            snap(205, 150, yesterday: 245, week: 935, lastWeek: 840, days: [190, 210, 175, 205, nil, nil, nil],
                 last: [210, 190, 200, 240, 260, 180, 150]),
            snap(45, nil, yesterday: nil, since: now.addingTimeInterval(-3 * 3600), week: 45, lastWeek: nil,
                 days: [nil, nil, nil, 45, nil, nil, nil], last: [nil, nil, nil, nil, nil, nil, nil]),
            snap(0, nil, yesterday: nil, week: 0, lastWeek: nil, days: [], last: [], on: false),
            snap(130, 150, yesterday: 245, week: 860, lastWeek: 985, days: [190, 210, 175, 130, nil, nil, nil],
                 last: [230, 200, 240, 245, 260, 180, 150], paused: true),
            snap(130, 150, yesterday: 245, week: 705, lastWeek: nil, days: [190, 210, 175, 130, nil, nil, nil],
                 last: [nil, nil, nil, nil, 260, 180, 150], partWeek: true),
            snap(95, nil, yesterday: 120, week: 215, lastWeek: nil, days: [nil, nil, 120, 95, nil, nil, nil],
                 last: [nil, nil, nil, nil, nil, nil, nil], partDay: true),
            snap(705, 90, yesterday: 245, week: 1290, lastWeek: 400, days: [190, 210, 185, 705, nil, nil, nil],
                 last: [100, 90, 120, 90, 160, 180, 150]),
        ]
    }

    /// WidgetKit's own margins and background, drawn by hand outside it.
    private func tile(_ e: BlocksEntry, _ family: WidgetFamily) -> some View {
        BlocksWidgetView(entry: e, family: family)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { WidgetBackground(c: WidgetPalette(e.theme)).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)) }
    }

    /// The demo's block names in the phone's language, as on Home (Korean store shots get 공부, 게임, …).
    private static func n(_ en: String, _ ko: String) -> String {
        Locale.preferredLanguages.first?.hasPrefix("ko") == true ? ko : en
    }

    static var samples: [BlocksEntry] {
        let now = SkyTime.clock      // the demo's clock (-skyTime for a sun or a moon)
        func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }
        let t = ArcTheme.current
        let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(86400)
        let games = WidgetRow(id: "g", name: n("Games", "게임"), kind: .limit, left: .minutesLeft(42), strict: false, used: 3,
                              resets: midnight)
        var shorts = WidgetRow(id: "s", name: n("Shorts", "쇼츠"), kind: .timeout, left: .breakIn(12), strict: false, used: 4)
        shorts.stretch = (20, 10)
        let study = WidgetRow(id: "t", name: n("Study", "공부"), kind: .schedule, left: .until(at(247)), strict: true, since: at(-180))
        let sleep = WidgetRow(id: "z", name: n("Sleep", "수면"), kind: .schedule, left: .startsAt(at(780)), strict: true)
        return [
            BlocksEntry(date: now, rows: [
                WidgetRow(id: "1", name: L("Block now"), kind: .blockNow, left: .until(at(23)), strict: true, since: at(-22)),
                study, WidgetRow(id: "3", name: n("Games", "게임"), kind: .limit, left: .minutesLeft(18), strict: false, used: 7), sleep,
            ], setUp: true, theme: t),
            BlocksEntry(date: now, rows: [
                WidgetRow(id: "1", name: n("Shorts", "쇼츠"), kind: .timeout, left: .until(at(6)), strict: false, since: at(-4)),
                WidgetRow(id: "2", name: n("Library", "도서관"), kind: .place, left: .untilYouLeave, strict: true),
                WidgetRow(id: "3", name: "Instagram", kind: .limit, left: .minutesLeft(9), strict: false, used: 8),
            ], setUp: true, theme: t),
            BlocksEntry(date: now, rows: [games, shorts, sleep], setUp: true, theme: t),
            BlocksEntry(date: now, rows: [study, shorts, games], setUp: true, theme: t),
            BlocksEntry(date: now, rows: [], setUp: true, theme: t),
            BlocksEntry(date: now, rows: [shorts, sleep], setUp: true, theme: t),
        ]
    }
}
#endif
