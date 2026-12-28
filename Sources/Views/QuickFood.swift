import SwiftUI
import SwiftData
import VisionKit
import AVFoundation

/// Häufiges mit einem Tipp: wie gestern, Favoriten, oft Gegessenes, Barcode und Suche.
struct QuickFood: View {
    let day: Date
    let meals: [Meal]
    let suggestion: String
    let open: (MealStart) -> Void
    @Environment(\.modelContext) private var ctx
    @State private var last: (meal: Meal, due: Due?)?

    private struct Entry: Identifiable { let id: String; let label: String; let title: String; let foods: [Food] }

    private func signature(_ f: [Food]) -> String { f.map(\.name).sorted().joined(separator: "|") }

    private var entries: [Entry] {
        let today = meals.filter { Calendar.app.isDate($0.date, inSameDayAs: day) }
        let titles = Set(today.map(\.title))
        var seen = Set(today.map { signature($0.foods) }), out: [Entry] = []
        func add(_ m: Meal, _ label: String, _ title: String) {
            let f = m.foods, s = signature(f)
            guard !f.isEmpty, seen.insert(s).inserted else { return }
            out.append(Entry(id: m.id, label: label, title: title, foods: f))
        }
        let before = meals.filter { Calendar.app.isDate($0.date, inSameDayAs: day.adding(days: -1)) }
        for m in before.sorted(by: { ($0.title == suggestion ? 0 : 1, $0.date) < ($1.title == suggestion ? 0 : 1, $1.date) }) where !titles.contains(m.title) {
            add(m, "\(m.title) wie gestern", m.title)
        }
        out = Array(out.prefix(2))
        for m in meals.reversed() where m.favorite { add(m, m.title, m.title) }
        let recent = meals.filter { $0.date > day.adding(days: -60) }
        let often = Dictionary(grouping: recent) { signature($0.foods) }.filter { $0.value.count >= 3 }.sorted { ($0.value.count, $0.key) > ($1.value.count, $1.key) }
        for (_, list) in often.prefix(3) { if let m = list.max(by: { $0.date < $1.date }) { add(m, "\(m.title), \(list.count) Mal", m.title) } }
        return Array(out.prefix(5))
    }

    var body: some View {
        Card {
            CardTitle("Schnell eintragen")
            if let last {
                HStack {
                    Label("\(last.meal.title) eingetragen", systemImage: "checkmark").font(T.font(14, .medium))
                    Spacer()
                    Button("Rückgängig", action: undo).font(T.font(14)).underline().frame(minHeight: 48)
                }
            }
            ForEach(entries) { e in
                Button { log(e) } label: {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(e.label).font(T.font(16, .medium))
                            Text(e.foods.map(\.name).joined(separator: ", ")).font(T.font(14)).foregroundStyle(T.muted).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Text("\(Fmt.int(Macros(e.foods).kcal)) kcal").font(T.font(14)).monospacedDigit()
                        Image(systemName: "plus").font(.system(size: 14, weight: .medium))
                    }
                    .multilineTextAlignment(.leading).padding(16).frame(maxWidth: .infinity, alignment: .leading).well().contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Trägt die Mahlzeit sofort ein")
            }
            if entries.isEmpty { Text("Mahlzeiten mit Stern und oft Gegessenes erscheinen hier und lassen sich mit einem Tipp eintragen.").font(T.font(14)).foregroundStyle(T.muted) }
            HStack(spacing: 8) {
                Button("Barcode") { open(MealStart(title: suggestion, day: day, mode: .scan)) }.buttonStyle(OutlineButton())
                Button("Suchen") { open(MealStart(title: suggestion, day: day, mode: .search)) }.buttonStyle(OutlineButton())
            }
        }
        .sensoryFeedback(.success, trigger: last?.meal.id) { _, new in new != nil }
        .onChange(of: day) { _, _ in last = nil }
    }

    private func log(_ e: Entry) {
        let today = Calendar.app.isDateInToday(day)
        let m = Meal(date: today ? .now : Calendar.app.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day, title: e.title, photoFile: nil, foods: e.foods)
        ctx.insert(m)
        do { try ctx.save() } catch { ctx.delete(m); return }
        let due = RoutineLogic.completeMeal(e.title, day: day, in: ctx)
        if today { Reminders.askAfterMeal(e.title) }
        withAnimation(.snappy(duration: 0.24)) { last = (m, due) }
    }

    private func undo() {
        guard let l = last else { return }
        last = nil
        if let d = l.due { RoutineLogic.set(false, d, day: day, checks: (try? ctx.fetch(FetchDescriptor<Check>())) ?? [], in: ctx) }
        ctx.delete(l.meal)
        try? ctx.save()
    }
}

/// Suche in der eingebauten Nährwertdatenbank, funktioniert ohne Internet.
struct FoodSearch: View {
    var title = "Lebensmittel suchen"
    @State var query = ""
    let onPick: (BLSFood) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var hits: [BLSFood] = []
    @State private var searched = false
    @FocusState private var focus: Bool

    var body: some View {
        SheetFrame(title: title) {
            TextField("z. B. Haferflocken", text: $query).font(T.font(16)).padding(.horizontal, 16).frame(minHeight: 56).well()
                .focused($focus).autocorrectionDisabled().accessibilityLabel("Suchbegriff")
            if hits.isEmpty, searched, query.count > 1 { Text("Nichts gefunden. Versuch es mit einem einfacheren Wort.").foregroundStyle(T.muted) }
            LazyVStack(spacing: 0) {
                ForEach(hits) { f in
                    Button { onPick(f); dismiss() } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(f.name).font(T.font(16))
                            Text("\(Fmt.int(f.kcal)) kcal, \(Fmt.one(f.protein)) g Eiweiß, \(Fmt.one(f.carbs)) g Kohlenhydrate, \(Fmt.one(f.fat)) g Fett je 100 g").font(T.font(12)).foregroundStyle(T.muted)
                        }
                        .multilineTextAlignment(.leading).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 64, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Hairline()
                }
            }
            Text("Quelle: Max Rubner-Institut, Bundeslebensmittelschlüssel 4.0 (CC BY 4.0)").font(T.font(12)).foregroundStyle(T.muted)
        }
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-suche") { query = "Lachs gebraten" }
            focus = query.isEmpty
        }
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let q = query, db = await BLS.ready()
            let r = await Task.detached { db.search(q) }.value
            guard !Task.isCancelled else { return }
            hits = r; searched = true
        }
    }
}

struct BarcodeSheet: View {
    let onFood: (Food) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var busy = false
    @State private var error: String?
    @State private var camera: Bool?

    var body: some View {
        SheetFrame(title: "Barcode") {
            if camera == true {
                CodeScanner { c in if !busy, code != c { code = c; Task { await look(c) } } }
                    .frame(height: 280).rounded().accessibilityLabel("Kamera für Barcodes")
                Text("Halte den Barcode ins Bild.").font(T.font(14)).foregroundStyle(T.muted)
            } else if camera == false {
                Text("Die Kamera steht nicht bereit. Erlaube sie in den iPhone-Einstellungen oder tippe die Nummer ein.").foregroundStyle(T.muted)
            }
            LineField(label: "Nummer unter dem Barcode", text: $code, hint: "z. B. 4006381333931").keyboardType(.numberPad)
            if busy { HStack(spacing: 8) { ProgressView(); Text("Produkt wird gesucht").foregroundStyle(T.muted) } }
            if let error { ErrorNote(text: error) }
            Text("Produktdaten: Open Food Facts, eine offene Datenbank von Freiwilligen. Vergleich ungewöhnliche Werte mit der Packung.").font(T.font(12)).foregroundStyle(T.muted)
        } footer: {
            Button("Suchen") { Task { await look(code) } }.buttonStyle(PrimaryButton()).disabled(busy || code.count < 8)
        }
        .task {
            guard DataScannerViewController.isSupported else { camera = false; return }
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined { _ = await AVCaptureDevice.requestAccess(for: .video) }
            camera = DataScannerViewController.isAvailable
        }
    }

    private func look(_ c: String) async {
        busy = true; error = nil
        defer { busy = false }
        do { onFood(try await Barcode.product(c)); dismiss() } catch { self.error = error.localizedDescription }
    }
}

private struct CodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let c = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])], isHighlightingEnabled: true)
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: DataScannerViewController, context: Context) {
        context.coordinator.onCode = onCode
        if !c.isScanning { try? c.startScanning() }
    }
    static func dismantleUIViewController(_ c: DataScannerViewController, coordinator: Coordinator) { c.stopScanning() }
    func makeCoordinator() -> Coordinator { Coordinator(onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onCode: (String) -> Void
        init(_ f: @escaping (String) -> Void) { onCode = f }
        func dataScanner(_ s: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
            for i in added { if case .barcode(let b) = i, let v = b.payloadStringValue { onCode(v); return } }
        }
    }
}
