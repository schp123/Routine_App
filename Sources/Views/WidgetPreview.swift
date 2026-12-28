import SwiftUI
import SwiftData
import WidgetKit

/// Nur für den Simulator-Test (-widget): zeigt die Widget-Ansichten und prüft das Abhaken.
struct WidgetPreview: View {
    @Environment(\.modelContext) private var ctx
    @State private var items: [WidgetEntryItem] = []
    var body: some View {
        let e = RoutineEntry(date: .now, items: items)
        VStack(spacing: 32) {
            RoutineWidgetView(entry: e, family: .systemSmall).padding(16).frame(width: 158, height: 158).background(RoutineWidgetView.ground).clipShape(T.shape(24))
            RoutineWidgetView(entry: e, family: .systemMedium).padding(16).frame(width: 338, height: 158).background(RoutineWidgetView.ground).clipShape(T.shape(24))
            RoutineWidgetView(entry: e, family: .accessoryRectangular).frame(width: 160, height: 72)
            RoutineWidgetView(entry: e, family: .accessoryCircular).frame(width: 72, height: 72)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: "#8FA0AA"))
        .onAppear {
            Share.pending = []
            WidgetBridge.sync(ctx)
            let day = Date().dayKey, before = Share.days[day] ?? []
            if let open = before.first(where: { !$0.done }) {
                Share.tick(open.id, day: day)
                let queued = Share.pending.count
                WidgetBridge.sync(ctx)
                let id = open.itemID
                let n = (try? ctx.fetch(FetchDescriptor<Check>(predicate: #Predicate { $0.itemID == id && $0.day == day })))?.count ?? 0
                print("SELBSTTEST Widget: \(queued == 1 && n == 1 && Share.pending.isEmpty && Share.days[day]?.first { $0.id == open.id }?.done == true ? "ok" : "FEHLER \(queued) \(n)")")
            } else { print("SELBSTTEST Widget: FEHLER leer") }
            items = Share.days[day] ?? []
        }
    }
}
