import Foundation
import CryptoKit

/// Direkter Zugang zu Google Health (früher Fitbit), weil Google die HRV nicht an Apple Health weitergibt.
/// Der Nutzer legt sich dafür einen eigenen, kostenlosen OAuth-Zugang an. Es gibt keinen Server dazwischen.
@MainActor
final class GoogleHealth: ObservableObject {
    static let shared = GoogleHealth()
    @Published private(set) var connected = !Keychain.get("googleRefresh").isEmpty

    private var access: (token: String, until: Date)?
    private static let scopes = ["sleep.readonly", "health_metrics_and_measurements.readonly"].map { "https://www.googleapis.com/auth/googlehealth.\($0)" }.joined(separator: " ")

    var clientID: String {
        get { UserDefaults.standard.string(forKey: "googleClient") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "googleClient") }
    }
    var validClient: Bool { clientID.hasSuffix(".apps.googleusercontent.com") && clientID.count > 40 }
    /// Bei iOS-Zugängen ist die Rückkehradresse die umgedrehte Client-ID.
    var scheme: String { "com.googleusercontent.apps." + clientID.replacingOccurrences(of: ".apps.googleusercontent.com", with: "") }
    private var redirect: String { scheme + ":/oauth2redirect" }

    struct Login { let url: URL; let verifier: String; let state: String }

    func login() throws -> Login {
        guard validClient else { throw AppError("Die Client-ID muss auf „.apps.googleusercontent.com“ enden.") }
        func random(_ n: Int) -> String { Data((0..<n).map { _ in UInt8.random(in: 0...255) }).urlSafe }
        let v = random(48), s = random(16)
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [.init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect), .init(name: "response_type", value: "code"),
                        .init(name: "scope", value: Self.scopes), .init(name: "code_challenge", value: Data(SHA256.hash(data: Data(v.utf8))).urlSafe),
                        .init(name: "code_challenge_method", value: "S256"), .init(name: "state", value: s), .init(name: "prompt", value: "consent")]
        return Login(url: c.url!, verifier: v, state: s)
    }

    func finish(_ callback: URL, _ login: Login) async throws {
        let q = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func item(_ n: String) -> String? { q.first { $0.name == n }?.value }
        guard item("state") == login.state else { throw AppError("Die Anmeldung wurde unterbrochen. Bitte noch einmal versuchen.") }
        guard let code = item("code") else { throw AppError("Google hat den Zugriff nicht freigegeben.") }
        let t = try await token(["grant_type": "authorization_code", "code": code, "code_verifier": login.verifier, "redirect_uri": redirect])
        guard let r = t.refresh_token, Keychain.set(r, for: "googleRefresh") else { throw AppError("Google hat keinen dauerhaften Zugang erteilt. Bitte noch einmal anmelden.") }
        if let s = t.scope, !Self.scopes.split(separator: " ").allSatisfy({ s.contains($0) }) {
            disconnect()
            throw AppError("Bitte bei Google beide Häkchen setzen: Schlaf und Gesundheitswerte.")
        }
        connected = true
    }

    func disconnect() {
        let old = Keychain.get("googleRefresh")
        Keychain.set("", for: "googleRefresh")
        access = nil
        connected = false
        guard !old.isEmpty else { return }
        Task {
            var r = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
            r.httpMethod = "POST"
            r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            r.httpBody = Data("token=\(old.formEncoded)".utf8)
            _ = try? await URLSession.shared.data(for: r)
        }
    }

    // MARK: Zugriff

    private struct Token: Decodable { let access_token: String; let expires_in: Double; let refresh_token: String?; let scope: String? }
    private struct Problem: Decodable { let error: String? }

    private func token(_ fields: [String: String]) async throws -> Token {
        var f = fields
        f["client_id"] = clientID
        var r = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!, timeoutInterval: 30)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(f.map { "\($0.key)=\($0.value.formEncoded)" }.joined(separator: "&").utf8)
        let (d, resp) = try await load(r)
        guard resp == 200, let t = try? JSONDecoder().decode(Token.self, from: d) else {
            if (try? JSONDecoder().decode(Problem.self, from: d))?.error == "invalid_grant" {
                Keychain.set("", for: "googleRefresh")
                connected = false
                throw AppError("Die Fitbit-Verbindung ist abgelaufen. Verbinde sie neu. Passiert das jede Woche, steht dein Google-Projekt noch auf „Testing“ statt „In production“.")
            }
            throw AppError("Google hat die Anmeldung abgelehnt (\(resp)). Prüfe die Client-ID.")
        }
        access = (t.access_token, Date().addingTimeInterval(t.expires_in - 60))
        return t
    }

    private func load(_ r: URLRequest) async throws -> (Data, Int) {
        do {
            let (d, resp) = try await URLSession.shared.data(for: r)
            return (d, (resp as? HTTPURLResponse)?.statusCode ?? 0)
        } catch { throw AppError("Keine Verbindung zu Google. Prüfe dein Internet.") }
    }

    private func bearer() async throws -> String {
        if let a = access, a.until > .now { return a.token }
        return try await token(["grant_type": "refresh_token", "refresh_token": Keychain.get("googleRefresh")]).access_token
    }

    private struct Page: Decodable { let dataPoints: [Point]?; let nextPageToken: String? }
    private struct GDate: Decodable { let year: Int; let month: Int; let day: Int; var key: String { String(format: "%04d-%02d-%02d", year, month, day) } }
    private struct Point: Decodable {
        struct HRV: Decodable { let date: GDate; let averageHeartRateVariabilityMilliseconds: Num? }
        struct RHR: Decodable { let date: GDate; let beatsPerMinute: Num? }
        struct Sleep: Decodable {
            struct Interval: Decodable { let startTime: String; let endTime: String }
            struct Meta: Decodable { let mainSleep: Bool? }
            struct Summary: Decodable {
                struct Stage: Decodable { let type: String; let minutes: Num? }
                let minutesAsleep: Num?; let minutesAwake: Num?; let stagesSummary: [Stage]?
            }
            let interval: Interval; let metadata: Meta?; let summary: Summary?
        }
        let dailyHeartRateVariability: HRV?
        let dailyRestingHeartRate: RHR?
        let sleep: Sleep?
    }

    private func points(_ type: String, method: String, filter: String, size: Int) async throws -> [Point] {
        var out: [Point] = [], page: String?
        for _ in 0..<8 {
            var c = URLComponents(string: "https://health.googleapis.com/v4/users/me/dataTypes/\(type)/dataPoints\(method)")!
            c.queryItems = [.init(name: "filter", value: filter), .init(name: "pageSize", value: "\(size)")] + (page.map { [.init(name: "pageToken", value: $0)] } ?? [])
            var r = URLRequest(url: c.url!, timeoutInterval: 30)
            r.setValue("Bearer \(try await bearer())", forHTTPHeaderField: "Authorization")
            let (d, status) = try await load(r)
            switch status {
            case 200: break
            case 401: access = nil; throw AppError("Google hat den Zugriff beendet. Bitte Fitbit neu verbinden.")
            case 403: throw AppError("Google sperrt den Zugriff. Prüfe, ob in deinem Google-Projekt die „Google Health API“ eingeschaltet ist.")
            case 429: throw AppError("Google bremst gerade. Versuch es später noch einmal.")
            default: throw AppError("Google Health meldet einen Fehler (\(status)) bei \(type).")
            }
            guard let p = try? JSONDecoder().decode(Page.self, from: d) else { throw AppError("Die Antwort von Google Health war nicht lesbar (\(type)).") }
            out += p.dataPoints ?? []
            guard let next = p.nextPageToken, !next.isEmpty else { break }
            page = next
        }
        return out
    }

    func fetch(from: Date) async throws -> [String: DayVitals] {
        var out: [String: DayVitals] = [:]
        let day = from.dayKey
        for p in try await points("daily-heart-rate-variability", method: "", filter: "daily_heart_rate_variability.date >= \"\(day)\"", size: 100) {
            if let h = p.dailyHeartRateVariability, let v = h.averageHeartRateVariabilityMilliseconds?.v, v > 0 { out[h.date.key, default: DayVitals()].hrv = v }
        }
        for p in try await points("daily-resting-heart-rate", method: "", filter: "daily_resting_heart_rate.date >= \"\(day)\"", size: 100) {
            if let h = p.dailyRestingHeartRate, let v = h.beatsPerMinute?.v, v > 0 { out[h.date.key, default: DayVitals()].restingHR = v }
        }
        let iso = ISO8601DateFormatter(), frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for p in try await points("sleep", method: ":reconcile", filter: "sleep.interval.civil_end_time >= \"\(day)\"", size: 25) {
            guard let s = p.sleep, s.metadata?.mainSleep != false, let sum = s.summary, let min = sum.minutesAsleep?.v, min > 60,
                  let a = iso.date(from: s.interval.startTime) ?? frac.date(from: s.interval.startTime),
                  let b = iso.date(from: s.interval.endTime) ?? frac.date(from: s.interval.endTime) else { continue }
            // Mehrere Einträge für eine Nacht: der längste zählt.
            if let old = out[b.dayKey]?.asleep, old >= min { continue }
            func stage(_ t: String) -> Double? { sum.stagesSummary?.first { $0.type == t }?.minutes?.v }
            var d = out[b.dayKey] ?? DayVitals()
            d.asleep = min; d.awake = stage("AWAKE") ?? sum.minutesAwake?.v; d.deep = stage("DEEP"); d.rem = stage("REM"); d.light = stage("LIGHT")
            d.bed = a; d.wake = b
            out[b.dayKey] = d
        }
        return out
    }
}

private extension Data {
    var urlSafe: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
}
private extension String {
    var formEncoded: String { addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? self }
}
