// The screen-time widget's views, small and medium: today's screen time against yesterday's by the same hour (a ring
// that fills with today's use, sage while it's under yesterday and rose once it's over; a dot where yesterday was by
// now), and this week's against last week's (medium: a bar a day, last week's faint behind). Counted by the usage
// tracker on this iPhone in 5-minute steps (UsageTracker). Also built into the app for the Debug gallery.
import SwiftUI
import WidgetKit

struct ScreenTimeEntry: TimelineEntry {
    let date: Date
    let snapshot: ScreenTimeSnapshot
    let theme: ArcTheme

    static func at(_ date: Date) -> ScreenTimeEntry {
        ScreenTimeEntry(date: date, snapshot: ScreenTimeSummary.snapshot(now: date), theme: .current)
    }

    /// The widget gallery's preview.
    static var sample: ScreenTimeEntry {
        ScreenTimeEntry(date: Date(), snapshot: ScreenTimeSnapshot(
            on: true, paused: false, today: .init(now: 130, before: 150), yesterday: 245, countingSince: nil,
            week: .init(now: 14 * 60 + 20, before: 16 * 60 + 25), days: [190, 210, 175, 130, nil, nil, nil],
            lastDays: [230, 200, 240, 245, 260, 180, 150], todayIndex: 3,
            weekdays: Calendar.current.veryShortStandaloneWeekdaySymbols), theme: .current)
    }
}

struct ScreenTimeWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: ScreenTimeEntry
    /// Set by the app's gallery (outside WidgetKit the environment always says small).
    var family: WidgetFamily? = nil
    private var c: WidgetPalette { WidgetPalette(entry.theme) }

    var body: some View {
        Group {
            if !entry.snapshot.on {
                VStack(spacing: 8) {
                    Image(systemName: "chart.bar").font(.system(size: 24, weight: .light)).foregroundStyle(c.accent)
                    widgetText("Screen time").font(.system(size: 13, weight: .medium)).foregroundStyle(c.ink)
                    widgetText("Turn it on in Arc Lock Settings.").font(.system(size: 11)).foregroundStyle(c.muted)
                        .multilineTextAlignment(.center)
                }
            } else if (family ?? environmentFamily) == .systemMedium {
                HStack(spacing: 14) {
                    ScreenTimeDial(s: entry.snapshot, c: c).frame(maxWidth: 128)
                    ScreenTimeWeek(s: entry.snapshot, c: c).frame(maxWidth: .infinity)
                }
            } else {
                ScreenTimeDial(s: entry.snapshot, c: c)
            }
        }
        .containerBackground(for: .widget) { WidgetBackground(c: c) }
    }
}

/// Today: the ring, today's time inside, "Screen time" and how it compares with yesterday below.
struct ScreenTimeDial: View {
    let s: ScreenTimeSnapshot
    let c: WidgetPalette
    private let size: CGFloat = 86
    private let line: CGFloat = 6

    /// Today's ring is measured against yesterday's whole day (or 4 hours, the first days).
    private var scale: Int { max(s.yesterday ?? 0, s.today.now, 240) }
    private var over: Bool { s.today.before.map { s.today.now > $0 + 4 } ?? false }

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                WidgetTrack(c: c, line: line)
                if c.glass {
                    WidgetLight(shape: Circle().trim(from: 0, to: CGFloat(s.today.now) / CGFloat(scale)), color: over ? c.rose : c.sage, line: line)
                        .rotationEffect(.degrees(-90))
                } else {
                    Circle().trim(from: 0, to: CGFloat(s.today.now) / CGFloat(scale))
                        .stroke(over ? c.rose : c.sage, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                }
                if let before = s.today.before, before > 0 { yesterdayDot(CGFloat(before) / CGFloat(scale)) }
                VStack(spacing: 0) {
                    Text(widgetClock(s.today.now)).font(c.number(24, .thin)).monospacedDigit().foregroundStyle(c.ink)
                        .minimumScaleFactor(0.6).lineLimit(1)
                    widgetText("today").font(.system(size: 9)).foregroundStyle(c.muted)
                }
                .padding(12)
            }
            .frame(width: size, height: size)
            VStack(spacing: 1) {
                widgetText("Screen time").font(.system(size: 13, weight: .medium)).foregroundStyle(c.ink)
                detail.font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func yesterdayDot(_ fraction: CGFloat) -> some View {
        let angle = Angle.degrees(Double(min(1, fraction)) * 360 - 90)
        let r = c.glass ? size / 2 : (size - line) / 2      // glass looks: on the hairline's middle
        return Circle().fill(c.ink).frame(width: line - 1, height: line - 1)
            .offset(x: r * CGFloat(cos(angle.radians)), y: r * CGFloat(sin(angle.radians)))
    }

    @ViewBuilder private var detail: some View {
        if s.paused {
            widgetText("Paused: too many blocks.").foregroundStyle(c.muted)
        } else if let before = s.today.before {
            let diff = s.today.now - before
            if abs(diff) < 5 {
                widgetText("about the same as yesterday").foregroundStyle(c.muted)
            } else if diff < 0 {
                widgetText("\(widgetHours(-diff)) less than yesterday").foregroundStyle(c.sage)
            } else {
                widgetText("\(widgetHours(diff)) more than yesterday").foregroundStyle(c.rose)
            }
        } else if let since = s.countingSince {
            widgetText("counting since \(Text(since, style: .time))").foregroundStyle(c.muted)
        } else if s.yesterdayPartial {
            widgetText("first full day").foregroundStyle(c.muted)
        } else {
            widgetText("first day").foregroundStyle(c.muted)
        }
    }
}

/// This week: its total and how it compares with last week, and a bar a day (last week's faint behind).
struct ScreenTimeWeek: View {
    let s: ScreenTimeSnapshot
    let c: WidgetPalette

    private var top: Int { max(60, (s.days.compactMap { $0 } + s.lastDays.compactMap { $0 }).max() ?? 60) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                widgetText("This week").font(.system(size: 11)).foregroundStyle(c.muted)
                Text(widgetHours(s.week.now)).font(c.number(19, .light)).monospacedDigit().foregroundStyle(c.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
                comparison.font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.7)
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<7, id: \.self) { i in
                    VStack(spacing: 3) {
                        ZStack(alignment: .bottom) {
                            bar(s.lastDays[safe: i] ?? nil, color: c.track)
                            bar(s.days[safe: i] ?? nil, color: i == s.todayIndex ? c.accent : c.sage.opacity(0.85))
                        }
                        .frame(height: 46)
                        Text(s.weekdays[safe: i] ?? "").font(.system(size: 9))
                            .foregroundStyle(i == s.todayIndex ? c.ink : c.muted)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func bar(_ minutes: Int?, color: Color) -> some View {
        Capsule().fill(color)
            .frame(width: 7, height: minutes.map { max(3, 46 * CGFloat($0) / CGFloat(top)) } ?? 0)
            .widgetAccentable()
    }

    @ViewBuilder private var comparison: some View {
        if s.paused {
            Text(verbatim: " ")                 // the dial says why
        } else if let before = s.week.before {
            let diff = s.week.now - before
            if abs(diff) < 15 {
                widgetText("about the same as last week").foregroundStyle(c.muted)
            } else if diff < 0 {
                widgetText("\(widgetHours(-diff)) less than last week").foregroundStyle(c.sage)
            } else {
                widgetText("\(widgetHours(diff)) more than last week").foregroundStyle(c.rose)
            }
        } else if let since = s.weekSince {
            widgetText("counting since \(Text(since, format: .dateTime.weekday(.wide)))").foregroundStyle(c.muted)
        } else if s.lastWeekPartial {
            widgetText("first full week").foregroundStyle(c.muted)
        } else {
            widgetText("first week").foregroundStyle(c.muted)
        }
    }
}

/// "2:10" for 2 hours 10 minutes.
func widgetClock(_ minutes: Int) -> String { String(format: "%d:%02d", max(0, minutes) / 60, max(0, minutes) % 60) }

/// "14h 20m" in the reader's language.
func widgetHours(_ minutes: Int) -> String {
    let f = DateComponentsFormatter()
    f.allowedUnits = minutes >= 60 ? [.hour, .minute] : [.minute]
    f.unitsStyle = .abbreviated
    f.zeroFormattingBehavior = .dropAll
    return Fmt.whole(f.string(from: TimeInterval(max(0, minutes) * 60)) ?? "\(minutes)m")
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
