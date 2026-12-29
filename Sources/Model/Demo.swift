import SwiftUI
import SwiftData

/// Beispieldaten, nur für den Simulator-Test (Startargument -demo).
enum Demo {
    static func fill(_ ctx: ModelContext) {
        func product(_ n: String, _ d: String, _ k: Kind, _ s: [Slot], _ spec: SymbolSpec, _ o: Int, daysAgo: Int = 60) -> Item {
            let i = Item(name: n, detail: d, kind: k, slots: s, start: Date().adding(days: -daysAgo), order: o)
            i.symbol = spec;
            ctx.insert(i)
            return i
        }
        let d3 = product("Vitamin D3", "1 Kapsel", .supplement, [.morning], .init(shape: .bottle, mark: "D3", cap: "#111111", body: "#FFFFFF", label: "#FFFFFF"), 0)
        let om = product("Omega 3", "2 Kapseln", .supplement, [.morning], .init(shape: .bottle, mark: "O3", cap: "#C9C9C5", body: "#6B4A2B", label: "#FFFFFF"), 1)
        _ = product("Vitamin C", "Serum", .care, [.morning], .init(shape: .dropper, mark: "C", cap: "#111111", body: "#B98A5A", label: "#FFFFFF"), 2, daysAgo: 14)
        _ = product("LSF 50", "Sonnenschutz", .care, [.morning], .init(shape: .tube, mark: "50", cap: "#111111", body: "#FFFFFF", label: "#FFFFFF"), 3)
        _ = product("Kreatin", "5 g", .supplement, [.day], .init(shape: .tub, mark: "Kr", cap: "#111111", body: "#FFFFFF", label: "#FFFFFF"), 4)
        _ = product("Magnesium", "1 Beutel", .supplement, [.evening], .init(shape: .sachet, mark: "Mg", cap: "#C9C9C5", body: "#FFFFFF", label: "#FFFFFF"), 5)
        let night = product("Nachtcreme", "Pflege", .care, [.evening], .init(shape: .jar, mark: "PM", cap: "#111111", body: "#FFFFFF", label: "#FFFFFF"), 6, daysAgo: 28)
        for (n, k, s, o) in [("Mittagessen", Kind.meal, Slot.day, 10), ("Training", .training, .day, 11), ("Spiegelfoto", .mirrorPhoto, .evening, 13)] {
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
        ctx.insert(Shot(date: Date().adding(days: -70), kind: .mirror, file: "demo-c"))
        ctx.insert(Shot(date: .now, kind: .mirror, file: "demo-d"))
        UserDefaults.standard.set("male", forKey: "sex"); UserDefaults.standard.set(1995, forKey: "birthYear"); UserDefaults.standard.set(182.0, forKey: "heightCm")
        om.micros = ["epadha": 600]; d3.micros = ["d": 50, "zn": 25]
        let mic: [String: [String: Double]] = [
            "Hähnchenbrust": ["b3": 11, "b6": 0.6, "se": 24, "p": 220, "ka": 300, "mg": 28, "zn": 1, "b12": 0.3, "na": 70, "b5": 1, "fe": 0.7, "chol": 80],
            "Reis, gekocht": ["mg": 12, "mn": 0.5, "se": 7, "ka": 35, "fiber": 0.4, "p": 43, "cu": 0.07, "zn": 0.5],
            "Speck, gebraten": ["na": 1900, "b1": 0.6, "se": 50, "zn": 3, "p": 380, "ka": 500, "b12": 1, "satfat": 14],
            "Knuspermüsli": ["fiber": 8, "mg": 95, "mn": 2.8, "fe": 3, "zn": 2, "ka": 330, "p": 260, "cu": 0.4, "b1": 0.4, "e": 4, "sugar": 24]]
        for m in (try? ctx.fetch(FetchDescriptor<Meal>())) ?? [] {
            var f = m.foods
            for i in f.indices { f[i].micros = mic[f[i].name]; f[i].microName = f[i].name }
            m.foods = f
        }
        let args = ProcessInfo.processInfo.arguments
        for (back, id, v, l, h) in [(210, "vitd", 38.0, 50.0, 125.0), (100, "vitd", 47, 50, 125), (8, "vitd", 82, 50, 125), (210, "ferritin", 64, 30, 400), (8, "ferritin", 22, 30, 400), (8, "b12", 410, 197, 771), (8, "tsh", 1.9, 0.27, 4.2)] {
            ctx.insert(LabValue(date: Date().adding(days: -back), marker: id, value: v, low: l, high: h))
        }
        d3.startDate = Date().adding(days: -150)
        ctx.insert({ let i = Item(name: "L-Thyroxin 75", detail: "1 Tablette", kind: .medication, slots: [.morning], start: Date().adding(days: -60), order: 0); i.symbol = .init(shape: .sachet, mark: "LT", cap: "#C9C9C5"); return i }())
        d3.packSize = 90; d3.stockLeft = 5; d3.stockDate = .now
        ctx.insert({ let i = Item(name: "Eisen", detail: "1 Tablette", kind: .supplement, slots: [.morning], start: Date().adding(days: -60), order: 1); i.symbol = .init(shape: .bottle, mark: "Fe", cap: "#7A2E22"); i.micros = ["fe": 14]; return i }())
        for i in 1...50 {
            let late = i % 3 == 0, d = Date().adding(days: -i)
            func at(_ h: Int) -> Date { Calendar.app.date(bySettingHour: h, minute: 10, second: 0, of: d)! }
            var oats = Food(name: "Haferflocken", grams: 80, kcal: 348, protein: 13, carbs: 56, fat: 7), chicken = foods[0]
            oats.micros = ["fiber": 10, "mg": 130, "fe": 4]; oats.microName = oats.name; oats.source = "bls:C133000"
            chicken.micros = mic["Hähnchenbrust"]; chicken.microName = chicken.name; chicken.grams = 200
            let m = Meal(date: at(8), title: "Frühstück", photoFile: nil, foods: [oats])
            if i == 5 { m.favorite = true }
            ctx.insert(m)
            ctx.insert(Meal(date: at(late ? 21 : 18), title: "Abendessen", photoFile: nil, foods: [chicken]))
        }
        if args.contains("-woche") { WeekGoal.current = WeekGoal(kind: .steps, days: 5, limit: 8000, week: Date().monday.dayKey) }
        training(ctx)
        if args.contains("-selbsttest") { MicroAI.selfTest(); Burn.selfTest(); LabParser.selfTest(); DrugCheck.selfTest(); LabReader.selfTest() }
        if args.contains("-foto") { lunch.photoFile = try? PhotoStore.save(plate()) }
        if args.contains("-fertig") {
            let items = (try? ctx.fetch(FetchDescriptor<Item>())) ?? []
            for d in RoutineLogic.due(items, on: .now) { ctx.insert(Check(itemID: d.item.id, slot: d.slot, day: .now)) }
        }
        try? ctx.save()
    }

    /// Gezeichneter Teller als Platzhalter für ein echtes Foto.
    private static func plate() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 900, height: 1200)).image { c in
            func fill(_ hex: String, _ r: CGRect, oval: Bool = true) { UIColor(Color(hex: hex)).setFill(); if oval { c.cgContext.fillEllipse(in: r) } else { c.fill(r) } }
            fill("#6B4F3A", CGRect(x: 0, y: 0, width: 900, height: 1200), oval: false)
            fill("#F4F1EA", CGRect(x: 90, y: 240, width: 720, height: 720))
            fill("#C98B4E", CGRect(x: 220, y: 380, width: 280, height: 200))
            fill("#FBF6E6", CGRect(x: 400, y: 540, width: 280, height: 260))
            fill("#5E7A44", CGRect(x: 250, y: 600, width: 170, height: 170))
        }
    }

    private static func training(_ ctx: ModelContext) {
        func ex(_ n: String, _ pad: String = "#111111", note: String = "") -> Exercise {
            let e = CatalogExercise.all.first { $0.name == n }!.make()
            e.padHex = pad; e.note = note
            ctx.insert(e)
            return e
        }
        let hip = ex("Hip Thrust Maschine", "#A33B2E", note: "Lehne 3"), press = ex("Beinpresse", "#A33B2E", note: "Sitz 4"), abd = ex("Abduktoren Maschine"), plank = ex("Plank")
        let lat = ex("Latzug"), row = ex("Rudern am Kabel"), curl = ex("Bizepscurl Kurzhantel")
        let day = Calendar.app.component(.weekday, from: .now)
        let a = Plan(name: "Unterkörper", weekdays: [day], order: 0, entries: [.init(exerciseID: hip.id, sets: 4), .init(exerciseID: press.id), .init(exerciseID: abd.id, low: 12, high: 15, rest: 90), .init(exerciseID: plank.id, sets: 2, low: 30, high: 60, rest: 60)])
        ctx.insert(a)
        ctx.insert(Plan(name: "Oberkörper", weekdays: [day % 7 + 1], order: 1, entries: [.init(exerciseID: lat.id), .init(exerciseID: row.id), .init(exerciseID: curl.id)]))
        for i in 1...4 {
            let kg = 90 - Double(i) * 5
            func sets(_ k: Double, _ r: Int, _ n: Int) -> [SetLog] { (0..<n).map { _ in SetLog(kg: k, reps: r, done: true) } }
            let w = Workout(title: "Unterkörper", planID: a.id, start: Date().adding(days: -i * 4), entries: [
                .init(exerciseID: hip.id, name: hip.name, sets: sets(kg, 10, 4)), .init(exerciseID: press.id, name: press.name, sets: sets(kg + 40, 10, 3)),
                .init(exerciseID: abd.id, name: abd.name, sets: sets(45, 15, 3))])
            w.end = w.start.addingTimeInterval(3480)
            ctx.insert(w)
        }
        if ProcessInfo.processInfo.arguments.contains("-workout") {
            let w = Workout(title: "Unterkörper", planID: a.id, start: Date().addingTimeInterval(-1100), entries: [
                .init(exerciseID: hip.id, name: hip.name, target: "4 × 8–12 Wdh.", sets: [SetLog(kind: .warmup, kg: 40, reps: 12, done: true), SetLog(kg: 90, reps: 10, done: true), SetLog(kg: 90), SetLog()]),
                .init(exerciseID: press.id, name: press.name, target: "3 × 8–12 Wdh.", sets: [SetLog(), SetLog(), SetLog()]),
                .init(exerciseID: plank.id, name: plank.name, target: "2 × 30–60 Sek.", sets: [SetLog(), SetLog()])])
            ctx.insert(w)
            UserDefaults.standard.set(Date().addingTimeInterval(400), forKey: "restEnd")
            UserDefaults.standard.set(420, forKey: "restTotal")
        }
    }
}
