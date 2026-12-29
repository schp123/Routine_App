import Foundation
import SwiftData

enum Slot: String, CaseIterable, Identifiable, Codable {
    case morning, day, evening
    var id: String { rawValue }
    var title: String {
        switch self {
        case .morning: "Morgens"
        case .day: "Tagsüber"
        case .evening: "Abends"
        }
    }
}

enum Kind: String, CaseIterable, Identifiable, Codable {
    case supplement, medication, care, training, meal, mirrorPhoto
    var id: String { rawValue }
    var title: String {
        switch self {
        case .supplement: "NEM"
        case .medication: "Medikament"
        case .care: "Pflege"
        case .training: "Training"
        case .meal: "Mahlzeit"
        case .mirrorPhoto: "Spiegelfoto"
        }
    }
}

enum PackShape: String, CaseIterable, Identifiable, Codable {
    case tube, dropper, pump, jar, bottle, tub, sachet, stick
    var id: String { rawValue }
    var title: String {
        switch self {
        case .tube: "Tube"
        case .dropper: "Pipette"
        case .pump: "Spender"
        case .jar: "Tiegel"
        case .bottle: "Dose"
        case .tub: "Pulverdose"
        case .sachet: "Beutel"
        case .stick: "Stift"
        }
    }
}

/// Ein Eintrag der Routine: Produkt, Training, Mahlzeit oder Foto.
@Model
final class Item {
    var id: String = UUID().uuidString
    var name: String = ""
    var detail: String = ""
    var kindRaw: String = Kind.supplement.rawValue
    var slotsRaw: String = Slot.morning.rawValue
    /// Wochentage nach Calendar (1 = Sonntag). Leer = täglich.
    var weekdaysRaw: String = ""
    var shapeRaw: String = PackShape.bottle.rawValue
    var mark: String = ""
    var capHex: String = "#111111"
    var bodyHex: String = "#FFFFFF"
    var labelHex: String = "#FFFFFF"
    /// Nicht mehr benutzt, bleibt nur, damit bestehende Datenbanken unverändert passen.
    var trackFace: Bool = false
    var startDate: Date = Date()
    var endDate: Date?
    var photoFile: String?
    var order: Int = 0
    /// Nährstoffe pro Einnahme (nur NEMs), als JSON
    var microsData: Data?
    var micros: [String: Double] {
        get { microsData.flatMap { try? JSONDecoder().decode([String: Double].self, from: $0) } ?? [:] }
        set { microsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    // Vorrat (NEMs und Medikamente). nil = wird nicht gezählt.
    var packSize: Double?
    /// Bestand zum Zeitpunkt stockDate
    var stockLeft: Double?
    var stockDate: Date?
    /// Kapseln, Tabletten oder Gramm pro Einnahme
    var perDose: Double?

    init(name: String, detail: String = "", kind: Kind, slots: [Slot], weekdays: [Int] = [], start: Date = .now, order: Int = 0) {
        self.name = name
        self.detail = detail
        self.kindRaw = kind.rawValue
        self.startDate = start.startOfDay
        self.order = order
        self.slots = slots
        self.weekdays = weekdays
    }

    var kind: Kind {
        get { Kind(rawValue: kindRaw) ?? .supplement }
        set { kindRaw = newValue.rawValue }
    }
    var shape: PackShape {
        get { PackShape(rawValue: shapeRaw) ?? .bottle }
        set { shapeRaw = newValue.rawValue }
    }
    var slots: [Slot] {
        get { slotsRaw.split(separator: ",").compactMap { Slot(rawValue: String($0)) } }
        set { slotsRaw = Slot.allCases.filter { newValue.contains($0) }.map(\.rawValue).joined(separator: ",") }
    }
    var weekdays: [Int] {
        get { weekdaysRaw.split(separator: ",").compactMap { Int($0) } }
        set { weekdaysRaw = newValue.sorted().map(String.init).joined(separator: ",") }
    }
    var symbol: SymbolSpec {
        get { SymbolSpec(shape: shape, mark: mark, cap: capHex, body: bodyHex, label: labelHex) }
        set { shape = newValue.shape; mark = newValue.mark; capHex = newValue.cap; bodyHex = newValue.body; labelHex = newValue.label }
    }

    func isDue(on day: Date) -> Bool {
        let d = day.startOfDay
        if d < startDate.startOfDay { return false }
        if let end = endDate, d >= end.startOfDay { return false }
        let w = weekdays
        return w.isEmpty || w.contains(Calendar.app.component(.weekday, from: d))
    }
}

@Model
final class Check {
    var id: String = UUID().uuidString
    var itemID: String = ""
    var slotRaw: String = ""
    var day: String = ""
    var at: Date = Date()

    init(itemID: String, slot: Slot, day: Date) {
        self.itemID = itemID
        self.slotRaw = slot.rawValue
        self.day = day.dayKey
    }
}

struct Food: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var grams: Double
    var kcal: Double     // je 100 g
    var protein: Double
    var carbs: Double
    var fat: Double
    // Merkmale für die Ampel, nil = nicht bewertet
    var nitrosamines: Bool?
    var acrolein: Bool?
    var addedSugar: Double?   // je 100 g
    var processed: Bool?
    /// Mikronährstoffe je 100 g, Schlüssel siehe Nutrient.id
    var micros: [String: Double]?
    /// Für welchen Namen die Werte gelten. Wird das Lebensmittel umbenannt, werden sie neu ermittelt.
    var microName: String?
    /// Woher die Werte stammen: „bls:“ automatisch zugeordnet, „wahl:“ selbst gewählt, „off:“ Barcode, „ki“ geschätzt.
    var source: String?
    var validMicros: [String: Double]? { microName == name ? micros : nil }
    /// Vom Nutzer gezielt hinzugefügt, bleibt bei einer neuen KI-Auswertung stehen.
    var picked: Bool { source?.hasPrefix("wahl:") == true || source?.hasPrefix("off:") == true }
    var blsCode: String? { source.flatMap { $0.hasPrefix("bls:") ? String($0.dropFirst(4)) : $0.hasPrefix("wahl:") ? String($0.dropFirst(5)) : nil } }

    enum CodingKeys: String, CodingKey { case name, grams, kcal, protein, carbs, fat, nitrosamines, acrolein, addedSugar, processed, micros, microName, source }
}

struct Macros: Equatable {
    var kcal = 0.0, protein = 0.0, carbs = 0.0, fat = 0.0
    init() {}
    init(_ foods: [Food]) {
        for f in foods {
            let k = f.grams / 100
            kcal += f.kcal * k; protein += f.protein * k; carbs += f.carbs * k; fat += f.fat * k
        }
    }
    static func + (a: Macros, b: Macros) -> Macros {
        var m = Macros()
        m.kcal = a.kcal + b.kcal; m.protein = a.protein + b.protein
        m.carbs = a.carbs + b.carbs; m.fat = a.fat + b.fat
        return m
    }
}

@Model
final class Meal {
    var id: String = UUID().uuidString
    var date: Date = Date()
    var title: String = ""
    var photoFile: String?
    var foodsData: Data = Data()
    var favorite: Bool = false

    init(date: Date, title: String, photoFile: String?, foods: [Food]) {
        self.date = date
        self.title = title
        self.photoFile = photoFile
        self.foods = foods
    }
    var foods: [Food] {
        get { (try? JSONDecoder().decode([Food].self, from: foodsData)) ?? [] }
        set { foodsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
}

/// „face“ gibt es nur noch für Fotos aus älteren Versionen (löschbar in den Einstellungen).
enum ShotKind: String { case face, mirror }

@Model
final class Shot {
    var id: String = UUID().uuidString
    var date: Date = Date()
    var kindRaw: String = ShotKind.face.rawValue
    var file: String = ""

    init(date: Date, kind: ShotKind, file: String) {
        self.date = date
        self.kindRaw = kind.rawValue
        self.file = file
    }
}

@Model
final class Weight {
    var id: String = UUID().uuidString
    var date: Date = Date()
    var kg: Double = 0
    var fat: Double?
    /// true = aus Apple Health, false = von Hand
    var fromHealth: Bool = false

    init(id: String = UUID().uuidString, date: Date, kg: Double, fat: Double? = nil, fromHealth: Bool) {
        self.id = id
        self.date = date
        self.kg = kg
        self.fat = fat
        self.fromHealth = fromHealth
    }
}

/// Nicht mehr benutzt, bleibt nur, damit bestehende Datenbanken unverändert passen.
@Model
final class Review {
    var id: String = UUID().uuidString
    var date: Date = Date()
    var itemID: String = ""
    var beforeID: String = ""
    var afterID: String = ""
    var payload: Data = Data()

    init() {}
}
