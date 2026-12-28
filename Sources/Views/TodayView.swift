import SwiftUI
import SwiftData

struct TodayView: View {
    let openBody: () -> Void
    let openTraining: () -> Void
    let add: () -> Void
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Item.order) private var items: [Item]
    @Query private var checks: [Check]
    @Query(sort: \Weight.date, order: .reverse) private var weights: [Weight]
    @Query(sort: \Feel.date, order: .reverse) private var feels: [Feel]

    @ObservedObject private var vitals = VitalsStore.shared
    @State private var day = Date()
    @State private var editing: Item?
    @State private var camera = false
    @State private var meal: MealStart?
    @State private var feeling = ProcessInfo.processInfo.arguments.contains("-feel")
    @State private var history = ProcessInfo.processInfo.arguments.contains("-verlauf")
    @State private var settings = ProcessInfo.processInfo.arguments.contains("-settings")

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4)
    private var isToday: Bool { Calendar.app.isDateInToday(day) }

    var body: some View {
        let due = RoutineLogic.due(items, on: day)
        let done = Set(due.filter { RoutineLogic.isDone($0, day: day, checks: checks) }.map(\.id))
        HeroPage {
            hero(due, done)
        } backdrop: {
            Room(ground: 192)
        } content: {
            ForEach(Slot.allCases) { slot in
                let list = due.filter { $0.slot == slot }
                if !list.isEmpty {
                    Card {
                        CardTitle(slot.title, trailing: "\(list.filter { done.contains($0.id) }.count) von \(list.count)")
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                            ForEach(list) { d in tile(d, done: done.contains(d.id)) }
                        }
                    }
                }
            }
            if isToday {
                WeekCard()
                SupplementCard()
                if vitals.hasAny { VitalsCard(open: openBody) }
                CoachCard(area: .today)
            }
            feelSection
            if isToday, let w = weights.first { weightRow(w) }
        }
        .sensoryFeedback(.selection, trigger: done.count)
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-edit") { editing = items.first { $0.kind == .supplement } } }
        .sheet(item: $editing) { ProductEditor(item: $0) }
        .sheet(item: $meal) { MealEditor(start: $0) }
        .sheet(isPresented: $feeling) { FeelEditor(day: day) }
        .sheet(isPresented: $history) { FeelHistory() }
        .sheet(isPresented: $settings) { SettingsView() }
        .fullScreenCover(isPresented: $camera) { ShotCamera() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in day = .now }
    }

    /// Offenes der aktuellen Tageszeit zuerst, dann Liegengebliebenes, dann Späteres.
    private func next(_ due: [Due], _ done: Set<String>) -> Due? {
        let open = due.filter { !done.contains($0.id) }
        let hour = Calendar.app.component(.hour, from: .now)
        let now: Slot = hour < 11 ? .morning : hour < 17 ? .day : .evening
        return open.first { $0.slot == now } ?? open.first
    }

    private func hero(_ due: [Due], _ done: Set<String>) -> some View {
        let up = isToday ? next(due, done) : nil
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(isToday ? "Heute, \(Fmt.long(day))" : Fmt.day(day)).font(T.font(16)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                GlassIcon(symbol: "chevron.left", label: "Vorheriger Tag") { day = day.adding(days: -1) }
                if !isToday { GlassIcon(symbol: "chevron.right", label: "Nächster Tag") { day = day.adding(days: 1) } }
                GlassIcon(symbol: "gearshape", label: "Einstellungen") { settings = true }
            }
            .padding(.bottom, 24)
            Text(up?.item.name ?? (due.isEmpty ? "Dein Regal ist leer" : isToday ? "Alles erledigt" : Calendar.app.isDateInYesterday(day) ? "Gestern" : "Rückblick"))
                .font(T.font(40, .medium)).tracking(-1.2).lineLimit(2).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Text(up.map { [$0.item.detail, $0.slot.title.lowercased()].filter { !$0.isEmpty }.joined(separator: ", ") }
                 ?? (due.isEmpty ? "Fotografiere dein erstes Produkt, dann steht es hier." : "\(done.count) von \(due.count) abgehakt"))
                .font(T.font(16)).padding(.top, 8)
            if up != nil {
                HStack(spacing: 16) {
                    ProgressBar(value: Double(done.count) / Double(max(due.count, 1))).frame(width: 128)
                    Text("\(done.count) von \(due.count)").font(T.font(14, .medium))
                }
                .padding(.top, 24)
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 16)
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 16) {
                    if let up {
                        Button(action(up)) { tap(up, done: false) }.buttonStyle(PrimaryButton(wide: false))
                    } else if due.isEmpty {
                        Button("Produkt hinzufügen", action: add).buttonStyle(PrimaryButton(wide: false))
                    }
                }
                Spacer(minLength: 0)
                if let up {
                    Standing(height: 184) { ItemSymbol(item: up.item) }
                        .id(up.id)
                        .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
                        .padding(.bottom, 24)
                }
            }
            if up == nil, !due.isEmpty {
                // Alles steht wieder im Regal.
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(due.prefix(4)) { d in Standing(height: 104) { ItemSymbol(item: d.item) }.frame(maxWidth: .infinity) }
                }
                .padding(.bottom, 32)
            }
        }
        .animation(.snappy(duration: 0.4), value: up?.id)
    }

    private func action(_ d: Due) -> String {
        switch d.item.kind {
        case .meal: "Erfassen"
        case .training: "Zum Training"
        case .mirrorPhoto: "Foto machen"
        default: "Erledigt"
        }
    }

    private func tile(_ d: Due, done: Bool) -> some View {
        Button { tap(d, done: done) } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    ItemSymbol(item: d.item).frame(height: 72)
                        .shadow(color: T.ink.opacity(0.2), radius: 4, x: 0, y: 4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(.leading, 4).padding(.bottom, 8)
                        .opacity(done ? 0.56 : 1)
                    Tick(on: done).padding(4)
                }
                .frame(height: 104)
                .well()
                Text(d.item.name).font(T.font(12, .semibold)).lineLimit(2).padding(.top, 8)
                if !d.item.detail.isEmpty { Text(d.item.detail).font(T.font(12)).foregroundStyle(T.muted).lineLimit(1) }
            }
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Bearbeiten", systemImage: "pencil") { editing = d.item }
            if done { Button("Haken entfernen", systemImage: "arrow.uturn.backward") { set(d, false) } }
            else { Button("Nur abhaken", systemImage: "checkmark") { set(d, true) } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(d.item.name) \(d.item.detail)")
        .accessibilityValue(done ? "erledigt" : "offen")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Bearbeiten") { editing = d.item }
    }

    private func tap(_ d: Due, done: Bool) {
        if done { set(d, false); return }
        switch d.item.kind {
        case .training where isToday: openTraining()
        case .meal: meal = MealStart(title: d.item.name, day: day, due: d.id)
        case .mirrorPhoto where isToday: camera = true
        default: set(d, true)
        }
    }

    private func set(_ d: Due, _ on: Bool) { RoutineLogic.set(on, d, day: day, checks: checks, in: ctx) }

    private var feelSection: some View {
        let list = feels.filter { Calendar.app.isDate($0.date, inSameDayAs: day) }
        return Card {
            HStack {
                CardTitle("Wie geht es dir?")
                Button("Verlauf") { history = true }.font(T.font(14)).foregroundStyle(T.muted).frame(minHeight: 48).padding(.vertical, -16)
            }
            ForEach(list) { FeelRow(feel: $0) }
            Button("Befinden eintragen") { feeling = true }.buttonStyle(OutlineButton())
        }
    }

    private func weightRow(_ w: Weight) -> some View {
        let old = weights.first { $0.date <= w.date.adding(days: -6) }
        return Button(action: openBody) {
            Card {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Fmt.one(w.kg)) kg").font(T.font(32, .medium)).tracking(-0.8)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        if let old { Text("\(Fmt.delta(w.kg - old.kg)) kg seit \(Fmt.short(old.date))").font(T.font(14, .medium)) }
                        Text(Calendar.app.isDateInToday(w.date) ? (w.fromHealth ? "Waage, " : "Eingetragen, ") + Fmt.time(w.date) : Fmt.long(w.date))
                            .font(T.font(14)).foregroundStyle(T.muted)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ProgressBar: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            Capsule().fill(T.ink.opacity(0.14))
            Capsule().fill(T.ink).frame(width: g.size.width * min(max(value, 0), 1))
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

struct Tick: View {
    let on: Bool
    var body: some View {
        ZStack {
            Circle().fill(on ? T.ink : .white)
            if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) }
            else { Circle().strokeBorder(Color(hex: "#7A7A76"), lineWidth: 1.3) }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}
