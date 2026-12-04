import FamilyControls
import SwiftUI

/// Block now (1.3): what to block, websites by address, how long on an hours ring (typed or stepped too), and Start.
/// With Strict lock (the default) it can't be stopped once started.
struct BlockNowSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selection = FamilyActivitySelection()
    @State private var loaded = false
    /// Why Start was refused, shown by this sheet itself (see problemAlert).
    @State private var refusal: String?
    /// Started: the sheet is closing, and another tap must not start it again.
    @State private var started = false
    @State private var minutes = Self.startMinutes
    /// 1 hour; DEBUG `-blockNowMinutes 120` opens at another length (screenshots of the dial).
    private static var startMinutes: Int {
        #if DEBUG
        let m = UserDefaults.standard.integer(forKey: "blockNowMinutes")
        if Limits.sessionMinutes.contains(m) { return m }
        #endif
        return 60
    }
    @State private var showPicker = false
    @State private var confirm = false
    @State private var strict = true
    @State private var domains: [String] = []
    @State private var newDomain = ""
    @State private var domainError: String?
    @State private var typing = false
    @State private var askDiscard = false
    @State private var nothingError = false
    /// What it opened with (Cancel asks before throwing changes away).
    @State private var opened: (FamilyActivitySelection, Int)?
    /// A length typed but not Set yet: Start applies it first.
    @StateObject private var pending = PendingEntry()

    private var nothingChosen: Bool { selection.isEmpty && domains.isEmpty && newDomain.trimmingCharacters(in: .whitespaces).isEmpty }
    /// During a lock-in nothing can be stopped, Block now included.
    private var stoppable: Bool { !model.lockInActive && (!strict || !model.strictLockActive) }
    private let presets = [15, 30, 60, 120, 240]
    private var overCap: Bool {
        selection.applicationTokens.count > Limits.maxApps || selection.webDomainTokens.count > Limits.maxDomains
    }
    private var endsAt: Date { model.now.addingTimeInterval(TimeInterval(minutes * 60)) }
    private var changed: Bool {
        guard let o = opened else { return false }
        return selection != o.0 || minutes != o.1 || !domains.isEmpty || !newDomain.isEmpty || !strict || typing
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 14) {
                        AppsCard(title: "Block", selection: selection) { showPicker = true }
                        if overCap {
                            Text("Choose at most \(Limits.maxApps) apps and \(Limits.maxDomains) websites, or pick whole categories instead.")
                                .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.rose)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        WebsitesCard(domains: $domains, newDomain: $newDomain, error: $domainError,
                                     note: String(localized: "Blocked in Safari and every other browser while Block now runs."))
                        TimerDial(value: $minutes, range: Limits.sessionMinutes, step: 15, color: Palette.brass, face: .stopwatch, label: "Block now length") {
                            DialNumberButton(minutes: minutes, sub: "from now", typing: typing, label: "Block now length") { typing.toggle() }
                        }
                        .padding(.top, 4)
                        Text("Until \(Fmt.moment(endsAt, now: model.now))").hint()
                        if typing {
                            LengthEntry(range: Limits.sessionMinutes, initial: minutes, pending: pending,
                                        set: { minutes = $0; typing = false }, cancel: { typing = false })
                                .id("typing")
                        } else {
                            StepRow(lessLabel: "15 minutes less", moreLabel: "15 minutes more",
                                    middle: String(localized: "\(minutesText(Limits.sessionMinutes.lowerBound)) to \(minutesText(Limits.sessionMinutes.upperBound))"),
                                    less: { minutes = max(Limits.sessionMinutes.lowerBound, minutes - 15) },
                                    more: { minutes = min(Limits.sessionMinutes.upperBound, minutes + 15) })
                            Text("Drag the ring, or tap the number to type.").hint()
                        }
                        ChipFlow(presets: presets, value: $minutes)
                        VStack(alignment: .leading, spacing: 6) {
                            ToggleCard(title: "Strict lock", subtitle: String(localized: "Can't be stopped early"), isOn: $strict)
                            Group {
                                if model.lockInActive {
                                    Text("You're locked in, so it can't be stopped.").foregroundStyle(Palette.muted)
                                } else if strict && !model.strictLockActive {
                                    Text("Strict lock is off in Settings, so for now it can be stopped.").foregroundStyle(Palette.rose)
                                }
                            }
                            .font(.p(13, .regular, .footnote))
                        }
                        .card()
                        if nothingError && nothingChosen {
                            Text("Choose an app or add a website first.").font(.p(13, .regular, .footnote)).foregroundStyle(Palette.rose)
                        }
                        Button("Start") { tryStart() }
                            .buttonStyle(BrassButton())
                            .disabled(overCap)
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: typing) { _, t in if t { withAnimation { proxy.scrollTo("typing", anchor: .center) } } }
                .onChange(of: minutes) { _, _ in typing = false }      // the ring or a preset: the typed text is stale
                // Start refused over a typed address: show why (the card sits above the ring)
                .onChange(of: domainError) { _, e in if e != nil { withAnimation { proxy.scrollTo("websites", anchor: .center) } } }
            }
            .screenBackground()
            // started: the sheet is closing; a tap now could open the app picker and leave this sheet stuck on screen
            .allowsHitTesting(!started)
            .navigationTitle(Text("Block now"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if changed && !started { askDiscard = true } else { dismiss() } }
                }
            }
            .familyActivityPicker(headerText: String(localized: "Choose what to block right now."), isPresented: $showPicker, selection: $selection)
            .discardQuestion($askDiscard) { dismiss() }
            .confirmationDialog(Text("Block for \(minutesText(minutes))?"), isPresented: $confirm, titleVisibility: .visible) {
                Button("Start") { start() }
            } message: {
                Text(stoppable ? "Locked until \(Fmt.moment(endsAt, now: model.now))."
                               : "Locked until \(Fmt.moment(endsAt, now: model.now)). It can't be stopped early.")
            }
        }
        .interactiveDismissDisabled(changed && !started)
        .sheetBackground()
        .problemAlert($refusal)
        .onAppear {
            // once: it can run again when iOS's app picker closes, and must not undo what was just picked
            guard !loaded else { return }
            loaded = true
            if let last = model.state.lastSessionSelection { selection = last }
            minutes = model.state.lastSessionMinutes
            opened = (selection, minutes)
        }
    }

    /// Start: an address typed but not added yet counts; then the confirmation.
    private func tryStart() {
        guard !started, pending.commit() else { return }
        guard WebsitesCard.commit(&newDomain, to: &domains, error: &domainError) else { return }
        typing = false
        guard !(selection.isEmpty && domains.isEmpty) else { nothingError = true; return }
        confirm = true
    }

    private func start() {
        guard !started else { return }
        switch model.startSession(selection: selection, domains: domains, minutes: minutes, strict: strict) {
        case .refused(let why): refusal = why
        default:
            started = true
            dismiss()
        }
    }
}

extension Int {
    func clamped(_ lo: Int, _ hi: Int) -> Int { Swift.min(Swift.max(self, lo), hi) }
}
