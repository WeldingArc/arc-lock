import SwiftUI

/// Block the workarounds: step-by-step guides for the usual ways around a block that iOS leaves open, each covered with
/// Arc Lock's own settings (an address or an app added to a block) or a switch in iOS or a browser. Instructions only:
/// nothing here changes a block by itself. Gaps come from Reddit and web research (2026-11-25); where a fix isn't proven
/// for every app, the guide has the reader check it and says what to add if it still gets through. Turning off Arc
/// Lock's Screen Time access is left out on purpose: its fix (the friend passcode) stays in About, Josh's choice.
enum Gap: String, CaseIterable, Identifiable, Hashable {
    case googleApp, browsers, websites, inApps, pip
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .googleApp: "magnifyingglass"
        case .browsers: "safari"
        case .websites: "globe"
        case .inApps: "link"
        case .pip: "pip"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .googleApp: "YouTube in the Google app"
        case .browsers: "Brave and other browsers"
        case .websites: "The app's website"
        case .inApps: "Links inside other apps"
        case .pip: "Picture in Picture"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .googleApp: "It can play YouTube videos itself"
        case .browsers: "Picked sites are blocked in Safari only"
        case .websites: "Instagram, TikTok and YouTube work in a browser"
        case .inApps: "Messages, Instagram, Discord, KakaoTalk…"
        case .pip: "A small video window can keep playing"
        }
    }
}

/// A screen the guide opens inside a navigation stack (Settings, or the guide's own sheet from a block's editor).
enum GuideRoute: Hashable {
    case gaps
    case gap(Gap)
}

private struct GuideCloseKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }

extension EnvironmentValues {
    /// Set when the guide is open in its own sheet (from a block's editor): closes the whole sheet from any page.
    /// Its pages then show Done instead of offering to switch tabs.
    var guideClose: (() -> Void)? {
        get { self[GuideCloseKey.self] }
        set { self[GuideCloseKey.self] = newValue }
    }
}

extension View {
    /// Registers the guide's pages on the navigation stack this view sits at the root of.
    func guideDestinations() -> some View {
        navigationDestination(for: GuideRoute.self) { route in
            switch route {
            case .gaps: GapsList()
            case .gap(let gap): GapPage(gap: gap)
            }
        }
    }
}

/// Whether a title fits on one line as a large title (MainTabView styles them: system 34 pt light, scaled with the text
/// size) in this window, inside the navigation bar's margins.
enum LargeTitle {
    @MainActor static func fits(_ title: String, _ typeSize: DynamicTypeSize) -> Bool {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let width = window?.bounds.width, width > 0 else { return true }
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        let font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 34, weight: .light),
                                                                        compatibleWith: traits)
        return (title as NSString).size(withAttributes: [.font: font]).width <= width - 40
    }
}

/// The list of gaps: what to cover with Arc Lock's settings, what to switch in iOS, and what Arc Lock already covers.
struct GapsList: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        Form {
            Section {
                Text("A block covers exactly the apps and websites in it. These are the usual ways around one, and how to cover each with Arc Lock's own settings.")
                    .font(.p(15, .regular, .subheadline)).foregroundStyle(Palette.muted)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
            }
            Section {
                ForEach([Gap.googleApp, .browsers, .websites, .inApps]) { gap in row(gap) }
            } header: {
                Text("Websites and apps")
            }
            .groupedCardRow()
            Section {
                row(.pip)
            } header: {
                Text(Device.isPad ? "On this iPad" : "On this iPhone")
            }
            .groupedCardRow()
            Section {
                covered("Deleting apps", "With Deletion protection on, no app can be deleted, Arc Lock included.")
                covered("Changing the date or time", "While a strict block is on, the clock stays automatic.")
                covered("“One more minute”", "The block screen has one button: Close.")
            } header: {
                Text("Already covered")
            } footer: {
                Text(Device.isPad ? "Arc Lock blocks only the device it's on. On an iPhone, install it there too."
                                  : "Arc Lock blocks only the device it's on. On an iPad, install it there too.")
            }
            .groupedCardRow()
        }
        .listRowSpacing(Palette.isSky ? 6 : nil)      // Sky: each row is a glass card of its own
        .themedList()
        .navigationTitle("Block the workarounds")
        // a large title too wide for the screen (bigger text on a narrow iPhone) would be cut off: inline instead
        .navigationBarTitleDisplayMode(LargeTitle.fits(String(localized: "Block the workarounds"), typeSize)
                                       ? .automatic : .inline)
    }

    private func row(_ gap: Gap) -> some View {
        NavigationLink(value: GuideRoute.gap(gap)) {
            HStack(spacing: 14) {
                Image(systemName: gap.icon)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Palette.brass)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Palette.brassSoft))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(gap.title).foregroundStyle(Palette.ink)
                    Text(gap.summary).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
    }

    private func covered(_ title: LocalizedStringKey, _ body: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "checkmark")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.sage)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Palette.sage.opacity(0.14)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Palette.ink)
                Text(body).font(.p(13, .regular, .footnote)).foregroundStyle(Palette.muted)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

/// One gap, step by step: what happens, the steps, a way to check, and what to add if it still gets through.
struct GapPage: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.guideClose) private var close
    let gap: Gap

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 14) {
                        Image(systemName: gap.icon)
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(Palette.brass)
                            .frame(width: 64, height: 64)
                            .background(Circle().fill(Palette.brassSoft))
                            .accessibilityHidden(true)
                        Text(gap.title).font(.p(28, .extraLight, .largeTitle)).foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                    content
                    if gap != .pip && close == nil {
                        Button { model.tab = .blocks } label: { Label("Open Blocks", systemImage: "square.stack") }
                            .buttonStyle(GhostButton())
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 22)
                .padding(.bottom, 32)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let close {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch gap {
        case .googleApp:
            lead("The Google app plays YouTube videos inside its own results and Videos tab, even while the YouTube app is blocked.")
            step(1, "Add youtube.com by address", "Blocks › the block with YouTube › Websites by address: type youtube.com, then Add.")
            check("Search for a video in the Google app and tap it.")
            step(2, "Still plays? Add the Google app", "Add the Google app to the same block (Change, or Add apps & websites while it's locked).")
            note("Videos embedded in other pages, like Google's search results in a browser, can still play because they belong to that page. If that matters, add google.com to the block too.")
        case .browsers:
            lead("Websites picked from Apple's list are blocked in Safari, and their time counts only in browsers that share it with Screen Time.")
            step(1, "Type sites by address", "In the block, add the site under Websites by address. A site added by address is blocked in every browser.")
            step(2, "Brave: share sites with Screen Time", "In Brave, open Settings › Shields & Privacy and turn on Enable Screen Time. Time on sites you picked from Apple's list then counts in Brave too.")
            step(3, "Other browsers: add the app", "Other browsers may not share their sites with Screen Time. For a daily limit or time-out, add the browser app itself.")
            note("Brave reports time in batches, so a limit or a break can start a few minutes late there.")
        case .websites:
            lead("Blocking an app doesn't block its website, and most apps people block also work in Safari.")
            step(1, "Open the block", "Blocks › the block with the app.")
            step(2, "Add the app's address", "Under Websites by address, type the address and tap Add. Common ones:")
            addresses(["youtube.com", "instagram.com", "tiktok.com", "x.com", "reddit.com", "facebook.com", "threads.com", "twitch.tv"])
            note("A daily limit blocks these addresses once its time is used up, and a time-out during each break. To count time on a site, also pick it from Apple's list.")
        case .inApps:
            lead("Many apps open links in their own built-in browser, and Messages can play a YouTube link right in the chat. Blocking an app doesn't block links to it.")
            step(1, "Add the site by address", "In the block, add the site under Websites by address (youtube.com, for example).")
            check("Open a link to that site from inside the other app.")
            step(2, "Still opens? Add that app", "If the page still loads there, add that app to the block too. Messages is the exception: no app can block it, so the address is the only step there.")
        case .pip:
            lead("A video playing in a small window when a block starts can keep playing over other apps.")
            step(1, "Turn off automatic Picture in Picture", Device.isPad ? "Settings › Multitasking & Gestures: turn off Start PiP Automatically."
                                                                          : "Settings › General › Picture in Picture: turn off Start PiP Automatically.")
            note("With it off, a video goes into a small window only when you tap its button, and a window that's already open keeps playing until you close it.")
        }
    }

    private func lead(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.p(15, .regular)).foregroundStyle(Palette.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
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
        .accessibilityElement(children: .combine)
    }

    private func check(_ body: LocalizedStringKey) -> some View {
        Card {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "checkmark.circle").font(.system(size: 19, weight: .light)).foregroundStyle(Palette.sage)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Check it").font(.p(17, .regular)).foregroundStyle(Palette.ink)
                    Text(body).font(.p(14, .regular)).foregroundStyle(Palette.muted)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.p(14, .regular)).foregroundStyle(Palette.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    /// Addresses as pills, selectable so one can be copied.
    private func addresses(_ list: [String]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(list, id: \.self) { a in
                Text(verbatim: a)
                    .font(.system(size: 14, weight: .regular, design: .monospaced))
                    .foregroundStyle(Palette.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(Capsule().fill(Palette.wash(0.05)))
                    .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
            }
        }
        .padding(.horizontal, 4)
    }
}

/// The guide on its own (from a block's editor): the list and its pages in a sheet, with Done on every page.
struct GapsGuideSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var path: [GuideRoute] = []
    var body: some View {
        NavigationStack(path: $path) {
            GapsList()
                .guideDestinations()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .environment(\.guideClose, { dismiss() })
        .sheetBackground()
        #if DEBUG
        .onAppear { if Demo.shot == "editor-gap" { path = [.gap(.googleApp)] } }
        #endif
    }
}
