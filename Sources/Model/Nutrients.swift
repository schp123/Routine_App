import Foundation

/// Angaben, von denen Richtwerte und Grundumsatz abhängen.
struct Profile {
    enum Sex: String { case male, female }
    var sex: Sex?
    var birthYear: Int?
    var height: Double?

    static var current: Profile {
        let d = UserDefaults.standard
        return Profile(sex: Sex(rawValue: d.string(forKey: "sex") ?? ""),
                       birthYear: (d.object(forKey: "birthYear") as? Int).flatMap { $0 > 1900 ? $0 : nil },
                       height: (d.object(forKey: "heightCm") as? Double).flatMap { $0 > 100 ? $0 : nil })
    }
    var age: Int? { birthYear.map { Calendar.app.component(.year, from: .now) - $0 } }

    /// Grundumsatz nach Mifflin-St Jeor, wenn Apple Health keinen liefert.
    func basal(kg: Double?) -> Double? {
        guard let sex, let age, let height, let kg else { return nil }
        return 10 * kg + 6.25 * height - 5 * Double(age) + (sex == .male ? 5 : -161)
    }
}

/// Nährstoffe mit Richtwerten für Erwachsene.
/// Zufuhr: DGE/ÖGE-Referenzwerte (Stand 2025), EPA+DHA und Cholin: EFSA. Obergrenzen: EFSA (UL oder „safe level“), Natrium: DGE-Orientierung 6 g Salz.
struct Nutrient: Identifiable, Hashable {
    enum Group: String, CaseIterable { case vitamins = "Vitamine", minerals = "Mengenelemente", trace = "Spurenelemente", other = "Weitere" }
    let id: String
    let name: String
    let unit: String
    let group: Group
    var men: Double? = nil
    var women: Double? = nil
    var max: Double? = nil
    /// Obergrenze gilt nur für Nahrungsergänzung, nicht für normales Essen.
    var maxSupplementOnly = false

    static func == (a: Nutrient, b: Nutrient) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    /// Tagesziel für das Profil, mit den Altersabweichungen der DGE.
    func target(_ p: Profile) -> Double? {
        guard let sex = p.sex else { return nil }
        let age = p.age ?? 35, man = sex == .male
        switch id {
        case "k": return man ? (age >= 51 ? 80 : 70) : (age >= 51 ? 65 : 60)
        case "b1": return man ? (age < 25 ? 1.3 : age >= 65 ? 1.1 : 1.2) : 1.0
        case "b2": return man ? (age >= 51 ? 1.3 : 1.4) : (age >= 51 ? 1.0 : 1.1)
        case "b3": return man ? (age < 25 ? 16 : age >= 65 ? 14 : 15) : (age < 25 ? 13 : age >= 51 ? 11 : 12)
        case "a": return man ? (age >= 65 ? 800 : 850) : 700
        case "fe": return man ? 11 : (age >= 51 ? 14 : 16)
        default: return man ? men : (women ?? men)
        }
    }

    static let all: [Nutrient] = [
        .init(id: "a", name: "Vitamin A", unit: "µg", group: .vitamins, men: 850, women: 700),
        .init(id: "b1", name: "Vitamin B1", unit: "mg", group: .vitamins, men: 1.2, women: 1.0),
        .init(id: "b2", name: "Vitamin B2", unit: "mg", group: .vitamins, men: 1.4, women: 1.1),
        .init(id: "b3", name: "Niacin (B3)", unit: "mg", group: .vitamins, men: 15, women: 12),
        .init(id: "b5", name: "Pantothensäure (B5)", unit: "mg", group: .vitamins, men: 5),
        .init(id: "b6", name: "Vitamin B6", unit: "mg", group: .vitamins, men: 1.6, women: 1.4, max: 12),
        .init(id: "b7", name: "Biotin (B7)", unit: "µg", group: .vitamins, men: 40),
        .init(id: "b9", name: "Folat (B9)", unit: "µg", group: .vitamins, men: 300, max: 1000, maxSupplementOnly: true),
        .init(id: "b12", name: "Vitamin B12", unit: "µg", group: .vitamins, men: 4),
        .init(id: "c", name: "Vitamin C", unit: "mg", group: .vitamins, men: 110, women: 95),
        .init(id: "d", name: "Vitamin D", unit: "µg", group: .vitamins, men: 20, max: 100),
        .init(id: "e", name: "Vitamin E", unit: "mg", group: .vitamins, men: 8, max: 300),
        .init(id: "k", name: "Vitamin K", unit: "µg", group: .vitamins, men: 70, women: 60),
        .init(id: "ca", name: "Calcium", unit: "mg", group: .minerals, men: 1000, max: 2500),
        .init(id: "mg", name: "Magnesium", unit: "mg", group: .minerals, men: 350, women: 300, max: 250, maxSupplementOnly: true),
        .init(id: "ka", name: "Kalium", unit: "mg", group: .minerals, men: 4000),
        .init(id: "na", name: "Natrium", unit: "mg", group: .minerals, men: 1500, max: 2400),
        .init(id: "p", name: "Phosphor", unit: "mg", group: .minerals, men: 550),
        .init(id: "cl", name: "Chlorid", unit: "mg", group: .minerals, men: 2300),
        .init(id: "fe", name: "Eisen", unit: "mg", group: .trace, men: 11, women: 16, max: 40),
        .init(id: "zn", name: "Zink", unit: "mg", group: .trace, men: 14, women: 8, max: 25),
        .init(id: "mn", name: "Mangan", unit: "mg", group: .trace, men: 2, max: 8),
        .init(id: "cu", name: "Kupfer", unit: "mg", group: .trace, men: 1, max: 5),
        .init(id: "se", name: "Selen", unit: "µg", group: .trace, men: 70, women: 60, max: 255),
        .init(id: "i", name: "Jod", unit: "µg", group: .trace, men: 150, max: 600),
        .init(id: "cr", name: "Chrom", unit: "µg", group: .trace, men: 30),
        .init(id: "mo", name: "Molybdän", unit: "µg", group: .trace, men: 50, max: 600),
        .init(id: "fl", name: "Fluorid", unit: "mg", group: .trace, men: 3, max: 3.3),
        .init(id: "fiber", name: "Ballaststoffe", unit: "g", group: .other, men: 30),
        .init(id: "epadha", name: "Omega 3 (EPA + DHA)", unit: "mg", group: .other, men: 250),
        .init(id: "chol", name: "Cholin", unit: "mg", group: .other, men: 400),
        .init(id: "ala", name: "Omega 3 (ALA)", unit: "g", group: .other),
        .init(id: "satfat", name: "Gesättigte Fette", unit: "g", group: .other),
        .init(id: "sugar", name: "Zucker gesamt", unit: "g", group: .other),
        .init(id: "caf", name: "Koffein", unit: "mg", group: .other, max: 400),
        .init(id: "alc", name: "Alkohol", unit: "g", group: .other)
    ]
    static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    /// Rechnet eine Etikettenangabe in die Einheit dieses Nährstoffs um. nil = Einheit passt nicht.
    func convert(_ v: Double, from raw: String) -> Double? {
        let u = raw.lowercased().replacingOccurrences(of: "μ", with: "µ").replacingOccurrences(of: "mcg", with: "µg").replacingOccurrences(of: "ug", with: "µg")
        if u.hasPrefix("ie") || u.hasPrefix("i.e") || u.hasPrefix("iu") || u.hasPrefix("i.u") {
            switch id {
            case "d": return v / 40
            case "a": return v * 0.3
            case "e": return v * 0.67
            default: return nil
            }
        }
        let g: Double
        if u.hasPrefix("µg") { g = v / 1_000_000 } else if u.hasPrefix("mg") { g = v / 1000 } else if u.hasPrefix("g") { g = v } else { return nil }
        switch unit {
        case "µg": return g * 1_000_000
        case "mg": return g * 1000
        default: return g
        }
    }

    func text(_ v: Double) -> String {
        let digits = v >= 100 ? 0 : v >= 10 ? 1 : 2
        return v.formatted(.number.precision(.fractionLength(0...digits)).locale(Fmt.de)) + " " + unit
    }
}

struct Share: Identifiable {
    let name: String
    let amount: Double
    let supplement: Bool
    var id: String { name + (supplement ? "+" : "") }
}

/// Alles, was an einem Tag (oder im Schnitt mehrerer Tage) an Nährstoffen zusammenkam.
struct Intake {
    var shares: [String: [Share]] = [:]
    var macros = Macros()
    /// Anteil der Kalorien, für die Mikronährstoffe bekannt sind.
    var coverage = 0.0
    var days = 1

    func total(_ id: String) -> Double { (shares[id] ?? []).reduce(0) { $0 + $1.amount } }
    func supplements(_ id: String) -> Double { (shares[id] ?? []).filter(\.supplement).reduce(0) { $0 + $1.amount } }

    func over(_ n: Nutrient) -> Bool {
        guard let m = n.max else { return false }
        return (n.maxSupplementOnly ? supplements(n.id) : total(n.id)) > m * 1.001
    }
    func ratio(_ n: Nutrient, _ p: Profile) -> Double? { n.target(p).map { total(n.id) / $0 } }

    static func day(_ day: Date, meals: [Meal], items: [Item], checks: [Check]) -> Intake {
        var out = Intake()
        var known = 0.0
        func add(_ id: String, _ name: String, _ v: Double, _ sup: Bool) {
            guard v > 0 else { return }
            var list = out.shares[id] ?? []
            if let i = list.firstIndex(where: { $0.name == name && $0.supplement == sup }) { list[i] = Share(name: name, amount: list[i].amount + v, supplement: sup) }
            else { list.append(Share(name: name, amount: v, supplement: sup)) }
            out.shares[id] = list
        }
        for m in meals where Calendar.app.isDate(m.date, inSameDayAs: day) {
            let foods = m.foods
            out.macros = out.macros + Macros(foods)
            for f in foods {
                guard let mic = f.validMicros else { continue }
                known += f.kcal * f.grams / 100
                for (id, v) in mic { add(id, f.name, v * f.grams / 100, false) }
            }
        }
        let key = day.dayKey
        for i in items where i.kind == .supplement {
            let n = checks.filter { $0.itemID == i.id && $0.day == key }.count
            if n > 0 { for (id, v) in i.micros { add(id, i.name, v * Double(n), true) } }
        }
        out.coverage = out.macros.kcal > 0 ? min(1, known / out.macros.kcal) : 0
        return out
    }

    /// Schnitt der letzten Tage. Zählt nur Tage, an denen Essen erfasst wurde.
    static func average(last n: Int, meals: [Meal], items: [Item], checks: [Check]) -> Intake {
        let days = (0..<n).map { Date().adding(days: -$0) }.filter { d in meals.contains { Calendar.app.isDate($0.date, inSameDayAs: d) } }
        guard !days.isEmpty else { var e = Intake(); e.days = 0; return e }
        var out = Intake()
        let k = 1 / Double(days.count)
        for d in days {
            let x = day(d, meals: meals, items: items, checks: checks)
            out.macros.kcal += x.macros.kcal * k; out.macros.protein += x.macros.protein * k
            out.macros.carbs += x.macros.carbs * k; out.macros.fat += x.macros.fat * k
            out.coverage += x.coverage * k
            for (id, list) in x.shares {
                for s in list {
                    var l = out.shares[id] ?? []
                    if let i = l.firstIndex(where: { $0.id == s.id }) { l[i] = Share(name: s.name, amount: l[i].amount + s.amount * k, supplement: s.supplement) }
                    else { l.append(Share(name: s.name, amount: s.amount * k, supplement: s.supplement)) }
                    out.shares[id] = l
                }
            }
        }
        out.days = days.count
        return out
    }
}
