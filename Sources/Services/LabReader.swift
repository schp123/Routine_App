import UIKit
import Vision
import PDFKit

/// Texterkennung auf dem Gerät. Der Befund verlässt das iPhone nicht.
enum LabReader {
    static func read(_ image: UIImage) async throws -> [LabDraft] { LabParser.parse(try await rows(image)) }

    static func read(pdf url: URL) async throws -> [LabDraft] {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        guard let doc = PDFDocument(url: url), !doc.isLocked else { throw AppError("Das PDF ließ sich nicht öffnen. Ist es mit einem Passwort geschützt?") }
        var all: [String] = []
        for i in 0..<min(doc.pageCount, 8) {
            guard let p = doc.page(at: i) else { continue }
            let b = p.bounds(for: .mediaBox), k = 2200 / max(b.width, b.height, 1)
            all += try await rows(p.thumbnail(of: CGSize(width: b.width * k, height: b.height * k), for: .mediaBox))
        }
        return LabParser.parse(all)
    }

    private static func rows(_ image: UIImage) async throws -> [String] {
        // Aufrecht zeichnen, damit die Lage der Wörter stimmt.
        let upright = UIGraphicsImageRenderer(size: image.size).image { _ in image.draw(in: CGRect(origin: .zero, size: image.size)) }
        guard let cg = upright.cgImage else { throw AppError("Das Bild ließ sich nicht lesen.") }
        return try await Task.detached {
            let r = VNRecognizeTextRequest()
            r.recognitionLevel = .accurate
            r.usesLanguageCorrection = false
            r.recognitionLanguages = ["de-DE", "en-US"]
            try VNImageRequestHandler(cgImage: cg).perform([r])
            let words = (r.results ?? []).compactMap { o in o.topCandidates(1).first.map { (o.boundingBox, $0.string) } }.sorted { $0.0.midY > $1.0.midY }
            // Wörter auf gleicher Höhe bilden eine Tabellenzeile.
            var lines: [[(CGRect, String)]] = []
            for w in words {
                if let last = lines.last?.last, abs(last.0.midY - w.0.midY) < min(last.0.height, w.0.height) * 0.55 { lines[lines.count - 1].append(w) } else { lines.append([w]) }
            }
            return lines.map { $0.sorted { $0.0.minX < $1.0.minX }.map(\.1).joined(separator: "   ") }
        }.value
    }

    /// Zeichnet einen Befund, liest ihn wieder ein und prüft das Ergebnis. Nur im Simulator-Test.
    static func selfTest() {
        Task {
            let rows = [("Ferritin", "85", "µg/l", "30 - 400"), ("25-OH-Vitamin D", "18,4", "ng/ml", "30 - 100"), ("Vitamin B12", "312", "ng/l", "200 - 1000"), ("TSH", "1,85", "mU/l", "0,27 - 4,20")]
            let img = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 700)).image { c in
                UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 0, width: 1200, height: 700))
                let a: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 34)]
                for (i, r) in rows.enumerated() { for (j, t) in [r.0, r.1, r.2, r.3].enumerated() { (t as NSString).draw(at: CGPoint(x: [60, 480, 680, 880][j], y: 80 + i * 90), withAttributes: a) } }
            }
            do {
                let d = try await read(img)
                print("SELBSTTEST Texterkennung: \(d.count == 4 && d.contains { $0.marker == "vitd" && $0.value == 18.4 && $0.low == 30 } ? "ok" : "FEHLER \(d)")")
            } catch { print("SELBSTTEST Texterkennung: FEHLER \(error)") }
        }
    }
}
