import FamilyControls
import SwiftUI

enum AppTab: Hashable { case home, blocks, settings }

/// The app once it's set up: Home, Blocks and Settings in the standard bottom tab bar (compact Liquid Glass on iOS 26
/// and later), with a small glass Block now button floating above it on Home and Blocks. On an iPad the tabs sit at the
/// top, and can become a sidebar (Apple's iPad tab bar).
struct MainTabView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showBlockNow = false
    @State private var showSession = false

    init() { Self.styleTitles() }

    /// The theme and text size the large titles were last styled for (styling them again on every redraw is wasted
    /// work).
    @MainActor private static var styledFor: String?

    /// 1.3: thin large titles ("Blocks", "Settings") in the theme's ink, like the dials' numbers.
    @MainActor private static func styleTitles() {
        let key = "\(ArcTheme.current.rawValue)|\(UIApplication.shared.preferredContentSizeCategory.rawValue)"
        guard styledFor != key else { return }
        styledFor = key
        let large = UIFont.systemFont(ofSize: 34, weight: .light)
        UINavigationBar.appearance().largeTitleTextAttributes = [
            .font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large),
            .foregroundColor: UIColor(Palette.ink),
        ]
    }

    var body: some View {
        TabView(selection: $model.tab) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
                HomeTab(openBlockNow: openBlockNow)
            }
            Tab("Blocks", systemImage: "square.stack", value: AppTab.blocks) {
                BlocksTab(openBlockNow: openBlockNow)
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsTab()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .sheet(isPresented: $showBlockNow) { BlockNowSheet().environmentObject(model) }
        .sheet(isPresented: $showSession) { SessionSheet().environmentObject(model) }
        #if DEBUG
        .onAppear {
            switch Demo.shot {
            case "blocknow": showBlockNow = true
            case "session-sheet": showSession = true
            case "toast": model.toast = String(localized: "Strict lock is off. Blocks running now stay strict until they reset or end.")
            default: break
            }
        }
        #endif
    }

    private func openBlockNow() {
        if model.activeSession != nil { showSession = true } else { showBlockNow = true }
    }
}

/// Block now, one tap away: a small Liquid Glass button floating above the tab bar's trailing end (a frosted
/// capsule before iOS 26). While a Block now runs it shows the time left.
struct BlockNowButton: View {
    @EnvironmentObject private var model: AppModel
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: model.activeSession == nil ? "lock" : "lock.fill")
                    .font(.system(size: 15, weight: .semibold))
                if let s = model.activeSession {
                    Text("Block now · until \(Fmt.moment(s.endsAt, now: model.now))").monospacedDigit()
                } else {
                    Text("Block now")
                }
            }
            .font(.p(16, .semibold, .headline))
            .foregroundStyle(Palette.isGlass ? Palette.night : Palette.brass)      // Sky: dark words on warm light
            .padding(.horizontal, 18)
            .frame(height: 48)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(GlassCapsule())
        .accessibilityLabel(Text(model.activeSession == nil ? "Block now" : "Block now is running"))
    }
}

private struct GlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if Palette.isGlass {
            // Sky: the main action is warm light (gold-tinted glass), like Start and Continue
            content.glassSurface(Capsule(), interactive: true, tint: Palette.brass.opacity(0.9))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content.background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
        }
    }
}

extension View {
    /// Block now floating above the tab bar at the trailing edge, with room under the list so it never hides a row.
    func blockNowButton(_ open: @escaping () -> Void) -> some View {
        overlay(alignment: .bottomTrailing) {
            BlockNowButton(open: open).padding(.trailing, 20).padding(.bottom, 14)
        }
        .contentMargins(.bottom, 72, for: .scrollContent)
    }
}

/// A running Block now (1.3): a ring of the time left, what it blocks (more can be added, nothing taken out), and Stop
/// when it isn't strict.
struct SessionSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmStop = false
    /// Why Stop was refused, shown by this sheet itself (see problemAlert).
    @State private var refusal: String?
    /// The picker's choice when adding to the running Block now (it starts from what's blocked; nothing is taken out).
    @State private var adding = FamilyActivitySelection()
    @State private var showPicker = false
    /// Stopped: the sheet is closing, and its buttons do nothing more.
    @State private var stopped = false
    /// Opens at full height, so Stop (or why it can't be stopped) is in view; it can still be dragged down to half. At
    /// half height the Sky look's taller cards left Stop below the screen's edge (release check, 2026-12-05).
    @State private var detent: PresentationDetent = .large

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let s = model.activeSession {
                        let total = max(s.endsAt.timeIntervalSince(s.startedAt), 60)
                        let left = max(s.endsAt.timeIntervalSince(model.now), 0)
                        ZStack {
                            Canvas { ctx, size in
                                let c = CGPoint(x: size.width / 2, y: size.height / 2), k = size.width / 240, r = 88 * k
                                DialInk.track(&ctx, center: c, radius: r, width: 16 * k)
                                DialInk.arc(&ctx, center: c, radius: r, from: 0, sweep: left / total * 360, color: Palette.brass, width: 16 * k)
                            }
                            VStack(spacing: 2) {
                                DurationNumber(minutes: Int((left / 60).rounded(.up)))
                                Text("left, ends \(Fmt.moment(s.endsAt, now: model.now))").font(.p(13, .regular, .footnote))
                                    .foregroundStyle(Palette.skyMuted).onSky(strong: true)
                            }
                        }
                        .frame(width: 230, height: 230)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("Time left"))
                        .accessibilityValue(Text("\(durationText(left)), ends \(Fmt.moment(s.endsAt, now: model.now))"))

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Blocking").font(.p(16, .medium, .body)).foregroundStyle(Palette.ink)
                            if !s.selection.isEmpty { TokenIcons(selection: s.selection, max: 8) }
                            if !s.domains.isEmpty {
                                FlowLayout(spacing: 6, lineSpacing: 6) {
                                    ForEach(s.domains, id: \.self) { d in
                                        Text(verbatim: d).font(.p(14, .regular, .subheadline)).foregroundStyle(Palette.ink)
                                            .padding(.horizontal, 10).frame(minHeight: 32)
                                            .background(Capsule().fill(Palette.cardHi))
                                    }
                                }
                            }
                            Button { adding = s.selection; showPicker = true } label: {
                                Label("Add apps & websites", systemImage: "plus").font(.p(15, .regular, .subheadline))
                                    .foregroundStyle(Palette.brass).frame(minHeight: 36)
                            }
                            .buttonStyle(.plain)
                            Text("You can add apps and websites while it runs, but not take any out.")
                                .font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
                        }
                        .card()

                        if model.canStopSession {
                            Button("Stop Block now") { confirmStop = true }
                                .buttonStyle(DangerButtonStyle())
                            Text("Strict lock is off for this Block now, so it can be stopped.").hint()
                        } else {
                            Text(model.lockInActive ? "You're locked in, so it can't be stopped."
                                 : "This Block now has Strict lock, so it can't be stopped. It ends on its own.").hint()
                        }
                    } else {
                        Text("Block now isn't running.").font(.p(15, .regular, .subheadline)).foregroundStyle(Palette.skyMuted).onSky(strong: true)
                            .padding(.top, 40)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            // a tap while it closes could open the app picker and leave this sheet stuck on screen
            .allowsHitTesting(!stopped)
            .screenBackground()
            .navigationTitle("Block now")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .familyActivityPicker(headerText: String(localized: "Choose apps, categories and websites to add."),
                                  isPresented: $showPicker, selection: $adding)
            .onChange(of: adding) { _, picked in
                if case .refused(let why) = model.addToSession(picked) { refusal = why }
            }
            .confirmationDialog(Text("Stop Block now?"), isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Stop Block now", role: .destructive) {
                    guard !stopped else { return }
                    switch model.stopSession() {
                    case .refused(let why): refusal = why
                    default:
                        stopped = true
                        model.toast = String(localized: "Block now is stopped.")
                        dismiss()
                    }
                }
            } message: {
                Text("The apps open now.")
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .sheetBackground()
        .problemAlert($refusal)
    }
}
