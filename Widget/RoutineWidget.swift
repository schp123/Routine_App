import SwiftUI
import WidgetKit

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> RoutineEntry {
        RoutineEntry(date: .now, items: [.init(itemID: "1", slot: .morning, name: "Vitamin D3", detail: "1 Kapsel", symbol: SymbolSpec(mark: "D3"), done: false),
                                         .init(itemID: "2", slot: .evening, name: "Magnesium", detail: "1 Beutel", symbol: SymbolSpec(shape: .sachet, mark: "Mg"), done: false)])
    }
    func getSnapshot(in context: Context, completion: @escaping (RoutineEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : RoutineEntry(date: .now, items: WidgetStore.days[Date().dayKey] ?? []))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<RoutineEntry>) -> Void) {
        let all = WidgetStore.days
        // Wechselt von selbst mit der Tageszeit und um Mitternacht.
        var dates = [Date()]
        for d in 0..<3 { for h in [0, 11, 17] { if let t = Calendar.app.date(bySettingHour: h, minute: 0, second: 0, of: Date().adding(days: d)), t > .now { dates.append(t) } } }
        completion(Timeline(entries: dates.map { RoutineEntry(date: $0, items: all[$0.dayKey] ?? []) }, policy: .atEnd))
    }
}

private struct Root: View {
    let entry: RoutineEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        RoutineWidgetView(entry: entry, family: family)
            .containerBackground(for: .widget) { RoutineWidgetView.ground }
            .environment(\.colorScheme, .light)
    }
}

@main
struct RoutineWidgets: WidgetBundle {
    var body: some Widget { RoutineWidget(); RestLive() }
}

struct RoutineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "routine", provider: Provider()) { Root(entry: $0) }
            .configurationDisplayName("Abhaken")
            .description("NEMs und Pflege abhaken, ohne die App zu öffnen.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}
