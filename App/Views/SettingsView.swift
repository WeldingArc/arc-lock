import SwiftUI
import UIKit

/// Settings (1.3): each switch in its own card with what it does under its name (Strict lock, deletion protection,
/// heads-ups), Appearance (theme and app icon), Block the workarounds (guides), About.
struct SettingsTab: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var showGuide = false
    /// iOS's notifications are off for Arc Lock (heads-ups switched on can't arrive).
    @State private var notificationsOff = false
    @AppStorage(ArcTheme.key, store: AppGroup.defaults) private var themeRaw = ArcTheme.standard.rawValue
    @State private var icon = SettingsTab.currentIcon
    @State private var aboutOpen = false
    /// The guide's pages pushed on this tab (Block the workarounds › one Gap's page).
    @State private var path: [GuideRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                List {
                    strictSection
                    protectionSection
                    headsUpSection
                    Section { ScreenTimeCard().cardRow() }
                    appearanceSection
                        .id("appearance")
                    // the guides sit at the bottom, above About (Josh 2026-12-01)
                    gapsSection
                    aboutSection
                }
                .listRowSpacing(Palette.isSky ? 0 : 6)      // Sky: one glass plate per section
                .themedList()
                .navigationTitle("Settings")
                .guideDestinations()
                .task { await readNotifications() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await readNotifications() } }      // back from iOS's Settings
                }
                #if DEBUG
                .task {
                    if Demo.shot == "appearance" { try? await Task.sleep(for: .milliseconds(400)); proxy.scrollTo("appearance", anchor: .top) }
                    if Demo.shot == "guide" { showGuide = true }
                    if Demo.shot == "gaps" { path = [.gaps] }
                    if let shot = Demo.shot, shot.hasPrefix("gap-"), let gap = Gap(rawValue: String(shot.dropFirst(4))) {
                        path = [.gaps, .gap(gap)]
                    }
                }
                #endif
            }
            .sheet(isPresented: $showGuide) { HarderGuide() }
        }
    }

    private func readNotifications() async {
        #if DEBUG
        if Demo.isOn { return }
        #endif
        notificationsOff = await AppModel.notificationsOff()
    }

    // MARK: Strict lock & deletion protection

    private var strictSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                ToggleCard(title: "Strict lock",
                           subtitle: model.state.strictLock
                           ? String(localized: "Blocks set to Strict lock can't be stopped, loosened or deleted while they run. Turning it off works right away; a block that's running or counting stays strict until its own reset, or until it ends.")
                           : String(localized: "Off: blocks can be stopped or changed any time. A block that was running or counting when you turned it off stays strict until its own reset, or until it ends. Lock-in needs it on."),
                           isOn: Binding(get: { model.state.strictLock }, set: { on in
                               switch model.setStrictLock(on) {
                               case .refused(let why): model.problem = why
                               case .saved, .scheduled:
                                   if !on, !model.heldRules.isEmpty || model.sessionHeld {
                                       model.toast = String(localized: "Strict lock is off. Blocks running now stay strict until they reset or end.")
                                   }
                               }
                           }))
                ForEach(model.heldRules) { rule in
                    if let until = model.strictHold(rule) {
                        HStack {
                            Label { BlockName(rule: rule) } icon: { Image(systemName: "lock") }
                            Spacer()
                            Text("Strict until \(model.holdText(rule, until))").foregroundStyle(Palette.brass)
                        }
                        .font(.p(14, .regular, .subheadline))
                        .foregroundStyle(Palette.ink)
                    }
                }
                if let s = model.activeSession, model.sessionHeld {
                    HStack {
                        Label("Block now", systemImage: "lock")
                        Spacer()
                        Text("Strict until \(Fmt.moment(s.endsAt, now: model.now))").foregroundStyle(Palette.brass)
                    }
                    .font(.p(14, .regular, .subheadline))
                    .foregroundStyle(Palette.ink)
                }
            }
            .padding(.vertical, 6)
            .cardRow()
        }
    }

    private var protectionSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                ToggleCard(title: "Deletion protection", subtitle: protectionNote,
                           isOn: Binding(get: { model.state.deletionProtection && model.state.deletionProtectionOffAt == nil },
                                         set: { on in
                                             switch model.setDeletionProtection(on) {
                                             case .refused(let why): model.problem = why
                                             case .scheduled(let at): model.toast = String(localized: "Deletion protection turns off at \(Fmt.moment(at, now: model.now)).")
                                             case .saved: break
                                             }
                                         }))
                if model.state.deletionProtection, let off = model.state.deletionProtectionOffAt {
                    HStack {
                        Text("Turns off at \(Fmt.moment(model.lockInActive ? max(off, model.state.lockInUntil ?? off) : off, now: model.now))")
                            .foregroundStyle(Palette.brass)
                        Spacer()
                        Button("Keep it on") { _ = model.setDeletionProtection(true) }
                            .buttonStyle(.borderless)
                            .foregroundStyle(Palette.brass)
                    }
                    .font(.p(14, .regular, .subheadline))
                }
            }
            .padding(.vertical, 6)
            .cardRow()
        }
    }

    private var protectionNote: String {
        if model.state.strictLock || !model.heldRules.isEmpty || model.sessionHeld {
            return Device.isPad ? String(localized: "No app can be deleted from this iPad, Arc Lock included. Turning it off waits until your strict blocks running or counting now reset or end.")
                                : String(localized: "No app can be deleted from this iPhone, Arc Lock included. Turning it off waits until your strict blocks running or counting now reset or end.")
        }
        return Device.isPad ? String(localized: "No app can be deleted from this iPad, Arc Lock included.")
                            : String(localized: "No app can be deleted from this iPhone, Arc Lock included.")
    }

    private var headsUpSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                ToggleCard(title: "Heads-up notifications",
                           subtitle: String(localized: "Before a block starts, a daily limit runs out, or a time-out's break begins."),
                           isOn: Binding(get: { model.state.headsUp }, set: { on in
                               model.setHeadsUp(on)
                               if on { Task { await model.headsUpOn(); await readNotifications() } }
                           }))
                if model.state.headsUp && notificationsOff {
                    Text("Notifications are off for Arc Lock, so heads-ups can't arrive. You can turn them on in Settings › Notifications › Arc Lock.")
                        .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.rose)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Palette.brass)
                }
            }
            .padding(.vertical, 6)
            .cardRow()
        }
    }

    // MARK: block the workarounds

    private var gapsSection: some View {
        Section {
            NavigationLink(value: GuideRoute.gaps) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Block the workarounds").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                    Text("Step-by-step guides that help a block cover more: YouTube in the Google app, Brave, links in other apps and more.")
                        .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
                }
                .padding(.vertical, 4)
            }
            .cardRow()
        }
    }

    // MARK: appearance

    private var appearanceSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("Theme").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                HStack(spacing: 2) {
                    ForEach(ArcTheme.allCases) { t in
                        let on = t == (ArcTheme(rawValue: themeRaw) ?? .standard)      // a removed theme (Forest, Plum) shows as Sky
                        Button { themeRaw = t.rawValue } label: {
                            VStack(spacing: 7) {
                                ThemeSwatch(theme: t, selected: on)
                                Text(t.name).font(.p(11, on ? .semibold : .regular, .caption))
                                    .foregroundStyle(on ? Palette.ink : Palette.muted)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text(t.name))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .padding(.vertical, 8)
            .cardRow()
            VStack(alignment: .leading, spacing: 10) {
                Text("App icon").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                HStack(spacing: 2) {
                    ForEach(ArcTheme.iconThemes) { t in
                        let on = t == icon
                        Button { setIcon(t) } label: {
                            Image("IconPreview-\(t.rawValue)")
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
                                .padding(3)
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(on ? Palette.brass : .clear, lineWidth: 2))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("\(t.name) icon"))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                Text("iOS shows a short message when the icon changes.").font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
            }
            .padding(.vertical, 8)
            .cardRow()
        } header: {
            Text("Appearance").sectionHeader()
        }
    }

    private static var currentIcon: ArcTheme {
        let name = UIApplication.shared.alternateIconName
        return ArcTheme.iconThemes.first { $0.iconName == name } ?? .navy
    }

    private func setIcon(_ t: ArcTheme) {
        guard t != icon, UIApplication.shared.supportsAlternateIcons else { return }
        UIApplication.shared.setAlternateIconName(t.iconName) { error in
            Task { @MainActor in
                if let error { model.problem = error.localizedDescription } else { icon = t }
            }
        }
    }

    // MARK: about

    /// About Arc Lock, folded away until it's wanted (a tap opens it in place).
    private var aboutSection: some View {
        Section {
            DisclosureGroup(isExpanded: $aboutOpen) {
                VStack(spacing: 0) {
                    link("How Arc Lock works", "https://github.com/WeldingArc/arc-lock#how-it-works")
                    link("Source code (MIT)", "https://github.com/WeldingArc/arc-lock")
                    link("Privacy: Arc Lock collects nothing", "https://github.com/WeldingArc/arc-lock/blob/main/PRIVACY.md")
                    link("Report a problem", "https://github.com/WeldingArc/arc-lock/issues")
                    Button { showGuide = true } label: {
                        HStack {
                            Text("Extra protection with a friend").foregroundStyle(Palette.ink)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.faint)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .font(.p(15, .regular, .subheadline))
            } label: {
                Text("About").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
            }
            .padding(.vertical, 4)
            .cardRow()
        } footer: {
            Text("Arc Lock \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · Open source, no account, no ads.")
                .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
        }
    }

    private func link(_ title: LocalizedStringKey, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack {
                Text(title).foregroundStyle(Palette.ink)
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.faint)
            }
            .frame(minHeight: 44)
        }
    }
}

/// Lock in, step 1 (1.3): how many days on a 14-day ring (typed, stepped or a chip), what that means, and LOCK typed;
/// step 2 (LockInConfirm) says what it does and asks for "I am sure" held for 3 seconds.
struct LockInSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var days = 7
    @State private var typed = ""
    @State private var typingDays = false
    @State private var confirming = false
    /// The end shown when Lock in was tapped: the warning page and the lock-in keep it, even past midnight.
    @State private var shownEnd: Date?
    @State private var refusal: String?
    @State private var askDiscard = false
    @FocusState private var wordFocused: Bool
    /// Days typed but not Set yet: Lock in applies them first.
    @StateObject private var pending = PendingEntry()
    private let choices = [1, 3, 7, 14]
    private var end: Date { model.lockInEnd(days: days) }
    private var word: String { String(localized: "LOCK") }
    private var wordTyped: Bool { typed.trimmingCharacters(in: .whitespaces).uppercased() == word.uppercased() }
    private var changed: Bool { days != 7 || !typed.isEmpty || typingDays }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    DaysDial(days: $days) {
                        Button { typingDays.toggle() } label: {
                            NumberUnit(number: "\(days)", unit: days == 1 ? String(localized: "day") : String(localized: "days"))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(typingDays ? Palette.brass : .clear, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Number of days"))
                        .accessibilityValue(Text("\(days) days"))
                        .accessibilityHint(Text("Tap to type a value."))
                    }
                    .padding(.top, 8)
                    if typingDays {
                        NumberEntry(caption: "Type a number of days, 1 to 14.", unit: "days", range: Limits.lockInDays, initial: days,
                                    outside: String(localized: "Choose from 1 to 14 days."), pending: pending,
                                    set: { days = $0; typingDays = false }, cancel: { typingDays = false })
                    } else {
                        Text("Drag the ring, or tap the number to type.").hint()
                        FlowLayout(spacing: 6, lineSpacing: 6, centered: true) {
                            ForEach(choices, id: \.self) { d in
                                ChipButton(title: d == 1 ? String(localized: "1 day") : String(localized: "\(d) days"), on: days == d) { days = d }
                            }
                        }
                    }
                    Text("Through \(Fmt.lastDay(endingAt: end)). Rules can only get stricter: nothing can be loosened or deleted, and no app can be deleted. There is no early exit.")
                        .font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if !model.state.strictLock {
                        Text("Lock-in needs Strict lock. Turn it on in Settings first.")
                            .font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.rose).multilineTextAlignment(.center)
                    }
                    TextField(text: $typed, prompt: Text("Type \(word)").foregroundStyle(Palette.faint)) { Text("Type \(word) to confirm") }
                        .font(.p(18, .regular, .body))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($wordFocused)
                        .submitLabel(.done)
                        .onSubmit { wordFocused = false }
                        .onChange(of: typed) { _, t in
                            // typed: the keyboard closes, so the button under it shows (on an iPhone the keyboard covered
                            // it, and Return didn't close it; found on Josh's phone)
                            if t.trimmingCharacters(in: .whitespaces).uppercased() == word.uppercased() { wordFocused = false }
                        }
                        .fieldBox(focused: wordFocused)
                    Button("Lock in through \(Fmt.lastDay(endingAt: end))") {
                        // days typed but not Set count (or say why not); the warning and the hold come next; say now if it
                        // can't start at all
                        guard pending.commit() else { return }
                        if let why = model.lockInRefusal(days: days) { refusal = why } else { shownEnd = end; confirming = true }
                    }
                    .buttonStyle(BrassButton())
                    .disabled(!wordTyped)
                    .opacity(wordTyped ? 1 : 0.5)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: days) { _, _ in typingDays = false }       // the ring: the typed days are stale
            .screenBackground()
            .navigationTitle("Lock in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if changed { askDiscard = true } else { dismiss() } }
                }
            }
            .discardQuestion($askDiscard) { dismiss() }
            .navigationDestination(isPresented: $confirming) {
                LockInConfirm(days: days, end: shownEnd ?? end, done: { dismiss() }).environmentObject(model)
            }
            .problemAlert($refusal)
            #if DEBUG
            .onAppear { if Demo.shot == "lockin-confirm" { typed = word; confirming = true } }
            #endif
        }
        .interactiveDismissDisabled(changed)
        .sheetBackground()
    }
}

/// Optional: lock iOS's Screen Time settings with a passcode a friend keeps.
struct HarderGuide: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Extra protection").font(.p(30, .extraLight, .largeTitle)).foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.top, 8)
                        Text("Put iOS's own Screen Time settings behind a passcode that only a friend knows.")
                            .font(.p(15, .regular)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
                        step(1, "Ask a friend to hold a passcode", "Pick someone you trust. They'll type a 4-digit code you don't see.")
                        step(2, "Open Settings › Screen Time", Device.isPad ? "Tap “Lock Screen Time Settings” (or “Use Screen Time Passcode”) and hand your friend the iPad."
                                                                              : "Tap “Lock Screen Time Settings” (or “Use Screen Time Passcode”) and hand your friend the phone.")
                        step(3, "Recovery goes to your friend", Device.isPad ? "When iPadOS asks for an Apple Account to recover the passcode, your friend enters their own. Don't skip this: a passcode nobody can recover can mean erasing the iPad."
                                                                              : "When iOS asks for an Apple Account to recover the passcode, your friend enters their own. Don't skip this: a passcode nobody can recover can mean erasing the iPhone.")
                        Text("In a real emergency your friend can always give you the code. That's the point: a pause long enough for the urge to pass.")
                            .font(.p(14, .regular)).foregroundStyle(Palette.faint)
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 32)
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .sheetBackground()
    }

    private func step(_ n: Int, _ title: LocalizedStringKey, _ body: LocalizedStringKey) -> some View {
        Card {
            HStack(alignment: .top, spacing: 14) {
                Text("\(n)").font(.p(22, .extraLight)).foregroundStyle(Palette.brass).frame(width: 22)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.p(17, .regular)).foregroundStyle(Palette.ink)
                    Text(body).font(.p(14, .regular)).foregroundStyle(Palette.muted)
                }
            }
        }
    }
}
