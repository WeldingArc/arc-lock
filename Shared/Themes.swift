// The looks (Settings › Appearance). The choice lives in the App Group so the block screen and the usage line
// match the app. tools/make_phone_icon.swift draws the app icons and block-screen marks in the same colors.
// Sky (sky-glass draft, 2026-12-04): a photo of the sky above the clouds behind every screen, Liquid Glass surfaces and
// glowing dials (App/Theme.swift, App/Sky.swift). It has no app icon of its own.
import Foundation

enum ArcTheme: String, CaseIterable, Identifiable, Sendable {
    case sky, navy, graphite, forest, plum, paper

    static let key = "theme"
    var id: String { rawValue }

    /// The look until one is picked (Sky on this branch; Navy & Brass before it).
    static let standard: ArcTheme = .sky

    /// The chosen theme (`standard` until one is picked).
    static var current: ArcTheme {
        get { AppGroup.defaults.string(forKey: key).flatMap(ArcTheme.init(rawValue:)) ?? standard }
        set { AppGroup.defaults.set(newValue.rawValue, forKey: key) }
    }

    var name: String {
        switch self {
        case .sky: String(localized: "Sky")
        case .navy: String(localized: "Navy")
        case .graphite: String(localized: "Graphite")
        case .forest: String(localized: "Forest")
        case .plum: String(localized: "Plum")
        case .paper: String(localized: "Paper")
        }
    }

    var isLight: Bool { self == .paper }
    /// The photo look: glass surfaces over the sky (App/Sky.swift).
    var isSky: Bool { self == .sky }

    /// The app icon that matches (nil = the primary icon). Sky keeps the primary one.
    var iconName: String? { self == .navy || self == .sky ? nil : "AppIcon-\(rawValue.capitalized)" }
    /// The themes with an app icon of their own (Settings › Appearance › App icon).
    static var iconThemes: [ArcTheme] { allCases.filter { $0 != .sky } }

    /// Grey text (muted, faint) and the paper theme's sage and rose read at 4.5:1 or more on every background (1.3: the
    /// accessibility audit flagged the old faint greys at 3.2 to 3.9:1).
    var colors: ThemeColors {
        switch self {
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
        case .forest:
            ThemeColors(night: 0x0D1813, deep: 0x08110C, card: 0x14241C, cardHi: 0x1B2F25, ink: 0xE7ECE4, muted: 0x9EAEA3,
                        faint: 0x87978C, accent: 0xA8CBA0, accentLight: 0xD3E8C9, accentDark: 0x6F9468, sage: 0x9FC3B5, rose: 0xD9A08F)
        case .plum:
            ThemeColors(night: 0x170F1C, deep: 0x100A14, card: 0x21162A, cardHi: 0x2A1D35, ink: 0xEFE6EA, muted: 0xAE9FB0,
                        faint: 0x948697, accent: 0xE0A9A0, accentLight: 0xF4CFC8, accentDark: 0xA9726B, sage: 0x9FBFAE, rose: 0xE88C84)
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
