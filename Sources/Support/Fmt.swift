import Foundation

enum Fmt {
    static let de = Locale(identifier: "de_DE")

    static func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(de)) }
    static func short(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).locale(de)) }
    static func long(_ d: Date) -> String { d.formatted(.dateTime.day().month(.wide).locale(de)) }
    static func time(_ d: Date) -> String { d.formatted(.dateTime.hour().minute().locale(de)) + " Uhr" }
    static func one(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1)).locale(de)) }
    static func int(_ v: Double) -> String { Int(v.rounded()).formatted(.number.locale(de)) }
    static func delta(_ v: Double) -> String {
        if abs(v) < 0.05 { return "±0,0" }
        return (v < 0 ? "−" : "+") + one(abs(v))
    }
    static func number(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }
}

extension Calendar {
    static let app: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Fmt.de
        c.firstWeekday = 2
        return c
    }()
}

extension Date {
    /// Stabiler Tagesschlüssel, z. B. 2026-12-24.
    var dayKey: String {
        let c = Calendar.app.dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    var startOfDay: Date { Calendar.app.startOfDay(for: self) }
    func adding(days: Int) -> Date { Calendar.app.date(byAdding: .day, value: days, to: self) ?? self }
    func days(to other: Date) -> Int {
        Calendar.app.dateComponents([.day], from: startOfDay, to: other.startOfDay).day ?? 0
    }
}
