import CoreLocation
import FamilyControls
import SwiftUI
import UIKit

/// Create or change a schedule, a daily limit or a time-out. What may be changed follows the lock policy:
/// a Strict-lock block that runs (or any block during a lock-in) only takes more apps and websites, and looser changes
/// to a counting limit or time-out wait until its next reset. A block without Strict lock can always be changed.
struct RuleEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let target: EditorTarget

    @State private var plan = RulePlan()
    @State private var selection = FamilyActivitySelection()
    @State private var showPicker = false
    @State private var newDomain = ""
    @State private var domainError = false
    @State private var confirmDelete = false
    @State private var showGaps = false
    @State private var confirmStart = false
    @State private var confirmPlaceStart = false
    @State private var editingPlace: PlaceTarget?
    @State private var loaded = false
    /// Why Save was refused, shown by this sheet itself (see problemAlert).
    @State private var refusal: String?
    /// Saved (or deleted): the sheet is closing, and another tap must not do it again — for a new block, a second copy.
    @State private var done = false
    @ObservedObject private var places = PlaceWatcher.shared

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

    var body: some View {
        NavigationStack {
            Form {
                lockNotice            // stays tappable: undoing a waiting change is always allowed
                Group {
                    if existing == nil { kindSection }
                    nameSection
                }
                .disabled(readOnly)
                // a locked block still takes more apps and websites (nothing can be taken out)
                appsSection
                websitesSection
                Group {
                    switch plan.kind {
                    case .schedule: whenSection
                    case .limit: limitSection
                    case .timeout: timeoutSection
                    case .place: EmptyView()
                    }
                }
                .disabled(readOnly)
                if plan.kind == .place {
                    // stays tappable on a running block: location access is what lets it end when you leave
                    locationSection
                    placeSection.disabled(readOnly)
                }
                Group {
                    strictSection
                    if existing != nil && !readOnly && lockedInUntil == nil { deleteSection }
                }
                .disabled(readOnly)
            }
            // saved: the sheet is closing. A tap now (a second one on a confirmation's button lands on the row under
            // it) could open the place map or the app picker, and opening one sheet while this one closes leaves this
            // one stuck on screen
            .allowsHitTesting(!done)
            .themedList()
            .safeAreaInset(edge: .bottom) {
                // why Save is off: pinned, so it shows wherever the looser edit was made
                if looserDuringLockIn {
                    Text("This change loosens the block. While you're locked in, only stricter changes can be saved.")
                        .font(.p(14, .regular, .subheadline))
                        .foregroundStyle(Palette.ink)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.cardHi, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.rose.opacity(0.6), lineWidth: 1))
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                        .accessibilityIdentifier("lockin.looser")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existing == nil ? newTitle : plan.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(readOnly && !addsSomething ? "Close" : "Cancel") { dismiss() }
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
            .sheet(item: $editingPlace) { target in
                PlacePicker(initial: target.index.flatMap { plan.places.indices.contains($0) ? plan.places[$0] : nil }) { spot in
                    if let i = target.index, plan.places.indices.contains(i) { plan.places[i] = spot } else { plan.places.append(spot) }
                }
            }
            .sheet(isPresented: $showGaps) { GapsGuideSheet().environmentObject(model) }
            .confirmationDialog(Text("Delete this block?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete() }
            } message: {
                if case .stricterOnly(let from) = access {
                    Text("It keeps working until \(Fmt.moment(from, now: model.now)) and is deleted then.")
                }
            }
        }
        .presentationBackground(Palette.night)
        .problemAlert($refusal)
        .onAppear(perform: load)
        #if DEBUG
        .task {
            if Demo.shot == "placepicker" { try? await Task.sleep(for: .milliseconds(600)); editingPlace = PlaceTarget(index: nil) }
            if Demo.shot == "editor-gaps" || Demo.shot == "editor-gap" { try? await Task.sleep(for: .milliseconds(600)); showGaps = true }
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
        if plan.kind == .place && existing != nil { places.locate() }      // for the "you're there now" check
    }

    private var newTitle: String {
        switch plan.kind {
        case .schedule: String(localized: "New schedule")
        case .limit: String(localized: "New daily limit")
        case .timeout: String(localized: "New time-out")
        case .place: String(localized: "New place block")
        }
    }

    // MARK: sections

    @ViewBuilder private var lockNotice: some View {
        switch access {
        case .locked(let until, let reason):
            notice("lock.fill", AppModel.addOnlyMessage(until: until, reason: reason, now: model.now))
        case .lockedIn(let until):
            notice("lock.fill", AppModel.lockInEditMessage(until: until))
        case .stricterOnly(let from) where plan.kind == .timeout:
            notice("clock.arrow.circlepath",
                   String(localized: "This time-out is locked in until it resets. Stricter changes apply now; anything else — more minutes of use, a shorter break, fewer apps or days, the reset time, deleting — starts at \(Fmt.moment(from, now: model.now))."))
        case .stricterOnly(let from):
            notice("clock.arrow.circlepath",
                   String(localized: "This limit is locked in until it resets. Stricter changes apply now; anything else — more time, fewer apps or days, the reset time, deleting — starts at \(Fmt.moment(from, now: model.now))."))
        case .free:
            EmptyView()
        }
        if let r = existing, let p = r.pending {
            Section {
                Text(p.plan == nil ? "This block will be deleted at \(Fmt.moment(model.effectiveDate(p, plan: r.plan), now: model.now))."
                                   : "Changes are waiting until \(Fmt.moment(model.effectiveDate(p, plan: r.plan), now: model.now)). Until then the current version runs.")
                    .foregroundStyle(Palette.muted)
                Button("Keep the current version") {
                    if let id = existing?.id { model.cancelPending(id); done = true; dismiss() }
                }
            }
            .listRowBackground(Palette.card)
        }
    }

    private func notice(_ icon: String, _ text: String) -> some View {
        Section {
            Label { Text(text).foregroundStyle(Palette.ink) } icon: { Image(systemName: icon).foregroundStyle(Palette.brass) }
                .font(.p(15, .regular, .subheadline))
        }
        .listRowBackground(Palette.cardHi)
    }

    private var kindSection: some View {
        Section {
            Picker("Kind", selection: Binding(get: { plan.kind }, set: { k in
                let was = plan.kind
                plan.kind = k
                if k != .schedule && plan.days == [2, 3, 4, 5, 6] { plan.days = Set(1...7) }
                if k == .timeout && was != .timeout { plan.limitMinutes = 20 }
                if k == .limit && was == .timeout { plan.limitMinutes = 30 }
                // a daily limit resets on the hour (see hourPicker): a time-out's 4:30 becomes 4:00
                if k == .limit && was != .limit && plan.resetAt.minute != 0 { plan.resetAt = TimeOfDay(plan.resetAt.hour, 0) }
                if k == .place { places.locate() }
            })) {
                Text("Schedule").tag(RuleKind.schedule)
                Text("Limit").tag(RuleKind.limit)
                Text("Time-out").tag(RuleKind.timeout)
                Text("Place").tag(RuleKind.place)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    private var nameSection: some View {
        Section {
            TextField("Name", text: $plan.name,
                      prompt: Text(namePrompt))
                .submitLabel(.done)
        } header: {
            Text("Name")
        } footer: {
            if !plan.hasName {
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
        .listRowBackground(Palette.card)
    }

    private var namePrompt: LocalizedStringKey {
        switch plan.kind {
        case .schedule: "Study, Sleep, Work…"
        case .limit: "Social, Games, Video…"
        case .timeout: "Shorts, Reels, Games…"
        case .place: "Library, School, Gym…"
        }
    }

    private var appsSection: some View {
        Section {
            if selection.isEmpty && !demoIcons {
                Text("Nothing chosen yet.").foregroundStyle(Palette.faint)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    TokenIcons(selection: selection, max: 8, demoName: plan.name)
                    if !selection.isEmpty { Text(selectionSummary).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted) }
                }
                .padding(.vertical, 4)
            }
            if locked != nil {
                Button("Add apps & websites") { showPicker = true }
            } else {
                Button(selection.isEmpty ? "Choose apps & websites" : "Change") { showPicker = true }
            }
        } header: {
            Text("Apps & websites")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if locked != nil {
                    Text("While it's locked you can add apps and websites, but not take any out.")
                }
                if plan.kind.countsUse {
                    Text(plan.kind == .limit ? "Time in these apps and websites adds up toward one daily limit."
                                             : "Time in these apps and websites adds up toward each break.")
                    Text("Website time counts in Safari and in browsers that share it with Screen Time (turn that on in the browser's settings).")
                } else if !selection.webDomainTokens.isEmpty {
                    Text("Websites picked here are blocked in Safari. To block a site in every browser, also add it by address below.")
                }
                if selection.webDomainTokens.count > Limits.maxDomains {
                    Text("Choose at most \(Limits.maxDomains) websites.").foregroundStyle(Palette.rose)
                }
                if selection.applicationTokens.count > Limits.maxApps {
                    Text("Choose at most \(Limits.maxApps) apps — or pick a whole category instead.").foregroundStyle(Palette.rose)
                }
            }
        }
        .listRowBackground(Palette.card)
    }

    private var demoIcons: Bool {
        #if DEBUG
        return Demo.isOn
        #else
        return false
        #endif
    }

    private var selectionSummary: String {
        var parts: [String] = []
        if !selection.applicationTokens.isEmpty { parts.append(String(localized: "\(selection.applicationTokens.count) apps")) }
        if !selection.categoryTokens.isEmpty { parts.append(String(localized: "\(selection.categoryTokens.count) categories")) }
        if !selection.webDomainTokens.isEmpty { parts.append(String(localized: "\(selection.webDomainTokens.count) websites")) }
        return parts.joined(separator: " · ")
    }

    private var websitesSection: some View {
        Section {
            ForEach(plan.domains, id: \.self) { d in
                Label(d, systemImage: "globe")
                    .swipeActions {
                        // a locked block keeps the websites it has; one added just now can still be taken back
                        if !(locked?.plan.domains.contains(d) ?? false) {
                            Button(role: .destructive) { plan.domains.removeAll { $0 == d } } label: { Label("Remove", systemImage: "trash") }
                        }
                    }
            }
            HStack {
                TextField("Website", text: $newDomain, prompt: Text("youtube.com"))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .onSubmit(addDomain)
                Button("Add", action: addDomain)
                    .buttonStyle(.borderless)
                    .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty || plan.domains.count >= Limits.maxDomains)
            }
        } header: {
            Text("Websites by address")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if domainError { Text("That doesn't look like a website address.").foregroundStyle(Palette.rose) }
                Text(websitesNote)
                Button { showGaps = true } label: {
                    Label("Close the gaps", systemImage: "checklist").font(.p(13, .medium, .footnote)).foregroundStyle(Palette.brass)
                }
                .buttonStyle(.borderless)
                .padding(.top, 2)
            }
        }
        .listRowBackground(Palette.card)
    }

    private var websitesNote: String {
        switch plan.kind {
        case .schedule: String(localized: "Blocked in Safari and every other browser. While a site is blocked, private browsing is off.")
        case .limit: String(localized: "Blocked in every browser once the time is used up. To count time on a site, also pick it above.")
        case .timeout: String(localized: "Blocked in every browser during each break. To count time on a site, also pick it above.")
        case .place: String(localized: "Blocked in Safari and every other browser while the block runs. While a site is blocked, private browsing is off.")
        }
    }

    // MARK: places

    /// Location access, asked for only here: when a place block is set up. iOS asks twice (while using, then always);
    /// both answers are made in its own prompts.
    @ViewBuilder private var locationSection: some View {
        if (!isDemo || demoShot == "placenew") && (places.access != .always || places.backgroundOff) {
            Section {
                switch places.access {
                case .notAsked:
                    Text("A place block needs your location. Arc Lock watches only the places you choose, to start a block when you arrive and end it when you leave. Arc Lock never sends your location anywhere.")
                    Text("To work while Arc Lock is closed, place blocks need location access set to “Always”. iOS asks in two steps.")
                        .foregroundStyle(Palette.ink)
                    Button("Continue") { places.requestAccess() }.fontWeight(.semibold)
                case .whileUsing:
                    Text("Location access is “While Using”, so a place block can only start or end while Arc Lock is open. To work while it's closed, it needs “Always”.")
                    if places.askedAlways {
                        Text("You can change it in Settings › Arc Lock › Location.").foregroundStyle(Palette.ink)
                        Button("Open Settings") { openSettings() }.fontWeight(.semibold)
                    } else {
                        Button("Continue") { places.requestAccess() }.fontWeight(.semibold)
                    }
                case .approximate:
                    Text("Precise Location is off for Arc Lock, so iOS can't tell when you arrive or leave. You can change it in Settings › Arc Lock › Location.")
                    Button("Open Settings") { openSettings() }.fontWeight(.semibold)
                case .denied:
                    Text("Location access is off for Arc Lock, so a place block can't start or end. You can change it in Settings › Arc Lock › Location.")
                    Button("Open Settings") { openSettings() }.fontWeight(.semibold)
                case .always:
                    // iOS doesn't wake Arc Lock for arrivals while Background App Refresh is off
                    if places.lowPower {
                        Text("Low Power Mode is on, so place blocks can't start or end while Arc Lock is closed.")
                    } else {
                        Text("Background App Refresh is off, so place blocks can't start or end while Arc Lock is closed. You can turn it on in Settings › General › Background App Refresh.")
                    }
                }
            } header: {
                Text("Location access")
            }
            .listRowBackground(Palette.cardHi)
        }
    }

    private var placeSection: some View {
        Section {
            if !plan.places.isEmpty {
                PlacesPreview(spots: plan.places)
                    .frame(height: 150)
                    .listRowInsets(EdgeInsets())
            }
            ForEach(Array(plan.places.enumerated()), id: \.offset) { i, spot in
                Button { editingPlace = PlaceTarget(index: i) } label: {
                    LabeledContent {
                        Text(distanceText(spot.radius)).foregroundStyle(Palette.muted)
                    } label: {
                        Label { Text(spot.name).foregroundStyle(Palette.ink).lineLimit(1) } icon: {
                            Image(systemName: "mappin.circle.fill").foregroundStyle(Palette.brass)
                        }
                    }
                }
                .swipeActions {
                    if !readOnly {
                        Button(role: .destructive) { plan.places.remove(at: i) } label: { Label("Remove", systemImage: "trash") }
                    }
                }
            }
            if !readOnly && plan.places.count < Limits.maxPlaces {
                Button(plan.places.isEmpty ? "Choose a place" : "Add another place") { editingPlace = PlaceTarget(index: nil) }
            }
            Picker("Ends", selection: $plan.untilLeave) {
                Text("When I leave").tag(true)
                Text("After a set time").tag(false)
            }
            if !plan.untilLeave {
                Stepper {
                    LabeledContent("Lasts") { Text(minutesText(plan.placeMinutes)).foregroundStyle(Palette.ink).monospacedDigit() }
                } onIncrement: {
                    step(&plan.placeMinutes, by: 15, in: Limits.placeMinutes)
                } onDecrement: {
                    step(&plan.placeMinutes, by: -15, in: Limits.placeMinutes)
                }
            }
            DayChips(days: $plan.days).padding(.vertical, 4)
        } header: {
            Text(plan.places.count > 1 ? "Places" : "Place")
        } footer: {
            Text(placeNote)
        }
        .listRowBackground(Palette.card)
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

    private func addDomain() {
        guard let d = Domains.normalize(newDomain) else { domainError = !newDomain.isEmpty; return }
        domainError = false
        if !plan.domains.contains(d) { plan.domains.append(d) }
        newDomain = ""
    }

    private var whenSection: some View {
        Section {
            timePicker("From", value: $plan.start)
            timePicker("To", value: $plan.end)
            DayChips(days: $plan.days).padding(.vertical, 4)
        } header: {
            Text("When")
        } footer: {
            Text(windowNote).foregroundStyle(problems.contains(.windowTooShort) || problems.contains(.windowTooLong) ? Palette.rose : Palette.muted)
        }
        .listRowBackground(Palette.card)
    }

    private var windowNote: String {
        if problems.contains(.windowTooShort) { return String(localized: "A block must last at least 15 minutes.") }
        if problems.contains(.windowTooLong) { return String(localized: "A block can last at most 22 hours, so there's always time to change it between windows.") }
        let len = minutesText(ScheduleMath.length(plan.start, plan.end))
        if ScheduleMath.isOvernight(plan) { return String(localized: "\(len), overnight — it ends the next morning.") }
        return String(localized: "\(len) each selected day.")
    }

    private func timePicker(_ title: LocalizedStringKey, value: Binding<TimeOfDay>) -> some View {
        DatePicker(title, selection: Binding(get: { value.wrappedValue.date }, set: { value.wrappedValue = TimeOfDay(date: $0) }),
                   displayedComponents: .hourAndMinute)
    }

    /// A daily limit resets on the hour: iOS counts a limit's earlier use from the start of an hour, so a reset like
    /// 4:30 would count use from before it. A time off the hour saved by an older version stays a choice until
    /// another is picked.
    private func hourPicker(_ title: LocalizedStringKey, value: Binding<TimeOfDay>) -> some View {
        var hours = (0..<24).map { TimeOfDay($0, 0) }
        if value.wrappedValue.minute != 0 { hours.append(value.wrappedValue); hours.sort() }
        return Picker(title, selection: value) {
            ForEach(hours, id: \.self) { t in Text(verbatim: t.text).tag(t) }
        }
        .pickerStyle(.menu)
    }

    private var limitSection: some View {
        Section {
            Stepper {
                LabeledContent("Each day") { Text(minutesText(plan.limitMinutes)).foregroundStyle(Palette.ink).monospacedDigit() }
            } onIncrement: {
                step(&plan.limitMinutes, by: plan.limitMinutes >= 60 ? 15 : 5, in: Limits.limitMinutes)
            } onDecrement: {
                step(&plan.limitMinutes, by: plan.limitMinutes > 60 ? -15 : -5, in: Limits.limitMinutes)
            }
            hourPicker("Resets at", value: $plan.resetAt)
            DayChips(days: $plan.days).padding(.vertical, 4)
        } header: {
            Text("Daily limit")
        } footer: {
            Text("When the time is used up, these apps lock until \(resetText). Today's use so far counts too, so a limit that's already used up locks as soon as you save it.")
        }
        .listRowBackground(Palette.card)
    }

    private var timeoutSection: some View {
        Section {
            Stepper {
                LabeledContent("After this much use") { Text(minutesText(plan.limitMinutes)).foregroundStyle(Palette.ink).monospacedDigit() }
            } onIncrement: {
                step(&plan.limitMinutes, by: plan.limitMinutes >= 60 ? 15 : 5, in: Limits.timeoutUseMinutes)
            } onDecrement: {
                step(&plan.limitMinutes, by: plan.limitMinutes > 60 ? -15 : -5, in: Limits.timeoutUseMinutes)
            }
            Stepper {
                LabeledContent("Take a break of") { Text(minutesText(plan.breakMinutes)).foregroundStyle(Palette.ink).monospacedDigit() }
            } onIncrement: {
                step(&plan.breakMinutes, by: breakStep(down: false), in: Limits.breakMinutes)
            } onDecrement: {
                step(&plan.breakMinutes, by: -breakStep(down: true), in: Limits.breakMinutes)
            }
            timePicker("Resets at", value: $plan.resetAt)
            DayChips(days: $plan.days).padding(.vertical, 4)
        } header: {
            Text("Time-out")
        } footer: {
            Text("After \(minutesText(plan.limitMinutes)) of use, these apps lock for \(minutesText(plan.breakMinutes)). Then they open again and the count starts over. It all starts fresh at \(resetText).")
        }
        .listRowBackground(Palette.card)
    }

    /// "midnight" or "4:00 AM".
    private var resetText: String {
        plan.resetAt == .midnight ? String(localized: "midnight") : plan.resetAt.text
    }

    private func step(_ value: inout Int, by delta: Int, in range: ClosedRange<Int>) {
        value = min(max(value + delta, range.lowerBound), range.upperBound)
    }

    /// 1-minute steps for short breaks, 5 up to an hour, then 15.
    private func breakStep(down: Bool) -> Int {
        let m = plan.breakMinutes
        if down { return m > 60 ? 15 : (m > 10 ? 5 : 1) }
        return m >= 60 ? 15 : (m >= 10 ? 5 : 1)
    }

    private var strictSection: some View {
        Section {
            Toggle("Strict lock", isOn: $plan.strict)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if model.lockInActive {
                    // a lock-in holds every block, strict or not: "any time" isn't true until it ends
                    Text("While you're locked in, it can't be stopped, loosened or deleted.")
                } else {
                    Text(plan.strict ? "While it runs, it can't be stopped, loosened or deleted." : "You can stop it or change it any time.")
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
        }
        .listRowBackground(Palette.card)
    }

    private var deleteSection: some View {
        Section {
            Button("Delete block", role: .destructive) { confirmDelete = true }
        }
        .listRowBackground(Palette.card)
    }

    // MARK: actions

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

/// Which place the map picker edits: one of the block's places, or a new one.
struct PlaceTarget: Identifiable {
    let index: Int?
    var id: Int { index ?? -1 }
}
