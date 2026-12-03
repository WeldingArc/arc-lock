// The Sky theme (sky-glass draft, 2026-12-04, Josh: "the background should be like a sky, high up in the sky ... every
// block is like liquid glass ... wheels ... like this ethereal glow hologram"): one photo of the sky above the clouds
// behind every screen, real Liquid Glass surfaces on it, and rings drawn as light.
//
// Rules this file keeps:
// - Legibility first: the photo is graded once (`SkyArt`) so its brightest part stays dark enough for white and
//   near-white text at 4.5:1 or more, whatever image is dropped in (App/Assets.xcassets/SkyBackground.imageset).
// - Glass never sits on glass: a surface marks its content `onGlass`, and the controls inside draw plain fills instead.
// - One light logic: the rings emit light (a soft bloom, a colored glow and a bright core, added to what's behind);
//   nothing else glows. Text stays crisp, with no glow.
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

// MARK: - Theme switches

extension Palette {
    /// The photo look (Settings › Appearance › Sky).
    static var isSky: Bool { ArcTheme.current.isSky }
}

private struct OnGlassKey: EnvironmentKey { static let defaultValue = false }
private struct SkyDimKey: EnvironmentKey { static let defaultValue = 0.0 }

extension EnvironmentValues {
    /// How much darker the sky is drawn here (0 on the main screens, `SkyBackground.sheetDim` inside a sheet).
    var skyDim: Double {
        get { self[SkyDimKey.self] }
        set { self[SkyDimKey.self] = newValue }
    }

    /// Inside a glass surface: controls draw plain fills there (glass on glass muddies both).
    var onGlass: Bool {
        get { self[OnGlassKey.self] }
        set { self[OnGlassKey.self] = newValue }
    }
}

// MARK: - The photo

/// The sky photo, graded for legibility once and kept.
@MainActor
enum SkyArt {
    /// The brightest the graded photo gets (relative luminance). White text needs a background of 0.18 or less for
    /// 4.5:1; Sky's pale text colors (Shared/Themes.swift) need about 0.12. Measured on the first photo: its horizon
    /// band reached 0.52, so without the grade white text failed over a third of the screen.
    static let maxLuminance = 0.115

    static let image: UIImage = {
        guard let photo = UIImage(named: "SkyBackground") else { return fallback }
        return grade(photo) ?? photo
    }()

    /// A plain dusk gradient, if the photo is missing.
    private static var fallback: UIImage {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 30))
        return r.image { c in
            let colors = [UIColor(red: 0.07, green: 0.22, blue: 0.36, alpha: 1).cgColor,
                          UIColor(red: 0.30, green: 0.32, blue: 0.40, alpha: 1).cgColor,
                          UIColor(red: 0.11, green: 0.18, blue: 0.30, alpha: 1).cgColor]
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 0.5, 1])!
            c.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 30), options: [])
        }
    }

    /// Highlights compressed toward `maxLuminance` with a soft knee; hue and saturation kept (every channel of a pixel
    /// is scaled by the same amount in linear light). Done with a 3D color lookup table on the GPU, once.
    private static func grade(_ photo: UIImage) -> UIImage? {
        guard let cg = photo.cgImage, let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let n = 33
        var cube = [Float](repeating: 0, count: n * n * n * 4)
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func enc(_ v: Double) -> Double { v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }
        let cap = maxLuminance, knee = maxLuminance * 0.45
        var i = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let rl = lin(Double(r) / Double(n - 1)), gl = lin(Double(g) / Double(n - 1)), bl = lin(Double(b) / Double(n - 1))
                    let l = 0.2126 * rl + 0.7152 * gl + 0.0722 * bl
                    let lp = l <= knee ? l : knee + (cap - knee) * (1 - exp(-(l - knee) / (cap - knee)))
                    let s = l > 1e-6 ? lp / l : 1
                    cube[i] = Float(enc(min(rl * s, 1)))
                    cube[i + 1] = Float(enc(min(gl * s, 1)))
                    cube[i + 2] = Float(enc(min(bl * s, 1)))
                    cube[i + 3] = 1
                    i += 4
                }
            }
        }
        let f = CIFilter.colorCubeWithColorSpace()
        f.cubeDimension = Float(n)
        f.cubeData = cube.withUnsafeBufferPointer { Data(buffer: $0) }
        f.colorSpace = srgb
        f.inputImage = CIImage(cgImage: cg)
        guard let out = f.outputImage,
              let made = CIContext().createCGImage(out, from: out.extent, format: .RGBA8, colorSpace: srgb) else { return nil }
        return UIImage(cgImage: made, scale: photo.scale, orientation: photo.imageOrientation)
    }
}

/// The sky behind every screen. It stays put on screen: a sheet or a pushed page shows the same sky at the same place
/// (a sheet a little darker, so it reads as a layer on top).
struct SkyBackground: View {
    /// A sheet's sky is this much darker, so it reads as a layer on top.
    static let sheetDim = 0.14
    var dim: Double = 0

    var body: some View {
        GeometryReader { g in
            let at = g.frame(in: .global)
            let window = Self.windowSize ?? g.size
            Image(uiImage: SkyArt.image)
                .resizable()
                .scaledToFill()
                .frame(width: window.width, height: window.height)
                .offset(x: -at.minX, y: -at.minY)
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                .clipped()
                .overlay { if dim > 0 { Color.black.opacity(dim) } }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// The window the app draws in (the whole screen on an iPhone; on an iPad it can be smaller).
    @MainActor static var windowSize: CGSize? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let w = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first else { return nil }
        return w.bounds.size
    }
}

// MARK: - Glass

extension View {
    /// A Liquid Glass surface in `shape` (a frosted one before iOS 26), and its content marked `onGlass`.
    /// Untinted glass in Sky is smoked a little (`SkyGlass.smoke`): plain glass over the photo came out at luminance
    /// 0.11 to 0.17, too light for the pale text colors at 4.5:1.
    @ViewBuilder
    func glassSurface<S: Shape>(_ shape: S, interactive: Bool = false, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            self.environment(\.onGlass, true)
                .glassEffect(Self.glass(interactive: interactive, tint: tint ?? (Palette.isSky ? SkyGlass.smoke : nil)), in: shape)
        } else {
            // before iOS 26: frosted, with the same tint over it (gold buttons and chosen chips stay gold)
            let t = tint ?? (Palette.isSky ? SkyGlass.smoke : nil)
            self.environment(\.onGlass, true)
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let t { shape.fill(t) }
                    }
                }
                .overlay(shape.stroke(Color.white.opacity(0.16), lineWidth: 1))
        }
    }

    @available(iOS 26.0, *)
    private static func glass(interactive: Bool, tint: Color?) -> Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }

    /// Several glass shapes side by side drawn as one group (they can blend as they move, and render together).
    @ViewBuilder
    func glassGroup(spacing: CGFloat = 8) -> some View {
        if #available(iOS 26.0, *), Palette.isSky {
            GlassEffectContainer(spacing: spacing) { self }
        } else {
            self
        }
    }
}

extension View {
    /// A panel over a map (the place picker's search and size): the system's frosted material, or glass in Sky.
    @ViewBuilder
    func mapPanel(cornerRadius: CGFloat) -> some View {
        if Palette.isSky {
            glassSurface(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

extension View {
    /// Words straight on the photo (Sky): near-white with a soft dark shadow under them, so they hold over bright clouds
    /// (research 2026-12-04: no grey 13 pt text bare on a photo). Nothing elsewhere.
    @ViewBuilder
    func onSky() -> some View {
        if Palette.isSky { shadow(color: Color(hex: 0x040A18, alpha: 0.6), radius: 4, x: 0, y: 1) } else { self }
    }
}

/// A list row's glass (Sky's `cardRow`).
struct GlassRowBackground: View {
    var radius: CGFloat = SkyShape.rowRadius
    var body: some View {
        Color.clear.glassSurface(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

enum SkyGlass {
    /// A deep blue smoke in Sky's glass, so pale text on it reads at 4.5:1 wherever it floats.
    static let smoke = Color(hex: 0x081426, alpha: 0.34)
}

enum SkyShape {
    static let rowRadius: CGFloat = 22
    static let cardRadius: CGFloat = 22
}

// MARK: - Light: the rings

/// How the rings are drawn in Sky. `halo` is the look; the other two were shown to Josh as alternatives on the first
/// milestone (DEBUG `-holo glass|aurora`).
enum HoloStyle: String {
    case halo, glass, aurora

    static var current: HoloStyle {
        #if DEBUG
        if let s = UserDefaults.standard.string(forKey: "holo"), let style = HoloStyle(rawValue: s) { return style }
        #endif
        return .halo
    }
}

/// The parts of a ring. In Sky they're light; in the other themes exactly the flat strokes the dials always had.
enum DialInk {
    /// The unfilled ring.
    static func track(_ ctx: inout GraphicsContext, center c: CGPoint, radius r: CGFloat, width w: CGFloat) {
        let circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        guard Palette.isSky else {
            ctx.stroke(circle, with: .color(Palette.track), lineWidth: w)
            return
        }
        switch HoloStyle.current {
        case .glass:
            // the glass ring behind the canvas is the track; a hairline marks its middle
            ctx.stroke(circle, with: .color(.white.opacity(0.16)), lineWidth: 0.75)
        case .halo, .aurora:
            // a projected guide: a hairline with the ring's width as two fainter lines
            ctx.stroke(circle, with: .color(.white.opacity(0.26)), lineWidth: 1)
            for d in [-w / 2, w / 2] {
                let rr = r + d
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: 2 * rr, height: 2 * rr)),
                           with: .color(.white.opacity(0.07)), lineWidth: 0.75)
            }
        }
    }

    /// A filled part of a ring, `from` degrees (0 at the top, clockwise) for `sweep` degrees.
    /// `bloom`: false for the small rings in rows (only a screen's main dial blooms). `etched`: a plain thin line in the
    /// block's color, for a block that isn't locking now (light means locked).
    static func arc(_ ctx: inout GraphicsContext, center c: CGPoint, radius r: CGFloat, from: Double, sweep: Double,
                    color: Color, width w: CGFloat, cap: CGLineCap = .butt, bloom: Bool = true, etched: Bool = false) {
        let path = Dial.arc(around: c, radius: r, from: from, sweep: sweep)
        guard Palette.isSky else {
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: cap))
            return
        }
        if etched {
            ctx.stroke(path, with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: max(1.5, w * 0.45), lineCap: cap))
            return
        }
        Holo.light(&ctx, path, color: color, width: w, center: c, cap: cap == .butt ? .butt : .round, bloom: bloom)
    }

    /// A segment of a ring that isn't filled (the Lock in days not chosen).
    static func emptySegment(_ ctx: inout GraphicsContext, center c: CGPoint, radius r: CGFloat, from: Double, sweep: Double, width w: CGFloat) {
        let path = Dial.arc(around: c, radius: r, from: from, sweep: sweep)
        guard Palette.isSky else {
            ctx.stroke(path, with: .color(Palette.track), lineWidth: w)
            return
        }
        ctx.stroke(path, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
    }

    /// A dot (the timer's hour dots, the "now" dot).
    static func dot(_ ctx: inout GraphicsContext, at p: CGPoint, radius d: CGFloat, color: Color, lit: Bool) {
        let rect = CGRect(x: p.x - d, y: p.y - d, width: 2 * d, height: 2 * d)
        guard Palette.isSky else {
            ctx.fill(Path(ellipseIn: rect), with: .color(color))
            return
        }
        if lit { Holo.star(&ctx, at: p, radius: d, color: color) } else {
            ctx.stroke(Path(ellipseIn: rect.insetBy(dx: d * 0.25, dy: d * 0.25)), with: .color(.white.opacity(0.3)), lineWidth: 0.75)
        }
    }
}

/// Light drawn into a canvas: added to what's behind (plus-lighter), the way light adds up.
enum Holo {
    /// A luminous line: a wide soft bloom, a colored glow with a slight shimmer of neighbouring hues along the ring,
    /// and a bright, almost white core.
    static func light(_ ctx: inout GraphicsContext, _ path: Path, color: Color, width w: CGFloat, center: CGPoint, strength: Double = 1,
                      cap: CGLineCap = .round, bloom: Bool = true) {
        let style = HoloStyle.current
        let glow = vivid(color)
        let shimmer = GraphicsContext.Shading.conicGradient(iridescent(glow), center: center, angle: .degrees(-90))
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            switch style {
            case .aurora:
                // wide, soft ribbons, no hard core
                l.drawLayer { b in
                    b.addFilter(.blur(radius: w * 1.1))
                    b.stroke(path, with: shimmer, style: StrokeStyle(lineWidth: w * 2.2, lineCap: cap))
                }
                l.drawLayer { b in
                    b.opacity = 0.55 * strength
                    b.addFilter(.blur(radius: w * 0.35))
                    b.stroke(path, with: shimmer, style: StrokeStyle(lineWidth: w * 0.9, lineCap: cap))
                }
                l.stroke(path, with: .color(.white.opacity(0.55 * strength)), style: StrokeStyle(lineWidth: max(1, w * 0.08), lineCap: cap))
            case .halo, .glass:
                // bloom: the light spilling around the line
                if bloom {
                    l.drawLayer { b in
                        b.opacity = 0.42 * strength
                        b.addFilter(.blur(radius: w * 0.65))
                        b.stroke(path, with: .color(glow), style: StrokeStyle(lineWidth: w * 0.95, lineCap: cap))
                    }
                }
                // the line, with the shimmer
                l.drawLayer { b in
                    b.opacity = 0.92 * strength
                    b.addFilter(.blur(radius: max(0.5, w * 0.07)))
                    b.stroke(path, with: shimmer, style: StrokeStyle(lineWidth: w * 0.42, lineCap: cap))
                }
                // a thin hot core, the color washed toward white
                l.stroke(path, with: .color(core(glow).opacity(0.95 * strength)),
                         style: StrokeStyle(lineWidth: max(1.1, w * 0.13), lineCap: cap))
            }
        }
    }

    /// A small point of light (the "now" dot, a lit hour dot).
    static func star(_ ctx: inout GraphicsContext, at p: CGPoint, radius d: CGFloat, color: Color) {
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.drawLayer { b in
                b.addFilter(.blur(radius: d * 1.4))
                b.fill(Path(ellipseIn: CGRect(x: p.x - d * 1.6, y: p.y - d * 1.6, width: d * 3.2, height: d * 3.2)), with: .color(vivid(color).opacity(0.7)))
            }
            l.fill(Path(ellipseIn: CGRect(x: p.x - d * 0.55, y: p.y - d * 0.55, width: d * 1.1, height: d * 1.1)), with: .color(.white))
        }
    }

    /// "Now" on the Home dial: a small sun by day, a crescent moon by night, travelling the ring.
    static func now(_ ctx: inout GraphicsContext, at p: CGPoint, radius d: CGFloat, minute: Double) {
        let day = minute >= 6 * 60 && minute < 18 * 60
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.drawLayer { b in
                b.addFilter(.blur(radius: d * 1.5))
                let halo = day ? Color(hex: 0xFFD27F) : Color(hex: 0xBFD8FF)
                b.fill(Path(ellipseIn: CGRect(x: p.x - d * 1.9, y: p.y - d * 1.9, width: d * 3.8, height: d * 3.8)), with: .color(halo.opacity(0.75)))
            }
        }
        let disc = CGRect(x: p.x - d * 0.72, y: p.y - d * 0.72, width: d * 1.44, height: d * 1.44)
        if day {
            ctx.fill(Path(ellipseIn: disc), with: .color(Color(hex: 0xFFF6E2)))
        } else {
            ctx.drawLayer { l in
                l.fill(Path(ellipseIn: disc), with: .color(Color(hex: 0xF2F6FF)))
                l.blendMode = .destinationOut
                l.fill(Path(ellipseIn: disc.offsetBy(dx: d * 0.5, dy: -d * 0.32)), with: .color(.black))
            }
        }
    }

    /// The color as light: Sky's text colors are pale (for contrast); light needs their hue at a stronger saturation.
    static func vivid(_ color: Color) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let sat = s < 0.04 ? 0 : min(0.72, max(s * 1.6, 0.45))      // white stays white
        return Color(hue: Double(h), saturation: Double(sat), brightness: 1, opacity: Double(a))
    }

    /// The hot middle of a line of light: its hue, mostly white.
    static func core(_ glow: Color) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(glow).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: Double(s * 0.3), brightness: 1, opacity: Double(a))
    }

    /// The hues a ring of `color` shimmers through: the color, then a little toward its warm and cool neighbours.
    static func iridescent(_ color: Color) -> Gradient {
        let base = UIColor(color)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        base.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        func shifted(_ dh: CGFloat, _ ds: CGFloat) -> Color {
            Color(hue: Double((h + dh + 1).truncatingRemainder(dividingBy: 1)), saturation: Double(max(0, min(1, s + ds))),
                  brightness: Double(b), opacity: Double(a))
        }
        return Gradient(colors: [color, shifted(-0.045, 0.05), color, shifted(0.06, -0.08), color])
    }
}

/// The darker patch of sky a main dial floats in (Sky): its light carries, and the words in its middle read.
struct DialLens: View {
    var body: some View {
        let c = Color(hex: 0x08102A)
        Rectangle()
            .fill(EllipticalGradient(stops: [.init(color: c.opacity(0.44), location: 0), .init(color: c.opacity(0.22), location: 0.55),
                                             .init(color: c.opacity(0), location: 1)],
                                     center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// A main dial's lens behind it in Sky (`DialLens`), a little wider than the dial.
    @ViewBuilder
    func dialLens(_ size: CGFloat) -> some View {
        if Palette.isSky {
            background { DialLens().frame(width: size * 1.22, height: size * 1.22) }
        } else {
            self
        }
    }
}

// MARK: - Knob and glass ring

/// Sky's knob on a ring: a small glass bead with a point of the ring's light in it.
struct GlassKnob: View {
    var dot = false
    var color: Color = Palette.brass
    var body: some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.06))
            Circle().fill(dot ? Color.white : color.opacity(0.9))
                .frame(width: dot ? 9 : 7, height: dot ? 9 : 7)
                .shadow(color: color.opacity(0.9), radius: 5)
        }
        .frame(width: 30, height: 30)
        .glassSurface(Circle(), interactive: true)
        .frame(width: 48, height: 48)
        .contentShape(Circle())
    }
}

/// The milestone's "glass" alternative: the ring itself as a band of Liquid Glass, with the light inside it.
struct GlassRing: View {
    let radius: CGFloat
    let width: CGFloat
    var body: some View {
        Color.clear
            .glassSurface(Annulus(radius: radius, width: width))
            .allowsHitTesting(false)
    }
}

/// A ring-shaped area (the inner circle runs the other way, so it's a hole).
struct Annulus: Shape {
    let radius: CGFloat
    let width: CGFloat
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.addArc(center: c, radius: radius + width / 2, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
        p.closeSubpath()
        p.addArc(center: c, radius: radius - width / 2, startAngle: .zero, endAngle: .degrees(-360), clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// A place block's circle on the map, drawn as light (Sky): the edge through `edge`, around `pin`.
struct PlaceGlow: View {
    let pin: CGPoint
    let edge: CGPoint
    let color: Color
    var body: some View {
        Canvas { ctx, _ in
            let r = hypot(edge.x - pin.x, edge.y - pin.y)
            guard r > 2 else { return }
            Holo.light(&ctx, Dial.arc(around: pin, radius: r, from: 0, sweep: 360), color: color, width: 7, center: pin)
            Holo.star(&ctx, at: pin, radius: 4, color: color)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
