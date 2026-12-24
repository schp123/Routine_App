import Foundation
import SwiftData

/// Beispieldaten, nur für den Simulator-Test (Startargument -demo).
enum Demo {
    static func fill(_ ctx: ModelContext) {
        func product(_ n: String, _ d: String, _ k: Kind, _ s: [Slot], _ spec: SymbolSpec, _ o: Int, daysAgo: Int = 60, face: Bool = false) -> Item {
            let i = Item(name: n, detail: d, kind: k, slots: s, start: Date().adding(days: -daysAgo), order: o)
            i.symbol = spec; i.trackFace = face
            ctx.insert(i)
            return i
        }
        let d3 = product("Vitamin D3", "1 Kapsel", .supplement, [.morning], .init(shape: .bottle, mark: "D3", cap: "#111111", body: "#FFFFFF", label: "#FFFFFF"), 0)
        let om = product("Omega 3", "2 Kapseln", .supplement, [.morning], .init(shape: .bottle, mark: "O3", cap: "#C9C9C5", body: "#6B4A2B", label: "#FFFFFF"), 1)
        _ = product("Vitamin C", "Serum", .care, [.morning], .init(shape: .dropper, mark: "C", cap: "#111111", body: "#B98A5A", label: "#FFFFFF"), 2, daysAgo: 14, face: true)
        _ = product("LSF 50", "Sonnenschutz", .care, [.morning], .init(shape: .tube, mark: "50", cap: "#111111", body: "#FFFFFF", label: "#FFFFFF"), 3, face: true)
        _ = product("Kreatin", "5 g", .supplement, [.day], .init(shape: .tub, mark: "Kr", cap: "#111111", body: "#FFFFFF", label: "#FFFFFF"), 4)
        _ = product("Magnesium", "1 Beutel", .supplement, [.evening], .init(shape: .sachet, mark: "Mg", cap: "#C9C9C5", body: "#FFFFFF", label: "#FFFFFF"), 5)
        let night = product("Nachtcreme", "Gesicht", .care, [.evening], .init(shape: .jar, mark: "PM", cap: "#111111", body: "#FFFFFF", label: "#FFFFFF"), 6, daysAgo: 28, face: true)
        for (n, k, s, o) in [("Mittagessen", Kind.meal, Slot.day, 10), ("Training", .training, .day, 11), ("Gesichtsfoto", .facePhoto, .evening, 12), ("Spiegelfoto", .mirrorPhoto, .evening, 13)] {
            ctx.insert(Item(name: n, detail: "", kind: k, slots: [s], start: Date().adding(days: -60), order: o))
        }
        ctx.insert(Check(itemID: d3.id, slot: .morning, day: .now))
        ctx.insert(Check(itemID: om.id, slot: .morning, day: .now))
        for i in 1...28 where i % 13 != 0 { ctx.insert(Check(itemID: night.id, slot: .evening, day: Date().adding(days: -i))) }
        let kg = [80.1, 79.9, 80.0, 79.6, 79.5, 79.6, 79.2, 79.1, 78.9, 78.9, 78.7, 78.4]
        for (i, v) in kg.enumerated() { ctx.insert(Weight(date: Date().adding(days: (i - 11) * 7), kg: v, fat: 19.5 - Double(i) * 0.15, fromHealth: true)) }
        let foods = [Food(name: "Hähnchenbrust", grams: 150, kcal: 165, protein: 31, carbs: 0, fat: 3.6, nitrosamines: false, acrolein: false, addedSugar: 0, processed: false),
                     Food(name: "Reis, gekocht", grams: 180, kcal: 130, protein: 2.7, carbs: 28, fat: 0.3, nitrosamines: false, acrolein: false, addedSugar: 0, processed: false)]
        ctx.insert(Meal(date: .now, title: "Frühstück", photoFile: nil, foods: [
            Food(name: "Speck, gebraten", grams: 40, kcal: 500, protein: 30, carbs: 1, fat: 42, nitrosamines: true, acrolein: false, addedSugar: 0, processed: false),
            Food(name: "Knuspermüsli", grams: 60, kcal: 450, protein: 8, carbs: 64, fat: 16, nitrosamines: false, acrolein: false, addedSugar: 20, processed: true)]))
        let lunch = Meal(date: .now, title: "Mittagessen", photoFile: nil, foods: foods)
        ctx.insert(lunch)
        ctx.insert(Feel(level: 4, context: .meal, states: ["Wach", "Angenehm satt"], note: "", mealID: lunch.id))
        let a = Shot(date: Date().adding(days: -28), kind: .face, file: "demo-a"), b = Shot(date: .now, kind: .face, file: "demo-b")
        ctx.insert(a); ctx.insert(b)
        ctx.insert(Shot(date: Date().adding(days: -70), kind: .mirror, file: "demo-c"))
        ctx.insert(Shot(date: .now, kind: .mirror, file: "demo-d"))
        var r = ReviewResult(before: .init(redness: 6, blemishes: 9, dryness: 3, shine: 4), after: .init(redness: 3, blemishes: 5, dryness: 3, shine: 4),
                             comparable: true, days: 28, done: 26, due: 28, confounders: ["Vitamin C (seit 10. Dez.)"])
        r.text = "Rötung und Unreinheiten sind sichtbar zurückgegangen. Ob das an der Nachtcreme liegt, ist offen, weil du im selben Zeitraum mit Vitamin C begonnen hast."
        ctx.insert(Review(itemID: night.id, beforeID: a.id, afterID: b.id, result: r))
        try? ctx.save()
    }
}
