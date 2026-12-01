#if targetEnvironment(simulator)
import Foundation
import HealthKit

@MainActor
enum ResearchSeeder {
    static func seed() async throws -> String {
        let key = "researchDatasetV1State"
        let defaults = UserDefaults.standard
        if defaults.string(forKey: key) == "complete" {
            return "Already seeded. Use this same frozen dataset for both engines."
        }
        if defaults.string(forKey: key) == "started" {
            return "A previous seed was interrupted. Use a fresh dedicated simulator instead of adding duplicates."
        }
        let store = HKHealthStore()
        let types: Set<HKQuantityType> = [HKQuantityType(.stepCount), HKQuantityType(.bodyMass)]
        try await store.requestAuthorization(toShare: types, read: types)
        guard types.allSatisfy({ store.authorizationStatus(for: $0) == .sharingAuthorized }) else {
            throw HealthInputError.writeDenied
        }
        defaults.set("started", forKey: key)
        let calendar = Calendar.current
        try StudyConfiguration.verifyTimeZone()
        let today = StudyConfiguration.end
        var batch: [HKQuantitySample] = []
        var total = 0
        for day in 1...366 {
            let date = calendar.date(byAdding: .day, value: -day, to: today)!
            let nextDate = calendar.date(byAdding: .day, value: 1, to: date)!
            let span = nextDate.timeIntervalSince(date)
            for slot in 0..<96 {
                let start = date.addingTimeInterval(span * Double(slot) / 96)
                let value = Double(20 + (day * 13 + slot * 7) % 160)
                batch.append(HKQuantitySample(type: HKQuantityType(.stepCount),
                    quantity: HKQuantity(unit: .count(), doubleValue: value),
                    start: start, end: start.addingTimeInterval(1)))
            }
            batch.append(HKQuantitySample(type: HKQuantityType(.bodyMass),
                quantity: HKQuantity(unit: .pound(), doubleValue: 170 + Double(day % 15) / 10),
                start: date.addingTimeInterval(span / 2), end: date.addingTimeInterval(span / 2)))
            if batch.count >= 970 || day == 366 {
                try await store.save(batch)
                total += batch.count
                batch.removeAll(keepingCapacity: true)
            }
        }
        defaults.set("complete", forKey: key)
        return "Saved \(total) samples: 35,136 steps and 366 weights. Seeding is excluded from timings."
    }
}
#endif
