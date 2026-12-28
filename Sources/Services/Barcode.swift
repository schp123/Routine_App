import Foundation

/// Verpackte Produkte aus Open Food Facts (offene Datenbank, ODbL). Verschickt wird nur die Barcode-Nummer.
enum Barcode {
    static func product(_ raw: String) async throws -> Food {
        let code = raw.filter { $0.isASCII && $0.isNumber }
        guard (8...14).contains(code.count) else { throw AppError("Ein Barcode hat 8 bis 14 Ziffern.") }
        let fields = "product_name_de,product_name,brands,nutriments,nova_group,serving_quantity,ingredients_text_de,ingredients_text,additives_tags"
        var r = URLRequest(url: URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=\(fields)")!, timeoutInterval: 20)
        r.setValue("Routine/1.0 (iOS; privat)", forHTTPHeaderField: "User-Agent")
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: r) } catch { throw AppError("Keine Verbindung zur Produktdatenbank. Prüfe dein Internet.") }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 || status == 404 else { throw AppError("Die Produktdatenbank ist gerade nicht erreichbar (\(status)). Versuch es später noch einmal.") }
        return try read(data, code)
    }

    static func read(_ data: Data, _ code: String) throws -> Food {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let p = root["product"] as? [String: Any] else {
            throw AppError("Dieses Produkt ist nicht in der Datenbank. Fotografiere es oder such nach einem ähnlichen Lebensmittel.")
        }
        let n = p["nutriments"] as? [String: Any] ?? [:]
        func num(_ x: Any?) -> Double? { (x as? NSNumber)?.doubleValue ?? (x as? String).flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) } }
        func per100(_ k: String) -> Double? { num(n[k + "_100g"]).flatMap { $0 >= 0 ? $0 : nil } }
        func text(_ k: String) -> String { (p[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let kcal = per100("energy-kcal") ?? per100("energy").map({ $0 / 4.184 }) else {
            throw AppError("Für dieses Produkt sind keine Nährwerte hinterlegt. Such nach einem ähnlichen Lebensmittel.")
        }
        var name = text("product_name_de").isEmpty ? text("product_name") : text("product_name_de")
        let brand = text("brands").split(separator: ",").first.map(String.init) ?? ""
        if name.isEmpty { name = brand.isEmpty ? "Produkt \(code)" : brand } else if !brand.isEmpty, !name.localizedCaseInsensitiveContains(brand) { name += " (\(brand))" }
        let serving = num(p["serving_quantity"]).flatMap { (5...1000).contains($0) ? $0 : nil }
        var f = Food(name: String(name.prefix(60)), grams: (serving ?? 100).rounded(), kcal: min(kcal, 900), protein: min(per100("proteins") ?? 0, 100),
                     carbs: min(per100("carbohydrates") ?? 0, 100), fat: min(per100("fat") ?? 0, 100))
        // Alles außer Energie steht in Gramm je 100 g.
        let map = ["fiber": "fiber", "sugar": "sugars", "satfat": "saturated-fat", "na": "sodium", "a": "vitamin-a", "b1": "vitamin-b1", "b2": "vitamin-b2", "b3": "vitamin-pp",
                   "b5": "pantothenic-acid", "b6": "vitamin-b6", "b7": "biotin", "b9": "vitamin-b9", "b12": "vitamin-b12", "c": "vitamin-c", "d": "vitamin-d", "e": "vitamin-e", "k": "vitamin-k",
                   "ca": "calcium", "mg": "magnesium", "ka": "potassium", "p": "phosphorus", "cl": "chloride", "fe": "iron", "zn": "zinc", "mn": "manganese", "cu": "copper", "se": "selenium", "i": "iodine", "caf": "caffeine"]
        var mic: [String: Double] = [:]
        for (id, key) in map { if let g = per100(key), let x = Nutrient.byID[id]?.convert(g, from: "g") { mic[id] = x } }
        if mic["na"] == nil, let salt = per100("salt") { mic["na"] = salt * 1000 / 2.5 }
        f.micros = mic; f.source = "off:" + code
        let additives = Set((p["additives_tags"] as? [String] ?? []).map { $0.replacingOccurrences(of: "en:", with: "") })
        let words = (text("ingredients_text_de") + " " + text("ingredients_text")).lowercased()
        f.nitrosamines = !additives.isDisjoint(with: ["e249", "e250", "e251", "e252"]) || words.contains("nitrit")
        f.acrolein = words.contains("frittiert") || name.lowercased().contains("chips")
        f.processed = num(p["nova_group"]).map { $0 >= 4 }
        if let added = per100("added-sugars") { f.addedSugar = added }
        else if words.count > 5 { f.addedSugar = ["zucker", "sirup", "honig", "dextrose", "sugar", "syrup", "glucose", "fruktose", "maltodextrin"].contains(where: words.contains) ? per100("sugars") : 0 }
        return f
    }
}
