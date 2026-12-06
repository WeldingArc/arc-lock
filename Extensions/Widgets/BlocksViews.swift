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

    init(row: WidgetRow?, date: Date, c: WidgetPalette) {
        self.row = row
        self.date = date
        self.c = c
    }
    private let size: CGFloat = 86

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                face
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

    // MARK: ring (direction A: one instrument per kind, Extensions/Widgets/RingFaces.swift)

    @Environment(\.widgetRenderingMode) private var mode

    /// The first row's ring. Tinted and clear Home Screens: white lines without glow (the system tints them).
    private var face: some View {
        let room: CGFloat = 14      // the light and Block now's crown reach past the 86 points
        return Canvas { ctx, sz in
            let ink: RingPainter.Ink = mode != .fullColor ? .mono : c.glass ? .light : .flat
            var p = RingPainter(size: .widget, center: CGPoint(x: sz.width / 2, y: sz.height / 2), r: 40, w: 6, ink: ink)
            p.flatTrack = c.ink.opacity(0.22)      // the theme's separator (white vanishes on Paper)
            p.flatInk = c.ink
            draw(&ctx, p, ink)
        }
        .frame(width: size + 2 * room, height: size + 2 * room)
        .padding(-room)
        .widgetAccentable()
    }

    /// The face by the row's kind first, so only Block now's own row can get the stopwatch (a place that ends after a
    /// time, or a running schedule whose start isn't known, used to fall through to it: ring QA 2026-12-05).
    private func draw(_ ctx: inout GraphicsContext, _ p: RingPainter, _ ink: RingPainter.Ink) {
        guard let row else { return }
        let t = c.colors
        func colors(_ hex: UInt32) -> RingPainter.Colors { .of(hex, ink: ink) }
        switch row.kind {
        case .schedule:
            // running: its window (from its start, or from now when the start isn't known) and the sun or moon; next up:
            // no ring
            guard case .until(let end) = row.left else { return }
            let since = row.since ?? date
            p.schedule(&ctx, start: minuteOfDay(since), length: max(1, Int(end.timeIntervalSince(since) / 60)),
                       now: Double(minuteOfDay(date)), lit: true, day: SkyMix.at(date, in: .current).sunUp,
                       colors: colors(t.kind(.schedule)), overnight: colors(t.accentDark))
        case .limit:
            if case .until = row.left {
                p.limit(&ctx, used: 1, lit: true, colors: colors(t.kind(.limit)))           // used up
            } else {
                p.limit(&ctx, used: Double(row.used) / 10, lit: false, colors: colors(t.kind(.limit)))
            }
        case .timeout:
            if case .until(let end) = row.left {
                // on a break: the slot fills with the break still to go
                let length = row.since.map { end.timeIntervalSince($0) } ?? 600
                let left = min(1, max(0, end.timeIntervalSince(date) / max(length, 60)))
                let pause = max(1, Int((length / 60).rounded()))
                p.timeout(&ctx, use: row.stretch?.use ?? pause * 2, pause: row.stretch?.rest ?? pause, progress: 1, breakLeft: left,
                          colors: colors(t.kind(.timeout)))
            } else {
                p.timeout(&ctx, use: row.stretch?.use ?? 20, pause: row.stretch?.rest ?? 10, progress: Double(row.used) / 10,
                          breakLeft: nil, colors: colors(t.kind(.timeout)))
            }
        case .place:
            // you're there, until you leave or for a set time after arriving
            switch row.left {
            case .untilYouLeave: p.place(&ctx, there: true, colors: colors(t.kind(.place)))
            // a set time: its countdown sits in the middle, so the boundary alone (no middle point under the numbers)
            case .until: p.place(&ctx, there: true, colors: colors(t.kind(.place)), middle: false)
            default: p.place(&ctx, there: false, colors: colors(t.kind(.place)))
            }
        case .blockNow:
            guard case .until(let end) = row.left else { return }
            let left = row.since.map { end > $0 ? end.timeIntervalSince(date) / end.timeIntervalSince($0) : 1 } ?? 1
            p.blockNow(&ctx, left: min(1, max(0, left)), colors: colors(t.accent))
        }
    }

    private func minuteOfDay(_ d: Date) -> Int {
        let p = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (p.hour ?? 0) * 60 + (p.minute ?? 0)
    }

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
            EmptyView()     // the ring's middle point is the place (direction A)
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
    return Fmt.whole(f.string(from: TimeInterval(max(0, minutes) * 60)) ?? "\(minutes) min")
}

/// The widget's own strings (Widgets.xcstrings), kept apart from the app's catalog.
func widgetText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Widgets") }

/// The chosen theme's colors, with one color per kind of block (as in the app: brass schedules and Block now, rose
/// daily limits, sage time-outs and places). Sky (Josh, 2026-12-04: "the widge doesnt have to be sky themed too. just
/// font or vibe match should be fine. dark frosted glass also fine"): no photo, but a dark frosted-glass background,
/// rings drawn as light and serif numbers, as in the app. Dusk, Midnight and Aurora (1.2.0) draw the same over their own
/// colors. The retired Navy, Graphite and Paper drew flat.
struct WidgetPalette {
    let night, track, ink, muted, accent, accentDark, sage, rose: Color
    /// A glass look (every look since 1.2.0): light rings, serif numbers, a frosted background.
    let glass: Bool
    /// What the background draws (`ArcTheme.widgetBackdrop`).
    let backdrop: LookBackdrop
    /// The theme's colors as values (the ring faces look up Sky's light for them).
    let colors: ThemeColors
    init(_ t: ThemeColors, glass: Bool = false, backdrop: LookBackdrop? = nil) {
        colors = t
        night = Color(rgb: t.night); track = Color(rgb: t.cardHi); ink = Color(rgb: t.ink); muted = Color(rgb: t.muted)
        accent = Color(rgb: t.accent); accentDark = Color(rgb: t.accentDark); sage = Color(rgb: t.sage)
        rose = Color(rgb: t.rose)
        self.glass = glass
        self.backdrop = backdrop ?? .flat(t.night)
    }

    init(_ theme: ArcTheme) { self.init(theme.colors, glass: theme.isGlass, backdrop: theme.widgetBackdrop) }

    /// A big number (a ring's middle, a countdown, minutes left, screen time): in the glass looks the app's serif (New
    /// York), light or regular, never thin; otherwise the system font at `weight`, as before.
    func number(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        glass ? .system(size: size, weight: size >= 22 ? .light : .regular, design: .serif) : .system(size: size, weight: weight)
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

/// The widget's background: dark frosted glass over the look's colors (Sky: a deep navy gradient), a faint soft
/// highlight and a thin light edge along the top. No images.
struct WidgetBackground: View {
    let c: WidgetPalette

    var body: some View {
        if c.glass {
            ZStack {
                LookBackdropView(backdrop: c.backdrop)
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

/// A ring's unfilled track: in the glass looks an etched hairline, otherwise the theme's track color at the ring's width.
struct WidgetTrack: View {
    let c: WidgetPalette
    let line: CGFloat

    var body: some View {
        if c.glass { Circle().stroke(Color.white.opacity(0.18), lineWidth: 1) } else { Circle().stroke(c.track, lineWidth: line) }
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

/// A look's colors drawn to fill the space (`LookBackdrop`): the app's screens (behind the glass) and the widgets.
/// Sky's photos are drawn by the app itself (App/Sky.swift); here `.photo` falls back to Sky's deep navy.
struct LookBackdropView: View {
    let backdrop: LookBackdrop

    var body: some View {
        switch backdrop {
        case .photo:
            Color(rgb: 0x0B1B31)
        case .flat(let hex):
            Color(rgb: hex)
        case .vertical(let hexes):
            LinearGradient(colors: hexes.map { Color(rgb: $0) }, startPoint: .top, endPoint: .bottom)
        case .mesh(let hexes):
            MeshGradient(width: 3, height: 3,
                         points: [[0, 0], [0.5, 0], [1, 0], [0, 0.45], [0.62, 0.4], [1, 0.55], [0, 1], [0.45, 1], [1, 1]],
                         colors: (0..<9).map { Color(rgb: hexes[$0 % max(hexes.count, 1)]) })
        }
    }
}
