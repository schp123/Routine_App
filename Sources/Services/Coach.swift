import Foundation
import SwiftData

enum CoachArea: String { case today, food, training, body }

/// Hinweis nach festen Regeln, ohne KI. Erscheint nur, wenn es etwas zu sagen gibt.
struct Hint: Identifiable {
    let area: CoachArea
    let title: String
    let text: String
    /// Frage, mit der das Gespräch mit dem Coach beginnt.
    let question: String
    /// höher = wichtiger
    let weight: Int
    var id: String { title }
}

@MainActor
struct CoachData {
    let meals: [Meal], items: [Item], checks: [Check], workouts: [Workout], weights: [Weight], feels: [Feel], exercises: [Exercise], plans: [Plan], labs: [LabValue]
    let vitals: VitalsStore
    let profile = Profile.current

    init(_ ctx: ModelContext) {
        func all<M: PersistentModel>(_ t: M.Type) -> [M] { (try? ctx.fetch(FetchDescriptor<M>())) ?? [] }
        meals = all(Meal.self); items = all(Item.self); checks = all(Check.self); workouts = all(Workout.self).filter { $0.end != nil }.sorted { $0.start > $1.start }
        labs = all(LabValue.self).sorted { $0.date > $1.date }
        weights = all(Weight.self).sorted { $0.date > $1.date }; feels = all(Feel.self).sorted { $0.date > $1.date }
        exercises = all(Exercise.self); plans = all(Plan.self)
        vitals = .shared
    }

    func hints() -> [Hint] {
        var out: [Hint] = []
        // Erholung
        if let s = Strain.on(.now, vitals.days), s.level == .high {
            out.append(Hint(area: .body, title: "Heute lieber ruhiger", text: s.reasons.joined(separator: ", ").capitalizedFirst + ".",
                            question: "Mein Körper wirkt heute belastet. Was heißt das für Training, Essen und Abend?", weight: 90))
        }
        let nights = vitals.series(7, \.asleep)
        if nights.count >= 4, let a = vitals.average(7, \.asleep), a < 390 {
            out.append(Hint(area: .body, title: "Zu wenig Schlaf", text: "Im Schnitt \(Fmt.hours(a)) in den letzten 7 Nächten.", question: "Ich schlafe zu wenig. Welche zwei Dinge sollte ich zuerst ändern?", weight: 70))
        }
        // Nährstoffe
        let week = Intake.average(last: 7, meals: meals, items: items, checks: checks)
        for n in Nutrient.all where week.over(n) && week.days >= 1 {
            let sup = week.supplements(n.id) > 0
            out.append(Hint(area: .food, title: "\(n.name) über der Obergrenze", text: "\(n.text(n.maxSupplementOnly ? week.supplements(n.id) : week.total(n.id))) pro Tag, \(n.id == "na" ? "empfohlen sind höchstens" : "Grenze:") \(n.text(n.max!))." + (sup ? " Ein Teil kommt aus deinen NEMs." : ""),
                            question: "Ich liege bei \(n.name) über der Obergrenze. Woran liegt das und was kann ich ändern?", weight: sup ? 95 : n.id == "na" ? 45 : 75))
        }
        if week.days >= 4, week.coverage > 0.7 {
            let low = Nutrient.all.filter { !["na", "cl", "fl", "d", "cr", "mo"].contains($0.id) }.compactMap { n in week.ratio(n, profile).map { (n, $0) } }.filter { $0.1 < 0.6 }.sorted { $0.1 < $1.1 }
            if !low.isEmpty {
                let names = low.prefix(3).map(\.0.name).joined(separator: ", ")
                out.append(Hint(area: .food, title: "Wenig \(low[0].0.name)", text: "Unter 60 % vom Richtwert im Schnitt von \(week.days) Tagen: \(names).", question: "Mir fehlen \(names). Welche Lebensmittel passen gut in meinen Alltag, um das auszugleichen?", weight: 60))
            }
        }
        if week.days >= 3, let kg = weights.first?.kg, workouts.filter({ $0.start > Date().adding(days: -14) }).count >= 3 {
            let g = week.macros.protein / kg
            if g < 1.4 { out.append(Hint(area: .food, title: "Mehr Eiweiß für den Muskelaufbau", text: "Du isst etwa \(Fmt.one(g)) g pro kg Körpergewicht. Bei Krafttraining sind rund 1,6 g sinnvoll.", question: "Wie komme ich im Alltag auf mehr Eiweiß?", weight: 50)) }
        }
        // Training
        for e in exercises where e.mode == .weight && !e.archived {
            let best = workouts.compactMap { w in w.entries.filter { $0.exerciseID == e.id }.flatMap(\.sets).compactMap(\.oneRM).max() }.prefix(4)
            if best.count == 4, let now = best.first, let old = best.last, now <= old * 1.005 {
                out.append(Hint(area: .training, title: "\(e.name) steht still", text: "Seit vier Trainings kein Fortschritt beim geschätzten Maximum.", question: "Bei \(e.name) komme ich nicht weiter. Was soll ich an Sätzen, Wiederholungen oder Pausen ändern?", weight: 55))
                break
            }
        }
        if let last = workouts.first, last.start.days(to: .now) >= 6, !plans.isEmpty {
            out.append(Hint(area: .training, title: "\(last.start.days(to: .now)) Tage ohne Training", text: "Zuletzt \(last.title) am \(Fmt.long(last.start)).", question: "Ich habe eine Woche nicht trainiert. Wie steige ich heute sinnvoll wieder ein?", weight: 40))
        }
        return out.sorted { $0.weight > $1.weight }
    }

    /// Verdichtete Fakten für die KI. Keine Fotos, keine Namen.
    func facts() -> String {
        var l: [String] = []
        let p = profile, w = weights.first
        l.append("Person: \(p.sex == .male ? "männlich" : p.sex == .female ? "weiblich" : "Geschlecht unbekannt"), \(p.age.map { "\($0) Jahre" } ?? "Alter unbekannt"), \(p.height.map { "\(Int($0)) cm" } ?? "Größe unbekannt"), \(w.map { "\(Fmt.one($0.kg)) kg" } ?? "Gewicht unbekannt")")
        if let b = bmr() { l.append("Grundumsatz: \(Fmt.int(b)) kcal pro Tag (berechnet)") }
        if let w, let old = weights.last(where: { $0.date > Date().adding(days: -35) }), old.id != w.id { l.append("Gewicht: \(Fmt.delta(w.kg - old.kg)) kg seit \(Fmt.short(old.date))") }
        let t = vitals.today
        var v: [String] = []
        if let s = t.steps { v.append("Schritte heute \(Int(s))") }
        if let s = vitals.average(7, \.steps, skippingToday: true) { v.append("Schritte 7-Tage-Schnitt \(Int(s))") }
        if let s = t.asleep { v.append("Schlaf letzte Nacht \(Fmt.hours(s))") }
        if let s = vitals.average(7, \.asleep) { v.append("Schlaf 7-Tage-Schnitt \(Fmt.hours(s))") }
        if let d = t.deep, let r = t.rem { v.append("davon tief \(Int(d)) min, REM \(Int(r)) min") }
        if let h = t.hrv { v.append("HRV heute \(Int(h)) ms") }
        if let h = vitals.average(28, \.hrv, skippingToday: true) { v.append("HRV eigener Schnitt \(Int(h)) ms") }
        if let h = t.restingHR { v.append("Ruhepuls \(Int(h))") }
        if let h = vitals.average(28, \.restingHR, skippingToday: true) { v.append("Ruhepuls Schnitt \(Int(h))") }
        if let s = Strain.on(.now, vitals.days) { v.append("Belastung \(s.score) von 100 (\(s.title))") }
        if !v.isEmpty { l.append("Körper: " + v.joined(separator: ", ")) }
        let day = Intake.day(.now, meals: meals, items: items, checks: checks), week = Intake.average(last: 7, meals: meals, items: items, checks: checks)
        func mac(_ m: Macros) -> String { "\(Int(m.kcal)) kcal, \(Int(m.protein)) g Eiweiß, \(Int(m.carbs)) g KH, \(Int(m.fat)) g Fett" }
        l.append("Essen heute bisher: \(mac(day.macros)). Schnitt aus \(week.days) erfassten Tagen: \(mac(week.macros))")
        if let b = burned(.now) { l.append("Verbrauch heute bisher etwa \(Int(b)) kcal") }
        let mic = Nutrient.all.compactMap { n -> String? in
            if week.over(n) { return "\(n.name) ÜBER Obergrenze" }
            guard let r = week.ratio(n, p) else { return nil }
            return "\(n.name) \(Int(r * 100)) %"
        }
        if week.days > 0, !mic.isEmpty { l.append("Mikronährstoffe im Schnitt, Anteil am Richtwert (Schätzwerte): " + mic.joined(separator: ", ")) }
        let foods = Dictionary(grouping: meals.filter { $0.date > Date().adding(days: -7) }.flatMap(\.foods), by: \.name).sorted { $0.value.count > $1.value.count }.prefix(15).map(\.key)
        if !foods.isEmpty { l.append("Oft gegessen: " + foods.joined(separator: ", ")) }
        let sup = items.filter { $0.endDate == nil && $0.kind == .supplement }.map { i in "\(i.name) \(i.detail)" + (i.micros.isEmpty ? "" : " (" + i.micros.compactMap { k, v in Nutrient.byID[k].map { "\($0.name) \($0.text(v))" } }.joined(separator: ", ") + ")") }
        if !sup.isEmpty { l.append("NEMs: " + sup.joined(separator: "; ")) }
        // Blutwerte und Medikamente nur mit eigener Zustimmung
        let share = UserDefaults.standard.bool(forKey: "coachLabs")
        if share {
            let newest = Dictionary(grouping: labs, by: \.marker).values.compactMap(\.first).compactMap { v in v.info.map { "\($0.name) \($0.text(v.value)) (\(v.state.title), \(Fmt.short(v.date)))" } }.sorted()
            if !newest.isEmpty { l.append("Blutwerte: " + newest.joined(separator: "; ")) }
            let meds = DrugCheck.active(items).map { "\($0.name) \($0.detail)" }
            if !meds.isEmpty { l.append("Medikamente (nie Dosis oder Absetzen empfehlen): " + meds.joined(separator: "; ")) }
        }
        let notes = SupplementCheck.run(items.filter { share || $0.kind != .medication }, labs: share ? labs : []).filter { $0.level != .info }.prefix(5).map(\.title)
        if !notes.isEmpty { l.append("NEM-Check: " + notes.joined(separator: "; ")) }
        if let g = WeekGoal.current, g.week == Date().monday.dayKey { l.append("Wochenziel: \(g.title)") }
        var tr: [String] = []
        for w in workouts.prefix(4) {
            var parts: [String] = []
            for e in w.entries {
                let work = e.sets.filter { $0.kind != .warmup }
                let top = work.max(by: { ($0.oneRM ?? 0) < ($1.oneRM ?? 0) })
                parts.append(top.map { "\(e.name) \(Fmt.kg($0.kg ?? 0)) kg x \($0.reps ?? 0)" } ?? e.name)
            }
            tr.append("\(Fmt.short(w.start)) \(w.title): " + parts.joined(separator: ", "))
        }
        if !tr.isEmpty { l.append("Letzte Trainings (bester Satz): " + tr.joined(separator: " | ")) }
        let fe = feels.prefix(6).map { "\(Fmt.short($0.date)) \($0.levelTitle)\($0.states.isEmpty ? "" : ": " + $0.states.joined(separator: ", "))" }
        if !fe.isEmpty { l.append("Befinden: " + fe.joined(separator: " | ")) }
        let h = hints().prefix(4).map { "\($0.title) (\($0.text))" }
        if !h.isEmpty { l.append("Auffälligkeiten: " + h.joined(separator: "; ")) }
        return l.joined(separator: "\n")
    }

    /// Grundumsatz für einen ganzen Tag, berechnet aus Größe, Alter, Geschlecht und dem damaligen Gewicht.
    func bmr(_ day: Date = .now) -> Double? {
        profile.basal(kg: weights.first { $0.date <= day.adding(days: 1) }?.kg ?? weights.last?.kg)
    }

    /// Was für den Grundumsatz noch fehlt.
    var missingForBMR: [String] {
        var out: [String] = []
        if profile.sex == nil { out.append("Geschlecht") }
        if profile.birthYear == nil { out.append("Geburtsjahr") }
        if profile.height == nil { out.append("Größe") }
        if weights.isEmpty { out.append("Gewicht") }
        return out
    }

    /// Verbrauch eines Tages, bei heute bis jetzt.
    func burn(_ day: Date, now: Date = .now) -> Burn? {
        let sport = workouts.filter { Calendar.app.isDate($0.start, inSameDayAs: day) }.compactMap { w in w.kcalExtra ?? w.kcal ?? weights.first.map { WorkoutHealth.kcal(minutes: w.minutes, kg: $0.kg) } }.reduce(0, +)
        return Burn.of(vitals[day], bmr: bmr(day), kg: weights.first?.kg, training: sport,
                part: Calendar.app.isDate(day, inSameDayAs: now) ? now.timeIntervalSince(day.startOfDay) / 86400 : 1)
    }

    func burned(_ day: Date) -> Double? { burn(day)?.total }
}

struct Burn {
    enum Move { case measured, fromSteps, none }
    var basal: Double
    var basalMeasured: Bool
    var active: Double
    var move: Move
    /// Krafttraining, soweit es nicht schon gemessen wurde
    var training = 0.0
    var total: Double { basal + active + training }

    static func of(_ v: DayVitals, bmr: Double?, kg: Double?, training: Double = 0, part: Double) -> Burn? {
        // Ohne Uhr enthält Apple Health oft nur Bruchstücke. Weicht der Wert stark ab, gilt die Berechnung.
        let expected = bmr.map { $0 * part }
        let trusted = v.basal.flatMap { b in expected.map { b > $0 * 0.75 && b < $0 * 1.35 } ?? true ? b : nil }
        guard let basal = trusted ?? expected else { return nil }
        if let a = v.active { return Burn(basal: basal, basalMeasured: trusted != nil, active: a, move: .measured, training: training) }
        // Gehen kostet rund 0,5 kcal je kg und km zusätzlich, bei etwa 0,75 m pro Schritt.
        if let s = v.steps, let kg { return Burn(basal: basal, basalMeasured: trusted != nil, active: s * 0.75 / 1000 * 0.5 * kg, move: .fromSteps, training: training) }
        return Burn(basal: basal, basalMeasured: trusted != nil, active: 0, move: .none, training: training)
    }

    /// Läuft nur im Simulator-Test.
    static func selfTest() {
        let b = Profile(sex: .male, birthYear: Calendar.app.component(.year, from: .now) - 30, height: 180).basal(kg: 80)
        func day(_ f: (inout DayVitals) -> Void) -> DayVitals { var d = DayVitals(); f(&d); return d }
        let none = of(day { _ in }, bmr: b, kg: 80, part: 0.5)
        let steps = of(day { $0.steps = 10000 }, bmr: b, kg: 80, part: 1)
        let bits = of(day { $0.basal = 40; $0.active = 300 }, bmr: b, kg: 80, part: 1)
        let watch = of(day { $0.basal = 1850; $0.active = 300 }, bmr: b, kg: 80, part: 1)
        let ok = b == 1780 && none?.total == 890 && steps?.total == 2080 && bits?.total == 2080 && watch?.total == 2150 && of(day { $0.steps = 10000 }, bmr: b, kg: 80, training: 210, part: 1)?.total == 2290 && WorkoutHealth.kcal(minutes: 60, kg: 80) == 210 && of(DayVitals(), bmr: nil, kg: nil, part: 1) == nil
        print("SELBSTTEST Grundumsatz: \(ok ? "ok" : "FEHLER")")
    }
}

struct ChatLine: Identifiable, Equatable { let id = UUID(); let mine: Bool; let text: String }

enum Coach {
    private static let rules = """
    Du bist der persönliche Coach in der App Routine und antwortest auf Deutsch, per du, freundlich und direkt.
    Antworte kurz: erst die Einschätzung in einem Satz, dann höchstens drei konkrete Schritte für heute oder diese Woche. Kein Markdown außer einfachen Aufzählungsstrichen.
    Nutze nur die gelieferten Daten und sag offen, wenn etwas fehlt. Mikronährstoffwerte sind Schätzungen, behandle sie nicht als Messwert.
    Verbinde die Bereiche, wenn es hilft, z. B. Schlaf und HRV mit der Trainingslast.
    Stelle keine Diagnosen. Rate nie zu Dosen über der Obergrenze. Empfiehl neue NEMs nur zurückhaltend, Essen zuerst. Eisen, Vitamin D hoch dosiert, Jod und Vitamin K bei Blutverdünnern: vorher Blutwert oder ärztliche Rücksprache.
    Bei Brustschmerz, Atemnot, Ohnmacht, starken oder anhaltenden Beschwerden: ärztliche Abklärung empfehlen. Bei Anzeichen einer Essstörung keine Zahlen oder Diätvorgaben, sondern behutsam auf ärztliche Hilfe verweisen.
    Keine Crash-Diäten und keine Zufuhr unter dem Grundumsatz empfehlen.
    """

    static func answer(_ chat: [ChatLine], facts: String) async throws -> String {
        let past = chat.suffix(8).map { ($0.mine ? "Nutzer: " : "Coach: ") + $0.text }.joined(separator: "\n")
        return try await Groq.text(system: rules, prompt: "Daten des Nutzers:\n\(facts)\n\nGespräch:\n\(past)\n\nAntworte als Coach auf die letzte Nachricht.")
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
