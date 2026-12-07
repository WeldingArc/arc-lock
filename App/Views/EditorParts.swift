// Parts of the 1.3 editors and sheets (prototype v6): typing boxes for times, lengths and numbers; the small sheets a
// time-out's sentence and a place's "Lasts" open; the apps and websites cards; the flowing time-out sentence; and the
// "Discard your changes?" question every sheet with changes asks before closing.
import FamilyControls
import SwiftUI

// MARK: - Typing boxes

/// The typing box that's open, if any: Save, Start or Lock in first applies what's typed in it (as Set would), and
/// stop if it isn't valid (the box then says why).
@MainActor final class PendingEntry: ObservableObject {
    /// The open box (a box opened in place of another can appear before the other has gone: only the owner clears it).
    private var owner: UUID?
    private var apply: (() -> Bool)?
    func register(_ box: UUID, _ apply: @escaping () -> Bool) { owner = box; self.apply = apply }
    func unregister(_ box: UUID) { if owner == box { owner = nil; apply = nil } }
    /// Applies what's typed in the open box. False when it isn't valid.
    func commit() -> Bool { apply?() ?? true }
}

/// Whether this iPhone shows the time with AM and PM (12-hour clock).
enum Clock {
    static var twelveHour: Bool {
        (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
    }
    static var am: String { Calendar.current.amSymbol }
    static var pm: String { Calendar.current.pmSymbol }
}

/// Type a time of day: hour, minutes and (on a 12-hour clock) AM or PM, then Set. `check` says what's wrong with a
/// time, if anything; `set` gets a time that passed it.
struct TimeEntry: View {
    let caption: LocalizedStringKey
    let initial: Int
    var hoursOnly = false
    var pending: PendingEntry?
    let check: (Int) -> String?
    let set: (Int) -> Void
    let cancel: () -> Void

    @State private var hour = ""
    @State private var minute = ""
    @State private var pm = false
    @State private var error: String?
    @State private var box = UUID()
    /// AM/PM is set once: onAppear runs again when iOS's app picker closes, and must not undo the reader's choice.
    @State private var loaded = false
    @FocusState private var focus: Field?
    private enum Field { case hour, minute }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(caption).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
            FlowLayout(spacing: 6, lineSpacing: 8) {
                // empty, with the current value in grey: typing replaces it, and what isn't typed stays
                TextField("Hour", text: $hour, prompt: Text(verbatim: shownHour))
                    .focused($focus, equals: .hour)
                    .accessibilityIdentifier("entry.hour")
                    .numberBox(width: 58)
                    .onSubmit { apply() }
                    .onChange(of: hour) { old, h in
                        if old != h { error = nil }
                        // iPad's keyboard also types letters and ":": keep the digits; ":" or "." moves on to the minutes
                        let d = digitsOnly(h)
                        if d != h {
                            hour = d
                            if !hoursOnly, h.contains(where: { $0 == ":" || $0 == "." }) { focus = .minute }
                            return
                        }
                        if h.count == 2, !hoursOnly, focus == .hour { focus = .minute }
                    }
                Text(verbatim: ":").font(.p(20, .light)).foregroundStyle(Palette.muted)
                TextField("Minutes", text: $minute, prompt: Text(verbatim: String(format: "%02d", initial % 60)))
                    .focused($focus, equals: .minute)
                    .accessibilityIdentifier("entry.minute")
                    .numberBox(width: 58)
                    .disabled(hoursOnly)
                    .opacity(hoursOnly ? 0.5 : 1)
                    .onSubmit { apply() }
                    .onChange(of: minute) { old, m in
                        if old != m { error = nil }
                        if digitsOnly(m) != m { minute = digitsOnly(m) }
                    }
                if Clock.twelveHour {
                    // iPad: no press fade on AM/PM. The fade, rendered on SwiftUI's own thread while the iPad
                    // keyboard's shortcut bar re-laid out, deadlocked the two (the app froze; simulator, 2026-12-05).
                    SegmentedChoice(options: [(false, LocalizedStringKey(Clock.am)), (true, LocalizedStringKey(Clock.pm))], value: $pm,
                                    pressEffect: !Device.isPad)
                        .frame(width: 104)
                }
                Button("Set") { apply() }.buttonStyle(SetButtonStyle())
            }
            if let error {
                Text(error).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.rose)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Cancel", action: cancel).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                .frame(minHeight: 36)
                .accessibilityIdentifier("typing.cancel")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(cornerRadius: 16)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.edge, lineWidth: 1))
        .onAppear {
            if !loaded { loaded = true; pm = initial / 60 >= 12 }
            pending?.register(box) { apply() }
            Task { try? await Task.sleep(for: .milliseconds(250)); focus = .hour }
        }
        .onDisappear { pending?.unregister(box) }
    }

    /// The hour as the box shows it ("9" on a 12-hour clock, "21" on a 24-hour one).
    private var shownHour: String {
        let h = initial / 60
        return Clock.twelveHour ? String(h % 12 == 0 ? 12 : h % 12) : String(h)
    }

    @discardableResult private func apply() -> Bool {
        // a box left empty keeps the value it shows in grey
        let hour = hour.trimmingCharacters(in: .whitespaces), minute = minute.trimmingCharacters(in: .whitespaces)
        guard let h = Int(hour.isEmpty ? shownHour : hour) else { error = String(localized: "Type the hour first."); return false }
        let m = minute.isEmpty ? initial % 60 : (Int(minute) ?? -1)
        guard (0...23).contains(h), (0...59).contains(m) else {
            error = Clock.twelveHour ? String(localized: "Type an hour from 1 to 12 and minutes from 0 to 59.")
                                     : String(localized: "Type an hour from 0 to 23 and minutes from 0 to 59.")
            return false
        }
        let hh = !Clock.twelveHour || h == 0 || h > 12 ? h : (h % 12) + (pm ? 12 : 0)
        guard Clock.twelveHour || hour.isEmpty || (0...23).contains(h) else { error = String(localized: "Type the hour first."); return false }
        let value = hh * 60 + (hoursOnly ? 0 : m)
        if let why = check(value) { error = why; return false }
        focus = nil
        set(value)
        return true
    }
}

/// Type a length in hours and minutes, then Set.
struct LengthEntry: View {
    let range: ClosedRange<Int>
    let initial: Int
    var pending: PendingEntry?
    let set: (Int) -> Void
    let cancel: () -> Void

    @State private var hours = ""
    @State private var minutes = ""
    @State private var error: String?
    @State private var box = UUID()
    @FocusState private var focus: Field?
    private enum Field { case hours, minutes }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Type a length from \(minutesText(range.lowerBound)) to \(minutesText(range.upperBound)).")
                .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
            FlowLayout(spacing: 6, lineSpacing: 8) {
                TextField("Hours", text: $hours, prompt: Text(verbatim: String(initial / 60)))
                    .focused($focus, equals: .hours)
                    .accessibilityIdentifier("entry.hours")
                    .numberBox(width: 58)
                    .onSubmit { apply() }
                    .onChange(of: hours) { old, h in
                        if old != h { error = nil }
                        if digitsOnly(h) != h { hours = digitsOnly(h) }
                    }
                Text("hr").font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                TextField("Minutes", text: $minutes, prompt: Text(verbatim: String(initial % 60)))
                    .focused($focus, equals: .minutes)
                    .accessibilityIdentifier("entry.minutes")
                    .numberBox(width: 58)
                    .onSubmit { apply() }
                    .onChange(of: minutes) { old, m in
                        if old != m { error = nil }
                        if digitsOnly(m) != m { minutes = digitsOnly(m) }
                    }
                Text("min").font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                Button("Set") { apply() }.buttonStyle(SetButtonStyle())
            }
            if let error {
                Text(error).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.rose)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Cancel", action: cancel).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                .frame(minHeight: 36)
                .accessibilityIdentifier("typing.cancel")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(cornerRadius: 16)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.edge, lineWidth: 1))
        .onAppear {
            pending?.register(box) { apply() }
            Task { try? await Task.sleep(for: .milliseconds(250)); focus = initial >= 60 ? .hours : .minutes }
        }
        .onDisappear { pending?.unregister(box) }
    }

    @discardableResult private func apply() -> Bool {
        // a box left empty keeps the value it shows in grey; anything that isn't a whole number is refused
        let hours = hours.trimmingCharacters(in: .whitespaces), minutes = minutes.trimmingCharacters(in: .whitespaces)
        guard let h = hours.isEmpty ? initial / 60 : Int(hours), let m = minutes.isEmpty ? initial % 60 : Int(minutes), h >= 0, m >= 0 else {
            error = String(localized: "Use whole numbers for hours and minutes.")
            return false
        }
        // a very long number is out of range, not a crash (h * 60 overflowed at 18 digits)
        let (hm, o1) = h.multipliedReportingOverflow(by: 60)
        let (v, o2) = hm.addingReportingOverflow(m)
        guard !o1, !o2, range.contains(v) else {
            error = String(localized: "Choose between \(minutesText(range.lowerBound)) and \(minutesText(range.upperBound)).")
            return false
        }
        focus = nil
        set(v)
        return true
    }
}

/// Type a whole number with its unit ("150 m", "7 days"), then Set.
struct NumberEntry: View {
    let caption: LocalizedStringKey
    let unit: LocalizedStringKey
    let range: ClosedRange<Int>
    let initial: Int
    /// What to say when the number is outside the range.
    let outside: String
    var pending: PendingEntry?
    let set: (Int) -> Void
    let cancel: () -> Void

    @State private var text = ""
    @State private var error: String?
    @State private var box = UUID()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(caption).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
            FlowLayout(spacing: 6, lineSpacing: 8) {
                TextField(caption, text: $text, prompt: Text(verbatim: String(initial)))
                    .focused($focused)
                    .accessibilityIdentifier("entry.number")
                    .numberBox(width: 80)
                    .onSubmit { apply() }
                    .onChange(of: text) { old, t in
                        if old != t { error = nil }
                        if digitsOnly(t) != t { text = digitsOnly(t) }
                    }
                Text(unit).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                Button("Set") { apply() }.buttonStyle(SetButtonStyle())
            }
            if let error {
                Text(error).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.rose)
            }
            Button("Cancel", action: cancel).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                .frame(minHeight: 36)
                .accessibilityIdentifier("typing.cancel")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(cornerRadius: 16)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.edge, lineWidth: 1))
        .onAppear {
            pending?.register(box) { apply() }
            Task { try? await Task.sleep(for: .milliseconds(250)); focused = true }
        }
        .onDisappear { pending?.unregister(box) }
    }

    @discardableResult private func apply() -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let v = t.isEmpty ? initial : Int(t), range.contains(v) else { error = outside; return false }
        focused = false
        set(v)
        return true
    }
}

/// The ASCII digits of what was typed or pasted (iPad's keyboard also types letters, symbols and spaces).
private func digitsOnly(_ s: String) -> String { s.filter { $0.isASCII && $0.isNumber } }

private extension View {
    /// A number typing box: centered digits, the number pad (iPhone) or the keyboard's number row (iPad).
    func numberBox(width: CGFloat) -> some View {
        // iPad: since iPadOS 26 a number pad can open as a small floating pad, and a tap outside it (the other box,
        // Set) only closes the pad, so moving between boxes took two taps. The docked keyboard on its number row
        // lets every tap through; no word suggestions over a number. iPhone keeps the number pad.
        self.keyboardType(Device.isPad ? .numbersAndPunctuation : .numberPad)
            .autocorrectionDisabled()
            .multilineTextAlignment(.center)
            .font(.p(20, .light, .title3))
            .monospacedDigit()
            .foregroundStyle(Palette.ink)
            .frame(width: width)
            .fieldBox()
    }
}

// MARK: - Steppers under a dial

/// − [range or note] + under a dial, and the hint for the dial.
struct StepRow: View {
    let lessLabel: LocalizedStringKey
    let moreLabel: LocalizedStringKey
    let middle: String
    var color: Color = Palette.brass
    let less: () -> Void
    let more: () -> Void

    var body: some View {
        HStack {
            StepButton(plus: false, label: lessLabel, color: color, action: less)
            Spacer()
            Text(verbatim: middle).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
                .multilineTextAlignment(.center)
            Spacer()
            StepButton(plus: true, label: moreLabel, color: color, action: more)
        }
    }
}

/// The number in the middle of a timer dial: tap it to type the length.
struct DialNumberButton: View {
    let minutes: Int
    let sub: LocalizedStringKey
    var typing = false
    var readOnly = false
    let label: LocalizedStringKey
    let tap: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            Button(action: tap) {
                DurationNumber(minutes: minutes)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(typing ? Palette.brass : .clear, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(readOnly)
            .accessibilityLabel(Text(label))
            .accessibilityValue(Text(verbatim: minutesText(minutes)))
            .accessibilityHint(Text("Tap to type a value."))
            Text(sub).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
        }
    }
}

// MARK: - A length in its own sheet (a time-out's use and break, a place block's "Lasts")

struct LengthSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: LocalizedStringKey
    let sub: LocalizedStringKey
    let range: ClosedRange<Int>
    let dragStep: Int
    let stepUp: (Int) -> Int
    let stepDown: (Int) -> Int
    let presets: [Int]
    let color: Color
    let initial: Int
    let done: (Int) -> Void

    @State private var value = 0
    @State private var typing = false
    @State private var loaded = false
    @State private var askDiscard = false
    @State private var finished = false
    @StateObject private var pending = PendingEntry()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    TimerDial(value: $value, range: range, step: dragStep, color: color, label: title) {
                        DialNumberButton(minutes: value, sub: sub, typing: typing, label: title) { typing.toggle() }
                    }
                    if typing {
                        LengthEntry(range: range, initial: value, pending: pending, set: { value = $0; typing = false }, cancel: { typing = false })
                    } else {
                        StepRow(lessLabel: "Less", moreLabel: "More",
                                middle: String(localized: "\(minutesText(range.lowerBound)) to \(minutesText(range.upperBound))"),
                                less: { value = max(range.lowerBound, value - stepDown(value)) },
                                more: { value = min(range.upperBound, value + stepUp(value)) })
                        Text("Drag the ring, or tap the number to type.").font(.p(13, .regular, .footnote)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
                    }
                    ChipFlow(presets: presets, value: $value)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: value) { _, _ in typing = false }       // the ring or a preset: the typed text is stale
            .screenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if value != initial || typing { askDiscard = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        guard !finished, pending.commit() else { return }
                        finished = true
                        done(value)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .discardQuestion($askDiscard) { dismiss() }
        }
        .allowsHitTesting(!finished)
        .interactiveDismissDisabled(value != initial || typing)
        .sheetBackground()
        .onAppear { if !loaded { loaded = true; value = initial } }
    }
}

/// Preset chips ("10 min", "1 hr"), centered and wrapping.
struct ChipFlow: View {
    let presets: [Int]
    @Binding var value: Int
    var color: Color = Palette.brass
    var body: some View {
        FlowLayout(spacing: 6, lineSpacing: 6, centered: true) {
            ForEach(presets, id: \.self) { p in
                ChipButton(title: minutesText(p), on: value == p, color: color) { value = p }
            }
        }
    }
}

// MARK: - When the count resets

/// "Limit resets at" (a daily limit) or "Resets at" (a time-out): midnight or an early-morning hour, or a typed time. A
/// daily limit resets on the hour (iOS counts a limit's earlier use from the start of an hour); a time-out at any minute.
struct ResetSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onTheHour: Bool
    let initial: TimeOfDay
    let done: (TimeOfDay) -> Void
    @State private var value = TimeOfDay.midnight
    @State private var loaded = false
    @State private var askDiscard = false
    @State private var typing = false
    @State private var finished = false
    @StateObject private var pending = PendingEntry()

    private var options: [TimeOfDay] {
        var o = [TimeOfDay.midnight, TimeOfDay(2, 0), TimeOfDay(3, 0), TimeOfDay(4, 0), TimeOfDay(5, 0)]
        if !o.contains(initial) { o.append(initial); o.sort() }
        return o
    }

    /// "Limit resets at 4 AM", or for a time-out "Resets at 4:30 AM".
    private var resetLine: Text {
        let when = value == .midnight ? String(localized: "midnight") : value.short
        return onTheHour ? Text("Limit resets at \(when)") : Text("Resets at \(when)")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("The count starts again from zero at this time each day.")
                        .font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(options, id: \.self) { t in
                            ChipButton(title: t == .midnight ? String(localized: "Midnight") : t.short, on: value == t) { value = t; typing = false }
                        }
                    }
                    if typing {
                        TimeEntry(caption: onTheHour ? "Type an hour. A daily limit resets on the hour." : "Type a time, then press Set.",
                                  initial: value.minutes, hoursOnly: onTheHour, pending: pending, check: { _ in nil },
                                  set: { value = TimeOfDay(minutes: $0); typing = false }, cancel: { typing = false })
                    } else {
                        Button { typing = true } label: {
                            Label("Type another time", systemImage: "keyboard").font(.p(15, .regular, .subheadline))
                        }
                        .foregroundStyle(Palette.brass)
                    }
                    resetLine
                        .font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .navigationTitle(onTheHour ? Text("Limit resets at") : Text("Resets at"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if value != initial || typing { askDiscard = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        guard !finished, pending.commit() else { return }
                        finished = true
                        done(value)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .discardQuestion($askDiscard) { dismiss() }
            #if DEBUG
            .task { if Demo.shot == "limit-reset-type" { typing = true } }
            #endif
        }
        .allowsHitTesting(!finished)
        .interactiveDismissDisabled(value != initial || typing)
        .presentationDetents([.medium, .large])
        .sheetBackground()
        .onAppear { if !loaded { loaded = true; value = initial } }
    }
}

// MARK: - Discarding

extension View {
    /// "Discard your changes?" before a sheet with changes closes.
    func discardQuestion(_ asking: Binding<Bool>, discard: @escaping () -> Void) -> some View {
        modifier(DiscardQuestion(asking: asking, discard: discard))
    }
}

/// iOS 26 and later show the question as a popover; a sheet asked to close while its popover is still closing stays
/// open (found by the UI tests). So Discard closes the sheet once the popover has gone.
private struct DiscardQuestion: ViewModifier {
    @Binding var asking: Bool
    let discard: () -> Void
    @State private var chosen = false

    func body(content: Content) -> some View {
        content
            .confirmationDialog(Text("Discard your changes?"), isPresented: $asking, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { chosen = true }
                Button("Keep editing", role: .cancel) {}
            }
            .onChange(of: asking) { _, open in
                guard !open, chosen else { return }
                chosen = false
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    discard()
                }
            }
    }
}

// MARK: - Apps and websites

/// The apps a block blocks (or counts): their icons, or "Nothing chosen yet", and a button to choose or add more.
struct AppsCard: View {
    let title: LocalizedStringKey
    let selection: FamilyActivitySelection
    var demoName: String?
    /// Locked: apps can only be added.
    var addOnly = false
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                    if selection.isEmpty && !demoIcons {
                        Text("Nothing chosen yet").font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.muted)
                    } else {
                        TokenIcons(selection: selection, max: 6, demoName: demoName)
                    }
                }
                Spacer(minLength: 6)
                Text(addOnly ? "Add apps" : (selection.isEmpty && !demoIcons ? "Choose" : "Change"))
                    .font(.p(15, .regular, .subheadline)).foregroundStyle(Palette.brass)
            }
            .card()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(addOnly ? "Add apps & websites" : (selection.isEmpty ? "Choose apps & websites" : "Change apps & websites")))
        .accessibilityValue(Text(selection.isEmpty ? String(localized: "Nothing chosen yet") : AppsWords.of(selection, domains: 0)))
    }

    private var demoIcons: Bool {
        #if DEBUG
        return Demo.isOn && demoName.map { !Demo.icons(for: $0).isEmpty } == true
        #else
        return false
        #endif
    }
}

/// "3 apps", "2 apps, 1 category and 1 website": what a selection holds, in words (Arc Lock never learns app names).
enum AppsWords {
    static func of(_ s: FamilyActivitySelection, domains: Int) -> String {
        var parts: [String] = []
        if !s.applicationTokens.isEmpty { parts.append(String(localized: "\(s.applicationTokens.count) apps")) }
        if !s.categoryTokens.isEmpty { parts.append(String(localized: "\(s.categoryTokens.count) categories")) }
        let webs = s.webDomainTokens.count + domains
        if webs > 0 { parts.append(String(localized: "\(webs) websites")) }
        return ListFormatter.localizedString(byJoining: parts)
    }
}

/// Websites typed by address: each one as a chip with ×, and a box to add another. Blocked in every browser.
struct WebsitesCard: View {
    @Binding var domains: [String]
    /// What's typed in the box and not added yet (Save and Start add it, or say why not).
    @Binding var newDomain: String
    @Binding var error: String?
    /// Addresses that can't be taken out (a locked block keeps what it has).
    var kept: Set<String> = []
    let note: String
    var showGaps: (() -> Void)?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Websites").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
            if !domains.isEmpty {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(domains, id: \.self) { d in
                        HStack(spacing: 2) {
                            Text(verbatim: d).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.ink)
                                .padding(.leading, 10)
                            if !kept.contains(d) {
                                Button { domains.removeAll { $0 == d } } label: {
                                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted)
                                        .frame(width: 36, height: 36).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text("Remove \(d)"))
                            } else {
                                Spacer().frame(width: 10)
                            }
                        }
                        .frame(minHeight: 36)
                        .background(Capsule().fill(Palette.track))
                    }
                }
            }
            HStack(spacing: 6) {
                TextField("Website", text: $newDomain, prompt: Text(verbatim: "youtube.com").foregroundStyle(Palette.faint))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .focused($focused)
                    .onSubmit(add)
                    .accessibilityLabel(Text("Website"))
                    .font(.p(16, .regular, .body))
                    .fieldBox(focused: focused)
                Button("Add", action: add)
                    .buttonStyle(SetButtonStyle())
                    .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let error {
                Text(error).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.rose)
            }
            Text(note).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let showGaps {
                Button(action: showGaps) {
                    Label("Block the workarounds", systemImage: "checklist")
                        .font(.p(14, .medium, .subheadline)).foregroundStyle(Palette.brass)
                        .frame(minHeight: 36)
                }
                .buttonStyle(.plain)
            }
        }
        .card()
        .onChange(of: domains) { _, _ in if !newDomain.isEmpty, error != nil { error = nil } }
        .id("websites")
    }

    private func add() { _ = Self.commit(&newDomain, to: &domains, error: &error) }

    /// Adds what's typed (if anything). False when it isn't a website address, or the block has as many as it can
    /// hold (`error` then says so, and the address stays in the box).
    static func commit(_ typed: inout String, to domains: inout [String], error: inout String?) -> Bool {
        guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return true }
        guard let d = Domains.normalize(typed) else {
            error = String(localized: "That doesn't look like a website address.")
            return false
        }
        if !domains.contains(d) {
            guard domains.count < Limits.maxDomains else {
                error = String(localized: "Choose at most \(Limits.maxDomains) websites.")
                return false
            }
            domains.append(d)
        }
        error = nil
        typed = ""
        return true
    }
}

// MARK: - Layout

/// Lays its parts out in lines, wrapping like text. A part marked `.noSpaceBefore()` sticks to the one before it
/// (punctuation, a Korean particle).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6
    var centered = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = lines(proposal.width ?? .infinity, subviews)
        let h = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(rows.count - 1, 0))
        let w = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in lines(bounds.width, subviews) {
            var x = centered ? bounds.minX + (bounds.width - row.width) / 2 : bounds.minX
            for (i, item) in row.items.enumerated() {
                if i > 0 { x += item.gap }
                subviews[item.index].place(at: CGPoint(x: x, y: y + (row.height - item.size.height) / 2),
                                           proposal: ProposedViewSize(item.size))
                x += item.size.width
            }
            y += row.height + lineSpacing
        }
    }

    private struct Item { let index: Int; let size: CGSize; let gap: CGFloat }
    private struct Row { var items: [Item] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func lines(_ maxWidth: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, v) in subviews.enumerated() {
            let size = v.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            let gap = v[NoSpaceBefore.self] ? 0 : spacing
            var row = rows[rows.count - 1]
            let extra = row.items.isEmpty ? size.width : gap + size.width
            if !row.items.isEmpty, row.width + extra > maxWidth, !v[NoSpaceBefore.self] {
                rows.append(Row())
                row = Row()
                row.items.append(Item(index: i, size: size, gap: 0))
                row.width = size.width
            } else {
                row.items.append(Item(index: i, size: size, gap: row.items.isEmpty ? 0 : gap))
                row.width += row.items.count == 1 ? size.width : gap + size.width
            }
            row.height = max(row.height, size.height)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.items.isEmpty }
    }
}

private struct NoSpaceBefore: LayoutValueKey { static let defaultValue = false }

extension View {
    /// In a FlowLayout: no gap before this part (it sticks to the one before it).
    func noSpaceBefore(_ on: Bool = true) -> some View { layoutValue(key: NoSpaceBefore.self, value: on) }
}

// MARK: - The time-out sentence

/// A sentence with values you can tap ("After [20 min] on [3 apps], take a [10 min] break."), wrapping like text in
/// any language: the template's %1$@ … %n$@ mark where each value goes.
struct TappableSentence: View {
    struct Token {
        let text: String
        let color: Color
        /// What the value is, for VoiceOver and the UI tests ("Use time"); the value itself is its text.
        let label: LocalizedStringKey
        var enabled = true
        let tap: () -> Void
    }
    let template: String
    let tokens: [Token]

    var body: some View {
        FlowLayout(spacing: 7, lineSpacing: 4) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                switch piece.kind {
                case .word(let w):
                    Text(verbatim: w).font(.p(24, .light, .title2)).foregroundStyle(Palette.ink)
                        .noSpaceBefore(piece.glued)
                        .accessibilityHidden(true)
                case .token(let i):
                    let t = tokens[i]
                    Button(action: t.tap) {
                        Text(verbatim: t.text).font(.p(24, .regular, .title2)).foregroundStyle(t.color)
                            .padding(.bottom, 3)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(t.color.opacity(0.85)).frame(height: 2)
                            }
                            .contentShape(Rectangle().inset(by: -6))
                    }
                    .buttonStyle(.plain)
                    .disabled(!t.enabled)
                    .noSpaceBefore(piece.glued)
                    .accessibilityLabel(Text(t.label))
                    .accessibilityValue(Text(verbatim: t.text))
                }
            }
        }
        // VoiceOver: the whole sentence first, then each value as a button
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: plain))
    }

    private enum Kind { case word(String), token(Int) }
    private struct Piece { let kind: Kind; let glued: Bool }

    /// The template cut into words and values; a part right after another without a space is glued to it.
    private var pieces: [Piece] {
        var out: [Piece] = []
        var rest = Substring(template)
        var pendingSpace = true
        while !rest.isEmpty {
            if rest.hasPrefix("%"), let end = rest.firstIndex(of: "@"), let n = Int(rest[rest.index(after: rest.startIndex)..<end].prefix { $0.isNumber }) {
                out.append(Piece(kind: .token(n - 1), glued: !pendingSpace && !out.isEmpty))
                rest = rest[rest.index(after: end)...]
                pendingSpace = false
                continue
            }
            if rest.first == " " {
                rest = rest.drop { $0 == " " }
                pendingSpace = true
                continue
            }
            let word = rest.prefix { $0 != " " && $0 != "%" }
            if word.isEmpty { // a lone %
                out.append(Piece(kind: .word("%"), glued: !pendingSpace && !out.isEmpty))
                rest = rest.dropFirst()
            } else {
                out.append(Piece(kind: .word(String(word)), glued: !pendingSpace && !out.isEmpty))
                rest = rest.dropFirst(word.count)
            }
            pendingSpace = false
        }
        return out.filter { if case .token(let i) = $0.kind { return tokens.indices.contains(i) }; return true }
    }

    private var plain: String {
        var s = template
        for (i, t) in tokens.enumerated() { s = s.replacingOccurrences(of: "%\(i + 1)$@", with: t.text) }
        return s
    }
}
