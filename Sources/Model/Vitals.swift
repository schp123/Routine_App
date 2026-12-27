import Foundation

/// Gesundheitswerte eines Tages. Schlaf zählt zu dem Tag, an dem du aufwachst.
struct DayVitals: Codable, Equatable {
    var steps: Double?
    var active: Double?      // kcal
    var basal: Double?       // kcal
    var hrv: Double?         // ms
    var hrvSource: String?   // „Fitbit“ (RMSSD) oder „Apple Health“ (SDNN), nicht vergleichbar
    var restingHR: Double?
    var breaths: Double?
    var oxygen: Double?      // %
    var asleep: Double?      // Minuten
    var deep: Double?
    var rem: Double?
    var light: Double?
    var awake: Double?
    var bed: Date?
    var wake: Date?
}

/// Belastung aus HRV, Ruhepuls und Schlaf, immer im Vergleich zu deinem eigenen Normalwert.
struct Strain {
    enum Level { case good, normal, high }
    var score: Int           // 0 = entspannt, 100 = stark belastet
    var level: Level
    var reasons: [String]
    var title: String {
        switch level {
        case .good: "Gut erholt"
        case .normal: "Im normalen Bereich"
        case .high: "Körper ist belastet"
        }
    }

    /// nil, solange weniger als 7 Vergleichstage da sind.
    static func on(_ day: Date, _ all: [String: DayVitals]) -> Strain? {
        guard let t = all[day.dayKey] else { return nil }
        let past = (1...28).compactMap { all[day.adding(days: -$0).dayKey] }
        func z(_ v: Double?, _ list: [Double]) -> Double? {
            guard let v, list.count >= 7 else { return nil }
            let m = list.reduce(0, +) / Double(list.count)
            let sd = (list.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(list.count)).squareRoot()
            return max(-3, min(3, (v - m) / max(sd, m * 0.04)))
        }
        // HRV ist schief verteilt, darum logarithmisch.
        let h = z(t.hrv.map { log($0) }, past.filter { $0.hrvSource == t.hrvSource }.compactMap(\.hrv).map { log($0) })
        let r = z(t.restingHR, past.compactMap(\.restingHR))
        guard h != nil || r != nil else { return nil }
        var s = 40.0
        var why: [String] = []
        if let h {
            s -= h * 14
            if h <= -1 { why.append("HRV unter deinem Normalwert") } else if h >= 1 { why.append("HRV über deinem Normalwert") }
        }
        if let r {
            s += r * (h == nil ? 14 : 9)
            if r >= 1 { why.append("Ruhepuls erhöht") } else if r <= -1 { why.append("Ruhepuls niedrig") }
        }
        if let a = t.asleep {
            if a < 360 { s += 14; why.append("weniger als 6 Stunden Schlaf") } else if a < 420 { s += 5 } else { s -= 4 }
        }
        let score = Int(max(0, min(100, s)).rounded())
        return Strain(score: score, level: score >= 62 ? .high : score <= 36 ? .good : .normal, reasons: why)
    }
}

extension Fmt {
    static func hours(_ minutes: Double) -> String { let m = Int(minutes.rounded()); return "\(m / 60) h \(m % 60) min" }
    static func clockTime(_ d: Date) -> String { d.formatted(.dateTime.hour().minute().locale(de)) }
}
