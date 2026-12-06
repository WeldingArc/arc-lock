import DeviceActivity
import FamilyControls
import SwiftUI
import UIKit

enum EditorTarget: Identifiable, Hashable {
    case new(RuleKind)
    case edit(UUID)
    var id: String {
        switch self { case .new(let k): return "new-\(k.rawValue)"; case .edit(let id): return id.uuidString }
    }
}

/// Home (1.3): today on a 24-hour dial, what's blocking now, what isn't, and Lock in. Block now floats above the tabs.
struct HomeTab: View {
    @EnvironmentObject private var model: AppModel
    let openBlockNow: () -> Void
    @State private var showLockIn = false
    @State private var editing: EditorTarget?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 6) {
                        topLine
                        if model.lockInActive, let until = model.state.lockInUntil {
                            LockNote(text: String(localized: "Locked in through \(Fmt.lastDay(endingAt: until)). Rules can only get stricter."),
                                     icon: "lock.shield")
                                .padding(.top, 6)
                        }
                        HomeDial(arcs: arcs, now: minute(of: model.now), status: DialCenter.words(model).joined(separator: ", "),
                                 open: open) { DialCenter() }
                            .padding(.vertical, 8)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))

                let blocking = model.blockingNow
                Section {
                    if blocking.isEmpty {
                        Text("Nothing is blocked right now.").font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(Array(blocking.enumerated()), id: \.offset) { _, b in
                        Button { if let r = b.rule { editing = .edit(r.id) } else { openBlockNow() } } label: {
                            HomeRow(ring: b.rule.map { ring($0, until: b.until) } ?? sessionRing,
                                    name: { if let r = b.rule { BlockName(rule: r) } else { Text("Block now") } },
                                    detail: [blockingText(b)], trailing: nil, lit: true)
                        }
                        .buttonStyle(.plain)
                        .cardRow()
                    }
                } header: {
                    Text("Blocking now").sectionHeader()
                }

                let others = model.state.rules.filter { r in !blocking.contains { $0.rule?.id == r.id } }
                if !others.isEmpty {
                    Section {
                        ForEach(others) { r in
                            Button { editing = .edit(r.id) } label: {
                                HomeRow(ring: ring(r), name: { BlockName(rule: r) }, detail: BlockSummary.lines(r.plan),
                                        trailing: idleStatus(r))
                            }
                            .buttonStyle(.plain)
                            .cardRow()
                        }
                    } header: {
                        Text("Not blocking now").sectionHeader()
                    }
                }

                LockInSection { showLockIn = true }
            }
            .listRowSpacing(Palette.isGlass ? 0 : 6)      // Sky: one glass plate per section
            .themedList()
            .blockNowButton(openBlockNow)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showLockIn) { LockInSheet().environmentObject(model) }
            .sheet(item: $editing) { target in RuleEditor(target: target).environmentObject(model) }
            #if DEBUG
            .onAppear {
                if Demo.shot == "lockin" || Demo.shot == "lockin-confirm" { showLockIn = true }
                if Demo.shot == "home-edit" { editing = .edit(Demo.study) }
            }
            #endif
        }
    }

    /// "Arc Lock" and today's date and time.
    private var topLine: some View {
        HStack {
            Text(verbatim: "Arc Lock")
            Spacer()
            Text(verbatim: "\(Self.day(model.now)) · \(Fmt.time(model.now))")
        }
        .font(.p(14, .regular, .subheadline))
        .foregroundStyle(Palette.skyMuted).onSky(strong: true)
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }

    static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("EEEMMMd")
        return Fmt.whole(f.string(from: d))
    }

    private func minute(of d: Date) -> Double {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: d)
        return Double((c.hour ?? 0) * 60 + (c.minute ?? 0)) + Double(c.second ?? 0) / 60
    }

    private func open(_ t: DialArc.Target) {
        switch t {
        case .rule(let id): editing = .edit(id)
        case .session: openBlockNow()
        }
    }

    /// Today's schedule hours (and last night's tail), a running Block now and time-out breaks.
    private var arcs: [DialArc] {
        let cal = Calendar.current
        let today = cal.component(.weekday, from: model.now)
        let yesterday = today == 1 ? 7 : today - 1
        var out: [DialArc] = []
        for r in model.schedules where r.plan.isOn {
            let s = r.plan.start.minutes, len = ScheduleMath.length(r.plan.start, r.plan.end)
            let overnight = s + len > 1440
            var color = overnight ? Palette.overnight : Palette.kind(.schedule)
            if case .stopped = model.status(r) { color = color.opacity(0.4) }
            let label = "\(r.plan.displayName): \(BlockSummary.text(r.plan))"
            if r.plan.days.contains(today) {
                out.append(DialArc(id: "\(r.id)-today", ring: .outer, start: Double(s), length: Double(min(len, 1440 - s)),
                                   color: color, target: .rule(r.id), label: label))
            }
            if overnight, r.plan.days.contains(yesterday) {
                out.append(DialArc(id: "\(r.id)-tail", ring: .outer, start: 0, length: Double(s + len - 1440),
                                   color: color, target: .rule(r.id), label: label))
            }
        }
        let now = minute(of: model.now)
        if let s = model.activeSession {
            let left = s.endsAt.timeIntervalSince(model.now) / 60
            out.append(DialArc(id: "session", ring: .session, start: now, length: min(left, 1440 - now), color: Palette.accentLight,
                               target: .session, label: String(localized: "Block now until \(Fmt.moment(s.endsAt, now: model.now))")))
        }
        for r in model.timeouts {
            if case .onBreak(let until) = model.status(r) {
                let end = minute(of: until), len = Double(r.plan.breakMinutes)
                out.append(DialArc(id: "\(r.id)-break", ring: .pause, start: end - len < 0 ? end - len + 1440 : end - len, length: len,
                                   color: Palette.kind(.timeout), target: .rule(r.id),
                                   label: String(localized: "\(r.plan.displayName): on a break, back \(Fmt.time(until))")))
            }
        }
        return out
    }

    /// A row's ring (direction A). `until`: when a block that's locking now opens (a time-out's break left).
    private func ring(_ r: Rule, until: Date? = nil) -> MiniRing.Style {
        switch r.plan.kind {
        case .schedule:
            .schedule(start: r.plan.start.minutes, length: ScheduleMath.length(r.plan.start, r.plan.end), now: minute(of: model.now))
        case .limit:
            if case .reached = model.status(r) { .limit(used: 1) } else { .limit(used: Double(model.usageLevel(r)) / 10) }
        case .timeout:
            .timeout(use: r.plan.limitMinutes, pause: r.plan.breakMinutes, progress: Double(model.usageLevel(r)) / 10,
                     breakLeft: until.map { min(1, max(0, $0.timeIntervalSince(model.now)) / Double(max(r.plan.breakMinutes, 1) * 60)) })
        case .place: .place
        }
    }

    /// Block now's row: its stopwatch, with the time left of its length.
    private var sessionRing: MiniRing.Style {
        guard let s = model.activeSession else { return .session(left: 1) }
        let total = s.endsAt.timeIntervalSince(s.startedAt), left = s.endsAt.timeIntervalSince(model.now)
        return .session(left: total > 0 ? min(1, max(0, left / total)) : 1)
    }

    private func blockingText(_ b: (name: String, until: Date, kind: RuleKind?, rule: Rule?)) -> String {
        if b.until == .distantFuture { return String(localized: "until you leave") }
        let when = shortMoment(b.until, now: model.now)
        switch b.kind {
        case .timeout: return String(localized: "on a break, back \(when)")
        case .limit: return String(localized: "used up, opens \(when)")
        default: return String(localized: "until \(when)")
        }
    }

    /// The short state at the end of a row for a block that isn't blocking.
    private func idleStatus(_ r: Rule) -> (String, Color) {
        let tint = Palette.kind(r.plan.kind)
        switch model.status(r) {
        case .off: return (String(localized: "Off"), Palette.faint)
        case .waiting(let next):
            guard let next else { return (String(localized: "No days"), Palette.faint) }
            // when it starts, short ("11 PM", "Mon 9 AM"), so the row stays one height
            return (shortMoment(next, now: model.now), Calendar.current.isDate(next, inSameDayAs: model.now) ? Palette.muted : Palette.faint)
        case .counting: return (String(localized: "Counting"), tint)
        case .resting: return (String(localized: "Not today"), Palette.faint)
        case .stopped(let until): return (String(localized: "Stopped until \(shortMoment(until, now: model.now))"), Palette.faint)
        case .away: return model.isAtPlace(r) ? (String(localized: "Done for now"), Palette.faint) : (String(localized: "Away"), Palette.muted)
        case .running, .reached, .onBreak, .atPlace: return (String(localized: "On now"), tint)
        }
    }
}

/// The middle of the Home dial: Locked or Unlocked, and the next change.
private struct DialCenter: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        let blocks = model.blockingNow, words = Self.words(model)
        VStack(spacing: 4) {
            Text(verbatim: words[0])
                .font(.display(blocks.isEmpty ? 34 : 40, .extraLight, .largeTitle))
                .tracking(-0.5)
                .foregroundStyle(Palette.ink)
                .onSky(strong: true)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(verbatim: words[1])
                .font(.p(13, .regular, .footnote))
                // Sky: the paler gold, over the bright day sky
                .foregroundStyle(blocks.isEmpty ? Palette.muted : Palette.isGlass ? Palette.accentLight : Palette.brass)
                .onSky(strong: true)
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.8)
        }
        .accessibilityHidden(true)      // the dial reads them as its value
    }

    /// The two lines: Locked or Unlocked, and what changes next.
    @MainActor static func words(_ model: AppModel) -> [String] {
        let blocks = model.blockingNow
        let title = blocks.isEmpty ? String(localized: "Unlocked") : String(localized: "Locked")
        let sub: String
        if let first = blocks.first {
            sub = first.until == .distantFuture ? String(localized: "Until you leave")
                                                : String(localized: "Next unlock \(Fmt.moment(first.until, now: model.now))")
        } else if model.state.rules.isEmpty {
            sub = String(localized: "Nothing is blocked yet.")
        } else if let next = model.nextStart {
            sub = String(localized: "Next lock at \(Fmt.moment(next.at, now: model.now))")
        } else {
            sub = String(localized: "Nothing else today")
        }
        return [title, sub]
    }
}

/// A Home row: a small ring, the block's name, a line about it, and its state at the end.
private struct HomeRow<Name: View>: View {
    let ring: MiniRing.Style
    @ViewBuilder let name: () -> Name
    /// The line under the name, longest first: the row shows the first that fits (FittingLine).
    let detail: [String]
    let trailing: (String, Color)?
    /// Locking now: its ring is lit (Sky); the others are etched lines.
    var lit = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var rowHeight = BlockRowSize.height
    @ScaledMetric(relativeTo: .body) private var nameRoom = BlockRowSize.nameRoom
    @ScaledMetric(relativeTo: .subheadline) private var growth: CGFloat = 1

    var body: some View {
        // as in BlockRow: the status keeps its width while the name's column has room, else it takes two or three lines
        RowColumns(wordsRoom: nameRoom, statusHeight: rowHeight - 2 * BlockRowSize.padding) {
            MiniRing(style: ring, lit: lit)
            VStack(alignment: .leading, spacing: 2) {
                name().font(.p(16, .medium, .body)).foregroundStyle(Palette.ink).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                Group {
                    if typeSize.isAccessibilitySize { Text(detail[0]) } else { FittingLine(lines: detail) }
                }
                .font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : BlockRowSize.lineScale(growth: growth))
                if typeSize.isAccessibilitySize, let (t, c) = trailing {
                    Text(t).font(.p(13, .regular, .footnote)).foregroundStyle(c)
                }
            }
            if !typeSize.isAccessibilitySize, let (t, c) = trailing {
                Text(t).font(.p(13, .regular, .footnote)).foregroundStyle(c).multilineTextAlignment(.trailing)
                    .lineLimit(3).minimumScaleFactor(0.8)
            }
        }
        .padding(.vertical, BlockRowSize.padding)
        .frame(minHeight: typeSize.isAccessibilitySize ? nil : rowHeight)
        .contentShape(Rectangle())
    }
}

/// The Lock in row, the same on Home and Blocks: opens Lock in, or says how long the lock-in holds (it can be made
/// longer from there).
struct LockInSection: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    var bordered = false
    let open: () -> Void

    var body: some View {
        Section {
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(Palette.brass)
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        if model.lockInActive, let until = model.state.lockInUntil {
                            Text("Locked in through \(Fmt.lastDay(endingAt: until))").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                            Text("Rules can only get stricter.")
                                .font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 2).minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.8)
                        } else {
                            Text("Lock in").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                            Text("Freeze every rule for days.")
                                .font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 2).minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.8)
                        }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.faint)
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(model.lockInActive && model.state.lockInUntil != nil
                                ? Text("Locked in through \(Fmt.lastDay(endingAt: model.state.lockInUntil!))") : Text("Lock in"))
            .accessibilityHint(model.lockInActive ? Text("No early exit. You can still add blocks and make them stricter.")
                                                  : Text("Freeze every rule for days. No early exit."))
            .modifier(LockInRowBackground(bordered: bordered))
        }
    }
}

/// The Lock in row's card: the card color (with a border on Blocks), or glass in Sky.
private struct LockInRowBackground: ViewModifier {
    let bordered: Bool
    @ViewBuilder
    func body(content: Content) -> some View {
        if Palette.isGlass {
            content.cardRow()
        } else {
            content.listRowBackground(
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.card)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(bordered ? Palette.edge : .clear, lineWidth: 1))
            )
        }
    }
}

/// A block in a few words ("Weekdays, 9 AM to 5 PM", "1 hr a day", "20 min use, 10 min break", "While you're there").
enum BlockSummary {
    /// One short line (Josh, 2026-12-06: "block size must be uniform … it is too word heavy"): "Mon–Sat · 9 AM–5 PM",
    /// "30 min a day · Weekdays", "20 min use · 10 min break", "Library +1 · Until you leave". The reset time and the
    /// rest are in the editor.
    static func text(_ p: RulePlan) -> String { lines(p)[0] }

    /// The same line, longest first, each one shorter: a row shows the first that fits on its one line, so nothing is cut
    /// off on a narrower phone or in Korean ("Central Library +1 · Until you leave · Weekdays", then without the days,
    /// then the place alone). The shortest one shrinks a little when even it doesn't fit (RowColumns keeps it room).
    static func lines(_ p: RulePlan) -> [String] {
        let days = p.days.count == 7 ? nil : p.days.dayText
        func join(_ parts: String?...) -> String { parts.compactMap { $0 }.joined(separator: " · ") }
        switch p.kind {
        case .schedule:
            let hours = String(localized: "\(p.start.short)–\(p.end.short)")
            return [String(localized: "\(p.days.dayText) · \(p.start.short)–\(p.end.short)"), hours]
        case .limit:
            let a = String(localized: "\(minutesText(p.limitMinutes)) a day")
            return [join(a, days), a]
        case .timeout:
            // the row's number already says use + break ("20+10")
            let a = String(localized: "\(minutesText(p.limitMinutes)) use · \(minutesText(p.breakMinutes)) break")
            return [join(a, days), a, String(localized: "\(minutesText(p.breakMinutes)) break")]
        case .place:
            let place: String? = switch p.places.count {
            case 0: nil
            case 1: p.places[0].name
            default: String(localized: "\(p.places[0].name) +\(p.places.count - 1)")
            }
            let a = p.untilLeave ? String(localized: "Until you leave") : String(localized: "\(minutesText(p.placeMinutes)) after arriving")
            return [join(place, a, days), join(place, a), place ?? a]
        }
    }
}

/// The longest of `lines` (longest first, at most 3) that fits on one line; the last one, shrunk or cut, if none does.
struct FittingLine: View {
    let lines: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(lines[0])
            Text(lines[min(1, lines.count - 1)])
            Text(lines[min(2, lines.count - 1)])
        }
    }
}

/// A row's short line with its mark in front (the lock of "Strict until 5:00 PM", the clock of a waiting change), as
/// an image and a text side by side, so a ViewThatFits around it can tell when it's too long: with a Label there it
/// kept the long wording and cut it ("Strict until yo…" on a 375 pt phone, 2026-12-07).
struct MarkedLine: View {
    let text: Text
    let symbol: String

    init(_ key: LocalizedStringKey, symbol: String) { text = Text(key); self.symbol = symbol }
    init(verbatim: String, symbol: String) { text = Text(verbatim: verbatim); self.symbol = symbol }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
            text
        }
    }
}

/// A block row on one line (Home and Blocks): the ring or number, the name with its one line, and the status at the
/// end. The status keeps its full width while the name's column still has `wordsRoom`; past that it gets the larger of
/// 40 % of the room and what's left after `wordsRoom`, and wraps onto a second line ("Break, back / 12:36 PM" on a
/// 375 pt phone), so a short name and its line aren't cut. Each part is centered on the row's height, which stays the
/// same for every row (BlockRowSize).
struct RowColumns: Layout {
    var spacing: CGFloat = 12
    /// The least width the name and its line keep beside a long status.
    var wordsRoom: CGFloat
    /// The most height the status takes: a third line ("오후 / 12:36까지 / 휴식" at XXL on a 375 pt phone) makes its
    /// text smaller instead of the row taller.
    var statusHeight: CGFloat? = nil
    private static let statusShare: CGFloat = 0.4

    private struct Sizes {
        var lead: CGSize, words: CGSize, status: CGSize?, wordsWidth: CGFloat
    }

    private func sizes(_ width: CGFloat?, _ subviews: Subviews) -> Sizes {
        let lead = subviews[0].sizeThatFits(.unspecified)
        guard subviews.count > 1 else { return Sizes(lead: lead, words: .zero, status: nil, wordsWidth: 0) }
        let hasStatus = subviews.count > 2
        guard let width else {      // ideal: each part at its own width
            let words = subviews[1].sizeThatFits(.unspecified)
            return Sizes(lead: lead, words: words, status: hasStatus ? subviews[2].sizeThatFits(.unspecified) : nil,
                         wordsWidth: words.width)
        }
        var rest = width - lead.width - spacing
        var status: CGSize?
        if hasStatus {
            rest -= spacing
            let ideal = subviews[2].sizeThatFits(.unspecified).width
            let room = min(ideal, max(rest * Self.statusShare, rest - wordsRoom))
            let s = subviews[2].sizeThatFits(ProposedViewSize(width: max(room, 0), height: statusHeight))
            status = s
            rest -= s.width
        }
        let wordsWidth = max(rest, 0)
        let words = subviews[1].sizeThatFits(ProposedViewSize(width: wordsWidth, height: nil))
        return Sizes(lead: lead, words: words, status: status, wordsWidth: wordsWidth)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let s = sizes(proposal.width, subviews)
        let height = max(s.lead.height, s.words.height, s.status?.height ?? 0)
        if let width = proposal.width { return CGSize(width: width, height: height) }
        let ideal = s.lead.width + (subviews.count > 1 ? spacing + s.words.width : 0) + (s.status.map { spacing + $0.width } ?? 0)
        return CGSize(width: ideal, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let s = sizes(bounds.width, subviews)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(s.lead))
        guard subviews.count > 1 else { return }
        subviews[1].place(at: CGPoint(x: bounds.minX + s.lead.width + spacing, y: bounds.midY), anchor: .leading,
                          proposal: ProposedViewSize(width: s.wordsWidth, height: nil))
        if subviews.count > 2, let status = s.status {
            subviews[2].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: ProposedViewSize(status))
        }
    }
}

/// A block without Strict lock that the user asked to stop, and what to say about it.
enum StopTarget: Identifiable {
    /// `name` is empty when none was typed (the dialogs then say "this block").
    case rule(UUID, name: String, status: RuleStatus)
    case session(until: Date)

    init(_ rule: Rule, _ status: RuleStatus) {
        self = .rule(rule.id, name: rule.plan.hasName ? rule.plan.displayName : "", status: status)
    }

    var id: String {
        switch self { case .rule(let id, _, _): id.uuidString; case .session: "session" }
    }
    var title: String {
        switch self {
        case .rule(_, let name, .onBreak) where !name.isEmpty: String(localized: "End the break for \(name)?")
        case .rule(_, _, .onBreak): String(localized: "End this break?")
        case .rule(_, let name, _) where !name.isEmpty: String(localized: "Stop \(name)?")
        case .rule: String(localized: "Stop this block?")
        case .session: String(localized: "Stop Block now?")
        }
    }
    var message: String {
        switch self {
        case .rule(_, _, .running(let until)):
            String(localized: "It stays off until \(Fmt.time(until)) and starts again on its own next time.")
        case .rule(_, _, .reached(let until)): String(localized: "The apps open until \(Fmt.moment(until)). Then the limit starts again.")
        case .rule(_, _, .onBreak): String(localized: "The apps open now and the count starts over.")
        case .rule(_, _, .atPlace): String(localized: "The apps open now. It starts again the next time you arrive.")
        case .rule: String(localized: "It starts again on its own next time.")
        case .session: String(localized: "The apps open now.")
        }
    }
    var action: String {
        switch self {
        case .rule(_, _, .running(let until)): String(localized: "Stop until \(Fmt.time(until))")
        case .rule(_, _, .reached): String(localized: "Stop until it resets")
        case .rule(_, _, .onBreak): String(localized: "End break")
        case .rule: String(localized: "Stop")
        case .session: String(localized: "Stop Block now")
        }
    }
    var done: String {
        switch self {
        case .rule(_, let name, .onBreak) where !name.isEmpty: String(localized: "The break for \(name) is over.")
        case .rule(_, _, .onBreak): String(localized: "The break is over.")
        case .rule(_, let name, _) where !name.isEmpty: String(localized: "\(name) is stopped.")
        case .rule: String(localized: "The block is stopped.")
        case .session: String(localized: "Block now is stopped.")
        }
    }
}

/// Today's exact use, drawn by the usage report extension (iOS hands the minutes only to it).
struct UsageLine: View {
    @EnvironmentObject private var model: AppModel
    let rule: Rule
    @ScaledMetric(relativeTo: .caption) private var line: CGFloat = 17

    var body: some View {
        content.frame(height: rule.plan.kind == .limit ? line + 12 : line)
    }

    @ViewBuilder private var content: some View {
        #if DEBUG
        if Demo.isOn { UsageView(usage: Demo.usage(rule.id)) } else { report }
        #else
        report
        #endif
    }

    @ViewBuilder private var report: some View {
        if let slot = model.state.slot(of: rule.id) {
            DeviceActivityReport(.init(UsageSummary.context(slot: slot)), filter: Self.filter(for: rule, model: model))
                .id(model.reportEpoch)
        }
    }

    @MainActor static func filter(for rule: Rule, model: AppModel) -> DeviceActivityFilter {
        let s = rule.selection
        // the block's own day: from its last reset to the next (midnight to midnight by default)
        let period = DateInterval(start: model.periodStart(rule.plan), end: model.nextReset(rule.plan))
        // this device's use only: a block counts what's used on the device it's set on (an iPad's own, an iPhone's own)
        let here: DeviceActivityData.Device.Model = UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
        return DeviceActivityFilter(segment: .hourly(during: period), devices: .init([here]),
                                    applications: s.applicationTokens, categories: s.categoryTokens, webDomains: s.webDomainTokens)
    }
}
