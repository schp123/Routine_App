import SwiftUI
import SwiftData
import Charts
import UniformTypeIdentifiers

/// Neuester Wert je Marker, Auffälliges zuerst.
private func latest(_ all: [LabValue]) -> [LabValue] {
    Dictionary(grouping: all.filter { $0.info != nil }, by: \.marker).values.compactMap { $0.max { $0.date < $1.date } }
        .sorted { ($0.state == .ok ? 1 : 0, $0.info!.name) < ($1.state == .ok ? 1 : 0, $1.info!.name) }
}

struct LabCard: View {
    @Query private var values: [LabValue]
    @AppStorage("sex") private var sex = ""
    @State private var open = ProcessInfo.processInfo.arguments.contains("-labor")

    var body: some View {
        let _ = sex
        let list = latest(values), odd = list.filter { $0.state != .ok }
        Card {
            CardTitle("Blutwerte", trailing: list.isEmpty ? "" : odd.isEmpty ? "Alle im Bereich" : "\(odd.count) auffällig")
            if list.isEmpty { Text("Trag Werte wie Ferritin, Vitamin D oder B12 ein und sieh, ob deine NEMs wirken.").font(T.font(14)).foregroundStyle(T.muted) }
            ForEach(odd.prefix(3), id: \.id) { v in
                HStack { Label(v.info!.name, systemImage: v.state == .low ? "arrow.down" : "arrow.up"); Spacer(); Text(v.info!.text(v.value)).monospacedDigit() }.font(T.font(14, .medium)).foregroundStyle(T.danger)
            }
            Button(list.isEmpty ? "Blutwerte eintragen" : "Alle Blutwerte") { open = true }.buttonStyle(OutlineButton())
        }
        .sheet(isPresented: $open) { LabSheet() }
    }
}

struct LabSheet: View {
    @Query private var values: [LabValue]
    @AppStorage("coachLabs") private var coach = false
    @AppStorage("sex") private var sex = ""
    @State private var adding = ProcessInfo.processInfo.arguments.contains("-befund")
    @State private var detail: Marker?

    var body: some View {
        let _ = sex
        let list = latest(values)
        SheetFrame(title: "Blutwerte") {
            if list.isEmpty {
                Text("Noch keine Werte. Fotografiere deinen Laborbefund oder öffne ihn als PDF.").foregroundStyle(T.muted)
            }
            ForEach(list, id: \.id) { v in
                let m = v.info!
                Button { detail = m } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(m.name).font(T.font(16, .medium)); Spacer()
                            Text(m.text(v.value)).font(T.font(16, .medium)).monospacedDigit()
                        }
                        SpanBar(value: v.value, span: v.span)
                        HStack {
                            Text(v.state.title).foregroundStyle(v.state == .ok ? T.muted : T.danger); Spacer()
                            Text(v.date.formatted(.dateTime.day().month(.abbreviated).year().locale(Fmt.de))).foregroundStyle(T.muted)
                        }
                        .font(T.font(12))
                    }
                    .padding(16).well().contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityElement(children: .combine)
            }
            if !values.isEmpty {
                Toggle(isOn: $coach) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Coach darf Blutwerte und Medikamente nutzen").font(T.font(14, .semibold))
                        Text("Nur dann gehen sie bei einer Frage an Groq").font(T.font(14)).foregroundStyle(T.muted)
                    }
                }
            }
            Text("Es gilt der Bereich deines Labors. Fehlt er, zeige ich einen typischen Bereich für Erwachsene (Uniklinik Bonn, MHH Hannover, Vitamin D nach RKI). Ein Wert außerhalb ist keine Diagnose, besprich ihn in der Arztpraxis.").font(T.font(12)).foregroundStyle(T.muted)
        } footer: { Button("Werte hinzufügen") { adding = true }.buttonStyle(PrimaryButton()) }
        .sheet(isPresented: $adding) { LabEntrySheet() }
        .sheet(item: $detail) { LabDetail(marker: $0) }
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-marker") else { return }
            try? await Task.sleep(for: .seconds(12))
            print("SELBSTTEST Detail wird geöffnet")
            detail = Marker.byID["vitd"]
            try? await Task.sleep(for: .seconds(4))
            print("SELBSTTEST Detail offen, App reagiert")
        }
    }
}

/// Lage des Werts zum Referenzbereich.
private struct SpanBar: View {
    let value: Double
    let span: Marker.Span
    var body: some View {
        let lo = span.low ?? 0, hi = span.high ?? max(lo * 2.5, value * 1.2), w = max(hi - lo, 0.0001)
        let from = max(0, lo - w * 0.4), to = max(hi + w * 0.4, 0.0001)
        GeometryReader { g in
            let x = { (v: Double) in g.size.width * min(1, max(0, (v - from) / (to - from))) }
            Capsule().fill(T.ink.opacity(0.1))
            Capsule().fill(Grade.green.color.opacity(0.5)).frame(width: max(8, x(hi) - x(lo))).offset(x: x(lo))
            Circle().fill(T.ink).overlay(Circle().strokeBorder(.white, lineWidth: 2)).frame(width: 16, height: 16).offset(x: min(max(0, x(value) - 8), g.size.width - 16), y: -4)
        }
        .frame(height: 8).padding(.vertical, 4).accessibilityHidden(true)
    }
}

struct LabDetail: View {
    let marker: Marker
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \LabValue.date) private var all: [LabValue]
    @Query private var items: [Item]

    var body: some View {
        let list = all.filter { $0.marker == marker.id }, span = list.last?.span ?? marker.span(.current)
        let sup = marker.substance.flatMap { Substance.byID[$0] }.map { s in items.filter { $0.kind == .supplement && s.isIn($0) } } ?? []
        SheetFrame(title: marker.name) {
            if let last = list.last {
                VStack(alignment: .leading, spacing: 4) {
                    Text(marker.text(last.value)).font(T.font(40, .medium)).tracking(-1.2)
                    Text(last.state.title + ", " + spanText(span)).foregroundStyle(last.state == .ok ? T.muted : T.danger).font(T.font(14))
                }
            }
            if list.count > 1, !ProcessInfo.processInfo.arguments.contains("-ohnechart") {
                Chart {
                    if let first = list.first, let last = list.last {
                        RectangleMark(xStart: .value("Von", first.date), xEnd: .value("Bis", last.date), yStart: .value("Unten", span.low ?? 0), yEnd: .value("Oben", span.high ?? (list.map(\.value).max() ?? 0) * 1.1))
                            .foregroundStyle(Grade.green.color.opacity(0.16))
                        ForEach(sup.filter { $0.startDate > first.date && $0.startDate < last.date }) { i in
                            RuleMark(x: .value("Start", i.startDate)).foregroundStyle(T.muted).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                .annotation(position: .top, alignment: .center) { Text(i.name).font(T.font(12)).foregroundStyle(T.muted) }
                        }
                    }
                    ForEach(list, id: \.id) { v in
                        LineMark(x: .value("Tag", v.date), y: .value(marker.name, v.value)).foregroundStyle(T.ink)
                        PointMark(x: .value("Tag", v.date), y: .value(marker.name, v.value)).foregroundStyle(T.ink)
                    }
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits).locale(Fmt.de)) } }
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { AxisGridLine().foregroundStyle(T.line); AxisValueLabel(format: FloatingPointFormatStyle<Double>().locale(Fmt.de)) } }
                .frame(height: 208).padding(.top, 8)
            }
            ForEach(sup) { i in Text(effect(i, list)).font(T.font(14)).padding(16).frame(maxWidth: .infinity, alignment: .leading).well() }
            if !marker.hint.isEmpty { Text(marker.hint).font(T.font(14)).foregroundStyle(T.muted) }
            SectionTitle("Messungen")
            ForEach(list.reversed(), id: \.id) { v in
                HStack {
                    Text(v.date.formatted(.dateTime.day().month(.wide).year().locale(Fmt.de))); Spacer()
                    Text(marker.text(v.value)).monospacedDigit().foregroundStyle(v.state == .ok ? T.ink : T.danger)
                    Button {
                        let final = list.count == 1
                        ctx.delete(v); try? ctx.save()
                        if final { dismiss() }
                    } label: { Image(systemName: "trash").font(.system(size: 14)).frame(width: 48, height: 48).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Messung löschen")
                }
            }
        }
    }

    private func spanText(_ s: Marker.Span) -> String {
        switch (s.low, s.high) {
        case let (l?, h?): "Referenz \(marker.number(l)) bis \(marker.text(h))"
        case let (l?, nil): "Referenz ab \(marker.text(l))"
        case let (nil, h?): "Referenz bis \(marker.text(h))"
        default: "kein Bereich bekannt"
        }
    }

    private func effect(_ i: Item, _ list: [LabValue]) -> String {
        let since = "\(i.name) seit \(i.startDate.formatted(.dateTime.day().month(.wide).year().locale(Fmt.de)))"
        let before = list.last { $0.date <= i.startDate }, after = list.last { $0.date > i.startDate.adding(days: 28) }
        if let b = before, let a = after {
            let d = a.value - b.value, same = abs(d) < max(abs(b.value) * 0.1, 0.0001)
            return "\(since): von \(marker.number(b.value)) auf \(marker.text(a.value)). " + (same ? "Das ist kaum verändert." : "Ein \(d > 0 ? "Anstieg" : "Rückgang") um \(Int((abs(d) / max(b.value, 0.0001) * 100).rounded())) %. Auch Ernährung, Jahreszeit und Messmethode spielen mit.")
        }
        if after != nil { return "\(since). Aus der Zeit davor gibt es keinen Wert zum Vergleichen." }
        return "\(since). Seitdem wurde noch nicht neu gemessen. Aussagekräftig ist ein Wert meist nach etwa 3 Monaten."
    }
}

struct LabEntrySheet: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var drafts: [LabDraft] = []
    @State private var busy = false
    @State private var importing = false
    @State private var scanned = false
    @State private var error: String?

    private var ready: Bool { !drafts.isEmpty && drafts.allSatisfy { ($0.value ?? -1) >= 0 } }

    var body: some View {
        SheetFrame(title: "Werte hinzufügen") {
            DatePicker("Blutabnahme am", selection: $date, in: ...Date(), displayedComponents: .date).font(T.font(14, .semibold)).environment(\.locale, Fmt.de)
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Befund einlesen")
                PhotoSource(cameraTitle: "Fotografieren") { img in run { try await LabReader.read(img) } }
                Button("PDF öffnen") { importing = true }.buttonStyle(OutlineButton())
                Text("Das Lesen passiert auf deinem iPhone. Foto und PDF werden weder verschickt noch gespeichert.").font(T.font(12)).foregroundStyle(T.muted)
            }
            .disabled(busy)
            if busy { HStack(spacing: 8) { ProgressView(); Text("Befund wird gelesen").foregroundStyle(T.muted) } }
            if let error { ErrorNote(text: error) }
            if scanned, !drafts.isEmpty { Text("Bitte vergleiche jede Zahl und Einheit mit dem Befund.").font(T.font(14, .medium)) }
            ForEach($drafts) { $d in row($d) }
            Menu {
                ForEach(Marker.all.filter { m in !drafts.contains { $0.marker == m.id } }) { m in Button(m.name) { drafts.append(LabDraft(marker: m.id, value: nil, unit: m.unit)) } }
            } label: { Text("Wert von Hand hinzufügen").font(T.font(16, .medium)).frame(maxWidth: .infinity, minHeight: 48).glassCapsule() }
        } footer: { Button("Speichern", action: save).buttonStyle(PrimaryButton()).disabled(!ready || busy) }
        .interactiveDismissDisabled(busy || !drafts.isEmpty)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { r in
            if case .success(let url) = r { run { try await LabReader.read(pdf: url) } }
        }
    }

    private func row(_ d: Binding<LabDraft>) -> some View {
        let m = Marker.byID[d.wrappedValue.marker]!
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(m.name).font(T.font(16, .medium)); Spacer()
                Button { drafts.removeAll { $0.id == d.wrappedValue.id } } label: { Image(systemName: "xmark").font(.system(size: 12)).frame(width: 48, height: 40).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("\(m.name) entfernen")
            }
            HStack(spacing: 8) {
                LabField(label: "\(m.name), Wert", hint: "Wert", value: d.value)
                Menu { ForEach(m.units, id: \.self) { u in Button(u) { d.wrappedValue.unit = u; d.wrappedValue.unsure = false } } } label: {
                    HStack(spacing: 4) { Text(d.wrappedValue.unit); if m.units.count > 1 { Image(systemName: "chevron.down").font(.system(size: 10)) } }.font(T.font(14)).frame(maxWidth: .infinity, minHeight: 48).well(T.small)
                }
            }
            HStack(spacing: 8) {
                Text("Bereich vom Labor").font(T.font(12)).foregroundStyle(T.muted).frame(maxWidth: .infinity, alignment: .leading)
                LabField(label: "Untere Grenze", hint: "von", value: d.low).frame(width: 80)
                LabField(label: "Obere Grenze", hint: "bis", value: d.high).frame(width: 80)
            }
            if d.wrappedValue.unsure { Text("Die Einheit war nicht lesbar. Bitte prüfen.").font(T.font(12, .medium)).foregroundStyle(T.danger) }
        }
        .padding(16).well()
    }

    private func run(_ job: @escaping () async throws -> [LabDraft]) {
        busy = true; error = nil
        Task {
            defer { busy = false }
            do {
                let new = try await job()
                if new.isEmpty { error = "Keine bekannten Werte gefunden. Fotografiere gerade von oben, nah und ohne Schatten, oder trag sie von Hand ein."; return }
                drafts = drafts.filter { d in !new.contains { $0.marker == d.marker } } + new
                scanned = true
            } catch { self.error = error.localizedDescription }
        }
    }

    private func save() {
        for d in drafts {
            guard let m = Marker.byID[d.marker], let f = m.factor(d.unit), let v = d.value else { continue }
            ctx.insert(LabValue(date: date, marker: m.id, value: v * f, low: d.low.map { $0 * f }, high: d.high.map { $0 * f }))
        }
        do { try ctx.save(); dismiss() } catch { self.error = "Speichern hat nicht geklappt." }
    }
}

private struct LabField: View {
    let label: String
    let hint: String
    @Binding var value: Double?
    @State private var text = ""
    @FocusState private var on: Bool
    var body: some View {
        TextField(hint, text: $text).keyboardType(.decimalPad).multilineTextAlignment(.center).focused($on).font(T.font(16)).monospacedDigit()
            .frame(maxWidth: .infinity, minHeight: 48).well(T.small).accessibilityLabel(label)
            .onAppear { text = shown }
            .onChange(of: text) { _, t in if on { value = Fmt.number(t) } }
            .onChange(of: value) { _, _ in if !on { text = shown } }
    }
    private var shown: String { value.map { $0.formatted(.number.precision(.fractionLength(0...3)).grouping(.never).locale(Fmt.de)) } ?? "" }
}
