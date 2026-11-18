import SwiftUI
import WidgetKit

struct RemoteWidgetEntry: TimelineEntry {
    let date: Date
    var name: String?
    var revision: UUID?
    var feedback: WidgetFeedback?

    static var sample: Self { Self(date: .now, name: "Living Room") }
}

struct RemoteWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> RemoteWidgetEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (RemoteWidgetEntry) -> Void) {
        completion(context.isPreview ? .sample : entries()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RemoteWidgetEntry>) -> Void) {
        completion(Timeline(entries: entries(), policy: .never))
    }

    private func entries() -> [RemoteWidgetEntry] {
        let now = Date()
        guard let store = WidgetRemoteStore.live(), let selection = store.selection() else {
            return [RemoteWidgetEntry(date: now)]
        }
        let target = selection.target
        var entry = RemoteWidgetEntry(date: now, name: target.name, revision: selection.revision)
        if let notice = store.state(for: selection).notice, notice.expires > now {
            entry.feedback = notice.feedback
            let normal = RemoteWidgetEntry(date: notice.expires, name: target.name, revision: selection.revision)
            return [entry, normal]
        }
        return [entry]
    }
}

@main
struct HomeScreenRemote: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: RemoteWidget.kind, provider: RemoteWidgetProvider()) { entry in
            RemoteWidgetView(entry: entry)
        }
        .configurationDisplayName("TV Remote")
        .description("Control your last-used LG TV from the Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

#Preview("Small", as: .systemSmall) {
    HomeScreenRemote()
} timeline: {
    RemoteWidgetEntry.sample
    RemoteWidgetEntry(date: .now, name: "Living Room", feedback: .confirmOff)
    RemoteWidgetEntry(date: .now)
}

#Preview("Medium", as: .systemMedium) {
    HomeScreenRemote()
} timeline: {
    RemoteWidgetEntry.sample
    RemoteWidgetEntry(date: .now, name: "Living Room", feedback: .confirmOff)
    RemoteWidgetEntry(date: .now)
}
