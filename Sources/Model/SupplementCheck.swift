import Foundation

/// Prüft die NEMs auf Doppeltes, Überdosierung und ungünstige Kombinationen. Feste Regeln, keine KI.
struct Notice: Identifiable, Equatable {
    enum Level: Int { case info, warn, alert }
    let id: String
    let level: Level
    let title: String
    let text: String
}

/// Eigene Regel des Nutzers für zwei Stoffe oder Produkte zur gleichen Tageszeit.
struct OwnRule: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var a: String
    var b: String
    var text: String
}

struct Substance: Identifiable {
    let id: String
    let name: String
    let words: [String]
    /// Ab dieser Menge pro Einnahme zählt der Stoff für die Kombinationsregeln.
    var from: Double = 0

    static let all: [Substance] = [
        .init(id: "fe", name: "Eisen", words: ["eisen", "ferro", "iron"], from: 5),
        .init(id: "ca", name: "Calcium", words: ["calcium", "kalzium"], from: 200),
        .init(id: "mg", name: "Magnesium", words: ["magnesium"], from: 100),
        .init(id: "zn", name: "Zink", words: ["zink", "zinc"], from: 5),
        .init(id: "cu", name: "Kupfer", words: ["kupfer"], from: 0.5),
        .init(id: "se", name: "Selen", words: ["selen"]),
        .init(id: "i", name: "Jod", words: ["jod"]),
        .init(id: "d", name: "Vitamin D", words: ["vitamin d", "vit d", "d3"]),
        .init(id: "k", name: "Vitamin K", words: ["vitamin k", "k2"]),
        .init(id: "a", name: "Vitamin A", words: ["vitamin a", "retinol"]),
        .init(id: "e", name: "Vitamin E", words: ["vitamin e", "tocopherol"]),
        .init(id: "c", name: "Vitamin C", words: ["vitamin c", "ascorbin"]),
        .init(id: "b6", name: "Vitamin B6", words: ["b6", "pyridoxin"]),
        .init(id: "b7", name: "Biotin", words: ["biotin"], from: 1000),
        .init(id: "b9", name: "Folsäure", words: ["folsäure", "folat"]),
        .init(id: "b12", name: "Vitamin B12", words: ["b12", "cobalamin"]),
        .init(id: "epadha", name: "Omega 3", words: ["omega", "fischöl", "krill", "algenöl"]),
        .init(id: "caf", name: "Koffein", words: ["koffein", "caffeine", "guarana", "booster", "pre-workout", "pre workout"], from: 40),
        .init(id: "melatonin", name: "Melatonin", words: ["melatonin"]),
        .init(id: "johanniskraut", name: "Johanniskraut", words: ["johanniskraut", "hypericum"]),
        .init(id: "ashwagandha", name: "Ashwagandha", words: ["ashwagandha", "withania"]),
        .init(id: "curcumin", name: "Curcumin", words: ["curcum", "kurkuma", "piperin"]),
        .init(id: "ka", name: "Kalium", words: ["kalium", "potassium"], from: 200),
        .init(id: "htp", name: "5-HTP oder Tryptophan", words: ["5-htp", "tryptophan", "griffonia"]),
        .init(id: "redrice", name: "Roter Reis", words: ["roter reis", "rotschimmelreis", "red yeast", "monacolin"]),
        .init(id: "ginkgo", name: "Ginkgo", words: ["ginkgo"])]
    static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    /// Am Namen erkannt oder laut Etikett in nennenswerter Menge enthalten.
    func isIn(_ i: Item) -> Bool {
        if let v = i.micros[id] { return v >= from }
        let t = " " + (i.name + " " + i.detail).lowercased() + " "
        return words.contains { w in w.count <= 3 ? t.split { !$0.isLetter && !$0.isNumber }.contains(Substring(w)) : t.contains(w) }
    }
}

enum SupplementCheck {
    static var hidden: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "hiddenNotices") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "hiddenNotices") }
    }
    static var own: [OwnRule] {
        get { UserDefaults.standard.data(forKey: "ownRules").flatMap { try? JSONDecoder().decode([OwnRule].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "ownRules") }
    }

    /// Kombinationen, die zur gleichen Tageszeit ungünstig sind.
    private static let pairs: [(String, String, String)] = [
        ("fe", "ca", "Calcium kann die Aufnahme von Eisen hemmen. Besser zu verschiedenen Tageszeiten nehmen."),
        ("fe", "zn", "Eisen in Präparaten kann die Aufnahme von Zink hemmen. Besser mindestens 2 Stunden Abstand."),
        ("fe", "mg", "Beide nutzen ähnliche Aufnahmewege. Besser zu verschiedenen Tageszeiten nehmen."),
        ("ca", "zn", "Viel Calcium kann die Aufnahme von Zink hemmen. Besser zu verschiedenen Tageszeiten nehmen.")]

    static func active(_ items: [Item]) -> [Item] { items.filter { $0.kind == .supplement && $0.endDate == nil } }

    /// Alles, was einen Vorrat hat
    static func stocked(_ items: [Item]) -> [Item] { items.filter { ($0.kind == .supplement || $0.kind == .medication) && $0.endDate == nil } }

    static func run(_ all: [Item], labs: [LabValue] = [], profile: Profile = .current) -> [Notice] {
        let items = active(all)
        var out: [Notice] = []
        func add(_ id: String, _ l: Notice.Level, _ title: String, _ text: String) { out.append(Notice(id: id, level: l, title: title, text: text)) }
        func list(_ i: [Item]) -> String { i.map(\.name).formatted(.list(type: .and).locale(Fmt.de)) }

        // Mengen: auch der stärkste Einnahmetag muss unter der Grenze bleiben.
        for n in Nutrient.all {
            let with = items.filter { ($0.micros[n.id] ?? 0) > 0 }
            let peak = (1...7).map { d in with.filter { $0.weekdays.isEmpty || $0.weekdays.contains(d) }.reduce(0) { $0 + ($1.micros[n.id] ?? 0) * Double($1.slots.count) } }.max() ?? 0
            if let m = n.max, peak > m * 1.001 {
                add("max-\(n.id)", .alert, "\(n.name): zu viel aus NEMs", "Zusammen \(n.text(peak)) am Tag aus \(list(with)). Als sicher gelten höchstens \(n.text(m)).")
                continue
            }
            let real = with.filter { ($0.micros[n.id] ?? 0) >= (n.target(profile) ?? n.men ?? 0) * 0.15 }
            if real.count > 1 { add("double-\(n.id)", .warn, "\(n.name) ist doppelt", "\(list(real)) liefern zusammen bis zu \(n.text(peak)) am Tag. Vielleicht reicht eines davon.") }
        }
        // Doppelt nach Namen, wenn die Mengen fehlen.
        for s in Substance.all {
            let with = items.filter { s.isIn($0) }
            if with.count > 1, with.contains(where: { $0.micros[s.id] == nil }), !out.contains(where: { $0.id == "double-\(s.id)" || $0.id == "max-\(s.id)" }) {
                add("double-\(s.id)", .warn, "\(s.name) ist doppelt", "\(list(with)) enthalten beide \(s.name). Fotografiere die Etiketten, dann rechne ich die Summe aus.")
            }
        }
        // Zeitpunkt
        for slot in Slot.allCases {
            let now = items.filter { $0.slots.contains(slot) }
            for (a, b, why) in pairs {
                guard let x = now.first(where: { Substance.byID[a]!.isIn($0) }), let y = now.first(where: { Substance.byID[b]!.isIn($0) && $0.id != x.id }) else { continue }
                add("pair-\(a)-\(b)", .warn, "\(x.name) und \(y.name) trennen", "\(slot.title): \(Substance.byID[a]!.name) aus „\(x.name)“ und \(Substance.byID[b]!.name) aus „\(y.name)“. \(why)")
            }
            for r in own where matches(r.a, now) != nil {
                guard let x = matches(r.a, now), let y = now.first(where: { $0.id != x.id && hit(r.b, $0) }) else { continue }
                add("own-\(r.id)", .warn, "\(x.name) und \(y.name)", "\(slot.title): \(r.text)")
            }
        }
        func one(_ s: String, _ f: (Item) -> Bool = { _ in true }) -> Item? { items.first { Substance.byID[s]!.isIn($0) && f($0) } }
        if let i = one("caf", { $0.slots.contains(.evening) }) { add("caf-evening", .warn, "\(i.name) am Abend", "Koffein wirkt viele Stunden und kann den Schlaf stören. Besser morgens oder mittags.") }
        if let i = one("melatonin", { $0.slots != [.evening] }) { add("melatonin-time", .warn, "\(i.name) nur abends", "Melatonin macht müde und gehört in die Stunde vor dem Schlafen.") }
        // Arzneimittel
        if let i = one("johanniskraut") { add("med-hyperforin", .alert, "\(i.name) und Medikamente", "Johanniskraut kann viele Arzneimittel abschwächen oder verstärken, zum Beispiel die Pille, Blutverdünner und Antidepressiva.") }
        if let i = one("k") { add("med-k", .info, "\(i.name) und Blutverdünner", "Vitamin K schwächt Gerinnungshemmer wie Marcumar ab. Nimmst du so etwas, nur mit ärztlicher Absprache.") }
        if let i = one("ashwagandha") { add("med-ash", .info, "\(i.name) mit Vorsicht", "Es gibt Berichte über Leberschäden und Effekte auf die Schilddrüse. Bei Erkrankungen oder Medikamenten vorher abklären.") }
        if let i = one("curcumin") { add("med-curcumin", .info, "\(i.name) und Medikamente", "Curcumin und Piperin können den Abbau von Arzneimitteln verändern. Bei regelmäßigen Medikamenten vorher abklären.") }
        if let i = one("b7") { add("lab-biotin", .warn, "\(i.name) vor Blutabnahmen", "Hoch dosiertes Biotin kann Laborwerte verfälschen, zum Beispiel für Schilddrüse und Herz. Sag es vor der Blutabnahme.") }
        if let i = one("fe") {
            add("iron-coffee", .info, "\(i.name) ohne Kaffee und Tee", "Kaffee, schwarzer Tee und Milchprodukte hemmen die Aufnahme. 1 bis 2 Stunden Abstand helfen. Eisen dauerhaft nur bei nachgewiesenem Mangel.")
        }
        let minerals = items.filter { i in ["fe", "ca", "mg", "zn"].contains { Substance.byID[$0]!.isIn(i) } }
        if !minerals.isEmpty { add("med-minerals", .info, "Mineralstoffe und Medikamente", "\(list(minerals)): Mineralstoffe können Schilddrüsenhormone und manche Antibiotika binden. L-Thyroxin mit 4 Stunden Abstand nehmen, sonst Beipackzettel beachten.") }
        let fatty = items.filter { i in ["d", "k", "a", "e", "epadha"].contains { Substance.byID[$0]!.isIn(i) } }
        if !fatty.isEmpty { add("with-food", .info, "Zum Essen nehmen", "\(list(fatty)): fettlösliche Stoffe werden mit einer Mahlzeit besser aufgenommen.") }
        let blind = items.filter { $0.micros.isEmpty && !$0.name.lowercased().contains("kreatin") }
        if !blind.isEmpty { add("blind-" + blind.map(\.id).sorted().joined(), .info, "Etikett fehlt noch", "Für \(blind.map(\.name).joined(separator: ", ")) kenne ich keine Mengen. Öffne das Produkt und fotografiere die Nährwerttabelle.") }

        out += DrugCheck.run(all)
        // Hoher Blutwert und gleichzeitig ein NEM mit demselben Stoff
        for (id, l) in Dictionary(grouping: labs, by: \.marker) {
            guard !["tg", "homocystein", "tsat"].contains(id), let v = l.max(by: { $0.date < $1.date }), v.state == .high, let m = v.info, let s = m.substance.flatMap({ Substance.byID[$0] }) else { continue }
            let with = items.filter { s.isIn($0) }
            if !with.isEmpty { add("lab-high-\(id)", .alert, "\(m.name) ist erhöht", "Zuletzt \(m.text(v.value)), und du nimmst \(list(with)). Lass vor der weiteren Einnahme abklären, ob du das brauchst.") }
        }
        // Allgemeine Hinweise entfallen, wenn alle Medikamente bekannt sind und einzeln geprüft wurden.
        if !DrugCheck.active(all).isEmpty, !DrugCheck.hasUnknown(all) { out.removeAll { ["med-minerals", "med-k", "med-curcumin"].contains($0.id) } }

        var seen = Set<String>()
        return out.filter { seen.insert($0.id).inserted }.sorted { $0.level.rawValue > $1.level.rawValue }
    }

    private static func hit(_ key: String, _ i: Item) -> Bool { Substance.byID[key]?.isIn(i) ?? (i.id == key) }
    private static func matches(_ key: String, _ list: [Item]) -> Item? { list.first { hit(key, $0) } }
}

/// Vorrat: zählt mit jedem Haken herunter.
extension Item {
    private var weekly: Double { Double(slots.count * (weekdays.isEmpty ? 7 : weekdays.count)) }

    func stock(_ checks: [Check]) -> Double? {
        guard let left = stockLeft, let since = stockDate else { return nil }
        let used = Double(checks.filter { $0.itemID == id && $0.at > since }.count) * (perDose ?? 1)
        return max(0, left - used)
    }
    /// Tage, bis die Packung bei planmäßiger Einnahme leer ist.
    func daysLeft(_ checks: [Check]) -> Int? {
        guard endDate == nil, let s = stock(checks), weekly > 0 else { return nil }
        return Int(s / ((perDose ?? 1) * weekly / 7))
    }
}
