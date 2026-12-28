import UIKit
import SwiftData

/// Mikronährstoffe je 100 g. Einmal ermittelte Werte werden je Lebensmittel gemerkt,
/// damit dasselbe Essen immer dieselben Werte bekommt und Anfragen gespart werden.
@MainActor
final class MicroAI: ObservableObject {
    static let shared = MicroAI()
    @Published private(set) var working = false
    @Published var error: String?

    /// Vergebliche Versuche je Lebensmittel, damit nicht bei jedem Öffnen neu gefragt wird.
    private var tries: [String: Int] = [:]
    /// Während einer Anfrage kam etwas Neues dazu.
    private var again = false
    private var cache: [String: [String: Double]]
    private let file = URL.applicationSupportDirectory.appendingPathComponent("micros.json")

    private init() { cache = (try? JSONDecoder().decode([String: [String: Double]].self, from: Data(contentsOf: file))) ?? [:] }

    private func key(_ s: String) -> String { s.lowercased().trimmingCharacters(in: .whitespaces) }

    /// Ergänzt fehlende Werte in den neuesten Mahlzeiten.
    func enrich(_ ctx: ModelContext, days: Int = 7) async {
        guard !working else { again = true; return }
        let from = Date().adding(days: -days).startOfDay
        let meals = ((try? ctx.fetch(FetchDescriptor<Meal>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []).filter { $0.date >= from }
        let open = meals.flatMap(\.foods).filter { $0.validMicros == nil && $0.grams > 0 }
        guard !open.isEmpty else { return }
        working = true; error = nil
        defer {
            working = false
            if again { again = false; Task { await enrich(ctx, days: days) } }
        }
        apply(meals, ctx)
        var names: [String] = []
        for f in open where cache[key(f.name)] == nil && !names.contains(where: { key($0) == key(f.name) }) { names.append(f.name) }
        names = names.filter { tries[key($0), default: 0] < 2 }
        guard !names.isEmpty, AIConfig.hasKey else { return }
        // Kleine Pakete, sonst sprengt die Antwort das kostenlose Minutenlimit.
        var rest = Array(names.prefix(18)), size = 3
        while !rest.isEmpty {
            let part = Array(rest.prefix(size))
            rest.removeFirst(part.count)
            do {
                for (n, v) in try await ask(part) { cache[key(n)] = v }
                try? JSONEncoder().encode(cache).write(to: file, options: [.atomic, .completeFileProtection])
                apply(meals, ctx)
            } catch { self.error = error.localizedDescription; return }
            // Was in der Antwort fehlt, kommt am Ende noch einmal einzeln dran.
            for n in part where cache[key(n)] == nil {
                tries[key(n), default: 0] += 1
                if tries[key(n), default: 0] < 2 { rest.append(n) }
            }
            if rest.allSatisfy({ tries[key($0), default: 0] > 0 }) { size = 1 }
        }
        let missing = names.filter { cache[key($0)] == nil && tries[key($0), default: 0] > 1 }
        if !missing.isEmpty { error = "Keine Nährstoffe gefunden für: \(missing.joined(separator: ", ")). Ein einfacherer Name hilft meistens." }
    }

    func retry(_ ctx: ModelContext) async {
        tries = [:]
        await enrich(ctx)
    }

    private func apply(_ meals: [Meal], _ ctx: ModelContext) {
        var changed = false
        for m in meals {
            var foods = m.foods, hit = false
            for i in foods.indices where foods[i].validMicros == nil {
                if let v = cache[key(foods[i].name)] { foods[i].micros = v; foods[i].microName = foods[i].name; hit = true }
            }
            if hit { m.foods = foods; changed = true }
        }
        if changed { try? ctx.save() }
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
        func number(_ x: Any?) -> Double? {
            if let n = x as? NSNumber { return n.doubleValue }
            if let d = x as? [String: Any] { return number(d["amount"] ?? d["value"] ?? d["v"]) }
            guard let s = x as? String else { return nil }
            return s.replacingOccurrences(of: ",", with: ".").split(whereSeparator: { !$0.isNumber && $0 != "." }).first.flatMap { Double($0) }
        }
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
