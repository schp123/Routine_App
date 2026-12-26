import UIKit

struct ScannedGear {
    var names: [String]
    var muscle: Muscle
    var mode: ExerciseMode
    var gear: GearSpec
}

struct DraftPlan: Identifiable {
    struct Entry: Identifiable {
        let id = UUID()
        var name: String
        var muscle: Muscle
        var shape: GearShape
        var mode: ExerciseMode
        var sets: Int, low: Int, high: Int, rest: Int
    }
    let id = UUID()
    var name: String
    var weekdays: [Int]
    var entries: [Entry]
}

enum TrainingAI {
    private static var shapes: String { GearShape.allCases.map { "\($0.rawValue) = \($0.title)" }.joined(separator: ", ") }
    private static var muscles: String { Muscle.allCases.map(\.rawValue).joined(separator: " | ") }

    private struct GearReply: Decodable {
        var exercises: [String]?
        var muscle: String?
        var mode: String?
        var shape: String?
        var frame_color: String?
        var pad_color: String?
    }

    static func gear(_ image: UIImage) async throws -> ScannedGear {
        let r = try await Groq.json(GearReply.self, system: """
        Du erkennst Trainingsgeräte im Fitnessstudio. Lies auch Beschriftung und Schaubild am Gerät. Antworte nur mit JSON.
        """, prompt: """
        Welches Gerät ist auf dem Foto im Vordergrund?
        {
         "exercises": ["1 bis 4 übliche deutsche Übungsnamen dafür, die wahrscheinlichste zuerst, je höchstens 28 Zeichen"],
         "muscle": "\(muscles)",
         "mode": "weight = mit Gewicht | reps = nur Körpergewicht | time = nach Zeit",
         "shape": "ein Wert aus der Liste",
         "frame_color": "Farbe des Gestells als #RRGGBB",
         "pad_color": "Farbe der Polster als #RRGGBB"
        }
        shape: \(shapes)
        Ist kein Trainingsgerät zu sehen: {"exercises":[]}
        """, images: [image], maxSide: 1100)
        let names = (r.exercises ?? []).map { String($0.trimmingCharacters(in: .whitespaces).prefix(40)) }.filter { !$0.isEmpty }
        guard !names.isEmpty else { throw AppError("Darauf wurde kein Trainingsgerät erkannt. Versuch es mit dem ganzen Gerät im Bild.") }
        func hex(_ s: String?, _ d: String) -> String { s.flatMap { RGB(hex: $0) != nil ? $0 : nil } ?? d }
        return ScannedGear(names: Array(names.prefix(4)), muscle: Muscle(rawValue: r.muscle ?? "") ?? .legs,
                           mode: ExerciseMode(rawValue: r.mode ?? "") ?? .weight,
                           gear: GearSpec(shape: GearShape(rawValue: r.shape ?? "") ?? .dumbbell, frame: hex(r.frame_color, "#8D8D88"), pad: hex(r.pad_color, "#111111")))
    }

    private struct PlanReply: Decodable {
        struct E: Decodable { var name: String; var muscle: String?; var shape: String?; var mode: String?; var sets: Num; var low: Num; var high: Num; var rest: Num? }
        struct P: Decodable { var name: String; var weekdays: [Num]?; var exercises: [E] }
        var plans: [P]
    }

    static func plans(wish: String, known: [Exercise]) async throws -> [DraftPlan] {
        let mine = known.filter { !$0.archived }.map(\.name)
        let catalog = CatalogExercise.all.map(\.name).filter { !mine.contains($0) }
        let r = try await Groq.json(PlanReply.self, system: """
        Du stellst Krafttrainingspläne für Erwachsene zusammen: ausgewogen, machbar, Grundübungen zuerst. Antworte nur mit JSON.
        Nennt der Nutzer Schmerzen oder Verletzungen, lass belastende Übungen für diese Stelle weg.
        """, prompt: """
        Wunsch: \(wish)
        Übungen, die der Nutzer schon hat (bevorzugen, Namen exakt übernehmen): \(mine.isEmpty ? "keine" : mine.joined(separator: ", "))
        Weitere verfügbare Übungen (Namen exakt übernehmen): \(catalog.joined(separator: ", "))
        Format, ein Eintrag je Trainingstag, höchstens 5 Tage mit je 4 bis 7 Übungen:
        {"plans":[{"name":"kurzer Name","weekdays":[2],"exercises":[{"name":"…","muscle":"\(muscles)","shape":"…","mode":"weight|reps|time","sets":3,"low":8,"high":12,"rest":120}]}]}
        weekdays: 1=So, 2=Mo, 3=Di, 4=Mi, 5=Do, 6=Fr, 7=Sa. low und high sind Wiederholungen, bei mode time Sekunden. rest ist die Pause in Sekunden.
        shape nur aus: \(GearShape.allCases.map(\.rawValue).joined(separator: ", "))
        """, maxTokens: 4000)
        func clamp(_ n: Num, _ range: ClosedRange<Int>) -> Int { min(max(Int(min(max(n.v, 0), 100_000)), range.lowerBound), range.upperBound) }
        let out: [DraftPlan] = r.plans.prefix(5).map { p -> DraftPlan in
            let days = Set((p.weekdays ?? []).map { clamp($0, 1...7) }).sorted()
            let entries = p.exercises.prefix(10).map { e -> DraftPlan.Entry in
                let low = clamp(e.low, 1...3600)
                return DraftPlan.Entry(name: String(e.name.prefix(40)), muscle: Muscle(rawValue: e.muscle ?? "") ?? .legs, shape: GearShape(rawValue: e.shape ?? "") ?? .dumbbell,
                             mode: ExerciseMode(rawValue: e.mode ?? "") ?? .weight, sets: clamp(e.sets, 1...8), low: low, high: max(low, clamp(e.high, 1...3600)),
                             rest: e.rest.map { clamp($0, 0...600) } ?? 120)
            }
            return DraftPlan(name: String(p.name.prefix(40)), weekdays: days, entries: entries)
        }.filter { !$0.entries.isEmpty }
        guard !out.isEmpty else { throw AppError("Daraus ist kein Plan entstanden. Beschreib deinen Wunsch etwas genauer.") }
        return out
    }
}
