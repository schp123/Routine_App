import Foundation
import SwiftData

@Model
final class LabValue {
    var id: String = UUID().uuidString
    var date: Date = Date()
    /// Marker.id
    var marker: String = ""
    /// In der Grundeinheit des Markers
    var value: Double = 0
    /// Referenzbereich des Labors, falls angegeben
    var low: Double?
    var high: Double?

    init(date: Date, marker: String, value: Double, low: Double?, high: Double?) {
        self.date = date; self.marker = marker; self.value = value; self.low = low; self.high = high
    }
}

/// Ein Blutwert mit üblichen Einheiten und typischem Bereich für Erwachsene.
/// Bereiche: Zentrallabore der Unikliniken Bonn (2026) und Hannover (MHH), Vitamin D nach RKI/IOM. Vorrang hat immer der Bereich des eigenen Labors.
struct Marker: Identifiable {
    typealias Span = (low: Double?, high: Double?)
    let id: String
    let name: String
    let unit: String
    let words: [String]
    var not: [String] = []
    let men: Span
    var women: Span? = nil
    /// Andere Einheiten mit Faktor in die Grundeinheit
    var others: [String: Double] = [:]
    /// Passender Stoff im NEM-Check
    var substance: String? = nil
    var hint: String = ""

    func span(_ p: Profile) -> Span { p.sex == .female ? women ?? men : men }
    var units: [String] { [unit] + others.keys.sorted() }
    func factor(_ u: String) -> Double? { u == unit ? 1 : others[u] }
    func text(_ v: Double) -> String { "\(number(v)) \(unit)" }
    func number(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...(v < 10 ? 2 : v < 100 ? 1 : 0))).locale(Fmt.de)) }

    static let all: [Marker] = [
        .init(id: "ferritin", name: "Ferritin", unit: "µg/l", words: ["ferritin"], men: (30, 400), women: (13, 150), others: ["ng/ml": 1], substance: "fe", hint: "Zeigt den Eisenspeicher. Bei Entzündungen kann der Wert täuschend hoch sein, dann hilft CRP bei der Einordnung."),
        .init(id: "vitd", name: "Vitamin D (25-OH)", unit: "nmol/l", words: ["25-oh", "25(oh)", "25 oh", "vitamin d", "vit. d", "calcidiol"], not: ["1,25", "1.25"], men: (50, 125), others: ["ng/ml": 2.5, "µg/l": 2.5], substance: "d", hint: "Unter 30 gilt als Mangel, ab 50 als ausreichend, über 125 als mögliche Überversorgung. Im Winter ist der Wert meist niedriger."),
        .init(id: "b12", name: "Vitamin B12", unit: "ng/l", words: ["vitamin b12", "vit. b12", "b12", "cobalamin"], not: ["holo", "aktiv"], men: (200, 1000), others: ["pg/ml": 1, "pmol/l": 1.355], substance: "b12", hint: "Holo-TC zeigt einen beginnenden Mangel früher an."),
        .init(id: "holotc", name: "Holo-TC (aktives B12)", unit: "pmol/l", words: ["holotranscobalamin", "holo-tc", "holo tc", "holotc", "aktives b12", "aktives vitamin b12"], men: (35, 150), substance: "b12"),
        .init(id: "folat", name: "Folsäure", unit: "µg/l", words: ["folsäure", "folat"], men: (4.5, 32.2), women: (4.8, 37.3), others: ["ng/ml": 1, "nmol/l": 0.441], substance: "b9"),
        .init(id: "zink", name: "Zink", unit: "µg/dl", words: ["zink"], men: (59, 118), others: ["µmol/l": 6.538, "mg/l": 100, "µg/l": 0.1], substance: "zn", hint: "Der Wert im Serum schwankt über den Tag und sagt nur begrenzt etwas über die Versorgung aus."),
        .init(id: "selen", name: "Selen", unit: "µg/l", words: ["selen"], men: (47, 118), others: ["µmol/l": 78.96, "µg/dl": 10], substance: "se"),
        .init(id: "magnesium", name: "Magnesium", unit: "mmol/l", words: ["magnesium"], men: (0.66, 1.07), others: ["mg/dl": 0.4114], substance: "mg", hint: "Nur ein kleiner Teil des Magnesiums ist im Blut. Ein normaler Wert schließt einen Mangel nicht sicher aus."),
        .init(id: "calcium", name: "Calcium", unit: "mmol/l", words: ["calcium", "kalzium"], not: ["ionis"], men: (2.15, 2.55), others: ["mg/dl": 0.2495], substance: "ca"),
        .init(id: "kalium", name: "Kalium", unit: "mmol/l", words: ["kalium"], men: (3.4, 4.8), substance: "ka"),
        .init(id: "tsat", name: "Transferrinsättigung", unit: "%", words: ["transferrinsättigung", "transferrin-sättigung", "transferrins"], men: (16, 45), substance: "fe"),
        .init(id: "hb", name: "Hämoglobin", unit: "g/dl", words: ["hämoglobin", "haemoglobin", "hb"], not: ["a1c", "glyk", "mch"], men: (13.5, 17.2), women: (12, 15.6), others: ["mmol/l": 1.611, "g/l": 0.1]),
        .init(id: "hba1c", name: "HbA1c", unit: "%", words: ["hba1c", "hb a1c", "hba 1c"], men: (4.8, 5.6), hint: "Langzeitzucker der letzten 2 bis 3 Monate."),
        .init(id: "glucose", name: "Glucose nüchtern", unit: "mg/dl", words: ["glucose", "glukose", "blutzucker"], not: ["urin"], men: (70, 99), others: ["mmol/l": 18.02]),
        .init(id: "chol", name: "Cholesterin gesamt", unit: "mg/dl", words: ["cholesterin"], not: ["ldl", "hdl"], men: (nil, 200), others: ["mmol/l": 38.67]),
        .init(id: "ldl", name: "LDL-Cholesterin", unit: "mg/dl", words: ["ldl-cholesterin", "ldl cholesterin", "ldl"], men: (nil, 116), others: ["mmol/l": 38.67], hint: "Der Zielwert hängt vom persönlichen Herz-Kreislauf-Risiko ab und kann deutlich niedriger liegen."),
        .init(id: "hdl", name: "HDL-Cholesterin", unit: "mg/dl", words: ["hdl-cholesterin", "hdl cholesterin", "hdl"], not: ["non"], men: (40, nil), women: (45, nil), others: ["mmol/l": 38.67]),
        .init(id: "tg", name: "Triglyceride", unit: "mg/dl", words: ["triglyceride", "triglyzeride"], men: (nil, 150), others: ["mmol/l": 88.57], substance: "epadha"),
        .init(id: "crp", name: "CRP", unit: "mg/l", words: ["c-reaktives", "hs-crp", "hscrp", "crp"], men: (nil, 5), others: ["mg/dl": 10]),
        .init(id: "tsh", name: "TSH", unit: "mU/l", words: ["tsh"], men: (0.27, 4.2), others: ["µU/ml": 1, "mIU/l": 1], hint: "Hoch dosiertes Biotin kann die Messung verfälschen."),
        .init(id: "krea", name: "Kreatinin", unit: "mg/dl", words: ["kreatinin"], not: ["urin", "clearance", "gfr"], men: (0.7, 1.2), women: (0.5, 0.9), others: ["µmol/l": 0.01131], hint: "Kreatin als NEM und viel Muskelmasse können den Wert erhöhen, ohne dass die Niere krank ist."),
        .init(id: "gpt", name: "GPT (ALT)", unit: "U/l", words: ["gpt", "alat", "alt (gpt)"], men: (nil, 50), women: (nil, 35), hint: "Hartes Krafttraining in den Tagen davor kann den Wert erhöhen."),
        .init(id: "ggt", name: "GGT", unit: "U/l", words: ["gamma-gt", "gamma gt", "γ-gt", "ggt"], men: (nil, 60), women: (nil, 40)),
        .init(id: "homocystein", name: "Homocystein", unit: "µmol/l", words: ["homocystein"], men: (nil, 12), substance: "b12"),
        .init(id: "harnsaeure", name: "Harnsäure", unit: "mg/dl", words: ["harnsäure"], men: (3.5, 7.2), women: (2.6, 6.0), others: ["µmol/l": 0.01681]),
        .init(id: "testo", name: "Testosteron", unit: "ng/ml", words: ["testosteron"], not: ["frei"], men: (2.49, 8.35), women: (0.08, 0.46), others: ["nmol/l": 0.2884, "µg/l": 1, "ng/dl": 0.01])]
    static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
}

enum LabState { case low, ok, high
    var title: String { switch self { case .low: "Unter dem Bereich"; case .ok: "Im Bereich"; case .high: "Über dem Bereich" } }
}

extension LabValue {
    var info: Marker? { Marker.byID[marker] }
    /// Bereich des Labors, sonst der typische.
    var span: Marker.Span { low != nil || high != nil ? (low, high) : info?.span(.current) ?? (nil, nil) }
    var state: LabState {
        let s = span
        if let l = s.low, value < l { return .low }
        if let h = s.high, value > h { return .high }
        return .ok
    }
}

/// Ein aus dem Befund gelesener oder eingetippter Wert vor dem Speichern.
struct LabDraft: Identifiable, Equatable {
    var id = UUID()
    var marker: String
    var value: Double?
    var unit: String
    var low: Double?
    var high: Double?
    /// Einheit stand nicht lesbar dabei
    var unsure = false
}

/// Liest Tabellenzeilen eines Laborbefunds. Läuft komplett auf dem iPhone.
enum LabParser {
    static func parse(_ rows: [String]) -> [LabDraft] {
        var out: [LabDraft] = []
        for r in rows { if let d = row(r), !out.contains(where: { $0.marker == d.marker }) { out.append(d) } }
        return out
    }

    static func row(_ raw: String) -> LabDraft? {
        var s = raw.lowercased().replacingOccurrences(of: "μ", with: "µ").replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "–", with: "-")
        if s.contains("quotient") || s.contains("ratio") { return nil }
        s = s.replacingOccurrences(of: #"\b\d{1,2}\.\d{1,2}\.\d{2,4}\b"#, with: " ", options: .regularExpression)
        var best: (Marker, Range<String.Index>, Int)?
        for m in Marker.all where !m.not.contains(where: s.contains) {
            for w in m.words {
                guard let r = find(w, s), w.count > (best?.2 ?? 0) else { continue }
                best = (m, r, w.count)
            }
        }
        guard let (m, r, _) = best else { return nil }
        // Der Wert steht hinter dem Namen, Zusätze wie „(25-OH)“ gehören noch zum Namen.
        var rest = String(s[r.upperBound...]).replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        // Ziffer, die direkt am Namen klebt, z. B. „Vitamin D3“
        rest = rest.replacingOccurrences(of: #"^[0-9](?![0-9.,])"#, with: " ", options: .regularExpression)
        for extra in ["25-oh", "d3", "d2", "b12", "(d3)"] { rest = rest.replacingOccurrences(of: extra, with: " ") }
        var unit: String?
        for u in (m.units + ["mmol/mol"]).sorted(by: { $0.count > $1.count }) {
            // „ug/l“ und „pg/ml“ sind typische Lesarten der Texterkennung
            for spelling in [u.lowercased(), u.lowercased().replacingOccurrences(of: "µ", with: "u")] where unit == nil {
                if let x = rest.range(of: spelling) { unit = u; rest = rest.replacingOccurrences(of: spelling, with: " ", range: x.lowerBound..<rest.endIndex) }
            }
        }
        var low: Double?, high: Double?
        let num = #"\d+(?:[.,]\d+)?"#
        if let x = rest.range(of: "\(num)\\s*(?:-|bis)\\s*\(num)", options: .regularExpression) {
            let n = numbers(String(rest[x]))
            if n.count == 2, n[0].1 < n[1].1 { low = n[0].1; high = n[1].1 }
            rest.replaceSubrange(x, with: " ")
        }
        let list = numbers(rest)
        guard let first = list.first else { return nil }
        if low == nil, high == nil, let b = list.dropFirst().first(where: { $0.0 != "" }) { if b.0 == "<" { high = b.1 } else { low = b.1 } }
        var value = first.1
        if unit == "mmol/mol" {
            guard m.id == "hba1c" else { return nil }
            // Umrechnung nach NGSP
            func pct(_ v: Double) -> Double { ((v / 10.929 + 2.15) * 10).rounded() / 10 }
            value = pct(value); low = low.map(pct); high = high.map(pct); unit = "%"
        }
        return LabDraft(marker: m.id, value: value, unit: unit ?? m.unit, low: low, high: high, unsure: unit == nil)
    }

    /// Kurze Wörter nur als ganzes Wort, damit „hb“ nicht in anderen Wörtern anschlägt.
    private static func find(_ w: String, _ s: String) -> Range<String.Index>? {
        guard w.count <= 5 else { return s.range(of: w) }
        return s.range(of: "(?<![a-zäöü0-9])" + NSRegularExpression.escapedPattern(for: w) + "(?![a-zäöü0-9])", options: .regularExpression)
    }

    private static func numbers(_ s: String) -> [(String, Double)] {
        guard let re = try? NSRegularExpression(pattern: #"([<>≤≥]?)\s*(\d+(?:[.,]\d+)?)"#) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m in
            guard let a = Range(m.range(at: 1), in: s), let b = Range(m.range(at: 2), in: s), let v = Double(s[b].replacingOccurrences(of: ",", with: ".")) else { return nil }
            let op = String(s[a])
            return (op == "≤" ? "<" : op == "≥" ? ">" : op, v)
        }
    }

    static func selfTest() {
        func t(_ s: String, _ id: String, _ v: Double, _ u: String, _ l: Double?, _ h: Double?) -> Bool {
            guard let d = row(s), let x = d.value else { print("SELBSTTEST Labor nicht gelesen: \(s)"); return false }
            let ok = d.marker == id && abs(x - v) < 0.001 && d.unit == u && d.low == l && d.high == h
            if !ok { print("SELBSTTEST Labor falsch: \(s) -> \(d)") }
            return ok
        }
        let all = [
            t("Ferritin   85   µg/l   30 - 400", "ferritin", 85, "µg/l", 30, 400),
            t("Ferritin i.S. 30-400 ng/ml 12,5 -", "ferritin", 12.5, "ng/ml", 30, 400),
            t("25-OH-Vitamin D3   18,4 ng/ml   30,0 – 100,0", "vitd", 18.4, "ng/ml", 30, 100),
            t("Vitamin D (25-OH) 62 nmol/l > 50", "vitd", 62, "nmol/l", 50, nil),
            t("Vitamin D3 (25-OH) 41 nmol/l 50 - 125", "vitd", 41, "nmol/l", 50, 125),
            t("Vitamin B12 312 pg/ml 197 - 771", "b12", 312, "pg/ml", 197, 771),
            t("Holotranscobalamin (aktives B12) 48 pmol/l >35", "holotc", 48, "pmol/l", 35, nil),
            t("LDL-Cholesterin 131 mg/dl < 116", "ldl", 131, "mg/dl", nil, 116),
            t("Cholesterin gesamt 5,1 mmol/l < 5,2", "chol", 5.1, "mmol/l", nil, 5.2),
            t("CRP <0,6 mg/l <5,0", "crp", 0.6, "mg/l", nil, 5),
            t("HbA1c (IFCC) 34 mmol/mol 20-42", "hba1c", 5.3, "%", 4.0, 6.0),
            t("Hb 15.2 g/dl 13.5-17.2", "hb", 15.2, "g/dl", 13.5, 17.2),
            t("TSH 12.03.2026 1,85 mU/l 0,27 - 4,20", "tsh", 1.85, "mU/l", 0.27, 4.2),
            t("Zink 78 ug/dl 60 - 120", "zink", 78, "µg/dl", 60, 120),
            row("LDL/HDL-Quotient 2,4") == nil, row("Herr Mustermann, geb. 01.02.1990") == nil, row("Kreatinin im Urin 90 mg/dl") == nil]
        print("SELBSTTEST Labor: \(all.allSatisfy { $0 } ? "ok" : "FEHLER \(all.enumerated().filter { !$0.element }.map(\.offset))")")
    }
}
