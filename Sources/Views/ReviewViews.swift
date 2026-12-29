import SwiftUI
import SwiftData

/// NEM-Check und Vorrat in Kürze, auf „Heute“.
struct SupplementCard: View {
    @Query(sort: \Item.order) private var items: [Item]
    @Query private var checks: [Check]
    @Query private var labs: [LabValue]
    @AppStorage("hiddenVersion") private var version = 0
    @State private var open = ProcessInfo.processInfo.arguments.contains("-nem")

    var body: some View {
        let _ = version
        let list = SupplementCheck.run(items, labs: labs).filter { !SupplementCheck.hidden.contains($0.id) }
        let loud = list.filter { $0.level != .info }
        let low = SupplementCheck.stocked(items).compactMap { i in i.daysLeft(checks).map { (i, $0) } }.filter { $0.1 <= 7 }.sorted { $0.1 < $1.1 }
        if !SupplementCheck.stocked(items).isEmpty {
            Card {
                CardTitle(DrugCheck.active(items).isEmpty ? "Deine NEMs" : "NEMs und Medikamente", trailing: loud.isEmpty ? "Alles in Ordnung" : loud.count == 1 ? "1 Hinweis" : "\(loud.count) Hinweise")
                ForEach(low, id: \.0.id) { i, d in
                    Label(d == 0 ? "\(i.name) ist leer" : d == 1 ? "\(i.name) reicht noch 1 Tag" : "\(i.name) reicht noch \(d) Tage", systemImage: "shippingbox").font(T.font(14, .medium))
                }
                ForEach(loud.prefix(2)) { n in
                    Label(n.title, systemImage: n.level.symbol).font(T.font(14, .medium)).foregroundStyle(n.level == .alert ? T.danger : T.ink)
                }
                Button("NEM-Check öffnen") { open = true }.buttonStyle(OutlineButton())
            }
            .sheet(isPresented: $open) { SupplementSheet() }
        }
    }
}

extension Notice.Level {
    var symbol: String { switch self { case .alert: "exclamationmark.triangle.fill"; case .warn: "exclamationmark.circle"; case .info: "info.circle" } }
}

struct SupplementSheet: View {
    @Query(sort: \Item.order) private var items: [Item]
    @Query private var checks: [Check]
    @Query private var labs: [LabValue]
    @AppStorage("hiddenVersion") private var version = 0
    @State private var editing: Item?
    @State private var a = ""
    @State private var b = ""
    @State private var text = ""

    var body: some View {
        let _ = version
        let all = SupplementCheck.run(items, labs: labs), hidden = SupplementCheck.hidden
        let shown = all.filter { !hidden.contains($0.id) }
        SheetFrame(title: "NEM-Check") {
            if shown.isEmpty { Text("Nichts auffällig. Mengen und Zeiten passen zusammen.").font(T.font(16)) }
            ForEach(shown) { n in
                VStack(alignment: .leading, spacing: 8) {
                    Label(n.title, systemImage: n.level.symbol).font(T.font(16, .semibold)).foregroundStyle(n.level == .alert ? T.danger : T.ink)
                    Text(n.text).font(T.font(14))
                    Button("Ausblenden") { SupplementCheck.hidden.insert(n.id); version += 1 }.font(T.font(14)).foregroundStyle(T.muted).underline().frame(minHeight: 48)
                }
                .padding([.horizontal, .top], 16).frame(maxWidth: .infinity, alignment: .leading).well()
            }
            if all.contains(where: { hidden.contains($0.id) }) {
                Button("Ausgeblendete wieder zeigen") { SupplementCheck.hidden = []; version += 1 }.buttonStyle(OutlineButton())
            }
            Hairline()
            SectionTitle("Vorrat")
            ForEach(SupplementCheck.stocked(items)) { i in
                Button { editing = i } label: {
                    HStack(spacing: 16) {
                        ItemSymbol(item: i).frame(width: 32, height: 32).padding(4).well()
                        VStack(alignment: .leading, spacing: 4) {
                            Text(i.name).font(T.font(16))
                            Text(stock(i)).font(T.font(14)).foregroundStyle(T.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(T.muted)
                    }
                    .frame(minHeight: 56).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Hairline()
            SectionTitle("Eigene Regeln")
            Text("Lass dich warnen, wenn zwei Dinge zur gleichen Tageszeit eingeplant sind.").font(T.font(14)).foregroundStyle(T.muted)
            ForEach(SupplementCheck.own) { r in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) { Text("\(name(r.a)) und \(name(r.b))").font(T.font(16)); Text(r.text).font(T.font(14)).foregroundStyle(T.muted) }
                    Spacer()
                    Button { SupplementCheck.own.removeAll { $0.id == r.id }; version += 1 } label: { Image(systemName: "xmark").font(.system(size: 12)).frame(width: 48, height: 48).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Regel löschen")
                }
            }
            HStack(spacing: 8) { picker($a, "Stoff 1"); picker($b, "Stoff 2") }
            TextField("Hinweis, z. B. 2 Stunden Abstand", text: $text, axis: .vertical).lineLimit(1...4).padding(16).well()
            Button("Regel hinzufügen") {
                SupplementCheck.own.append(OwnRule(a: a, b: b, text: text.trimmingCharacters(in: .whitespaces)))
                a = ""; b = ""; text = ""; version += 1
            }
            .buttonStyle(OutlineButton()).disabled(a.isEmpty || b.isEmpty || a == b || text.trimmingCharacters(in: .whitespaces).isEmpty)
            Text("Geprüft werden NEMs untereinander und NEMs gegen Medikamente, aber nicht Medikamente untereinander. Ändere Medikamente nie ohne ärztliche Rücksprache.").font(T.font(12)).foregroundStyle(T.muted)
            Text("Die Hinweise gelten für gesunde Erwachsene und ersetzen keine Beratung. Obergrenzen: EFSA. Bei Schwangerschaft, Erkrankungen oder Medikamenten gelten oft strengere Werte.").font(T.font(12)).foregroundStyle(T.muted)
        }
        .sheet(item: $editing) { ProductEditor(item: $0) }
    }

    private func name(_ key: String) -> String { Substance.byID[key]?.name ?? items.first { $0.id == key }?.name ?? "Gelöschtes Produkt" }

    private func picker(_ v: Binding<String>, _ hint: String) -> some View {
        Menu {
            Section("Stoffe") { ForEach(Substance.all) { s in Button(s.name) { v.wrappedValue = s.id } } }
            Section("Deine Produkte") { ForEach(SupplementCheck.active(items)) { i in Button(i.name) { v.wrappedValue = i.id } } }
        } label: {
            Text(v.wrappedValue.isEmpty ? hint : name(v.wrappedValue)).font(T.font(14)).lineLimit(1).frame(maxWidth: .infinity, minHeight: 48).well()
        }
    }

    private func stock(_ i: Item) -> String {
        guard let s = i.stock(checks), let d = i.daysLeft(checks) else { return "Wird nicht gezählt. Tippen zum Einrichten" }
        return "Noch \(Fmt.kg(s)), reicht \(d == 1 ? "1 Tag" : "\(d) Tage")"
    }
}

/// Packungsinhalt und Bestand im Produkteditor.
struct StockEditor: View {
    @Binding var pack: String
    @Binding var dose: String
    @Binding var left: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Vorrat")
            Text("Mit jedem Haken wird heruntergezählt. Eine Woche bevor die Packung leer ist, bekommst du Bescheid.").font(T.font(14)).foregroundStyle(T.muted)
            HStack(spacing: 8) { cell("Packung", $pack, "90"); cell("Pro Einnahme", $dose, "1"); cell("Noch da", $left, pack.isEmpty ? "90" : pack) }
            if let p = Fmt.number(pack), p > 0 {
                Button("Neue Packung dazu") { left = Fmt.kg((Fmt.number(left) ?? 0) + p) }.buttonStyle(OutlineButton())
            }
        }
    }
    private func cell(_ t: String, _ v: Binding<String>, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(T.font(12)).foregroundStyle(T.muted)
            TextField(hint, text: v).keyboardType(.decimalPad).font(T.font(16)).padding(.horizontal, 16).frame(minHeight: 48).well().accessibilityLabel(t)
        }
    }
}

/// Wochenziel, am Sonntag und Montag zusätzlich der Rückblick.
struct WeekCard: View {
    @Environment(\.modelContext) private var ctx
    @AppStorage("weekGoal") private var stored: Data?
    @AppStorage("weekSeen") private var seen = ""
    @State private var open = ProcessInfo.processInfo.arguments.contains("-woche")
    @State private var done: Int?

    var body: some View {
        let g = WeekGoal.current, now = Date().monday.dayKey
        let day = Calendar.app.component(.weekday, from: .now)
        let fresh = (day == 1 || day == 2) && seen != WeekReview.due.dayKey
        Group {
            if fresh || g?.week == now {
                Card {
                    if let g, g.week == now {
                        CardTitle("Wochenziel", trailing: done.map { "\($0) von \(g.days)" } ?? "")
                        Text(g.title).font(T.font(16))
                        ProgressBar(value: Double(done ?? 0) / Double(max(g.days, 1)))
                        if (done ?? 0) >= g.days { Label("Geschafft", systemImage: "checkmark.circle.fill").font(T.font(14, .semibold)) }
                    }
                    if fresh {
                        if g?.week != now { CardTitle("Deine Woche") }
                        Button("Wochenrückblick ansehen") { open = true }.buttonStyle(OutlineButton())
                    }
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: stored) { _, _ in load() }
        .sheet(isPresented: $open, onDismiss: load) { WeekSheet() }
    }

    private func load() {
        let g = WeekGoal.current
        done = g.map { WeekReview(start: Date().monday, data: CoachData(ctx)).progress($0) }
    }
}

struct WeekSheet: View {
    @Environment(\.modelContext) private var ctx
    @AppStorage("weekSeen") private var seen = ""
    @State private var start = WeekReview.due
    @State private var goal = WeekGoal.current
    @State private var coach: CoachStart?

    var body: some View {
        let data = CoachData(ctx)
        let w = WeekReview(start: start, data: data), before = WeekReview(start: start.adding(days: -7), data: data)
        // Am Sonntag gilt das neue Ziel ab morgen, sonst für die laufende Woche.
        let next = start == Date().monday ? start.adding(days: 7) : Date().monday
        SheetFrame(title: "Deine Woche") {
            HStack {
                GlassIcon(symbol: "chevron.left", label: "Woche davor") { start = start.adding(days: -7) }
                Text("\(Fmt.short(start)) bis \(Fmt.short(start.adding(days: 6)))").font(T.font(16)).frame(maxWidth: .infinity)
                GlassIcon(symbol: "chevron.right", label: "Woche danach") { start = start.adding(days: 7) }.disabled(start >= Date().monday).opacity(start >= Date().monday ? 0.32 : 1)
            }
            if !w.hasData { Text("Für diese Woche ist nichts erfasst.").foregroundStyle(T.muted) } else {
                Card {
                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], alignment: .leading, spacing: 16) {
                        cell(w.sleep.map { Fmt.hours($0) }, "Schlaf", w.sleep, before.sleep, "min")
                        cell(w.steps.map { Fmt.int($0) }, "Schritte", w.steps, before.steps, "")
                        cell(w.kcal.map { "\(Fmt.int($0)) kcal" }, "gegessen pro Tag", w.kcal, before.kcal, "kcal")
                        cell(w.protein.map { "\(Fmt.int($0)) g" }, "Eiweiß pro Tag", w.protein, before.protein, "g")
                        cell("\(w.trainings)", "Trainings", Double(w.trainings), Double(before.trainings), "")
                        cell(w.weightChange.map { "\(Fmt.delta($0)) kg" }, "Gewicht", nil, nil, "")
                    }
                }
                let good = w.good(before), low = w.lacking()
                if !good.isEmpty { Card { CardTitle("Das lief gut"); lines(good, "checkmark") } }
                if !low.isEmpty { Card { CardTitle("Das hat gefehlt"); lines(low, "minus") } }
                Card {
                    CardTitle(next > Date() ? "Ziel für nächste Woche" : "Ziel für diese Woche")
                    if let goal, goal.week == next.dayKey {
                        Label(goal.title, systemImage: "checkmark.circle.fill").font(T.font(16, .medium))
                        Button("Anderes Ziel wählen") { self.goal = nil; WeekGoal.current = nil }.buttonStyle(OutlineButton())
                    } else {
                        ForEach(Array(w.proposals(for: next).prefix(3)), id: \.kind) { g in
                            Button(g.title) { goal = g; WeekGoal.current = g }.buttonStyle(OutlineButton())
                        }
                    }
                }
                .sensoryFeedback(.success, trigger: goal) { _, new in new != nil }
                Button("Mit dem Coach besprechen") {
                    coach = CoachStart(question: "Meine Woche vom \(Fmt.long(start)): gut war \(good.isEmpty ? "wenig" : good.joined(separator: "; ")). Gefehlt hat \(low.isEmpty ? "nichts Auffälliges" : low.joined(separator: "; ")). Was sind die ein bis zwei besten Schritte für nächste Woche?")
                }
                .buttonStyle(OutlineButton())
            }
        }
        .onAppear { seen = WeekReview.due.dayKey }
        .sheet(item: $coach) { CoachChat(start: $0, area: .today) }
    }

    private func lines(_ l: [String], _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(l, id: \.self) { t in
                HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).frame(width: 16).accessibilityHidden(true); Text(t).font(T.font(16)) }
            }
        }
    }

    private func cell(_ v: String?, _ l: String, _ now: Double?, _ old: Double?, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v ?? "–").font(T.font(24, .medium)).tracking(-0.4).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(l).font(T.font(14)).foregroundStyle(T.muted)
            if let now, let old, abs(now - old) >= 1 { Text("\(now > old ? "+" : "−")\(Fmt.int(abs(now - old)))\(unit.isEmpty ? "" : " " + unit) zur Vorwoche").font(T.font(12)).foregroundStyle(T.muted) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Zusammenhänge zwischen Verhalten und Körperwerten.
struct InsightCard: View {
    @Environment(\.modelContext) private var ctx
    @ObservedObject private var vitals = VitalsStore.shared
    @State private var found: [Finding]?
    @State private var usable = 0
    @State private var week = false

    var body: some View {
        Card {
            CardTitle("Zusammenhänge", trailing: found == nil ? "" : "90 Tage")
            if let found {
                if found.isEmpty {
                    Text(usable < 20 ? "Dafür brauche ich etwa 3 Wochen, in denen du Essen einträgst und Schlaf oder HRV vorliegen. Bisher sind es \(usable) Tage." : "In deinen Daten ist noch nichts deutlich genug, um kein Zufall zu sein.").font(T.font(14)).foregroundStyle(T.muted)
                } else {
                    ForEach(found) { f in
                        HStack(alignment: .top, spacing: 16) {
                            Image(systemName: f.better ? "arrow.up.right" : "arrow.down.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(f.better ? Grade.green.color : T.danger).frame(width: 16).padding(.top, 4)
                                .accessibilityLabel(f.better ? "Günstig" : "Ungünstig")
                            VStack(alignment: .leading, spacing: 4) { Text(f.title).font(T.font(16, .medium)); Text(f.text).font(T.font(14)).foregroundStyle(T.muted) }
                        }
                    }
                    Text("Das sind Auffälligkeiten, keine Beweise. Oft steckt etwas Drittes dahinter, zum Beispiel ein stressiger Tag.").font(T.font(12)).foregroundStyle(T.muted)
                }
            } else { ProgressView() }
            Button("Wochenrückblick") { week = true }.buttonStyle(OutlineButton())
        }
        .task(id: vitals.days.count) {
            let days = Insights.facts(CoachData(ctx)), v = vitals.days
            usable = days.filter { d in d.kcal != nil && v[d.day.adding(days: 1).dayKey].map { $0.asleep != nil || $0.hrv != nil } == true }.count
            found = await Task.detached { Insights.find(days, v) }.value
        }
        .sheet(isPresented: $week) { WeekSheet() }
    }
}
