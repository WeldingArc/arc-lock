// The Arc Lock mark and the lock it's drawn with.
import SwiftUI

/// The Arc Lock mark: an iPhone with a lock on its screen, the same drawing as the app icon
/// (tools/make_phone_icon.swift). The lock closes while something is blocked and opens when nothing is.
struct ArcMark: View {
    var size: CGFloat = 72
    var locked = true

    var body: some View {
        let w = size * 0.5, h = size
        let accent = LinearGradient(colors: [Palette.accentLight, Palette.brass, Palette.accentDark],
                                    startPoint: .topLeading, endPoint: .bottomTrailing)
        let t = w * 0.075
        ZStack {
            RoundedRectangle(cornerRadius: w * 0.24, style: .continuous)
                .fill(Palette.cardHi.opacity(0.85))
                .padding(t / 2)
            RoundedRectangle(cornerRadius: w * 0.24, style: .continuous)
                .strokeBorder(accent, lineWidth: t)
            Capsule().fill(Palette.brass.opacity(0.85))
                .frame(width: w * 0.30, height: w * 0.085)
                .position(x: w / 2, y: t + w * 0.07 + w * 0.0425)
            LockShackle(openness: locked ? 0 : 1)
                .stroke(accent, style: StrokeStyle(lineWidth: t * 0.95, lineCap: .round))
            LockBody()
                .fill(accent)
            LockKeyhole()
                .fill(Palette.night)
        }
        .frame(width: w, height: h)
        .frame(width: size, height: size)
        .animation(.spring(response: 0.5, dampingFraction: 0.62), value: locked)
        .accessibilityHidden(true)
    }
}

/// Geometry shared by the lock's parts, in the phone's frame (width w, height h).
private struct LockGeometry {
    let w: CGFloat, h: CGFloat
    init(_ r: CGRect) { w = r.width; h = r.height }
    var bodyW: CGFloat { w * 0.52 }
    var bodyH: CGFloat { bodyW * 0.72 }
    var bodyY: CGFloat { h / 2 - bodyH * 0.12 }
    var body: CGRect { CGRect(x: w / 2 - bodyW / 2, y: bodyY, width: bodyW, height: bodyH) }
    var shackleR: CGFloat { bodyW * 0.29 }
    var shackleT: CGFloat { w * 0.075 * 0.95 }
}

/// The shackle; `openness` 0 = shut, 1 = lifted with the right leg out of the body (animatable).
struct LockShackle: Shape {
    var openness: CGFloat
    var animatableData: CGFloat {
        get { openness }
        set { openness = newValue }
    }
    func path(in r: CGRect) -> Path {
        let g = LockGeometry(r)
        let lift = g.bodyW * 0.20 * openness
        let center = CGPoint(x: r.midX, y: r.minY + g.bodyY - g.bodyW * 0.20 - lift)
        let foot = r.minY + g.bodyY + g.shackleT * 0.6
        var p = Path()
        p.move(to: CGPoint(x: r.midX - g.shackleR, y: foot - lift))
        p.addLine(to: CGPoint(x: r.midX - g.shackleR, y: center.y))
        p.addArc(center: center, radius: g.shackleR, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        // the right leg leaves the body as it opens
        p.addLine(to: CGPoint(x: r.midX + g.shackleR, y: foot + (center.y + g.bodyW * 0.05 - foot) * openness))
        return p
    }
}

struct LockBody: Shape {
    func path(in r: CGRect) -> Path {
        let g = LockGeometry(r)
        return Path(roundedRect: g.body.offsetBy(dx: r.minX, dy: r.minY), cornerRadius: g.bodyW * 0.16, style: .continuous)
    }
}

struct LockKeyhole: Shape {
    func path(in r: CGRect) -> Path {
        let g = LockGeometry(r)
        let c = CGPoint(x: r.minX + g.body.midX, y: r.minY + g.body.midY - g.bodyH * 0.08)
        var p = Path()
        p.addEllipse(in: CGRect(x: c.x - g.bodyW * 0.075, y: c.y - g.bodyW * 0.075, width: g.bodyW * 0.15, height: g.bodyW * 0.15))
        p.addRoundedRect(in: CGRect(x: c.x - g.bodyW * 0.032, y: c.y, width: g.bodyW * 0.064, height: g.bodyH * 0.32),
                         cornerSize: CGSize(width: g.bodyW * 0.032, height: g.bodyW * 0.032))
        return p
    }
}
