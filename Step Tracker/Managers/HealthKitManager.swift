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

    enum EngineChoice: String, CaseIterable, Identifiable {
        case gcd = "GCD", swift = "Swift"
        var id: String { rawValue }
    }
    var engineChoice = EngineChoice.swift
    private let gcdEngine = GCDHealthEngine()
    private let swiftEngine = SwiftHealthEngine()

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
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 1,
            to: calendar.startOfDay(for: Date()))!
        let request = HealthRequest(days: 28, end: end)
        do {
            let snapshot: HealthSnapshot
            switch engineChoice {
            case .gcd: snapshot = try await gcdEngine.fetch(request)
            case .swift: snapshot = try await swiftEngine.fetch(request)
            }
            stepData = snapshot.steps
            weightData = snapshot.weights
            weightDiffData = snapshot.differenceWeights
        } catch { errorMessage = error.localizedDescription }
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
