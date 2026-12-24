import SwiftUI

/// Ampel für Lebensmittel. Die KI liefert nur Merkmale, die Regeln stehen fest hier im Code.
/// Nitrosamine und Acrolein sieht man auf keinem Foto: Bewertet wird, ob sie bei dieser Zubereitung typisch sind.
enum Grade: Int, Comparable {
    case green, yellow, red
    static func < (a: Grade, b: Grade) -> Bool { a.rawValue < b.rawValue }

    var title: String {
        switch self {
        case .green: "Grün"
        case .yellow: "Gelb"
        case .red: "Rot"
        }
    }
    var color: Color {
        switch self {
        case .green: Color(hex: "#3F7D4E")
        case .yellow: Color(hex: "#D9A21B")
        case .red: Color(hex: "#B3261E")
        }
    }
    var symbol: String {
        switch self {
        case .green: "checkmark.circle.fill"
        case .yellow: "exclamationmark.circle.fill"
        case .red: "xmark.octagon.fill"
        }
    }
}

struct FoodRating: Equatable {
    var grade: Grade
    var reasons: [String]
}

extension Food {
    /// Zugesetzter Zucker in dieser Portion, in Gramm.
    var sugarInPortion: Double { (addedSugar ?? 0) * grams / 100 }

    /// nil, wenn das Lebensmittel nie bewertet wurde.
    var rating: FoodRating? {
        guard nitrosamines != nil || acrolein != nil || addedSugar != nil else { return nil }
        var red: [String] = [], yellow: [String] = []
        if nitrosamines == true { red.append("Nitrosamine möglich") }
        if acrolein == true { red.append("Acrolein möglich") }
        let g = sugarInPortion
        if g >= 15 { red.append("viel zugesetzter Zucker (\(Fmt.int(g)) g)") }
        else if g >= 5 { yellow.append("zugesetzter Zucker (\(Fmt.int(g)) g)") }
        if processed == true { yellow.append("stark verarbeitet") }
        if !red.isEmpty { return FoodRating(grade: .red, reasons: red + yellow) }
        return FoodRating(grade: yellow.isEmpty ? .green : .yellow, reasons: yellow)
    }
}

extension Array where Element == Food {
    /// Eine Mahlzeit ist so gut wie ihr schlechtestes Lebensmittel. Zucker zählt zusätzlich in der Summe.
    var rating: FoodRating? {
        let rated = compactMap { f in f.rating.map { (f, $0) } }
        guard var grade = rated.map(\.1.grade).max() else { return nil }
        var reasons = rated.filter { $0.1.grade != .green }
            .sorted { $0.1.grade > $1.1.grade }
            .map { "\($0.0.name): \($0.1.reasons.joined(separator: ", "))" }
        let sugar = reduce(0) { $0 + $1.sugarInPortion }
        if sugar >= 15 && !contains(where: { $0.sugarInPortion >= 15 }) {
            grade = .red
            reasons.append("Zusammen \(Fmt.int(sugar)) g zugesetzter Zucker")
        }
        return FoodRating(grade: grade, reasons: reasons)
    }
}

struct GradeLabel: View {
    let rating: FoodRating
    var showReasons = true
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: rating.grade.symbol).font(.system(size: 13)).foregroundStyle(rating.grade.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(rating.grade.title).font(T.font(13, .semibold))
                if showReasons { ForEach(rating.reasons, id: \.self) { Text($0).font(T.font(13)).foregroundStyle(T.muted) } }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
