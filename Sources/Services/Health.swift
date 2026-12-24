import Foundation
import HealthKit
import SwiftData

/// Renpho schreibt in Apple Health, die App liest von dort.
@MainActor
final class Health: ObservableObject {
    static let shared = Health()
    @Published var message: String?

    private let store = HKHealthStore()
    private let mass = HKQuantityType(.bodyMass)
    private let fat = HKQuantityType(.bodyFatPercentage)

    var connected: Bool { UserDefaults.standard.bool(forKey: "healthOn") }

    func connect(_ ctx: ModelContext) async {
        message = nil
        guard HKHealthStore.isHealthDataAvailable() else { message = "Apple Health ist auf diesem Gerät nicht verfügbar."; return }
        do {
            try await store.requestAuthorization(toShare: [], read: [mass, fat])
            UserDefaults.standard.set(true, forKey: "healthOn")
            let n = await sync(ctx)
            if message == nil {
                message = n > 0 ? "Verbunden, \(n) Messungen übernommen."
                    : "Verbunden, aber noch keine Messung gefunden. Prüfe in Apple Health unter „Datenzugriff“, ob Renpho schreiben und Routine lesen darf."
            }
        } catch {
            message = "Apple Health ließ sich nicht verbinden. In der SideStore-Version fehlt dafür die Berechtigung, mit TestFlight geht es."
        }
    }

    @discardableResult
    func sync(_ ctx: ModelContext) async -> Int {
        guard connected, HKHealthStore.isHealthDataAvailable() else { return 0 }
        do {
            let masses = try await samples(mass)
            let fats = try await samples(fat)
            let known = Set(((try? ctx.fetch(FetchDescriptor<Weight>())) ?? []).map(\.id))
            var count = 0
            for s in masses {
                let id = s.uuid.uuidString
                count += 1
                if known.contains(id) { continue }
                let near = fats.min { abs($0.startDate.timeIntervalSince(s.startDate)) < abs($1.startDate.timeIntervalSince(s.startDate)) }
                let f = near.flatMap { abs($0.startDate.timeIntervalSince(s.startDate)) < 600 ? $0.quantity.doubleValue(for: .percent()) * 100 : nil }
                ctx.insert(Weight(id: id, date: s.startDate, kg: s.quantity.doubleValue(for: .gramUnit(with: .kilo)), fat: f, fromHealth: true))
            }
            try? ctx.save()
            return count
        } catch {
            message = "Gewicht konnte nicht aus Apple Health gelesen werden."
            return 0
        }
    }

    private func samples(_ type: HKQuantityType) async throws -> [HKQuantitySample] {
        let from = Calendar.app.date(byAdding: .year, value: -1, to: .now)
        let d = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: from, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        return try await d.result(for: store)
    }
}
