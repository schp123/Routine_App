import Foundation
import HealthKit
import SwiftUI

/// Schritte, Energie, Schlaf und Vitalwerte aus Apple Health, HRV und Schlaf bei Bedarf direkt vom Fitbit (Google Health).
@MainActor
final class VitalsStore: ObservableObject {
    static let shared = VitalsStore()
    @Published private(set) var days: [String: DayVitals] = [:]
    @Published private(set) var loading = false
    @Published var message: String?

    private let store = HKHealthStore()
    private let file = URL.applicationSupportDirectory.appendingPathComponent("vitals.json")

    private init() {
        if ProcessInfo.processInfo.arguments.contains("-demo") { days = Self.demo(); return }
        days = (try? JSONDecoder().decode([String: DayVitals].self, from: Data(contentsOf: file))) ?? [:]
    }

    var healthOn: Bool { UserDefaults.standard.bool(forKey: "vitalsOn") }
    var today: DayVitals { days[Date().dayKey] ?? DayVitals() }
    subscript(_ d: Date) -> DayVitals { days[d.dayKey] ?? DayVitals() }
    var hasAny: Bool { !days.isEmpty }

    func series(_ n: Int, _ path: KeyPath<DayVitals, Double?>) -> [(Date, Double)] {
        (0..<n).reversed().compactMap { let d = Date().adding(days: -$0); return self[d][keyPath: path].map { (d.startOfDay, $0) } }
    }
    func average(_ n: Int, _ path: KeyPath<DayVitals, Double?>, skippingToday: Bool = false) -> Double? {
        let v = series(n, path).filter { !skippingToday || !Calendar.app.isDateInToday($0.0) }.map(\.1)
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }

    private static let sums: [(HKQuantityTypeIdentifier, HKUnit, WritableKeyPath<DayVitals, Double?>)] = [
        (.stepCount, .count(), \.steps), (.activeEnergyBurned, .kilocalorie(), \.active), (.basalEnergyBurned, .kilocalorie(), \.basal)]
    private static let means: [(HKQuantityTypeIdentifier, HKUnit, WritableKeyPath<DayVitals, Double?>)] = [
        (.heartRateVariabilitySDNN, .secondUnit(with: .milli), \.hrv), (.restingHeartRate, .count().unitDivided(by: .minute()), \.restingHR),
        (.respiratoryRate, .count().unitDivided(by: .minute()), \.breaths), (.oxygenSaturation, .percent(), \.oxygen)]

    func connectHealth() async {
        message = nil
        guard HKHealthStore.isHealthDataAvailable() else { message = "Apple Health ist auf diesem Gerät nicht verfügbar."; return }
        var types: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis)]
        (Self.sums + Self.means).forEach { types.insert(HKQuantityType($0.0)) }
        do {
            try await store.requestAuthorization(toShare: [], read: types)
            UserDefaults.standard.set(true, forKey: "vitalsOn")
            await refresh()
            if days.isEmpty { message = "Verbunden, aber noch ohne Daten. Prüfe in Apple Health unter „Apps“, ob Routine lesen darf." }
        } catch { message = "Apple Health ließ sich nicht verbinden." }
    }

    func refresh() async {
        guard !loading, !ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        guard healthOn || GoogleHealth.shared.connected else { return }
        loading = true
        defer { loading = false }
        var out = days
        let from = Date().adding(days: -60).startOfDay
        if healthOn {
            // Neu aufbauen, damit gelöschte Messungen verschwinden. Fitbit-Werte kommen danach wieder darüber.
            for i in 0...60 { out[Date().adding(days: -i).dayKey] = nil }
            for (id, unit, path) in Self.sums { await collect(id, unit, .cumulativeSum, path, from, &out) }
            for (id, unit, path) in Self.means { await collect(id, unit, .discreteAverage, path, from, &out) }
            for k in out.keys where out[k]?.hrv != nil && out[k]?.hrvSource == nil { out[k]?.hrvSource = "Apple Health" }
            await sleep(from, &out)
        }
        if GoogleHealth.shared.connected {
            do {
                for (k, g) in try await GoogleHealth.shared.fetch(from: from) {
                    var d = out[k] ?? DayVitals()
                    if let v = g.hrv { d.hrv = v; d.hrvSource = "Fitbit" }
                    if let v = g.restingHR { d.restingHR = v }
                    if let v = g.asleep { d.asleep = v; d.deep = g.deep; d.rem = g.rem; d.light = g.light; d.awake = g.awake; d.bed = g.bed; d.wake = g.wake }
                    out[k] = d
                }
            } catch {
                message = error.localizedDescription
                // Letzte bekannte Fitbit-Werte behalten.
                for (k, d) in days where d.hrvSource == "Fitbit" { out[k, default: DayVitals()].hrv = d.hrv; out[k]?.hrvSource = "Fitbit" }
            }
        }
        out = out.filter { $0.value != DayVitals() }
        days = out
        try? JSONEncoder().encode(out).write(to: file, options: [.atomic, .completeFileProtection])
    }

    func forgetFitbit() async {
        for (k, d) in days where d.hrvSource == "Fitbit" { days[k]?.hrv = nil; days[k]?.hrvSource = nil }
        await refresh()
    }

    /// Statistiken je Tag. Apple Health rechnet Doppelzählungen von iPhone und Armband dabei selbst heraus.
    private func collect(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ opt: HKStatisticsOptions, _ path: WritableKeyPath<DayVitals, Double?>, _ from: Date, _ out: inout [String: DayVitals]) async {
        var scope = HKQuery.predicateForSamples(withStart: from, end: nil)
        if id == .activeEnergyBurned {
            // Selbst eingetragene Trainings nicht zurücklesen, sie werden in der App dazugerechnet.
            scope = NSCompoundPredicate(andPredicateWithSubpredicates: [scope, NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: HKSource.default()))])
        }
        let q = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: scope),
            options: opt, anchorDate: from, intervalComponents: DateComponents(day: 1))
        guard let r = try? await q.result(for: store) else {
            // Bei einem Lesefehler bleiben die bisherigen Werte stehen.
            for (k, d) in days where k >= from.dayKey { if let v = d[keyPath: path] { out[k, default: DayVitals()][keyPath: path] = v } }
            return
        }
        for s in r.statistics() {
            guard let v = (opt == .cumulativeSum ? s.sumQuantity() : s.averageQuantity())?.doubleValue(for: unit), v > 0 else { continue }
            out[s.startDate.dayKey, default: DayVitals()][keyPath: path] = id == .oxygenSaturation ? v * 100 : v
        }
    }

    private func sleep(_ from: Date, _ out: inout [String: DayVitals]) async {
        let q = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: from, end: nil))],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        guard let list = try? await q.result(for: store) else {
            for (k, d) in days where k >= from.dayKey && d.asleep != nil {
                var o = out[k] ?? DayVitals()
                o.asleep = d.asleep; o.deep = d.deep; o.rem = d.rem; o.light = d.light; o.awake = d.awake; o.bed = d.bed; o.wake = d.wake
                out[k] = o
            }
            return
        }
        // Nacht = Tag des Aufwachens. Was ab 18 Uhr beginnt, gehört zum nächsten Tag.
        let nights = Dictionary(grouping: list) { s in s.startDate.addingTimeInterval(6 * 3600).dayKey }
        for (k, night) in nights {
            // Mehrere Quellen nicht addieren: Es zählt die mit dem meisten Schlaf.
            let best = Dictionary(grouping: night) { $0.sourceRevision.source.bundleIdentifier }.values
                .map(Self.summary).max { ($0.asleep ?? 0) < ($1.asleep ?? 0) }
            guard let b = best, (b.asleep ?? 0) > 60 else { continue }
            var d = out[k] ?? DayVitals()
            d.asleep = b.asleep; d.deep = b.deep; d.rem = b.rem; d.light = b.light; d.awake = b.awake; d.bed = b.bed; d.wake = b.wake
            out[k] = d
        }
    }

    private static func summary(_ s: [HKCategorySample]) -> DayVitals {
        func minutes(_ v: [HKCategoryValueSleepAnalysis]) -> Double {
            let raw = Set(v.map(\.rawValue))
            // Überlappende Abschnitte nur einmal zählen.
            var sum = 0.0, end = Date.distantPast
            for x in s.filter({ raw.contains($0.value) }).sorted(by: { $0.startDate < $1.startDate }) {
                let a = max(x.startDate, end)
                if x.endDate > a { sum += x.endDate.timeIntervalSince(a); end = x.endDate }
            }
            return sum / 60
        }
        var d = DayVitals()
        let sleep: [HKCategoryValueSleepAnalysis] = [.asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM]
        d.asleep = minutes(sleep)
        let deep = minutes([.asleepDeep]), rem = minutes([.asleepREM]), core = minutes([.asleepCore])
        if deep + rem + core > 0 { d.deep = deep; d.rem = rem; d.light = core; d.awake = minutes([.awake]) }
        let raw = Set(sleep.map(\.rawValue)), only = s.filter { raw.contains($0.value) }
        d.bed = only.map(\.startDate).min(); d.wake = only.map(\.endDate).max()
        return d
    }

    private static func demo() -> [String: DayVitals] {
        var out: [String: DayVitals] = [:]
        for i in 0..<60 {
            let w = sin(Double(i) * 1.7), u = cos(Double(i) * 0.9)
            var d = DayVitals()
            d.steps = i == 0 ? 6240 : 8200 + w * 2600; d.active = i == 0 ? 410 : 540 + w * 150; d.basal = 1780
            d.hrv = i == 0 ? 38 : 52 + u * 6 - ((i + 1) % 3 == 0 ? 11 : 0); d.hrvSource = "Fitbit"; d.restingHR = i == 0 ? 61 : 55 + w * 2
            d.asleep = i == 0 ? 372 : 430 + u * 35; d.deep = 68 + w * 12; d.rem = 92 + u * 14; d.light = (d.asleep ?? 0) - (d.deep ?? 0) - (d.rem ?? 0); d.awake = 31
            let day = Date().adding(days: -i).startOfDay
            d.wake = day.addingTimeInterval(6.8 * 3600); d.bed = d.wake?.addingTimeInterval(-((d.asleep ?? 0) + 31) * 60)
            d.breaths = 14.2; d.oxygen = 96.4
            out[day.dayKey] = d
        }
        return out
    }
}
