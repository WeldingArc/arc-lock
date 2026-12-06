#if DEBUG
import SwiftUI
import WidgetKit

/// Debug builds only: every kind of block's ring in every state, at row, widget and dial size, to check that each kind
/// reads right in every state (direction A, ring QA 2026-12-05). The release gate can reuse it.
///   -demo YES -shot rings (rows) | rings2 (widgets) | rings3 (dials)
///   with -theme sky|navy|graphite|paper, -skyTime HH:MM (the sun or the moon), -widgetMode accented (tinted widgets)
struct RingsPage: View {
    let page: Int

    static var page: Int? {
        switch Demo.shot {
        case "rings": 1
        case "rings2": 2
        case "rings3": 3
        default: nil
        }
    }

    init(page: Int) {
        self.page = page
        // the demo's theme (AppModel applies it for the other screens; this page stands in for them)
        if let t = UserDefaults.standard.string(forKey: "theme").flatMap(ArcTheme.init(rawValue:)) { ArcTheme.current = t }
    }

    private var now: Date { SkyTime.clock }

    var body: some View {
        ZStack {
            if Palette.isGlass { SkyBackground() } else { Palette.night.ignoresSafeArea() }
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: title).font(.p(17, .semibold, .headline)).foregroundStyle(Palette.ink).onSky()
                switch page {
                case 1: rows
                case 2: widgets
                default: dials
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
        }
        .environment(\.widgetRenderingMode, WidgetGallery.renderingMode)
    }

    private var title: String {
        let theme = ArcTheme.current.rawValue.capitalized
        switch page {
        case 1: return "Rings: rows, 40 pt (\(theme))"
        case 2: return "Rings: widgets, 86 pt (\(theme))"
        default: return "Rings: dials (\(theme))"
        }
    }

    // MARK: rows

    private var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            line("Schedule", [
                ("idle", .schedule(start: 540, length: 480, now: 420), false),
                ("lit", .schedule(start: 540, length: 480, now: 750), true),
                ("overnight", .schedule(start: 1380, length: 480, now: 1200), false),
                ("overnight, lit", .schedule(start: 1380, length: 480, now: 120), true),
            ])
            line("Daily limit", [
                ("not used", .limit(used: 0), false),
                ("counting", .limit(used: 0.58), false),
                ("used up", .limit(used: 1), true),
            ])
            line("Time-out", [
                ("counting", .timeout(use: 20, pause: 10, progress: 0.6), false),
                ("on a break", .timeout(use: 20, pause: 10, progress: 1, breakLeft: 0.6), true),
                ("break ending", .timeout(use: 20, pause: 10, progress: 1, breakLeft: 0.1), true),
            ])
            line("Place", [("away", .place, false), ("there", .place, true)])
            line("Block now", [("running", .session(left: 0.6), true), ("near the end", .session(left: 0.08), true)])
        }
    }

    private func line(_ name: String, _ cells: [(String, MiniRing.Style, Bool)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: name).font(.p(13, .semibold, .footnote)).foregroundStyle(Palette.muted)
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                    VStack(spacing: 6) {
                        MiniRing(style: cell.1, lit: cell.2)
                        Text(verbatim: cell.0).font(.p(11, .regular, .caption)).foregroundStyle(Palette.muted)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(width: 80)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { card(18) }
    }

    @ViewBuilder private func card(_ radius: CGFloat) -> some View {
        if Palette.isGlass {
            Color.clear.glassSurface(RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Palette.card)
        }
    }

    // MARK: widgets

    private var widgets: some View {
        let c = WidgetPalette(ArcTheme.current)
        func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }
        let eleven = Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: now) ?? now      // 11 PM to 7 AM
        var counting = WidgetRow(id: "t1", name: "Shorts", kind: .timeout, left: .breakIn(12), strict: false, used: 4)
        counting.stretch = (20, 10)
        let cells: [(String, WidgetRow)] = [
            ("schedule", WidgetRow(id: "s1", name: "Study", kind: .schedule, left: .until(at(240)), strict: true, since: at(-180))),
            ("schedule, no start", WidgetRow(id: "s2", name: "Study", kind: .schedule, left: .until(at(240)), strict: true)),
            ("overnight", WidgetRow(id: "s3", name: "Sleep", kind: .schedule, left: .until(eleven.addingTimeInterval(8 * 3600)), strict: true,
                                    since: eleven)),
            ("limit counting", WidgetRow(id: "l1", name: "Games", kind: .limit, left: .minutesLeft(18), strict: false, used: 6)),
            ("limit used up", WidgetRow(id: "l2", name: "Games", kind: .limit, left: .until(at(300)), strict: false)),
            ("time-out counting", counting),
            ("on a break", WidgetRow(id: "t2", name: "Shorts", kind: .timeout, left: .until(at(6)), strict: false, since: at(-4))),
            ("place, there", WidgetRow(id: "p1", name: "Library", kind: .place, left: .untilYouLeave, strict: true)),
            ("place, set time", WidgetRow(id: "p2", name: "Library", kind: .place, left: .until(at(30)), strict: true, since: at(-15))),
            ("Block now", WidgetRow(id: "b1", name: "Block now", kind: .blockNow, left: .until(at(23)), strict: true, since: at(-22))),
            ("Block now, ending", WidgetRow(id: "b2", name: "Block now", kind: .blockNow, left: .until(at(2)), strict: true, since: at(-58))),
        ]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                VStack(spacing: 3) {
                    WidgetLead(row: cell.1, date: now, c: c)
                    Text(verbatim: cell.0).font(.system(size: 9.5)).foregroundStyle(c.muted).lineLimit(1).minimumScaleFactor(0.7)
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background { WidgetBackground(c: c).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)) }
            }
        }
    }

    // MARK: dials

    private var dials: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                dial("Daily limit, 30 min") {
                    TimerDial(value: .constant(30), range: Limits.limitMinutes, step: 5, color: Palette.kind(.limit), face: .meter,
                              label: "Daily time") { number("30", "min") }
                }
                dial("Time-out, 20+10") { timeoutRing }
            }
            HStack(spacing: 10) {
                dial("Block now, 1 hr") { stopwatch(60, "1", "hr") }
                dial("Block now, 2 hr") { stopwatch(120, "2", "hr") }
            }
            HStack(spacing: 10) {
                dial("Block now, 25 min") { stopwatch(25, "25", "min") }
                dial("Place map circle") { placeCircle }
            }
        }
    }

    private func dial<Content: View>(_ name: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 4) {
            content().frame(height: 176)
            Text(verbatim: name).font(.p(11, .regular, .caption)).foregroundStyle(Palette.muted).onSky()
        }
        .frame(maxWidth: .infinity)
    }

    private func stopwatch(_ minutes: Int, _ big: String, _ unit: String) -> some View {
        TimerDial(value: .constant(minutes), range: Limits.sessionMinutes, step: 15, color: Palette.brass, face: .stopwatch,
                  label: "Block now length") { number(big, unit) }
    }

    private func number(_ big: String, _ unit: String) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: big).font(.display(30, NumberSize.dial.weight, .largeTitle)).foregroundStyle(Palette.ink).onSky(strong: true)
            Text(verbatim: unit).font(.p(12, .regular, .footnote)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
        }
    }

    /// The time-out editor's ring (RuleEditor's own drawing).
    private var timeoutRing: some View {
        let room: CGFloat = Palette.isGlass ? 24 : 0
        return ZStack {
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2), r = size.width / 2 - 10 - room
                let ink: RingPainter.Ink = Palette.isGlass ? .light : .flat
                var p = RingPainter(size: .dial, center: c, r: r, w: 16, ink: ink, bloom: SkyTime.bloom)
                p.flatTrack = Palette.wash(0.22)
                p.timeout(&ctx, use: 20, pause: 10, progress: 0, breakLeft: nil,
                          colors: .of(ArcTheme.current.colors.kind(.timeout), ink: ink))
            }
            .padding(-room)
            number("20+10", "min")
        }
        .frame(width: 170, height: 170)
    }

    /// The place editor's circle on a map stand-in (its dotted boundary over the map, in every theme).
    private var placeCircle: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.isGlass ? Color(hex: 0x141E2C) : Palette.card)
            PlaceGlow(pin: CGPoint(x: 85, y: 85), edge: CGPoint(x: 150, y: 85), color: Palette.kind(.place))
        }
        .frame(width: 170, height: 170)
    }
}
#endif
