import SwiftUI
import SwiftData
import UserNotifications
import AudioToolbox
import ActivityKit

/// Das laufende Training. Jede Änderung wird sofort gespeichert, damit beim Schließen der App nichts verloren geht.
@MainActor
final class WorkoutSession: ObservableObject {
    static let shared = WorkoutSession()

    @Published private(set) var workout: Workout?
    @Published var entries: [WorkoutEntry] = [] { didSet { if oldValue != entries { persist() } } }
    @Published private(set) var restEnd: Date?
    @Published private(set) var restTotal = 0

    private var ctx: ModelContext?
    private var ticker: Task<Void, Never>?

    /// Nimmt ein Training wieder auf, das beim letzten Schließen noch lief.
    func resume(_ ctx: ModelContext) {
        self.ctx = ctx
        guard workout == nil else { return }
        var d = FetchDescriptor<Workout>(predicate: #Predicate { $0.end == nil }, sortBy: [SortDescriptor(\.start, order: .reverse)])
        d.fetchLimit = 1
        guard let w = (try? ctx.fetch(d))?.first else { return }
        entries = w.entries
        workout = w
        if let t = UserDefaults.standard.object(forKey: "restEnd") as? Date, t > .now {
            restTotal = UserDefaults.standard.integer(forKey: "restTotal")
            restEnd = t
            watch()
            showLive()
        }
    }

    func start(plan: Plan?, exercises: [Exercise], history: [Workout], in ctx: ModelContext) {
        guard workout == nil else { return }
        self.ctx = ctx
        let list: [WorkoutEntry] = (plan?.entries ?? []).compactMap { p in
            guard let e = exercises.first(where: { $0.id == p.exerciseID }) else { return nil }
            let unit = e.mode == .time ? "Sek." : "Wdh."
            return WorkoutEntry(exerciseID: e.id, name: e.name, rest: p.rest,
                                target: "\(p.sets) × \(p.low == p.high ? "\(p.low)" : "\(p.low)–\(p.high)") \(unit)",
                                sets: (0..<max(1, p.sets)).map { _ in SetLog() })
        }
        let w = Workout(title: plan?.name ?? "Training", planID: plan?.id, entries: list)
        ctx.insert(w)
        try? ctx.save()
        entries = list
        workout = w
    }

    func add(_ e: Exercise) {
        entries.append(WorkoutEntry(exerciseID: e.id, name: e.name, sets: [SetLog(), SetLog(), SetLog()]))
    }

    func finish(note: String) -> Workout? {
        guard let w = workout, let ctx else { return nil }
        var kept = entries
        for i in kept.indices { kept[i].sets.removeAll { !$0.done } }
        kept.removeAll { $0.sets.isEmpty }
        w.entries = kept
        w.note = note
        w.end = .now
        try? ctx.save()
        RoutineLogic.completeFirst(.training, day: w.start, in: ctx)
        clear()
        Task { await WorkoutHealth.shared.sync(ctx) }
        return w
    }

    func discard() {
        if let w = workout { ctx?.delete(w); try? ctx?.save() }
        clear()
    }

    private func clear() {
        stopRest()
        workout = nil
        entries = []
    }

    private func persist() {
        guard let workout else { return }
        workout.entries = entries
        try? ctx?.save()
    }

    // MARK: Pause

    func startRest(_ seconds: Int) {
        guard seconds > 0 else { return }
        restTotal = seconds
        setRest(Date().addingTimeInterval(Double(seconds)))
        Task { if await Reminders.allow(), restEnd != nil { notify() } }
    }

    func shiftRest(_ seconds: Int) {
        guard let t = restEnd else { return }
        let new = t.addingTimeInterval(Double(seconds))
        guard new > .now else { stopRest(); return }
        restTotal = max(restTotal + seconds, 1)
        setRest(new)
        notify()
    }

    func stopRest() {
        ticker?.cancel()
        restEnd = nil
        tidyLive()
        UserDefaults.standard.removeObject(forKey: "restEnd")
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["rest"])
    }

    private func setRest(_ d: Date) {
        restEnd = d
        UserDefaults.standard.set(d, forKey: "restEnd")
        UserDefaults.standard.set(restTotal, forKey: "restTotal")
        watch()
        showLive()
    }

    private func watch() {
        ticker?.cancel()
        guard let t = restEnd else { return }
        ticker = Task {
            try? await Task.sleep(for: .seconds(max(0, t.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            // Bei geöffneter App vibriert sie selbst, sonst meldet sich die Mitteilung.
            let open = UIApplication.shared.applicationState == .active
            if open { AudioServicesPlayAlertSound(1007) }
            restEnd = nil
            // Gesperrt bleibt „Pause vorbei“ stehen, bis es weitergeht.
            if open { tidyLive() }
            UserDefaults.standard.removeObject(forKey: "restEnd")
        }
    }

    // MARK: Sperrbildschirm

    private func showLive() {
        guard let end = restEnd, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = RestAttributes.ContentState(start: min(end.addingTimeInterval(-Double(restTotal)), .now), end: end, next: next ?? "Weiter geht's.")
        // Nach Ablauf zeichnet iOS die Anzeige von selbst neu.
        let content = ActivityContent(state: state, staleDate: end)
        if let a = Activity<RestAttributes>.activities.first(where: { $0.activityState == .active || $0.activityState == .stale }) { Task { await a.update(content) } }
        else { _ = try? Activity.request(attributes: RestAttributes(title: workout?.title ?? "Training"), content: content) }
    }

    /// Räumt die Anzeige weg, wenn keine Pause mehr läuft.
    func tidyLive() {
        guard restEnd == nil else { return }
        for a in Activity<RestAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    private func notify() {
        guard let t = restEnd, t.timeIntervalSinceNow > 1 else { return }
        let n = UNMutableNotificationContent()
        n.title = "Pause vorbei"
        n.body = next ?? "Weiter geht's."
        n.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "rest", content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: t.timeIntervalSinceNow, repeats: false)))
    }

    /// Nächster offener Satz, z. B. „Beinpresse, Satz 3“.
    var next: String? {
        for e in entries { if let i = e.sets.firstIndex(where: { !$0.done }) { return "\(e.name), Satz \(i + 1)" } }
        return nil
    }
}
