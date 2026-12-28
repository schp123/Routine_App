import UIKit
import SwiftData

/// Nährstoffe je 100 g: zuerst aus dem Bundeslebensmittelschlüssel, nur im Notfall geschätzt.
/// Ergebnisse werden je Lebensmittel gemerkt, damit dasselbe Essen dieselben Werte bekommt und Anfragen gespart werden.
@MainActor
final class MicroAI: ObservableObject {
    static let shared = MicroAI()
    @Published private(set) var working = false
    @Published var error: String?

    /// Ergebnis je Lebensmittel: Treffer in der Datenbank oder Schätzung.
    private struct Known: Codable { var code: String?; var micros: [String: Double] }
    /// Vergebliche Versuche je Lebensmittel, damit nicht bei jedem Öffnen neu gefragt wird.
    private var tries: [String: Int] = [:]
    /// Während einer Anfrage kam etwas Neues dazu.
    private var again = false
    private var cache: [String: Known]
    private let file = URL.applicationSupportDirectory.appendingPathComponent("known-foods.json")

    private init() { cache = (try? JSONDecoder().decode([String: Known].self, from: Data(contentsOf: file))) ?? [:] }

    private func key(_ s: String) -> String { s.lowercased().trimmingCharacters(in: .whitespaces) }
    private func remember() { try? JSONEncoder().encode(cache).write(to: file, options: [.atomic, .completeFileProtection]) }

    /// Fehlt noch, oder stammt aus der Zeit vor der Datenbank.
    private func isOpen(_ f: Food) -> Bool { f.grams > 0 && !f.name.isEmpty && (f.validMicros == nil || f.source == nil) }

    /// Ergänzt fehlende Werte in den neuesten Mahlzeiten.
    func enrich(_ ctx: ModelContext, days: Int = 7) async {
        guard !working else { again = true; return }
        let from = Date().adding(days: -days).startOfDay
        let meals = ((try? ctx.fetch(FetchDescriptor<Meal>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []).filter { $0.date >= from }
        let open = meals.flatMap(\.foods).filter(isOpen)
        guard !open.isEmpty else { return }
        working = true; error = nil
        defer {
            working = false
            if again { again = false; Task { await enrich(ctx, days: days) } }
        }
        do { try await learn(open) { self.apply(meals, ctx) } } catch { self.error = error.localizedDescription }
        apply(meals, ctx)
        let gone = Set(open.map(\.name).filter { cache[key($0)] == nil && tries[key($0), default: 0] > 1 })
        if error == nil, !gone.isEmpty { error = "Keine Nährstoffe gefunden für: \(gone.sorted().joined(separator: ", ")). Ein einfacherer Name hilft meistens." }
    }

    func retry(_ ctx: ModelContext) async {
        tries = [:]
        await enrich(ctx)
    }

    /// Ersetzt frisch geschätzte Kalorien und Nährstoffe durch Datenbankwerte, wo es einen passenden Eintrag gibt.
    func grounded(_ foods: [Food]) async -> [Food] {
        try? await learn(foods.filter(isOpen)) {}
        let db = await BLS.ready()
        return foods.map { f in
            guard isOpen(f), let k = cache[key(f.name)] else { return f }
            var f = fill(f, k)
            if let hit = k.code.flatMap(db.food(code:)), plausible(hit, f) { f.kcal = hit.kcal; f.protein = hit.protein; f.carbs = hit.carbs; f.fat = hit.fat }
            return f
        }
    }

    /// Schutz vor Verwechslungen wie „trocken“ statt „gekocht“.
    private func plausible(_ hit: BLSFood, _ f: Food) -> Bool {
        f.kcal <= 0 || abs(hit.kcal - f.kcal) < 60 || (hit.kcal < f.kcal * 1.8 && hit.kcal > f.kcal / 1.8)
    }

    private func fill(_ food: Food, _ k: Known) -> Food {
        var f = food
        // Angaben von der Packung gehen vor.
        let label = f.source?.hasPrefix("off:") == true ? f.micros ?? [:] : [:]
        f.micros = k.micros.merging(label) { _, l in l }
        f.microName = f.name
        if label.isEmpty { f.source = k.code.map { "bls:" + $0 } ?? "ki" }
        return f
    }

    private func apply(_ meals: [Meal], _ ctx: ModelContext) {
        var changed = false
        for m in meals {
            var foods = m.foods, hit = false
            for i in foods.indices where isOpen(foods[i]) {
                if let k = cache[key(foods[i].name)] { foods[i] = fill(foods[i], k); hit = true }
            }
            if hit { m.foods = foods; changed = true }
        }
        if changed { try? ctx.save() }
    }

    // MARK: Zuordnen

    private func learn(_ list: [Food], step: () -> Void) async throws {
        let db = await BLS.ready()
        var open: [Food] = []
        for f in list where cache[key(f.name)] == nil && tries[key(f.name), default: 0] < 2 && !open.contains(where: { key($0.name) == key(f.name) }) {
            if !AIConfig.hasKey {
                if let hit = db.exact(f.name) { cache[key(f.name)] = Known(code: hit.code, micros: hit.micros) }
            } else { open.append(f) }
        }
        defer { remember() }
        guard !open.isEmpty else { step(); return }
        open = Array(open.prefix(20))
        var guess: [String] = []
        // 1. Die KI wählt nur den passenden Eintrag aus der Datenbank aus.
        for start in stride(from: 0, to: open.count, by: 5) {
            let part = Array(open[start..<min(start + 5, open.count)])
            let options = part.map { db.search($0.name, limit: 9) }
            let picks = try await choose(part, options)
            for (i, f) in part.enumerated() {
                if let p = picks[i], options[i].indices.contains(p.index), plausible(options[i][p.index], f) {
                    let hit = options[i][p.index]
                    cache[key(f.name)] = Known(code: hit.code, micros: hit.micros.merging(p.extra) { a, _ in a })
                } else { guess.append(f.name) }
            }
            step()
        }
        // 2. Nur was dort fehlt, wird geschätzt.
        var size = 3
        while !guess.isEmpty {
            let part = Array(guess.prefix(size))
            guess.removeFirst(part.count)
            for (n, v) in try await ask(part) { cache[key(n)] = Known(code: nil, micros: v) }
            step()
            for n in part where cache[key(n)] == nil {
                tries[key(n), default: 0] += 1
                if tries[key(n), default: 0] < 2 { guess.append(n) }
            }
            if guess.allSatisfy({ tries[key($0), default: 0] > 0 }) { size = 1 }
        }
    }

    private func choose(_ foods: [Food], _ options: [[BLSFood]]) async throws -> [Int: (index: Int, extra: [String: Double])] {
        let list = foods.enumerated().map { i, f in
            "\(i + 1). \(f.name) (etwa \(Int(f.kcal)) kcal)\n" + options[i].enumerated().map { "   \($0.offset + 1) = \($0.element.name), \(Int($0.element.kcal)) kcal" }.joined(separator: "\n")
        }.joined(separator: "\n")
        return try await Groq.parsed(system: "Du ordnest Lebensmittel Einträgen einer Nährwertdatenbank zu. Antworte nur mit kompaktem JSON.", prompt: """
        Wähle zu jedem Lebensmittel den Eintrag, der in Art und Zubereitung am besten passt. Passt keiner wirklich, nimm 0.
        \(list)
        Schätze dazu je 100 g: se = Selen in µg, chol = Cholin in mg, caf = Koffein in mg.
        Format: {"foods":[{"n":1,"k":2,"se":10,"chol":20,"caf":0}]}
        """, maxTokens: 1800) { Self.picks($0, count: foods.count) }
    }

    nonisolated static func picks(_ data: Data, count: Int) -> [Int: (index: Int, extra: [String: Double])]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let list = (root["foods"] ?? root.values.first { $0 is [Any] }) as? [Any] else { return nil }
        var out: [Int: (index: Int, extra: [String: Double])] = [:]
        for (pos, x) in list.enumerated() {
            guard let e = x as? [String: Any], let k = number(e["k"]) else { continue }
            let i = number(e["n"]).map { Int(max(0, min($0, 99))) - 1 } ?? pos
            guard (0..<count).contains(i), k >= 1, k < 100 else { continue }
            var extra: [String: Double] = [:]
            for (id, cap) in [("se", 2000.0), ("chol", 1500), ("caf", 5000)] { if let v = number(e[id]), v > 0 { extra[id] = min(v, cap) } }
            out[i] = (Int(k) - 1, extra)
        }
        return out
    }

    nonisolated private static func number(_ x: Any?) -> Double? {
        if let n = x as? NSNumber { return n.doubleValue }
        if let d = x as? [String: Any] { return number(d["amount"] ?? d["value"] ?? d["v"]) }
        guard let s = x as? String else { return nil }
        return s.replacingOccurrences(of: ",", with: ".").split(whereSeparator: { !$0.isNumber && $0 != "." }).first.flatMap { Double($0) }
    }

    private func ask(_ names: [String]) async throws -> [(String, [String: Double])] {
        let list = Nutrient.all.map { "\($0.id)=\($0.name) in \($0.unit)" }.joined(separator: ", ")
        return try await Groq.parsed(system: """
        Du bist eine Nährwertdatenbank und gibst typische Werte wieder, wie sie im Bundeslebensmittelschlüssel oder bei USDA FoodData Central stehen. Antworte nur mit kompaktem JSON.
        """, prompt: """
        Gib für jedes Lebensmittel die Nährstoffe je 100 g verzehrfertig an, so wie der Name es beschreibt (gekocht, gebraten, roh).
        \(names.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
        Schlüssel und Einheit: \(list)
        Format: {"foods":[{"n":1,"v":{"a":0,"b1":0.1}}]}
        Lass Nährstoffe weg, die praktisch nicht enthalten sind. Achte genau auf mg und µg. Kochsalz im üblichen Maß mitzählen, wenn das Gericht gesalzen ist.
        Jeder Wert ist eine reine Zahl ohne Einheit und ohne Zeichen wie „<“. Keine weiteren Texte.
        """, maxTokens: 2500) { Self.read($0, names) }
    }

    /// Liest die Antwort so nachsichtig wie möglich. Ein unbrauchbarer Wert kostet nur diesen einen Wert.
    nonisolated static func read(_ data: Data, _ names: [String]) -> [(String, [String: Double])]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var entries: [[String: Any]] = []
        if let a = (root["foods"] ?? root.values.first { $0 is [Any] }) as? [Any] { entries = a.compactMap { $0 as? [String: Any] } }
        else if let d = root["foods"] as? [String: Any] { entries = d.compactMap { k, v in (v as? [String: Any]).map { ["n": k, "v": $0["v"] ?? $0] } } }
        else if root["v"] is [String: Any] { entries = [root] }
        guard !entries.isEmpty else { return nil }
        var out: [(String, [String: Double])] = []
        for (pos, e) in entries.enumerated() {
            let i = number(e["n"]).map { Int(max(-1, min($0, 1000))) - 1 } ?? pos
            guard names.indices.contains(i) else { continue }
            var values: [String: Double] = [:]
            for (id, raw) in (e["v"] ?? e["nutrients"]) as? [String: Any] ?? e {
                guard let n = Nutrient.byID[id.lowercased()], let v = number(raw), v > 0 else { continue }
                // Fängt verwechselte Einheiten ab: mehr als das 40-Fache des Tagesziels je 100 g gibt es praktisch nicht.
                let cap = (n.men ?? 0) * 40
                values[n.id] = cap > 0 ? min(v, cap) : min(v, n.unit == "g" ? 100 : 5000)
            }
            if !values.isEmpty { out.append((names[i], values)) }
        }
        return out.isEmpty ? nil : out
    }

    /// Prüft das Auslesen mit typischen Ausreißern. Läuft nur im Simulator-Test.
    nonisolated static func selfTest() {
        let two = ["Skyr", "Banane"]
        let cases: [(String, String, (([(String, [String: Double])]?) -> Bool))] = [
            ("sauber", #"{"foods":[{"n":1,"v":{"ca":150,"zn":0.5}},{"n":2,"v":{"ka":360}}]}"#, { $0?.count == 2 && $0?[0].1["ca"] == 150 }),
            ("Textwerte", #"{"foods":[{"n":"1","v":{"ca":"150 mg","zn":"<0,5","fe":"Spuren","b12":null}}]}"#, { $0?.first?.1 == ["ca": 150, "zn": 0.5] }),
            ("verschachtelt", #"{"foods":[{"n":2,"v":{"ka":{"amount":360,"unit":"mg"}}}]}"#, { $0?.first?.0 == "Banane" && $0?.first?.1["ka"] == 360 }),
            ("ohne Hülle", #"{"foods":[{"ca":150},{"ka":360}]}"#, { $0?.count == 2 && $0?[1].0 == "Banane" }),
            ("als Objekt", #"{"foods":{"1":{"v":{"ca":150}}}}"#, { $0?.first?.0 == "Skyr" }),
            ("falsche Nummer", #"{"foods":[{"n":9,"v":{"ca":150}}]}"#, { $0 == nil }),
            ("abgeschnitten", #"{"foods":[{"n":1,"v":{"ca":1"#, { $0 == nil })]
        let p = picks(Data(#"{"foods":[{"n":1,"k":2,"se":"10 µg"},{"n":2,"k":0}]}"#.utf8), count: 2)
        print("SELBSTTEST Auswahl: \(p?[0]?.index == 1 && p?[0]?.extra["se"] == 10 && p?[1] == nil ? "ok" : "FEHLER")")
        Task {
            let t = Date(), db = await BLS.ready()
            print("SELBSTTEST BLS: \(db.count) Einträge, \(Int(Date().timeIntervalSince(t) * 1000)) ms")
            for q in ["Haferflocken", "Ei, gekocht", "Nudeln, gekocht", "Brokkoli, gedünstet", "Banane"] { print("SELBSTTEST Suche \(q): \(db.search(q, limit: 2).map { "\($0.name) \(Int($0.kcal))" })") }
            let b = db.exact("Banane")
            print("SELBSTTEST Banane: \(b?.name ?? "fehlt") ka=\(b?.micros["ka"] ?? 0) b6=\(b?.micros["b6"] ?? 0)")
        }
        let off = #"{"product":{"product_name_de":"Knusper","brands":"Muster,X","nutriments":{"energy-kcal_100g":450,"proteins_100g":"8","carbohydrates_100g":64,"fat_100g":16,"sugars_100g":24,"salt_100g":0.5,"iron_100g":0.007},"nova_group":4,"serving_quantity":"40","ingredients_text_de":"Hafer, Zucker","additives_tags":["en:e250"]}}"#
        let f = try? Barcode.read(Data(off.utf8), "4000000000000")
        print("SELBSTTEST Barcode: \(f?.name == "Knusper (Muster)" && f?.grams == 40 && f?.addedSugar == 24 && f?.nitrosamines == true && f?.micros?["na"] == 200 && abs((f?.micros?["fe"] ?? 0) - 7) < 0.001 ? "ok" : "FEHLER \(String(describing: f))")")
        for (name, json, ok) in cases { print("SELBSTTEST \(name): \(ok(read(Data(json.utf8), two)) ? "ok" : "FEHLER")") }
    }

    // MARK: Etikett von NEMs

    private struct LabelReply: Decodable {
        struct E: Decodable { var id: String; var amount: Num; var unit: String }
        var nutrients: [E]
        var basis: String?
    }

    /// Liest die Nährwerttabelle eines NEM. Umgerechnet wird hier im Code, nicht von der KI.
    static func label(_ image: UIImage, serving: String) async throws -> (values: [String: Double], basis: String) {
        let ids = Nutrient.all.map { "\($0.id)=\($0.name)" }.joined(separator: ", ")
        let r = try await Groq.json(LabelReply.self, system: "Du liest Nährwerttabellen auf Nahrungsergänzungsmitteln exakt ab. Erfinde nichts. Antworte nur mit JSON.", prompt: """
        Lies die Tabelle auf dem Foto. Der Nutzer nimmt pro Einnahme: \(serving.isEmpty ? "eine Portion laut Etikett" : serving).
        Rechne die Mengen auf genau eine Einnahme um, falls die Tabelle sich auf eine andere Menge bezieht.
        {"basis":"worauf sich deine Werte beziehen, z. B. 1 Kapsel","nutrients":[{"id":"zn","amount":15,"unit":"mg"}]}
        id nur aus: \(ids)
        unit genau wie auf dem Etikett (mg, µg, g, IE). Bei Mineralstoffen zählt die reine Menge, nicht die Verbindung: „Magnesiumcitrat 1000 mg, davon Magnesium 150 mg“ ist 150.
        Bei Fischöl nur EPA und DHA zusammen unter epadha, nicht die Ölmenge. Unleserliches weglassen. Keine Tabelle erkennbar: {"nutrients":[]}
        """, images: [image], maxSide: 1400)
        var out: [String: Double] = [:]
        for e in r.nutrients { if let n = Nutrient.byID[e.id], let v = n.convert(e.amount.v, from: e.unit), v > 0 { out[e.id, default: 0] += v } }
        guard !out.isEmpty else { throw AppError("Darauf war keine Nährwerttabelle lesbar. Fotografiere die Rückseite nah und ohne Spiegelung.") }
        return (out, r.basis ?? "")
    }
}
