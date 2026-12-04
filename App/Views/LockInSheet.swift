import SwiftUI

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
