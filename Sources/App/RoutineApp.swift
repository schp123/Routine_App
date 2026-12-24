import SwiftUI
import SwiftData

@main
struct RoutineApp: App {
    private let container: ModelContainer
    private static let args = ProcessInfo.processInfo.arguments

    init() {
        let demo = Self.args.contains("-demo")
        let schema = Schema([Item.self, Check.self, Meal.self, Shot.self, Weight.self, Review.self, Feel.self])
        // Ordner vorab anlegen, sonst meldet die Datenbank beim ersten Start Fehler.
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        do {
            container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: demo)])
        } catch {
            fatalError("Datenbank konnte nicht geöffnet werden: \(error)")
        }
        let ctx = container.mainContext
        if demo { Demo.fill(ctx) } else { RoutineLogic.seedIfNeeded(ctx) }
    }

    var body: some Scene {
        WindowGroup { RootView() }.modelContainer(container)
    }
}

enum Tab: String { case today, food, face, body }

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

    var body: some View {
        Group {
            switch tab {
            case .today: TodayView(openBody: { tab = .body })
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
        .sheet(isPresented: $adding) { ProductEditor(item: nil) }
        .onChange(of: phase, initial: true) { _, p in
            if p == .active { Task { await Health.shared.sync(ctx) } }
            if p == .active || p == .background { Reminders.reschedule(ctx) }
        }
    }

    private var bar: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: 0) {
                tabButton("Heute", .today)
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
            .padding(.horizontal, 12).padding(.vertical, 6)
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
