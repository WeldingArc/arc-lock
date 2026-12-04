// The rings of the five kinds of block, direction A "Instruments" (Josh, 2026-12-04: "option A", answering "find a new
// way to show different limits like schdule, daily limits using the circles. rn they dont look that distinct"). Each
// kind gets the face of an instrument, so the five read apart by shape alone, in grey and at row size:
// - schedule: a window of clock time, with the sun or the moon for now;
// - daily limit: a meter of ticks (12 on a row, 30 on a widget, 60 on the editor's dial);
// - time-out: a thin line for the use, then an outlined slot for the break that fills with light on a break;
// - place: a dotted boundary with a point in the middle;
// - Block now: a stopwatch, its time running back to a crown at 12.
// Geometry and ink from the design thread's spec (side-session notes: ring-language-spec.md, ring-core.js). Angles in
// degrees, 0 at the top, clockwise. In the app (Home rows, New block, the editors' dials) and the widgets (both targets
// compile this file).
import SwiftUI

struct RingPainter {
    /// Which ring: the numbers differ per size, not just the scale.
    enum Size { case row, widget, dial }

    /// How lines are drawn: as light (Sky: a soft glow, a bright line and a hot core, added to what's behind), flat
    /// (the other themes: plain strokes in the kind's color), or mono (tinted and clear Home Screen widgets, the grey
    /// check: white lines, no glow).
    enum Ink { case light, flat, mono }

    /// One kind's colors: `pale` for etched lines and outlines, `vivid` for the line of light, `core` for its middle.
    struct Colors {
        var pale: Color
        var vivid: Color
        var core: Color

        /// A kind's color in the theme: Sky's pale text colors with their light (the design thread's values), or the
        /// theme's color for every part.
        static func of(_ hex: UInt32, ink: Ink) -> Colors {
            if ink == .mono { return Colors(pale: .white, vivid: .white, core: .white) }
            if ink == .light, let sky = skyLight[hex] { return Colors(pale: rgb(hex), vivid: rgb(sky.vivid), core: rgb(sky.core)) }
            return Colors(pale: rgb(hex), vivid: rgb(hex), core: rgb(hex))
        }

        /// Sky's kind colors (pale) → their light: gold, amber (overnight), rose, aqua, the paler gold.
        private static let skyLight: [UInt32: (vivid: UInt32, core: UInt32)] = [
            0xFFD69A: (0xFFBD5D, 0xFFEBCE), 0xF5AE70: (0xFF9D47, 0xFFE2C8), 0xFFD0D9: (0xFF8CA2, 0xFFDDE4),
            0xA8F5E2: (0x7FFFDF, 0xD8FFF5), 0xFFE9C9: (0xFFD7A0, 0xFFF5E6),
        ]
    }

    let size: Size
    let center: CGPoint
    /// The ring's radius and band width (rows 15 / 5 at 40 pt, widgets 40 / 6 at 86 pt, dials the app's own).
    let r: CGFloat
    let w: CGFloat
    let ink: Ink
    /// A dial's glow by day (SkyTime.bloom); 1 elsewhere.
    var bloom: Double = 1
    /// Flat themes: the hairline track's and unused ticks' color (the theme's own separator, not white: white vanishes
    /// on Paper), and the now mark's.
    var flatTrack: Color = Color.white.opacity(0.22)
    var flatInk: Color = .white

    // MARK: numbers (ring-core.js: row 36 pt, widget 86 pt, dial 280 pt, scaled by the ring's own size)

    private var k: CGFloat {
        switch size {
        case .row: r / 13.5
        case .widget: r / 40
        case .dial: w / 16
        }
    }

    private func pick(_ row: CGFloat, _ widget: CGFloat, _ dial: CGFloat) -> CGFloat {
        (size == .row ? row : size == .widget ? widget : dial) * k
    }

    private var line: CGFloat { pick(2.0, 3.0, 6.7) }
    private var core: CGFloat { pick(1.1, 1.15, 2.1) }
    private var glowW: CGFloat { pick(3.4, 5, 15.2) }
    private var glowB: CGFloat { pick(1.1, 2.4, 6.5) }
    /// Rows don't glow (light is the line and its core there); dials glow less by day.
    private var glowO: Double { size == .row ? 0 : size == .widget ? 0.7 : 0.42 * bloom }
    private var etch: CGFloat { pick(1.35, 1.6, 2.2) }
    private var track: CGFloat { pick(0.75, 1, 1) }
    private var trackO: Double { size == .widget ? 0.22 : 0.26 }
    private var gap: CGFloat { pick(2.8, 3.8, 5.5) }

    // MARK: geometry

    static func point(_ deg: Double, _ radius: CGFloat, _ c: CGPoint) -> CGPoint {
        let a = (deg - 90) * .pi / 180
        return CGPoint(x: c.x + radius * cos(a), y: c.y + radius * sin(a))
    }

    private func pt(_ deg: Double, _ radius: CGFloat) -> CGPoint { Self.point(deg, radius, center) }

    private func circle(_ radius: CGFloat, at p: CGPoint? = nil) -> Path {
        let o = p ?? center
        return Path(ellipseIn: CGRect(x: o.x - radius, y: o.y - radius, width: 2 * radius, height: 2 * radius))
    }

    /// An arc from `a0` to `a1` degrees, clockwise.
    private func arc(_ radius: CGFloat, _ a0: Double, _ a1: Double) -> Path {
        var p = Path()
        let sweep = a1 - a0
        guard sweep > 0.05 else { return p }
        if sweep >= 359.95 { return circle(radius) }
        p.addArc(center: center, radius: radius, startAngle: .degrees(a0 - 90), endAngle: .degrees(a1 - 90), clockwise: false)
        return p
    }

    /// Short radial strokes from `ra` to `rb` at each angle.
    private func ticks(_ ra: CGFloat, _ rb: CGFloat, _ angles: [Double]) -> Path {
        var p = Path()
        for a in angles {
            p.move(to: pt(a, ra))
            p.addLine(to: pt(a, rb))
        }
        return p
    }

    /// The outline of the band from `a0` to `a1`: outer arc, a radial end, inner arc back, the other end.
    private func slot(_ a0: Double, _ a1: Double) -> Path {
        var p = Path()
        guard a1 - a0 > 0.05 else { return p }
        let ro = r + w / 2, ri = r - w / 2
        p.addArc(center: center, radius: ro, startAngle: .degrees(a0 - 90), endAngle: .degrees(a1 - 90), clockwise: false)
        p.addLine(to: pt(a1, ri))
        p.addArc(center: center, radius: ri, startAngle: .degrees(a1 - 90), endAngle: .degrees(a0 - 90), clockwise: true)
        p.closeSubpath()
        return p
    }

    // MARK: ink

    /// A line of light. Flat: the kind's color; mono: white; light: glow (not on rows), line and core, added up.
    private func light(_ ctx: inout GraphicsContext, _ path: Path, _ col: Colors, cap: CGLineCap = .round, dash: [CGFloat] = [],
                       glowWidth: CGFloat? = nil, glowBlur: CGFloat? = nil, lineWidth: CGFloat? = nil, coreWidth: CGFloat? = nil,
                       strength: Double = 1) {
        let lw = lineWidth ?? line
        switch ink {
        case .flat:
            ctx.stroke(path, with: .color(col.vivid.opacity(strength)), style: StrokeStyle(lineWidth: lw, lineCap: cap, dash: dash))
        case .mono:
            ctx.stroke(path, with: .color(Color.white.opacity(0.95 * strength)), style: StrokeStyle(lineWidth: lw, lineCap: cap, dash: dash))
        case .light:
            let gw = glowWidth ?? glowW, gb = glowBlur ?? glowB, cw = max(0.85, coreWidth ?? core), go = glowO
            let dial = size == .dial
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                if go > 0 {
                    l.drawLayer { b in
                        b.opacity = go * strength
                        b.addFilter(.blur(radius: gb))
                        b.stroke(path, with: .color(col.vivid), style: StrokeStyle(lineWidth: gw, lineCap: cap, dash: dash))
                    }
                }
                l.drawLayer { b in
                    b.opacity = 0.92 * strength
                    if dial { b.addFilter(.blur(radius: 0.35)) }
                    b.stroke(path, with: .color(col.vivid), style: StrokeStyle(lineWidth: lw, lineCap: cap, dash: dash))
                }
                l.drawLayer { b in
                    b.opacity = 0.95 * strength
                    b.stroke(path, with: .color(col.core), style: StrokeStyle(lineWidth: cw, lineCap: cap, dash: dash))
                }
            }
        }
    }

    /// A line that isn't locking: the pale color, thinner, no glow.
    private func etched(_ ctx: inout GraphicsContext, _ path: Path, _ col: Colors, width: CGFloat? = nil, opacity: Double = 0.85,
                        cap: CGLineCap = .round, dash: [CGFloat] = []) {
        let color = ink == .mono ? Color.white : col.pale
        // flat: paler than lit but at least 3:1 on every theme's background and cards (0.76 is Paper's floor, 0.78 Navy's)
        let o = ink == .flat ? min(opacity, 0.8) : opacity
        ctx.stroke(path, with: .color(color.opacity(o)), style: StrokeStyle(lineWidth: width ?? etch, lineCap: cap, dash: dash))
    }

    /// The unfilled track: a white hairline (flat themes: their track color).
    private func hair(_ ctx: inout GraphicsContext, _ path: Path, width: CGFloat? = nil, opacity: Double? = nil, cap: CGLineCap = .round) {
        let color = ink == .flat ? flatTrack : Color.white.opacity(opacity ?? trackO)
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width ?? track, lineCap: cap))
    }

    /// A point of light (a place's middle when you're there).
    private func star(_ ctx: inout GraphicsContext, at p: CGPoint, radius d: CGFloat, _ col: Colors) {
        if ink == .light {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.opacity = 0.7
                l.addFilter(.blur(radius: d * 1.2))
                l.fill(circle(d * 1.6, at: p), with: .color(col.vivid))
            }
        }
        ctx.fill(circle(d * (ink == .light ? 0.55 : 0.8), at: p), with: .color(ink == .flat ? col.vivid : Color.white))
    }

    /// The dial's full track (dials only): a hairline with faint band edges.
    private func dialTrack(_ ctx: inout GraphicsContext) {
        hair(&ctx, circle(r), width: 1, opacity: 0.26)
        if ink != .flat {
            hair(&ctx, circle(r - w / 2), width: 0.75, opacity: 0.07)
            hair(&ctx, circle(r + w / 2), width: 0.75, opacity: 0.07)
        }
    }

    // MARK: faces

    /// Schedule: the hours from `start` for `length` minutes as a window on a clock (midnight at the top), and the sun
    /// or the moon at `now` (minutes since midnight), inside the window while it runs. `overnight` past midnight.
    func schedule(_ ctx: inout GraphicsContext, start: Int, length: Int, now: Double?, lit: Bool, day: Bool,
                  colors: Colors, overnight: Colors) {
        let a0 = Double(start) / 4, a1 = a0 + Double(min(max(length, 0), 1440)) / 4
        let col = start + length > 1440 ? overnight : colors
        hair(&ctx, circle(r))
        if lit { light(&ctx, arc(r, a0, a1), col, cap: .butt) } else { etched(&ctx, arc(r, a0, a1), col, cap: .butt) }
        if let now { nowMark(&ctx, minute: now, day: day, lit: lit) }
    }

    /// The sun (by day) or a crescent moon riding the ring at `minute`, as on Home's dial; no halo on a row that isn't
    /// locking.
    private func nowMark(_ ctx: inout GraphicsContext, minute: Double, day: Bool, lit: Bool) {
        let d = pick(2.7, 4.4, 6.8), p = pt(minute / 4, r)
        if ink == .light, lit || size != .row {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.opacity = lit ? 0.75 : 0.4
                l.addFilter(.blur(radius: d * 1.3))
                l.fill(circle(d * 1.9, at: p), with: .color(Self.rgb(day ? 0xFFD27F : 0xBFD8FF)))
            }
        }
        let fill: Color = ink == .flat ? flatInk : ink == .mono ? .white : Self.rgb(day ? 0xFFF6E2 : 0xF2F6FF)
        if day {
            ctx.fill(circle(d * 0.74, at: p), with: .color(fill))
        } else {
            ctx.drawLayer { l in
                l.fill(circle(d * 0.8, at: p), with: .color(fill))
                l.blendMode = .destinationOut
                l.fill(circle(d * 0.8, at: CGPoint(x: p.x + 0.55 * d, y: p.y - 0.35 * d)), with: .color(.black))
            }
        }
    }

    /// Daily limit: a meter. `used` 0…1 of the day's minutes (the editor: of a 60-minute turn); ticks light up to it.
    /// Lit: used up (every tick lit) or the editor; otherwise the used ticks are etched.
    func limit(_ ctx: inout GraphicsContext, used: Double, lit: Bool, colors: Colors) {
        let n = size == .row ? 12 : size == .widget ? 30 : 60
        let on = Int((min(max(used, 0), 1) * Double(n)).rounded())
        var offMinor: [Double] = [], offMajor: [Double] = [], onMinor: [Double] = [], onMajor: [Double] = []
        for i in 1...n {
            let a = Double(i) * 360 / Double(n), major = size == .dial && i % 5 == 0
            if i <= on { if major { onMajor.append(a) } else { onMinor.append(a) } } else { if major { offMajor.append(a) } else { offMinor.append(a) } }
        }
        let h = pick(2.7, 3.3, 6), hM = size == .dial ? 9.5 * k : h
        if size != .dial { hair(&ctx, circle(r), opacity: 0.2) }
        var off = ticks(r - h, r + h, offMinor)
        off.addPath(ticks(r - hM, r + hM, offMajor))
        hair(&ctx, off, width: pick(1.05, 1.2, 1.3), opacity: 0.3)
        var lighted = ticks(r - h, r + h, onMinor)
        lighted.addPath(ticks(r - hM, r + hM, onMajor))
        if lit || size == .dial {
            if size == .dial, on > 0, ink == .light {
                // one soft band of light under the lit ticks (instead of a bloom per tick)
                let band = arc(r, 0, Double(on) * 360 / Double(n)), o = 0.3 * bloom
                ctx.drawLayer { l in
                    l.blendMode = .plusLighter
                    l.opacity = o
                    l.addFilter(.blur(radius: 8 * k))
                    l.stroke(band, with: .color(colors.vivid), style: StrokeStyle(lineWidth: 14 * k, lineCap: .butt))
                }
            }
            light(&ctx, lighted, colors, cap: .round, glowWidth: pick(2.8, 3.6, 4.5), glowBlur: pick(1, 1.6, 1.6),
                  lineWidth: pick(1.6, 2.0, 2.6), coreWidth: pick(0.9, 1.0, 1.1))
        } else {
            etched(&ctx, lighted, colors, width: pick(1.5, 1.8, 2), opacity: 0.92)
        }
    }

    /// Where a meter's value sits (the editor's knob).
    func limitAngle(_ used: Double) -> Double {
        let n = 60.0
        return (min(max(used, 0), 1) * n).rounded() * 360 / n
    }

    /// Time-out: one turn is one round, `use` minutes then a `pause`-minute break. The use is a thin line (`progress`
    /// 0…1 of it etched while counting); the break an outlined slot, filled with light for the `breakLeft` 0…1 still to
    /// go on a break. The editor's ring (`size == .dial`) shows the round itself: the use etched, the break lit.
    func timeout(_ ctx: inout GraphicsContext, use: Int, pause: Int, progress: Double, breakLeft: Double?, colors: Colors) {
        let total = Double(max(use + pause, 1)), s = Double(use) / total * 360
        let g = Double(gap / r) * 180 / .pi
        let uS = g / 2, uE = s - g / 2, bS = s + g / 2, bE = 360 - g / 2
        let slotW = pick(0.9, 1.0, 1.2)
        if size == .dial {
            etched(&ctx, arc(r, uS, uE), colors, width: 2.4 * k, opacity: 0.9)
            outline(&ctx, slot(bS, bE), colors.core, width: slotW, opacity: 0.9, additive: true)
            light(&ctx, arc(r, bS, bE), colors, cap: .butt)
        } else if let left = breakLeft {
            etched(&ctx, arc(r, uS, uE), colors, opacity: 0.5)
            outline(&ctx, slot(bS, bE), colors.pale, width: slotW, opacity: 0.6, additive: false)
            light(&ctx, arc(r, bE - min(max(left, 0), 1) * (bE - bS), bE), colors, cap: .butt)
        } else {
            hair(&ctx, arc(r, uS, uE), opacity: 0.3)
            etched(&ctx, arc(r, uS, uS + min(max(progress, 0), 1) * (uE - uS)), colors)
            outline(&ctx, slot(bS, bE), colors.pale, width: slotW, opacity: 0.8, additive: false)
        }
    }

    private func outline(_ ctx: inout GraphicsContext, _ path: Path, _ color: Color, width: CGFloat, opacity: Double, additive: Bool) {
        let c = ink == .mono ? Color.white : color
        if additive, ink == .light {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.stroke(path, with: .color(c.opacity(opacity)), style: StrokeStyle(lineWidth: width, lineJoin: .round))
            }
        } else {
            ctx.stroke(path, with: .color(c.opacity(ink == .flat ? min(opacity, 0.8) : opacity)), style: StrokeStyle(lineWidth: width, lineJoin: .round))
        }
    }

    /// Place: a dotted boundary with a point in the middle; lit while you're there. `dots` (the editor's map circle,
    /// whose size changes): how many; otherwise 14 / 30 / 56.
    func place(_ ctx: inout GraphicsContext, there: Bool, colors: Colors, dots: Int? = nil, middle: Bool = true) {
        let n = dots ?? (size == .row ? 14 : size == .widget ? 30 : 56)
        let gapLen = 2 * .pi * r / CGFloat(n)
        let dotW = pick(2.0, 2.6, 3.4), dash: [CGFloat] = [0.01, gapLen - 0.01]
        if there {
            light(&ctx, circle(r), colors, cap: .round, dash: dash, glowWidth: dotW * 2.4, glowBlur: dotW * 0.8,
                  lineWidth: dotW * 1.1, coreWidth: dotW * 0.5)
        } else {
            let color = ink == .mono ? Color.white : colors.pale
            ctx.stroke(circle(r), with: .color(color.opacity(ink == .flat ? 0.8 : 0.85)),
                       style: StrokeStyle(lineWidth: dotW * 0.95, lineCap: .round, dash: dash))
        }
        guard middle else { return }
        let pinR = pick(2.1, 3.0, 4.2)
        if there {
            star(&ctx, at: center, radius: pinR, colors)
        } else {
            let color = ink == .mono ? Color.white : colors.pale
            ctx.stroke(circle(pinR), with: .color(color.opacity(0.9)), lineWidth: 1.0 * k)
        }
    }

    /// Block now: a stopwatch. The time `left` 0…1 (of its length; the sheet's dial: of a 60-minute turn) as one lit arc
    /// from 12, running back toward it, and the crown standing on the ring at 12. On the sheet's dial the crown stands
    /// clear of the knob, r + 21 to r + 31 with square ends: at a whole hour (1 hr is the default) the knob rests at 12,
    /// and the spec's r + 9 to r + 19 left a stub, then r + 17 still touched its rim (ring QA 2026-12-05).
    func blockNow(_ ctx: inout GraphicsContext, left: Double, colors: Colors) {
        if size == .dial { dialTrack(&ctx) } else { hair(&ctx, circle(r)) }
        light(&ctx, arc(r, 0, min(max(left, 0), 1) * 360), colors, cap: .butt)
        let crown = ticks(r + pick(1.9, 3.2, 21), r + pick(6.0, 9.2, 31), [0])
        light(&ctx, crown, colors, cap: size == .dial ? .butt : .round, glowWidth: pick(4.0, 5.6, 9), glowBlur: pick(0.9, 1.5, 2.4),
              lineWidth: pick(3.0, 4.0, 6.5), coreWidth: pick(1.5, 1.9, 2.6))
    }

    /// How far a Block now crown reaches past the ring (room the canvas needs above it).
    static func crownReach(size: Size, r: CGFloat, w: CGFloat) -> CGFloat {
        let k: CGFloat = size == .row ? r / 13.5 : size == .widget ? r / 40 : w / 16
        return (size == .row ? 6.0 + 1.5 : size == .widget ? 9.2 + 2 : 31 + 3.5) * k
    }

    static func rgb(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255,
              opacity: 1)
    }
}
