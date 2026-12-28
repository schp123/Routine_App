import Foundation

/// Lebensmittel aus dem Bundeslebensmittelschlüssel 4.0. Alle Werte je 100 g.
struct BLSFood: Identifiable {
    let code: String
    let name: String
    let kcal: Double, protein: Double, carbs: Double, fat: Double
    let micros: [String: Double]
    var id: String { code }

    func food(grams: Double = 100) -> Food {
        var f = Food(name: name, grams: grams, kcal: kcal, protein: protein, carbs: carbs, fat: fat)
        f.micros = micros; f.microName = name; f.source = "wahl:" + code
        let n = name.lowercased()
        if ["speck", "salami", "schinken", "gepökelt", "geräuchert", "wiener", "bockwurst", "kassler", "mettwurst", "fleischwurst"].contains(where: n.contains) { f.nitrosamines = true }
        if ["frittiert", "pommes", "chips"].contains(where: n.contains) { f.acrolein = true }
        return f
    }
}

/// Deutsche Nährstoffdatenbank des Max Rubner-Instituts, CC BY 4.0, liegt in der App und braucht kein Internet.
final class BLS: @unchecked Sendable {
    /// Selen, Cholin und Koffein stehen nicht im BLS.
    static let missing = ["se", "chol", "caf"]
    private static let loading = Task.detached(priority: .userInitiated) { BLS() }
    static func ready() async -> BLS { await loading.value }

    private struct Row { let code: String; let name: String; let norm: String; let values: Substring; let weight: Float }
    private var rows: [Row] = []
    private var keys: [String] = []
    private var index: [UInt32: [Int32]] = [:]
    private var byCode: [String: Int] = [:]

    private init() {
        guard let url = Bundle.main.url(forResource: "bls", withExtension: "tsv"), let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        var lines = text.split(separator: "\n")[...]
        keys = lines.removeFirst().split(separator: "\t").dropFirst(2).map(String.init)
        var raw: [(String, String, String, Substring, Set<UInt32>)] = []
        raw.reserveCapacity(lines.count)
        for l in lines {
            let p = l.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard p.count == 3 else { continue }
            let name = String(p[1]), n = Self.norm(name), t = Self.trigrams(n)
            for g in t { index[g, default: []].append(Int32(raw.count)) }
            raw.append((String(p[0]), name, n, p[2], t))
        }
        let total = Float(raw.count)
        rows = raw.map { r in Row(code: r.0, name: r.1, norm: r.2, values: r.3, weight: r.4.reduce(0) { $0 + log(total / Float(index[$1]!.count)) }) }
        for (i, r) in rows.enumerated() { byCode[r.code] = i }
    }

    var count: Int { rows.count }

    static func norm(_ s: String) -> String {
        let f = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "de_DE")).lowercased().replacingOccurrences(of: "ß", with: "ss")
        return f.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: " ")
    }

    private static func trigrams(_ norm: String) -> Set<UInt32> {
        var out: Set<UInt32> = []
        for w in norm.split(separator: " ") {
            let b = [32] + w.utf8.map(UInt32.init) + [32]
            for i in 0..<(b.count - 2) { out.insert(b[i] << 16 | b[i + 1] << 8 | b[i + 2]) }
        }
        return out
    }

    /// Alltagswörter, die im BLS anders heißen.
    private static let alias: [String: String] = [
        "brokkoli": "broccoli", "nudeln": "teigwaren eifrei", "nudel": "teigwaren eifrei", "pasta": "teigwaren eifrei", "spaghetti": "teigwaren eifrei", "penne": "teigwaren eifrei",
        "haferflocken": "hafer flocken", "ei": "huhnerei", "eier": "huhnerei", "spiegelei": "huhnerei gebraten", "magerquark": "speisequark magerstufe",
        "quark": "speisequark", "mandeln": "mandel suss", "walnusse": "walnuss", "cola": "colagetrank koffeinhaltig", "toast": "weizentoastbrot", "toastbrot": "weizentoastbrot",
        "putenbrust": "truthahn brust", "pute": "truthahn", "susskartoffel": "susskartoffeln", "linsen": "linse", "kaffee": "kaffee getrank", "erdnusse": "erdnuss", "whey": "molkenprotein"]

    func search(_ query: String, limit: Int = 30) -> [BLSFood] { hits(query, limit).map { food($0.0) } }

    private func hits(_ query: String, _ limit: Int) -> [(Int, Float)] {
        let plain = Self.norm(query)
        let q = plain.split(separator: " ").map { Self.alias[String($0)] ?? String($0) }.joined(separator: " ")
        guard q.count > 1, !rows.isEmpty, let first = q.split(separator: " ").first.map(String.init) else { return [] }
        let total = Float(rows.count)
        var score = [Float](repeating: 0, count: rows.count), want: Float = 0
        for g in Self.trigrams(q) {
            guard let list = index[g] else { want += log(total); continue }
            let w = log(total / Float(list.count))
            want += w
            for i in list { score[Int(i)] += w }
        }
        guard want > 0 else { return [] }
        var out: [(Int, Float)] = []
        for i in rows.indices where score[i] > want * 0.25 {
            let r = rows[i]
            var v = score[i] / want * 0.7 + score[i] / max(r.weight, 1) * 0.3
            if r.norm.hasPrefix(first) { v += r.norm.count == first.count || r.norm.dropFirst(first.count).first == " " ? 0.12 : 0.06 }
            if r.norm == q || r.norm == q + " roh" { v += 0.3 }
            out.append((i, v))
        }
        return Array(out.sorted { $0.1 > $1.1 }.prefix(limit))
    }

    /// Nur eindeutige Treffer, für den Fall ohne KI.
    func exact(_ name: String) -> BLSFood? {
        let q = Self.norm(name)
        return search(name, limit: 6).first { let n = Self.norm($0.name); return n == q || n == q + " roh" }
    }

    func food(code: String) -> BLSFood? { byCode[code].map(food) }

    private func food(_ i: Int) -> BLSFood {
        let r = rows[i]
        var v: [String: Double] = [:]
        for (k, x) in zip(keys, r.values.split(separator: "\t", omittingEmptySubsequences: false)) { if let d = Double(x), d > 0 { v[k] = d } }
        func take(_ k: String) -> Double { v.removeValue(forKey: k) ?? 0 }
        let kcal = take("kcal"), protein = take("protein"), carbs = take("carbs"), fat = take("fat")
        return BLSFood(code: r.code, name: r.name, kcal: kcal, protein: protein, carbs: carbs, fat: fat, micros: v)
    }
}
