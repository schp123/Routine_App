import Foundation
import HealthKit
import SwiftData

/// Schätzt den Verbrauch beim Krafttraining und gibt Trainings an Apple Health weiter.
@MainActor
final class WorkoutHealth {
    static let shared = WorkoutHealth()
    private let store = HKHealthStore()
    private let energy = HKQuantityType(.activeEnergyBurned)
    private var running = false

    var on: Bool { UserDefaults.standard.bool(forKey: "workoutsToHealth") }

    /// Krafttraining liegt bei etwa 3,5 MET (Compendium of Physical Activities), davon 1 MET Grundumsatz. Höchstens 3 Stunden, falls das Beenden vergessen wurde.
    nonisolated static func kcal(minutes: Int, kg: Double) -> Double { Double(min(minutes, 180)) / 60 * 2.5 * 1.05 * kg }

    /// Meldung bei einem Problem, sonst nil.
    func enable(_ ctx: ModelContext) async -> String? {
        guard HKHealthStore.isHealthDataAvailable() else { return "Apple Health ist auf diesem Gerät nicht verfügbar." }
        do { try await store.requestAuthorization(toShare: [HKQuantityType.workoutType(), energy], read: [energy]) }
        catch { return "Apple Health ließ sich nicht verbinden." }
        guard store.authorizationStatus(for: HKQuantityType.workoutType()) == .sharingAuthorized else {
            return "Routine darf noch keine Trainings schreiben. Erlaube es in Apple Health unter „Apps“."
        }
        UserDefaults.standard.set(true, forKey: "workoutsToHealth")
        UserDefaults.standard.set(Date().startOfDay, forKey: "workoutsToHealthSince")
        await sync(ctx)
        return nil
    }

    func disable() { UserDefaults.standard.set(false, forKey: "workoutsToHealth") }

    func sync(_ ctx: ModelContext) async {
        guard !running, !ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        running = true
        defer { running = false }
        let from = Date().adding(days: -14)
        let list = ((try? ctx.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.end != nil && $0.start > from }))) ?? [])
        let kg = (try? ctx.fetch(FetchDescriptor<Weight>(sortBy: [SortDescriptor(\.date, order: .reverse)])))?.first?.kg
        let since = UserDefaults.standard.object(forKey: "workoutsToHealthSince") as? Date ?? .distantFuture
        for w in list {
            if w.kcal == nil, let kg { w.kcal = Self.kcal(minutes: w.minutes, kg: kg) }
            let end = min(w.end ?? w.start, w.start.addingTimeInterval(3 * 3600))
            // Hat Uhr oder Armband in dieser Zeit schon Kalorien gemessen, zählt nur der Rest.
            if let k = w.kcal { w.kcalExtra = max(0, k - (await measured(w.start, end) ?? 0)) }
            if on, !w.healthDone, w.start >= since, end > w.start, await write(w.id, w.start, end, w.kcal) { w.healthDone = true }
        }
        try? ctx.save()
    }

    private func others(_ from: Date, _ to: Date) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: from, end: to),
            NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: HKSource.default()))])
    }

    private func measured(_ from: Date, _ to: Date) async -> Double? {
        guard UserDefaults.standard.bool(forKey: "vitalsOn"), HKHealthStore.isHealthDataAvailable() else { return nil }
        let q = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: energy, predicate: others(from, to)), options: .cumulativeSum)
        return (try? await q.result(for: store))??.sumQuantity()?.doubleValue(for: .kilocalorie())
    }

    private func write(_ id: String, _ from: Date, _ to: Date, _ kcal: Double?) async -> Bool {
        let c = HKWorkoutConfiguration()
        c.activityType = .traditionalStrengthTraining
        c.locationType = .indoor
        let b = HKWorkoutBuilder(healthStore: store, configuration: c, device: .local())
        let meta: [String: Any] = [HKMetadataKeyExternalUUID: id]
        do {
            try await b.beginCollection(at: from)
            if let kcal, kcal > 0, store.authorizationStatus(for: energy) == .sharingAuthorized {
                try await b.addSamples([HKQuantitySample(type: energy, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal), start: from, end: to, metadata: meta)])
            }
            try await b.addMetadata(meta)
            try await b.endCollection(at: to)
            return try await b.finishWorkout() != nil
        } catch {
            b.discardWorkout()
            return false
        }
    }

    /// Entfernt ein in der App gelöschtes Training auch aus Apple Health.
    func remove(_ id: String) async {
        guard on else { return }
        let p = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [id])
        for t in [HKQuantityType.workoutType(), energy] as [HKSampleType] { _ = try? await store.deleteObjects(of: t, predicate: p) }
    }
}
