import Foundation
import SwiftData
import WidgetKit

/// Übernimmt Haken aus dem Widget und gibt ihm den aktuellen Stand.
@MainActor
enum WidgetBridge {
    static func sync(_ ctx: ModelContext) {
        let args = ProcessInfo.processInfo.arguments
        guard !args.contains("-demo") || args.contains("-widget") else { return }
        let ticks = WidgetStore.pending
        let items = (try? ctx.fetch(FetchDescriptor<Item>())) ?? []
        if !ticks.isEmpty {
            for t in ticks where items.contains(where: { $0.id == t.itemID }) {
                let id = t.itemID, slot = t.slot.rawValue, day = t.day
                let hits = (try? ctx.fetch(FetchDescriptor<Check>(predicate: #Predicate { $0.itemID == id && $0.slotRaw == slot && $0.day == day }))) ?? []
                if t.on, hits.isEmpty {
                    let c = Check(itemID: id, slot: t.slot, day: t.at)
                    c.day = day; c.at = t.at
                    ctx.insert(c)
                } else if !t.on { hits.forEach { ctx.delete($0) } }
            }
            // Erst nach dem Speichern verwerfen, sonst gingen Haken verloren.
            guard (try? ctx.save()) != nil else { return }
            WidgetStore.pending = []
        }
        let checks = (try? ctx.fetch(FetchDescriptor<Check>())) ?? []
        var out: [String: [WidgetEntryItem]] = [:]
        for d in 0..<3 {
            let day = Date().adding(days: d)
            out[day.dayKey] = RoutineLogic.due(items.filter { [.supplement, .medication, .care].contains($0.kind) }, on: day).map {
                WidgetEntryItem(itemID: $0.item.id, slot: $0.slot, name: $0.item.publicName, detail: $0.item.masked ? "" : $0.item.detail, symbol: $0.item.masked ? SymbolSpec() : $0.item.symbol, done: RoutineLogic.isDone($0, day: day, checks: checks))
            }
        }
        guard out != WidgetStore.days || !ticks.isEmpty else { return }
        WidgetStore.days = out
        WidgetCenter.shared.reloadAllTimelines()
    }
}
