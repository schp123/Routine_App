import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Satzpause auf Sperrbildschirm und Dynamic Island.
struct RestAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var end: Date
        var next: String
    }
    var title: String
}

/// Wird von der App gesetzt. Die Knöpfe laufen dort, nicht im Widget.
@MainActor
enum RestControl { static var handler: ((Int) -> Void)? }

struct RestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Satzpause ändern"
    static let isDiscoverable = false
    /// Sekunden dazu, 0 = Pause beenden
    @Parameter(title: "Sekunden") var seconds: Int
    init() {}
    init(_ s: Int) { seconds = s }
    func perform() async throws -> some IntentResult {
        let s = seconds
        await MainActor.run { RestControl.handler?(s) }
        return .result()
    }
}

struct RestLiveView: View {
    let state: RestAttributes.ContentState
    let title: String
    let over: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(over ? title : "Pause").font(T.font(14)).opacity(0.72)
                    if over { Text("Pause vorbei").font(T.font(24, .medium)) }
                    else { Text(timerInterval: state.start...state.end, countsDown: true).font(T.font(40, .medium)).monospacedDigit().tracking(-0.8) }
                }
                Spacer(minLength: 0)
                if over { button("Fertig", 0, strong: true) } else { button("+15", 15, strong: false); button("Weiter", 0, strong: true) }
            }
            if !over { ProgressView(timerInterval: state.start...state.end, countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() }).tint(T.amber) }
            Text(state.next).font(T.font(14)).lineLimit(1)
        }
        .foregroundStyle(.white).padding(16)
    }

    private func button(_ t: String, _ s: Int, strong: Bool) -> some View {
        Button(intent: RestIntent(s)) {
            Text(t).font(T.font(16, .medium)).foregroundStyle(strong ? T.ink : .white).padding(.horizontal, 16).frame(minHeight: 48)
                .background(Capsule().fill(strong ? Color.white : Color.white.opacity(0.16)))
        }
        .buttonStyle(.plain)
    }
}
