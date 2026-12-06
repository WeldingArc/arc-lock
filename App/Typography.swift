// Arc Lock's type: Apple's system font scaled with the reader's text size (`.p`), Sky's serif for big numbers
// (`.display`), and the small hint under a control.
import SwiftUI

enum PWeight {
    case extraLight, light, regular, medium, semibold
    var system: Font.Weight {
        switch self {
        // Sky: no hairline weights over the photo (thin Korean breaks up first)
        case .extraLight: Palette.isGlass ? .light : .thin
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        }
    }
}

extension Font {
    /// Apple's system font (San Francisco), scaled with the reader's text size like `style`. The root view redraws
    /// when the text size changes (RootView), so every size follows it.
    static func p(_ size: CGFloat, _ weight: PWeight = .regular, _ style: Font.TextStyle = .body) -> Font {
        .system(size: UIFontMetrics(forTextStyle: style.uiKit).scaledValue(for: size), weight: weight.system)
    }
}

extension Font {
    /// Big numbers and the dial's state word. In Sky they're set in Apple's serif (New York), the look's one display
    /// face; everything you read stays in the system sans. Elsewhere exactly `p`.
    static func display(_ size: CGFloat, _ weight: PWeight = .light, _ style: Font.TextStyle = .largeTitle) -> Font {
        guard Palette.isGlass else { return .p(size, weight, style) }
        // (New York's 7 at these sizes is a plain flat-top 7 that looks much like the sans one: it is the serif)
        return .system(size: UIFontMetrics(forTextStyle: style.uiKit).scaledValue(for: size), weight: weight.system, design: .serif)
    }
}

extension Font.TextStyle {
    var uiKit: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

extension Text {
    /// The small centered hint under a control ("Drag the ring, or tap the number to type.").
    func hint() -> some View {
        font(.p(13, .regular, .footnote)).foregroundStyle(Palette.skyMuted).onSky(strong: true).multilineTextAlignment(.center)
    }
}
