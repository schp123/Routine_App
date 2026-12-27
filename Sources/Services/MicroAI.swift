import UIKit
import SwiftData

/// Mikronährstoffe je 100 g. Einmal ermittelte Werte werden je Lebensmittel gemerkt,
/// damit dasselbe Essen immer dieselben Werte bekommt und Anfragen gespart werden.
@MainActor
final class MicroAI: ObservableObject {
    static let shared = MicroAI()
    @Published private(set) var working = false
    @Published var error: String?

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
        guard !names.isEmpty, AIConfig.hasKey else { return }
        // Kleine Pakete, sonst sprengt die Antwort das kostenlose Minutenlimit.
        for start in stride(from: 0, to: min(names.count, 20), by: 5) {
            let part = Array(names[start..<min(start + 5, names.count)])
            do {
                for (n, v) in try await ask(part) { cache[key(n)] = v }
                try? JSONEncoder().encode(cache).write(to: file, options: [.atomic, .completeFileProtection])
                apply(meals, ctx)
            } catch { self.error = error.localizedDescription; return }
        }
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

    private struct Reply: Decodable { struct F: Decodable { var n: Int; var v: [String: Num?] }; var foods: [F] }

    private func ask(_ names: [String]) async throws -> [(String, [String: Double])] {
        let list = Nutrient.all.map { "\($0.id)=\($0.name) in \($0.unit)" }.joined(separator: ", ")
        let r = try await Groq.json(Reply.self, system: """
        Du bist eine Nährwertdatenbank und gibst typische Werte wieder, wie sie im Bundeslebensmittelschlüssel oder bei USDA FoodData Central stehen. Antworte nur mit kompaktem JSON.
        """, prompt: """
        Gib für jedes Lebensmittel die Nährstoffe je 100 g verzehrfertig an, so wie der Name es beschreibt (gekocht, gebraten, roh).
        \(names.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
        Schlüssel und Einheit: \(list)
        Format: {"foods":[{"n":1,"v":{"a":0,"b1":0.1}}]}
        Lass Nährstoffe weg, die praktisch nicht enthalten sind. Achte genau auf mg und µg. Kochsalz im üblichen Maß mitzählen, wenn das Gericht gesalzen ist.
        """, maxTokens: 4500)
        return r.foods.compactMap { f in
            guard names.indices.contains(f.n - 1) else { return nil }
            var out: [String: Double] = [:]
            for (id, raw) in f.v {
                guard let n = Nutrient.byID[id], let v = raw?.v, v > 0 else { continue }
                // Fängt verwechselte Einheiten ab: mehr als das 40-Fache des Tagesziels je 100 g gibt es praktisch nicht.
                let cap = (n.men ?? 0) * 40
                out[id] = cap > 0 ? min(v, cap) : min(v, n.unit == "g" ? 100 : 5000)
            }
            return out.isEmpty ? nil : (names[f.n - 1], out)
        }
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
