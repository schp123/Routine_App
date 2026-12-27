import SwiftUI
import SwiftData

struct FeelRow: View {
    let feel: Feel
    @Environment(\.modelContext) private var ctx
    @Query private var meals: [Meal]

    var body: some View {
        let meal = feel.mealID.flatMap { id in meals.first { $0.id == id } }
        HStack(alignment: .top, spacing: 16) {
            Text(feel.date.formatted(.dateTime.hour().minute().locale(Fmt.de))).foregroundStyle(T.muted).frame(width: 48, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(feel.levelTitle).font(T.font(14, .semibold))
                    + Text(meal.map { ", nach: \($0.title)" } ?? (feel.context == .now ? "" : ", \(lower(feel.context.title))"))
                if !feel.states.isEmpty { Text(feel.states.joined(separator: ", ")).foregroundStyle(T.muted) }
                if !feel.note.isEmpty { Text(feel.note).foregroundStyle(T.muted) }
            }
            Spacer(minLength: 0)
        }
        .font(T.font(14))
        .contentShape(Rectangle())
        .contextMenu { Button("Löschen", systemImage: "trash", role: .destructive) { ctx.delete(feel); try? ctx.save() } }
    }

    private func lower(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }
}

struct FeelEditor: View {
    let day: Date
    var preselected: String? = nil
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Meal.date, order: .reverse) private var meals: [Meal]

    @State private var level = 0
    @State private var context: FeelContext = .now
    @State private var states: Set<String> = []
    @State private var note = ""
    @State private var mealID: String?

    private var todays: [Meal] { meals.filter { Calendar.app.isDate($0.date, inSameDayAs: day) } }

    var body: some View {
        SheetFrame(title: "Wie geht es dir?") {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Insgesamt")
                HStack(spacing: 8) {
                    ForEach(1...5, id: \.self) { n in ChoiceChip(title: Feel.levels[n - 1], on: level == n) { level = n } }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Wann")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                    ForEach(FeelContext.allCases) { c in
                        ChoiceChip(title: c.title, on: context == c) {
                            context = c
                            mealID = c == .meal ? (mealID ?? todays.first?.id) : nil
                        }
                    }
                }
                if context == .meal {
                    if todays.isEmpty {
                        Text("Für diesen Tag ist noch keine Mahlzeit gespeichert.").font(T.font(14)).foregroundStyle(T.muted)
                    } else {
                        Picker("Mahlzeit", selection: $mealID) {
                            ForEach(todays) { m in Text("\(m.title), \(Fmt.time(m.date))").tag(Optional(m.id)) }
                        }
                        .pickerStyle(.menu)
                    }
                }
            }
            ForEach(FeelStates.groups, id: \.0) { g in
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(g.0)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(g.1, id: \.self) { s in
                            ChoiceChip(title: s, on: states.contains(s)) {
                                if states.contains(s) { states.remove(s) } else { states.insert(s) }
                            }
                        }
                    }
                }
            }
            LineField(label: "Notiz", text: $note, hint: "Optional")
        } footer: {
            Button("Speichern", action: save).buttonStyle(PrimaryButton()).disabled(level == 0)
        }
        .onAppear {
            if let p = preselected { context = .meal; mealID = p }
        }
    }

    private func save() {
        var when = Date()
        if !Calendar.app.isDateInToday(day) { when = Calendar.app.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day }
        let order = FeelStates.groups.flatMap(\.1).filter { states.contains($0) }
        ctx.insert(Feel(date: when, level: level, context: context, states: order, note: note.trimmingCharacters(in: .whitespaces), mealID: context == .meal ? mealID : nil))
        try? ctx.save()
        dismiss()
    }
}

struct FeelHistory: View {
    @Query(sort: \Feel.date, order: .reverse) private var feels: [Feel]
    @Query private var meals: [Meal]

    var body: some View {
        let patterns = FeelStats.patterns(feels: feels, meals: meals)
        let days = Dictionary(grouping: feels) { $0.date.dayKey }.sorted { $0.key > $1.key }.prefix(60)
        SheetFrame(title: "Befinden") {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Was auffällt")
                if patterns.isEmpty {
                    Text("Noch keine Muster. Dafür braucht es mindestens vier Einträge nach Mahlzeiten mit demselben Lebensmittel und ein paar andere zum Vergleich.")
                        .font(T.font(14)).foregroundStyle(T.muted)
                } else {
                    ForEach(patterns) { p in
                        Text("Nach **\(p.food)**: \(p.state) in \(p.hits) von \(p.total) Fällen").font(T.font(14))
                    }
                    Text("Das ist ein Zusammentreffen, kein Beweis für eine Unverträglichkeit.").font(T.font(12)).foregroundStyle(T.muted)
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).well()
            if feels.isEmpty { Text("Noch keine Einträge.").foregroundStyle(T.muted) }
            ForEach(Array(days), id: \.key) { d in
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(Fmt.day(d.value[0].date))
                    ForEach(d.value) { FeelRow(feel: $0) }
                }
            }
        }
    }
}

/// Gemeinsamer Rahmen aller Eingabefenster.
struct SheetFrame<Content: View, Footer: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer
    @Environment(\.dismiss) private var dismiss

    init(title: String, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.title = title
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Headline(title)
                    Spacer()
                    GlassIcon(symbol: "xmark", label: "Schließen") { dismiss() }
                }
                content
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 24)
        }
        .defaultScrollAnchor(demoAnchor)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Ohne Fußbereich nichts einfügen: Ein leerer Bereich mit Hintergrund würde das ganze Fenster überdecken.
            if Footer.self != EmptyView.self {
                footer.padding(8).glassCapsule().padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8).background { BottomFade() }
            }
        }
        .scrollIndicators(.hidden)
        .background { AmbientPage() }
        .foregroundStyle(T.ink).tint(T.ink).font(T.font(16))
    }
}

extension SheetFrame where Footer == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, content: content, footer: { EmptyView() })
    }
}
