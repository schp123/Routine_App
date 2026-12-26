import SwiftUI
import SwiftData
import Charts

struct BodyView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Weight.date) private var weights: [Weight]
    @Query(sort: \Shot.date) private var allShots: [Shot]
    @Query private var items: [Item]
    @Query private var checks: [Check]
    @Query private var workouts: [Workout]
    @ObservedObject private var health = Health.shared
    @AppStorage("healthOn") private var healthOn = false

    @State private var months = 3
    @State private var camera: CameraTarget?
    @State private var beforeID: String?
    @State private var afterID: String?
    @State private var manual = false

    private var shots: [Shot] { allShots.filter { $0.kindRaw == ShotKind.mirror.rawValue } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Headline("Körper")
                    Spacer()
                    Button("Foto aufnehmen") { camera = .mirror(due: nil) }.buttonStyle(SmallButton())
                }
                weight
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("Im Spiegel")
                    if shots.isEmpty {
                        Text("Noch kein Spiegelfoto. Am besten einmal pro Woche, morgens, gleicher Spiegel und gleiches Licht.").foregroundStyle(T.muted)
                    } else {
                        ShotCompare(shots: shots, before: shots.first { $0.id == beforeID } ?? shots.first, after: shots.first { $0.id == afterID } ?? shots.last,
                                    beforeID: $beforeID, afterID: $afterID, caption: caption)
                    }
                }
                if shots.count > 0 { ShotStrip(shots: shots) }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
        }
        .refreshable { await health.sync(ctx) }
        .fullScreenCover(item: $camera) { ShotCamera(target: $0) }
        .sheet(isPresented: $manual) { WeightEditor().presentationDetents([.medium]) }
    }

    /// Messung, die dem Foto am nächsten liegt (höchstens 4 Tage entfernt).
    private func caption(_ s: Shot) -> String {
        let near = weights.min { abs($0.date.timeIntervalSince(s.date)) < abs($1.date.timeIntervalSince(s.date)) }
        guard let near, abs(near.date.timeIntervalSince(s.date)) < 4 * 86400 else { return "" }
        return "\(Fmt.one(near.kg)) kg"
    }

    @ViewBuilder private var weight: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let last = weights.last {
                HStack(alignment: .lastTextBaseline) {
                    Text("\(Fmt.one(last.kg)) kg").font(T.font(44, .medium, relativeTo: .largeTitle)).tracking(-1.2).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer()
                    Text((last.fromHealth ? "Von der Waage\n" : "Selbst eingetragen\n") + "\(Fmt.short(last.date)), \(Fmt.time(last.date))")
                        .font(T.font(13)).foregroundStyle(T.muted).multilineTextAlignment(.trailing)
                }
                chart
                HStack(spacing: 8) {
                    ForEach([(1, "1 Monat"), (3, "3 Monate"), (12, "1 Jahr")], id: \.0) { m in ChoiceChip(title: m.1, on: months == m.0) { months = m.0 } }
                }
                facts(last)
            } else {
                Text("Noch kein Gewicht").font(T.font(20, .medium))
                Text("Stell in der Renpho-App die Weitergabe an Apple Health ein und verbinde sie hier. Danach kommt jede Messung von selbst an.").foregroundStyle(T.muted)
            }
            if !healthOn { Button("Mit Apple Health verbinden") { Task { await health.connect(ctx) } }.buttonStyle(PrimaryButton()) }
            if let m = health.message { Text(m).font(T.font(13)).foregroundStyle(T.muted) }
            Button("Gewicht selbst eintragen") { manual = true }.buttonStyle(OutlineButton())
        }
    }

    private var range: [Weight] {
        let from = Calendar.app.date(byAdding: .month, value: -months, to: .now) ?? .distantPast
        return weights.filter { $0.date >= from }
    }

    private var chart: some View {
        let list = range
        let lo = (list.map(\.kg).min() ?? 0) - 0.5, hi = (list.map(\.kg).max() ?? 1) + 0.5
        return Chart(list) { w in
            LineMark(x: .value("Datum", w.date), y: .value("kg", w.kg)).foregroundStyle(T.ink).lineStyle(StrokeStyle(lineWidth: 2))
            if w.id == list.last?.id || list.count == 1 {
                PointMark(x: .value("Datum", w.date), y: .value("kg", w.kg)).foregroundStyle(T.ink)
            }
        }
        .chartYScale(domain: lo...hi)
        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { AxisGridLine().foregroundStyle(T.line); AxisValueLabel().font(T.font(12)).foregroundStyle(T.muted) } }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Fmt.de)).font(T.font(12)).foregroundStyle(T.muted) } }
        .frame(height: 170)
        .overlay { if list.isEmpty { Text("Keine Messung in diesem Zeitraum").font(T.font(13)).foregroundStyle(T.muted) } }
    }

    private func facts(_ last: Weight) -> some View {
        let first = range.first
        let monday = Calendar.app.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let training = items.filter { $0.kind == .training }.map { RoutineLogic.adherence($0, from: monday, to: .now, checks: checks).done }.reduce(0, +)
        let logged = workouts.filter { $0.end != nil && $0.start >= monday }.count
        return VStack(spacing: 14) {
            Hairline()
            HStack(alignment: .top) {
                if let first { fact("\(Fmt.delta(last.kg - first.kg)) kg", "seit \(Fmt.short(first.date))") }
                if let f = weights.last(where: { $0.fat != nil })?.fat { fact("\(Fmt.one(f)) %", "Körperfett") }
                fact("\(max(training, logged))", "Trainings diese Woche")
            }
        }
    }

    private func fact(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(a).font(T.font(18, .medium)); Text(b).font(T.font(13)).foregroundStyle(T.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WeightEditor: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var kg = ""
    @State private var date = Date()
    private var value: Double? { Fmt.number(kg).flatMap { (20...400).contains($0) ? $0 : nil } }

    var body: some View {
        SheetFrame(title: "Gewicht") {
            LineField(label: "Kilogramm", text: $kg, hint: "z. B. 78,4").keyboardType(.decimalPad)
            DatePicker("Wann", selection: $date, in: ...Date()).environment(\.locale, Fmt.de)
        } footer: {
            Button("Speichern") {
                guard let v = value else { return }
                ctx.insert(Weight(date: date, kg: v, fromHealth: false))
                try? ctx.save()
                dismiss()
            }
            .buttonStyle(PrimaryButton()).disabled(value == nil)
        }
    }
}
