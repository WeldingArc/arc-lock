// Arc Lock QA in the iOS Simulator: iOS's app picker can't list apps there, so this stands in for it (same modifier
// name and arguments, declared in the app module, so the editor and Block now use it unchanged). Never in an App Store
// build.
#if FAKE_SCREEN_TIME
import FamilyControls
import SwiftUI

extension View {
    func familyActivityPicker(headerText: String, isPresented: Binding<Bool>,
                              selection: Binding<FamilyActivitySelection>) -> some View {
        sheet(isPresented: isPresented) { FakeAppPicker(header: headerText, selection: selection) }
    }
}

struct FakeAppPicker: View {
    let header: String
    @Binding var selection: FamilyActivitySelection
    @Environment(\.dismiss) private var dismiss
    @State private var apps: Set<Int> = []
    @State private var webs: Set<Int> = []

    var body: some View {
        NavigationStack {
            List {
                Section(header) {
                    ForEach(1...6, id: \.self) { n in row("App \(n)", on: apps.contains(n)) { flip(&apps, n) } }
                    ForEach(1...2, id: \.self) { n in row("Website \(n)", on: webs.contains(n)) { flip(&webs, n) } }
                }
            }
            .navigationTitle("Choose (QA)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        selection = FakeApps.selection(apps: apps.sorted(), webs: webs.sorted())
                        dismiss()
                    }
                }
            }
            .onAppear {
                apps = Set((1...6).filter { selection.applicationTokens.contains(FakeApps.app($0)) })
                webs = Set((1...2).filter { selection.webDomainTokens.contains(FakeApps.web($0)) })
            }
        }
    }

    private func row(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if on { Image(systemName: "checkmark") }
            }
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func flip(_ set: inout Set<Int>, _ n: Int) {
        if set.contains(n) { set.remove(n) } else { set.insert(n) }
    }
}
#endif
