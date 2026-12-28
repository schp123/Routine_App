import Foundation

/// Ein auffälliger Zusammenhang zwischen Verhalten und Körperwerten. Hinweis, kein Beweis.
struct Finding: Identifiable {
    let id: String
    let title: String
    let text: String
    let strength: Double
    let better: Bool
}

struct DayFacts {
    var day: Date
    var lastMeal: Double?       // Uhrzeit in Stunden
    var kcal: Double?
    var protein = 0.0, sugar = 0.0, fiber = 0.0, alcohol = 0.0
    var microsKnown = false
    var trained = false
    var steps: Double?
    var feel: Double?
    /// NEMs: eingenommen oder ausgelassen
    var taken: [String: Bool] = [:]
}

enum Insights {
    static let minDays = 8

    @MainActor
    static func facts(_ d: CoachData, days: Int = 90) -> [DayFacts] {
        let meals = Dictionary(grouping: d.meals.filter { $0.date > Date().adding(days: -days - 1) }) { $0.date.dayKey }
        let feels = Dictionary(grouping: d.feels) { $0.date.dayKey }, checks = Set(d.checks.map { $0.itemID + $0.day })
        let trained = Set(d.workouts.map { $0.start.dayKey }), sup = d.items.filter { $0.kind == .supplement }
        return (0..<days).map { back in
            let day = Date().adding(days: -back).startOfDay, k = day.dayKey
            var f = DayFacts(day: day)
            // Heute ist noch nicht vorbei, zählt deshalb nur für die Werte der Nacht davor.
            if back > 0, let m = meals[k], m.count >= 2 {
                f.lastMeal = m.map(\.date).max().map { Double(Calendar.app.component(.hour, from: $0)) + Double(Calendar.app.component(.minute, from: $0)) / 60 }
                let foods = m.flatMap(\.foods), x = Macros(foods)
                f.kcal = x.kcal; f.protein = x.protein
                f.microsKnown = foods.contains { $0.validMicros != nil }
                func sum(_ id: String) -> Double { foods.reduce(0) { $0 + ($1.validMicros?[id] ?? 0) * $1.grams / 100 } }
                f.sugar = sum("sugar"); f.fiber = sum("fiber"); f.alcohol = sum("alc")
            }
            f.trained = trained.contains(k)
            f.steps = back > 0 ? d.vitals[day].steps : nil
            if let l = feels[k]?.map({ Double($0.level) }), !l.isEmpty { f.feel = l.reduce(0, +) / Double(l.count) }
            if back > 0 { for i in sup where i.isDue(on: day) { f.taken[i.name] = checks.contains(i.id + k) } }
            return f
        }
    }

    static func find(_ days: [DayFacts], _ vitals: [String: DayVitals]) -> [Finding] {
        guard days.count > 1 else { return [] }
        func median(_ v: [Double]) -> Double? { v.count < minDays * 2 ? nil : v.sorted()[v.count / 2] }
        // Tage, an denen überhaupt etwas erfasst wurde
        var factors: [(id: String, label: String, test: (DayFacts) -> Bool?)] = [
            ("late", "Nach Tagen mit Essen nach 20:30 Uhr", { $0.lastMeal.map { $0 >= 20.5 } }),
            ("alc", "Nach Tagen mit Alkohol", { $0.microsKnown ? $0.alcohol >= 5 : nil }),
            ("train", "Nach Trainingstagen", { $0.trained })]
        if let m = median(days.compactMap(\.kcal)) { factors.append(("kcal", "Nach Tagen mit mehr als \(Fmt.int(m)) kcal", { $0.kcal.map { $0 > m } })) }
        if let m = median(days.filter { $0.kcal != nil }.map(\.protein)) { factors.append(("protein", "Nach Tagen mit mehr als \(Fmt.int(m)) g Eiweiß", { d in d.kcal.map { _ in d.protein > m } })) }
        if let m = median(days.filter(\.microsKnown).map(\.sugar)) { factors.append(("sugar", "Nach Tagen mit mehr als \(Fmt.int(m)) g Zucker", { $0.microsKnown ? $0.sugar > m : nil })) }
        if let m = median(days.filter(\.microsKnown).map(\.fiber)) { factors.append(("fiber", "Nach Tagen mit mehr als \(Fmt.int(m)) g Ballaststoffen", { $0.microsKnown ? $0.fiber > m : nil })) }
        if let m = median(days.compactMap(\.steps)) { factors.append(("steps", "Nach Tagen mit mehr als \(Fmt.int(m)) Schritten", { $0.steps.map { $0 > m } })) }
        for n in Set(days.flatMap(\.taken.keys)).sorted() { factors.append(("nem-" + n, "Nach Tagen mit \(n)", { $0.taken[n] })) }

        // HRV aus verschiedenen Quellen ist nicht vergleichbar, es zählt nur die häufigste.
        let source = Dictionary(grouping: vitals.values.compactMap(\.hrvSource)) { $0 }.max { ($0.value.count, $0.key) < ($1.value.count, $1.key) }?.key
        let outcomes: [(id: String, name: String, unit: String, up: Bool, least: Double, value: (DayVitals) -> Double?)] = [
            ("hrv", "deine HRV", "ms", true, 2.5, { $0.hrvSource == source ? $0.hrv : nil }),
            ("sleep", "dein Schlaf", "min", true, 15, { $0.asleep }),
            ("deep", "dein Tiefschlaf", "min", true, 8, { $0.deep }),
            ("rhr", "dein Ruhepuls", "Schläge", false, 1.5, { $0.restingHR })]
        var out: [Finding] = []
        func test(_ id: String, _ label: String, _ name: String, _ unit: String, _ up: Bool, _ least: Double, _ pairs: [(Bool, Double)]) {
            let yes = pairs.filter(\.0).map(\.1), no = pairs.filter { !$0.0 }.map(\.1)
            guard yes.count >= minDays, no.count >= minDays else { return }
            func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(v.count) }
            let diff = mean(yes) - mean(no)
            guard abs(diff) >= least else { return }
            // Permutationstest: Wie oft entsteht so ein Unterschied rein zufällig?
            var rng = Seeded(state: 42), all = pairs.map(\.1), hits = 0
            let total = all.reduce(0, +), a = Double(yes.count), b = Double(no.count), rounds = 1000
            for _ in 0..<rounds {
                all.shuffle(using: &rng)
                let s = all.prefix(yes.count).reduce(0, +)
                if abs(s / a - (total - s) / b) >= abs(diff) { hits += 1 }
            }
            // Streng, weil viele Vergleiche gleichzeitig laufen.
            guard Double(hits) / Double(rounds) < 0.005 else { return }
            let amount = unit.isEmpty ? Fmt.one(abs(diff)) + " Stufen" : unit == "Schläge" ? Fmt.one(abs(diff)) + " Schläge" : Fmt.int(abs(diff)) + " " + unit
            let word = name.contains("Schlaf") || name.contains("schlaf") ? (diff > 0 ? "länger" : "kürzer") : (diff > 0 ? "höher" : "niedriger")
            out.append(Finding(id: id, title: "\(label) ist \(name) \(word)", text: "Im Schnitt \(amount) Unterschied, verglichen aus \(yes.count) und \(no.count) Tagen.", strength: abs(diff) / least, better: (diff > 0) == up))
        }
        for f in factors {
            for o in outcomes {
                // Verhalten eines Tages gegen die Werte der folgenden Nacht
                let pairs = days.compactMap { d -> (Bool, Double)? in
                    guard let x = f.test(d), let v = vitals[d.day.adding(days: 1).dayKey].flatMap(o.value) else { return nil }
                    return (x, v)
                }
                test(f.id + "-" + o.id, f.label, o.name, o.unit, o.up, o.least, pairs)
            }
        }
        let rested = days.compactMap { d -> (Bool, Double)? in
            guard let l = d.feel, let s = vitals[d.day.dayKey]?.asleep else { return nil }
            return (s >= 420, l)
        }
        test("feel-sleep", "Nach mindestens 7 Stunden Schlaf", "dein Befinden", "", true, 0.4, rested)
        return Array(out.sorted { $0.strength > $1.strength }.prefix(6))
    }

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }
}
