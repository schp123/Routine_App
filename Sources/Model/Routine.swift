import Foundation
import SwiftData

struct Due: Identifiable {
    let item: Item
    let slot: Slot
    var id: String { item.id + slot.rawValue }
}

enum RoutineLogic {
    static func due(_ items: [Item], on day: Date) -> [Due] {
        items.filter { $0.isDue(on: day) }
            .sorted { $0.order < $1.order }
            .flatMap { item in item.slots.map { Due(item: item, slot: $0) } }
    }

    static func isDone(_ due: Due, day: Date, checks: [Check]) -> Bool {
        let key = day.dayKey
        return checks.contains { $0.itemID == due.item.id && $0.slotRaw == due.slot.rawValue && $0.day == key }
    }

    static func set(_ done: Bool, _ due: Due, day: Date, checks: [Check], in ctx: ModelContext) {
        let key = day.dayKey
        let hits = checks.filter { $0.itemID == due.item.id && $0.slotRaw == due.slot.rawValue && $0.day == key }
        if done {
            if hits.isEmpty { ctx.insert(Check(itemID: due.item.id, slot: due.slot, day: day)) }
        } else {
            hits.forEach { ctx.delete($0) }
        }
        try? ctx.save()
    }

    /// Hakt den ersten offenen Eintrag einer Art für diesen Tag ab (z. B. nach einem Foto).
    static func completeFirst(_ kind: Kind, preferred: String? = nil, day: Date, in ctx: ModelContext) {
        let items = (try? ctx.fetch(FetchDescriptor<Item>())) ?? []
        let checks = (try? ctx.fetch(FetchDescriptor<Check>())) ?? []
        let open = due(items, on: day).filter { $0.item.kind == kind && !isDone($0, day: day, checks: checks) }
        guard let hit = open.first(where: { $0.id == preferred }) ?? (preferred == nil ? open.first : nil) else { return }
        set(true, hit, day: day, checks: checks, in: ctx)
    }

    /// Hakt die gleichnamige Mahlzeit der Routine ab und meldet, welche es war.
    @discardableResult
    static func completeMeal(_ title: String, day: Date, in ctx: ModelContext) -> Due? {
        let items = (try? ctx.fetch(FetchDescriptor<Item>())) ?? [], checks = (try? ctx.fetch(FetchDescriptor<Check>())) ?? []
        guard let d = due(items, on: day).first(where: { $0.item.kind == .meal && $0.item.name == title && !isDone($0, day: day, checks: checks) }) else { return nil }
        set(true, d, day: day, checks: checks, in: ctx)
        return d
    }

    /// Wie oft ein Eintrag im Zeitraum fällig war und wie oft er erledigt wurde.
    static func adherence(_ item: Item, from: Date, to: Date, checks: [Check]) -> (done: Int, due: Int) {
        let mine = Set(checks.filter { $0.itemID == item.id }.map { $0.day + $0.slotRaw })
        var done = 0, total = 0
        var d = from.startOfDay
        let end = to.startOfDay
        while d <= end {
            if item.isDue(on: d) {
                for s in item.slots {
                    total += 1
                    if mine.contains(d.dayKey + s.rawValue) { done += 1 }
                }
            }
            d = d.adding(days: 1)
        }
        return (done, total)
    }

    /// Der Gesichtsbereich wurde entfernt: alte Einträge und Auswertungen dazu aufräumen.
    static func removeFaceData(_ ctx: ModelContext) {
        let old = ((try? ctx.fetch(FetchDescriptor<Item>())) ?? []).filter { $0.kindRaw == "facePhoto" }
        let reviews = (try? ctx.fetch(FetchDescriptor<Review>())) ?? []
        guard !old.isEmpty || !reviews.isEmpty else { return }
        let ids = Set(old.map(\.id))
        ((try? ctx.fetch(FetchDescriptor<Check>())) ?? []).filter { ids.contains($0.itemID) }.forEach { ctx.delete($0) }
        old.forEach { ctx.delete($0) }
        reviews.forEach { ctx.delete($0) }
        try? ctx.save()
    }

    /// Startbestand: nur Dinge, die keine Produkte sind. Produkte legt der Nutzer per Foto an.
    static func seedIfNeeded(_ ctx: ModelContext) {
        guard !UserDefaults.standard.bool(forKey: "seeded") else { return }
        UserDefaults.standard.set(true, forKey: "seeded")
        guard ((try? ctx.fetchCount(FetchDescriptor<Item>())) ?? 0) == 0 else { return }
        let start = [
            Item(name: "Frühstück", detail: "Foto", kind: .meal, slots: [.morning], order: 100),
            Item(name: "Mittagessen", detail: "Foto", kind: .meal, slots: [.day], order: 101),
            Item(name: "Training", detail: "Studio", kind: .training, slots: [.day], weekdays: [1, 3, 5], order: 102),
            Item(name: "Abendessen", detail: "Foto", kind: .meal, slots: [.evening], order: 103),
            Item(name: "Spiegelfoto", detail: "Wöchentlich", kind: .mirrorPhoto, slots: [.evening], weekdays: [1], order: 105)
        ]
        start.forEach { ctx.insert($0) }
        try? ctx.save()
    }
}
