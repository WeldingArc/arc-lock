// Arc Lock's look: Apple's native lists, navigation and Liquid Glass tab bar in the system font, colored by the chosen
// theme (Shared/Themes.swift); `brass` is the theme's accent (it's brass in the original Navy theme).
// This file holds the palette; the rest of the look is in Typography, Surfaces (cards, glass, backgrounds), Controls,
// NumberViews, Formatting and ArcMark, and the Sky look in App/Sky.swift.
import SwiftUI

enum Palette {
    private static var t: ThemeColors { ArcTheme.current.colors }
    static var night: Color { Color(hex: t.night) }
    static var deep: Color { Color(hex: t.deep) }
    /// The card color. In Sky the cards themselves are glass (`card()`, `cardRow()`, `surface()`), so this is the light
    /// fill of a control inside one.
    static var card: Color { isGlass ? Color.white.opacity(0.08) : Color(hex: t.card) }
    static var cardHi: Color { isGlass ? Color.white.opacity(0.11) : Color(hex: t.cardHi) }
    static var line: Color { wash(0.08) }
    static var ink: Color { Color(hex: t.ink) }
    static var muted: Color { Color(hex: t.muted) }
    /// Secondary words straight on the photo (Sky): a brighter near-white than `muted`, so a footer still reads at 4.5:1
    /// over the bright dusk band; `muted` elsewhere and in the other themes.
    static var skyMuted: Color { isGlass ? Color(hex: 0xEEF3F9) : muted }
    static var faint: Color { Color(hex: t.faint) }
    static var brass: Color { Color(hex: t.accent) }
    static var accentLight: Color { Color(hex: t.accentLight) }
    static var accentDark: Color { Color(hex: t.accentDark) }
    static var brassSoft: Color { brass.opacity(0.14) }
    static var sage: Color { Color(hex: t.sage) }
    static var rose: Color { Color(hex: t.rose) }
    /// A faint fill or hairline that reads on the theme's background: white on dark themes, black on Paper.
    static func wash(_ opacity: Double) -> Color {
        if isGlass { return Color.white.opacity(min(1, opacity * 1.8)) }      // hairlines have glass and a photo under them
        return ArcTheme.current.isLight ? Color.black.opacity(opacity * 0.8) : Color.white.opacity(opacity)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

extension Palette {
    /// A kind of block's own color (Shared/Themes.swift): the accent (brass) for schedules, rose for daily limits, sage
    /// for time-outs and places.
    static func kind(_ k: RuleKind) -> Color { Color(hex: ArcTheme.current.colors.kind(k)) }
    /// A schedule's window that runs past midnight, on the dials.
    static var overnight: Color { accentDark }
    /// The unfilled part of a ring (on Paper the raised card color is almost the background, so a light grey).
    static var track: Color { ArcTheme.current.isLight ? Color.black.opacity(0.09) : cardHi }
    /// Borders of typing boxes and dashed rows.
    static var edge: Color { wash(0.16) }
    /// What a fade under a pinned button fades to: the night color, or in Sky a dark veil over the photo.
    static var scrim: Color { isGlass ? Color(hex: 0x060E1C, alpha: 0.94) : night }
}
