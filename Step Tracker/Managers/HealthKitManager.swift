//
//  HealthKitManager.swift
//  Step Tracker
//
//  Created by Jeremiah Animaku on 11/10/26.
//

import Foundation
import HealthKit
import Observation

@MainActor
@Observable
class HealthKitManager {

    let store = HKHealthStore()

    let types: Set<HKQuantityType> = [
        HKQuantityType(.stepCount),
        HKQuantityType(.bodyMass)
    ]

    var stepData: [HealthMetric] = []
    var weightData: [HealthMetric] = []
    var weightDiffData: [HealthMetric] = []

    private var refreshPending = false
    var isLoading = false
    var errorMessage: String?

    func requestAccess() async {
        errorMessage = nil
        do {
            guard HKHealthStore.isHealthDataAvailable() else {
                throw HealthInputError.unavailable
            }
            try await store.requestAuthorization(toShare: types, read: types)
            await fetchAllData()
        } catch { errorMessage = error.localizedDescription }
    }

    func save(value: Double, date: Date, metric: HealthMetricContext) async throws {
        guard value.isFinite, value > 0, date <= Date() else {
            throw HealthInputError.invalidValue
        }
        if metric == .steps && (value.rounded() != value || value > 200_000) {
            throw HealthInputError.invalidSteps
        }
        if metric == .weight && value > 1_500 {
            throw HealthInputError.invalidWeight
        }
        let type = HKQuantityType(metric == .steps ? .stepCount : .bodyMass)
        guard store.authorizationStatus(for: type) == .sharingAuthorized else {
            throw HealthInputError.writeDenied
        }
        let quantity = HKQuantity(
            unit: metric == .steps ? .count() : .pound(), doubleValue: value
        )
        // A step entry ADDS steps. It does not replace that day's total.
        let sample = HKQuantitySample(type: type, quantity: quantity, start: date, end: date)
        try await store.save(sample)
        await fetchAllData()
    }

    func fetchStepCount() async {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let endDate = calendar.date(
            byAdding: .day, value: 1, to: today
        )!
        let startDate = calendar.date(
            byAdding: .day, value: -28, to: endDate
        )!

        let queryPredicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: endDate
        )

        let samplePredicate = HKSamplePredicate.quantitySample(
            type: HKQuantityType(.stepCount),
            predicate: queryPredicate
        )

        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: samplePredicate,
            options: .cumulativeSum,
            anchorDate: endDate,
            intervalComponents: .init(day: 1)
        )

        do {
            let results = try await query.result(for: store)

            var measurements: [HealthMetric] = []
            results.enumerateStatistics(from: startDate, to: endDate.addingTimeInterval(-0.001)) { statistic, _ in
                measurements.append(HealthMetric(
                    date: statistic.startDate,
                    value: statistic.sumQuantity()?.doubleValue(for: .count()) ?? 0
                ))
            }
            stepData = measurements.sorted { $0.date < $1.date }
        } catch {
            errorMessage = "Could not load steps: \(error.localizedDescription)"
        }
    }

    func fetchWeights() async {
        do {
            weightData = try await fetchWeightMeasurements(days: 28)
        } catch {
            errorMessage = "Could not load weights: \(error.localizedDescription)"
        }
    }

    func fetchWeightForDifferentials() async {
        do {
            weightDiffData = try await fetchWeightMeasurements(days: 29)
        } catch {
            errorMessage = "Could not load weight changes: \(error.localizedDescription)"
        }
    }

    func fetchAllData() async {
        guard !isLoading else { refreshPending = true; return }
        isLoading = true
        errorMessage = nil
        defer {
            isLoading = false
            if refreshPending {
                refreshPending = false
                Task { await self.fetchAllData() }
            }
        }
        await fetchStepCount()
        await fetchWeights()
        await fetchWeightForDifferentials()
    }

    private func fetchWeightMeasurements(
        days: Int
    ) async throws -> [HealthMetric] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let endDate = calendar.date(
            byAdding: .day, value: 1, to: today
        )!
        let startDate = calendar.date(
            byAdding: .day, value: -days, to: endDate
        )!

        let queryPredicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: endDate
        )

        let samplePredicate = HKSamplePredicate.quantitySample(
            type: HKQuantityType(.bodyMass),
            predicate: queryPredicate
        )

        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: samplePredicate,
            options: .mostRecent,
            anchorDate: endDate,
            intervalComponents: .init(day: 1)
        )

        let results = try await query.result(for: store)

        // Missing measurements should not become zero-pound weights.
        return results.statistics().compactMap { statistic -> HealthMetric? in
            guard let quantity = statistic.mostRecentQuantity() else {
                return nil
            }

            return HealthMetric(
                date: statistic.startDate,
                value: quantity.doubleValue(for: .pound())
            )
        }
        .sorted { $0.date < $1.date }
    }

    #if DEBUG && targetEnvironment(simulator)
    func addSimulatorData() async throws {
        guard types.allSatisfy({ store.authorizationStatus(for: $0) == .sharingAuthorized }) else {
            throw HealthInputError.writeDenied
        }
        var mockSamples: [HKQuantitySample] = []

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)

        for i in 0..<29 {
            let stepQuantity = HKQuantity(
                unit: .count(),
                doubleValue: Double.random(in: 4_000...20_000)
            )

            let weightQuantity = HKQuantity(
                unit: .pound(),
                doubleValue: Double.random(
                    in: (160 + Double(i / 3))...(165 + Double(i / 3))
                )
            )

            let startDate = calendar.date(
                byAdding: .day,
                value: -i,
                to: today
            )!

            let endDate = calendar.date(
                byAdding: .second,
                value: 1,
                to: startDate
            )!

            mockSamples.append(
                HKQuantitySample(
                    type: HKQuantityType(.stepCount),
                    quantity: stepQuantity,
                    start: startDate,
                    end: endDate
                )
            )

            mockSamples.append(
                HKQuantitySample(
                    type: HKQuantityType(.bodyMass),
                    quantity: weightQuantity,
                    start: startDate,
                    end: endDate
                )
            )
        }

        try await store.save(mockSamples)
        print("✅ Simulator step and weight samples saved")
    }
    #endif
}


enum HealthInputError: LocalizedError {
    case unavailable, invalidValue, invalidSteps, invalidWeight, writeDenied
    var errorDescription: String? {
        switch self {
        case .unavailable: return "HealthKit is unavailable on this device."
        case .invalidValue: return "Enter a positive number and a date that is not in the future."
        case .invalidSteps: return "Enter whole steps between 1 and 200,000."
        case .invalidWeight: return "Enter a weight between 0 and 1,500 pounds."
        case .writeDenied: return "Allow this app to write this measurement in Apple Health, then try again."
        }
    }
}
