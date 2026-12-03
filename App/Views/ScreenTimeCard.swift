import FamilyControls
import SwiftUI

/// Settings › Screen time in widgets (UsageTracker). Turning it on opens Apple's picker for All Apps & Categories
/// (Arc Lock can't choose them itself), empty each time, so closing it with nothing chosen (Cancel included) leaves it
/// off; then it registers the tracker's monitor through ScreenTimeWork (an iOS call that can be slow; the switch waits,
/// the screen doesn't). Refused while the blocks use every monitor iOS allows. Off removes the monitor; the counts stay
/// for the comparisons. Strings: Widgets.xcstrings.
struct ScreenTimeCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var on = UsageTracker.isOn
    @State private var picking = false
    @State private var selection = FamilyActivitySelection()
    @State private var working = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ToggleCard(title: LocalizedStringKey(text("Screen time in widgets")),
                       subtitle: Device.isPad
                           ? text("Today's and this week's screen time on your Home Screen. Counted on this iPad only, in 5-minute steps. Up to \(Capacity.maxBlocks(tracker: true)) blocks while it's on.")
                           : text("Today's and this week's screen time on your Home Screen. Counted on this iPhone only, in 5-minute steps. Up to \(Capacity.maxBlocks(tracker: true)) blocks while it's on."),
                       isOn: Binding(get: { on || picking }, set: { want in want ? choose() : turnOff() }),
                       disabled: working)
            if let note {
                Text(note).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.rose)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6)
        .onAppear { if !working, !picking { on = UsageTracker.isOn } }      // it can turn off by itself (UsageTracker.register)
        .familyActivityPicker(headerText: text("Choose All Apps & Categories to count all your screen time."),
                              isPresented: $picking, selection: $selection)
        .onChange(of: picking) { _, open in if !open { turnOn() } }
    }

    private func choose() {
        note = nil
        guard UsageTracker.hasRoom(model.state) else { note = UsageTracker.Refusal.noRoom.errorDescription; return }
        // empty: Apple's picker leaves the selection as it was on Cancel, so one filled in beforehand would turn it on
        selection = FamilyActivitySelection()
        picking = true
    }

    private func turnOn() {
        guard !on else { return }
        guard !selection.categoryTokens.isEmpty || !selection.applicationTokens.isEmpty || !selection.webDomainTokens.isEmpty else {
            note = text("Nothing was chosen, so it stays off.")
            return
        }
        working = true
        let chosen = selection
        ScreenTimeWork.monitors({
            do { try UsageTracker.enable(selection: chosen) } catch { return [error] }
            return []
        }, done: { errors in
            working = false
            on = UsageTracker.isOn
            note = errors.first?.localizedDescription
        })
    }

    private func turnOff() {
        working = true
        note = nil
        ScreenTimeWork.monitors({ UsageTracker.disable(); return [] }, done: { _ in
            working = false
            on = UsageTracker.isOn
        })
    }

    private func text(_ key: String.LocalizationValue) -> String { String(localized: key, table: "Widgets") }
}
