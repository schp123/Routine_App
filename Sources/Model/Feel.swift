import Foundation
import SwiftData

/// Wie es dir geht, zu einem Zeitpunkt und optional nach einer bestimmten Mahlzeit.
@Model
final class Feel {
    var id: String = UUID().uuidString
    var date: Date = Date()
    var level: Int = 3
    var contextRaw: String = FeelContext.now.rawValue
    var statesRaw: String = ""
    var note: String = ""
    var mealID: String?

    init(date: Date = .now, level: Int, context: FeelContext, states: [String], note: String, mealID: String?) {
        self.date = date
        self.level = level
        self.contextRaw = context.rawValue
        self.statesRaw = states.joined(separator: "|")
        self.note = note
        self.mealID = mealID
    }
    var states: [String] { statesRaw.split(separator: "|").map(String.init) }
    var context: FeelContext { FeelContext(rawValue: contextRaw) ?? .now }
    var levelTitle: String { Feel.levels[min(max(level, 1), 5) - 1] }

    static let levels = ["Schlecht", "Mäßig", "Okay", "Gut", "Sehr gut"]
}

enum FeelContext: String, CaseIterable, Identifiable {
    case now, meal, training, product, waking
    var id: String { rawValue }
    var title: String {
        switch self {
        case .now: "Einfach so"
        case .meal: "Nach dem Essen"
        case .training: "Nach dem Training"
        case .product: "Nach NEM/Creme"
        case .waking: "Nach dem Aufstehen"
        }
    }
}

enum FeelStates {
    static let groups: [(String, [String])] = [
        ("Energie", ["Wach", "Konzentriert", "Müde", "Schlapp"]),
        ("Bauch", ["Angenehm satt", "Noch hungrig", "Aufgebläht", "Völlegefühl", "Sodbrennen", "Bauchschmerzen", "Übelkeit"]),
        ("Kopf und Stimmung", ["Entspannt", "Gut gelaunt", "Gestresst", "Gereizt", "Kopfschmerzen"]),
        ("Haut und Körper", ["Haut spannt", "Haut juckt", "Muskelkater", "Fit"])
    ]
}

struct FeelPattern: Identifiable {
    let food: String
    let state: String
    let hits: Int
    let total: Int
    var id: String { food + state }
}

enum FeelStats {
    /// Lebensmittel, nach denen ein Zustand auffällig oft kam: mindestens 4 verknüpfte Mahlzeiten,
    /// mindestens die Hälfte davon, und deutlich häufiger als nach allen anderen Mahlzeiten.
    static func patterns(feels: [Feel], meals: [Meal]) -> [FeelPattern] {
        let byID = Dictionary(meals.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Je Mahlzeit alle Zustände zusammenfassen, damit zwei Einträge nicht doppelt zählen.
        var perMeal: [String: Set<String>] = [:]
        for f in feels { if let id = f.mealID, byID[id] != nil { perMeal[id, default: []].formUnion(f.states) } }
        guard perMeal.count >= 4 else { return [] }
        var foods: [String: Set<String>] = [:]
        for id in perMeal.keys { for x in byID[id]?.foods ?? [] { foods[x.name, default: []].insert(id) } }
        var out: [FeelPattern] = []
        for (food, ids) in foods where ids.count >= 4 {
            for state in Set(ids.flatMap { perMeal[$0] ?? [] }) {
                let hits = ids.filter { perMeal[$0]?.contains(state) == true }.count
                let restIDs = perMeal.keys.filter { !ids.contains($0) }
                let rest = restIDs.isEmpty ? 0 : Double(restIDs.filter { perMeal[$0]?.contains(state) == true }.count) / Double(restIDs.count)
                let share = Double(hits) / Double(ids.count)
                if share >= 0.5 && !restIDs.isEmpty && share >= rest + 0.25 { out.append(FeelPattern(food: food, state: state, hits: hits, total: ids.count)) }
            }
        }
        return Array(out.sorted { ($0.hits, $0.food) > ($1.hits, $1.food) }.prefix(6))
    }
}
