// The Blocks widget's views, in the app's arc style: a schedule shows its hours on a 24-hour ring with a dot for now,
// Block now and a break show a ring that empties, a daily limit a rose ring that fills with use, a time-out a two-tone
// ring (sage for use, brass for the break to come), a place a dashed ring. Also built into the app (project.yml) for
// the Debug-only gallery (App/WidgetGallery.swift): outside WidgetKit `family` says which size and the gallery draws
// the background.
import SwiftUI
import WidgetKit

struct BlocksEntry: TimelineEntry {
    let date: Date
    let rows: [WidgetRow]
    /// False before setup, and before the first unlock after a restart (the shared state can't be read then).
    let setUp: Bool
    let theme: ArcTheme

    static func at(_ date: Date, state: ArcState) -> BlocksEntry {
        BlocksEntry(date: date, rows: state.isSetUp ? WidgetSummary.rows(state, now: date) : [], setUp: state.isSetUp,
                    theme: .current)
    }

    /// The widget gallery's preview.
    static var sample: BlocksEntry {
        let now = Date()
        return BlocksEntry(date: now, rows: [
            WidgetRow(id: "a", name: L("Block now"), kind: .blockNow, left: .until(now.addingTimeInterval(23 * 60)),
                      strict: true, since: now.addingTimeInterval(-22 * 60)),
            WidgetRow(id: "b", name: L("Schedule"), kind: .schedule, left: .until(now.addingTimeInterval(4 * 3600)),
                      strict: true),
            WidgetRow(id: "c", name: L("Daily limit"), kind: .limit, left: .minutesLeft(18), strict: false, used: 7),
        ], setUp: true, theme: .current)
    }
}

struct BlocksWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: BlocksEntry
    /// Set by the app's gallery (outside WidgetKit the environment always says small).
    var family: WidgetFamily? = nil
    private var c: WidgetPalette { WidgetPalette(entry.theme) }

    var body: some View {
        Group {
            if !entry.setUp {
                VStack(spacing: 8) {
                    Image(systemName: "lock").font(.system(size: 26, weight: .light)).foregroundStyle(c.accent)
                    widgetText("Open Arc Lock").font(.system(size: 13, weight: .medium)).foregroundStyle(c.ink)
                }
            } else if (family ?? environmentFamily) == .systemMedium, !entry.rows.isEmpty {
                medium
            } else {
                WidgetLead(row: entry.rows.first, date: entry.date, c: c)
            }
        }
        .containerBackground(for: .widget) { WidgetBackground(c: c) }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            WidgetLead(row: entry.rows.first, date: entry.date, c: c)
                .frame(maxWidth: 128)
            VStack(alignment: .leading, spacing: 0) {
                let rest = Array(entry.rows.dropFirst().prefix(3))
                if rest.isEmpty {
                    Spacer()
                    widgetText("Nothing else blocked").font(.system(size: 13)).foregroundStyle(c.muted)
                    Spacer()
                } else {
                    ForEach(Array(rest.enumerated()), id: \.element.id) { i, row in
                        if i > 0 { Rectangle().fill(c.track).frame(height: 0.5) }
                        WidgetRowLine(row: row, date: entry.date, c: c).frame(maxHeight: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// The first row as a small dial: its ring, the time or what's left inside, its name and one line below.
struct WidgetLead: View {
    let row: WidgetRow?
    let date: Date
    let c: WidgetPalette
    private let size: CGFloat = 86
    private let line: CGFloat = 6

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                WidgetTrack(c: c, line: line)
                ring
                center.padding(12)
            }
            .frame(width: size, height: size)
            VStack(spacing: 1) {
                Text(row?.name ?? L("Blocks")).font(.system(size: 13, weight: .medium)).foregroundStyle(c.ink)
                detail.font(.system(size: 11)).foregroundStyle(c.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        .multilineTextAlignment(.center)
    }

    // MARK: ring

    @ViewBuilder private var ring: some View {
        if let row {
            switch row.left {
            case .until(let end) where row.kind == .schedule && row.since != nil:
                dayArc(from: row.since!, to: end, color: crossesMidnight(row.since!, end) ? c.accentDark : c.accent)
                nowDot
            case .until(let end):
                if let since = row.since, end > since {
                    arc(0, CGFloat(min(1, max(0, end.timeIntervalSince(date) / end.timeIntervalSince(since)))),
                        color: c.kind(row.kind, blocking: true))
                }
            case .untilYouLeave:
                if c.sky {
                    WidgetLight(shape: Circle(), color: c.sage, line: line - 2, dash: [2, 7])
                } else {
                    Circle().stroke(c.sage, style: StrokeStyle(lineWidth: line - 2, lineCap: .round, dash: [2, 7]))
                        .widgetAccentable()
                }
            case .minutesLeft:
                arc(0, CGFloat(row.used) / 10, color: c.rose)
            case .breakIn:
                let split = row.stretch.map { CGFloat($0.use) / CGFloat(max(1, $0.use + $0.rest)) } ?? 1
                arc(0, split - 0.015, color: c.sage.opacity(0.28), lit: false)
                arc(0, (split - 0.015) * CGFloat(row.used) / 10, color: c.sage)
                if split < 1 { arc(split + 0.015, 0.985, color: c.accent.opacity(0.45), lit: false) }
            case .startsAt:
                EmptyView()
            }
        }
    }

    /// `lit`: false for the faint parts (a time-out's use still to come, its break), etched in Sky rather than lit.
    @ViewBuilder private func arc(_ from: CGFloat, _ to: CGFloat, color: Color, lit: Bool = true) -> some View {
        let part = Circle().trim(from: max(0, from), to: max(max(0, from), min(1, to)))
        if c.sky && lit {
            WidgetLight(shape: part, color: color, line: line).rotationEffect(.degrees(-90))
        } else if c.sky {
            part.stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round)).rotationEffect(.degrees(-90)).widgetAccentable()
        } else {
            part.stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
    }

    /// A window on a 24-hour ring, midnight at the top.
    @ViewBuilder private func dayArc(from start: Date, to end: Date, color: Color) -> some View {
        let a = dayFraction(start), b = dayFraction(end)
        if b >= a {
            arc(a, b, color: color)
        } else {
            arc(a, 1, color: color)
            arc(0, b, color: color)
        }
    }

    private var nowDot: some View {
        let angle = Angle.degrees(dayFraction(date) * 360 - 90)
        let r = c.sky ? size / 2 : (size - line) / 2      // Sky: on the hairline's middle
        return Circle().fill(c.ink).frame(width: line + 3, height: line + 3)
            .offset(x: r * CGFloat(cos(angle.radians)), y: r * CGFloat(sin(angle.radians)))
    }

    private func dayFraction(_ d: Date) -> Double {
        let p = Calendar.current.dateComponents([.hour, .minute], from: d)
        return Double((p.hour ?? 0) * 60 + (p.minute ?? 0)) / 1440
    }

    private func crossesMidnight(_ a: Date, _ b: Date) -> Bool { !Calendar.current.isDate(a, inSameDayAs: b) }

    // MARK: text

    @ViewBuilder private var center: some View {
        switch row?.left {
        case .until(let end) where end.timeIntervalSince(date) <= WidgetSummary.countdownWindow:
            Text(timerInterval: date...end, countsDown: true)
                .font(c.number(22, .thin)).monospacedDigit()
                .foregroundStyle(c.ink).minimumScaleFactor(0.6).lineLimit(1)
        case .until(let end):
            Text(end, style: .time)
                .font(c.number(17, .light)).foregroundStyle(c.ink).minimumScaleFactor(0.6).lineLimit(1)
        case .startsAt(let at):
            Text(at, style: .time)
                .font(c.number(17, .light)).foregroundStyle(c.muted).minimumScaleFactor(0.6).lineLimit(1)
        case .untilYouLeave:
            Image(systemName: "mappin.and.ellipse").font(.system(size: 22, weight: .light)).foregroundStyle(c.sage)
        case .minutesLeft(let n):
            number(n, unit: "min left")
        case .breakIn(let n):
            number(n, unit: "min to break")
        case nil:
            Image(systemName: "lock.open").font(.system(size: 22, weight: .light)).foregroundStyle(c.muted)
        }
    }

    private func number(_ n: Int, unit: LocalizedStringKey) -> some View {
        VStack(spacing: 0) {
            Text(n, format: .number).font(c.number(30, .thin)).monospacedDigit().foregroundStyle(c.ink)
            widgetText(unit).font(.system(size: 9)).foregroundStyle(c.muted).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder private var detail: some View {
        switch row?.left {
        case .until(let end) where end.timeIntervalSince(date) <= WidgetSummary.countdownWindow:
            widgetText("until \(Text(end, style: .time))")
        case .until:
            widgetText("Locked")
        case .untilYouLeave:
            widgetText("until you leave")
        case .minutesLeft(let n):
            if let resets = row?.resets { widgetText("resets \(Text(resets, style: .time))") }
            else { widgetText("about \(widgetMinutes(n)) left") }
        case .breakIn(let n):
            if let rest = row?.stretch?.rest { widgetText("then a \(widgetMinutes(rest)) break") }
            else { widgetText("break in about \(widgetMinutes(n))") }
        case .startsAt:
            widgetText("Next up")
        case nil:
            widgetText("Nothing blocked now")
        }
    }
}

/// One more row in the medium widget: its kind, its name, and what's left.
struct WidgetRowLine: View {
    let row: WidgetRow
    let date: Date
    let c: WidgetPalette

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 12))
                .foregroundStyle(row.isBlocking || row.used > 0 ? c.kind(row.kind, blocking: row.isBlocking) : c.muted)
                .frame(width: 16).widgetAccentable()
            Text(row.name).font(.system(size: 13, weight: .medium)).foregroundStyle(c.ink).lineLimit(1)
            Spacer(minLength: 4)
            value.font(.system(size: 12)).monospacedDigit().foregroundStyle(c.muted).lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var icon: String {
        switch row.kind {
        case .blockNow, .schedule: "lock.fill"
        case .limit: "hourglass"
        case .timeout: "cup.and.saucer.fill"
        case .place: "mappin.and.ellipse"
        }
    }

    @ViewBuilder private var value: some View {
        switch row.left {
        case .until(let end) where end.timeIntervalSince(date) <= WidgetSummary.countdownWindow:
            Text(timerInterval: date...end, countsDown: true).multilineTextAlignment(.trailing).frame(maxWidth: 64)
        case .until(let end):
            widgetText("until \(Text(end, style: .time))")
        case .untilYouLeave:
            widgetText("until you leave")
        case .minutesLeft(let n):
            widgetText("about \(widgetMinutes(n)) left")
        case .breakIn(let n):
            widgetText("break in about \(widgetMinutes(n))")
        case .startsAt(let at):
            widgetText("starts \(Text(at, style: .time))")
        }
    }
}

/// "15 min", "1 hr 30 min" in the reader's language.
func widgetMinutes(_ minutes: Int) -> String {
    let f = DateComponentsFormatter()
    f.allowedUnits = minutes >= 60 ? [.hour, .minute] : [.minute]
    f.unitsStyle = .short
    f.zeroFormattingBehavior = .dropAll
    return f.string(from: TimeInterval(max(0, minutes) * 60)) ?? "\(minutes) min"
}

/// The widget's own strings (Widgets.xcstrings), kept apart from the app's catalog.
func widgetText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Widgets") }

/// The chosen theme's colors, with one color per kind of block (as in the app: brass schedules and Block now, rose
/// daily limits, sage time-outs and places). Sky (Josh, 2026-12-04: "the widge doesnt have to be sky themed too. just
/// font or vibe match should be fine. dark frosted glass also fine"): no photo, but a dark frosted-glass background,
/// rings drawn as light and serif numbers, as in the app. Navy, Graphite and Paper draw exactly as before.
struct WidgetPalette {
    let night, track, ink, muted, accent, accentDark, sage, rose: Color
    /// The Sky look.
    let sky: Bool
    init(_ t: ThemeColors, sky: Bool = false) {
        night = Color(rgb: t.night); track = Color(rgb: t.cardHi); ink = Color(rgb: t.ink); muted = Color(rgb: t.muted)
        accent = Color(rgb: t.accent); accentDark = Color(rgb: t.accentDark); sage = Color(rgb: t.sage)
        rose = Color(rgb: t.rose)
        self.sky = sky
    }

    init(_ theme: ArcTheme) { self.init(theme.colors, sky: theme.isSky) }

    /// A big number (a ring's middle, a countdown, minutes left, screen time): in Sky the app's serif (New York), light
    /// or regular, never thin; otherwise the system font at `weight`, as before.
    func number(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        sky ? .system(size: size, weight: size >= 22 ? .light : .regular, design: .serif) : .system(size: size, weight: weight)
    }

    func kind(_ kind: WidgetRow.Kind, blocking: Bool) -> Color {
        switch kind {
        case .blockNow, .schedule: accent
        case .limit: rose
        case .timeout: blocking ? accent : sage
        case .place: sage
        }
    }
}

/// The widget's background: the theme's night color; in Sky dark frosted glass (a deep navy gradient, a faint soft
/// highlight, a thin light edge along the top). No images.
struct WidgetBackground: View {
    let c: WidgetPalette

    var body: some View {
        if c.sky {
            ZStack {
                LinearGradient(colors: [Color(rgb: 0x0B1B31), Color(rgb: 0x16304F)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color.white.opacity(0.07), Color.white.opacity(0)], center: UnitPoint(x: 0.2, y: 0),
                               startRadius: 0, endRadius: 220)
                LinearGradient(stops: [.init(color: Color.white.opacity(0.12), location: 0), .init(color: Color.white.opacity(0), location: 0.016)],
                               startPoint: .top, endPoint: .bottom)
            }
        } else {
            c.night
        }
    }
}

/// A ring's unfilled track: in Sky an etched hairline, otherwise the theme's track color at the ring's width.
struct WidgetTrack: View {
    let c: WidgetPalette
    let line: CGFloat

    var body: some View {
        if c.sky { Circle().stroke(Color.white.opacity(0.18), lineWidth: 1) } else { Circle().stroke(c.track, lineWidth: line) }
    }
}

/// A line of light (Sky): the block's color with a soft glow in the same color and a thin white core. The glow only in
/// full color; the tinted and clear Home Screen modes draw the line alone (the system drops the background there).
struct WidgetLight<S: Shape>: View {
    let shape: S
    let color: Color
    let line: CGFloat
    var dash: [CGFloat] = []
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let glow = mode == .fullColor
        ZStack {
            shape.stroke(color, style: StrokeStyle(lineWidth: line * 0.75, lineCap: .round, dash: dash))
                .shadow(color: glow ? color.opacity(0.85) : .clear, radius: glow ? 4 : 0)
            shape.stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: max(1, line * 0.18), lineCap: .round, dash: dash))
        }
        .widgetAccentable()
    }
}

private extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255, opacity: 1)
    }
}
