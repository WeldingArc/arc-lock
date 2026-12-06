// The looks (Settings › Appearance). The choice lives in the App Group so the block screen and the usage line
// match the app. tools/make_phone_icon.swift draws the app icons and block-screen marks in the same colors.
// Sky (2026-12-04): the sky above the clouds behind every screen, Liquid Glass surfaces and glowing dials (App/Surfaces.swift,
// App/Sky.swift). It has no app icon of its own. 1.2.0 removed Forest and Plum (Josh, 2026-12-04: "Get rid of 2"): a
// saved "forest" or "plum" no longer matches a case, so it loads as `standard`.
// Dusk, Midnight and Aurora (Josh, 2026-12-06: "maybe sky looks too cheap. keeping the glass block looks but use matt
// colors?", then picked these from the explored looks): Sky's glass, words and light over colors instead of the photo.
// Dusk is the look until one is picked. They replace Navy, Graphite and Paper as looks: a saved one of those loads as
// Midnight, and the three stay as app icons only.
import Foundation

enum ArcTheme: String, CaseIterable, Identifiable, Sendable {
    case dusk, midnight, aurora, sky
    /// Looks until 1.2.0, kept for their app icons (and so a saved one still decodes); as looks they load as Midnight.
    case navy, graphite, paper

    static let key = "theme"
    var id: String { rawValue }

    /// The look until one is picked (Dusk since 1.2.0; Navy & Brass before it).
    static let standard: ArcTheme = .dusk

    /// The looks in Settings › Appearance, in order.
    static let looks: [ArcTheme] = [.dusk, .midnight, .aurora, .sky]

    /// The look a saved value means: a retired look loads as Midnight, an unknown one (Forest, Plum) as `standard`.
    static func look(_ saved: String?) -> ArcTheme {
        guard let theme = saved.flatMap(ArcTheme.init(rawValue:)) else { return standard }
        return looks.contains(theme) ? theme : .midnight
    }

    /// The chosen look (`standard` until one is picked).
    static var current: ArcTheme {
        get { look(AppGroup.defaults.string(forKey: key)) }
        set { AppGroup.defaults.set(newValue.rawValue, forKey: key) }
    }

    var name: String {
        switch self {
        case .dusk: String(localized: "Dusk")
        case .midnight: String(localized: "look.midnight", defaultValue: "Midnight")      // "Midnight" is the hour (자정)
        case .aurora: String(localized: "Aurora")
        case .sky: String(localized: "Sky")
        case .navy: String(localized: "Navy")
        case .graphite: String(localized: "Graphite")
        case .paper: String(localized: "Paper")
        }
    }

    var isLight: Bool { self == .paper }
    /// Glass surfaces, light words and rings drawn as light (App/Sky.swift, App/Surfaces.swift): every look since 1.2.0.
    var isGlass: Bool { Self.looks.contains(self) }

    /// The app icon that matches (nil = the primary icon). The looks keep the primary one.
    var iconName: String? { self == .graphite || self == .paper ? "AppIcon-\(rawValue.capitalized)" : nil }
    /// The app icons (Settings › Appearance › App icon): Navy is the primary one.
    static let iconThemes: [ArcTheme] = [.navy, .graphite, .paper]

    /// What the look draws behind every screen: Sky's photos, or colors (App/Sky.swift `SkyBackground`).
    var backdrop: LookBackdrop {
        switch self {
        case .sky: .photo
        // deep navy into violet into a muted mauve low down, like the sky after sunset
        case .dusk: .vertical([0x0B1226, 0x1A1A3A, 0x2E2140, 0x47303A])
        // one flat, deep navy
        case .midnight: .flat(0x101B2D)
        // a soft teal light at the top, indigo and violet below, near-black corners
        case .aurora: .mesh([0x0A0F1C, 0x0F3340, 0x0A0F1C, 0x141E3D, 0x1B2552, 0x2A1F48, 0x0A0D16, 0x101830, 0x0A0D16])
        case .navy, .graphite, .paper: .flat(colors.night)
        }
    }

    /// The widgets' background (no photos there): Sky's deep navy gradient, the other looks their own colors.
    var widgetBackdrop: LookBackdrop {
        if case .photo = backdrop { return .vertical([0x0B1B31, 0x16304F]) }
        return backdrop
    }

    /// Grey text (muted, faint) and the paper theme's sage and rose read at 4.5:1 or more on every background (1.3: the
    /// accessibility audit flagged the old faint greys at 3.2 to 3.9:1).
    var colors: ThemeColors {
        switch self {
        // Sky's words, light and kind colors on each look's own darks (all read at 4.5:1 or more: the backgrounds are
        // darker than the photo's brightest part Sky's colors were measured on)
        case .dusk:
            ThemeColors(night: 0x0B1226, deep: 0x080D1C, card: 0x1A1A3A, cardHi: 0x24224A, ink: 0xFFFFFF, muted: 0xDCE6F2,
                        faint: 0xD2DDEA, accent: 0xFFD69A, accentLight: 0xFFE9C9, accentDark: 0xF5AE70, sage: 0xA8F5E2, rose: 0xFFD0D9)
        case .midnight:
            ThemeColors(night: 0x101B2D, deep: 0x0A1220, card: 0x18263D, cardHi: 0x1F3049, ink: 0xFFFFFF, muted: 0xDCE6F2,
                        faint: 0xD2DDEA, accent: 0xFFD69A, accentLight: 0xFFE9C9, accentDark: 0xF5AE70, sage: 0xA8F5E2, rose: 0xFFD0D9)
        case .aurora:
            ThemeColors(night: 0x0A0F1C, deep: 0x070B15, card: 0x141E3D, cardHi: 0x1B2552, ink: 0xFFFFFF, muted: 0xDCE6F2,
                        faint: 0xD2DDEA, accent: 0xFFD69A, accentLight: 0xFFE9C9, accentDark: 0xF5AE70, sage: 0xA8F5E2, rose: 0xFFD0D9)
        case .sky:
            // a dusk sky: white and pale text colors, each 4.6:1 or more on the graded photo's brightest part (App/Sky.swift)
            // and on its glass; sunlight gold for schedules and Block now, cloud-top rose for limits, a cool aqua for
            // time-outs and places (the rings glow in deeper versions of these)
            ThemeColors(night: 0x0B1B31, deep: 0x07131F, card: 0x1A3150, cardHi: 0x223E63, ink: 0xFFFFFF, muted: 0xDCE6F2,
                        faint: 0xD2DDEA, accent: 0xFFD69A, accentLight: 0xFFE9C9, accentDark: 0xF5AE70, sage: 0xA8F5E2, rose: 0xFFD0D9)
        case .navy:
            ThemeColors(night: 0x0E1424, deep: 0x0A0F1C, card: 0x151D31, cardHi: 0x1B2540, ink: 0xE9E6DF, muted: 0xA3AABA,
                        faint: 0x8A92A5, accent: 0xC8A96A, accentLight: 0xE9CD92, accentDark: 0x967A46, sage: 0x8FB3A0, rose: 0xD49A8C)
        case .graphite:
            ThemeColors(night: 0x111214, deep: 0x0B0C0D, card: 0x1A1C1F, cardHi: 0x222529, ink: 0xEDEDEB, muted: 0xA3A6AB,
                        faint: 0x898D92, accent: 0xC9CDD3, accentLight: 0xF2F4F7, accentDark: 0x8D939B, sage: 0x9DB8A8, rose: 0xD6A097)
        case .paper:
            ThemeColors(night: 0xF4F1EA, deep: 0xEAE6DC, card: 0xFFFFFF, cardHi: 0xFBF8F1, ink: 0x1E2433, muted: 0x5E6573,
                        faint: 0x666D7A, accent: 0x2F4A7A, accentLight: 0x4D6799, accentDark: 0x1D2F52, sage: 0x41775E, rose: 0xAC5244)
        }
    }
}

/// 0xRRGGBB values; `night` is the background, `accent` the buttons and highlights, `sage` progress, `rose` warnings.
struct ThemeColors: Sendable {
    let night, deep, card, cardHi, ink, muted, faint, accent, accentLight, accentDark, sage, rose: UInt32

    /// Each kind of block has its own color (1.3): the accent (brass in Navy) for schedules and Block now, rose for
    /// daily limits, sage for time-outs and places. The app, the block screen and the widgets all use it.
    func kind(_ kind: RuleKind) -> UInt32 {
        switch kind {
        case .schedule: accent
        case .limit: rose
        case .timeout, .place: sage
        }
    }
}

/// A look's background: Sky's photos, one color, colors top to bottom, or a soft 3 x 3 field of colors (row by row).
/// Drawn by `LookBackdropView` (Extensions/Widgets/BlocksViews.swift, in the app and the widgets).
enum LookBackdrop: Sendable, Equatable {
    case photo
    case flat(UInt32)
    case vertical([UInt32])
    case mesh([UInt32])
}
