import CoreLocation
import FamilyControls
import ManagedSettings
import SwiftUI
import UIKit

/// Create or change a block (1.3: controls instead of forms). A schedule is a 24-hour ring with typed and stepped
/// times; a daily limit a timer ring; a time-out a sentence with tappable values and its apps under it; a place block a
/// map whose circle's edge can be dragged. What may be changed follows the lock policy: a Strict-lock block that runs
/// only takes more apps and websites; during a lock-in anything stricter saves and nothing looser (Save goes off with a
/// pinned note, and there's no Delete); looser changes to a counting limit or time-out wait until its next reset.
struct RuleEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let target: EditorTarget

    @State private var plan = RulePlan()
    @State private var selection = FamilyActivitySelection()
    /// What the editor opened with, to tell whether anything changed.
    @State private var startPlan = RulePlan()
    @State private var startSelection = FamilyActivitySelection()
    @State private var showPicker = false
    @State private var newDomain = ""
    @State private var domainError: String?
    @State private var confirmDelete = false
    @State private var showGaps = false
    @State private var confirmStart = false
    @State private var confirmPlaceStart = false
    @State private var editingPlace: PlaceTarget?
    @State private var loaded = false
    /// Why Save was refused, shown by this sheet itself (see problemAlert).
    @State private var refusal: String?
    /// Saved (or deleted): the sheet is closing, and another tap must not do it again (for a new block, a second copy).
    @State private var done = false
    @State private var askDiscard = false
    @State private var stopping: StopTarget?
    /// The small sheet a time-out's sentence or a place's "Lasts" opens.
    @State private var sub: EditorSub?
    /// Which value is being typed (its box shows under the control).
    @State private var typing: Typing?
    /// The place whose circle the map and the size controls change (a block can have several).
    @State private var selectedPlace = 0
    @ObservedObject private var places = PlaceWatcher.shared
    /// The open typing box: Save applies what's typed in it first.
    @StateObject private var pending = PendingEntry()

    private enum Typing { case start, end, limit, radius }

    private var existing: Rule? {
        if case .edit(let id) = target { return model.state.rules.first { $0.id == id } }
        return nil
    }
    private var access: EditAccess { existing.map { model.access($0) } ?? .free }
    /// Locked (running with Strict lock, used up, on a break, at its place): only apps and websites can be added.
    private var readOnly: Bool { if case .locked = access { return true }; return false }
    /// During a lock-in, when nothing locks this block: until when. Anything stricter saves; nothing looser.
    private var lockedInUntil: Date? { if case .lockedIn(let u) = access { return u }; return nil }
    /// The version that runs now of a locked or locked-in block: nothing can be taken out of it.
    private var locked: (plan: RulePlan, selection: FamilyActivitySelection)? {
        guard readOnly || lockedInUntil != nil, let r = existing else { return nil }
        return (r.plan, r.selection)
    }
    /// During a lock-in, the edits so far loosen the block somewhere: Save waits until that part is undone.
    private var looserDuringLockIn: Bool {
        guard lockedInUntil != nil, let r = existing else { return false }
        return Change.direction(from: r.plan, to: plan, selectionLost: selection.lost(from: r.selection),
                                selectionGained: selection.gained(over: r.selection)) == .looser
    }
    /// Something was added to a locked block (Save is offered for that only).
    private var addsSomething: Bool {
        guard let l = locked else { return false }
        return selection.gained(over: l.selection) || Set(plan.domains) != Set(l.plan.domains)
    }
    private var problems: [PlanProblem] {
        Validate.problems(plan, appCount: selection.applicationTokens.count, hasSelection: !selection.isEmpty,
                          webTokenCount: selection.webDomainTokens.count)
    }
    private var changed: Bool {
        plan != startPlan || selection != startSelection || typing != nil || !newDomain.trimmingCharacters(in: .whitespaces).isEmpty
    }
    private var color: Color { Palette.kind(plan.kind) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 14) {
                        nameField
                        notices
                        if let r = existing, model.canStop(r) { stopButton(r) }
                        switch plan.kind {
                        case .schedule: scheduleControls
                        case .limit: limitControls
                        case .timeout: timeoutControls
                        case .place: placeControls
                        }
                        if plan.kind != .timeout {
                            AppsCard(title: plan.kind == .limit ? "Counting apps" : "Blocking", selection: selection, demoName: plan.name,
                                     addOnly: locked != nil) { showPicker = true }
                                .disabled(done)
                            appsNotes
                        }
                        WebsitesCard(domains: $plan.domains, newDomain: $newDomain, error: $domainError,
                                     kept: Set(locked?.plan.domains ?? []), note: websitesNote, showGaps: { showGaps = true })
                        if plan.kind == .place { locationCard }
                        strictCard.disabled(readOnly)
                        deleteArea
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, looserDuringLockIn ? 90 : 28)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: typing) { _, t in
                    if t != nil { withAnimation { proxy.scrollTo("typing", anchor: .center) } }
                }
                // a value changed another way (the ring, −/+) closes its typing box: Save must not apply stale text
                .onChange(of: plan.start) { _, _ in if typing == .start || typing == .end { typing = nil } }
                .onChange(of: plan.end) { _, _ in if typing == .start || typing == .end { typing = nil } }
                .onChange(of: plan.limitMinutes) { _, _ in if typing == .limit { typing = nil } }
                .onChange(of: plan.places) { _, _ in if typing == .radius { typing = nil } }
                // another place chosen on the map: a size typed for the one before must not land on this one
                .onChange(of: selectedPlace) { _, _ in if typing == .radius { typing = nil } }
                // Save refused over a typed address: show why
                .onChange(of: domainError) { _, e in if e != nil { withAnimation { proxy.scrollTo("websites", anchor: .center) } } }
                #if DEBUG
                // screenshots: the limit's reset row in view (at large text sizes it sits below the fold)
                .task {
                    guard Demo.shot == "limit-row" else { return }
                    try? await Task.sleep(for: .milliseconds(600))
                    proxy.scrollTo("reset", anchor: .center)
                }
                #endif
            }
            .screenBackground()
            // saved: the sheet is closing. A tap now (a second one on a confirmation's button lands on the row under
            // it) could open the place map or the app picker, and opening one sheet while this one closes leaves this
            // one stuck on screen
            .allowsHitTesting(!done)
            .safeAreaInset(edge: .bottom) {
                // why Save is off: pinned, so it shows wherever the looser edit was made
                if looserDuringLockIn, let until = lockedInUntil {
                    Text("This change loosens the block. While you're locked in, only stricter changes can be saved until \(Fmt.lastDay(endingAt: until)).")
                        .font(.p(14, .regular, .subheadline))
                        .foregroundStyle(Palette.rose)
                        .multilineTextAlignment(.center)
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .surface(cornerRadius: 14, color: Palette.cardHi)
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.rose.opacity(0.7), lineWidth: 1))
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                        .accessibilityIdentifier("lockin.looser")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(readOnly && !addsSomething ? "Close" : "Cancel") {
                        if changed && !done { askDiscard = true } else { dismiss() }
                    }
                }
                if !readOnly || addsSomething {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }.fontWeight(.semibold).disabled(!problems.isEmpty || done || looserDuringLockIn)
                    }
                }
            }
            .familyActivityPicker(headerText: locked != nil ? String(localized: "Choose apps, categories and websites to add.")
                                                       : String(localized: "Choose the apps, categories and websites to block."),
                                  isPresented: $showPicker, selection: $selection)
            .onChange(of: selection) { _, picked in
                // a locked block keeps everything it blocks: the picker can only add to it
                if let l = locked, picked.lost(from: l.selection) { selection = picked.adding(l.selection) }
            }
            .discardQuestion($askDiscard) { dismiss() }
            .confirmationDialog(Text("This block starts right away"), isPresented: $confirmStart, titleVisibility: .visible) {
                Button("Save and lock until \(Fmt.moment(startsNowUntil ?? Date(), now: model.now))") { commitSave() }
            } message: {
                Text("Its hours include the current time, so it starts now and can't be changed until \(Fmt.moment(startsNowUntil ?? Date(), now: model.now)).")
            }
            .confirmationDialog(Text("You're there now"), isPresented: $confirmPlaceStart, titleVisibility: .visible) {
                Button("Save and start") { commitSave() }
            } message: {
                Text(plan.untilLeave ? "This block starts as soon as you save it and lasts until you leave."
                                     : "This block starts as soon as you save it and lasts \(minutesText(plan.placeMinutes)).")
            }
            .confirmationDialog(Text(stopping?.title ?? ""), isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }),
                                titleVisibility: .visible, presenting: stopping) { target in
                Button(target.action) { stop(target) }
            } message: { target in
                Text(target.message)
            }
            .sheet(item: $editingPlace) { target in
                PlacePicker(initial: target.index.flatMap { plan.places.indices.contains($0) ? plan.places[$0] : nil }) { spot in
                    if let i = target.index, plan.places.indices.contains(i) { plan.places[i] = spot } else {
                        plan.places.append(spot)
                        selectedPlace = plan.places.count - 1
                    }
                }
            }
            .sheet(item: $sub) { s in subSheet(s) }
            .sheet(isPresented: $showGaps) { GapsGuideSheet().environmentObject(model) }
            .confirmationDialog(Text("Delete this block?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete() }
            } message: {
                if case .stricterOnly(let from) = access {
                    Text("It keeps working until \(Fmt.moment(from, now: model.now)) and is deleted then.")
                }
            }
        }
        .interactiveDismissDisabled(changed && !done)
        .sheetBackground()
        .problemAlert($refusal)
        .onAppear(perform: load)
        #if DEBUG
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            switch Demo.shot {
            case "placepicker": editingPlace = PlaceTarget(index: nil)
            case "editor-gaps", "editor-gap": showGaps = true
            case "editor-time": typing = .start
            case "limit-type": typing = .limit
            case "timeout-break": sub = .pause
            case "limit-reset", "limit-reset-type", "timeout-reset": sub = .reset
            default: break
            }
        }
        #endif
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let r = existing {
            // a waiting change is what the user last saved, so editing continues from it; a locked rule shows
            // the version that is running
            let isLocked: Bool = { switch model.access(r) { case .locked, .lockedIn: return true; default: return false } }()
            plan = isLocked ? r.plan : (r.pending?.plan ?? r.plan)
            selection = isLocked ? r.selection : (r.pending?.selection ?? r.selection)
        } else if case .new(let kind) = target {
            plan = RulePlan(name: "", kind: kind, start: TimeOfDay(9, 0), end: TimeOfDay(17, 0),
                            days: kind == .schedule ? [2, 3, 4, 5, 6] : Set(1...7), limitMinutes: kind == .timeout ? 20 : 30)
            if kind == .place { places.locate() }
        }
        startPlan = plan
        startSelection = selection
        if plan.kind == .place && existing != nil { places.locate() }      // for the "you're there now" check
    }

    private var title: String {
        if existing == nil {
            switch plan.kind {
            case .schedule: return String(localized: "New schedule")
            case .limit: return String(localized: "New daily limit")
            case .timeout: return String(localized: "New time-out")
            case .place: return String(localized: "New place block")
            }
        }
        switch plan.kind {
        case .schedule: return String(localized: "Schedule")
        case .limit: return String(localized: "Daily limit")
        case .timeout: return String(localized: "Time-out")
        case .place: return String(localized: "Place")
        }
    }

    // MARK: name and notes

    private var nameField: some View {
        VStack(spacing: 4) {
            TextField("Name", text: $plan.name, prompt: Text(namePrompt).foregroundStyle(Palette.faint))
                .font(.p(22, .light, .title2))
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.ink)
                .submitLabel(.done)
                .padding(.vertical, 8)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Palette.edge).frame(height: 1).padding(.horizontal, 30)
                }
                .disabled(readOnly)
            if !plan.hasName && !readOnly {
                if selection.isEmpty && plan.domains.isEmpty && !(plan.kind == .place && !plan.places.isEmpty) {
                    Text("Optional. Without a name, the block is called by the first app you choose.")
                } else {
                    HStack(spacing: 4) {
                        Text("Optional. Without a name it's called")
                        BlockName(plan: plan, selection: selection).fontWeight(.semibold)
                    }
                }
            }
        }
        .font(.p(13, .regular, .footnote))
        .foregroundStyle(Palette.skyMuted).onSky(strong: true)
        .multilineTextAlignment(.center)
    }

    private var namePrompt: LocalizedStringKey {
        switch plan.kind {
        case .schedule: "Study, Sleep, Work…"
        case .limit: "Social, Games, Video…"
        case .timeout: "Shorts, Reels, Games…"
        case .place: "Library, School, Gym…"
        }
    }

    @ViewBuilder private var notices: some View {
        switch access {
        case .locked(let until, let reason):
            LockNote(text: AppModel.addOnlyMessage(until: until, reason: reason, now: model.now))
        case .lockedIn(let until):
            LockNote(text: AppModel.lockInEditMessage(until: until), icon: "lock.shield")
        case .stricterOnly(let from):
            LockNote(text: String(localized: "Until it resets at \(Fmt.moment(from, now: model.now)), stricter changes apply now. Anything looser, or deleting it, waits until then."),
                     icon: "clock.arrow.circlepath")
        case .free:
            EmptyView()
        }
        if let r = existing, let p = r.pending {
            // undoing a waiting change is always allowed (it only makes the block stricter)
            VStack(alignment: .leading, spacing: 8) {
                Text(p.plan == nil ? "This block will be deleted at \(Fmt.moment(model.effectiveDate(p, plan: r.plan), now: model.now))."
                                   : "Changes are waiting until \(Fmt.moment(model.effectiveDate(p, plan: r.plan), now: model.now)). Until then the current version runs.")
                    .font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.ink)
                Button("Keep the current version") {
                    if let id = existing?.id, !done { model.cancelPending(id); done = true; dismiss() }
                }
                .font(.p(15, .medium, .subheadline))
                .foregroundStyle(Palette.brass)
                .frame(minHeight: 36)
            }
            .card()
        }
    }

    /// Stop (or End break) for a running block without Strict lock.
    private func stopButton(_ r: Rule) -> some View {
        let t = StopTarget(r, model.status(r))
        return Button(t.action) { stopping = t }
            .buttonStyle(GhostButton(tint: Palette.brass))
    }

    // MARK: schedule

    private var startMinutes: Binding<Int> {
        Binding(get: { plan.start.minutes }, set: { plan.start = TimeOfDay(minutes: $0) })
    }
    private var endMinutes: Binding<Int> {
        Binding(get: { plan.end.minutes }, set: { plan.end = TimeOfDay(minutes: $0) })
    }

    @ViewBuilder private var scheduleControls: some View {
        ScheduleDial(start: startMinutes, end: endMinutes, color: ScheduleMath.isOvernight(plan) ? Palette.overnight : color,
                     readOnly: readOnly)
        if !readOnly {
            Text("Drag an end, or drag the arc to move both.").hint()
        }
        HStack(spacing: 8) {
            timeChip("From", start: true)
            timeChip("To", start: false)
        }
        if typing == .start || typing == .end {
            let isStart = typing == .start
            TimeEntry(caption: isStart ? "Start time. Type it, then press Set." : "End time. Type it, then press Set.",
                      initial: isStart ? plan.start.minutes : plan.end.minutes, pending: pending,
                      check: { v in windowProblem(start: isStart ? v : plan.start.minutes, end: isStart ? plan.end.minutes : v) },
                      set: { v in if isStart { plan.start = TimeOfDay(minutes: v) } else { plan.end = TimeOfDay(minutes: v) }; typing = nil },
                      cancel: { typing = nil })
                .id(isStart ? "typing.start" : "typing.end")     // a box of its own for each end
                .frame(maxWidth: .infinity)
                .id("typing")
        }
        daysPicker
        if problems.contains(.windowTooShort) || problems.contains(.windowTooLong) {
            Text(problems.contains(.windowTooShort) ? "A block must last at least 15 minutes."
                                                    : "A block can last at most 22 hours, so there's always time to change it between windows.")
                .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.rose)
        }
    }

    private func timeChip(_ caption: LocalizedStringKey, start: Bool) -> some View {
        let value = start ? plan.start : plan.end
        return VStack(spacing: 4) {
            Text(caption).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
            HStack(spacing: 0) {
                if !readOnly {
                    Button {
                        var s = plan.start.minutes, e = plan.end.minutes
                        ScheduleShift.apply(start: &s, end: &e, moving: start, by: -15)
                        plan.start = TimeOfDay(minutes: s); plan.end = TimeOfDay(minutes: e)
                    } label: { Image(systemName: "minus").frame(width: 40, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel(Text(start ? "Start 15 minutes earlier" : "End 15 minutes earlier"))
                }
                Button { typing = (typing == (start ? .start : .end)) ? nil : (start ? .start : .end) } label: {
                    Text(verbatim: value.text)
                        .font(.p(18, .regular, .title3)).monospacedDigit()
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.vertical, 6).padding(.horizontal, 4)
                        .overlay(alignment: .bottom) {
                            if !readOnly { Rectangle().fill(Palette.edge).frame(height: 1) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(readOnly)
                .accessibilityLabel(Text(caption))
                .accessibilityValue(Text(verbatim: value.text))
                .accessibilityHint(Text("Tap to type a time."))
                if !readOnly {
                    Button {
                        var s = plan.start.minutes, e = plan.end.minutes
                        ScheduleShift.apply(start: &s, end: &e, moving: start, by: 15)
                        plan.start = TimeOfDay(minutes: s); plan.end = TimeOfDay(minutes: e)
                    } label: { Image(systemName: "plus").frame(width: 40, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel(Text(start ? "Start 15 minutes later" : "End 15 minutes later"))
                }
            }
            .font(.system(size: 17, weight: .regular))
            .foregroundStyle(Palette.brass)
            .buttonStyle(.plain)
        }
        .padding(.vertical, 8).padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .surface(cornerRadius: 16)
    }

    private func windowProblem(start: Int, end: Int) -> String? {
        let len = ScheduleMath.length(TimeOfDay(minutes: start), TimeOfDay(minutes: end))
        if len < Limits.minimumWindowMinutes { return String(localized: "A block must last at least 15 minutes.") }
        if len > Limits.maxWindowMinutes { return String(localized: "A block can last at most 22 hours, so there's always time to change it between windows.") }
        return nil
    }

    private var daysPicker: some View {
        VStack(spacing: 8) {
            DayChips(days: $plan.days, disabled: readOnly, color: color)
            Text(plan.days.isEmpty ? String(localized: "No days picked") : plan.days.dayText)
                .font(.p(13, .regular, .footnote)).foregroundStyle(plan.days.isEmpty ? Palette.rose : Palette.muted)
        }
        .padding(.vertical, 2)
    }

    // MARK: daily limit

    @ViewBuilder private var limitControls: some View {
        TimerDial(value: $plan.limitMinutes, range: Limits.limitMinutes, step: 5, color: color, face: .meter, readOnly: readOnly, label: "Daily time") {
            DialNumberButton(minutes: plan.limitMinutes, sub: "a day", typing: typing == .limit, readOnly: readOnly, label: "Daily time") {
                typing = typing == .limit ? nil : .limit
            }
        }
        if let r = existing, r.plan.isOn, usageShows(r) {
            UsageLine(rule: r).frame(maxWidth: 300)
        }
        if !readOnly {
            if typing == .limit {
                LengthEntry(range: Limits.limitMinutes, initial: plan.limitMinutes, pending: pending,
                            set: { plan.limitMinutes = $0; typing = nil }, cancel: { typing = nil })
                    .id("typing")
            } else {
                StepRow(lessLabel: "Less time", moreLabel: "More time",
                        middle: String(localized: "\(minutesText(Limits.limitMinutes.lowerBound)) to \(minutesText(Limits.limitMinutes.upperBound))"),
                        color: color,
                        less: { step(&plan.limitMinutes, by: plan.limitMinutes > 60 ? -15 : -5, in: Limits.limitMinutes) },
                        more: { step(&plan.limitMinutes, by: plan.limitMinutes >= 60 ? 15 : 5, in: Limits.limitMinutes) })
                Text("Drag the ring, or tap the number to type.").hint()
            }
        }
        resetRow
        daysPicker
        // a limit set after the day's use is already past it locks at once (Core counts the whole day)
        Text("When the time is used up, these apps lock until \(resetText). Today's use so far counts too, so a limit that's already used up locks as soon as you save it.")
            .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    private func usageShows(_ r: Rule) -> Bool {
        switch model.status(r) { case .counting, .reached, .onBreak: return true; default: return false }
    }

    /// The daily limit's "Limit resets at" row (a time-out's reset time is the last value in its sentence).
    private var resetRow: some View {
        Button { sub = .reset } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Limit resets at").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                    Text(verbatim: resetText).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                }
                Spacer()
                if !readOnly { Text("Change").font(.p(15, .regular, .subheadline)).foregroundStyle(Palette.brass) }
            }
            .card()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(readOnly)
        .id("reset")
    }

    /// "midnight" or "4:00 AM".
    private var resetText: String {
        plan.resetAt == .midnight ? String(localized: "midnight") : plan.resetAt.short
    }

    // MARK: time-out

    @ViewBuilder private var timeoutControls: some View {
        Button { sub = .use } label: {
            ZStack {
                // Sky: the canvas reaches past the ring, so its glow fades out instead of stopping at a square edge
                let room: CGFloat = Palette.isSky ? 24 : 0
                Canvas { ctx, size in
                    // one round (direction A): the use as an etched line, the break as a slot filled with light (it's
                    // the locked part)
                    let c = CGPoint(x: size.width / 2, y: size.height / 2), r = size.width / 2 - 10 - room
                    let ink: RingPainter.Ink = Palette.isSky ? .light : .flat
                    var p = RingPainter(size: .dial, center: c, r: r, w: 16, ink: ink, bloom: SkyTime.bloom)
                    p.flatTrack = Palette.wash(0.22)
                    p.timeout(&ctx, use: plan.limitMinutes, pause: plan.breakMinutes, progress: 0, breakLeft: nil,
                              colors: .of(ArcTheme.current.colors.kind(.timeout), ink: ink))
                }
                .padding(-room)
                VStack(spacing: 0) {
                    Text(verbatim: "\(plan.limitMinutes)+\(plan.breakMinutes)").font(.display(32, NumberSize.dial.weight, .largeTitle)).monospacedDigit()
                        .foregroundStyle(Palette.ink).onSky()
                    Text("min").font(.p(13, .regular, .footnote)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
                }
            }
            .frame(width: 180, height: 180)
            .dialLens(180)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(readOnly)
        .accessibilityLabel(Text("One round: \(minutesText(plan.limitMinutes)) of use, then a \(minutesText(plan.breakMinutes)) break."))

        TappableSentence(template: String(localized: "After %1$@ on %2$@, take a %3$@ break. Resets at %4$@."), tokens: [
            .init(text: minutesText(plan.limitMinutes), color: color, label: "Use time", enabled: !readOnly) { sub = .use },
            .init(text: appsWords, color: Palette.ink, label: "Apps") { showPicker = true },
            .init(text: minutesText(plan.breakMinutes), color: color, label: "Break", enabled: !readOnly) { sub = .pause },
            .init(text: resetText, color: Palette.ink, label: "Resets at", enabled: !readOnly) { sub = .reset },
        ])
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(done)

        VStack(alignment: .leading, spacing: 8) {
            Text("Blocked during each break").font(.p(13, .regular, .footnote)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
            AppStrip(selection: selection, domains: plan.domains, demoName: plan.name, addOnly: locked != nil) { showPicker = true }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        appsNotes
        if let r = existing { todayCard(r) }
        daysPicker
    }

    /// "3 apps" (what the sentence says the time-out counts), or "the apps you choose" before any are chosen.
    private var appsWords: String {
        #if DEBUG
        if Demo.isOn, selection.isEmpty, !Demo.icons(for: plan.name).isEmpty {
            return String(localized: "\(Demo.icons(for: plan.name).count) apps")
        }
        #endif
        return selection.isEmpty && plan.domains.isEmpty ? String(localized: "the apps you choose")
                                                         : AppsWords.of(selection, domains: plan.domains.count)
    }

    /// Today for an existing time-out: on a break or counting, and its use so far.
    private func todayCard(_ r: Rule) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Today").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                Spacer()
                Group {
                    switch model.status(r) {
                    case .onBreak(let until): Text("On a break until \(Fmt.time(until))")
                    case .counting: Text("Counting")
                    case .resting: Text("Not today")
                    case .stopped(let until): Text("Stopped until \(Fmt.moment(until, now: model.now))")
                    default: Text("Off")
                    }
                }
                .font(.p(14, .regular, .subheadline)).foregroundStyle(color)
            }
            if usageShows(r) { UsageLine(rule: r) }
        }
        .card()
    }

    // MARK: place

    @ViewBuilder private var placeControls: some View {
        if plan.places.isEmpty {
            Button { editingPlace = PlaceTarget(index: nil) } label: {
                VStack(spacing: 8) {
                    Image(systemName: "mappin.and.ellipse").font(.system(size: 30, weight: .light)).foregroundStyle(color)
                    Text("Choose a place").font(.p(16, .medium, .body)).foregroundStyle(Palette.brass)
                }
                .frame(maxWidth: .infinity, minHeight: 150)
                .surface(cornerRadius: 18)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.edge, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(readOnly)
        } else {
            let i = min(selectedPlace, plan.places.count - 1)
            // (guarded: a place taken out while its circle was being dragged must not crash the editor)
            PlaceRadiusMap(spots: plan.places, selected: i,
                           radius: Binding(get: { plan.places.indices.contains(i) ? plan.places[i].radius : Limits.defaultPlaceRadius },
                                           set: { if plan.places.indices.contains(i) { plan.places[i].radius = $0 } }),
                           color: color, readOnly: readOnly)
                .frame(height: 210)
            if !readOnly {
                Text("Drag the circle's edge to resize.").hint()
                if typing == .radius {
                    NumberEntry(caption: "Area around the pin, in meters", unit: "m",
                                range: Int(Limits.placeRadius.lowerBound)...Int(Limits.placeRadius.upperBound),
                                initial: Int(plan.places[i].radius),
                                outside: String(localized: "Choose an area from 100 to 1000 meters."), pending: pending,
                                set: { if plan.places.indices.contains(i) { plan.places[i].radius = Double(($0 + 5) / 10 * 10) }; typing = nil },
                                cancel: { typing = nil })
                        .id("typing")
                } else {
                    HStack {
                        StepButton(plus: false, label: "Smaller area", color: color) {
                            plan.places[i].radius = max(Limits.placeRadius.lowerBound, plan.places[i].radius - 50)
                        }
                        Spacer()
                        Button { typing = .radius } label: {
                            VStack(spacing: 0) {
                                NumberUnit(number: "\(Int(plan.places[i].radius))", unit: "m", size: .sheet)
                                Text("around the pin, tap to type").font(.p(12, .regular, .caption)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Area"))
                        .accessibilityValue(Text("\(Int(plan.places[i].radius)) m"))
                        .accessibilityHint(Text("Tap to type a value."))
                        Spacer()
                        StepButton(plus: true, label: "Bigger area", color: color) {
                            plan.places[i].radius = min(Limits.placeRadius.upperBound, plan.places[i].radius + 50)
                        }
                    }
                }
            }
            placeList
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("Ends").font(.p(13, .regular, .footnote)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
            SegmentedChoice(options: [(true, "When I leave"), (false, "After a set time")], value: $plan.untilLeave, color: color,
                            disabled: readOnly)
        }
        if !plan.untilLeave {
            Button { sub = .lasts } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Lasts").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                        Text("\(minutesText(plan.placeMinutes)) after you arrive").font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    if !readOnly { Text("Change").font(.p(15, .regular, .subheadline)).foregroundStyle(Palette.brass) }
                }
                .card()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(readOnly)
        }
        daysPicker
        Text(placeNote).hint().multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The block's places: pick which one the map changes, open one on the map, take one out, add another.
    private var placeList: some View {
        VStack(spacing: 6) {
            ForEach(Array(plan.places.enumerated()), id: \.offset) { i, spot in
                HStack(spacing: 10) {
                    Button { selectedPlace = i } label: {
                        Image(systemName: i == min(selectedPlace, plan.places.count - 1) ? "largecircle.fill.circle" : "circle")
                            .font(.system(size: 18)).foregroundStyle(color)
                            .frame(width: 36, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(plan.places.count > 1 ? 1 : 0)
                    .disabled(plan.places.count < 2)
                    .accessibilityLabel(Text("Show \(spot.name) on the map"))
                    Button { editingPlace = PlaceTarget(index: i) } label: {
                        HStack {
                            Text(verbatim: spot.name).font(.p(15, .regular, .subheadline)).foregroundStyle(Palette.ink).lineLimit(1)
                            Spacer()
                            Text("\(Int(spot.radius)) m").font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(readOnly)
                    if !readOnly {
                        Button {
                            plan.places.remove(at: i)
                            selectedPlace = max(0, min(selectedPlace, plan.places.count - 1))
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted)
                                .frame(width: 40, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Remove \(spot.name)"))
                    }
                }
            }
            if !readOnly && plan.places.count < Limits.maxPlaces {
                Button { editingPlace = PlaceTarget(index: nil) } label: {
                    Label("Add another place", systemImage: "plus").font(.p(15, .regular, .subheadline)).foregroundStyle(Palette.brass)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .surface(cornerRadius: 16)
    }

    private var placeNote: String {
        let several = plan.places.count > 1
        if plan.untilLeave {
            return several
                ? String(localized: "Starts when you arrive at any of these places on a selected day, and ends when you've left them all (after 12 hours at the latest). iOS notices arriving and leaving within a few minutes.")
                : String(localized: "Starts when you arrive on a selected day and ends when you leave (after 12 hours at the latest). iOS notices arriving and leaving within a few minutes.")
        }
        return several
            ? String(localized: "Starts when you arrive at any of these places on a selected day, and ends \(minutesText(plan.placeMinutes)) later, even if you leave sooner. iOS notices arriving within a few minutes.")
            : String(localized: "Starts when you arrive on a selected day and ends \(minutesText(plan.placeMinutes)) later, even if you leave sooner. iOS notices arriving within a few minutes.")
    }

    /// Location access, asked for only here: when a place block is set up. iOS asks twice (while using, then always);
    /// both answers are made in its own prompts. Stays usable on a running block (it's what lets it end when you leave).
    @ViewBuilder private var locationCard: some View {
        if (!isDemo || demoShot == "placenew") && (places.access != .always || places.backgroundOff) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Location access").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                Group {
                    switch places.access {
                    case .notAsked:
                        Text("A place block needs your location. Arc Lock watches only the places you choose, to start a block when you arrive and end it when you leave. Arc Lock never sends your location anywhere.")
                        Text("To work while Arc Lock is closed, place blocks need location access set to “Always”. iOS asks in two steps.")
                            .foregroundStyle(Palette.ink)
                        Button("Continue") { places.requestAccess() }.fontWeight(.semibold).foregroundStyle(Palette.brass)
                    case .whileUsing:
                        Text("Location access is “While Using”, so a place block can only start or end while Arc Lock is open. To work while it's closed, it needs “Always”.")
                        if places.askedAlways {
                            Text("You can change it in Settings › Arc Lock › Location.").foregroundStyle(Palette.ink)
                            Button("Open Settings") { openSettings() }.fontWeight(.semibold).foregroundStyle(Palette.brass)
                        } else {
                            Button("Continue") { places.requestAccess() }.fontWeight(.semibold).foregroundStyle(Palette.brass)
                        }
                    case .approximate:
                        Text("Precise Location is off for Arc Lock, so iOS can't tell when you arrive or leave. You can change it in Settings › Arc Lock › Location.")
                        Button("Open Settings") { openSettings() }.fontWeight(.semibold).foregroundStyle(Palette.brass)
                    case .denied:
                        Text("Location access is off for Arc Lock, so a place block can't start or end. You can change it in Settings › Arc Lock › Location.")
                        Button("Open Settings") { openSettings() }.fontWeight(.semibold).foregroundStyle(Palette.brass)
                    case .always:
                        // iOS doesn't wake Arc Lock for arrivals while Background App Refresh is off
                        if places.lowPower {
                            Text("Low Power Mode is on, so place blocks can't start or end while Arc Lock is closed.")
                        } else {
                            Text("Background App Refresh is off, so place blocks can't start or end while Arc Lock is closed. You can turn it on in Settings › General › Background App Refresh.")
                        }
                    }
                }
                .font(.p(14, .regular, .subheadline))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            }
            .card(color: Palette.cardHi)
        }
    }

    /// Saving would start it right away: you're at one of its places now (on a selected day) and it isn't running yet.
    private var startsAtPlaceNow: Bool {
        guard plan.kind == .place, plan.isOn, let here = places.location, here.timestamp.timeIntervalSinceNow > -300,
              plan.days.contains(Calendar.current.component(.weekday, from: Date())) else { return false }
        // saving starts a visit only for a new block, or when its places, days or ending change
        if let r = existing, !PlaceRules.restartsVisit(from: r.plan, to: plan) { return false }
        let slack = min(max(here.horizontalAccuracy, 0), 100)
        return plan.places.contains { here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) <= $0.radius + slack }
    }

    private var isDemo: Bool {
        #if DEBUG
        return Demo.isOn
        #else
        return false
        #endif
    }
    private var demoShot: String? {
        #if DEBUG
        return Demo.shot
        #else
        return nil
        #endif
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    // MARK: apps, websites, Strict lock, Delete

    /// Under the apps: what can't be done while it's locked, what counts, and the 49-app cap.
    @ViewBuilder private var appsNotes: some View {
        let notes: [(String, Bool)] = {
            var n: [(String, Bool)] = []
            if locked != nil { n.append((String(localized: "While it's locked you can add apps and websites, but not take any out."), false)) }
            if plan.kind == .limit { n.append((String(localized: "Time in these apps and websites adds up toward one daily limit."), false)) }
            if plan.kind == .timeout { n.append((String(localized: "Time in these apps and websites adds up toward each break."), false)) }
            if !plan.kind.countsUse && !selection.webDomainTokens.isEmpty {
                n.append((String(localized: "Websites picked here are blocked in Safari. To block a site in every browser, also add it by address below."), false))
            }
            if plan.kind.countsUse && !selection.webDomainTokens.isEmpty {
                n.append((String(localized: "Website time counts in Safari and in browsers that share it with Screen Time (turn that on in the browser's settings)."), false))
            }
            if selection.webDomainTokens.count > Limits.maxDomains { n.append((String(localized: "Choose at most \(Limits.maxDomains) websites."), true)) }
            if selection.applicationTokens.count > Limits.maxApps {
                n.append((String(localized: "Choose at most \(Limits.maxApps) apps or pick a whole category instead."), true))
            }
            return n
        }()
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(notes.enumerated()), id: \.offset) { _, n in
                    Text(n.0).foregroundStyle(n.1 ? Palette.rose : Palette.muted)
                }
            }
            .font(.p(13, .regular, .footnote))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
    }

    private var websitesNote: String {
        switch plan.kind {
        case .schedule: String(localized: "Blocked in Safari and every other browser. While a site is blocked, private browsing is off.")
        case .limit: String(localized: "Blocked in every browser once the time is used up. To count time on a site, also pick it above.")
        case .timeout: String(localized: "Blocked in every browser during each break. To count time on a site, also pick it above.")
        case .place: String(localized: "Blocked in Safari and every other browser while the block runs. While a site is blocked, private browsing is off.")
        }
    }

    private var strictSubtitle: String {
        switch plan.kind {
        case .schedule: String(localized: "Can't be stopped while it runs")
        case .limit: String(localized: "While it counts, a higher limit waits for the reset")
        case .timeout: String(localized: "Breaks can't be skipped")
        case .place: String(localized: "Can't be stopped while you're there")
        }
    }

    private var strictCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            ToggleCard(title: "Strict lock", subtitle: strictSubtitle, isOn: $plan.strict)
            Group {
                if model.lockInActive {
                    // a lock-in holds every block, strict or not: "any time" isn't true until it ends
                    Text("While you're locked in, it can't be stopped, loosened or deleted.").foregroundStyle(Palette.muted)
                }
                if plan.strict && !model.state.strictLock {
                    if let rule = existing, let until = model.strictHold(rule) {
                        Text("Strict lock is off in Settings. This block was active when you turned it off, so it stays strict until \(model.holdText(rule, until)).")
                            .foregroundStyle(Palette.rose)
                    } else {
                        Text("Strict lock is off in Settings, so for now this block can be stopped.")
                            .foregroundStyle(Palette.rose)
                    }
                }
            }
            .font(.p(13, .regular, .footnote))
            .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    @ViewBuilder private var deleteArea: some View {
        if existing != nil && !readOnly {
            if let until = lockedInUntil {
                Text("Delete is unavailable. You're locked in through \(Fmt.lastDay(endingAt: until)).")
                    .hint()
                    .padding(.top, 4)
            } else {
                Button("Delete block") { confirmDelete = true }
                    .buttonStyle(DangerButtonStyle())
                    .padding(.top, 4)
            }
        }
    }

    // MARK: sub-sheets

    @ViewBuilder private func subSheet(_ s: EditorSub) -> some View {
        switch s {
        case .use:
            LengthSheet(title: "Use before a break", sub: "of use", range: Limits.timeoutUseMinutes, dragStep: 5,
                        stepUp: { $0 >= 60 ? 15 : 5 }, stepDown: { $0 > 60 ? 15 : 5 },
                        presets: [10, 15, 20, 30, 45, 60], color: Palette.kind(.timeout), initial: plan.limitMinutes) { plan.limitMinutes = $0 }
        case .pause:
            LengthSheet(title: "Break length", sub: "break", range: Limits.breakMinutes, dragStep: 1,
                        stepUp: { $0 >= 60 ? 15 : ($0 >= 10 ? 5 : 1) }, stepDown: { $0 > 60 ? 15 : ($0 > 10 ? 5 : 1) },
                        presets: [5, 10, 15, 20, 30], color: Palette.kind(.timeout), initial: plan.breakMinutes) { plan.breakMinutes = $0 }
        case .lasts:
            LengthSheet(title: "Lasts", sub: "after you arrive", range: Limits.placeMinutes, dragStep: 15,
                        stepUp: { _ in 15 }, stepDown: { _ in 15 },
                        presets: [30, 60, 90, 120, 240], color: Palette.kind(.place), initial: plan.placeMinutes) { plan.placeMinutes = $0 }
        case .reset:
            ResetSheet(onTheHour: plan.kind == .limit, initial: plan.resetAt) { plan.resetAt = $0 }
        }
    }

    // MARK: actions

    private func step(_ value: inout Int, by delta: Int, in range: ClosedRange<Int>) {
        value = min(max(value + delta, range.lowerBound), range.upperBound)
    }

    /// End of the window that saving would start right now (nil when it wouldn't start now).
    private var startsNowUntil: Date? {
        guard plan.kind == .schedule, plan.isOn else { return nil }
        let wasRunning = existing.map { model.status($0).isBlocking } ?? false
        guard !wasRunning else { return nil }
        switch Status.of(plan, now: Date(), reachedAt: nil, calendar: .current) {
        case .running(let until): return until
        case .waiting(let next?) where next.timeIntervalSinceNow <= Engine.edge:     // starts within the minute
            return ScheduleMath.window(containing: next.addingTimeInterval(1), plan: plan, calendar: .current)?.end
        default: return nil
        }
    }

    private func save() {
        guard !done else { return }
        // a value typed but not Set yet, or an address typed but not added, is part of the change (or says why not)
        guard pending.commit() else { return }
        guard WebsitesCard.commit(&newDomain, to: &plan.domains, error: &domainError) else { return }
        typing = nil
        if startsNowUntil != nil { confirmStart = true } else if startsAtPlaceNow { confirmPlaceStart = true } else { commitSave() }
    }

    private func commitSave() {
        guard !done else { return }
        finish(model.save(plan: plan, selection: selection, id: existing?.id))
    }

    private func delete() {
        guard !done, let id = existing?.id else { return }
        finish(model.delete(id))
    }

    private func stop(_ target: StopTarget) {
        guard !done, case .rule(let id, _, _) = target else { return }
        switch model.stop(id) {
        case .refused(let why): refusal = why
        default:
            model.toast = target.done
            // nothing else was changed here: the editor has done its job
            if !changed { done = true; dismiss() }
        }
    }

    private func finish(_ outcome: AppModel.Outcome) {
        switch outcome {
        case .saved:
            done = true
            dismiss()
        case .scheduled(let at):
            done = true
            model.toast = String(localized: "Saved. It takes effect at \(Fmt.moment(at, now: model.now)). Until then the current version runs.")
            dismiss()
        case .refused(let why): refusal = why
        }
    }
}

/// The small sheets the editor opens.
enum EditorSub: String, Identifiable {
    case use, pause, lasts, reset
    var id: String { rawValue }
}

/// Which place the map picker edits: one of the block's places, or a new one.
struct PlaceTarget: Identifiable {
    let index: Int?
    var id: Int { index ?? -1 }
}

/// A time-out's apps as icons with their names under them (iOS draws both; Arc Lock never learns the names), the
/// websites typed by address, and a tile to choose or add more.
struct AppStrip: View {
    let selection: FamilyActivitySelection
    let domains: [String]
    var demoName: String?
    var addOnly = false
    let open: () -> Void
    private let shown = 11

    var body: some View {
        FlowLayout(spacing: 8, lineSpacing: 10) {
            ForEach(Array(items.prefix(shown).enumerated()), id: \.offset) { _, item in tile(item) }
            if items.count > shown {
                Text("+\(items.count - shown)").font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
                    .frame(width: 64, height: 46)
            }
            Button(action: open) {
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Palette.brass, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .overlay(Image(systemName: "plus").font(.system(size: 20, weight: .regular)).foregroundStyle(Palette.brass))
                        .frame(width: 46, height: 46)
                    Text(addOnly ? "Add" : (items.isEmpty ? "Choose" : "Change"))
                        .font(.p(11, .regular, .caption2)).foregroundStyle(Palette.muted).lineLimit(1)
                }
                .frame(width: 64)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(addOnly ? "Add apps & websites" : (items.isEmpty ? "Choose apps & websites" : "Change apps & websites")))
        }
    }

    private enum Item {
        case app(ApplicationToken), category(ActivityCategoryToken), web(WebDomainToken), domain(String)
        #if DEBUG
        case demo(symbol: String, hue: Double, name: String)
        #endif
    }

    private var items: [Item] {
        #if DEBUG
        if Demo.isOn, selection.isEmpty, let name = demoName, !Demo.icons(for: name).isEmpty {
            return Demo.icons(for: name).enumerated().map { i, icon in .demo(symbol: icon.symbol, hue: icon.hue, name: Demo.appName(icon.symbol)) }
                + domains.map { .domain($0) }
        }
        #endif
        return selection.applicationTokens.sorted { key($0) < key($1) }.map { .app($0) }
            + selection.categoryTokens.sorted { key($0) < key($1) }.map { .category($0) }
            + selection.webDomainTokens.sorted { key($0) < key($1) }.map { .web($0) }
            + domains.map { .domain($0) }
    }

    private func key<T: Encodable>(_ t: T) -> String { (try? JSONEncoder().encode(t)).map { $0.base64EncodedString() } ?? "" }

    @ViewBuilder private func tile(_ item: Item) -> some View {
        VStack(spacing: 4) {
            switch item {
            case .app(let t): Label(t).labelStyle(.iconOnly).scaleEffect(1.6).frame(width: 46, height: 46)
                Label(t).labelStyle(.titleOnly).font(.p(11, .regular, .caption2)).foregroundStyle(Palette.muted).lineLimit(1)
            case .category(let t): Label(t).labelStyle(.iconOnly).scaleEffect(1.6).frame(width: 46, height: 46)
                Label(t).labelStyle(.titleOnly).font(.p(11, .regular, .caption2)).foregroundStyle(Palette.muted).lineLimit(1)
            case .web(let t): Label(t).labelStyle(.iconOnly).scaleEffect(1.6).frame(width: 46, height: 46)
                Label(t).labelStyle(.titleOnly).font(.p(11, .regular, .caption2)).foregroundStyle(Palette.muted).lineLimit(1)
            case .domain(let d):
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.cardHi)
                    .overlay(Image(systemName: "globe").font(.system(size: 20, weight: .light)).foregroundStyle(Palette.muted))
                    .frame(width: 46, height: 46)
                Text(verbatim: d).font(.p(11, .regular, .caption2)).foregroundStyle(Palette.muted).lineLimit(1)
            #if DEBUG
            case .demo(let symbol, let hue, let name):
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hue: hue, saturation: 0.45, brightness: 0.62), Color(hue: hue, saturation: 0.55, brightness: 0.42)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white.opacity(0.9)))
                    .frame(width: 46, height: 46)
                Text(verbatim: name).font(.p(11, .regular, .caption2)).foregroundStyle(Palette.muted).lineLimit(1)
            #endif
            }
        }
        .frame(width: 64)
        .accessibilityElement(children: .combine)
    }
}

extension Text {
    /// The small centered hint under a control ("Drag the ring, or tap the number to type.").
    func hint() -> some View {
        font(.p(13, .regular, .footnote)).foregroundStyle(Palette.skyMuted).onSky(strong: true).multilineTextAlignment(.center)
    }
}
