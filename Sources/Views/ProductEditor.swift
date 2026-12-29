import SwiftUI
import SwiftData

struct ProductEditor: View {
    let item: Item?
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [Item]
    @Query private var checks: [Check]

    @State private var photo: UIImage?
    @State private var name = ""
    @State private var detail = ""
    @State private var kind: Kind = .care
    @State private var slots: Set<Slot> = [.morning]
    @State private var weekdays: Set<Int> = []
    @State private var symbol = SymbolSpec(shape: .tube)
    @State private var start = Date()
    @State private var micros: [String: Double] = [:]
    @State private var pack = ""
    @State private var dose = ""
    @State private var left = ""
    /// Bestand beim Öffnen, damit nur echte Änderungen neu zählen.
    @State private var leftBefore = ""
    @State private var busy = false
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var loaded = false

    private var isProduct: Bool { kind == .supplement || kind == .medication || kind == .care }
    private let week: [(Int, String)] = [(2, "Mo"), (3, "Di"), (4, "Mi"), (5, "Do"), (6, "Fr"), (7, "Sa"), (1, "So")]

    var body: some View {
        SheetFrame(title: item == nil ? "Neues Produkt" : "Bearbeiten") {
            if isProduct { scan }
            LineField(label: "Name", text: $name, hint: isProduct ? "z. B. Vitamin D3" : "Name")
            LineField(label: "Zusatz", text: $detail, hint: isProduct ? "z. B. 1 Kapsel" : "Optional")
            if isProduct {
                choice("Art", [Kind.supplement, .medication, .care].map { k in (k.title, kind == k, { kind = k }) })
                LineField(label: "Kürzel auf dem Symbol", text: Binding(get: { symbol.mark }, set: { symbol.mark = String($0.prefix(3)) }), hint: "z. B. D3")
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle("Form")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(PackShape.allCases) { s in ChoiceChip(title: s.title, on: symbol.shape == s) { symbol.shape = s } }
                    }
                    HStack(spacing: 16) {
                        color("Deckel", \.cap); color("Behälter", \.body); color("Etikett", \.label)
                    }
                    .padding(.top, 8)
                }
            }
            if kind == .supplement { LabelEditor(values: $micros, serving: detail) }
            if kind == .medication { Text("Trag Name und Wirkstoff ein, zum Beispiel „L-Thyroxin 75“. Dann prüft der NEM-Check die Wechselwirkungen mit deinen NEMs.").font(T.font(14)).foregroundStyle(T.muted) }
            if kind == .supplement || kind == .medication { StockEditor(pack: $pack, dose: $dose, left: $left) }
            choice("Wann", Slot.allCases.map { s in
                (s.title, slots.contains(s), { if slots.contains(s) { slots.remove(s) } else { slots.insert(s) } })
            })
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("An welchen Tagen")
                HStack(spacing: 8) {
                    ForEach(week, id: \.0) { d in
                        ChoiceChip(title: d.1, on: weekdays.isEmpty || weekdays.contains(d.0)) { toggleDay(d.0) }
                    }
                }
            }
            DatePicker("In Benutzung seit", selection: $start, in: ...Date(), displayedComponents: .date)
                .font(T.font(14, .semibold)).environment(\.locale, Fmt.de)
            if let item { usage(item) }
        } footer: {
            Button(item == nil ? "Zur Routine hinzufügen" : "Speichern", action: save)
                .buttonStyle(PrimaryButton())
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || slots.isEmpty || busy)
        }
        .interactiveDismissDisabled(busy)
        .onAppear(perform: load)
        .confirmationDialog("„\(name)“ löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive, action: delete)
        } message: { Text("Auch die Haken dazu werden entfernt.") }
    }

    private var scan: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    T.photo.frame(height: 184)
                        .overlay {
                            if let photo { Image(uiImage: photo).resizable().scaledToFill() }
                            else { Text("Noch kein Foto").font(T.font(14)).foregroundStyle(Color(hex: "#55554F")) }
                        }
                        .rounded()
                    Text("Dein Foto").font(T.font(12)).foregroundStyle(T.muted)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ZStack {
                        T.tile
                        if busy { ProgressView() } else { PackSymbol(spec: symbol).padding(.vertical, 16) }
                    }
                    .frame(height: 184).rounded()
                    Text(busy ? "KI liest das Etikett" : "Symbol in der App").font(T.font(12)).foregroundStyle(T.muted)
                }
            }
            PhotoSource(cameraTitle: photo == nil ? "Produkt fotografieren" : "Neu fotografieren") { img in
                photo = img
                Task { await read(img) }
            }
            .disabled(busy)
            if !AIConfig.hasKey {
                Text("Ohne Groq-Key (Einstellungen) bleibt das Foto erhalten, Name und Symbol wählst du selbst.").font(T.font(12)).foregroundStyle(T.muted)
            }
            if let error { ErrorNote(text: error) }
        }
    }

    private func choice(_ title: String, _ list: [(String, Bool, () -> Void)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title)
            HStack(spacing: 8) {
                ForEach(Array(list.enumerated()), id: \.offset) { _, c in ChoiceChip(title: c.0, on: c.1, action: c.2) }
            }
        }
    }

    private func color(_ title: String, _ path: WritableKeyPath<SymbolSpec, String>) -> some View {
        ColorPicker(selection: Binding(get: { Color(hex: symbol[keyPath: path]) }, set: { symbol[keyPath: path] = $0.hexString }), supportsOpacity: false) {
            Text(title).font(T.font(14))
        }
    }

    private func usage(_ item: Item) -> some View {
        let from = max(item.startDate, Date().adding(days: -29))
        let a = RoutineLogic.adherence(item, from: from, to: .now, checks: checks)
        return VStack(alignment: .leading, spacing: 16) {
            Hairline()
            Text("Letzte 30 Tage: \(a.done) von \(a.due) Mal erledigt").font(T.font(14))
            Button(item.endDate == nil ? "Ab heute pausieren" : "Wieder aufnehmen") {
                item.endDate = item.endDate == nil ? Date().startOfDay : nil
                try? ctx.save()
                dismiss()
            }
            .buttonStyle(OutlineButton())
            Button("Löschen", role: .destructive) { confirmDelete = true }.font(T.font(14)).foregroundStyle(T.danger).frame(minHeight: 48)
        }
    }

    private func toggleDay(_ d: Int) {
        var set = weekdays.isEmpty ? Set(1...7) : weekdays
        if set.contains(d) { set.remove(d) } else { set.insert(d) }
        weekdays = set.count == 7 || set.isEmpty ? [] : set
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let item else { return }
        name = item.name; detail = item.detail; kind = item.kind
        slots = Set(item.slots); weekdays = Set(item.weekdays)
        symbol = item.symbol; start = item.startDate
        photo = PhotoStore.load(item.photoFile)
        micros = item.micros
        pack = item.packSize.map { Fmt.kg($0) } ?? ""; dose = item.perDose.map { Fmt.kg($0) } ?? ""
        left = item.stock(checks).map { Fmt.kg($0) } ?? ""; leftBefore = left
    }

    private func read(_ img: UIImage) async {
        error = nil
        guard AIConfig.hasKey else { return }
        busy = true
        defer { busy = false }
        do {
            let r = try await Recognize.product(img)
            if !r.name.isEmpty { name = r.name }
            if !r.detail.isEmpty { detail = r.detail }
            kind = r.kind
            symbol = r.symbol
            if r.name.isEmpty { error = "Das Etikett war nicht lesbar. Trag den Namen kurz selbst ein." }
        } catch { self.error = error.localizedDescription }
    }

    private func save() {
        let target: Item
        if let item { target = item } else {
            let order = (items.filter { $0.kind == .supplement || $0.kind == .medication || $0.kind == .care }.map(\.order).max() ?? -1) + 1
            target = Item(name: "", kind: kind, slots: [], order: min(order, 99))
            ctx.insert(target)
        }
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.detail = detail.trimmingCharacters(in: .whitespaces)
        target.kind = kind
        target.slots = Array(slots)
        target.weekdays = Array(weekdays)
        target.symbol = symbol
        target.micros = kind == .supplement ? micros.filter { $0.value > 0 } : [:]
        target.startDate = start.startOfDay
        func amount(_ s: String) -> Double? { Fmt.number(s).flatMap { $0 >= 0 && $0 < 100_000 ? $0 : nil } }
        if kind == .supplement || kind == .medication {
            // Bestand festschreiben, bevor sich die Menge pro Einnahme ändert.
            let old = target.stock(checks)
            let newDose = amount(dose).flatMap { $0 > 0 ? $0 : nil }
            let doseChanged = newDose != target.perDose
            target.packSize = amount(pack).flatMap { $0 > 0 ? $0 : nil }
            target.perDose = newDose
            if left != leftBefore || target.stockLeft == nil {
                target.stockLeft = amount(left) ?? (left.isEmpty && leftBefore.isEmpty ? target.packSize : nil)
                target.stockDate = target.stockLeft == nil ? nil : .now
            } else if doseChanged { target.stockLeft = old; target.stockDate = .now }
        } else { target.stockLeft = nil; target.stockDate = nil }
        if let photo, photo !== PhotoStore.load(target.photoFile), let file = try? PhotoStore.save(photo) {
            PhotoStore.delete(target.photoFile)
            target.photoFile = file
        }
        do { try ctx.save() } catch { self.error = "Speichern hat nicht geklappt."; return }
        dismiss()
    }

    private func delete() {
        guard let item else { return }
        let id = item.id
        checks.filter { $0.itemID == id }.forEach { ctx.delete($0) }
        PhotoStore.delete(item.photoFile)
        dismiss()
        ctx.delete(item)
        try? ctx.save()
    }
}

extension Color {
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func p(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", p(r), p(g), p(b))
    }
}
