import UIKit

struct ScannedProduct {
    var name: String
    var detail: String
    var kind: Kind
    var symbol: SymbolSpec
}

enum Recognize {
    private struct ProductReply: Decodable {
        var name: String?
        var detail: String?
        var category: String?
        var shape: String?
        var mark: String?
        var cap_color: String?
        var body_color: String?
        var label_color: String?
    }

    static func product(_ image: UIImage) async throws -> ScannedProduct {
        let r = try await Groq.json(ProductReply.self, system: """
        Du liest Verpackungen von Nahrungsergänzungsmitteln, Arzneimitteln und Kosmetik. Antworte nur mit JSON.
        Erfinde nichts: Was du nicht lesen kannst, bleibt ein leerer String.
        """, prompt: """
        Beschreibe das Hauptprodukt auf dem Foto als JSON:
        {
         "name": "kurzer Name vom Etikett mit Wirkstoff und Konzentration, ohne Werbetext, höchstens 24 Zeichen",
         "detail": "Produktart auf Deutsch, höchstens 14 Zeichen, z. B. Serum, Nachtcreme, Kapseln",
         "category": "supplement, medication (zugelassenes Arzneimittel) oder care (Kosmetik)",
         "shape": "tube | dropper | pump | jar | bottle | tub | sachet | stick",
         "mark": "Kürzel aus 1 bis 3 Zeichen, z. B. D3, Mg, C, Re, 50",
         "cap_color": "Farbe des Deckels als #RRGGBB",
         "body_color": "Farbe von Tube, Glas oder Dose als #RRGGBB",
         "label_color": "Farbe des Etiketts als #RRGGBB"
        }
        shape: dropper = Glasflasche mit Pipette, pump = Pumpspender, jar = flacher Cremetiegel, bottle = Kapsel- oder Tablettendose, tub = große Pulverdose, sachet = Beutel, stick = Stift.
        """, images: [image], maxSide: 1100)
        func hex(_ s: String?, _ fallback: String) -> String { s.flatMap { RGB(hex: $0) != nil ? $0 : nil } ?? fallback }
        let name = String((r.name ?? "").trimmingCharacters(in: .whitespaces).prefix(40))
        let mark = (r.mark ?? "").trimmingCharacters(in: .whitespaces)
        return ScannedProduct(
            name: name,
            detail: String((r.detail ?? "").prefix(20)),
            kind: r.category == "care" ? .care : r.category == "medication" ? .medication : .supplement,
            symbol: SymbolSpec(shape: PackShape(rawValue: r.shape ?? "") ?? .bottle,
                               mark: String((mark.isEmpty ? String(name.prefix(2)) : mark).prefix(3)),
                               cap: hex(r.cap_color, "#111111"), body: hex(r.body_color, "#FFFFFF"), label: hex(r.label_color, "#FFFFFF")))
    }

    private struct MealReply: Decodable {
        struct F: Decodable { var name: String; var grams: Num; var kcal: Num; var protein: Num; var carbs: Num; var fat: Num
            var nitrosamines: Flag?; var acrolein: Flag?; var added_sugar: Num?; var processed: Flag? }
        var foods: [F]
    }

    private static let mealRules = """
    JSON-Format: {"foods":[{"name":"deutscher Name","grams":Zahl,"kcal":Zahl,"protein":Zahl,"carbs":Zahl,"fat":Zahl,"nitrosamines":true/false,"acrolein":true/false,"added_sugar":Zahl,"processed":true/false}]}
    grams ist die geschätzte Menge auf dem Teller. kcal, protein, carbs und fat gelten je 100 g des zubereiteten Lebensmittels.
    nitrosamines: true nur bei gepökeltem oder geräuchertem Fleisch und Fisch, z. B. Speck, Salami, Schinken, Wiener, Kassler, Räucherfisch. Frisches Fleisch: false.
    acrolein: true nur bei stark erhitztem Fett oder deutlich verbrannten Stellen, z. B. Frittiertes, Pommes, Chips, scharf und dunkel Angebratenes. Gekocht, gedünstet, roh oder schonend gebraten: false.
    added_sugar: zugesetzter Zucker in g je 100 g, auch Honig und Sirup. Zucker, der von Natur aus in ganzem Obst, Gemüse oder Milch steckt, zählt nicht.
    processed: true bei hochverarbeiteten Fertigprodukten, sonst false.
    Führe Öl, Soße und Getränke mit Kalorien einzeln auf, wenn sie erkennbar sind. Ist kein Essen erkennbar: {"foods":[]}
    """

    /// words: was der Nutzer dazu gesagt oder geschrieben hat. Seine Angaben gehen vor der Schätzung vom Foto.
    static func meal(_ image: UIImage, words: String = "") async throws -> [Food] {
        let hint = words.isEmpty ? "" : "Der Nutzer sagt dazu: \"\(words)\"\nSeine Angaben zu Lebensmitteln, Mengen und Zubereitung haben Vorrang vor dem Foto.\n"
        return try await foods(prompt: "Welche Lebensmittel sind auf dem Foto und wie viel davon?\n" + hint + mealRules, images: [image])
    }

    static func meal(text: String) async throws -> [Food] {
        try await foods(prompt: "Der Nutzer hat gegessen: \"\(text)\"\nZerlege das in Lebensmittel. Genannte Mengen genau übernehmen, fehlende realistisch schätzen. Korrigiert er sich im Satz, zählt das Letztgenannte.\n" + mealRules, images: [])
    }

    private static func foods(prompt: String, images: [UIImage]) async throws -> [Food] {
        let r = try await Groq.json(MealReply.self, system: "Du schätzt Mahlzeiten nüchtern und realistisch. Antworte nur mit JSON.", prompt: prompt, images: images)
        let list = r.foods.map {
            Food(name: $0.name, grams: min(max($0.grams.v, 0), 3000).rounded(), kcal: min($0.kcal.v, 900),
                 protein: min($0.protein.v, 100), carbs: min($0.carbs.v, 100), fat: min($0.fat.v, 100),
                 nitrosamines: $0.nitrosamines?.v ?? false, acrolein: $0.acrolein?.v ?? false,
                 addedSugar: min($0.added_sugar?.v ?? 0, 100), processed: $0.processed?.v ?? false)
        }
        guard !list.isEmpty else { throw AppError("Darauf wurde kein Essen erkannt.") }
        return list
    }
}
