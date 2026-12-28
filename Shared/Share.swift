import Foundation
import Security

/// Was das Widget anzeigt: offene Einträge für heute und die nächsten Tage.
struct WidgetEntryItem: Codable, Identifiable, Equatable {
    var itemID: String
    var slot: Slot
    var name: String
    var detail: String
    var symbol: SymbolSpec
    var done: Bool
    var id: String { itemID + slot.rawValue }
}

struct WidgetTick: Codable, Equatable {
    var itemID: String
    var slot: Slot
    var day: String
    var on: Bool
    var at: Date
}

/// Gemeinsamer Speicher von App und Widget: geschützter Schlüsselbund auf diesem iPhone, ohne Server.
enum WidgetStore {
    private static let prefix = Bundle.main.object(forInfoDictionaryKey: "KeychainPrefix") as? String ?? ""

    static var days: [String: [WidgetEntryItem]] { get { read("days") ?? [:] } set { write(newValue, "days") } }
    static var pending: [WidgetTick] { get { read("pending") ?? [] } set { write(newValue, "pending") } }

    /// Vom Widget aus: Anzeige sofort ändern und für die App vormerken.
    static func tick(_ id: String, day: String) {
        var all = days
        guard let i = all[day]?.firstIndex(where: { $0.id == id }), let e = all[day]?[i] else { return }
        all[day]?[i].done.toggle()
        days = all
        pending.append(WidgetTick(itemID: e.itemID, slot: e.slot, day: day, on: !e.done, at: .now))
    }

    private static func read<V: Decodable>(_ key: String) -> V? { load(key).flatMap { try? JSONDecoder().decode(V.self, from: $0) } }
    private static func write<V: Encodable>(_ v: V, _ key: String) { if let d = try? JSONEncoder().encode(v) { save(d, key) } }

    #if targetEnvironment(simulator)
    // Ohne Signatur gibt es im Simulator keinen gemeinsamen Schlüsselbund.
    private static func file(_ key: String) -> URL { URL(fileURLWithPath: "/tmp/routine-share-\(key).json") }
    private static func load(_ key: String) -> Data? { try? Data(contentsOf: file(key)) }
    private static func save(_ d: Data, _ key: String) { try? d.write(to: file(key), options: .atomic) }
    #else
    private static func query(_ key: String) -> [String: Any]? {
        guard !prefix.isEmpty else { return nil }
        return [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "de.egler.routine.share",
                kSecAttrAccount as String: key, kSecAttrAccessGroup as String: prefix + "de.egler.routine.shared"]
    }
    private static func load(_ key: String) -> Data? {
        guard var q = query(key) else { return nil }
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }
    private static func save(_ d: Data, _ key: String) {
        guard var q = query(key) else { return }
        // Muss auch bei gesperrtem iPhone lesbar sein, sonst bleibt der Sperrbildschirm leer.
        let new: [String: Any] = [kSecValueData as String: d, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(q as CFDictionary, new as CFDictionary) == errSecItemNotFound {
            q.merge(new) { _, b in b }
            SecItemAdd(q as CFDictionary, nil)
        }
    }
    #endif
}
