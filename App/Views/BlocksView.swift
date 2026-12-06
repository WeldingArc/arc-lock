import DeviceActivity
import FamilyControls
import SwiftUI

/// What the Blocks tab shows in its sheet: the New block choice, or the editor.
enum BlocksRoute: Identifiable, Hashable {
    case add
    case editor(EditorTarget)
    var id: String {
        switch self { case .add: "add"; case .editor(let t): t.id }
    }
}

/// Blocks (1.3, list style C): Lock in, then every schedule, daily limit, time-out and place block. Each row leads with
/// a big number in its kind's color: a schedule's length, a limit's minutes left, a time-out's use + break, a place's
/// pin. Tap one to change it; + (or a section's New row) adds one. A running block without Strict lock can be swiped to
/// stop (its editor has Stop too).
struct BlocksTab: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var places = PlaceWatcher.shared
    let openBlockNow: () -> Void
    @State private var route: BlocksRoute?
    @State private var stopping: StopTarget?
    @State private var showLockIn = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                LockInSection(bordered: true) { showLockIn = true }
                section("Schedules", kind: .schedule, rules: model.schedules,
                        empty: "Pick apps and websites and the hours they stay locked.")
                section("Daily limits", kind: .limit, rules: model.limits,
                        empty: "After the time you allow each day, apps lock until the limit resets.")
                    .id("limits")
                section("Time-outs", kind: .timeout, rules: model.timeouts,
                        empty: "After a stretch of use, apps take a short break, then open again.")
                section("Places", kind: .place, rules: model.places,
                        empty: "Pick a place: apps lock when you arrive, and open again when you leave or after a set time.")
                    .id("places")
                Section {} footer: {
                    Text(model.strictLockActive
                         ? "Blocks with Strict lock can't be stopped or loosened while they run, but you can always add apps and websites to them. With deletion protection on, no app can be deleted."
                         : "Strict lock is off: blocks can be stopped. One that was running or counting when you turned it off stays strict until its own reset, or until it ends.")
                        .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
                }
            }
            .listRowSpacing(Palette.isGlass ? 0 : 6)      // Sky: one glass plate per section
            .themedList()
            .blockNowButton(openBlockNow)
            .navigationTitle("Blocks")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { route = .add } label: { Image(systemName: "plus") }
                        .accessibilityLabel(Text("Add a block"))
                        .disabled(!model.canAddRule && !RuleKind.allCases.contains(where: model.canAdd))
                }
            }
            .sheet(item: $route) { r in
                switch r {
                case .add: NewBlockSheet { kind in route = .editor(.new(kind)) }.environmentObject(model)
                case .editor(let target): RuleEditor(target: target).environmentObject(model)
                }
            }
            .sheet(isPresented: $showLockIn) { LockInSheet().environmentObject(model) }
            .confirmationDialog(Text(stopping?.title ?? ""), isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }),
                                titleVisibility: .visible, presenting: stopping) { target in
                Button(target.action) { stop(target) }
            } message: { target in
                Text(target.message)
            }
            #if DEBUG
            .task {
                if Demo.shot == "places" { try? await Task.sleep(for: .milliseconds(400)); proxy.scrollTo("places", anchor: .top) }
                if Demo.shot == "blocks-limits" { try? await Task.sleep(for: .milliseconds(400)); proxy.scrollTo("limits", anchor: .top) }
            }
            #endif
            }
            #if DEBUG
            .onAppear {
                switch Demo.shot {
                case "placenew", "placepicker": route = .editor(.new(.place))
                case "editor", "editor-gaps", "editor-gap": route = .editor(.edit(Demo.study))
                case "schedule", "editor-time": route = .editor(.edit(Demo.sleep))
                case "schedulenew": route = .editor(.new(.schedule))
                case "limit", "limit-type", "limit-row", "limit-reset", "limit-reset-type": route = .editor(.edit(Demo.social))
                case "timeout", "timeout-break", "timeout-reset": route = .editor(.edit(Demo.shorts))
                case "place": route = .editor(.edit(Demo.library))
                case "newblock": route = .add
                case "blocks-lockin": showLockIn = true
                default: break
                }
            }
            #endif
        }
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, kind: RuleKind, rules: [Rule], empty: LocalizedStringKey) -> some View {
        Section {
            ForEach(rules) { rule in
                let stoppable = model.canStop(rule)
                Button { route = .editor(.edit(rule.id)) } label: { BlockRow(rule: rule) }
                    .buttonStyle(.plain)
                    .cardRow()
                    .swipeActions(edge: .trailing) {
                        if stoppable {
                            Button { stopping = StopTarget(rule, model.status(rule)) } label: { Label("Stop", systemImage: "stop.circle") }
                                .tint(Palette.brass)
                        }
                    }
            }
            // always there, so a second (or tenth) limit or time-out is one tap away: the same apps can be in several
            Button { route = .editor(.new(kind)) } label: {
                Label { Text(NewBlockSheet.title(kind)) } icon: { Image(systemName: "plus") }
                    .font(.p(15, .regular, .subheadline))
                    .foregroundStyle(model.canAdd(kind) ? Palette.brass : Palette.faint)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    // the list rounds each row's corners more than 16 points: a rounder box stays inside them
                    // (Sky: the row is the last part of the section's glass plate, no outline)
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).inset(by: 1)
                        .strokeBorder(Palette.isGlass ? .clear : Palette.edge, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!model.canAdd(kind))
            .listRowInsets(EdgeInsets())
            .listRowBackground(Palette.isGlass ? AnyView(GlassRowBackground(radius: 0)) : AnyView(Color.clear))
            .listRowSeparator(Palette.isGlass ? .hidden : .automatic)
        } header: {
            Text(title).sectionHeader()
        } footer: {
            if rules.isEmpty {
                Text(empty).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
            } else if kind == .place, let note = placesNote {
                Text(note).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.rose)
            }
        }
    }

    /// What's missing for place blocks to work, if anything.
    private var placesNote: LocalizedStringKey? {
        if isDemo { return nil }
        switch places.access {
        case .always:
            if places.lowPower { return "Low Power Mode is on, so place blocks can't start or end while Arc Lock is closed." }
            if places.backgroundOff {
                return "Background App Refresh is off, so place blocks can't start or end while Arc Lock is closed. You can turn it on in Settings › General › Background App Refresh."
            }
            return nil
        case .whileUsing: return "Location access is “While Using”, so place blocks can't start or end while Arc Lock is closed. You can change it in Settings › Arc Lock › Location."
        case .approximate: return "Precise Location is off for Arc Lock, so iOS can't tell when you arrive or leave. You can change it in Settings › Arc Lock › Location."
        case .denied: return "Location access is off for Arc Lock, so place blocks can't start or end. You can change it in Settings › Arc Lock › Location."
        case .notAsked: return "Location access isn't set up yet. Open a place block and tap Continue."
        }
    }

    private var isDemo: Bool {
        #if DEBUG
        return Demo.isOn
        #else
        return false
        #endif
    }

    private func stop(_ target: StopTarget) {
        let outcome: AppModel.Outcome
        switch target {
        case .rule(let id, _, _): outcome = model.stop(id)
        case .session: outcome = model.stopSession()
        }
        switch outcome {
        case .refused(let why): model.problem = why
        default: model.toast = target.done
        }
    }
}

/// The + sheet: which kind of block to make.
struct NewBlockSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let choose: (RuleKind) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(RuleKind.allCases, id: \.self) { kind in
                    Button { choose(kind) } label: {
                        HStack(spacing: 14) {
                            MiniRing(style: Self.sample(kind))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Self.title(kind)).font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                                Text(Self.subtitle(kind)).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.canAdd(kind))
                    .opacity(model.canAdd(kind) ? 1 : 0.5)
                    .cardRow()
                    .accessibilityLabel(Text(Self.title(kind)))
                    .accessibilityHint(Text(Self.subtitle(kind)))
                    .accessibilityIdentifier("newblock.\(kind.rawValue)")
                }
            }
            .listRowSpacing(Palette.isGlass ? 0 : 6)      // Sky: one glass plate per section
            .themedList()
            .navigationTitle("New block")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .sheetBackground()
    }

    static func title(_ kind: RuleKind) -> LocalizedStringKey {
        switch kind {
        case .schedule: "New schedule"
        case .limit: "New daily limit"
        case .timeout: "New time-out"
        case .place: "New place block"
        }
    }

    static func subtitle(_ kind: RuleKind) -> LocalizedStringKey {
        switch kind {
        case .schedule: "Lock apps during set hours"
        case .limit: "A set amount of time each day"
        case .timeout: "Short breaks after a stretch of use"
        case .place: "Lock apps at a place"
        }
    }

    static func sample(_ kind: RuleKind) -> MiniRing.Style {
        switch kind {
        case .schedule: .schedule(start: 9 * 60, length: 8 * 60, now: 7 * 60)      // the sun at 7 AM, outside its hours
        case .limit: .limit(used: 0.6)
        case .timeout: .timeout(use: 20, pause: 10, progress: 0.6)
        case .place: .place
        }
    }
}

/// One block in the list (style C): its big number, name, a line about it, notes, and its state at the end.
/// One height for every block row, on Home and in Blocks (Josh, 2026-12-06: "block size must be uniform. for all
/// instances. it is too word heavy"): a name and one short line, at every text size below the accessibility sizes.
enum BlockRowSize {
    static let height: CGFloat = 56
    static let padding: CGFloat = 6
    /// The least width the name and its line keep next to a long status (RowColumns): "11:15 PM–6:45 AM" on a 375 pt
    /// phone.
    static let nameRoom: CGFloat = 104
    /// How far the line under the name shrinks before it's cut: to 80 %, and at the largest text sizes down to its
    /// size at the default text size ("11:15 PM–6:45 AM" at XXXL on a 375 pt phone). `growth`: how much larger the
    /// text is than at the default size (a ScaledMetric of 1).
    static func lineScale(growth: CGFloat) -> CGFloat { min(0.8, 1 / max(growth, 1)) }
}

struct BlockRow: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var places = PlaceWatcher.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var rowHeight = BlockRowSize.height
    @ScaledMetric(relativeTo: .body) private var nameRoom = BlockRowSize.nameRoom
    @ScaledMetric(relativeTo: .subheadline) private var growth: CGFloat = 1
    let rule: Rule

    var body: some View {
        let status = model.status(rule)
        Group {
            if typeSize.isAccessibilitySize {
                // very large text: one thing under the other
                VStack(alignment: .leading, spacing: 4) {
                    KindNumber(rule: rule, status: status)
                    words
                    if let (t, c) = trailing(status) { Text(t).font(.p(13, .regular, .footnote)).foregroundStyle(c) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // the status keeps its width while the name's column has room; a long one ("Break, back 12:36 PM",
                // "Stopped until Tue 9 AM") takes two or three lines on a 375 pt phone, in the same height
                RowColumns(wordsRoom: nameRoom, statusHeight: rowHeight - 2 * BlockRowSize.padding) {
                    KindNumber(rule: rule, status: status)
                        .frame(minWidth: 84, alignment: .leading)
                    words
                    if let (t, c) = trailing(status) {
                        Text(t).font(.p(13, .regular, .footnote)).foregroundStyle(c).multilineTextAlignment(.trailing)
                            .lineLimit(3).minimumScaleFactor(0.8)
                    }
                }
            }
        }
        .padding(.vertical, BlockRowSize.padding)
        .frame(minHeight: typeSize.isAccessibilitySize ? nil : rowHeight)
        .contentShape(Rectangle())
        .opacity(rule.plan.isOn ? 1 : 0.8)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            BlockName(rule: rule).font(.p(16, .medium, .body))
                .foregroundStyle(rule.plan.isOn ? Palette.ink : Palette.faint)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            if typeSize.isAccessibilitySize {
                Text(BlockSummary.text(rule.plan)).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                notes
            } else {
                // one short line, so every row is the same height: a note when one matters now, else the summary
                secondLine.font(.p(14, .regular, .subheadline)).lineLimit(1).minimumScaleFactor(BlockRowSize.lineScale(growth: growth))
            }
        }
    }

    /// The row's one line under the name: what matters now (the place can't be watched, changes waiting, still
    /// strict), else the days and hours. The full notes show at accessibility text sizes and in the editor.
    @ViewBuilder private var secondLine: some View {
        if rule.plan.kind == .place, places.cantWatch(rule.id) {
            Text("Can't watch this place").foregroundStyle(Palette.rose)
        } else if let p = rule.pending {
            // shorter when that doesn't fit: the moment alone, by the same mark (the editor says what changes); a
            // deletion has its own mark, so the short form still tells it from a change
            let at = shortMoment(model.effectiveDate(p, plan: rule.plan), now: model.now)
            let mark = p.plan == nil ? "trash" : "clock.arrow.circlepath"
            ViewThatFits(in: .horizontal) {
                MarkedLine(p.plan == nil ? "Deleted at \(at)" : "Changes at \(at)", symbol: mark)
                MarkedLine(verbatim: at, symbol: mark)
            }
            .foregroundStyle(Palette.brass)
        } else if let until = model.strictHold(rule) {
            // shorter when that doesn't fit: "Until 5:00 PM" by the lock, then the time alone ("Until you leave" stays)
            let hold = model.holdText(rule, until), time = Fmt.moment(until, now: model.now)
            ViewThatFits(in: .horizontal) {
                MarkedLine("Strict until \(hold)", symbol: "lock")
                MarkedLine("Until \(hold)", symbol: "lock")
                if hold == time { MarkedLine(verbatim: time, symbol: "lock") }
            }
            .foregroundStyle(Palette.brass)
        } else {
            FittingLine(lines: BlockSummary.lines(rule.plan)).foregroundStyle(Palette.muted)
        }
    }

    @ViewBuilder private var notes: some View {
        if rule.plan.kind == .place, places.cantWatch(rule.id) {
            Text("iOS couldn't watch this place, so this block can't start when you arrive. Arc Lock tries again each time you open it.")
                .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.rose)
        }
        if let until = model.strictHold(rule) {
            Label("Strict until \(model.holdText(rule, until))", systemImage: "lock")
                .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.brass)
        }
        if let p = rule.pending {
            Label(p.plan == nil ? "Will be deleted at \(Fmt.moment(model.effectiveDate(p, plan: rule.plan), now: model.now))"
                                : "Your changes start at \(Fmt.moment(model.effectiveDate(p, plan: rule.plan), now: model.now))",
                  systemImage: p.plan == nil ? "trash" : "clock.arrow.circlepath")
                .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.brass)
        }
    }

    /// The state at the end of the row (a counting limit has none: its number says how much is left).
    private func trailing(_ s: RuleStatus) -> (String, Color)? {
        let tint = Palette.kind(rule.plan.kind)
        switch s {
        case .off: return (String(localized: "Off"), Palette.faint)
        case .waiting(let next):
            guard let next else { return (String(localized: "No days"), Palette.faint) }
            // when it starts, short ("11 PM", "Mon 9 AM"), so the row stays one height
            return (shortMoment(next, now: model.now), Calendar.current.isDate(next, inSameDayAs: model.now) ? Palette.muted : Palette.faint)
        case .running(let until):
            return rule.plan.kind == .schedule ? (String(localized: "On now"), tint)
                                               : (String(localized: "Until \(shortMoment(until, now: model.now))"), tint)
        case .counting: return rule.plan.kind == .limit ? nil : (String(localized: "Counting"), tint)
        case .resting: return (String(localized: "Not today"), Palette.faint)
        case .reached: return (String(localized: "Used up"), tint)
        case .onBreak(let until): return (String(localized: "Break, back \(Fmt.time(until))"), tint)
        case .stopped(let until): return (String(localized: "Stopped until \(shortMoment(until, now: model.now))"), Palette.faint)
        case .atPlace: return (String(localized: "You're there"), tint)
        case .away: return model.isAtPlace(rule) ? (String(localized: "Done for now"), Palette.faint) : (String(localized: "Away"), Palette.muted)
        }
    }
}

/// The big number at the start of a row, in the block's color: a schedule's length, a daily limit's minutes left
/// (drawn by the usage report: only it knows the minutes), a time-out's use + break, a place's pin.
struct KindNumber: View {
    @EnvironmentObject private var model: AppModel
    let rule: Rule
    let status: RuleStatus

    var body: some View {
        let color = Palette.kind(rule.plan.kind)
        switch rule.plan.kind {
        case .schedule:
            DurationNumber(minutes: ScheduleMath.length(rule.plan.start, rule.plan.end), size: .row, color: color, oneLine: true)
        case .limit:
            if case .reached = status {
                NumberUnit(number: "0", unit: String(localized: "min left"), size: .row, color: color)
            } else if case .counting = status {
                LimitLeft(rule: rule)
            } else {
                DurationNumber(minutes: rule.plan.limitMinutes, size: .row, color: color, oneLine: true)
            }
        case .timeout:
            Text(verbatim: "\(rule.plan.limitMinutes)+\(rule.plan.breakMinutes)")
                .font(.p(21, .light, .title3)).monospacedDigit().foregroundStyle(color)
                .accessibilityLabel(Text("\(minutesText(rule.plan.limitMinutes)) use, \(minutesText(rule.plan.breakMinutes)) break"))
        case .place:
            Image(systemName: "mappin.and.ellipse").font(.system(size: 24, weight: .light)).foregroundStyle(color)
                .accessibilityHidden(true)
        }
    }
}

/// A counting daily limit's minutes left today, drawn by the usage report extension (Arc Lock never sees the minutes).
struct LimitLeft: View {
    @EnvironmentObject private var model: AppModel
    let rule: Rule

    var body: some View {
        content.frame(width: 96, height: 30, alignment: .leading)
    }

    @ViewBuilder private var content: some View {
        #if DEBUG
        if Demo.isOn { UsageLeftView(usage: Demo.usage(rule.id)) } else { report }
        #else
        report
        #endif
    }

    @ViewBuilder private var report: some View {
        if let slot = model.state.slot(of: rule.id) {
            // the usage line's own report, in a narrow frame: it draws the minutes left as a number (UsageView)
            DeviceActivityReport(.init(UsageSummary.context(slot: slot)), filter: UsageLine.filter(for: rule, model: model))
                .id(model.reportEpoch)
        }
    }
}

/// A block's name. With none typed: the first app (or category, or website) it blocks, drawn by iOS — Arc Lock itself
/// never learns the names — plus how many more. Typing a name in the editor replaces it.
struct BlockName: View {
    let plan: RulePlan
    let selection: FamilyActivitySelection
    init(rule: Rule) { plan = rule.plan; selection = rule.selection }
    init(plan: RulePlan, selection: FamilyActivitySelection) { self.plan = plan; self.selection = selection }

    var body: some View {
        let more = selection.itemCount + plan.domains.count - 1
        if plan.hasName {
            Text(plan.displayName)
        } else if let app = Self.first(selection.applicationTokens) {
            named(Label(app), more: more)
        } else if let category = Self.first(selection.categoryTokens) {
            named(Label(category), more: more)
        } else if let site = Self.first(selection.webDomainTokens) {
            named(Label(site), more: more)
        } else {
            Text(plan.displayName)          // typed websites only, a place, or nothing chosen
        }
    }

    private func named(_ label: some View, more: Int) -> some View {
        HStack(spacing: 5) {
            label.labelStyle(.titleOnly)
            if more > 0 { Text("+\(more)") }
        }
    }

    /// The same item every time (a set's order changes from launch to launch).
    static func first<T: Encodable & Hashable>(_ items: Set<T>) -> T? {
        items.min { key($0) < key($1) }
    }
    private static func key<T: Encodable>(_ item: T) -> String {
        (try? JSONEncoder().encode(item)).map { $0.base64EncodedString() } ?? ""
    }
}
