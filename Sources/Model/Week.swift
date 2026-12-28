import Foundation

/// Ziel für eine Woche: an wie vielen Tagen etwas klappen soll.
struct WeekGoal: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable { case sleep, protein, steps, training, supplements, fiber, log }
    var kind: Kind
    var days: Int
    /// Schwelle, z. B. Schritte pro Tag
    var limit: Double = 0
    /// Montag der Woche
    var week: String

    var title: String {
        switch kind {
        case .sleep: "An \(days) Nächten mindestens 7 Stunden schlafen"
        case .protein: "An \(days) Tagen mindestens \(Fmt.int(limit)) g Eiweiß"
        case .steps: "An \(days) Tagen mindestens \(Fmt.int(limit)) Schritte"
        case .training: "\(days) Mal trainieren"
        case .supplements: "An \(days) Tagen alle NEMs nehmen"
        case .fiber: "An \(days) Tagen mindestens 30 g Ballaststoffe"
        case .log: "An \(days) Tagen das Essen eintragen"
        }
    }

    static var current: WeekGoal? {
        get { UserDefaults.standard.data(forKey: "weekGoal").flatMap { try? JSONDecoder().decode(WeekGoal.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "weekGoal") }
    }
}

extension Date {
    var monday: Date { let d = startOfDay; return d.adding(days: -((Calendar.app.component(.weekday, from: d) + 5) % 7)) }
}

@MainActor
struct WeekReview {
    let start: Date
    let data: CoachData
    private let days: [Date]
    private let intake: [Intake]          // nur Tage mit Essen
    private let logged: [Date]
    private let perDay: [String: Intake]

    init(start: Date, data: CoachData) {
        self.start = start; self.data = data
        let days = (0..<7).map { start.adding(days: $0) }.filter { $0 <= Date() }
        self.days = days
        let end = start.adding(days: 7)
        let meals = data.meals.filter { $0.date >= start && $0.date < end }
        let byDay = Dictionary(grouping: meals) { $0.date.dayKey }
        var map: [String: Intake] = [:]
        for d in days { if let m = byDay[d.dayKey] { map[d.dayKey] = Intake.day(d, meals: m, items: data.items, checks: data.checks) } }
        perDay = map
        logged = days.filter { map[$0.dayKey] != nil }
        intake = logged.compactMap { map[$0.dayKey] }
    }

    /// Für welche Woche der Rückblick gilt: sonntags die laufende, sonst die letzte volle.
    static var due: Date { Calendar.app.component(.weekday, from: .now) == 1 ? Date().monday : Date().monday.adding(days: -7) }

    private func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
    private func vital(_ p: KeyPath<DayVitals, Double?>) -> [Double] { days.compactMap { data.vitals[$0][keyPath: p] } }
    var sleep: Double? { mean(vital(\.asleep)) }
    var steps: Double? { mean(vital(\.steps)) }
    var hrv: Double? { mean(vital(\.hrv)) }
    var kcal: Double? { mean(intake.map(\.macros.kcal)) }
    var protein: Double? { mean(intake.map(\.macros.protein)) }
    var trainings: Int { data.workouts.filter { $0.start >= start && $0.start < start.adding(days: 7) }.count }
    var adherence: (done: Int, due: Int) {
        guard let last = days.last else { return (0, 0) }
        return SupplementCheck.active(data.items).map { RoutineLogic.adherence($0, from: start, to: last, checks: data.checks) }.reduce((0, 0)) { ($0.0 + $1.done, $0.1 + $1.due) }
    }
    var weightChange: Double? {
        let w = data.weights.filter { $0.date >= start && $0.date < start.adding(days: 7) }
        guard let a = w.last, let b = w.first, a.id != b.id else { return nil }
        return b.kg - a.kg
    }
    var hasData: Bool { !logged.isEmpty || trainings > 0 || adherence.done > 0 || sleep != nil }
    private var proteinGoal: Double { ((data.weights.first?.kg ?? 75) * 1.6 / 5).rounded() * 5 }

    private func share(_ id: String) -> Double? {
        guard let n = Nutrient.byID[id], let t = n.target(data.profile), let v = mean(intake.filter { $0.coverage > 0.6 }.map { $0.total(id) }) else { return nil }
        return v / t
    }

    func good(_ before: WeekReview) -> [String] {
        var out: [String] = []
        if trainings > 0, trainings >= before.trainings { out.append(trainings == 1 ? "1 Training geschafft" : "\(trainings) Trainings geschafft") }
        let a = adherence
        if a.due > 0, Double(a.done) / Double(a.due) >= 0.85 { out.append("NEMs zu \(Int(Double(a.done) / Double(a.due) * 100)) % genommen") }
        if let s = sleep, s >= 420 { out.append("Im Schnitt \(Fmt.hours(s)) geschlafen") }
        else if let s = sleep, let b = before.sleep, s >= b + 15 { out.append("\(Fmt.int(s - b)) Minuten mehr Schlaf pro Nacht als in der Woche davor") }
        if let h = hrv, let b = before.hrv, h >= b * 1.04 { out.append("HRV gestiegen, von \(Fmt.int(b)) auf \(Fmt.int(h)) ms") }
        if let s = steps, s >= 8000 { out.append("Im Schnitt \(Fmt.int(s)) Schritte") } else if let s = steps, let b = before.steps, s >= b * 1.1 { out.append("Mehr Schritte als in der Woche davor") }
        if let p = protein, logged.count >= 3, p >= proteinGoal { out.append("Genug Eiweiß, im Schnitt \(Fmt.int(p)) g") }
        return out
    }

    func lacking() -> [String] {
        var out: [String] = []
        if let s = sleep, s < 420 { out.append("Schlaf: im Schnitt nur \(Fmt.hours(s))") }
        let a = adherence
        if a.due > 0, Double(a.done) / Double(a.due) < 0.85 { out.append("NEMs: \(a.due - a.done) von \(a.due) Einnahmen ausgelassen") }
        if logged.count < 4 { out.append("Essen nur an \(logged.count) von \(days.count) Tagen eingetragen") }
        if logged.count >= 3 {
            if let p = protein, p < proteinGoal { out.append("Eiweiß: im Schnitt \(Fmt.int(p)) g, gut wären \(Fmt.int(proteinGoal)) g") }
            let low = Nutrient.all.filter { !["na", "cl", "fl", "d", "cr", "mo", "chol"].contains($0.id) }.compactMap { n in share(n.id).map { (n.name, $0) } }.filter { $0.1 < 0.7 }.sorted { $0.1 < $1.1 }.prefix(3)
            if !low.isEmpty { out.append("Wenig " + low.map { "\($0.0) (\(Int($0.1 * 100)) %)" }.joined(separator: ", ")) }
        }
        return out
    }

    /// Vorschläge für die nächste Woche, der wichtigste zuerst.
    func proposals(for week: Date) -> [WeekGoal] {
        let k = week.dayKey
        var out: [(Double, WeekGoal)] = []
        let nights = vital(\.asleep).filter { $0 >= 420 }.count
        if let s = sleep { out.append((s / 420, WeekGoal(kind: .sleep, days: min(6, max(3, nights + 1)), week: k))) }
        if logged.count >= 3, let p = protein { out.append((p / proteinGoal, WeekGoal(kind: .protein, days: 5, limit: proteinGoal, week: k))) }
        if logged.count >= 3, let f = share("fiber") { out.append((f, WeekGoal(kind: .fiber, days: 4, limit: 30, week: k))) }
        if let s = steps { let l = max(4000, min(12000, (s * 1.1 / 500).rounded() * 500)); out.append((min(1, s / 8000), WeekGoal(kind: .steps, days: 5, limit: l, week: k))) }
        let a = adherence
        if a.due > 0 { out.append((Double(a.done) / Double(a.due), WeekGoal(kind: .supplements, days: 6, week: k))) }
        let planned = Set(data.plans.flatMap(\.weekdays)).count
        let want = planned > 0 ? planned : max(2, min(4, trainings + 1))
        out.append((min(1, Double(trainings) / Double(want)), WeekGoal(kind: .training, days: want, week: k)))
        if logged.count < 5 { out.append((Double(logged.count) / 7, WeekGoal(kind: .log, days: 5, week: k))) }
        return out.sorted { $0.0 < $1.0 }.map(\.1)
    }

    func progress(_ g: WeekGoal) -> Int {
        switch g.kind {
        case .sleep: vital(\.asleep).filter { $0 >= 420 }.count
        case .steps: vital(\.steps).filter { $0 >= g.limit }.count
        case .protein: intake.filter { $0.macros.protein >= g.limit }.count
        case .fiber: intake.filter { $0.total("fiber") >= 30 }.count
        case .training: trainings
        case .log: logged.count
        case .supplements: days.filter { d in
            let due = RoutineLogic.due(SupplementCheck.active(data.items), on: d)
            return !due.isEmpty && due.allSatisfy { RoutineLogic.isDone($0, day: d, checks: data.checks) }
        }.count
        }
    }
}
