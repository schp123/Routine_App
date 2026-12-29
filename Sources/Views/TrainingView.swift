import SwiftUI
import SwiftData
import Charts

struct TrainingView: View {
    let openWorkout: () -> Void
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Plan.order) private var plans: [Plan]
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @Query(sort: \Workout.start, order: .reverse) private var workouts: [Workout]
    @ObservedObject private var session = WorkoutSession.shared

    @State private var editing: PlanStart?
    @State private var ai = false
    @State private var library = false
    @State private var detail: Workout?

    private var finished: [Workout] { workouts.filter { $0.end != nil } }

    var body: some View {
        HeroPage {
            hero
        } backdrop: {
            Room(ground: 192)
        } content: {
            week
            planSection
            CoachCard(area: .training)
            if !finished.isEmpty { historySection }
        }
        .sheet(item: $editing) { PlanEditor(plan: $0.plan) }
        .sheet(isPresented: $ai) { PlanAssistant() }
        .sheet(isPresented: $library) { ExerciseLibrary(onPick: nil) }
        .sheet(item: $detail) { WorkoutDetail(workout: $0) }
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-plan"), let p = plans.first { editing = PlanStart(plan: p) }
            if ProcessInfo.processInfo.arguments.contains("-library") { library = true }
        }
    }

    /// Heutiger Plan, sonst der nächste nach Wochentag, sonst der erste.
    private var upcoming: Plan? {
        let now = Calendar.app.component(.weekday, from: .now)
        return plans.filter { !$0.weekdays.isEmpty }.min { a, b in
            func wait(_ p: Plan) -> Int { p.weekdays.map { ($0 - now + 7) % 7 }.min() ?? 7 }
            return wait(a) < wait(b)
        } ?? plans.first
    }

    private var hero: some View {
        let p = upcoming
        let list = (p?.entries ?? []).compactMap { e in exercises.first { $0.id == e.exerciseID } }
        let today = p?.weekdays.contains(Calendar.app.component(.weekday, from: .now)) ?? false
        let running = session.workout
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(running != nil ? "Training läuft" : today ? "Training, heute dran" : "Training").font(T.font(16))
                Spacer()
                Button { library = true } label: { Text("Übungen").font(T.font(14, .medium)).padding(.horizontal, 16).frame(minHeight: 48).glassCapsule().contentShape(Capsule()) }
                    .buttonStyle(.plain)
            }
            .padding(.bottom, 24)
            Text(running?.title ?? p?.name ?? "Dein erster Plan").font(T.font(40, .medium)).tracking(-1.2).lineLimit(2).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Text(p == nil ? "Stell ihn selbst zusammen oder lass dir einen Vorschlag machen."
                 : ["\(list.count) Übungen", today ? "" : Weekdays.text(p?.weekdays ?? [])].filter { !$0.isEmpty }.joined(separator: ", "))
                .font(T.font(16)).padding(.top, 8)
            Spacer(minLength: 16)
            HStack(alignment: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    if running != nil {
                        Button("Weiter trainieren", action: openWorkout).buttonStyle(PrimaryButton(wide: false))
                    } else if let p, !list.isEmpty {
                        Button("Starten") { start(p) }.buttonStyle(PrimaryButton(wide: false))
                    } else {
                        Button("Plan erstellen") { editing = PlanStart(plan: nil) }.buttonStyle(PrimaryButton(wide: false))
                    }
                }
                .fixedSize()
                Spacer(minLength: 0)
                Standing(height: 200, foot: 0.06) { GearSymbol(spec: list.first?.gear ?? GearSpec(shape: .rack)) }.padding(.bottom, 24)
            }
        }
    }

    private func start(_ p: Plan?) {
        session.start(plan: p, exercises: exercises, history: workouts, in: ctx)
        openWorkout()
    }

    @ViewBuilder private var week: some View {
        let monday = Calendar.app.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let list = finished.filter { $0.start >= monday }
        if !finished.isEmpty {
            Card {
                CardTitle("Diese Woche")
                HStack(alignment: .top) {
                    fact("\(list.count)", "Trainings")
                    fact("\(list.reduce(0) { $0 + $1.doneSets })", "Sätze")
                    fact("\(Fmt.int(list.reduce(0) { $0 + $1.volume })) kg", "bewegt")
                }
            }
        }
    }

    private func fact(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(a).font(T.font(24, .medium)).lineLimit(1).minimumScaleFactor(0.6)
            Text(b).font(T.font(12)).foregroundStyle(T.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var planSection: some View {
        ForEach(plans) { p in planCard(p) }
        if plans.isEmpty {
            // „Plan erstellen“ ist hier schon die Hauptaktion im Kopfbereich.
            HStack(spacing: 8) {
                Button("KI-Vorschlag") { ai = true }.buttonStyle(OutlineButton())
                if session.workout == nil { Button("Ohne Plan starten") { start(nil) }.buttonStyle(OutlineButton()) }
            }
        } else {
            HStack(spacing: 8) {
                Button("Plan erstellen") { editing = PlanStart(plan: nil) }.buttonStyle(OutlineButton())
                Button("KI-Vorschlag") { ai = true }.buttonStyle(OutlineButton())
            }
            if session.workout == nil { Button("Ohne Plan starten") { start(nil) }.buttonStyle(OutlineButton()) }
        }
    }

    private func planCard(_ p: Plan) -> some View {
        let list = p.entries.compactMap { e in exercises.first { $0.id == e.exerciseID } }
        let today = p.weekdays.contains(Calendar.app.component(.weekday, from: .now))
        let last = finished.first { $0.planID == p.id }
        return Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(T.font(20, .medium)).tracking(-0.2)
                    Text([today ? "Heute dran" : Weekdays.text(p.weekdays), last.map { "zuletzt \(Fmt.short($0.start))" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
                        .font(T.font(14, today ? .semibold : .regular)).foregroundStyle(today ? T.ink : T.muted)
                }
                Spacer()
                Button("Bearbeiten") { editing = PlanStart(plan: p) }.font(T.font(14)).underline().frame(minHeight: 48)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(Array(list.enumerated()), id: \.offset) { _, e in GearTile(spec: e.gear, side: 48) } }
            }
            Text(list.map(\.name).joined(separator: ", ")).font(T.font(14)).foregroundStyle(T.muted)
            Button("Starten") { start(p) }.buttonStyle(OutlineButton()).disabled(session.workout != nil || list.isEmpty)
        }
    }

    private var historySection: some View {
        Card {
            CardTitle("Verlauf")
            ForEach(finished.prefix(60)) { w in
                Button { detail = w } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text(w.title).font(T.font(16, .medium)); Spacer(); Text(Fmt.long(w.start)).font(T.font(14)).foregroundStyle(T.muted) }
                        Text("\(w.minutes) Min., \(w.doneSets) Sätze, \(Fmt.int(w.volume)) kg").font(T.font(14)).foregroundStyle(T.muted)
                    }
                    .padding(16).frame(maxWidth: .infinity).well().contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

enum Weekdays {
    static let all: [(Int, String)] = [(2, "Mo"), (3, "Di"), (4, "Mi"), (5, "Do"), (6, "Fr"), (7, "Sa"), (1, "So")]
    static func text(_ days: [Int]) -> String { all.filter { days.contains($0.0) }.map(\.1).joined(separator: ", ") }
}

struct WorkoutDetail: View {
    let workout: Workout
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var workouts: [Workout]
    @Query private var exercises: [Exercise]
    @State private var confirm = false
    @State private var healthNote: String?
    @AppStorage("workoutsToHealth") private var toHealth = false

    var body: some View {
        let records = TrainingStats.records(for: workout, earlier: workouts, exercises: exercises)
        SheetFrame(title: workout.title) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Fmt.day(workout.start)), \(Fmt.time(workout.start))").foregroundStyle(T.muted)
                Text("\(workout.minutes) Min., \(workout.doneSets) Sätze, \(Fmt.int(workout.volume)) kg bewegt" + (workout.kcal.map { ", etwa \(Fmt.int($0)) kcal" } ?? ""))
                if !workout.note.isEmpty { Text(workout.note).foregroundStyle(T.muted) }
            }
            .font(T.font(14))
            if !records.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(records.count == 1 ? "Neuer Rekord" : "\(records.count) neue Rekorde")
                    ForEach(records) { r in Text("**\(r.exercise)**, \(r.text)").font(T.font(14)) }
                }
                .padding(16).well()
            }
            ForEach(workout.entries) { e in
                let x = exercises.first { $0.id == e.exerciseID }
                HStack(alignment: .top, spacing: 16) {
                    if let x { GearTile(spec: x.gear) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(e.name).font(T.font(16, .medium))
                        ForEach(Array(e.sets.enumerated()), id: \.element.id) { i, s in
                            Text("\(s.kind.letter.isEmpty ? "\(i + 1)" : s.kind.letter)   \(SetText.make(s, x?.mode ?? .weight))").font(T.font(14)).monospacedDigit()
                        }
                    }
                }
            }
            if !toHealth {
                Button("Trainings an Apple Health geben") { Task { healthNote = await WorkoutHealth.shared.enable(ctx) } }.buttonStyle(OutlineButton())
                if let healthNote { ErrorNote(text: healthNote) }
            } else if workout.healthDone { Label("In Apple Health eingetragen", systemImage: "checkmark").font(T.font(14)).foregroundStyle(T.muted) }
            Button("Training löschen", role: .destructive) { confirm = true }.font(T.font(14)).foregroundStyle(T.danger).frame(minHeight: 48)
        }
        .confirmationDialog("Training löschen?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { let id = workout.id; dismiss(); ctx.delete(workout); try? ctx.save(); Task { await WorkoutHealth.shared.remove(id) } }
        }
    }
}

enum SetText {
    static func make(_ s: SetLog, _ mode: ExerciseMode) -> String {
        let n = s.reps ?? 0
        switch mode {
        case .weight: return "\(Fmt.kg(s.kg ?? 0)) kg × \(n)"
        case .reps: return (s.kg ?? 0) > 0 ? "\(n) Wdh. + \(Fmt.kg(s.kg ?? 0)) kg" : "\(n) Wdh."
        case .time: return Fmt.clock(n) + " Min."
        }
    }
}

// MARK: Übungen

struct ExerciseLibrary: View {
    /// gesetzt = Auswahlmodus
    let onPick: ((Exercise) -> Void)?
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var search = ""
    @State private var editing: ExerciseStart?

    var body: some View {
        let mine = exercises.filter { !$0.archived && match($0.name, $0.muscle) }
        let names = Set(exercises.filter { !$0.archived }.map(\.name))
        let rest = CatalogExercise.all.filter { !names.contains($0.name) && match($0.name, $0.muscle) }
        SheetFrame(title: onPick == nil ? "Übungen" : "Übung wählen") {
            Button("Gerät fotografieren oder neu anlegen") { editing = ExerciseStart(exercise: nil) }.buttonStyle(PrimaryButton())
            LineField(label: "Suchen", text: $search, hint: "Name oder Muskel")
            LazyVStack(alignment: .leading, spacing: 0) {
                if !mine.isEmpty {
                    SectionTitle("Deine Übungen").padding(.bottom, 8)
                    ForEach(mine) { e in
                        row(e.name, e.muscle, e.gear) { if let onPick { onPick(e); dismiss() } else { editing = ExerciseStart(exercise: e) } }
                    }
                }
                ForEach(Muscle.allCases) { m in
                    let list = rest.filter { $0.muscle == m }
                    if !list.isEmpty {
                        SectionTitle(m.rawValue).padding(.top, 24).padding(.bottom, 8)
                        ForEach(list) { c in
                            row(c.name, c.muscle, GearSpec(shape: c.shape)) { adopt(c) }
                        }
                    }
                }
            }
        }
        .sheet(item: $editing) { s in
            ExerciseEditor(exercise: s.exercise) { e in
                // Neu angelegte Übung im Auswahlmodus gleich übernehmen.
                if s.exercise == nil, let onPick { onPick(e); dismiss() }
            }
        }
    }

    private func adopt(_ c: CatalogExercise) {
        let e = c.make()
        ctx.insert(e)
        try? ctx.save()
        if let onPick { onPick(e); dismiss() } else { editing = ExerciseStart(exercise: e) }
    }

    private func match(_ name: String, _ m: Muscle) -> Bool {
        let s = search.trimmingCharacters(in: .whitespaces)
        return s.isEmpty || name.localizedCaseInsensitiveContains(s) || m.rawValue.localizedCaseInsensitiveContains(s)
    }

    private func row(_ name: String, _ m: Muscle, _ g: GearSpec, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                GearTile(spec: g, side: 48)
                VStack(alignment: .leading, spacing: 0) { Text(name).font(T.font(16, .medium)); Text(m.rawValue).font(T.font(14)).foregroundStyle(T.muted) }
                Spacer()
            }
            .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ExerciseStart: Identifiable { let id = UUID(); let exercise: Exercise? }
struct PlanStart: Identifiable { let id = UUID(); let plan: Plan? }

struct ExerciseEditor: View {
    let exercise: Exercise?
    var onSave: (Exercise) -> Void = { _ in }
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Workout.start) private var workouts: [Workout]

    @State private var photo: UIImage?
    @State private var name = ""
    @State private var muscle: Muscle = .legs
    @State private var mode: ExerciseMode = .weight
    @State private var gear = GearSpec()
    @State private var note = ""
    @State private var suggestions: [String] = []
    @State private var busy = false
    @State private var error: String?
    @State private var loaded = false
    @State private var allShapes = false

    var body: some View {
        SheetFrame(title: exercise == nil ? "Neue Übung" : "Übung") {
            if let exercise { ExerciseProgress(exercise: exercise, workouts: workouts) }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    T.photo.frame(height: 168)
                        .overlay {
                            if let photo { Image(uiImage: photo).resizable().scaledToFill() }
                            else { Text("Foto vom Gerät").font(T.font(14)).foregroundStyle(Color(hex: "#55554F")) }
                        }
                        .rounded()
                    ZStack {
                        T.tile
                        if busy { ProgressView() } else { GearSymbol(spec: gear).padding(16) }
                    }
                    .frame(height: 168)
                    .rounded()
                }
                PhotoSource(cameraTitle: photo == nil ? "Gerät fotografieren" : "Neu fotografieren") { img in
                    photo = img
                    Task { await read(img) }
                }
                .disabled(busy)
                if busy { Text("KI erkennt das Gerät").font(T.font(14)).foregroundStyle(T.muted) }
                if !AIConfig.hasKey { Text("Ohne Groq-Key (Einstellungen) wählst du Name und Symbol selbst.").font(T.font(12)).foregroundStyle(T.muted) }
                if let error { ErrorNote(text: error) }
            }
            if suggestions.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle("Welche Übung machst du daran?")
                    ForEach(suggestions, id: \.self) { s in ChoiceChip(title: s, on: name == s) { name = s } }
                }
            }
            LineField(label: "Name", text: $name, hint: "z. B. Beinpresse")
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Muskel")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(Muscle.allCases) { m in ChoiceChip(title: m.rawValue, on: muscle == m) { muscle = m } }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Was wird gezählt")
                HStack(spacing: 8) { ForEach(ExerciseMode.allCases) { m in ChoiceChip(title: m.title, on: mode == m) { mode = m } } }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Symbol")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                    ForEach(GearShape.allCases) { s in
                        Button { gear.shape = s } label: {
                            GearSymbol(spec: GearSpec(shape: s, frame: gear.frame, pad: gear.pad)).padding(8).well()
                                .overlay(T.shape(T.inner).strokeBorder(gear.shape == s ? T.ink : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain).accessibilityLabel(s.title).accessibilityAddTraits(gear.shape == s ? .isSelected : [])
                    }
                }
                HStack(spacing: 24) { color("Gestell", \.frame); color("Polster", \.pad) }
            }
            LineField(label: "Einstellung am Gerät", text: $note, hint: "z. B. Sitz 4, Lehne 2")
            if let exercise {
                Button("Aus der Liste entfernen", role: .destructive) { exercise.archived = true; try? ctx.save(); dismiss() }
                    .font(T.font(14)).foregroundStyle(T.danger).frame(minHeight: 48)
            }
        } footer: {
            Button("Speichern", action: save).buttonStyle(PrimaryButton()).disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .interactiveDismissDisabled(busy)
        .onAppear(perform: load)
    }

    private func color(_ title: String, _ path: WritableKeyPath<GearSpec, String>) -> some View {
        ColorPicker(selection: Binding(get: { Color(hex: gear[keyPath: path]) }, set: { gear[keyPath: path] = $0.hexString }), supportsOpacity: false) {
            Text(title).font(T.font(14))
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let e = exercise else { return }
        name = e.name; muscle = e.muscle; mode = e.mode; gear = e.gear; note = e.note
        photo = PhotoStore.load(e.photoFile)
    }

    private func read(_ img: UIImage) async {
        error = nil
        guard AIConfig.hasKey else { return }
        busy = true
        defer { busy = false }
        do {
            let r = try await TrainingAI.gear(img)
            suggestions = r.names
            // Bei einer bestehenden Übung bleiben Name und Zählweise, nur das Symbol wird neu.
            if exercise == nil { name = r.names[0]; muscle = r.muscle; mode = r.mode }
            gear = r.gear
        } catch { self.error = error.localizedDescription }
    }

    private func save() {
        let e: Exercise
        if let exercise { e = exercise } else {
            e = Exercise(name: "", muscle: muscle, gear: gear)
            ctx.insert(e)
        }
        e.name = name.trimmingCharacters(in: .whitespaces)
        e.muscle = muscle; e.mode = mode; e.gear = gear
        e.note = note.trimmingCharacters(in: .whitespaces)
        if let photo, photo !== PhotoStore.load(e.photoFile), let file = try? PhotoStore.save(photo) {
            PhotoStore.delete(e.photoFile)
            e.photoFile = file
        }
        do { try ctx.save() } catch { self.error = "Speichern hat nicht geklappt."; return }
        dismiss()
        onSave(e)
    }
}

/// Bestwerte und Verlauf einer Übung.
struct ExerciseProgress: View {
    let exercise: Exercise
    let workouts: [Workout]
    private struct Point: Identifiable { let id: String; let date: Date; let value: Double; let best: SetLog }

    var body: some View {
        let points: [Point] = workouts.filter { $0.end != nil }.compactMap { w in
            let sets = w.entries.filter { $0.exerciseID == exercise.id }.flatMap(\.sets).filter { $0.done && $0.kind != .warmup }
            func score(_ s: SetLog) -> Double { exercise.mode == .weight ? (s.oneRM ?? s.kg ?? 0) : Double(s.reps ?? 0) }
            guard let best = sets.max(by: { score($0) < score($1) }), score(best) > 0 else { return nil }
            return Point(id: w.id, date: w.start, value: score(best), best: best)
        }
        if let top = points.max(by: { $0.value < $1.value }), let last = points.last {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    cell(SetText.make(top.best, exercise.mode), "Bester Satz")
                    if exercise.mode == .weight { cell("\(Fmt.one(top.value)) kg", "Geschätztes Maximum") }
                    cell(SetText.make(last.best, exercise.mode), "Zuletzt, \(Fmt.short(last.date))")
                }
                if points.count > 1 {
                    Chart(points) { p in
                        LineMark(x: .value("Datum", p.date), y: .value("Wert", p.value)).foregroundStyle(T.ink)
                        PointMark(x: .value("Datum", p.date), y: .value("Wert", p.value)).foregroundStyle(T.ink).symbolSize(24)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Fmt.de)) } }
                    .frame(height: 128)
                    .accessibilityLabel("Verlauf von \(exercise.name)")
                }
            }
        }
    }

    private func cell(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(a).font(T.font(16, .medium)).lineLimit(1).minimumScaleFactor(0.7)
            Text(b).font(T.font(12)).foregroundStyle(T.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Pläne

struct PlanEditor: View {
    let plan: Plan?
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var plans: [Plan]
    @Query private var exercises: [Exercise]
    @State private var name = ""
    @State private var days: Set<Int> = []
    @State private var entries: [PlanEntry] = []
    @State private var picking = false
    @State private var loaded = false
    @State private var confirm = false

    var body: some View {
        SheetFrame(title: plan == nil ? "Neuer Plan" : "Plan") {
            LineField(label: "Name", text: $name, hint: "z. B. Unterkörper")
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Trainingstage")
                HStack(spacing: 8) {
                    ForEach(Weekdays.all, id: \.0) { d in
                        ChoiceChip(title: d.1, on: days.contains(d.0)) { if days.contains(d.0) { days.remove(d.0) } else { days.insert(d.0) } }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle("Übungen").padding(.bottom, 8)
                ForEach($entries) { $e in entry($e) }
                Button("Übung hinzufügen") { picking = true }.buttonStyle(OutlineButton()).padding(.top, 8)
            }
            if plan != nil {
                Button("Plan löschen", role: .destructive) { confirm = true }.font(T.font(14)).foregroundStyle(T.danger).frame(minHeight: 48)
            }
        } footer: {
            Button("Plan speichern", action: save).buttonStyle(PrimaryButton())
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || entries.isEmpty)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let plan { name = plan.name; days = Set(plan.weekdays); entries = plan.entries }
        }
        .sheet(isPresented: $picking) {
            ExerciseLibrary { e in
                entries.append(e.mode == .time ? PlanEntry(exerciseID: e.id, sets: e.muscle == .cardio ? 1 : 3, low: e.muscle == .cardio ? 600 : 30, high: e.muscle == .cardio ? 600 : 60, rest: 60) : PlanEntry(exerciseID: e.id))
            }
        }
        .confirmationDialog("Plan löschen?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { guard let plan else { return }; dismiss(); ctx.delete(plan); try? ctx.save() }
        } message: { Text("Deine bisherigen Trainings bleiben erhalten.") }
    }

    private func entry(_ e: Binding<PlanEntry>) -> some View {
        let x = exercises.first { $0.id == e.wrappedValue.exerciseID }
        let i = entries.firstIndex { $0.id == e.wrappedValue.id } ?? 0
        let time = x?.mode == .time
        let step = time ? 15 : 1
        return VStack(alignment: .leading, spacing: 8) {
            Hairline()
            HStack(spacing: 16) {
                if let x { GearTile(spec: x.gear, side: 48) }
                Text(x?.name ?? "Gelöschte Übung").font(T.font(16, .medium))
                Spacer()
                Menu {
                    if i > 0 { Button("Nach oben", systemImage: "arrow.up") { entries.swapAt(i, i - 1) } }
                    if i < entries.count - 1 { Button("Nach unten", systemImage: "arrow.down") { entries.swapAt(i, i + 1) } }
                    Button("Entfernen", systemImage: "trash", role: .destructive) { let id = e.wrappedValue.id; entries.removeAll { $0.id == id } }
                } label: { Image(systemName: "ellipsis").frame(width: 48, height: 48).contentShape(Rectangle()) }
                .accessibilityLabel("Optionen für \(x?.name ?? "Übung")")
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 4) {
                stepper("Sätze", "\(e.wrappedValue.sets)", down: { e.wrappedValue.sets = max(1, e.wrappedValue.sets - 1) }, up: { e.wrappedValue.sets = min(12, e.wrappedValue.sets + 1) })
                stepper("Pause", Fmt.clock(e.wrappedValue.rest), down: { e.wrappedValue.rest = max(0, e.wrappedValue.rest - 15) }, up: { e.wrappedValue.rest = min(600, e.wrappedValue.rest + 15) })
                stepper(time ? "Zeit von" : "Wdh. von", time ? Fmt.clock(e.wrappedValue.low) : "\(e.wrappedValue.low)",
                        down: { e.wrappedValue.low = max(step, e.wrappedValue.low - step) },
                        up: { e.wrappedValue.low += step; e.wrappedValue.high = max(e.wrappedValue.high, e.wrappedValue.low) })
                stepper("bis", time ? Fmt.clock(e.wrappedValue.high) : "\(e.wrappedValue.high)",
                        down: { e.wrappedValue.high = max(step, e.wrappedValue.high - step); e.wrappedValue.low = min(e.wrappedValue.low, e.wrappedValue.high) },
                        up: { e.wrappedValue.high += step })
            }
        }
        .padding(.bottom, 8)
    }

    private func stepper(_ label: String, _ value: String, down: @escaping () -> Void, up: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            Text(label).font(T.font(14)).foregroundStyle(T.muted).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 2)
            Button(action: down) { Image(systemName: "minus").font(.system(size: 12)).frame(width: 32, height: 48).contentShape(Rectangle()) }.accessibilityLabel("\(label) weniger")
            Text(value).font(T.font(16, .medium)).monospacedDigit().frame(minWidth: 32)
            Button(action: up) { Image(systemName: "plus").font(.system(size: 12)).frame(width: 32, height: 48).contentShape(Rectangle()) }.accessibilityLabel("\(label) mehr")
        }
        .buttonStyle(.plain)
    }

    private func save() {
        let p = plan ?? {
            let n = Plan(name: "", weekdays: [], order: (plans.map(\.order).max() ?? -1) + 1, entries: [])
            ctx.insert(n)
            return n
        }()
        p.name = name.trimmingCharacters(in: .whitespaces)
        p.weekdays = Array(days)
        p.entries = entries
        try? ctx.save()
        dismiss()
    }
}

struct PlanAssistant: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var plans: [Plan]
    @Query private var exercises: [Exercise]
    @State private var wish = ""
    @State private var days = 3
    @State private var minutes = 60
    @State private var drafts: [DraftPlan] = []
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        SheetFrame(title: "KI-Vorschlag") {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Was ist dein Ziel?")
                TextField("z. B. Gesäß aufbauen, dazu Rücken und Arme definieren", text: $wish, axis: .vertical)
                    .lineLimit(3...6).padding(16).well()
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Tage pro Woche")
                HStack(spacing: 8) { ForEach(1...5, id: \.self) { n in ChoiceChip(title: "\(n)", on: days == n) { days = n } } }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Dauer")
                HStack(spacing: 8) { ForEach([30, 45, 60, 90], id: \.self) { n in ChoiceChip(title: "\(n) Min.", on: minutes == n) { minutes = n } } }
            }
            Button { Task { await ask() } } label: { if busy { ProgressView() } else { Text(drafts.isEmpty ? "Plan vorschlagen" : "Neuen Vorschlag holen") } }
                .buttonStyle(OutlineButton()).disabled(busy || wish.trimmingCharacters(in: .whitespaces).isEmpty)
            if let error { ErrorNote(text: error) }
            ForEach(drafts) { d in
                VStack(alignment: .leading, spacing: 8) {
                    Text(d.name).font(T.font(20, .medium))
                    if !d.weekdays.isEmpty { Text(Weekdays.text(d.weekdays)).font(T.font(14)).foregroundStyle(T.muted) }
                    ForEach(d.entries) { e in
                        HStack(spacing: 8) {
                            GearTile(spec: GearSpec(shape: known(e.name)?.shape ?? e.shape), side: 40)
                            Text(e.name).font(T.font(14))
                            Spacer()
                            Text("\(e.sets) × \(e.low == e.high ? "\(e.low)" : "\(e.low)–\(e.high)")\(e.mode == .time ? " Sek." : "")").font(T.font(14)).foregroundStyle(T.muted)
                        }
                    }
                }
                .padding(16).well()
            }
            if !drafts.isEmpty { Text("Nach dem Übernehmen kannst du jeden Plan frei ändern. Bei Schmerzen oder Verletzungen sprich vorher mit Arzt oder Physiotherapie.").font(T.font(12)).foregroundStyle(T.muted) }
        } footer: {
            Button(drafts.count == 1 ? "Plan übernehmen" : "Pläne übernehmen", action: adopt).buttonStyle(PrimaryButton()).disabled(drafts.isEmpty || busy)
        }
        .interactiveDismissDisabled(busy)
    }

    private func known(_ name: String) -> CatalogExercise? { CatalogExercise.all.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } }

    private func ask() async {
        busy = true; error = nil
        defer { busy = false }
        do { drafts = try await TrainingAI.plans(wish: "\(wish). Genau \(days) Trainingstage pro Woche, je etwa \(minutes) Minuten.", known: exercises) }
        catch { self.error = error.localizedDescription }
    }

    private func adopt() {
        var pool = exercises.filter { !$0.archived }
        var order = (plans.map(\.order).max() ?? -1) + 1
        for d in drafts {
            let list = d.entries.map { e -> PlanEntry in
                let x: Exercise
                if let hit = pool.first(where: { $0.name.caseInsensitiveCompare(e.name) == .orderedSame }) { x = hit } else {
                    x = known(e.name)?.make() ?? Exercise(name: e.name, muscle: e.muscle, mode: e.mode, gear: GearSpec(shape: e.shape))
                    ctx.insert(x)
                    pool.append(x)
                }
                return PlanEntry(exerciseID: x.id, sets: e.sets, low: e.low, high: e.high, rest: e.rest)
            }
            ctx.insert(Plan(name: d.name, weekdays: d.weekdays, order: order, entries: list))
            order += 1
        }
        try? ctx.save()
        dismiss()
    }
}
