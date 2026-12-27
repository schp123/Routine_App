import AVFoundation
import SwiftUI

/// Nimmt auf, bis der Nutzer selbst auf „Fertig“ tippt. Pausen beim Sprechen beenden nichts.
@MainActor
final class VoiceRecorder: NSObject, ObservableObject {
    @Published private(set) var started: Date?
    @Published private(set) var level: Double = 0

    /// Sicherheitsgrenze, falls die Aufnahme vergessen wird.
    static let limit: TimeInterval = 180
    private var recorder: AVAudioRecorder?
    private var meter: Task<Void, Never>?

    var recording: Bool { started != nil }

    func start(onLimit: @escaping () -> Void) async throws {
        guard !recording else { return }
        guard await AVAudioApplication.requestRecordPermission() else {
            throw AppError("Kein Zugriff aufs Mikrofon. Erlaube ihn in den iPhone-Einstellungen unter „Routine“.")
        }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.record, mode: .default)
            try s.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("mahlzeit.m4a")
            try? FileManager.default.removeItem(at: url)
            let r = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue])
            r.isMeteringEnabled = true
            guard r.record() else { throw AppError("") }
            recorder = r
        } catch {
            release()
            throw AppError("Die Aufnahme ließ sich nicht starten. Läuft gerade ein Anruf?")
        }
        started = .now
        meter = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, let r = self.recorder, let t = self.started, !Task.isCancelled else { return }
                r.updateMeters()
                // −50 dB (leise) bis 0 dB (laut) auf 0 bis 1
                self.level = min(1, max(0, (Double(r.averagePower(forChannel: 0)) + 50) / 50))
                if Date().timeIntervalSince(t) > Self.limit { onLimit(); return }
            }
        }
    }

    /// Beendet die Aufnahme und gibt den Ton zurück. Die Datei wird gleich gelöscht.
    func finish() -> Data? {
        guard let r = recorder, let t = started else { return nil }
        let long = Date().timeIntervalSince(t) > 0.6
        r.stop()
        let data = long ? try? Data(contentsOf: r.url) : nil
        r.deleteRecording()
        release()
        return data
    }

    func cancel() {
        guard let r = recorder else { return }
        r.stop()
        r.deleteRecording()
        release()
    }

    private func release() {
        meter?.cancel()
        recorder = nil
        started = nil
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Aufnahmeknopf mit Zeit und Pegel. Liefert den erkannten Text.
struct VoiceButton: View {
    let title: String
    let onText: (String) -> Void
    @Binding var error: String?
    @Binding var active: Bool
    @StateObject private var voice = VoiceRecorder()
    @State private var writing = false

    var body: some View {
        Group {
            if let t = voice.started {
                VStack(spacing: 0) {
                    HStack(spacing: 16) {
                        Circle().fill(Color(hex: "#E0564A")).frame(width: 10, height: 10).accessibilityHidden(true)
                        Text(t, style: .timer).font(T.font(20, .medium)).monospacedDigit()
                        Spacer()
                        Button("Abbrechen") { voice.cancel(); active = false }.font(T.font(14)).frame(minHeight: 56)
                        Button("Fertig", action: finish).font(T.font(16, .semibold)).foregroundStyle(T.ink)
                            .padding(.horizontal, 16).frame(minHeight: 40).background(Capsule().fill(.white))
                    }
                    .buttonStyle(.plain).padding(.horizontal, 16)
                    GeometryReader { g in Rectangle().fill(T.amber).frame(width: g.size.width * voice.level).animation(.linear(duration: 0.1), value: voice.level) }
                        .frame(height: 4).accessibilityHidden(true)
                }
                .foregroundStyle(.white).background(T.ink).rounded(T.card)
            } else {
                Button(action: start) {
                    HStack(spacing: 8) {
                        if writing { ProgressView().tint(.white); Text("Wird aufgeschrieben") }
                        else { Image(systemName: "mic").font(.system(size: 16)); Text(title) }
                    }
                }
                .buttonStyle(PrimaryButton()).disabled(writing)
            }
        }
        .onDisappear { voice.cancel() }
    }

    private func start() {
        error = nil
        guard AIConfig.hasKey else { error = "Für die Spracheingabe fehlt noch dein Groq-Key. Trag ihn in den Einstellungen ein."; return }
        Task {
            do { try await voice.start(onLimit: finish); active = true }
            catch { self.error = error.localizedDescription }
        }
    }

    private func finish() {
        let data = voice.finish()
        guard let data else { active = false; error = "Das war zu kurz. Tippe an, sprich und tippe dann auf „Fertig“."; return }
        writing = true
        Task {
            defer { writing = false; active = false }
            do { onText(try await Groq.transcribe(data)) } catch { self.error = error.localizedDescription }
        }
    }
}
