import UIKit

struct FaceScores: Codable, Equatable {
    var redness: Double    // 0–10
    var blemishes: Double  // Anzahl
    var dryness: Double    // 0–10
    var shine: Double      // 0–10
}

struct ReviewResult: Codable {
    enum Trend: String, Codable { case better, worse, same }
    enum Verdict: String, Codable { case early, incomparable, helps, maybe, none, worse }

    var before: FaceScores
    var after: FaceScores
    var comparable: Bool
    var days: Int
    var done: Int
    var due: Int
    var confounders: [String]
    var note: String = ""
    var text: String = ""

    var adherence: Double { due == 0 ? 0 : Double(done) / Double(due) }

    private func trend(_ a: Double, _ b: Double, _ step: Double) -> Trend {
        if a - b >= step { return .better }
        if b - a >= step { return .worse }
        return .same
    }
    var rednessTrend: Trend { trend(before.redness, after.redness, 1.5) }
    var blemishTrend: Trend { trend(before.blemishes, after.blemishes, max(2, before.blemishes * 0.25)) }
    var drynessTrend: Trend { trend(before.dryness, after.dryness, 1.5) }
    var shineTrend: Trend { trend(before.shine, after.shine, 1.5) }

    /// Zwei Fotos sind nie ein Beweis, darum gibt es kein „hoch“.
    var certain: Bool { comparable && days >= 28 && adherence >= 0.7 && confounders.isEmpty }

    var verdict: Verdict {
        if !comparable { return .incomparable }
        if days < 14 { return .early }
        let all = [rednessTrend, blemishTrend, drynessTrend, shineTrend]
        let score = all.filter { $0 == .better }.count - all.filter { $0 == .worse }.count
        if score > 0 { return certain ? .helps : .maybe }
        return score < 0 ? .worse : .none
    }

    var headline: String {
        switch verdict {
        case .early: "Noch zu früh"
        case .incomparable: "Fotos nicht vergleichbar"
        case .helps: "Hilft wahrscheinlich"
        case .maybe: "Hilft möglicherweise"
        case .none: "Kein Unterschied sichtbar"
        case .worse: "Haut wirkt schlechter"
        }
    }

    var certainty: String { certain ? "mittel" : "niedrig" }

    /// Gründe, warum die Einschätzung unsicher ist.
    var caveats: [String] {
        var out: [String] = []
        if !comparable { out.append("Licht, Winkel oder Schärfe der Fotos unterscheiden sich zu stark.") }
        if days < 28 { out.append("Erst \(days) Tage liegen zwischen den Fotos. Aussagekräftig wird es ab etwa 4 Wochen.") }
        if due > 0 && adherence < 0.7 { out.append("Das Produkt wurde nur \(done) von \(due) Mal angewendet.") }
        if !confounders.isEmpty { out.append("Im selben Zeitraum neu dazugekommen: \(confounders.joined(separator: ", ")).") }
        return out
    }

    /// Text ohne KI, falls Groq für die Zusammenfassung nicht erreichbar ist.
    var fallbackText: String {
        func word(_ t: Trend) -> String { t == .better ? "weniger" : t == .worse ? "mehr" : "unverändert" }
        return "Rötung: \(word(rednessTrend)), Unreinheiten: \(word(blemishTrend)), Trockenheit: \(word(drynessTrend)), Glanz: \(word(shineTrend))."
    }
}

enum FaceReview {
    private struct Scores: Decodable {
        var redness: Num; var blemishes: Num; var dryness: Num; var shine: Num
        var clean: FaceScores {
            FaceScores(redness: min(redness.v, 10), blemishes: min(blemishes.v.rounded(), 99), dryness: min(dryness.v, 10), shine: min(shine.v, 10))
        }
    }
    private struct Reply: Decodable { var photo_1: Scores; var photo_2: Scores; var comparable: Bool; var note: String? }

    /// Die Bild-KI sieht die Fotos in zufälliger Reihenfolge und weiß nicht, welches „vorher“ ist.
    /// So kann sie das Ergebnis nicht schönreden.
    static func run(product: Item, before: Shot, after: Shot, items: [Item], checks: [Check]) async throws -> ReviewResult {
        guard let a = PhotoStore.load(before.file), let b = PhotoStore.load(after.file) else { throw AppError("Eines der Fotos fehlt.") }
        let flipped = Bool.random()
        let r = try await Groq.json(Reply.self, system: """
        Du beurteilst Hautmerkmale auf zwei Fotos derselben Person, jedes Foto für sich und nach demselben Maßstab. \
        Du stellst keine Diagnose und lobst nicht. Antworte nur mit JSON.
        """, prompt: """
        Bewerte Foto 1 und Foto 2 getrennt. Die Reihenfolge ist zufällig.
        {"photo_1":{"redness":0-10,"blemishes":Anzahl sichtbarer Pickel und entzündeter Stellen,"dryness":0-10,"shine":0-10},
         "photo_2":{…gleich…},
         "comparable":true oder false,
         "note":"ein kurzer deutscher Satz zu Licht, Winkel und Schärfe"}
        comparable ist false, wenn Licht, Farbstich, Abstand, Schärfe, Make-up oder Bart so verschieden sind, dass sich die Haut nicht fair vergleichen lässt.
        """, images: flipped ? [b, a] : [a, b], maxSide: 1200)

        let from = max(before.date.startOfDay, product.startDate.startOfDay)
        let use = RoutineLogic.adherence(product, from: from, to: after.date, checks: checks)
        let others = items.filter {
            $0.id != product.id && $0.kind == .care && $0.trackFace &&
            $0.startDate > before.date.startOfDay && $0.startDate <= after.date
        }
        var result = ReviewResult(
            before: (flipped ? r.photo_2 : r.photo_1).clean,
            after: (flipped ? r.photo_1 : r.photo_2).clean,
            comparable: r.comparable,
            days: from.days(to: after.date),
            done: use.done, due: use.due,
            confounders: others.map { "\($0.name) (seit \(Fmt.short($0.startDate)))" },
            note: r.note ?? "")
        result.text = (try? await summary(result, product: product.name)) ?? result.fallbackText
        return result
    }

    private static func summary(_ r: ReviewResult, product: String) async throws -> String {
        try await Groq.text(system: """
        Du fasst einen Hautvergleich in höchstens zwei kurzen deutschen Sätzen zusammen und sprichst den Nutzer mit du an. \
        Nutze nur die gelieferten Fakten. Behaupte nie, dass das Produkt die Ursache ist. Keine Diagnose, keine Produktempfehlung, keine Aufzählung.
        """, prompt: """
        Produkt: \(product)
        Ergebnis: \(r.headline), Sicherheit \(r.certainty)
        Veränderung: \(r.fallbackText)
        Einschränkungen: \(r.caveats.joined(separator: " "))
        """)
    }
}
