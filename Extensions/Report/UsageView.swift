// The usage line under a daily limit or a time-out. Drawn by the report extension on a device; the app draws the
// same view with sample numbers for demo screenshots.
import SwiftUI

struct UsageSummary: Equatable {
    /// Minutes counted today (for a daily limit: since `since`, the same count that locks it).
    var minutes: Int
    /// The daily limit, when the block is one.
    var limit: Int?
    /// When a daily limit started counting, if not at midnight (a reset time, or a reset time changed today).
    var since: Date?

    static func context(slot: Int) -> String { "slot.\(slot)" }
}

/// A daily limit's minutes left, big and thin in the limit color (rose): "13 min left", or "0 min left" once it's used
/// up. Drawn by the report extension at the start of the limit's row on the Blocks list.
struct UsageLeftView: View {
    let usage: UsageSummary
    /// Frames narrower than this get the number instead of the line.
    static let maxWidth: CGFloat = 130

    var body: some View {
        let left = max(0, (usage.limit ?? 0) - usage.minutes)
        let rose = Color(.sRGB, red: Double((ArcTheme.current.colors.rose >> 16) & 0xFF) / 255,
                         green: Double((ArcTheme.current.colors.rose >> 8) & 0xFF) / 255,
                         blue: Double(ArcTheme.current.colors.rose & 0xFF) / 255)
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(verbatim: "\(left)")
                .font(.system(size: 21, weight: .light))
                .monospacedDigit()
            Text(String(localized: "min left"))
                .font(.system(size: 13))
        }
        .foregroundStyle(rose)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct UsageView: View {
    let usage: UsageSummary

    /// 1.3: given a narrow frame (the start of a daily limit's row on the Blocks list), the same count is drawn as a
    /// big "13 min left" (UsageLeftView); a report extension may declare only 20 scenes, so both use one.
    var body: some View {
        GeometryReader { g in
            if g.size.width < UsageLeftView.maxWidth, usage.limit != nil {
                UsageLeftView(usage: usage)
            } else {
                line
            }
        }
    }

    // the chosen theme's colors (Shared/Themes.swift)
    private static func color(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    private static var sage: Color { color(ArcTheme.current.colors.sage) }
    private static var rose: Color { color(ArcTheme.current.colors.rose) }
    private static var faint: Color { color(ArcTheme.current.colors.faint) }
    private static var track: Color { ArcTheme.current.isLight ? .black.opacity(0.06) : .white.opacity(0.07) }

    private var line: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let limit = usage.limit, limit > 0 {
                let part = min(1, Double(usage.minutes) / Double(limit))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Self.track)
                        if part > 0 {
                            Capsule().fill(part >= 1 ? Self.rose : Self.sage).frame(width: max(5, g.size.width * part))
                        }
                    }
                }
                .frame(height: 5)
            }
            Text(caption)
                .font(.caption)
                .foregroundStyle(Self.faint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private var caption: String {
        let used = Self.duration(usage.minutes)
        guard let limit = usage.limit else {
            if let since = usage.since {
                return String(localized: "\(used) since \(since.formatted(date: .omitted, time: .shortened))")
            }
            return usage.minutes == 0 ? String(localized: "Not used yet today") : String(localized: "\(used) used today")
        }
        let left = max(0, limit - usage.minutes)
        let leftText = left == 0 ? String(localized: "none left") : String(localized: "\(Self.duration(left)) left")
        if let since = usage.since {
            return String(localized: "\(used) since \(since.formatted(date: .omitted, time: .shortened)) · \(leftText)")
        }
        return String(localized: "\(used) used today · \(leftText)")
    }

    /// "0 min", "42 min", "1 hr 5 min".
    static func duration(_ minutes: Int) -> String {
        let f = DateComponentsFormatter()
        f.allowedUnits = minutes >= 60 ? [.hour, .minute] : [.minute]
        f.unitsStyle = .short
        f.zeroFormattingBehavior = minutes == 0 ? .default : .dropAll
        return Fmt.whole(f.string(from: TimeInterval(minutes * 60)) ?? "\(minutes) min")
    }
}
