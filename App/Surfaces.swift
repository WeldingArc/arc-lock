// Arc Lock's surfaces: the theme's background, cards (glass in Sky), list rows, sheets, typing boxes, and side room
// on wide screens.
import SwiftUI

extension View {
    /// A native list or form on the theme's background (rows use `.listRowBackground(Palette.card)`).
    /// On a wide screen (an iPad in full screen) the rows keep a comfortable reading width in the middle.
    func themedList() -> some View {
        modifier(ReadableWidth()).scrollContentBackground(.hidden).background(Backdrop())
    }
}

/// The kind of device Arc Lock runs on, for the few lines that name it ("this iPhone", "this iPad").
enum Device {
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
}

/// Lists and forms wider than `maxWidth` get side room, so rows don't stretch edge to edge on an iPad. On an iPhone
/// (narrower) nothing changes: the extra room is zero. Measured inside the safe area, so a list inside a view that
/// already has the room doesn't get it twice.
struct ReadableWidth: ViewModifier {
    var maxWidth: CGFloat = 700
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.horizontal, max(0, (width - maxWidth) / 2))
            .onGeometryChange(for: CGFloat.self) { $0.size.width - $0.safeAreaInsets.leading - $0.safeAreaInsets.trailing } action: { width = $0 }
    }
}

struct Backdrop: View {
    /// Inside a sheet the sky is a little darker (`sheetBackground`).
    @Environment(\.skyDim) private var skyDim
    var body: some View {
        if Palette.isGlass {
            SkyBackground(dim: skyDim)
        } else {
            ZStack {
                Palette.night
                RadialGradient(colors: [Palette.brass.opacity(0.12), .clear], center: .top, startRadius: 0, endRadius: 460)
            }
            .ignoresSafeArea()
        }
    }
}

struct Card<Content: View>: View {
    var glow = false
    @ViewBuilder var content: Content
    var body: some View {
        if Palette.isGlass {
            let shape = RoundedRectangle(cornerRadius: SkyShape.cardRadius, style: .continuous)
            content
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(shape, tint: glow ? Palette.brass.opacity(0.10) : nil)
                .overlay { if glow { shape.strokeBorder(Palette.brass.opacity(0.45), lineWidth: 1) } }
        } else {
            content
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(glow ? Palette.cardHi : Palette.card))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(glow ? Palette.brass.opacity(0.45) : Palette.line, lineWidth: 1))
        }
    }
}

struct Eyebrow: View {
    let text: LocalizedStringKey
    var color = Palette.brass
    init(_ text: LocalizedStringKey, color: Color = Palette.brass) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.p(12, .medium, .caption)).tracking(2.2).textCase(.uppercase).foregroundStyle(color)
    }
}

extension View {
    /// A card: the theme's card color with soft corners, for the parts of a sheet. In Sky: a glass card.
    @ViewBuilder
    func card(padding: CGFloat = 14, color: Color = Palette.card) -> some View {
        if Palette.isGlass {
            self.padding(padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(RoundedRectangle(cornerRadius: SkyShape.cardRadius, style: .continuous))
        } else {
            self.padding(padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    /// A row of a list drawn as its own card (the lists use listRowSpacing for the gaps between them). In Sky each row
    /// is a slice of glass with no gap, so a section reads as one plate (the list rounds its ends) and the seams
    /// between slices are its dividers: no glass card per row.
    @ViewBuilder
    func cardRow(_ color: Color = Palette.card) -> some View {
        if Palette.isGlass {
            self.environment(\.onGlass, true)
                .listRowBackground(GlassRowBackground(radius: 0))
                .listRowSeparator(.hidden)      // the seam between two slices of glass is the divider
        } else {
            listRowBackground(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(color))
        }
    }

    /// The rows of a grouped section (one card color behind the section's rows). In Sky: the section's glass plate.
    @ViewBuilder
    func groupedCardRow() -> some View {
        if Palette.isGlass { cardRow() } else { listRowBackground(Palette.card) }
    }

    /// A section header in the prototype's style: small, plain case, muted. In Sky it sits on the photo, so it's
    /// white and a little heavier, with a soft shadow.
    @ViewBuilder
    func sectionHeader() -> some View {
        if Palette.isGlass {
            font(.p(13, .semibold, .footnote)).foregroundStyle(Palette.ink).textCase(nil).onSky()
        } else {
            font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted).textCase(nil)
        }
    }

    /// A part of a sheet drawn on a card of its own: `background(Palette.card, in: RoundedRectangle(…))` in the
    /// themes with colors, a glass card in Sky.
    @ViewBuilder
    func surface(cornerRadius: CGFloat = 16, color: Color = Palette.card) -> some View {
        if Palette.isGlass {
            glassSurface(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            background(color, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    /// A screen's own background inside a sheet: the theme's night color; nothing in Sky (the sheet shows the sky).
    @ViewBuilder
    func screenBackground() -> some View {
        if Palette.isGlass { self } else { background(Palette.night) }
    }

    /// A sheet's background: the theme's night color, or the sky (a little darker than the screen under it).
    @ViewBuilder
    func sheetBackground() -> some View {
        if Palette.isGlass {
            // the paler gold: toolbar buttons sit on the system's glass over the sky (gold Done measured 4.2:1)
            presentationBackground { SkyBackground(dim: SkyBackground.sheetDim) }
                .environment(\.skyDim, SkyBackground.sheetDim)
                .tint(Palette.accentLight)
        } else {
            presentationBackground(Palette.night)
        }
    }
}

/// A typing box: the raised card color with a thin border.
struct FieldBox: ViewModifier {
    var focused = false
    @Environment(\.onGlass) private var onGlass
    @ViewBuilder
    func body(content: Content) -> some View {
        let r: CGFloat = Palette.isGlass ? 14 : 12
        let shape = RoundedRectangle(cornerRadius: r, style: .continuous)
        let box = content
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
        if Palette.isGlass && !onGlass {
            // Sky, straight on the photo: a glass box of its own
            box.glassSurface(shape)
                .overlay(shape.strokeBorder(focused ? Palette.brass.opacity(0.8) : Palette.edge, lineWidth: 1))
        } else {
            box.background(Palette.cardHi, in: shape)
                .overlay(shape.strokeBorder(focused ? Palette.brass.opacity(0.8) : Palette.edge, lineWidth: 1))
        }
    }
}

extension View {
    func fieldBox(focused: Bool = false) -> some View { modifier(FieldBox(focused: focused)) }
}
