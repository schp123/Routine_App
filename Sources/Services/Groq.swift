import Foundation
import UIKit

enum AIConfig {
    static let defaultVision = "qwen/qwen3.8-27b"
    static let defaultText = "openai/gpt-oss-120b"
    static let speech = "whisper-large-v3"

    static var key: String { Keychain.get("groq") }
    static var hasKey: Bool { !key.isEmpty }
    static var vision: String { stored("visionModel", defaultVision) }
    static var text: String { stored("textModel", defaultText) }

    private static func stored(_ k: String, _ fallback: String) -> String {
        let v = (UserDefaults.standard.string(forKey: k) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? fallback : v
    }
}

/// Zahlen kommen von Modellen mal als Zahl, mal als Text.
struct Num: Decodable {
    let v: Double
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if let x = try? c.decode(Double.self) { v = x; return }
        let s = try c.decode(String.self)
        let cleaned = s.replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." }
        guard let x = Double(cleaned) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "keine Zahl") }
        v = x
    }
}

/// Ja/Nein kommt mal als true, mal als Text.
struct Flag: Decodable {
    let v: Bool
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if let x = try? c.decode(Bool.self) { v = x; return }
        v = ["true", "ja", "yes", "1"].contains(((try? c.decode(String.self)) ?? "").lowercased())
    }
}

enum Groq {
    private static let endpoint = URL(string: "https://api.groq.com/openai/v1/chat/completions")!

    static func json<R: Decodable>(_ type: R.Type, system: String, prompt: String, images: [UIImage] = [], maxSide: CGFloat = 1024, maxTokens: Int = 2500) async throws -> R {
        try await parsed(system: system, prompt: prompt, images: images, maxSide: maxSide, maxTokens: maxTokens) { try? JSONDecoder().decode(R.self, from: $0) }
    }

    /// Fragt nach JSON und wiederholt die Frage einmal von selbst, wenn die Antwort nicht lesbar ist.
    static func parsed<R>(system: String, prompt: String, images: [UIImage] = [], maxSide: CGFloat = 1024, maxTokens: Int, _ read: (Data) -> R?) async throws -> R {
        for attempt in 0..<2 {
            do {
                let raw = try await call(system: system, prompt: prompt, images: images, maxSide: maxSide, wantsJSON: true, maxTokens: maxTokens + attempt * 1000)
                if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"), a < b, let out = read(Data(raw[a...b].utf8)) { return out }
            } catch is Incomplete { continue }
        }
        throw AppError("Die KI-Antwort war zweimal unvollständig. Bitte noch einmal versuchen.")
    }

    /// Antwort abgeschnitten, leer oder kein gültiges JSON.
    private struct Incomplete: Error {}

    static func text(system: String, prompt: String) async throws -> String {
        do {
            return try await call(system: system, prompt: prompt, images: [], maxSide: 0, wantsJSON: false, maxTokens: 2500).trimmingCharacters(in: .whitespacesAndNewlines)
        } catch is Incomplete { throw AppError("Die KI hat nichts geantwortet. Bitte noch einmal versuchen.") }
    }

    private static func call(system: String, prompt: String, images: [UIImage], maxSide: CGFloat, wantsJSON: Bool, maxTokens: Int) async throws -> String {
        let key = AIConfig.key
        guard !key.isEmpty else { throw AppError("Für die KI fehlt noch dein Groq-Key. Trag ihn in den Einstellungen ein.") }

        var content: [[String: Any]] = [["type": "text", "text": prompt]]
        for img in images {
            guard let url = img.dataURL(maxSide: maxSide) else { throw AppError("Das Foto konnte nicht gelesen werden.") }
            content.append(["type": "image_url", "image_url": ["url": url]])
        }
        var body: [String: Any] = [
            "model": images.isEmpty ? AIConfig.text : AIConfig.vision,
            "temperature": 0.2,
            "max_completion_tokens": maxTokens,
            "reasoning_effort": images.isEmpty ? "low" : "none",
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": images.isEmpty ? prompt as Any : content as Any]
            ]
        ]
        if wantsJSON { body["response_format"] = ["type": "json_object"] }

        var waited = false
        while true {
            do {
                return try await send(body, key: key)
            } catch let e as HTTPProblem {
                if e.status == 400, e.message.localizedCaseInsensitiveContains("validate json") || e.message.localizedCaseInsensitiveContains("failed to generate json") { throw Incomplete() }
                if e.status == 400, body["reasoning_effort"] != nil, e.message.localizedCaseInsensitiveContains("reasoning") {
                    // Anderes Modell eingestellt, das diese Option nicht kennt.
                    body["reasoning_effort"] = nil
                } else if e.status == 429, !waited, let s = e.retryAfter, s <= 60 {
                    // Minutenlimit: kurz warten und von selbst weitermachen.
                    waited = true
                    try await Task.sleep(for: .seconds(s + 1))
                } else { throw AppError(e.readable) }
            }
        }
    }

    private struct HTTPProblem: Error {
        let status: Int
        let message: String
        var retryAfter: Double? = nil
        var readable: String {
            switch status {
            case 401: "Der Groq-Key wird nicht akzeptiert. Prüfe ihn in den Einstellungen."
            case 404: "Groq kennt das eingestellte Modell nicht mehr. Trag in den Einstellungen ein aktuelles ein."
            case 413: "Die Anfrage ist für das kostenlose Groq-Limit zu groß. Versuch es etwas kleiner oder kürzer."
            case 429: (retryAfter ?? 0) > 60 ? "Das kostenlose Groq-Limit ist erreicht. Es geht in etwa \(Int(((retryAfter ?? 60) / 60).rounded(.up))) Minuten weiter." : "Das kostenlose Groq-Limit ist gerade erreicht. Versuch es in einer Minute noch einmal."
            case 500...: "Groq ist gerade nicht erreichbar. Versuch es später noch einmal."
            default: "Groq meldet einen Fehler (\(status)): \(message)"
            }
        }
    }

    private struct Reply: Decodable {
        struct Choice: Decodable { struct Msg: Decodable { let content: String? }; let message: Msg; let finish_reason: String? }
        let choices: [Choice]
    }
    private struct Failure: Decodable { struct E: Decodable { let message: String? }; let error: E? }

    private static func send(_ body: [String: Any], key: String) async throws -> String {
        var req = URLRequest(url: endpoint, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data = try await fetch(req)
        let choice = (try? JSONDecoder().decode(Reply.self, from: data))?.choices.first
        guard let text = choice?.message.content, !text.isEmpty else { throw Incomplete() }
        if body["response_format"] != nil, choice?.finish_reason == "length" { throw Incomplete() }
        return text
    }

    private static func fetch(_ req: URLRequest) async throws -> Data {
        let data: Data, resp: URLResponse
        do {
            (data, resp) = try await URLSession.shared.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AppError("Keine Verbindung zur KI. Prüfe dein Internet.")
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let msg = (try? JSONDecoder().decode(Failure.self, from: data))?.error?.message ?? "unbekannt"
            let wait = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "retry-after").flatMap(Double.init)
            throw HTTPProblem(status: status, message: msg, retryAfter: wait)
        }
        return data
    }

    private struct Transcript: Decodable { let text: String }

    /// Sprache zu Text, auf Deutsch.
    static func transcribe(_ audio: Data) async throws -> String {
        let key = AIConfig.key
        guard !key.isEmpty else { throw AppError("Für die KI fehlt noch dein Groq-Key. Trag ihn in den Einstellungen ein.") }
        let mark = "routine-\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(mark)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("model", AIConfig.speech)
        field("language", "de")
        field("response_format", "json")
        field("prompt", "Mahlzeit mit Mengen: 200 g Skyr, eine Handvoll Heidelbeeren, 2 Scheiben Vollkornbrot, 1 EL Olivenöl.")
        body.append(Data("--\(mark)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"mahlzeit.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n".utf8))
        body.append(audio)
        body.append(Data("\r\n--\(mark)--\r\n".utf8))
        var req = URLRequest(url: URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(mark)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        do {
            let data = try await fetch(req)
            let text = (try? JSONDecoder().decode(Transcript.self, from: data))?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard text.count > 1 else { throw AppError("Es war nichts zu verstehen. Bitte noch einmal sprechen.") }
            return text
        } catch let e as HTTPProblem { throw AppError(e.readable) }
    }
}
