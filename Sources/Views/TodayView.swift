import SwiftUI
import SwiftData

struct TodayView: View {
    let openBody: () -> Void
    let openTraining: () -> Void
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Item.order) private var items: [Item]
    @Query private var checks: [Check]
    @Query(sort: \Weight.date, order: .reverse) private var weights: [Weight]
    @Query(sort: \Feel.date, order: .reverse) private var feels: [Feel]

    @State private var day = Date()
    @State private var editing: Item?
    @State private var camera: CameraTarget?
    @State private var meal: MealStart?
    @State private var feeling = ProcessInfo.processInfo.arguments.contains("-feel")
    @State private var history = ProcessInfo.processInfo.arguments.contains("-verlauf")
    @State private var settings = ProcessInfo.processInfo.arguments.contains("-settings")

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4)
    private var isToday: Bool { Calendar.app.isDateInToday(day) }

    var body: some View {
        let due = RoutineLogic.due(items, on: day)
        let done = Set(due.filter { RoutineLogic.isDone($0, day: day, checks: checks) }.map(\.id))
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(done.count, due.count)
                if due.isEmpty {
                    Text("Für diesen Tag steht nichts an. Mit dem Plus unten fotografierst du dein erstes Produkt.")
                        .foregroundStyle(T.muted)
                }
                ForEach(Slot.allCases) { slot in
                    let list = due.filter { $0.slot == slot }
                    if !list.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionTitle(slot.title)
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                                ForEach(list) { d in tile(d, done: done.contains(d.id)) }
                            }
                        }
                    }
                }
                feelSection
                if isToday, let w = weights.first { weightRow(w) }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
        }
        .sensoryFeedback(.selection, trigger: done.count)
        .sheet(item: $editing) { ProductEditor(item: $0) }
        .sheet(item: $meal) { MealEditor(start: $0) }
        .sheet(isPresented: $feeling) { FeelEditor(day: day) }
        .sheet(isPresented: $history) { FeelHistory() }
        .sheet(isPresented: $settings) { SettingsView() }
        .fullScreenCover(item: $camera) { ShotCamera(target: $0) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in day = .now }
    }

    private func header(_ done: Int, _ total: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Headline(isToday ? "Heute" : Calendar.app.isDateInYesterday(day) ? "Gestern" : Fmt.long(day))
                Spacer()
                arrow("chevron.left", "Vorheriger Tag") { day = day.adding(days: -1) }
                if !isToday { arrow("chevron.right", "Nächster Tag") { day = day.adding(days: 1) } }
                arrow("gearshape", "Einstellungen") { settings = true }
            }
            HStack {
                Text(Fmt.day(day)).foregroundStyle(T.muted)
                Spacer()
                if total > 0 { Text("\(done) von \(total)") }
            }
            .font(T.font(14))
        }
    }

    private func arrow(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16)).frame(width: 40, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func tile(_ d: Due, done: Bool) -> some View {
        Button { tap(d, done: done) } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    T.tile
                    ItemSymbol(item: d.item).frame(height: 72)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(.leading, 4).padding(.bottom, 9)
                    Tick(on: done).padding(6)
                }
                .frame(height: 100)
                Text(d.item.name).font(T.font(12, .medium)).lineLimit(2).padding(.top, 6)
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
        case .facePhoto where isToday: camera = .face(due: d.id)
        case .mirrorPhoto where isToday: camera = .mirror(due: d.id)
        default: set(d, true)
        }
    }

    private func set(_ d: Due, _ on: Bool) { RoutineLogic.set(on, d, day: day, checks: checks, in: ctx) }

    private var feelSection: some View {
        let list = feels.filter { Calendar.app.isDate($0.date, inSameDayAs: day) }
        return VStack(alignment: .leading, spacing: 10) {
            Hairline()
            HStack {
                Text("Wie geht es dir?").font(T.font(14, .semibold))
                Spacer()
                Button("Verlauf") { history = true }.font(T.font(14)).foregroundStyle(T.muted).frame(minHeight: 44)
            }
            ForEach(list) { FeelRow(feel: $0) }
            Button("Befinden eintragen") { feeling = true }.buttonStyle(OutlineButton())
        }
    }

    private func weightRow(_ w: Weight) -> some View {
        let old = weights.first { $0.date <= w.date.adding(days: -6) }
        return Button(action: openBody) {
            VStack(spacing: 14) {
                Hairline()
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(Fmt.one(w.kg)) kg").font(T.font(14, .semibold))
                        Text(Calendar.app.isDateInToday(w.date) ? (w.fromHealth ? "Von der Waage, " : "Eingetragen, ") + Fmt.time(w.date) : Fmt.long(w.date))
                            .foregroundStyle(T.muted)
                    }
                    Spacer()
                    if let old { Text("\(Fmt.delta(w.kg - old.kg)) kg seit \(Fmt.short(old.date))").foregroundStyle(T.muted) }
                }
                .font(T.font(14))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        .frame(width: 19, height: 19)
        .accessibilityHidden(true)
    }
}
