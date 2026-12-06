// Arc Lock's controls in the theme's colors: buttons, chips, day toggles, segmented choices, switches in cards, notes,
// theme swatches and app icons.
import FamilyControls
import ManagedSettings
import SwiftUI

struct BrassButton: ButtonStyle {
    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if Palette.isGlass {
            // Sky: the main action is sunlit glass (a gold tint over the glass), dark words on it
            configuration.label
                .font(.p(17, .semibold, .headline))
                .foregroundStyle(Palette.night)
                .frame(maxWidth: .infinity, minHeight: 54)
                .contentShape(Capsule())
                .glassSurface(Capsule(), interactive: true, tint: Palette.brass.opacity(configuration.isPressed ? 0.8 : 0.92))
        } else {
            configuration.label
                .font(.p(17, .medium, .headline))
                .foregroundStyle(Palette.night)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Capsule().fill(Palette.brass.opacity(configuration.isPressed ? 0.8 : 1)))
                .contentShape(Capsule())
        }
    }
}

struct GhostButton: ButtonStyle {
    var tint = Palette.ink
    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if Palette.isGlass {
            configuration.label
                .font(.p(16, .medium, .headline))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Capsule())
                .glassSurface(Capsule(), interactive: true)
        } else {
            configuration.label
                .font(.p(16, .regular, .headline))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Capsule().fill(Palette.wash(configuration.isPressed ? 0.08 : 0.03)))
                .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
                .contentShape(Capsule())
        }
    }
}

/// A theme's colors as a split circle (background and accent), ringed when chosen.
struct ThemeSwatch: View {
    let theme: ArcTheme
    var selected = false
    var body: some View {
        let c = theme.colors
        Group {
            if theme.backdrop == .photo {
                // the sky in miniature, horizon in the middle (a gradient: the theme row never decodes the photo)
                LinearGradient(colors: [Color(hex: 0x1B456D), Color(hex: 0x5F86A8), Color(hex: 0xC9A88F), Color(hex: 0x575B73), Color(hex: 0x27334E)],
                               startPoint: .top, endPoint: .bottom)
            } else if theme.isGlass {
                LookBackdropView(backdrop: theme.backdrop)      // the look's own colors
            } else {
                Circle()
                    .fill(LinearGradient(stops: [.init(color: Color(hex: c.night), location: 0.5), .init(color: Color(hex: c.accent), location: 0.5)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .frame(width: 38, height: 38)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Palette.line, lineWidth: 1))
        .padding(4)
        .overlay(Circle().strokeBorder(selected ? Palette.brass : .clear, lineWidth: 2))
    }
}

/// Up to `max` app/category/website icons from a selection, then "+N".
struct TokenIcons: View {
    let selection: FamilyActivitySelection
    var max = 6
    var demoName: String? = nil
    var body: some View {
        #if DEBUG
        if Demo.isOn, selection.isEmpty, let name = demoName, !Demo.icons(for: name).isEmpty {
            HStack(spacing: 6) {
                ForEach(Array(Demo.icons(for: name).enumerated()), id: \.offset) { _, icon in
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hue: icon.hue, saturation: 0.45, brightness: 0.62),
                                                      Color(hue: icon.hue, saturation: 0.55, brightness: 0.42)],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay(Image(systemName: icon.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.9)))
                        .frame(width: 26, height: 26)
                }
            }
        } else {
            tokens
        }
        #else
        tokens
        #endif
    }

    @ViewBuilder private var tokens: some View {
        let apps = Array(selection.applicationTokens).prefix(max)
        let cats = Array(selection.categoryTokens).prefix(Swift.max(0, max - apps.count))
        let webs = Array(selection.webDomainTokens).prefix(Swift.max(0, max - apps.count - cats.count))
        let extra = selection.itemCount - apps.count - cats.count - webs.count
        HStack(spacing: 6) {
            ForEach(Array(apps), id: \.self) { Label($0).labelStyle(.iconOnly).frame(width: 26, height: 26) }
            ForEach(Array(cats), id: \.self) { Label($0).labelStyle(.iconOnly).frame(width: 26, height: 26) }
            ForEach(Array(webs), id: \.self) { Label($0).labelStyle(.iconOnly).frame(width: 26, height: 26) }
            if extra > 0 { Text("+\(extra)").font(.p(13, .regular)).foregroundStyle(Palette.muted) }
        }
    }
}

/// Seven round day toggles in the reader's week order.
struct DayChips: View {
    @Binding var days: Set<Int>
    var disabled = false
    var color: Color = Palette.brass
    var body: some View {
        let cal = Calendar.current
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        let order = (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 + 1 }
        HStack(spacing: 4) {
            ForEach(order, id: \.self) { day in
                let on = days.contains(day)
                Button {
                    if on { days.remove(day) } else { days.insert(day) }
                } label: {
                    Text(symbols[day - 1])
                        .font(.p(14, on ? .semibold : .regular, .callout))
                        .foregroundStyle(on ? Palette.night : (Palette.isGlass ? Palette.ink : Palette.muted))
                        .frame(width: 40, height: 40)
                        .modifier(ChoiceFill(on: on, color: color, shape: Circle()))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(disabled)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityLabel(cal.standaloneWeekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .glassGroup(spacing: 0)
        .frame(maxWidth: .infinity)
    }
}

/// The fill of a choice (a day, a preset, a −/+ button): chosen = the color, else the card color. In Sky, on the bare
/// sky each one is glass of its own (chosen: glass tinted with the color); inside a glass card they're plain fills.
struct ChoiceFill<S: Shape>: ViewModifier {
    let on: Bool
    var color: Color = Palette.brass
    let shape: S
    var interactive = true
    @Environment(\.onGlass) private var onGlass
    @Environment(\.isEnabled) private var isEnabled

    @ViewBuilder
    func body(content: Content) -> some View {
        if Palette.isGlass && !onGlass && isEnabled {
            content.glassSurface(shape, interactive: interactive, tint: on ? color.opacity(0.85) : nil)
        } else if Palette.isGlass && !isEnabled {
            // Sky, switched off (a running block's days): glass doesn't take the dimming, so a faint fill instead
            content.background(shape.fill(on ? color.opacity(0.3) : Color.white.opacity(0.06)))
        } else {
            content.background(shape.fill(on ? color : Palette.card))
        }
    }
}

/// Small rounded label for a rule's state.
struct Pill: View {
    let text: String
    var tint = Palette.muted
    var icon: String?
    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
            Text(text).font(.p(12, .medium, .caption))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(tint.opacity(0.12)))
    }
}

/// A round − or + button for stepping a number (48 points, so it's easy to hit).
struct StepButton: View {
    let plus: Bool
    let label: LocalizedStringKey
    var color: Color = Palette.brass
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: plus ? "plus" : "minus")
                .font(.system(size: 20, weight: Palette.isGlass ? .medium : .regular))
                .foregroundStyle(color)
                .frame(width: 48, height: 48)
                .modifier(ChoiceFill(on: false, shape: Circle()))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .buttonRepeatBehavior(.enabled)
    }
}

/// A small rounded choice (presets like "1 hr", "7 days"): filled with the color when chosen.
struct ChipButton: View {
    let title: String
    let on: Bool
    var color: Color = Palette.brass
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.p(14, on ? (Palette.isGlass ? .semibold : .medium) : (Palette.isGlass ? .medium : .regular), .subheadline))
                .foregroundStyle(on ? Palette.night : (Palette.isGlass ? Palette.ink : Palette.muted))
                .padding(.horizontal, 13)
                .frame(minHeight: 38)
                .modifier(ChoiceFill(on: on, color: color, shape: Capsule()))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Two or three choices side by side in one capsule; the chosen one is filled with `color`.
struct SegmentedChoice<Value: Hashable>: View {
    let options: [(Value, LocalizedStringKey)]
    @Binding var value: Value
    var color: Color = Palette.brass
    var disabled = false
    /// False: no pressed look at all (the AM/PM chips in a typing box on iPad: see TimeEntry).
    var pressEffect = true
    @Environment(\.onGlass) private var onGlass

    var body: some View {
        let sky = Palette.isGlass
        let choices = HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let on = option.0 == value
                let chip = Button { value = option.0 } label: {
                    Text(option.1)
                        .font(.p(14, on ? (sky ? .semibold : .medium) : (sky ? .medium : .regular), .subheadline))
                        .foregroundStyle(on ? Palette.night : (sky ? Palette.ink : Palette.muted))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(RoundedRectangle(cornerRadius: sky ? 17 : 10, style: .continuous).fill(on ? color : .clear))
                        .contentShape(Rectangle())
                }
                Group {
                    if pressEffect { chip.buttonStyle(.plain) } else { chip.buttonStyle(StillButtonStyle()) }
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        if sky && !onGlass {
            choices.glassSurface(RoundedRectangle(cornerRadius: 20, style: .continuous)).disabled(disabled)
        } else {
            choices
                .background(RoundedRectangle(cornerRadius: sky ? 20 : 13, style: .continuous).fill(Palette.track))
                .disabled(disabled)
        }
    }
}

/// A button with no pressed look (no fade on touch-down, so nothing animates).
struct StillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// A switch in a card: its name, a short line under it, and the switch (tinted with the accent).
struct ToggleCard: View {
    let title: LocalizedStringKey
    var subtitle: String?
    @Binding var isOn: Bool
    var disabled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(isOn: $isOn) {
                Text(title).font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
            }
            .tint(Palette.brass)
            .disabled(disabled)
            if let subtitle {
                Text(subtitle).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, 60)
            }
        }
    }
}

/// A note about what can't change right now: thin accent border, light accent text.
struct LockNote: View {
    let text: String
    var icon = "lock.fill"
    var tint = Palette.brass

    @Environment(\.onGlass) private var onGlass

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Palette.isGlass ? 18 : 14, style: .continuous)
        let note = HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
            Text(text).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        if Palette.isGlass && !onGlass {
            note.glassSurface(shape)
                .overlay(shape.strokeBorder(tint.opacity(0.55), lineWidth: 1))
        } else {
            note.background(tint.opacity(0.08), in: shape)
                .overlay(shape.strokeBorder(tint.opacity(0.6), lineWidth: 1))
        }
    }
}

/// A full-width button for deleting or stopping: a card with the warning color.
struct DangerButtonStyle: ButtonStyle {
    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if Palette.isGlass {
            configuration.label
                .font(.p(16, .medium, .body))
                .foregroundStyle(Palette.rose)
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Capsule())
                .glassSurface(Capsule(), interactive: true)
        } else {
            configuration.label
                .font(.p(16, .regular, .body))
                .foregroundStyle(Palette.rose)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.card.opacity(configuration.isPressed ? 0.7 : 1)))
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

/// The small accent button inside a typing row ("Set", "Add").
struct SetButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.p(15, .medium, .subheadline))
            .foregroundStyle(Palette.night)
            .padding(.horizontal, 14)
            .frame(minWidth: 52, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Palette.brass.opacity(configuration.isPressed ? 0.8 : (enabled ? 1 : 0.4))))
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}
