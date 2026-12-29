import SwiftUI
import SwiftData
import Charts
import AuthenticationServices

/// Vier Kernwerte des Tages auf „Heute“.
struct VitalsCard: View {
    let open: () -> Void
    @Environment(\.modelContext) private var ctx
    @ObservedObject private var store = VitalsStore.shared

    var body: some View {
        let t = store.today
        let strain = Strain.on(.now, store.days)
        Button(action: open) {
            Card {
                CardTitle("Dein Körper", trailing: strain?.title ?? "")
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], alignment: .leading, spacing: 16) {
                    cell(t.steps.map { Fmt.int($0) }, "Schritte")
                    cell(CoachData(ctx).burned(.now).map { "\(Fmt.int($0)) kcal" }, "verbraucht")
                    cell(t.asleep.map { Fmt.hours($0) }, "Schlaf")
                    cell(t.hrv.map { "\(Fmt.int($0)) ms" }, "HRV")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func cell(_ v: String?, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v ?? "–").font(T.font(24, .medium)).tracking(-0.4).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(l).font(T.font(14)).foregroundStyle(T.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

struct RecoveryHero: View {
    @ObservedObject private var store = VitalsStore.shared
    var body: some View {
        let t = store.today, s = Strain.on(.now, store.days)
        VStack(alignment: .leading, spacing: 0) {
            Text(s?.title ?? t.asleep.map { Fmt.hours($0) } ?? (store.hasAny ? "Noch kein Vergleich" : "Schlaf, HRV und Stress"))
                .font(T.font(40, .medium)).tracking(-1.2).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Text(s.map { $0.reasons.isEmpty ? "HRV und Ruhepuls wie gewohnt" : $0.reasons.joined(separator: ", ").capitalizedFirst }
                 ?? (store.hasAny ? "Nach 7 Tagen mit Werten zeige ich dir deine Belastung." : "Verbinde Apple Health, dann siehst du hier, wie erholt du bist."))
                .font(T.font(16)).padding(.top, 8)
        }
    }
}

struct RecoveryCards: View {
    @Environment(\.modelContext) private var ctx
    @ObservedObject private var store = VitalsStore.shared
    @ObservedObject private var google = GoogleHealth.shared
    @AppStorage("vitalsOn") private var on = false
    @State private var setup = ProcessInfo.processInfo.arguments.contains("-fitbit")

    var body: some View {
        let t = store.today
        if let m = store.message { Card { Text(m).font(T.font(14)) } }
        if let s = Strain.on(.now, store.days) {
            Card {
                CardTitle("Belastung", trailing: "\(s.score) von 100")
                GeometryReader { g in
                    Capsule().fill(LinearGradient(colors: [Color(hex: "#7FA88A"), Color(hex: "#D9C08A"), Color(hex: "#C2694F")], startPoint: .leading, endPoint: .trailing))
                    Circle().fill(.white).overlay(Circle().strokeBorder(T.ink, lineWidth: 3)).frame(width: 24, height: 24).offset(x: (g.size.width - 24) * Double(s.score) / 100, y: -8)
                }
                .frame(height: 8).padding(.vertical, 8).accessibilityHidden(true)
                Text("Berechnet aus HRV, Ruhepuls und Schlaf im Vergleich zu deinen letzten 4 Wochen. Das ist nicht der Stresswert von Google.").font(T.font(12)).foregroundStyle(T.muted)
            }
        }
        if let a = t.asleep { sleepCard(t, a) }
        if store.series(30, \.hrv).count > 1 {
            trend("HRV", t.hrv.map { "\(Fmt.int($0)) ms" } ?? "–", \.hrv, note: store.average(28, \.hrv, skippingToday: true).map { "Dein Schnitt: \(Fmt.int($0)) ms, Quelle: \(t.hrvSource ?? store.days.values.compactMap(\.hrvSource).first ?? "")" })
        }
        if store.series(30, \.restingHR).count > 1 {
            trend("Ruhepuls", t.restingHR.map { "\(Fmt.int($0)) pro Min." } ?? "–", \.restingHR, note: store.average(28, \.restingHR, skippingToday: true).map { "Dein Schnitt: \(Fmt.int($0))" })
        }
        if !store.series(7, \.steps).isEmpty { stepsCard(t) }
        EnergyCard()
        if t.breaths != nil || t.oxygen != nil {
            Card {
                CardTitle("Weitere Werte")
                HStack(alignment: .top) {
                    if let b = t.breaths { fact("\(Fmt.one(b))", "Atemzüge pro Min.") }
                    if let o = t.oxygen { fact("\(Fmt.int(o)) %", "Sauerstoff") }
                }
            }
        }
        LabCard()
        InsightCard()
        Card {
            CardTitle("Verbindungen")
            line("Apple Health", on ? "Verbunden" : "Schritte, Energie, Schlaf, Puls", done: on) { Task { await store.connectHealth() } }
            line("Fitbit direkt", google.connected ? "Verbunden, liefert HRV, Ruhepuls und Schlaf" : "Nötig für HRV vom Fitbit Air", done: google.connected) { setup = true }
            if store.loading { HStack(spacing: 8) { ProgressView(); Text("Werte werden geladen").font(T.font(14)).foregroundStyle(T.muted) } }
        }
        .sheet(isPresented: $setup) { FitbitSetup() }
    }

    private func line(_ a: String, _ b: String, done: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) { Text(a).font(T.font(16, .medium)); Text(b).font(T.font(14)).foregroundStyle(T.muted) }
            Spacer()
            Button(done ? "Ändern" : "Verbinden", action: action).font(T.font(14, .medium)).underline().frame(minHeight: 48)
        }
    }

    private func sleepCard(_ t: DayVitals, _ a: Double) -> some View {
        let parts: [(String, Double, Color)] = [("Tief", t.deep ?? 0, T.ink), ("REM", t.rem ?? 0, Color(hex: "#6C7BA8")), ("Leicht", t.light ?? 0, Color(hex: "#A9B4D0")), ("Wach", t.awake ?? 0, Color(hex: "#D8B08C"))]
        let sum = parts.reduce(0) { $0 + $1.1 }
        return Card {
            CardTitle("Schlaf", trailing: t.bed.flatMap { b in t.wake.map { "\(Fmt.clockTime(b)) bis \(Fmt.clockTime($0))" } } ?? "")
            Text(Fmt.hours(a)).font(T.font(32, .medium)).tracking(-0.8)
            if sum > a * 0.5 {
                GeometryReader { g in
                    HStack(spacing: 4) { ForEach(parts.filter { $0.1 > 0 }, id: \.0) { p in Capsule().fill(p.2).frame(width: max(4, (g.size.width - 12) * p.1 / sum)) } }
                }
                .frame(height: 16).accessibilityHidden(true)
                HStack(alignment: .top) {
                    ForEach(parts, id: \.0) { p in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) { Circle().fill(p.2).frame(width: 8, height: 8); Text(p.0).font(T.font(12)).foregroundStyle(T.muted) }
                            Text(p.1 >= 60 ? "\(Int(p.1) / 60) h \(Int(p.1) % 60)" : "\(Int(p.1)) min").font(T.font(14, .medium)).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                    }
                }
            }
            if let avg = store.average(7, \.asleep) { Text("Schnitt der letzten 7 Nächte: \(Fmt.hours(avg))").font(T.font(14)).foregroundStyle(T.muted) }
        }
    }

    private func trend(_ title: String, _ value: String, _ path: KeyPath<DayVitals, Double?>, note: String?) -> some View {
        let pts = store.series(30, path)
        return Card {
            CardTitle(title, trailing: "30 Tage")
            Text(value).font(T.font(32, .medium)).tracking(-0.8)
            Chart(pts, id: \.0) { p in
                LineMark(x: .value("Tag", p.0), y: .value(title, p.1)).foregroundStyle(T.ink).interpolationMethod(.monotone)
                if p.0 == pts.last?.0 { PointMark(x: .value("Tag", p.0), y: .value(title, p.1)).foregroundStyle(T.ink) }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Fmt.de)) } }
            .frame(height: 128)
            if let note { Text(note).font(T.font(14)).foregroundStyle(T.muted) }
        }
    }

    private func stepsCard(_ t: DayVitals) -> some View {
        Card {
            CardTitle("Schritte", trailing: store.average(7, \.steps, skippingToday: true).map { "Schnitt \(Fmt.int($0))" } ?? "")
            Text(Fmt.int(t.steps ?? 0)).font(T.font(32, .medium)).tracking(-0.8)
            Chart(store.series(7, \.steps), id: \.0) { p in
                BarMark(x: .value("Tag", p.0, unit: .day), y: .value("Schritte", p.1), width: .ratio(0.56))
                    .foregroundStyle(Calendar.app.isDateInToday(p.0) ? T.ink : T.ink.opacity(0.32)).cornerRadius(8)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day)) { AxisValueLabel(format: .dateTime.weekday(.abbreviated).locale(Fmt.de), centered: true) } }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { AxisGridLine().foregroundStyle(T.line); AxisValueLabel(format: FloatingPointFormatStyle<Double>().locale(Fmt.de)) } }
            .frame(height: 128)
        }
    }

    private func fact(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(a).font(T.font(24, .medium)).tracking(-0.4).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(b).font(T.font(12)).foregroundStyle(T.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

/// Grundumsatz, Bewegung und Bilanz des Tages.
struct EnergyCard: View {
    @Environment(\.modelContext) private var ctx
    @ObservedObject private var store = VitalsStore.shared
    @Query private var meals: [Meal]
    @Query private var weights: [Weight]
    @Query private var workouts: [Workout]
    // Damit sich die Karte sofort ändert, wenn die Angaben eingetragen werden.
    @AppStorage("sex") private var sex = ""
    @AppStorage("birthYear") private var birthYear = 0
    @AppStorage("heightCm") private var height = 0.0
    @State private var edit = false

    var body: some View {
        let _ = (sex, birthYear, height, weights.count, workouts.compactMap(\.kcalExtra).count)
        let data = CoachData(ctx), missing = data.missingForBMR
        let eaten = Intake.day(.now, meals: meals, items: [], checks: []).macros.kcal
        Card {
            if let b = data.burn(.now) {
                CardTitle("Energie heute", trailing: "bis jetzt")
                if let full = data.bmr() {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(Fmt.int(full)) kcal").font(T.font(32, .medium)).tracking(-0.8).monospacedDigit()
                        Text("Grundumsatz pro Tag").font(T.font(14)).foregroundStyle(T.muted)
                    }
                    .accessibilityElement(children: .combine)
                }
                VStack(spacing: 8) {
                    line("Grundumsatz bis jetzt", Fmt.int(b.basal))
                    line(b.move == .fromSteps ? "Bewegung, aus Schritten geschätzt" : "Bewegung", b.move == .none ? "keine Daten" : Fmt.int(b.active))
                    if b.training > 0 { line("Krafttraining, geschätzt", Fmt.int(b.training)) }
                    Hairline()
                    line("Verbraucht", Fmt.int(b.total), strong: true)
                    line("Gegessen", Fmt.int(eaten))
                    line("Bilanz", (eaten < b.total ? "−" : "+") + Fmt.int(abs(eaten - b.total)), strong: true)
                }
                Text(b.basalMeasured ? "Der Grundumsatz bis jetzt kommt aus Apple Health, der Tageswert ist aus Größe, Alter, Geschlecht und Gewicht berechnet." : "Grundumsatz aus Größe, Alter, Geschlecht und Gewicht berechnet (Mifflin-St Jeor).")
                    .font(T.font(12)).foregroundStyle(T.muted)
            } else { CardTitle("Energie heute") }
            if !missing.isEmpty {
                Text("Für deinen Grundumsatz fehlt noch: \(missing.joined(separator: ", ")).").font(T.font(14))
                if missing != ["Gewicht"] { Button("Angaben ergänzen") { edit = true }.buttonStyle(OutlineButton()) }
                if missing.contains("Gewicht") { Text("Das Gewicht trägst du oben unter „Gewicht“ ein oder verbindest dort die Waage.").font(T.font(14)).foregroundStyle(T.muted) }
            }
        }
        .sheet(isPresented: $edit) { SheetFrame(title: "Über dich") { ProfileFields() } footer: { Button("Fertig") { edit = false }.buttonStyle(PrimaryButton()) } }
    }

    private func line(_ a: String, _ b: String, strong: Bool = false) -> some View {
        HStack { Text(a); Spacer(); Text(b).monospacedDigit() }.font(T.font(14, strong ? .semibold : .regular)).accessibilityElement(children: .combine)
    }
}

/// Einmalige Einrichtung des direkten Fitbit-Zugangs.
struct FitbitSetup: View {
    @Environment(\.webAuthenticationSession) private var web
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var google = GoogleHealth.shared
    @State private var id = ""
    @State private var busy = false
    @State private var error: String?

    private let steps = [
        "Öffne console.cloud.google.com mit dem Google-Konto deines Fitbit und leg ein Projekt an.",
        "Such nach „Google Health API“ und schalte sie ein.",
        "Richte unter „Google Auth Platform“ den Zustimmungsbildschirm ein: Zielgruppe „Extern“.",
        "Tippe unter „Zielgruppe“ auf „App veröffentlichen“. Sonst läuft die Verbindung alle 7 Tage ab. Eine Prüfung durch Google brauchst du für dich allein nicht.",
        "Leg unter „Clients“ einen neuen Client an: Typ iOS, Bundle-ID de.egler.routine.",
        "Kopier die Client-ID hier hinein und tippe auf „Mit Google verbinden“. Bei der Warnung „nicht überprüft“ über „Erweitert“ fortfahren, das ist deine eigene App."
    ]

    var body: some View {
        SheetFrame(title: "Fitbit direkt") {
            if google.connected {
                Text("Verbunden. HRV, Ruhepuls und Schlaf kommen direkt von Google Health.").font(T.font(20, .medium))
                Button("Verbindung trennen", role: .destructive) { google.disconnect(); Task { await VitalsStore.shared.forgetFitbit() } }
                    .font(T.font(14)).foregroundStyle(T.danger).frame(minHeight: 48)
            } else {
                Text("Google gibt die HRV deines Fitbit Air nicht an Apple Health weiter. Mit einem eigenen, kostenlosen Google-Zugang holt Routine sie direkt ab. Die Einrichtung dauert etwa 10 Minuten und geht am Computer leichter.")
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                        HStack(alignment: .top, spacing: 16) { Text("\(i + 1)").font(T.font(16, .semibold)).frame(width: 16); Text(s).font(T.font(16)) }
                    }
                }
                .padding(16).well()
                Text("Bundle-ID zum Kopieren: de.egler.routine").font(T.font(14)).textSelection(.enabled)
                LineField(label: "Client-ID", text: $id, hint: "….apps.googleusercontent.com").textInputAutocapitalization(.never).autocorrectionDisabled()
                if let error { ErrorNote(text: error) }
            }
        } footer: {
            if google.connected { Button("Fertig") { dismiss() }.buttonStyle(PrimaryButton()) }
            else {
                Button { Task { await connect() } } label: { if busy { ProgressView().tint(.white) } else { Text("Mit Google verbinden") } }
                    .buttonStyle(PrimaryButton()).disabled(busy || id.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { id = google.clientID }
    }

    private func connect() async {
        busy = true; error = nil
        defer { busy = false }
        google.clientID = id
        do {
            let login = try google.login()
            let back = try await web.authenticate(using: login.url, callbackURLScheme: google.scheme)
            try await google.finish(back, login)
            VitalsStore.shared.message = nil
            await VitalsStore.shared.refresh()
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            return
        } catch { self.error = error.localizedDescription }
    }
}
