// Arc Lock's look: Apple's native lists, navigation and Liquid Glass tab bar in the system font, colored by the chosen
// theme (Shared/Themes.swift); `brass` is the theme's accent (it's brass in the original Navy theme).
import FamilyControls
import ManagedSettings
import SwiftUI

enum Palette {
    private static var t: ThemeColors { ArcTheme.current.colors }
    static var night: Color { Color(hex: t.night) }
    static var deep: Color { Color(hex: t.deep) }
    static var card: Color { Color(hex: t.card) }
    static var cardHi: Color { Color(hex: t.cardHi) }
    static var line: Color { wash(0.08) }
    static var ink: Color { Color(hex: t.ink) }
    static var muted: Color { Color(hex: t.muted) }
    static var faint: Color { Color(hex: t.faint) }
    static var brass: Color { Color(hex: t.accent) }
    static var accentLight: Color { Color(hex: t.accentLight) }
    static var accentDark: Color { Color(hex: t.accentDark) }
    static var brassSoft: Color { brass.opacity(0.14) }
    static var sage: Color { Color(hex: t.sage) }
    static var rose: Color { Color(hex: t.rose) }
    /// A faint fill or hairline that reads on the theme's background: white on dark themes, black on Paper.
    static func wash(_ opacity: Double) -> Color {
        ArcTheme.current.isLight ? Color.black.opacity(opacity * 0.8) : Color.white.opacity(opacity)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

enum PWeight {
    case extraLight, light, regular, medium, semibold
    var system: Font.Weight {
        switch self {
        case .extraLight: .thin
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
    var body: some View {
        ZStack {
            Palette.night
            RadialGradient(colors: [Palette.brass.opacity(0.12), .clear], center: .top, startRadius: 0, endRadius: 460)
        }
        .ignoresSafeArea()
    }
}

struct Card<Content: View>: View {
    var glow = false
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(glow ? Palette.cardHi : Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(glow ? Palette.brass.opacity(0.45) : Palette.line, lineWidth: 1))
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

struct BrassButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.p(17, .medium, .headline))
            .foregroundStyle(Palette.night)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Capsule().fill(Palette.brass.opacity(configuration.isPressed ? 0.8 : 1)))
            .contentShape(Capsule())
    }
}

struct GhostButton: ButtonStyle {
    var tint = Palette.ink
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.p(16, .regular, .headline))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Capsule().fill(Palette.wash(configuration.isPressed ? 0.08 : 0.03)))
            .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
            .contentShape(Capsule())
    }
}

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

/// A theme's colors as a split circle (background and accent), ringed when chosen.
struct ThemeSwatch: View {
    let theme: ArcTheme
    var selected = false
    var body: some View {
        let c = theme.colors
        Circle()
            .fill(LinearGradient(stops: [.init(color: Color(hex: c.night), location: 0.5), .init(color: Color(hex: c.accent), location: 0.5)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Circle().strokeBorder(Palette.line, lineWidth: 1))
            .frame(width: 38, height: 38)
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
                        .foregroundStyle(on ? Palette.night : Palette.muted)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(on ? color : Palette.card))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(disabled)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityLabel(cal.standaloneWeekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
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

extension Set where Element == Int {
    /// "Every day", "Weekdays", "Weekends" or "Mon, Wed, Fri".
    var dayText: String {
        if count == 7 { return String(localized: "Every day") }
        if self == [2, 3, 4, 5, 6] { return String(localized: "Weekdays") }
        if self == [1, 7] { return String(localized: "Weekends") }
        let cal = Calendar.current
        let order = (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 + 1 }
        return order.filter(contains).map { cal.shortStandaloneWeekdaySymbols[$0 - 1] }.joined(separator: ", ")
    }
}

extension TimeOfDay {
    var date: Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }
    init(date: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        self.init(c.hour ?? 0, c.minute ?? 0)
    }
    var text: String { Fmt.time(date) }
    /// "9 AM" on the hour, else "9:30 AM" (the reader's clock style).
    var short: String {
        guard minute == 0 else { return text }
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("j")
        return f.string(from: date)
    }
}

func durationText(_ seconds: TimeInterval) -> String {
    let f = DateComponentsFormatter()
    f.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute]
    f.unitsStyle = .short
    f.zeroFormattingBehavior = .dropAll
    return f.string(from: max(60, seconds.rounded(.up))) ?? ""
}

func minutesText(_ minutes: Int) -> String { durationText(TimeInterval(minutes * 60)) }

/// "11 PM" on the hour, else "11:30 PM" (rows' short times, 1.3).
func shortTime(_ d: Date) -> String {
    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
    return TimeOfDay(c.hour ?? 0, c.minute ?? 0).short
}

// MARK: - 1.3: the arc look (prototype v6, build/prototype-1.3)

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
}

/// The sizes of the big, thin numbers inside dials and at the start of rows.
enum NumberSize {
    case dial, row, sheet
    var number: CGFloat { switch self { case .dial: 40; case .row: 21; case .sheet: 30 } }
    var unit: CGFloat { switch self { case .dial: 15; case .row: 13; case .sheet: 14 } }
    var weight: PWeight { switch self { case .dial, .sheet: .extraLight; case .row: .light } }
}

/// "8 hr", "45 min" or "1 hr" + "30 min" under it: a big thin number with its unit small beside it (the prototype's
/// bigDur). Hours and minutes are words of their own, so Korean reads "8 시간".
struct DurationNumber: View {
    let minutes: Int
    var size: NumberSize = .dial
    var color: Color = Palette.ink
    /// One line ("1 hr 30 min") instead of the minutes under the hours.
    var oneLine = false

    var body: some View {
        let h = minutes / 60, m = minutes % 60
        if minutes < 60 {
            NumberUnit(number: "\(minutes)", unit: String(localized: "min"), size: size, color: color)
        } else if oneLine || m == 0 {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                NumberUnit(number: "\(h)", unit: String(localized: "hr"), size: size, color: color)
                if m > 0 { NumberUnit(number: "\(m)", unit: String(localized: "min"), size: size, color: color) }
            }
        } else {
            VStack(spacing: 0) {
                NumberUnit(number: "\(h)", unit: String(localized: "hr"), size: size, color: color)
                Text("\(m) min").font(.p(size == .dial ? 18 : 15, .light)).monospacedDigit().foregroundStyle(color)
            }
        }
    }
}

/// A number with a small unit after it ("150 m", "7 days").
struct NumberUnit: View {
    let number: String
    let unit: String
    var size: NumberSize = .dial
    var color: Color = Palette.ink

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(verbatim: number)
                .font(.p(size.number, size.weight, .largeTitle))
                .monospacedDigit()
                .tracking(-0.5)
                .foregroundStyle(color)
            Text(verbatim: unit)
                .font(.p(size.unit, .regular, .footnote))
                .foregroundStyle(size == .row ? color.opacity(0.85) : Palette.muted)
                .padding(.trailing, 4)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

extension View {
    /// A card: the theme's card color with soft corners, for the parts of a sheet.
    func card(padding: CGFloat = 14, color: Color = Palette.card) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// A row of a list drawn as its own card (the lists use listRowSpacing for the gaps between them).
    func cardRow(_ color: Color = Palette.card) -> some View {
        listRowBackground(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(color))
    }

    /// A section header in the prototype's style: small, plain case, muted.
    func sectionHeader() -> some View {
        font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted).textCase(nil)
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
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(color)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Palette.card))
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
                .font(.p(14, on ? .medium : .regular, .subheadline))
                .foregroundStyle(on ? Palette.night : Palette.muted)
                .padding(.horizontal, 13)
                .frame(minHeight: 38)
                .background(Capsule().fill(on ? color : Palette.card))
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

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let on = option.0 == value
                Button { value = option.0 } label: {
                    Text(option.1)
                        .font(.p(14, on ? .medium : .regular, .subheadline))
                        .foregroundStyle(on ? Palette.night : Palette.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? color : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Palette.track))
        .disabled(disabled)
    }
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

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
            Text(text).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(0.6), lineWidth: 1))
    }
}

/// A full-width button for deleting or stopping: a card with the warning color.
struct DangerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.p(16, .regular, .body))
            .foregroundStyle(Palette.rose)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.card.opacity(configuration.isPressed ? 0.7 : 1)))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// A typing box: the raised card color with a thin border.
struct FieldBox: ViewModifier {
    var focused = false
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
            .background(Palette.cardHi, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(focused ? Palette.brass.opacity(0.8) : Palette.edge, lineWidth: 1))
    }
}

extension View {
    func fieldBox(focused: Bool = false) -> some View { modifier(FieldBox(focused: focused)) }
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
