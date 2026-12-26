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
                             Exercise.self, Plan.self, Workout.self])
        // Ordner vorab anlegen, sonst meldet die Datenbank beim ersten Start Fehler.
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        do {
            container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: demo)])
        } catch {
            fatalError("Datenbank konnte nicht geöffnet werden: \(error)")
        }
        let ctx = container.mainContext
        if demo { Demo.fill(ctx) } else { RoutineLogic.seedIfNeeded(ctx) }
        UNUserNotificationCenter.current().delegate = Foreground.shared
        if !demo || Self.args.contains("-workout") { WorkoutSession.shared.resume(ctx) }
    }

    var body: some Scene {
        WindowGroup { RootView() }.modelContainer(container)
    }
}

/// Zeigt Erinnerungen auch bei geöffneter App. Das Pausenende meldet dort das Training selbst.
final class Foreground: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Foreground()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done(n.request.identifier == "rest" ? [] : [.banner, .sound])
    }
}

enum Tab: String { case today, training, food, face, body }

enum CameraTarget: Identifiable {
    case face(due: String?), mirror(due: String?)
    var id: String { isFace ? "face" : "mirror" }
    var isFace: Bool { if case .face = self { true } else { false } }
    var due: String? { switch self { case .face(let d), .mirror(let d): d } }
}

struct RootView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var phase
    @State private var tab: Tab = {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-tab"), i + 1 < a.count { return Tab(rawValue: a[i + 1]) ?? .today }
        return .today
    }()
    @State private var adding = ProcessInfo.processInfo.arguments.contains("-add")
    @State private var workout = ProcessInfo.processInfo.arguments.contains("-workout")

    var body: some View {
        Group {
            switch tab {
            case .today: TodayView(openBody: { tab = .body }, openTraining: { tab = .training })
            case .training: TrainingView(openWorkout: { workout = true })
            case .food: FoodView()
            case .face: FaceView()
            case .body: BodyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) { bar }
        .background(Color.white.ignoresSafeArea())
        .foregroundStyle(T.ink)
        .tint(T.ink)
        .font(T.font(15))
        .fullScreenCover(isPresented: $workout) { WorkoutView() }
        .sheet(isPresented: $adding) { ProductEditor(item: nil) }
        .onChange(of: phase, initial: true) { _, p in
            if p == .active { Task { await Health.shared.sync(ctx) } }
            if p == .active || p == .background { Reminders.reschedule(ctx) }
        }
    }

    private var bar: some View {
        VStack(spacing: 0) {
            WorkoutStrip { workout = true }
            Hairline()
            HStack(spacing: 0) {
                tabButton("Heute", .today)
                tabButton("Training", .training)
                tabButton("Essen", .food)
                Button { adding = true } label: {
                    Image(systemName: "plus").font(.system(size: 18, weight: .regular)).foregroundStyle(.white)
                        .frame(width: 46, height: 46).background(T.ink)
                }
                .accessibilityLabel("Neues Produkt")
                .frame(maxWidth: .infinity)
                tabButton("Gesicht", .face)
                tabButton("Körper", .body)
            }
            .padding(.horizontal, 6).padding(.vertical, 6)
        }
        .background(Color.white.ignoresSafeArea())
    }

    private func tabButton(_ title: String, _ t: Tab) -> some View {
        Button { tab = t } label: {
            Text(title).font(T.font(13, tab == t ? .semibold : .regular)).foregroundStyle(tab == t ? T.ink : T.muted)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == t ? .isSelected : [])
    }
}
