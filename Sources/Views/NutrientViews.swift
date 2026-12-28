import SwiftUI
import SwiftData

/// Kompakte Karte unter „Essen“: was heute noch am weitesten weg ist.
struct NutrientCard: View {
    let day: Date
    let meals: [Meal]
    @Environment(\.modelContext) private var ctx
    @Query private var items: [Item]
    @Query private var checks: [Check]
    @ObservedObject private var ai = MicroAI.shared
    @AppStorage("sex") private var sex = ""
    @State private var open = ProcessInfo.processInfo.arguments.contains("-naehrstoffe")

    var body: some View {
        let x = Intake.day(day, meals: meals, items: items, checks: checks)
        let p = Profile.current
        let rated = Nutrient.all.compactMap { n in x.ratio(n, p).map { (n, $0) } }
        let over = Nutrient.all.filter { x.over($0) }
        Card {
            CardTitle("Nährstoffe", trailing: rated.isEmpty ? "" : "\(rated.filter { $0.1 >= 1 }.count) von \(rated.count) erreicht")
            if sex.isEmpty {
                Text("Für deine Richtwerte brauche ich Geschlecht und Alter.").foregroundStyle(T.muted)
            } else {
                ForEach(over.prefix(2)) { n in
                    Label("\(n.name) über der Obergrenze", systemImage: "exclamationmark.triangle.fill").font(T.font(14, .medium)).foregroundStyle(T.danger)
                }
                ForEach(rated.sorted { $0.1 < $1.1 }.prefix(3), id: \.0.id) { n, r in
                    HStack(spacing: 16) {
                        Text(n.name).font(T.font(14)).lineLimit(1).frame(width: 128, alignment: .leading)
                        ProgressBar(value: r)
                        Text("\(Int((r * 100).rounded())) %").font(T.font(14, .medium)).monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if ai.working { HStack(spacing: 8) { ProgressView(); Text("Nährstoffe werden zugeordnet").font(T.font(14)).foregroundStyle(T.muted) } }
            if let e = ai.error, !ai.working {
                ErrorNote(text: e)
                Button("Noch einmal versuchen") { Task { await ai.retry(ctx) } }.buttonStyle(OutlineButton())
            }
            Button(sex.isEmpty ? "Richtwerte einstellen" : "Alle Nährstoffe") { open = true }.buttonStyle(OutlineButton())
        }
        .sheet(isPresented: $open) { NutrientSheet(day: day) }
        // Eigener Task: Die Anfrage soll weiterlaufen, wenn sich die Ansicht ändert.
        .task(id: meals.flatMap(\.foods).map(\.name).joined(separator: "|")) { Task { await ai.enrich(ctx) } }
    }
}

struct NutrientSheet: View {
    let day: Date
    @Query private var meals: [Meal]
    @Query private var items: [Item]
    @Query private var checks: [Check]
    @AppStorage("sex") private var sex = ""
    @AppStorage("birthYear") private var birthYear = 0
    @State private var week = false
    @State private var expanded: String?

    var body: some View {
        let x = week ? Intake.average(last: 7, meals: meals, items: items, checks: checks) : Intake.day(day, meals: meals, items: items, checks: checks)
        let p = Profile.current
        SheetFrame(title: "Nährstoffe") {
            HStack(spacing: 8) {
                ChoiceChip(title: Calendar.app.isDateInToday(day) ? "Heute" : Fmt.short(day), on: !week) { week = false }
                ChoiceChip(title: "Schnitt 7 Tage", on: week) { week = true }
            }
            if sex.isEmpty || birthYear == 0 { Card { CardTitle("Deine Richtwerte"); ProfileFields() } }
            Card { MacroRow(macros: x.macros) }
            if week { Text(x.days == 0 ? "In den letzten 7 Tagen wurde nichts erfasst." : "Schnitt aus \(x.days) Tagen mit erfasstem Essen.").font(T.font(14)).foregroundStyle(T.muted) }
            if x.coverage < 0.95, x.macros.kcal > 0 {
                Text("Mikronährstoffe sind erst für \(Int(x.coverage * 100)) % der Kalorien bekannt.").font(T.font(14)).foregroundStyle(T.muted)
            }
            ForEach(Nutrient.Group.allCases, id: \.self) { g in
                Card {
                    CardTitle(g.rawValue)
                    VStack(spacing: 16) { ForEach(Nutrient.all.filter { $0.group == g }) { n in row(n, x, p) } }
                }
            }
            Text("Lebensmittel: Bundeslebensmittelschlüssel 4.0, Max Rubner-Institut (CC BY 4.0), und Open Food Facts. Welcher Eintrag passt, wählt die KI. Selen, Cholin, Koffein und alles, was dort fehlt, sind Schätzungen. NEMs: Etikett. Richtwerte: DGE, bei EPA/DHA und Cholin EFSA. Obergrenzen: EFSA, bei Natrium DGE. Vitamin D gilt ohne Sonne auf der Haut. Bei Kupfer, Mangan, Chrom und Molybdän gilt der untere Wert des DGE-Bereichs, bei Zink mittlere Phytatzufuhr.")
                .font(T.font(12)).foregroundStyle(T.muted)
        }
    }

    private func row(_ n: Nutrient, _ x: Intake, _ p: Profile) -> some View {
        let v = x.total(n.id), target = n.target(p), over = x.over(n), on = expanded == n.id
        return VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy(duration: 0.24)) { expanded = on ? nil : n.id } } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        if over { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(T.danger) }
                        Text(n.name).font(T.font(16))
                        Spacer()
                        Text(n.text(v)).font(T.font(14, .medium)).monospacedDigit()
                        if let target { Text("\(Int((v / target * 100).rounded())) %").font(T.font(14)).foregroundStyle(T.muted).monospacedDigit().frame(width: 48, alignment: .trailing) }
                    }
                    if let target {
                        GeometryReader { g in
                            Capsule().fill(T.ink.opacity(0.14))
                            Capsule().fill(over ? T.danger : T.ink).frame(width: g.size.width * min(1, v / target))
                        }
                        .frame(height: 8)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine).accessibilityHint("Zeigt, woher der Wert kommt")
            if on {
                VStack(alignment: .leading, spacing: 8) {
                    if let target { Text("Richtwert \(n.text(target))" + (n.max.map { ", Obergrenze \(n.text($0))\(n.maxSupplementOnly ? " aus NEMs" : "")" } ?? "")).foregroundStyle(T.muted) }
                    let list = (x.shares[n.id] ?? []).sorted { $0.amount > $1.amount }
                    if list.isEmpty { Text("Noch keine Quelle erfasst.").foregroundStyle(T.muted) }
                    ForEach(list.prefix(6)) { s in HStack { Text(s.name + (s.supplement ? " (NEM)" : "")); Spacer(); Text(n.text(s.amount)).monospacedDigit() } }
                }
                .font(T.font(14)).padding(16).frame(maxWidth: .infinity, alignment: .leading).well()
            }
        }
    }
}

/// Geschlecht, Geburtsjahr und Größe.
struct ProfileFields: View {
    @AppStorage("sex") private var sex = ""
    @AppStorage("birthYear") private var birthYear = 0
    @AppStorage("heightCm") private var height = 0.0
    @State private var year = ""
    @State private var cm = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                ChoiceChip(title: "Männlich", on: sex == "male") { sex = "male" }
                ChoiceChip(title: "Weiblich", on: sex == "female") { sex = "female" }
            }
            LineField(label: "Geburtsjahr", text: $year, hint: "z. B. 1995").keyboardType(.numberPad)
            LineField(label: "Größe in cm", text: $cm, hint: "z. B. 180").keyboardType(.decimalPad)
        }
        .onAppear {
            year = birthYear > 0 ? "\(birthYear)" : ""
            cm = height > 0 ? Fmt.kg(height) : ""
        }
        .onChange(of: year) { _, v in
            let now = Calendar.app.component(.year, from: .now)
            if let y = Int(v), (now - 110...now - 10).contains(y) { birthYear = y } else if v.isEmpty { birthYear = 0 }
        }
        .onChange(of: cm) { _, v in if let h = Fmt.number(v), (100...230).contains(h) { height = h } else if v.isEmpty { height = 0 } }
    }
}

/// Nährstoffe pro Einnahme bei einem NEM: vom Etikett lesen oder selbst eintragen.
struct LabelEditor: View {
    @Binding var values: [String: Double]
    let serving: String
    @State private var busy = false
    @State private var basis = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Nährstoffe pro Einnahme")
            Text("Fotografiere die Nährwerttabelle auf der Rückseite. Beim Abhaken zählen die Werte in deine Tagesbilanz.").font(T.font(14)).foregroundStyle(T.muted)
            PhotoSource(cameraTitle: "Tabelle fotografieren") { img in Task { await read(img) } }.disabled(busy)
            if busy { HStack(spacing: 8) { ProgressView(); Text("KI liest die Tabelle").foregroundStyle(T.muted) } }
            if let error { ErrorNote(text: error) }
            if !basis.isEmpty { Text("Gelesen für: \(basis). Bitte mit dem Etikett vergleichen.").font(T.font(14, .medium)) }
            ForEach(Nutrient.all.filter { values[$0.id] != nil }) { n in
                HStack(spacing: 8) {
                    Text(n.name).font(T.font(16)).lineLimit(1)
                    Spacer()
                    AmountField(value: Binding(get: { values[n.id] ?? 0 }, set: { values[n.id] = $0 }), label: n.name)
                    Text(n.unit).font(T.font(14)).foregroundStyle(T.muted).frame(width: 32, alignment: .leading)
                    Button { values[n.id] = nil } label: { Image(systemName: "xmark").font(.system(size: 12)).frame(width: 40, height: 48).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("\(n.name) entfernen")
                }
            }
            Menu {
                ForEach(Nutrient.Group.allCases, id: \.self) { g in
                    Menu(g.rawValue) { ForEach(Nutrient.all.filter { $0.group == g && values[$0.id] == nil }) { n in Button(n.name) { values[n.id] = 0 } } }
                }
            } label: { Text("Nährstoff hinzufügen").font(T.font(14, .medium)).underline().frame(minHeight: 48) }
        }
    }

    private func read(_ img: UIImage) async {
        error = nil; busy = true
        defer { busy = false }
        do {
            let r = try await MicroAI.label(img, serving: serving)
            values = r.values
            basis = r.basis
        } catch { self.error = error.localizedDescription }
    }
}

private struct AmountField: View {
    @Binding var value: Double
    let label: String
    @State private var text = ""
    @FocusState private var on: Bool
    var body: some View {
        TextField("0", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($on)
            .padding(.horizontal, 8).frame(width: 88, height: 48).well(T.small).accessibilityLabel(label)
            .onAppear { text = value == 0 ? "" : Fmt.kg(value) }
            .onChange(of: text) { _, t in if on { value = Fmt.number(t).map { max(0, $0) } ?? 0 } }
            .onChange(of: value) { _, v in if !on { text = v == 0 ? "" : Fmt.kg(v) } }
    }
}
