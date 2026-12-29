import SwiftUI
import SwiftData

struct WorkoutView: View {
    @ObservedObject private var session = WorkoutSession.shared
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var exercises: [Exercise]
    @Query private var workouts: [Workout]
    @Query private var plans: [Plan]

    @State private var picking = false
    @State private var replacing: UUID?
    @State private var finishing = false
    @State private var discarding = false
    @State private var summary: Workout?
    @State private var history: ExerciseStart?
    @FocusState private var focus: String?

    var body: some View {
        VStack(spacing: 0) {
            top
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if session.entries.isEmpty { Text("Füg deine erste Übung hinzu, dann geht es los.").foregroundStyle(T.muted) }
                    ForEach($session.entries) { $e in block($e).padding(16).glass() }
                    Button("Übung hinzufügen") { replacing = nil; picking = true }.buttonStyle(OutlineButton())
                    Button("Training verwerfen", role: .destructive) { discarding = true }
                        .font(T.font(14)).foregroundStyle(T.danger).frame(maxWidth: .infinity, minHeight: 48)
                }
                .padding(.horizontal, 16).padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom, spacing: 0) { if let end = session.restEnd { RestBar(end: end).background { BottomFade() } } }
        }
        .background { AmbientPage() }
        .foregroundStyle(T.ink).tint(T.ink).font(T.font(16))
        .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Fertig") { focus = nil } } }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            if ProcessInfo.processInfo.arguments.contains("-pause") { session.startRest(120) }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sensoryFeedback(.success, trigger: session.entries.flatMap(\.sets).filter(\.done).count)
        .sheet(isPresented: $picking) {
            ExerciseLibrary { e in
                if let id = replacing, let i = session.entries.firstIndex(where: { $0.id == id }) {
                    session.entries[i].exerciseID = e.id
                    session.entries[i].name = e.name
                    session.entries[i].sets = session.entries[i].sets.map { _ in SetLog() }
                } else { session.add(e) }
            }
        }
        .sheet(item: $history) { ExerciseEditor(exercise: $0.exercise) }
        .sheet(item: $summary, onDismiss: { dismiss() }) { WorkoutDetail(workout: $0) }
        .confirmationDialog("Training beenden?", isPresented: $finishing, titleVisibility: .visible) {
            Button("Beenden und speichern") { summary = session.finish(note: ""); if summary == nil { dismiss() } }
        } message: { Text(open > 0 ? "\(open) nicht abgehakte Sätze werden nicht gespeichert." : "Alle Sätze sind abgehakt.") }
        .confirmationDialog("Training verwerfen?", isPresented: $discarding, titleVisibility: .visible) {
            Button("Verwerfen", role: .destructive) { session.discard(); dismiss() }
        } message: { Text("Alle Sätze dieses Trainings gehen verloren.") }
    }

    private var all: [SetLog] { session.entries.flatMap(\.sets) }
    private var open: Int { all.filter { !$0.done }.count }

    private var top: some View {
        VStack(spacing: 8) {
            HStack(spacing: 16) {
                Button { dismiss() } label: { Image(systemName: "chevron.down").font(.system(size: 17)).frame(width: 40, height: 48, alignment: .leading).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Minimieren")
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.workout?.title ?? "").font(T.font(20, .medium)).lineLimit(1)
                    if let w = session.workout {
                        Text(w.start, style: .timer).font(T.font(14)).monospacedDigit().foregroundStyle(T.muted).accessibilityLabel("Trainingsdauer")
                    }
                }
                Spacer()
                Button("Beenden") { focus = nil; finishing = true }.buttonStyle(SmallButton()).disabled(all.allSatisfy { !$0.done })
                    .opacity(all.allSatisfy { !$0.done } ? 0.35 : 1)
            }
            .padding(.horizontal, 16)
            GeometryReader { g in
                Rectangle().fill(T.line)
                Rectangle().fill(T.ink).frame(width: all.isEmpty ? 0 : g.size.width * Double(all.count - open) / Double(all.count))
            }
            .frame(height: 2)
            .accessibilityHidden(true)
        }
        .padding(.top, 8)
    }

    private func block(_ e: Binding<WorkoutEntry>) -> some View {
        let v = e.wrappedValue
        let x = exercises.first { $0.id == v.exerciseID }
        let mode = x?.mode ?? .weight
        let prev = TrainingStats.previous(v.exerciseID, in: workouts, before: session.workout?.start ?? .now)
        let i = session.entries.firstIndex { $0.id == v.id } ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Button { if let x { history = ExerciseStart(exercise: x) } } label: {
                    HStack(spacing: 16) {
                        if let x { GearTile(spec: x.gear) }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(v.name).font(T.font(20, .medium)).tracking(-0.2).multilineTextAlignment(.leading)
                            let info = [v.target, x?.note ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
                            if !info.isEmpty { Text(info).font(T.font(14)).foregroundStyle(T.muted) }
                        }
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                Menu {
                    Menu("Pause: \(Fmt.clock(v.rest))") {
                        ForEach([0, 30, 45, 60, 90, 120, 150, 180, 240, 300], id: \.self) { s in Button(s == 0 ? "Keine" : Fmt.clock(s)) { e.wrappedValue.rest = s } }
                    }
                    if i > 0 { Button("Nach oben", systemImage: "arrow.up") { session.entries.swapAt(i, i - 1) } }
                    if i < session.entries.count - 1 { Button("Nach unten", systemImage: "arrow.down") { session.entries.swapAt(i, i + 1) } }
                    Button("Übung tauschen", systemImage: "arrow.triangle.2.circlepath") { replacing = v.id; picking = true }
                    Button("Entfernen", systemImage: "trash", role: .destructive) { session.entries.removeAll { $0.id == v.id } }
                } label: { Image(systemName: "ellipsis").frame(width: 40, height: 48).contentShape(Rectangle()) }
                .accessibilityLabel("Optionen für \(v.name)")
            }
            HStack(spacing: 8) {
                Text("Satz").frame(width: 40, alignment: .leading)
                Text("Zuletzt").frame(maxWidth: .infinity, alignment: .leading)
                if mode != .time { Text(mode == .reps ? "+ kg" : "kg").frame(width: 64) }
                Text(mode == .time ? "Min:Sek" : "Wdh.").frame(width: mode == .time ? 92 : 58)
                Color.clear.frame(width: 48, height: 1)
            }
            .font(T.font(12)).foregroundStyle(T.muted)
            ForEach(e.sets) { $s in
                let n = e.wrappedValue.sets.firstIndex { $0.id == s.id } ?? 0
                SetRow(set: $s, number: number(e.wrappedValue.sets, n), mode: mode, previous: match(prev, e.wrappedValue.sets, n),
                       fallback: n > 0 ? e.wrappedValue.sets[n - 1] : nil, focus: $focus,
                       onDone: { if $0 { session.startRest(e.wrappedValue.rest) } else { session.stopRest() } },
                       onDelete: { let id = s.id; e.wrappedValue.sets.removeAll { $0.id == id } })
            }
            Button("Satz hinzufügen") {
                var new = SetLog()
                if let last = e.wrappedValue.sets.last { new.kg = last.kg; new.reps = nil }
                e.wrappedValue.sets.append(new)
            }
            .font(T.font(14)).underline().frame(minHeight: 48)
        }
    }

    /// Aufwärmsätze zählen nicht mit.
    private func number(_ sets: [SetLog], _ n: Int) -> Int { sets.prefix(n + 1).filter { $0.kind != .warmup }.count }

    /// Vergleicht Aufwärm- mit Aufwärmsätzen und Arbeits- mit Arbeitssätzen.
    private func match(_ prev: [SetLog], _ sets: [SetLog], _ n: Int) -> SetLog? {
        guard sets.indices.contains(n) else { return nil }
        let warm = sets[n].kind == .warmup
        let pos = sets.prefix(n).filter { ($0.kind == .warmup) == warm }.count
        let same = prev.filter { ($0.kind == .warmup) == warm }
        return same.indices.contains(pos) ? same[pos] : nil
    }
}

struct SetRow: View {
    @Binding var set: SetLog
    let number: Int
    let mode: ExerciseMode
    let previous: SetLog?
    let fallback: SetLog?
    var focus: FocusState<String?>.Binding
    let onDone: (Bool) -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(SetLog.Kind.allCases) { k in Button(k.title) { set.kind = k } }
                Button("Satz löschen", systemImage: "trash", role: .destructive, action: onDelete)
            } label: {
                Text(set.kind.letter.isEmpty ? "\(number)" : set.kind.letter).font(T.font(16, .semibold))
                    .foregroundStyle(set.kind == .normal ? T.ink : T.amber).frame(width: 40, height: 48, alignment: .leading).contentShape(Rectangle())
            }
            .accessibilityLabel("Satz \(number), \(set.kind.title)")
            Button { if let p = previous { set.kg = p.kg; set.reps = p.reps } } label: {
                Text(previous.map { SetText.make($0, mode) } ?? "–").font(T.font(14)).foregroundStyle(T.muted).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(previous.map { "Zuletzt \(SetText.make($0, mode)), übernehmen" } ?? "Kein letzter Wert")
            if mode != .time {
                NumberBox(value: $set.kg, hint: (previous?.kg ?? fallback?.kg).map(Fmt.kg) ?? (mode == .reps ? "0" : ""), width: 64, id: set.id.uuidString + "kg", focus: focus, label: "Kilogramm")
            }
            if mode == .time { TimeBox(seconds: $set.reps, hint: previous?.reps ?? fallback?.reps, id: set.id.uuidString + "t", focus: focus) }
            else { NumberBox(value: Binding(get: { set.reps.map(Double.init) }, set: { set.reps = $0.map { Int(min(max($0, 0), 9999)) } }), hint: (previous?.reps ?? fallback?.reps).map(String.init) ?? "", width: 56, id: set.id.uuidString + "r", focus: focus, label: "Wiederholungen", decimal: false) }
            Button(action: toggle) {
                Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(set.done ? .white : T.ink)
                    .frame(width: 48, height: 48).background(Circle().fill(set.done ? T.ink : Color.white.opacity(0.72))).overlay(Circle().strokeBorder(set.done ? T.ink : Color(hex: "#73736F"), lineWidth: 1))
            }
            .buttonStyle(.plain).disabled(!canFinish && !set.done).opacity(canFinish || set.done ? 1 : 0.35)
            .accessibilityLabel("Satz \(number) abhaken").accessibilityAddTraits(set.done ? .isSelected : [])
        }
        .padding(.horizontal, 8).padding(.vertical, 4).background(T.shape(T.inner).fill(Color.white.opacity(set.done ? 0.56 : 0))).padding(.horizontal, -8)
    }

    private var canFinish: Bool { (set.reps ?? previous?.reps ?? fallback?.reps) != nil }

    /// Leere Felder übernehmen beim Abhaken den letzten Wert.
    private func toggle() {
        if !set.done {
            if set.kg == nil { set.kg = previous?.kg ?? fallback?.kg }
            if set.reps == nil { set.reps = previous?.reps ?? fallback?.reps }
            focus.wrappedValue = nil
        }
        set.done.toggle()
        onDone(set.done)
    }
}

struct NumberBox: View {
    @Binding var value: Double?
    let hint: String
    let width: CGFloat
    let id: String
    var focus: FocusState<String?>.Binding
    let label: String
    var decimal = true
    @State private var text = ""

    var body: some View {
        TextField(hint, text: $text)
            .keyboardType(decimal ? .decimalPad : .numberPad).multilineTextAlignment(.center).font(T.font(16, .medium)).monospacedDigit()
            .frame(width: width, height: 48).well(T.small)
            .focused(focus, equals: id).accessibilityLabel(label)
            .onAppear { text = shown }
            .onChange(of: text) { _, t in
                guard focus.wrappedValue == id else { return }
                value = t.isEmpty ? nil : Fmt.number(t).map { min(max($0, 0), 2000) }
            }
            .onChange(of: value) { _, _ in if focus.wrappedValue != id { text = shown } }
            .onChange(of: focus.wrappedValue) { _, f in if f != id { text = shown } }
    }
    private var shown: String { value.map(Fmt.kg) ?? "" }
}

/// Zeitfeld mit eigener Stoppuhr, z. B. für Plank.
struct TimeBox: View {
    @Binding var seconds: Int?
    let hint: Int?
    let id: String
    var focus: FocusState<String?>.Binding
    @State private var started: Date?

    var body: some View {
        HStack(spacing: 0) {
            Menu {
                ForEach([15, 30, 45, 60, 90, 120, 180, 300, 600, 900, 1200, 1800, 2700, 3600], id: \.self) { s in Button(Fmt.clock(s)) { seconds = s } }
            } label: {
                Group {
                    if let started { Text(started, style: .timer) }
                    else { Text(Fmt.clock(seconds ?? hint ?? 0)).foregroundStyle(seconds == nil ? T.muted : T.ink) }
                }
                .font(T.font(16, .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(width: 56, height: 48)
            }
            Button {
                if let s = started { seconds = max(1, Int(Date().timeIntervalSince(s))); started = nil } else { started = .now }
            } label: { Image(systemName: started == nil ? "play.fill" : "stop.fill").font(.system(size: 12)).frame(width: 40, height: 48).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(started == nil ? "Stoppuhr starten" : "Stoppuhr anhalten")
        }
        .well()
    }
}

struct RestBar: View {
    let end: Date
    @ObservedObject private var session = WorkoutSession.shared

    var body: some View {
        VStack(spacing: 0) {
            TimelineView(.periodic(from: .now, by: 0.5)) { t in
                let left = max(0, end.timeIntervalSince(t.date))
                GeometryReader { g in
                    Rectangle().fill(T.amber).frame(width: g.size.width * min(1, left / Double(max(session.restTotal, 1))))
                }
            }
            .frame(height: 4).accessibilityHidden(true)
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Pause").font(T.font(12)).opacity(0.75)
                    Text(timerInterval: min(Date.now, end)...end, countsDown: true).font(T.font(24, .medium)).monospacedDigit()
                }
                Spacer()
                button("−15") { session.shiftRest(-15) }.accessibilityLabel("15 Sekunden weniger")
                button("+15") { session.shiftRest(15) }.accessibilityLabel("15 Sekunden mehr")
                button("Weiter") { session.stopRest() }.accessibilityLabel("Pause überspringen")
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .foregroundStyle(.white).background(T.ink).rounded(T.card).padding(.horizontal, 8).padding(.bottom, 8)
    }

    private func button(_ t: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(t).font(T.font(16, .medium)).padding(.horizontal, 16).frame(minHeight: 48).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}

/// Leiste über den Reitern, solange ein Training läuft und minimiert ist.
struct WorkoutStrip: View {
    let open: () -> Void
    @ObservedObject private var session = WorkoutSession.shared
    var body: some View {
        if let w = session.workout {
            Button(action: open) {
                HStack {
                    Text(w.title).font(T.font(14, .semibold)).lineLimit(1)
                    Text(w.start, style: .timer).font(T.font(14)).monospacedDigit()
                    Spacer()
                    if let end = session.restEnd {
                        HStack(spacing: 4) { Text("Pause"); Text(timerInterval: min(Date.now, end)...end, countsDown: true).monospacedDigit().frame(width: 48, alignment: .trailing) }.font(T.font(14))
                    }
                    Image(systemName: "chevron.up").font(.system(size: 13))
                }
                .foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 48).background(Capsule().fill(T.ink)).contentShape(Capsule())
            }
            .buttonStyle(.plain).accessibilityHint("Laufendes Training öffnen")
        }
    }
}
