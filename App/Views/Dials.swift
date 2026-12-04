// The 1.3 dials (prototype v6): the Home screen's 24-hour ring, the schedule ring, the timer ring (one turn = 60 minutes)
// and the Lock in days ring, plus the small rings at the start of rows. A dial is dragged only from its handle or its
// colored arc; anywhere else a finger scrolls the screen. Every value a dial sets can also be typed and stepped (the
// screens around them do that).
import SwiftUI

/// Angles on the dials: degrees, 0 at the top, clockwise.
enum Dial {
    static func angle(_ p: CGPoint, around c: CGPoint) -> Double {
        let deg = atan2(p.y - c.y, p.x - c.x) * 180 / .pi + 90
        return (deg + 360).truncatingRemainder(dividingBy: 360)
    }

    static func point(_ deg: Double, radius r: CGFloat, around c: CGPoint) -> CGPoint {
        let a = (deg - 90) * .pi / 180
        return CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
    }

    /// A turn's difference folded into -180..<180 (a drag across 12 o'clock goes on, it doesn't jump back).
    static func wrap180(_ d: Double) -> Double {
        let x = (d + 180).truncatingRemainder(dividingBy: 360)
        return (x < 0 ? x + 360 : x) - 180
    }

    /// An arc from `deg` going `sweep` degrees clockwise.
    static func arc(around c: CGPoint, radius r: CGFloat, from deg: Double, sweep: Double) -> Path {
        var p = Path()
        guard sweep > 0.01 else { return p }
        p.addArc(center: c, radius: r, startAngle: .degrees(deg - 90), endAngle: .degrees(deg - 90 + min(sweep, 359.99)),
                 clockwise: false)
        return p
    }

    static func mod1440(_ m: Int) -> Int { ((m % 1440) + 1440) % 1440 }

    /// A touch alone changes nothing: a drag counts once the finger has moved this far (a tap's jitter stays under
    /// it) and turned the value half a step. Otherwise touching a ring would round an old 9:07 to 9:05, or 37
    /// minutes to 35 (the 2026-12-03 update check).
    static let touchSlop: CGFloat = 4
    static func movedEnough(_ v: DragGesture.Value) -> Bool {
        hypot(v.translation.width, v.translation.height) >= touchSlop
    }

    /// "12 AM", "6 AM", "12 PM", "6 PM" in the reader's clock style.
    static func hourLabel(_ hour: Int) -> String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("j")
        let d = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return f.string(from: d)
    }
}

/// A thick ring as a hit area: only touches on the ring itself (not its middle, not around it) reach a dial's drag.
private struct RingHit: Shape {
    let from: Double
    let sweep: Double
    let radius: CGFloat
    let width: CGFloat
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let full = sweep >= 359.9
        let arc = full ? Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
                       : Dial.arc(around: c, radius: radius, from: from, sweep: sweep)
        return arc.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

/// The white knob on a dial's ring. The start of a schedule has a dot in it, so the two ends can be told apart. In Sky
/// it's a glass bead with the ring's light in it.
struct DialKnob: View {
    var dot = false
    var color: Color = Palette.brass
    var body: some View {
        if Palette.isSky { GlassKnob(dot: dot, color: color) } else { plain }
    }

    private var plain: some View {
        ZStack {
            Circle().fill(Palette.ink)
            Circle().strokeBorder(Palette.night, lineWidth: 3)
            if dot { Circle().fill(Palette.night).frame(width: 8, height: 8) }
        }
        .frame(width: 28, height: 28)
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        .frame(width: 48, height: 48)
        .contentShape(Circle())
    }
}

/// Ticks for the hours and the four labels (12 AM, 6 AM, 12 PM, 6 PM) around a 24-hour ring.
private func drawHours(_ ctx: inout GraphicsContext, center c: CGPoint, radius r: CGFloat, scale k: CGFloat) {
    for h in 0..<24 where h % 6 != 0 {
        var p = Path()
        p.move(to: Dial.point(Double(h) * 15, radius: r + 13 * k, around: c))
        p.addLine(to: Dial.point(Double(h) * 15, radius: r + 17 * k, around: c))
        ctx.stroke(p, with: .color(Palette.isSky ? .white.opacity(0.42) : Palette.wash(0.22)),
                   style: StrokeStyle(lineWidth: Palette.isSky ? 1 : 1.5, lineCap: .round))
    }
    func labels(_ g: inout GraphicsContext) {
        for h in [0, 6, 12, 18] {
            let at = Dial.point(Double(h) * 15, radius: r + 31 * k, around: c)
            g.draw(Text(verbatim: Dial.hourLabel(h)).font(.system(size: 12 * max(k, 0.9), weight: Palette.isSky ? .semibold : .regular))
                    .foregroundColor(Palette.isSky ? Palette.ink : Palette.faint), at: at)
        }
    }
    if Palette.isSky {
        // Sky: white labels on the photo, with the soft shadow other words there have (in a layer of their own, so the
        // rings drawn after them get none)
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: SkyShadow.color.opacity(SkyShadow.strongGlow), radius: 12))
            l.addFilter(.shadow(color: SkyShadow.color.opacity(SkyShadow.strongGlow), radius: 6))
            l.addFilter(.shadow(color: SkyShadow.color.opacity(SkyShadow.strongGlow), radius: 3))
            l.addFilter(.shadow(color: SkyShadow.color.opacity(SkyShadow.edge), radius: 1.5, x: 0, y: 0.5))
            labels(&l)
        }
    } else {
        labels(&ctx)
    }
}

// MARK: - Home

/// Something drawn on the Home dial today.
struct DialArc: Identifiable {
    enum Ring { case outer, session, pause }
    enum Target: Hashable { case rule(UUID), session }
    let id: String
    var ring: Ring
    /// Minutes since midnight.
    var start: Double
    var length: Double
    var color: Color
    var target: Target
    /// What VoiceOver says for it ("Study: Weekdays, 9:00 AM to 5:00 PM").
    var label: String
}

/// Today on a 24-hour ring: the schedules' hours (with last night's tail), a running Block now and time-out breaks on
/// thin inner rings, and a dot for now. Tap an arc to open its block.
struct HomeDial<Center: View>: View {
    let arcs: [DialArc]
    /// Minutes since midnight.
    let now: Double
    /// What VoiceOver reads after the dial's name: the words in its middle ("Locked, Next unlock 10:36 AM").
    var status = ""
    let open: (DialArc.Target) -> Void
    @ViewBuilder let center: Center

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                if Palette.isSky && HoloStyle.current == .glass {
                    GlassRing(radius: geometry(s).r, width: geometry(s).w * 1.7)
                }
                Canvas { ctx, size in draw(&ctx, size: size) }
                center.frame(width: s * 0.52)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)      // the middle of a ring has a fixed space
            }
            .frame(width: s, height: s)
            .dialLens(s)
            .contentShape(Circle())
            .onTapGesture(coordinateSpace: .local) { p in tap(p, size: s) }
            .frame(width: g.size.width, height: g.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 330)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Today on a 24-hour dial"))
        .accessibilityValue(Text(verbatim: status))
        .accessibilityActions {
            ForEach(arcs) { a in Button(a.label) { open(a.target) } }
        }
    }

    private func geometry(_ s: CGFloat) -> (c: CGPoint, r: CGFloat, w: CGFloat, k: CGFloat) {
        // the prototype's viewBox: 328 wide, ring radius 100, stroke 18
        let k = s / 328
        return (CGPoint(x: s / 2, y: s / 2), 100 * k, 18 * k, k)
    }

    private func radius(_ ring: DialArc.Ring, _ r: CGFloat, _ k: CGFloat) -> CGFloat {
        switch ring { case .outer: r; case .session: r - 19 * k; case .pause: r - 28 * k }
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        let (c, r, w, k) = geometry(size.width)
        drawHours(&ctx, center: c, radius: r, scale: k)
        DialInk.track(&ctx, center: c, radius: r, width: w)
        for a in Palette.isSky ? Self.joinedAtMidnight(arcs) : arcs {
            let width = a.ring == .outer ? w : 6 * k
            DialInk.arc(&ctx, center: c, radius: radius(a.ring, r, k), from: a.start / 4, sweep: a.length / 4, color: a.color,
                        width: width, cap: a.ring == .outer ? .butt : .round)
        }
        let p = Dial.point(now / 4, radius: r, around: c)
        if Palette.isSky {
            Holo.now(&ctx, at: p, radius: 8 * k, day: SkyTime.shared.sunUp)
        } else {
            let dot = CGRect(x: p.x - 8 * k - 1.5, y: p.y - 8 * k - 1.5, width: 16 * k + 3, height: 16 * k + 3)
            ctx.fill(Path(ellipseIn: dot), with: .color(Palette.night))
            ctx.fill(Path(ellipseIn: dot.insetBy(dx: 3, dy: 3)), with: .color(Palette.ink))
        }
    }

    /// Sky: a schedule that runs past midnight is two arcs, tonight's part and last night's tail. Drawn as light, each
    /// would bloom on its own and leave a notch at 12 AM, so the two pieces that meet there are drawn as one.
    private static func joinedAtMidnight(_ arcs: [DialArc]) -> [DialArc] {
        var out: [DialArc] = []
        var used = Set<String>()
        for a in arcs where !used.contains(a.id) {
            var a = a
            if a.ring == .outer, a.start + a.length >= 1439.99,
               let tail = arcs.first(where: { $0.ring == .outer && $0.start < 0.01 && $0.target == a.target && $0.id != a.id && !used.contains($0.id) }) {
                a.length += tail.length
                used.insert(tail.id)
            }
            used.insert(a.id)
            out.append(a)
        }
        return out
    }

    private func tap(_ p: CGPoint, size s: CGFloat) {
        let (c, r, _, k) = geometry(s)
        let dist = hypot(p.x - c.x, p.y - c.y)
        let minute = Dial.angle(p, around: c) * 4
        func hit(_ a: DialArc) -> Bool {
            let off = (minute - a.start).truncatingRemainder(dividingBy: 1440)
            return (off < 0 ? off + 1440 : off) <= a.length
        }
        // the outer ring first (it's the thick one), then the thin inner rings
        for ring in [DialArc.Ring.outer, .session, .pause] {
            let tolerance = ring == .outer ? 22 * k : 7 * k
            guard abs(dist - radius(ring, r, k)) <= tolerance else { continue }
            if let a = arcs.first(where: { $0.ring == ring && hit($0) }) { open(a.target); return }
        }
    }
}

// MARK: - Schedule

/// A schedule's hours on a 24-hour ring: drag either knob, or drag the arc to move both ends. Steps of 5 minutes;
/// a window lasts 15 minutes to 22 hours (Core Limits).
struct ScheduleDial: View {
    @Binding var start: Int
    @Binding var end: Int
    var color: Color = Palette.brass
    var readOnly = false

    private enum Mode { case start, end, both, pick }
    private struct DragState {
        var mode: Mode
        var last: Double
        var acc: Double = 0
        var rawStart: Double
        var rawEnd: Double
        let length: Int
        /// Minutes turned since the finger came down, until the drag counts (`Dial.movedEnough`, half a step).
        var travel: Double = 0
        var counts = false
    }
    /// Drag steps, in minutes.
    private static let step = 5.0
    @State private var drag: DragState?
    private let space = "scheduleDial"
    private var length: Int { let l = Dial.mod1440(end - start); return l == 0 ? 1440 : l }

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            let k = s / 328, c = CGPoint(x: s / 2, y: s / 2), r = 100 * k, w = 18 * k
            ZStack {
                Canvas { ctx, _ in
                    drawHours(&ctx, center: c, radius: r, scale: k)
                    DialInk.track(&ctx, center: c, radius: r, width: w)
                    DialInk.arc(&ctx, center: c, radius: r, from: Double(start) / 4, sweep: Double(length) / 4, color: color, width: w)
                }
                VStack(spacing: 2) {
                    DurationNumber(minutes: length)
                    Text("locked each day").font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .accessibilityHidden(true)
                if !readOnly {
                    // the arc: moves both ends
                    Color.clear
                        .contentShape(RingHit(from: Double(start) / 4, sweep: Double(length) / 4, radius: r, width: w + 14))
                        .gesture(dragGesture(.both, center: c))
                        .accessibilityHidden(true)
                    knob(.start, at: Dial.point(Double(start) / 4, radius: r, around: c), center: c)
                    knob(.end, at: Dial.point(Double(end) / 4, radius: r, around: c), center: c)
                }
            }
            .frame(width: s, height: s)
            .dialLens(s)
            .coordinateSpace(.named(space))
            .frame(width: g.size.width, height: g.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 320)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: start / 15)
        .sensoryFeedback(.selection, trigger: end / 15)
    }

    private func knob(_ mode: Mode, at p: CGPoint, center c: CGPoint) -> some View {
        let isStart = mode == .start
        return DialKnob(dot: isStart, color: color)
            .position(p)
            .gesture(dragGesture(isStart ? .start : .end, center: c))
            .accessibilityElement()
            .accessibilityLabel(Text(isStart ? "Start time" : "End time"))
            .accessibilityValue(Text(verbatim: TimeOfDay(minutes: isStart ? start : end).text))
            .accessibilityAdjustableAction { dir in
                shift(isStart ? .start : .end, by: dir == .increment ? 5 : -5)
            }
    }

    private func dragGesture(_ mode: Mode, center c: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
            .onChanged { v in
                if drag == nil {
                    let close = min(Dial.mod1440(end - start), Dial.mod1440(start - end)) < 48
                    drag = DragState(mode: mode == .both ? .both : (close ? .pick : mode), last: Dial.angle(v.startLocation, around: c) * 4,
                                     rawStart: Double(start), rawEnd: Double(start + length), length: length)
                }
                move(to: Dial.angle(v.location, around: c) * 4, far: Dial.movedEnough(v))
            }
            .onEnded { _ in drag = nil }
    }

    /// The prototype's drag rules: the moving end keeps 15 minutes to 22 hours from the other, in 5-minute steps.
    /// Nothing moves until the drag counts: a touch keeps an old block's 9:07.
    private func move(to minute: Double, far: Bool) {
        guard var d = drag else { return }
        var delta = Dial.wrap180((minute - d.last) / 4) * 4
        d.last = minute
        if !d.counts {
            d.travel += delta
            guard far, abs(d.travel) >= Self.step / 2 else { drag = d; return }
            d.counts = true
            delta = d.travel
        }
        if d.mode == .pick {
            // both knobs under the finger: the first direction it moves picks one
            d.acc += delta
            guard abs(d.acc) >= 6 else { drag = d; return }
            d.mode = d.acc < 0 ? .start : .end
            delta = d.acc
        }
        let lo = Double(Limits.minimumWindowMinutes), hi = Double(Limits.maxWindowMinutes)
        switch d.mode {
        case .both:
            d.rawStart += delta
            let s = Int((d.rawStart / Self.step).rounded() * Self.step)
            start = Dial.mod1440(s)
            end = Dial.mod1440(s + d.length)
        case .start, .end, .pick:
            if d.mode == .start { d.rawStart = min(max(d.rawStart + delta, d.rawEnd - hi), d.rawEnd - lo) }
            else { d.rawEnd = min(max(d.rawEnd + delta, d.rawStart + lo), d.rawStart + hi) }
            var s = d.mode == .start ? (d.rawStart / Self.step).rounded() * Self.step : d.rawStart
            var e = d.mode == .end ? (d.rawEnd / Self.step).rounded() * Self.step : d.rawEnd
            if e - s < lo { if d.mode == .start { s = e - lo } else { e = s + lo } }
            if e - s > hi { if d.mode == .start { s = e - hi } else { e = s + hi } }
            start = Dial.mod1440(Int(s.rounded()))
            end = Dial.mod1440(Int(e.rounded()))
        }
        drag = d
    }

    /// −/+ and VoiceOver: one end moves, keeping 15 minutes to 22 hours.
    private func shift(_ mode: Mode, by delta: Int) {
        ScheduleShift.apply(start: &start, end: &end, moving: mode == .start, by: delta)
    }
}

/// Moving one end of a schedule by −/+ (or typing it): it keeps the window between 15 minutes and 22 hours.
enum ScheduleShift {
    static func apply(start: inout Int, end: inout Int, moving startEnd: Bool, by delta: Int) {
        let len = { let l = Dial.mod1440(end - start); return l == 0 ? 1440 : l }()
        var s = start, e = start + len
        let lo = Limits.minimumWindowMinutes, hi = Limits.maxWindowMinutes
        if startEnd { s = min(max(s + delta, e - hi), e - lo) } else { e = min(max(e + delta, s + lo), s + hi) }
        start = Dial.mod1440(s)
        end = Dial.mod1440(e)
    }
}

extension TimeOfDay {
    init(minutes: Int) {
        let m = Dial.mod1440(minutes)
        self.init(m / 60, m % 60)
    }
}

// MARK: - Timer

/// A length on a timer ring: one turn is 60 minutes, and a dot inside fills for every full hour (up to 12). Drag the
/// knob or the colored arc; the middle shows the number (the screen around it lets it be typed).
struct TimerDial<Center: View>: View {
    /// The ring's instrument (direction A): today's arc (lengths), a daily limit's meter of minute ticks, or Block now's
    /// stopwatch with its crown at 12.
    enum Face { case arc, meter, stopwatch }

    @Binding var value: Int
    let range: ClosedRange<Int>
    /// Drag steps (typing and −/+ have their own).
    let step: Int
    var color: Color = Palette.brass
    var face: Face = .arc
    var readOnly = false
    /// What VoiceOver calls it ("Daily time").
    let label: LocalizedStringKey
    @ViewBuilder let center: Center

    /// While a drag is under way: the finger's last angle, the unrounded value, and the minutes turned until the
    /// drag counts (`Dial.movedEnough`, half a step: a touch keeps a typed 37 minutes).
    @State private var drag: (last: Double, raw: Double, travel: Double, counts: Bool)?
    private let space = "timerDial"

    private var laps: Int { value > 0 ? (value - 1) / 60 : 0 }
    private var rest: Int { value - laps * 60 }

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            let k = s / 240, c = CGPoint(x: s / 2, y: s / 2), r = 88 * k, w = 16 * k
            // the canvas reaches past the dial's square: Block now's crown stands beyond the knob, with its light
            let room = face == .stopwatch ? 16 * k : 0
            ZStack {
                Canvas { ctx, _ in
                    let o = CGPoint(x: c.x + room, y: c.y + room)
                    for i in 0..<12 {
                        let p = Dial.point(Double(i) * 30, radius: 62 * k, around: o)
                        let done = i < laps
                        let d = (done ? 4 : 2.5) * k
                        DialInk.dot(&ctx, at: p, radius: d, color: done ? color : Palette.wash(0.14), lit: done)
                    }
                    switch face {
                    case .arc:
                        DialInk.track(&ctx, center: o, radius: r, width: w)
                        DialInk.arc(&ctx, center: o, radius: r, from: 0, sweep: Double(rest) * 6, color: color, width: w)
                    case .meter, .stopwatch:
                        let ink: RingPainter.Ink = Palette.isSky ? .light : .flat
                        var p = RingPainter(size: .dial, center: o, r: r, w: w, ink: ink, bloom: SkyTime.bloom)
                        p.flatTrack = Palette.wash(0.22)
                        let t = ArcTheme.current.colors
                        if face == .meter {
                            p.limit(&ctx, used: Double(rest) / 60, lit: true, colors: .of(t.kind(.limit), ink: ink))
                        } else {
                            p.blockNow(&ctx, left: Double(rest) / 60, colors: .of(t.accent, ink: ink))
                        }
                    }
                }
                .frame(width: s + 2 * room, height: s + 2 * room)
                .padding(-room)
                // VoiceOver: the ring is one adjustable element (swipe up or down to change it)
                .accessibilityElement()
                .accessibilityLabel(Text(label))
                .accessibilityValue(Text(verbatim: minutesText(value)))
                .accessibilityAdjustableAction { dir in
                    guard !readOnly else { return }
                    value = min(max(value + (dir == .increment ? step : -step), range.lowerBound), range.upperBound)
                }
                center.dynamicTypeSize(...DynamicTypeSize.xxLarge)
                if !readOnly {
                    Color.clear
                        .contentShape(RingHit(from: 0, sweep: Double(rest) * 6 + 4, radius: r, width: w + 14))
                        .gesture(dragGesture(center: c))
                        .accessibilityHidden(true)
                    DialKnob(color: color)
                        .position(Dial.point(Double(rest) * 6, radius: r, around: c))
                        .gesture(dragGesture(center: c))
                        .accessibilityHidden(true)
                }
            }
            .frame(width: s, height: s)
            .dialLens(s)
            .coordinateSpace(.named(space))
            .frame(width: g.size.width, height: g.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 250)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: value)
    }

    private func dragGesture(center c: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
            .onChanged { v in
                if drag == nil { drag = (Dial.angle(v.startLocation, around: c), Double(value), 0, false) }
                guard var d = drag else { return }
                let deg = Dial.angle(v.location, around: c)
                var delta = Dial.wrap180(deg - d.last) / 6
                d.last = deg
                if !d.counts {
                    d.travel += delta
                    guard Dial.movedEnough(v), abs(d.travel) >= Double(step) / 2 else { drag = d; return }
                    d.counts = true
                    delta = d.travel
                }
                d.raw = min(max(d.raw + delta, Double(range.lowerBound)), Double(range.upperBound))
                drag = d
                let snapped = Int((d.raw / Double(step)).rounded()) * step
                let v = min(max(snapped, range.lowerBound), range.upperBound)
                if v != value { value = v }
            }
            .onEnded { _ in drag = nil }
    }
}

// MARK: - Lock in days

/// 1 to 14 days as 14 segments; drag the knob or the filled part.
struct DaysDial<Center: View>: View {
    @Binding var days: Int
    var color: Color = Palette.brass
    @ViewBuilder let center: Center
    @State private var drag: (last: Double, raw: Double)?
    private let space = "daysDial"
    private let count = Limits.lockInDays.upperBound
    private var seg: Double { 360 / Double(count) }

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            let k = s / 240, c = CGPoint(x: s / 2, y: s / 2), r = 88 * k, w = 16 * k
            ZStack {
                Canvas { ctx, _ in
                    for i in 0..<count {
                        if i < days {
                            DialInk.arc(&ctx, center: c, radius: r, from: Double(i) * seg + 1.5, sweep: seg - 3, color: color, width: w)
                        } else {
                            DialInk.emptySegment(&ctx, center: c, radius: r, from: Double(i) * seg + 1.5, sweep: seg - 3, width: w)
                        }
                    }
                }
                .accessibilityElement()
                .accessibilityLabel(Text("Days"))
                .accessibilityValue(Text("\(days) days"))
                .accessibilityAdjustableAction { dir in
                    days = min(max(days + (dir == .increment ? 1 : -1), Limits.lockInDays.lowerBound), Limits.lockInDays.upperBound)
                }
                center.dynamicTypeSize(...DynamicTypeSize.xxLarge)
                Color.clear
                    .contentShape(RingHit(from: 0, sweep: Double(days) * seg + 4, radius: r, width: w + 14))
                    .gesture(dragGesture(center: c))
                    .accessibilityHidden(true)
                DialKnob(color: color)
                    .position(Dial.point(Double(days) * seg, radius: r, around: c))
                    .gesture(dragGesture(center: c))
                    .accessibilityHidden(true)
            }
            .frame(width: s, height: s)
            .dialLens(s)
            .coordinateSpace(.named(space))
            .frame(width: g.size.width, height: g.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 250)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: days)
    }

    private func dragGesture(center c: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
            .onChanged { v in
                if drag == nil { drag = (Dial.angle(v.startLocation, around: c), Double(days)) }
                guard var d = drag else { return }
                let deg = Dial.angle(v.location, around: c)
                d.raw = min(max(d.raw + Dial.wrap180(deg - d.last) / seg, 1), Double(count))
                d.last = deg
                drag = d
                let n = min(max(Int(d.raw.rounded()), Limits.lockInDays.lowerBound), Limits.lockInDays.upperBound)
                if n != days { days = n }
            }
            .onEnded { _ in drag = nil }
    }
}

// MARK: - Small rings at the start of rows

/// A 40-point ring for a row, one instrument per kind (direction A, Extensions/Widgets/RingFaces.swift): a schedule's
/// window of hours with the sun or moon for now, a daily limit's meter of ticks, a time-out's use line and break slot,
/// a place's dotted boundary, Block now's stopwatch with its crown.
struct MiniRing: View {
    enum Style {
        /// `now`: minutes since midnight, for the sun or moon on the ring (nil: none).
        case schedule(start: Int, length: Int, now: Double? = nil)
        /// `used` 0...1 (nil: not known yet).
        case limit(used: Double?)
        /// `progress` 0...1 of the use counted; `breakLeft` 0...1 of the break still to go (on a break).
        case timeout(use: Int, pause: Int, progress: Double = 0, breakLeft: Double? = nil)
        case place
        /// Block now: `left` 0...1 of its length.
        case session(left: Double)
    }
    let style: Style
    var size: CGFloat = 40
    /// The block is locking now: its ring is lit; otherwise etched.
    var lit = false

    var body: some View {
        // the canvas reaches past the ring's 40 points: Sky's light fades out instead of stopping at a square edge, and
        // Block now's crown stands above the ring
        let room: CGFloat = Palette.isSky ? size * 0.3 : size * 0.15
        Canvas { ctx, sz in
            let k = size / 40, c = CGPoint(x: sz.width / 2, y: sz.height / 2)
            let ink: RingPainter.Ink = Palette.isSky ? .light : .flat
            var p = RingPainter(size: .row, center: c, r: 15 * k, w: 5 * k, ink: ink)
            p.flatTrack = Palette.wash(0.22)
            p.flatInk = Palette.ink
            let t = ArcTheme.current.colors
            func colors(_ hex: UInt32) -> RingPainter.Colors { .of(hex, ink: ink) }
            switch style {
            case .schedule(let start, let length, let now):
                p.schedule(&ctx, start: start, length: length, now: now, lit: lit, day: SkyMix.at(SkyTime.clock, in: .current).sunUp,
                           colors: colors(t.kind(.schedule)), overnight: colors(t.accentDark))
            case .limit(let used):
                p.limit(&ctx, used: used ?? 0, lit: lit, colors: colors(t.kind(.limit)))
            case .timeout(let use, let pause, let progress, let breakLeft):
                p.timeout(&ctx, use: use, pause: pause, progress: progress, breakLeft: lit ? (breakLeft ?? 1) : nil,
                          colors: colors(t.kind(.timeout)))
            case .place:
                p.place(&ctx, there: lit, colors: colors(t.kind(.place)))
            case .session(let left):
                p.blockNow(&ctx, left: left, colors: colors(t.accent))
            }
        }
        .frame(width: size + 2 * room, height: size + 2 * room)
        .padding(-room)
        .accessibilityHidden(true)
    }
}
