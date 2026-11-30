// Arc Lock's Home Screen widget, small and medium: what's blocked now and what's left. It reads the shared state
// through WidgetSummary and never calls Screen Time. Countdowns tick on their own; rings step every 5 minutes through
// the timeline; the app and the monitor ask for a redraw when blocks or use change. Views: BlocksViews.swift.
import SwiftUI
import WidgetKit

@main
struct ArcLockWidgets: WidgetBundle {
    var body: some Widget { BlocksWidget() }
}

struct BlocksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSummary.kind, provider: BlocksProvider()) { entry in
            BlocksWidgetView(entry: entry)
        }
        .configurationDisplayName(widgetText("Blocks"))
        .description(widgetText("What's blocked now and what's left."))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct BlocksProvider: TimelineProvider {
    func placeholder(in context: Context) -> BlocksEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (BlocksEntry) -> Void) {
        completion(context.isPreview ? .sample : BlocksEntry.at(Date(), state: StateStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BlocksEntry>) -> Void) {
        let now = Date()
        let state = StateStore.load()
        var dates = Set([now] + WidgetSummary.changes(state, after: now))
        // the rings step every 5 minutes for the next hour (WidgetKit wants entries at least that far apart)
        if BlocksEntry.at(now, state: state).rows.contains(where: { $0.since != nil }) {
            for step in 1...12 { dates.insert(now.addingTimeInterval(TimeInterval(step * 300))) }
        }
        let entries = dates.sorted().prefix(40).map { BlocksEntry.at($0, state: state) }
        // use only shows up when the monitor reports it (and asks for a redraw): look again within half an hour anyway
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}
