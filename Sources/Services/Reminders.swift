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

    static func reschedule(_ ctx: ModelContext) {
        let center = UNUserNotificationCenter.current()
        var ids: [String] = []
        for offset in -1..<8 { for s in Slot.allCases { ids.append("\(Date().adding(days: offset).dayKey)-\(s.rawValue)") } }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard on else { return }
        let items = (try? ctx.fetch(FetchDescriptor<Item>())) ?? []
        let checks = (try? ctx.fetch(FetchDescriptor<Check>())) ?? []
        for offset in 0..<7 {
            let day = Date().adding(days: offset)
            let open = RoutineLogic.due(items, on: day).filter { !RoutineLogic.isDone($0, day: day, checks: checks) }
            for slot in Slot.allCases {
                let names = open.filter { $0.slot == slot }.map(\.item.name)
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
