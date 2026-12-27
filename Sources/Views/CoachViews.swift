import SwiftUI
import SwiftData

struct CoachStart: Identifiable { let id = UUID(); var question: String? }

/// Coach-Karte für jeden Bereich. Zeigt einen Hinweis nur, wenn es einen Anlass gibt, sonst nur den Zugang.
struct CoachCard: View {
    let area: CoachArea
    @Environment(\.modelContext) private var ctx
    @ObservedObject private var vitals = VitalsStore.shared
    @State private var hints: [Hint] = []
    @State private var chat: CoachStart?

    var body: some View {
        Card {
            CardTitle("Coach")
            ForEach(hints.prefix(area == .today ? 1 : 2)) { h in
                VStack(alignment: .leading, spacing: 4) {
                    Text(h.title).font(T.font(16, .semibold))
                    Text(h.text).font(T.font(14)).foregroundStyle(T.muted)
                    Button("Was kann ich tun?") { chat = CoachStart(question: h.question) }.font(T.font(14, .medium)).underline().frame(minHeight: 48)
                }
                .padding(.horizontal, 16).padding(.top, 16).frame(maxWidth: .infinity, alignment: .leading).well()
            }
            Button("Coach fragen") { chat = CoachStart() }.buttonStyle(OutlineButton())
        }
        .onAppear {
            load()
            if ProcessInfo.processInfo.arguments.contains("-coach") { chat = CoachStart() }
        }
        .onChange(of: vitals.days) { _, _ in load() }
        .sheet(item: $chat, onDismiss: load) { CoachChat(start: $0, area: area) }
    }

    private func load() {
        let all = CoachData(ctx).hints()
        hints = area == .today ? all : all.filter { $0.area == area }
    }
}

struct CoachChat: View {
    let start: CoachStart
    let area: CoachArea
    @Environment(\.modelContext) private var ctx
    @AppStorage("coachOK") private var allowed = false
    @State private var lines: [ChatLine] = []
    @State private var text = ""
    @State private var busy = false
    @State private var error: String?
    @State private var speaking = false
    @State private var begun = false

    private var ideas: [String] {
        switch area {
        case .today: ["Worauf soll ich heute achten?", "Wie lief meine Woche?"]
        case .food: ["Was soll ich heute noch essen?", "Welche Nährstoffe fehlen mir?", "Passen meine NEMs zu meinem Essen?"]
        case .training: ["Soll ich heute hart trainieren?", "Wo kann ich mich steigern?"]
        case .body: ["Wie erholt bin ich?", "Wie schlafe ich besser?", "Was drückt meine HRV?"]
        }
    }

    var body: some View {
        SheetFrame(title: "Coach") {
            if !allowed { consent } else {
                if lines.isEmpty && !busy {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle("Zum Beispiel")
                        ForEach(ideas, id: \.self) { q in Button(q) { send(q) }.buttonStyle(OutlineButton()) }
                    }
                }
                ForEach(lines) { l in
                    Text(l.text).font(T.font(16)).textSelection(.enabled)
                        .foregroundStyle(l.mine ? .white : T.ink)
                        .padding(16)
                        .background { if l.mine { T.shape(T.inner).fill(T.ink) } }
                        .modifier(Bubble(mine: l.mine))
                        .frame(maxWidth: .infinity, alignment: l.mine ? .trailing : .leading)
                }
                if busy { HStack(spacing: 8) { ProgressView(); Text("Coach schaut auf deine Daten").foregroundStyle(T.muted) } }
                if let error {
                    ErrorNote(text: error)
                    if lines.last?.mine == true { Button("Noch einmal versuchen") { Task { await ask() } }.buttonStyle(OutlineButton()) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Deine Frage", text: $text, axis: .vertical).lineLimit(1...5).padding(16).well()
                    VoiceButton(title: "Einsprechen", onText: { send($0) }, error: $error, active: $speaking).disabled(busy)
                }
                Text("KI-Antworten können falsch sein und ersetzen keine ärztliche Beratung.").font(T.font(12)).foregroundStyle(T.muted)
            }
        } footer: {
            if allowed { Button("Senden") { send(text) }.buttonStyle(PrimaryButton()).disabled(busy || speaking || text.trimmingCharacters(in: .whitespaces).isEmpty) }
            else { Button("Einverstanden") { allowed = true; begin() }.buttonStyle(PrimaryButton()) }
        }
        .onAppear { if allowed { begin() } }
    }

    private var consent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Damit der Coach dir konkret helfen kann, bekommt er eine Zusammenfassung deiner Werte.").font(T.font(20, .medium))
            Text("Dazu gehören Essen und Nährstoffe, NEMs, Training, Gewicht, Schlaf, HRV, Puls und Befinden, außerdem Alter, Geschlecht und Größe. Fotos und dein Name gehören nicht dazu.")
            Text("Die Zusammenfassung geht bei jeder Frage an Groq (USA). Ohne deine Frage wird nichts verschickt. In den Einstellungen kannst du das jederzeit wieder ausschalten.").foregroundStyle(T.muted)
        }
    }

    private func begin() {
        guard !begun else { return }
        begun = true
        if let q = start.question { send(q) }
    }

    private func send(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !busy else { return }
        lines.append(ChatLine(mine: true, text: t))
        text = ""
        Task { await ask() }
    }

    private func ask() async {
        busy = true; error = nil
        defer { busy = false }
        do { lines.append(ChatLine(mine: false, text: try await Coach.answer(lines, facts: CoachData(ctx).facts()))) }
        catch { self.error = error.localizedDescription }
    }

    private struct Bubble: ViewModifier {
        let mine: Bool
        func body(content: Content) -> some View { if mine { content.padding(.leading, 40) } else { content.glass(T.inner).padding(.trailing, 16) } }
    }
}
