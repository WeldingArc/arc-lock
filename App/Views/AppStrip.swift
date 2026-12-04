import FamilyControls
import ManagedSettings
import SwiftUI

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
