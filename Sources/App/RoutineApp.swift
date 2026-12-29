import SwiftUI
import SwiftData
import UserNotifications

@main
struct RoutineApp: App {
    private let container: ModelContainer
    private static let args = ProcessInfo.processInfo.arguments

    init() {
        let demo = Self.args.contains("-demo")
        let schema = Schema([Item.self, Check.self, Meal.self, Shot.self, Weight.self, Review.self, Feel.self,
                             Exercise.self, Plan.self, Workout.self, LabValue.self])
        // Ordner vorab anlegen, sonst meldet die Datenbank beim ersten Start Fehler.
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        do {
            container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: demo)])
        } catch {
            fatalError("Datenbank konnte nicht geöffnet werden: \(error)")
        }
        let ctx = container.mainContext
        if demo { Demo.fill(ctx) } else { RoutineLogic.removeFaceData(ctx); RoutineLogic.seedIfNeeded(ctx) }
        UNUserNotificationCenter.current().delegate = Foreground.shared
        RestControl.handler = { s in if s == 0 { WorkoutSession.shared.stopRest() } else { WorkoutSession.shared.shiftRest(s) } }
        if !demo || Self.args.contains("-workout") { WorkoutSession.shared.resume(ctx) }
    }

    var body: some Scene {
        WindowGroup { if Self.args.contains("-widget") { WidgetPreview() } else { RootView() } }.modelContainer(container)
    }
}

/// Zeigt Erinnerungen auch bei geöffneter App. Das Pausenende meldet dort das Training selbst.
final class Foreground: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Foreground()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done(n.request.identifier == "rest" ? [] : [.banner, .sound])
    }
}

enum Tab: String { case today, training, food, body }

struct RootView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var phase
    @State private var tab: Tab = {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-tab"), i + 1 < a.count { return Tab(rawValue: a[i + 1]) ?? .today }
        return .today
    }()
    @State private var light = Daylight.current
    @State private var adding = ProcessInfo.processInfo.arguments.contains("-add")
    @State private var workout = ProcessInfo.processInfo.arguments.contains("-workout")

    var body: some View {
        Group {
            switch tab {
            case .today: TodayView(openBody: { tab = .body }, openTraining: { tab = .training }, add: { adding = true })
            case .training: TrainingView(openWorkout: { workout = true })
            case .food: FoodView()
            case .body: BodyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) { bar }
        .environment(\.daylight, light)
        .foregroundStyle(T.ink)
        .tint(T.ink)
        .font(T.font(16))
        .fullScreenCover(isPresented: $workout) { WorkoutView() }
        .sheet(isPresented: $adding) { ProductEditor(item: nil) }
        .onChange(of: phase, initial: true) { _, p in
            if p == .active { withAnimation(.easeInOut(duration: 1.2)) { light = .current } }
            if p == .active { WorkoutSession.shared.tidyLive(); Task { await Health.shared.sync(ctx); await WorkoutHealth.shared.sync(ctx); await VitalsStore.shared.refresh() } }
            if p == .active || p == .background { WidgetBridge.sync(ctx); Reminders.reschedule(ctx) }
        }
    }

    /// Schwebende Glasleiste, der Inhalt läuft darunter durch.
    private var bar: some View {
        VStack(spacing: 8) {
            WorkoutStrip { workout = true }
            HStack(spacing: 0) {
                tabButton("Heute", .today)
                tabButton("Training", .training)
                Button { adding = true } label: {
                    Image(systemName: "plus").font(.system(size: 20, weight: .medium)).foregroundStyle(.white)
                        .frame(width: 48, height: 48).background(Circle().fill(T.ink)).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Neues Produkt")
                .frame(width: 64)
                tabButton("Essen", .food)
                tabButton("Körper", .body)
            }
            .padding(8)
            .glassCapsule()
        }
        .padding(.horizontal, 16).padding(.top, 8)
        .background { BottomFade() }
    }

    private func tabButton(_ title: String, _ t: Tab) -> some View {
        Button { withAnimation(.snappy(duration: 0.24)) { tab = t } } label: {
            Text(title).font(T.font(14, tab == t ? .semibold : .regular)).foregroundStyle(tab == t ? T.ink : T.muted)
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background { if tab == t { Capsule().fill(Color.white.opacity(0.72)) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == t ? .isSelected : [])
    }
}
