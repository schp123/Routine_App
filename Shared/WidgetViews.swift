import SwiftUI
import WidgetKit
import AppIntents

/// Hakt einen Eintrag ab, ohne die App zu öffnen.
struct TickIntent: AppIntent {
    static let title: LocalizedStringResource = "Eintrag abhaken"
    static let isDiscoverable = false
    @Parameter(title: "Eintrag") var entry: String
    @Parameter(title: "Tag") var day: String
    init() {}
    init(entry: String, day: String) { self.entry = entry; self.day = day }
    func perform() async throws -> some IntentResult {
        WidgetStore.tick(entry, day: day)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct RoutineEntry: TimelineEntry {
    let date: Date
    let items: [WidgetEntryItem]
    var day: String { date.dayKey }
    var slot: Slot {
        let h = Calendar.app.component(.hour, from: date)
        return h < 11 ? .morning : h < 17 ? .day : .evening
    }
    /// Offenes der Tageszeit zuerst, dann Liegengebliebenes, dann Späteres.
    var open: [WidgetEntryItem] {
        let order: [Slot] = [slot] + Slot.allCases.filter { $0 != slot }
        return items.filter { !$0.done }.sorted { order.firstIndex(of: $0.slot)! < order.firstIndex(of: $1.slot)! }
    }
    var done: Int { items.filter(\.done).count }
}

struct RoutineWidgetView: View {
    let entry: RoutineEntry
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(entry.done), in: 0...Double(max(entry.items.count, 1))) { Image(systemName: "pills.fill") } currentValueLabel: { Text("\(entry.items.count - entry.done)") }
                .gaugeStyle(.accessoryCircularCapacity).accessibilityLabel("\(entry.items.count - entry.done) offen")
        case .accessoryRectangular: rectangle
        case .systemMedium: medium
        default: small
        }
    }

    @ViewBuilder private var rectangle: some View {
        if let e = entry.open.first {
            HStack(spacing: 8) {
                Button(intent: TickIntent(entry: e.id, day: entry.day)) { Image(systemName: "circle").font(.system(size: 24)) }.buttonStyle(.plain).accessibilityLabel("\(e.name) abhaken")
                VStack(alignment: .leading, spacing: 0) {
                    Text(e.name).font(.headline).lineLimit(1)
                    Text(e.detail.isEmpty ? e.slot.title : e.detail).lineLimit(1)
                    Text("\(entry.done) von \(entry.items.count)").foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        } else { Label(entry.items.isEmpty ? "Nichts geplant" : "Alles erledigt", systemImage: "checkmark.circle") }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let e = entry.open.first {
                HStack(alignment: .top) {
                    PackSymbol(spec: e.symbol).frame(height: 56).shadow(color: T.ink.opacity(0.2), radius: 4, y: 4)
                    Spacer()
                    Text("\(entry.done)/\(entry.items.count)").font(T.font(12)).foregroundStyle(T.muted)
                }
                Spacer(minLength: 4)
                Text(e.name).font(T.font(16, .medium)).lineLimit(1).minimumScaleFactor(0.8)
                Text(e.detail.isEmpty ? e.slot.title : e.detail).font(T.font(12)).foregroundStyle(T.muted).lineLimit(1)
                Button(intent: TickIntent(entry: e.id, day: entry.day)) {
                    Text("Erledigt").font(T.font(14, .medium)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 32).background(Capsule().fill(T.ink))
                }
                .buttonStyle(.plain).padding(.top, 8)
            } else { finished }
        }
        .foregroundStyle(T.ink)
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 8) {
            if entry.open.isEmpty { finished } else {
                HStack {
                    Text(entry.open[0].slot.title).font(T.font(16, .medium))
                    Spacer()
                    Text("\(entry.done) von \(entry.items.count)").font(T.font(12)).foregroundStyle(T.muted)
                }
                HStack(alignment: .top, spacing: 8) {
                    ForEach(entry.open.prefix(4)) { e in
                        Button(intent: TickIntent(entry: e.id, day: entry.day)) {
                            VStack(spacing: 4) {
                                ZStack(alignment: .topTrailing) {
                                    PackSymbol(spec: e.symbol).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity).background(T.shape(T.inner).fill(.white.opacity(0.56)))
                                    Circle().strokeBorder(T.ink.opacity(0.4), lineWidth: 1).background(Circle().fill(.white)).frame(width: 16, height: 16).padding(4)
                                }
                                Text(e.name).font(T.font(12, .medium)).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: 80)
                        }
                        .buttonStyle(.plain).accessibilityLabel("\(e.name) abhaken")
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .foregroundStyle(T.ink)
    }

    private var finished: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 24))
            Spacer(minLength: 0)
            Text(entry.items.isEmpty ? "Nichts geplant" : "Alles erledigt").font(T.font(16, .medium))
            if !entry.items.isEmpty { Text("\(entry.done) von \(entry.items.count)").font(T.font(12)).foregroundStyle(T.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static let ground = LinearGradient(colors: [Color(hex: "#E9EDEE"), Color(hex: "#CBDCE4")], startPoint: .top, endPoint: .bottom)
}
