import Foundation
import SwiftData
import UserNotifications

/// Erinnert je Tageszeit nur an das, was noch offen ist. Plant immer eine Woche voraus.
@MainActor
enum Reminders {
    static let defaults: [Slot: Int] = [.morning: 8 * 60, .day: 13 * 60, .evening: 21 * 60 + 30]

    static var on: Bool { UserDefaults.standard.bool(forKey: "remindersOn") }
    static func minutes(_ s: Slot) -> Int { UserDefaults.standard.object(forKey: "reminder-\(s.rawValue)") as? Int ?? defaults[s]! }
    static func setMinutes(_ m: Int, _ s: Slot) { UserDefaults.standard.set(m, forKey: "reminder-\(s.rawValue)") }

    static func allow() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func enable() async -> Bool {
        let ok = await allow()
        UserDefaults.standard.set(ok, forKey: "remindersOn")
        return ok
    }

    static func disable() {
        UserDefaults.standard.set(false, forKey: "remindersOn")
        UNUserNotificationCenter.current().getPendingNotificationRequests { list in
            let ids = list.map(\.identifier).filter { !$0.hasPrefix("feel-") }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    /// Fragt eine Stunde nach dem Essen nach dem Befinden.
    static func askAfterMeal(_ title: String) {
        guard UserDefaults.standard.bool(forKey: "askAfterMeal") else { return }
        let n = UNMutableNotificationContent()
        n.title = "Wie geht es dir?"
        n.body = "Nach: \(title)"
        n.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "feel-\(UUID().uuidString)", content: n,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)))
    }

    /// Produkte, bei denen in den nächsten Wochen Bescheid gegeben wird. Einmal pro Packung.
    private static func low(_ ctx: ModelContext) -> [(Item, Int)] {
        let items = (try? ctx.fetch(FetchDescriptor<Item>())) ?? [], checks = (try? ctx.fetch(FetchDescriptor<Check>())) ?? []
        return SupplementCheck.stocked(items).compactMap { i in
            guard let d = i.daysLeft(checks), d <= 35, let since = i.stockDate else { return nil }
            // Schon gemeldet, wenn die 7-Tage-Marke vor mehr als einem Tag erreicht war.
            let key = "stockTold-\(i.id)", told = UserDefaults.standard.object(forKey: key) as? Date
            if d <= 7 {
                if let told, told > since, told < Date().adding(days: -1) { return nil }
                if told == nil || told! < since { UserDefaults.standard.set(Date(), forKey: key) }
            }
            return (i, d)
        }
    }

    static func reschedule(_ ctx: ModelContext) {
        let center = UNUserNotificationCenter.current()
        let planned = on ? Set(low(ctx).map { "stock-\($0.0.id)" }) : []
        var ids: [String] = []
        for offset in -1..<8 { for s in Slot.allCases { ids.append("\(Date().adding(days: offset).dayKey)-\(s.rawValue)") } }
        center.getPendingNotificationRequests { list in
            center.removePendingNotificationRequests(withIdentifiers: list.map(\.identifier).filter { $0.hasPrefix("stock-") && !planned.contains($0) })
        }
        center.removePendingNotificationRequests(withIdentifiers: ids + ["week"])
        guard on else { return }
        let items = (try? ctx.fetch(FetchDescriptor<Item>())) ?? []
        let checks = (try? ctx.fetch(FetchDescriptor<Check>())) ?? []
        for (i, d) in low(ctx) {
            let n = UNMutableNotificationContent()
            n.title = "\(i.publicName) geht zur Neige"
            n.body = d <= 7 ? "Reicht noch etwa \(max(d, 0)) Tage." : "Reicht noch etwa eine Woche."
            if i.kind == .medication { n.body += " Denk an ein neues Rezept." }
            n.sound = .default
            let day = Date().adding(days: max(0, d - 7))
            guard var when = Calendar.app.date(bySettingHour: 10, minute: 7, second: 0, of: day) else { continue }
            if when <= .now { when = when.adding(days: 1) }
            center.add(UNNotificationRequest(identifier: "stock-\(i.id)", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: Calendar.app.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)))
        }
        let week = UNMutableNotificationContent()
        week.title = "Dein Wochenrückblick ist da"
        week.body = "Sieh dir an, was gut lief, und wähl ein Ziel für nächste Woche."
        week.sound = .default
        center.add(UNNotificationRequest(identifier: "week", content: week, trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 18, minute: 7, weekday: 1), repeats: true)))
        for offset in 0..<7 {
            let day = Date().adding(days: offset)
            let open = RoutineLogic.due(items, on: day).filter { !RoutineLogic.isDone($0, day: day, checks: checks) }
            for slot in Slot.allCases {
                let names = open.filter { $0.slot == slot }.map(\.item.publicName)
                guard !names.isEmpty else { continue }
                var c = Calendar.app.dateComponents([.year, .month, .day], from: day)
                let m = minutes(slot)
                c.hour = m / 60; c.minute = m % 60
                guard let when = Calendar.app.date(from: c), when > .now else { continue }
                let n = UNMutableNotificationContent()
                n.title = slot.title
                n.body = names.joined(separator: ", ")
                n.sound = .default
                center.add(UNNotificationRequest(identifier: "\(day.dayKey)-\(slot.rawValue)", content: n,
                                                 trigger: UNCalendarNotificationTrigger(dateMatching: c, repeats: false)))
            }
        }
    }
}

/// Medikamente stehen auf dem Sperrbildschirm nur mit Namen, wenn der Nutzer das will.
extension Item {
    var masked: Bool { kind == .medication && !UserDefaults.standard.bool(forKey: "medsVisible") }
    var publicName: String { masked ? "Medikament" : name }
}
