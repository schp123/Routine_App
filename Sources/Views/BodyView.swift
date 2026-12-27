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
    @ObservedObject private var vitals = VitalsStore.shared
    @AppStorage("healthOn") private var healthOn = false

    @AppStorage("bodyPart") private var part = "recovery"
    @State private var months = 3
    @State private var camera = false
    @State private var beforeID: String?
    @State private var afterID: String?
    @State private var manual = false

    private var shots: [Shot] { allShots.filter { $0.kindRaw == ShotKind.mirror.rawValue } }

    var body: some View {
        HeroPage {
            hero
        } backdrop: {
            Room(ground: 192)
        } content: {
            if recovery {
                RecoveryCards()
            } else {
                weight
                Card {
                    CardTitle("Im Spiegel")
                    if shots.isEmpty {
                        Text("Noch kein Spiegelfoto. Am besten einmal pro Woche, morgens, gleicher Spiegel und gleiches Licht.").foregroundStyle(T.muted)
                    } else {
                        ShotCompare(shots: shots, before: shots.first { $0.id == beforeID } ?? shots.first, after: shots.first { $0.id == afterID } ?? shots.last,
                                    beforeID: $beforeID, afterID: $afterID, caption: caption)
                    }
                    if healthOn == false { Button("Spiegelfoto aufnehmen") { camera = true }.buttonStyle(OutlineButton()) }
                }
                if !shots.isEmpty { Card { ShotStrip(shots: shots) } }
            }
            CoachCard(area: .body)
        }
        .refreshable { await Task { await health.sync(ctx); await VitalsStore.shared.refresh() }.value }
        .fullScreenCover(isPresented: $camera) { ShotCamera() }
        .sheet(isPresented: $manual) { WeightEditor().presentationDetents([.medium]) }
    }

    /// Messung, die dem Foto am nächsten liegt (höchstens 4 Tage entfernt).
    private func caption(_ s: Shot) -> String {
        let near = weights.min { abs($0.date.timeIntervalSince(s.date)) < abs($1.date.timeIntervalSince(s.date)) }
        guard let near, abs(near.date.timeIntervalSince(s.date)) < 4 * 86400 else { return "" }
        return "\(Fmt.one(near.kg)) kg"
    }

    private var recovery: Bool { part == "recovery" }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 0) { segment("Erholung", "recovery"); segment("Gewicht", "weight") }.padding(4).glassCapsule()
                Spacer(minLength: 0)
                if !recovery { GlassIcon(symbol: "plus.forwardslash.minus", label: "Gewicht selbst eintragen") { manual = true } }
            }
            .padding(.bottom, 24)
            if recovery { recoveryHero } else { weightHero }
        }
    }

    private func segment(_ t: String, _ id: String) -> some View {
        Button { withAnimation(.snappy(duration: 0.24)) { part = id } } label: {
            Text(t).font(T.font(14, part == id ? .semibold : .regular)).padding(.horizontal, 16).frame(minHeight: 40)
                .background { if part == id { Capsule().fill(Color.white.opacity(0.72)) } }.contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(part == id ? .isSelected : [])
    }

    private var recoveryHero: some View {
        VStack(alignment: .leading, spacing: 0) {
            RecoveryHero()
            let hrv = vitals.series(30, \.hrv).map(\.1)
            if hrv.count > 2 { Curve(values: hrv).padding(.horizontal, -16).frame(maxHeight: .infinity).padding(.vertical, 24) } else { Spacer(minLength: 24) }
            if !vitals.healthOn && !ProcessInfo.processInfo.arguments.contains("-demo") {
                Button("Mit Apple Health verbinden") { Task { await vitals.connectHealth() } }.buttonStyle(PrimaryButton())
            }
        }
    }

    private var weightHero: some View {
        let last = weights.last
        return VStack(alignment: .leading, spacing: 0) {
            Text(last.map { Calendar.app.isDateInToday($0.date) ? "Heute" : Fmt.long($0.date) } ?? "").font(T.font(16))
            if let last {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Fmt.one(last.kg)).font(T.font(56, .medium)).tracking(-2)
                    Text("kg").font(T.font(20))
                }
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                if let first = range.first, first.id != last.id { Text("\(Fmt.delta(last.kg - first.kg)) kg seit \(Fmt.long(first.date))").font(T.font(16)) }
            } else {
                Text("Noch kein Gewicht").font(T.font(40, .medium)).tracking(-1.2).accessibilityAddTraits(.isHeader)
                Text("Stell in der Renpho-App die Weitergabe an Apple Health ein und verbinde sie hier. Danach kommt jede Messung von selbst an.").font(T.font(16)).padding(.top, 8)
            }
            // Die Kurve läuft randlos durch den Raum.
            if range.count > 1 { Curve(values: range.map(\.kg)).padding(.horizontal, -16).frame(maxHeight: .infinity).padding(.vertical, 24) }
            else { Spacer(minLength: 24) }
            if healthOn { Button("Spiegelfoto aufnehmen") { camera = true }.buttonStyle(PrimaryButton()) }
            else { Button("Mit Apple Health verbinden") { Task { await health.connect(ctx) } }.buttonStyle(PrimaryButton()) }
        }
    }

    @ViewBuilder private var weight: some View {
        if let m = health.message { Card { Text(m).font(T.font(14)) } }
        if let last = weights.last {
            Card {
                CardTitle("Verlauf", trailing: last.fromHealth ? "Von der Waage" : "Selbst eingetragen")
                chart
                HStack(spacing: 8) {
                    ForEach([(1, "1 Monat"), (3, "3 Monate"), (12, "1 Jahr")], id: \.0) { m in ChoiceChip(title: m.1, on: months == m.0) { months = m.0 } }
                }
                facts(last)
            }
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
        .frame(height: 168)
        .overlay { if list.isEmpty { Text("Keine Messung in diesem Zeitraum").font(T.font(14)).foregroundStyle(T.muted) } }
    }

    private func facts(_ last: Weight) -> some View {
        let first = range.first
        let monday = Calendar.app.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let training = items.filter { $0.kind == .training }.map { RoutineLogic.adherence($0, from: monday, to: .now, checks: checks).done }.reduce(0, +)
        let logged = workouts.filter { $0.end != nil && $0.start >= monday }.count
        return VStack(spacing: 16) {
            HStack(alignment: .top) {
                if let first { fact("\(Fmt.delta(last.kg - first.kg)) kg", "seit \(Fmt.short(first.date))") }
                if let f = weights.last(where: { $0.fat != nil })?.fat { fact("\(Fmt.one(f)) %", "Körperfett") }
                fact("\(max(training, logged))", "Trainings diese Woche")
            }
        }
    }

    private func fact(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(a).font(T.font(24, .medium)).tracking(-0.4).lineLimit(1).minimumScaleFactor(0.7); Text(b).font(T.font(14)).foregroundStyle(T.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Reine Linie ohne Achsen für den Kopfbereich, mit weichem Schein darunter.
struct Curve: View {
    let values: [Double]
    var body: some View {
        GeometryReader { g in
            let lo = values.min() ?? 0, span = max((values.max() ?? 1) - lo, 0.1)
            let pts = values.enumerated().map { i, v in CGPoint(x: g.size.width * CGFloat(i) / CGFloat(max(values.count - 1, 1)), y: g.size.height * (1 - (v - lo) / span)) }
            let line = smooth(pts)
            line.stroke(T.ink.opacity(0.24), style: StrokeStyle(lineWidth: 4, lineCap: .round)).blur(radius: 8).offset(y: 16)
            line.stroke(T.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }

    private func smooth(_ p: [CGPoint]) -> Path {
        var path = Path()
        guard let first = p.first else { return path }
        path.move(to: first)
        for i in 1..<max(p.count, 1) where p.count > 1 {
            let mid = (p[i - 1].x + p[i].x) / 2
            path.addCurve(to: p[i], control1: CGPoint(x: mid, y: p[i - 1].y), control2: CGPoint(x: mid, y: p[i].y))
        }
        return path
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
