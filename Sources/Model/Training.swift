import Foundation
import SwiftData

enum ExerciseMode: String, CaseIterable, Identifiable, Codable {
    case weight, reps, time
    var id: String { rawValue }
    var title: String {
        switch self {
        case .weight: "Gewicht"
        case .reps: "Nur Wdh."
        case .time: "Zeit"
        }
    }
}

enum Muscle: String, CaseIterable, Identifiable, Codable {
    case glutes = "Gesäß", legs = "Beine", back = "Rücken", chest = "Brust", shoulders = "Schultern", arms = "Arme", core = "Core", cardio = "Ausdauer"
    var id: String { rawValue }
}

@Model
final class Exercise {
    var id: String = UUID().uuidString
    var name: String = ""
    var muscleRaw: String = Muscle.legs.rawValue
    var modeRaw: String = ExerciseMode.weight.rawValue
    var shapeRaw: String = GearShape.dumbbell.rawValue
    var frameHex: String = "#8D8D88"
    var padHex: String = "#111111"
    /// Einstellungen am Gerät, z. B. „Sitz 4, Lehne 2“
    var note: String = ""
    var photoFile: String?
    var archived: Bool = false

    init(name: String, muscle: Muscle, mode: ExerciseMode = .weight, gear: GearSpec) {
        self.name = name
        self.muscleRaw = muscle.rawValue
        self.modeRaw = mode.rawValue
        self.gear = gear
    }
    var muscle: Muscle { get { Muscle(rawValue: muscleRaw) ?? .legs } set { muscleRaw = newValue.rawValue } }
    var mode: ExerciseMode { get { ExerciseMode(rawValue: modeRaw) ?? .weight } set { modeRaw = newValue.rawValue } }
    var gear: GearSpec {
        get { GearSpec(shape: GearShape(rawValue: shapeRaw) ?? .dumbbell, frame: frameHex, pad: padHex) }
        set { shapeRaw = newValue.shape.rawValue; frameHex = newValue.frame; padHex = newValue.pad }
    }
}

struct PlanEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var exerciseID: String
    var sets: Int = 3
    var low: Int = 8
    var high: Int = 12
    /// Pause in Sekunden
    var rest: Int = 120
}

@Model
final class Plan {
    var id: String = UUID().uuidString
    var name: String = ""
    var weekdaysRaw: String = ""
    var order: Int = 0
    var entriesData: Data = Data()

    init(name: String, weekdays: [Int], order: Int, entries: [PlanEntry]) {
        self.name = name
        self.order = order
        self.weekdays = weekdays
        self.entries = entries
    }
    var weekdays: [Int] {
        get { weekdaysRaw.split(separator: ",").compactMap { Int($0) } }
        set { weekdaysRaw = newValue.sorted().map(String.init).joined(separator: ",") }
    }
    var entries: [PlanEntry] {
        get { (try? JSONDecoder().decode([PlanEntry].self, from: entriesData)) ?? [] }
        set { entriesData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
}

struct SetLog: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case normal, warmup, drop, failure
        var id: String { rawValue }
        var title: String {
            switch self {
            case .normal: "Arbeitssatz"
            case .warmup: "Aufwärmen"
            case .drop: "Dropsatz"
            case .failure: "Bis Muskelversagen"
            }
        }
        var letter: String {
            switch self {
            case .normal: ""
            case .warmup: "A"
            case .drop: "D"
            case .failure: "V"
            }
        }
    }
    var id = UUID()
    var kind: Kind = .normal
    var kg: Double?
    /// Wiederholungen, bei Zeitübungen Sekunden
    var reps: Int?
    var done = false

    var volume: Double { done && kind != .warmup ? (kg ?? 0) * Double(reps ?? 0) : 0 }
    /// Geschätztes Maximum nach Epley. Über 12 Wiederholungen wird die Formel ungenau.
    var oneRM: Double? {
        guard done, kind != .warmup, let kg, let reps, kg > 0, (1...12).contains(reps) else { return nil }
        return reps == 1 ? kg : kg * (1 + Double(reps) / 30)
    }
}

struct WorkoutEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var exerciseID: String
    var name: String
    var rest: Int = 120
    var target: String = ""
    var sets: [SetLog] = []
}

@Model
final class Workout {
    var id: String = UUID().uuidString
    var planID: String?
    var title: String = ""
    var start: Date = Date()
    /// nil = läuft gerade
    var end: Date?
    var note: String = ""
    var entriesData: Data = Data()
    /// Geschätzter Verbrauch ohne Grundumsatz
    var kcal: Double?
    /// Davon noch nicht von Uhr oder Armband gemessen
    var kcalExtra: Double?
    /// An Apple Health übergeben
    var healthDone: Bool = false

    init(title: String, planID: String?, start: Date = .now, entries: [WorkoutEntry]) {
        self.title = title
        self.planID = planID
        self.start = start
        self.entries = entries
    }
    var entries: [WorkoutEntry] {
        get { (try? JSONDecoder().decode([WorkoutEntry].self, from: entriesData)) ?? [] }
        set { entriesData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
    var volume: Double { entries.flatMap(\.sets).reduce(0) { $0 + $1.volume } }
    var doneSets: Int { entries.flatMap(\.sets).filter { $0.done && $0.kind != .warmup }.count }
    var minutes: Int { max(1, Int((end ?? .now).timeIntervalSince(start) / 60)) }
}

struct Record: Identifiable {
    let exercise: String
    let text: String
    var id: String { exercise + text }
}

enum TrainingStats {
    /// Sätze dieser Übung aus dem letzten abgeschlossenen Training davor.
    static func previous(_ exerciseID: String, in workouts: [Workout], before: Date = .now) -> [SetLog] {
        for w in workouts.filter({ $0.end != nil && $0.start < before }).sorted(by: { $0.start > $1.start }) {
            let sets = w.entries.filter { $0.exerciseID == exerciseID }.flatMap(\.sets).filter(\.done)
            if !sets.isEmpty { return sets }
        }
        return []
    }

    static func records(for w: Workout, earlier: [Workout], exercises: [Exercise]) -> [Record] {
        let old = earlier.filter { $0.id != w.id && $0.end != nil && $0.start < w.start }.flatMap(\.entries)
        var out: [Record] = []
        for (id, group) in Dictionary(grouping: w.entries, by: \.exerciseID) {
            let mode = exercises.first { $0.id == id }?.mode ?? .weight
            let now = group.flatMap(\.sets).filter { $0.done && $0.kind != .warmup }
            let past = old.filter { $0.exerciseID == id }.flatMap(\.sets).filter { $0.done && $0.kind != .warmup }
            // Beim ersten Mal ist alles ein Rekord, das wäre bedeutungslos.
            guard !past.isEmpty, let name = group.first?.name else { continue }
            if mode == .weight {
                let kg = now.compactMap(\.kg).max() ?? 0, oldKg = past.compactMap(\.kg).max() ?? 0
                if kg > oldKg { out.append(Record(exercise: name, text: "schwerstes Gewicht: \(Fmt.kg(kg)) kg")) }
                else if let rm = now.compactMap(\.oneRM).max(), rm > (past.compactMap(\.oneRM).max() ?? 0) + 0.05 {
                    out.append(Record(exercise: name, text: "bestes geschätztes Maximum: \(Fmt.one(rm)) kg"))
                }
            } else if let r = now.compactMap(\.reps).max(), r > (past.compactMap(\.reps).max() ?? 0) {
                out.append(Record(exercise: name, text: mode == .time ? "längste Zeit: \(Fmt.clock(r))" : "meiste Wiederholungen: \(r)"))
            }
        }
        return out.sorted { $0.exercise < $1.exercise }
    }
}

extension Fmt {
    /// 60 statt 60,0, aber 62,5 bleibt.
    static func kg(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(de)) }
    static func clock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }
}

/// Mitgelieferte Übungen. Erst beim Auswählen werden sie in die eigene Liste übernommen.
struct CatalogExercise: Identifiable {
    let name: String, muscle: Muscle, shape: GearShape
    var mode: ExerciseMode = .weight
    var id: String { name }

    func make() -> Exercise { Exercise(name: name, muscle: muscle, mode: mode, gear: GearSpec(shape: shape)) }

    static let all: [CatalogExercise] = [
        .init(name: "Hip Thrust Maschine", muscle: .glutes, shape: .hipThrust),
        .init(name: "Hip Thrust Langhantel", muscle: .glutes, shape: .barbell),
        .init(name: "Abduktoren Maschine", muscle: .glutes, shape: .abductor),
        .init(name: "Kickback am Kabel", muscle: .glutes, shape: .cable),
        .init(name: "Kickback Maschine", muscle: .glutes, shape: .kickback),
        .init(name: "Glute Bridge", muscle: .glutes, shape: .mat, mode: .reps),
        .init(name: "Rumänisches Kreuzheben", muscle: .glutes, shape: .barbell),
        .init(name: "Bulgarian Split Squat", muscle: .glutes, shape: .dumbbell),
        .init(name: "Step-up", muscle: .glutes, shape: .dumbbell),
        .init(name: "Kniebeuge", muscle: .legs, shape: .rack),
        .init(name: "Kniebeuge Multipresse", muscle: .legs, shape: .smith),
        .init(name: "Goblet Squat", muscle: .legs, shape: .kettlebell),
        .init(name: "Beinpresse", muscle: .legs, shape: .legPress),
        .init(name: "Beinstrecker", muscle: .legs, shape: .legExtension),
        .init(name: "Beinbeuger", muscle: .legs, shape: .legCurl),
        .init(name: "Adduktoren Maschine", muscle: .legs, shape: .abductor),
        .init(name: "Ausfallschritte", muscle: .legs, shape: .dumbbell),
        .init(name: "Wadenheben", muscle: .legs, shape: .calfRaise),
        .init(name: "Kreuzheben", muscle: .back, shape: .barbell),
        .init(name: "Latzug", muscle: .back, shape: .latPulldown),
        .init(name: "Rudern am Kabel", muscle: .back, shape: .row),
        .init(name: "Rudern Langhantel", muscle: .back, shape: .barbell),
        .init(name: "Rudern Kurzhantel", muscle: .back, shape: .dumbbell),
        .init(name: "Klimmzug", muscle: .back, shape: .pullUp, mode: .reps),
        .init(name: "Face Pull", muscle: .back, shape: .cable),
        .init(name: "Rückenstrecker", muscle: .back, shape: .bench, mode: .reps),
        .init(name: "Bankdrücken", muscle: .chest, shape: .barbell),
        .init(name: "Bankdrücken Kurzhantel", muscle: .chest, shape: .dumbbell),
        .init(name: "Schrägbankdrücken", muscle: .chest, shape: .dumbbell),
        .init(name: "Brustpresse", muscle: .chest, shape: .chestPress),
        .init(name: "Fliegende am Kabel", muscle: .chest, shape: .cable),
        .init(name: "Liegestütz", muscle: .chest, shape: .mat, mode: .reps),
        .init(name: "Schulterdrücken Kurzhantel", muscle: .shoulders, shape: .dumbbell),
        .init(name: "Schulterpresse", muscle: .shoulders, shape: .shoulderPress),
        .init(name: "Seitheben", muscle: .shoulders, shape: .dumbbell),
        .init(name: "Reverse Fly", muscle: .shoulders, shape: .dumbbell),
        .init(name: "Bizepscurl Kurzhantel", muscle: .arms, shape: .dumbbell),
        .init(name: "Bizepscurl am Kabel", muscle: .arms, shape: .cable),
        .init(name: "Hammercurl", muscle: .arms, shape: .dumbbell),
        .init(name: "Trizepsdrücken am Kabel", muscle: .arms, shape: .cable),
        .init(name: "Dips", muscle: .arms, shape: .pullUp, mode: .reps),
        .init(name: "Plank", muscle: .core, shape: .mat, mode: .time),
        .init(name: "Crunch am Kabel", muscle: .core, shape: .cable),
        .init(name: "Beinheben", muscle: .core, shape: .pullUp, mode: .reps),
        .init(name: "Dead Bug", muscle: .core, shape: .mat, mode: .reps),
        .init(name: "Laufband", muscle: .cardio, shape: .treadmill, mode: .time),
        .init(name: "Fahrrad", muscle: .cardio, shape: .bike, mode: .time)
    ]
}
