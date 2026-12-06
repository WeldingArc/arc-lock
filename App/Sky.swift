// The Sky theme (sky-glass draft, 2026-12-04, Josh: "the background should be like a sky, high up in the sky ... every
// block is like liquid glass ... wheels ... like this ethereal glow hologram"): the sky above the clouds behind every
// screen (four frosted photos through the day, App/SkyTime.swift), real Liquid Glass surfaces on it, and rings drawn
// as light.
//
// Rules this file keeps:
// - Legibility first: the photo is graded once (`SkyArt`) so its brightest part stays dark enough for white and
//   near-white text at 4.5:1 or more, whatever image is dropped in (App/Assets.xcassets/Sky*.dataset).
// - Glass never sits on glass: a surface marks its content `onGlass`, and the controls inside draw plain fills instead.
// - One light logic: the rings emit light (a soft bloom, a colored glow and a bright core, added to what's behind);
//   nothing else glows. Text stays crisp, with no glow.
import Combine
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

// MARK: - Theme switches

extension Palette {
    /// Glass surfaces, light words and rings drawn as light: every look since 1.2.0 (Shared/Themes.swift).
    static var isGlass: Bool { ArcTheme.current.isGlass }
    /// The photo look (Settings › Appearance › Sky): the time-of-day photos behind everything. The other looks draw
    /// their colors (`LookBackdropView`).
    static var isSkyPhoto: Bool { ArcTheme.current.backdrop == .photo }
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

// MARK: - The photos

/// The four sky photos (App/Assets.xcassets/SkyDawn, SkyDay, SkyDusk, SkyNight: data sets, 1536 × 2752 frosted JPEG).
/// Each is read at the window's pixel size (ImageIO: the full photo is never decoded) and graded for legibility off the
/// main thread. Only the scenes on screen are kept: two at most, about 15 MB each on an iPhone. The widgets never load
/// them (this file isn't in the widget extension).
@MainActor
final class SkyArt: ObservableObject {
    static let shared = SkyArt()

    /// The brightest a graded photo gets (relative luminance). Josh (2026-12-04): the main screens' sky was "too frosted
    /// and dark ... it should be more transparent so you can actually see the sky", so the main screens show it this
    /// bright; text there sits on glass, on a dial's lens or keeps onSky's shadow. Sheets darken and blur it again
    /// (`SkyBackground.sheetDim`). Josh's day photo reaches 0.96 before the grade.
    nonisolated static let maxLuminance = 0.26

    /// The sky to draw: the newest mix whose photos are all ready, so a change never shows an empty sky.
    @Published private(set) var shown: SkyMix?
    /// The first sky after none: it fades in (unless Reduce Motion) instead of popping.
    private(set) var fadingIn = false
    /// The last change was big enough to see (old sky against new): it fades (unless Reduce Motion).
    private(set) var fades = false
    private(set) var images: [SkyScene: UIImage] = [:]
    private var target: SkyMix?
    private var loading: Set<SkyScene> = []
    /// Counts the times Arc Lock went to the background: a photo graded across one is thrown away (iOS can stop GPU work
    /// there, which would leave it ungraded or blank) and read again when Arc Lock is back.
    private var generation = 0
    private var bag = Set<AnyCancellable>()
    private let queue = DispatchQueue(label: "io.github.weldingarc.arclock.sky-art", qos: .userInitiated)

    private init() {
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .receive(on: RunLoop.main)
            .sink { _ in SkyArt.shared.generation += 1 }
            .store(in: &bag)
    }

    /// Show this sky as soon as its photos are ready (reading any that are missing off the main thread; one that
    /// couldn't be graded is tried again on the next call, which comes at least once a minute).
    func show(_ mix: SkyMix) {
        target = mix
        let pixels = Self.windowPixels, started = generation
        for s in mix.scenes where images[s] == nil && !loading.contains(s) {
            loading.insert(s)
            queue.async {
                let made = Self.load(s, maxPixels: pixels)
                Task { @MainActor in
                    let art = SkyArt.shared
                    art.loading.remove(s)
                    if let made, art.generation == started, art.target?.scenes.contains(s) == true { art.images[s] = made }
                    art.settle()
                }
            }
        }
        settle()
    }

    /// Another theme: let every photo go.
    func release() {
        target = nil
        shown = nil
        images = [:]
    }

    private func settle() {
        guard let target, target.scenes.allSatisfy({ images[$0] != nil }) else { return }
        for s in images.keys where !target.scenes.contains(s) { images[s] = nil }
        guard shown != target else { return }
        fadingIn = shown == nil
        fades = shown.map { $0.distance(to: target) > SkyMix.visibleStep } ?? false
        shown = target
    }

    /// The window's longest side in pixels (the photo is read at this size, never larger than it is).
    private static var windowPixels: Int {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let w = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first else { return 2868 }
        return Int((max(w.bounds.width, w.bounds.height) * w.traitCollection.displayScale).rounded(.up))
    }

    /// One scene's photo at `maxPixels` (longest side), graded; nil if it couldn't be read or graded this time (never
    /// the photo ungraded: text over it would be unreadable). Runs off the main thread.
    nonisolated private static func load(_ scene: SkyScene, maxPixels: Int) -> UIImage? {
        guard let data = NSDataAsset(name: scene.asset)?.data else { return fallback }      // not in the app: a plain sky
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let photo = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let graded = grade(photo) else { return nil }
        return UIImage(cgImage: graded)
    }

    /// A plain dusk gradient, if a photo is missing.
    nonisolated private static var fallback: UIImage {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 30))
        return r.image { c in
            let colors = [UIColor(red: 0.04, green: 0.08, blue: 0.16, alpha: 1).cgColor,
                          UIColor(red: 0.10, green: 0.12, blue: 0.22, alpha: 1).cgColor]
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
                c.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 30), options: [])
            }
        }
    }

    /// The grade: a smooth roll-off of the highlights fitted to this photo's own brightest point (Reinhard: L / (1 + bL),
    /// so its brightest lands on `maxLuminance` and the shadows barely change), a little more color to make up for the
    /// darker light, and a hard ceiling at `maxLuminance`. Hue is kept (each pixel's channels scale together in linear
    /// light). Done with a 3D color lookup table, once per photo read.
    nonisolated private static func grade(_ photo: CGImage) -> CGImage? {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let context = CIContext()
        let input = CIImage(cgImage: photo)
        let top = brightest(input, context)
        let cap = maxLuminance
        let b = top > cap ? (top / cap - 1) / top : 0
        let n = 33
        var cube = [Float](repeating: 0, count: n * n * n * 4)
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func enc(_ v: Double) -> Double { v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }
        func luma(_ r: Double, _ g: Double, _ bl: Double) -> Double { 0.2126 * r + 0.7152 * g + 0.0722 * bl }
        var i = 0
        for bi in 0..<n {
            for gi in 0..<n {
                for ri in 0..<n {
                    var r = lin(Double(ri) / Double(n - 1)), g = lin(Double(gi) / Double(n - 1)), bl = lin(Double(bi) / Double(n - 1))
                    let l = luma(r, g, bl)
                    let lp = min(l / (1 + b * l), cap)
                    let s = l > 1e-6 ? lp / l : 1
                    r *= s; g *= s; bl *= s
                    // a quarter more color, then back under the ceiling
                    let l2 = luma(r, g, bl)
                    r = max(0, l2 + (r - l2) * 1.25); g = max(0, l2 + (g - l2) * 1.25); bl = max(0, l2 + (bl - l2) * 1.25)
                    let l3 = luma(r, g, bl)
                    if l3 > cap { let k = cap / l3; r *= k; g *= k; bl *= k }
                    cube[i] = Float(enc(min(r, 1)))
                    cube[i + 1] = Float(enc(min(g, 1)))
                    cube[i + 2] = Float(enc(min(bl, 1)))
                    cube[i + 3] = 1
                    i += 4
                }
            }
        }
        let f = CIFilter.colorCubeWithColorSpace()
        f.cubeDimension = Float(n)
        f.cubeData = cube.withUnsafeBufferPointer { Data(buffer: $0) }
        f.colorSpace = srgb
        f.inputImage = input
        guard let out = f.outputImage else { return nil }
        return context.createCGImage(out, from: out.extent, format: .RGBA8, colorSpace: srgb)
    }

    /// The photo's brightest relative luminance (read from a quarter-size copy; the grade's ceiling catches anything a
    /// little brighter).
    nonisolated private static func brightest(_ image: CIImage, _ context: CIContext) -> Double {
        let small = image.transformed(by: CGAffineTransform(scaleX: 0.25, y: 0.25))
        let w = Int(small.extent.width), h = Int(small.extent.height)
        guard w > 0, h > 0, let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return 1 }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        context.render(small, toBitmap: &px, rowBytes: w * 4, bounds: small.extent, format: .RGBA8, colorSpace: srgb)
        func lin(_ v: UInt8) -> Double { let x = Double(v) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        var top = 0.0
        for j in stride(from: 0, to: px.count, by: 4) {
            top = max(top, 0.2126 * lin(px[j]) + 0.7152 * lin(px[j + 1]) + 0.0722 * lin(px[j + 2]))
        }
        return top
    }
}

/// The sky behind every screen: the scene (or two crossfading) for the time of day. It stays put on screen: a sheet or a
/// pushed page shows the same sky at the same place (a sheet a little darker, so it reads as a layer on top).
struct SkyBackground: View {
    /// A sheet's sky is this much darker and softer, so detailed menus keep the frosted, dark look (Josh: "in detailed
    /// menus it is this frosted and darked but not home and default blocks").
    static let sheetDim = 0.45
    /// How much a sheet's sky is blurred on top of the photo's own light frost.
    static let sheetBlur: CGFloat = 5
    var dim: Double = 0
    @ObservedObject private var time = SkyTime.shared
    @ObservedObject private var art = SkyArt.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let at = g.frame(in: .global)
            let window = Self.windowSize ?? g.size
            ZStack {
                Color(hex: 0x081426)      // before the first photo is ready, and under a fade
                if !Palette.isSkyPhoto {
                    // Dusk, Midnight, Aurora: the look's colors, laid out over the whole window like the photo
                    LookBackdropView(backdrop: ArcTheme.current.backdrop)
                        .frame(width: window.width, height: window.height)
                        .offset(x: -at.minX, y: -at.minY)
                        .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                } else if let mix = art.shown {
                    ForEach(mix.layers, id: \.scene) { layer in
                        if let photo = art.images[layer.scene] {
                            Image(uiImage: photo)
                                .resizable()
                                .scaledToFill()
                                .frame(width: window.width, height: window.height)
                                .offset(x: -at.minX, y: -at.minY)
                                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                                .opacity(layer.opacity)
                                .transition(.opacity)
                        }
                    }
                }
            }
            .overlay {
                // main screens: a soft shade along the window's bottom edge, where the tab bar's glass floats, so its
                // labels read over bright clouds (sheets are darker all over already)
                if dim == 0 && Palette.isSkyPhoto {
                    LinearGradient(stops: [.init(color: SkyShadow.color.opacity(0), location: 0.8),
                                           .init(color: SkyShadow.color.opacity(0.42), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(width: window.width, height: window.height)
                        .offset(x: -at.minX, y: -at.minY)
                        .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .blur(radius: dim > 0 ? Self.sheetBlur : 0, opaque: true)
            .clipped()
            .overlay { if dim > 0 { Color.black.opacity(dim) } }
            // the first sky fades in; a step you could see (opened hours later) fades; a minute's step doesn't
            .animation(reduceMotion ? nil : art.fadingIn ? .easeOut(duration: 0.35) : art.fades ? .easeInOut(duration: 0.8) : nil,
                       value: art.shown)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear { time.refresh() }      // back to Sky after another theme: the sky of now, not of then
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
                .glassEffect(Self.glass(interactive: interactive, tint: tint ?? (Palette.isGlass ? SkyGlass.smoke : nil)), in: shape)
        } else {
            // before iOS 26: frosted, with the same tint over it (gold buttons and chosen chips stay gold)
            let t = tint ?? (Palette.isGlass ? SkyGlass.smoke : nil)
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
        if #available(iOS 26.0, *), Palette.isGlass {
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
        if Palette.isGlass {
            glassSurface(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

/// The dark halo under words on the photo (`onSky`, and the dials' hour labels drawn in canvases).
enum SkyShadow {
    static let color = Color(hex: 0x040A18)
    static let edge = 0.75
    static let glow = 0.6
    static let strongGlow = 0.72
}

extension View {
    /// Words straight on the photo (Sky): near-white with a dark halo hugging the letters (a tight edge and a soft glow),
    /// so they hold at 4.5:1 over the clearer, brighter sky (research 2026-12-04: no grey 13 pt text bare on a photo).
    /// Local on purpose: the sky itself stays as bright as Josh asked. Nothing elsewhere.
    /// `strong`: the dials' words, which sit in the brightest band of the day sky: the soft glow is stacked (still shaped
    /// by the letters; no patch behind the dial, which Josh asked to remove).
    @ViewBuilder
    func onSky(strong: Bool = false) -> some View {
        if Palette.isGlass && strong {
            shadow(color: SkyShadow.color.opacity(SkyShadow.edge), radius: 1.5, x: 0, y: 0.5)
                .shadow(color: SkyShadow.color.opacity(SkyShadow.strongGlow), radius: 6)
                .shadow(color: SkyShadow.color.opacity(SkyShadow.strongGlow), radius: 12)
        } else if Palette.isGlass {
            shadow(color: SkyShadow.color.opacity(SkyShadow.edge), radius: 1.5, x: 0, y: 0.5)
                .shadow(color: SkyShadow.color.opacity(SkyShadow.glow), radius: 8)
        } else {
            self
        }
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
        guard Palette.isGlass else {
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
        guard Palette.isGlass else {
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
        guard Palette.isGlass else {
            ctx.stroke(path, with: .color(Palette.track), lineWidth: w)
            return
        }
        ctx.stroke(path, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
    }

    /// A dot (the timer's hour dots, the "now" dot).
    static func dot(_ ctx: inout GraphicsContext, at p: CGPoint, radius d: CGFloat, color: Color, lit: Bool) {
        let rect = CGRect(x: p.x - d, y: p.y - d, width: 2 * d, height: 2 * d)
        guard Palette.isGlass else {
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
                        b.opacity = 0.42 * strength * SkyTime.bloom      // softer by day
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

    /// "Now" on the Home dial: a small sun while the sun is up (SkyTime), a crescent moon otherwise, travelling the ring.
    static func now(_ ctx: inout GraphicsContext, at p: CGPoint, radius d: CGFloat, day: Bool) {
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

/// A place block's circle on the map as its dotted boundary (light in Sky): the edge through `edge`, around `pin`.
struct PlaceGlow: View {
    let pin: CGPoint
    let edge: CGPoint
    let color: Color
    var body: some View {
        Canvas { ctx, _ in
            let r = hypot(edge.x - pin.x, edge.y - pin.y)
            guard r > 2 else { return }
            // direction A: the place's dotted boundary (dots spaced as on a 280-point dial) and a point at the pin; light in
            // Sky, the kind's color in the other themes
            let ink: RingPainter.Ink = Palette.isGlass ? .light : .flat
            let p = RingPainter(size: .dial, center: pin, r: r, w: 16, ink: ink, bloom: SkyTime.bloom)
            p.place(&ctx, there: true, colors: .of(ArcTheme.current.colors.kind(.place), ink: ink),
                    dots: max(12, Int((2 * .pi * r / 10.8).rounded())))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
