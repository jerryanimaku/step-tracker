import Foundation
@preconcurrency import HealthKit

// These value types cross concurrency boundaries; they contain no HealthKit objects.
struct HealthSnapshot: Sendable {
    let steps: [HealthMetric]
    let weights: [HealthMetric]
    let differenceWeights: [HealthMetric]
}

struct HealthRequest: Sendable {
    let start: Date
    let end: Date
    let weightStart: Date
    init(days: Int, end: Date) {
        let calendar = Calendar.current
        self.end = end
        self.start = calendar.date(byAdding: .day, value: -days, to: end)!
        self.weightStart = calendar.date(byAdding: .day, value: -1, to: start)!
    }
}

enum QueryMetric: Sendable { case steps, weight }

protocol HealthDataEngine: Sendable {
    func fetch(_ request: HealthRequest) async throws -> HealthSnapshot
}

enum QuerySupport {
    static func type(_ metric: QueryMetric) -> HKQuantityType {
        HKQuantityType(metric == .steps ? .stepCount : .bodyMass)
    }
    static func options(_ metric: QueryMetric) -> HKStatisticsOptions {
        metric == .steps ? .cumulativeSum : .mostRecent
    }
    static func start(_ metric: QueryMetric, _ request: HealthRequest) -> Date {
        metric == .steps ? request.start : request.weightStart
    }
    static func predicate(_ metric: QueryMetric, _ request: HealthRequest) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: start(metric, request), end: request.end,
                                   options: .strictStartDate)
    }
    static func decode(_ collection: HKStatisticsCollection, metric: QueryMetric,
                       request: HealthRequest) -> [HealthMetric] {
        var output: [HealthMetric] = []
        collection.enumerateStatistics(from: start(metric, request),
                                       to: request.end.addingTimeInterval(-0.001)) { statistic, _ in
            if metric == .steps {
                output.append(HealthMetric(date: statistic.startDate,
                    value: statistic.sumQuantity()?.doubleValue(for: .count()) ?? 0))
            } else if let value = statistic.mostRecentQuantity()?.doubleValue(for: .pound()) {
                output.append(HealthMetric(date: statistic.startDate, value: value))
            }
        }
        return output.sorted { $0.date < $1.date }
    }
    static func snapshot(steps: [HealthMetric], weights: [HealthMetric],
                         request: HealthRequest) -> HealthSnapshot {
        HealthSnapshot(steps: steps, weights: weights.filter { $0.date >= request.start },
                       differenceWeights: weights)
    }
}

enum EngineError: LocalizedError {
    case noResult, mismatch, noSamples
    var errorDescription: String? {
        switch self {
        case .noResult: return "HealthKit returned no result collection."
        case .mismatch: return "The two engines returned different values. Stop and investigate before timing."
        case .noSamples: return "No usable steps or weights. Seed the dedicated simulator or check Health access."
        }
    }
}

// A callback/GCD implementation. The continuation is only an adapter to the shared UI.
// Both requests run concurrently; DispatchGroup joins them without blocking a thread.
final class GCDHealthEngine: HealthDataEngine, @unchecked Sendable {
    private let store = HKHealthStore()
    private let queue = DispatchQueue(label: "study.gcd", qos: .userInitiated,
                                      attributes: .concurrent)

    func fetch(_ request: HealthRequest) async throws -> HealthSnapshot {
        try await withCheckedThrowingContinuation { continuation in
            let group = DispatchGroup()
            let results = LockedResults()
            for metric in [QueryMetric.steps, .weight] {
                group.enter()
                queue.async {
                    let query = HKStatisticsCollectionQuery(
                        quantityType: QuerySupport.type(metric),
                        quantitySamplePredicate: QuerySupport.predicate(metric, request),
                        options: QuerySupport.options(metric), anchorDate: request.end,
                        intervalComponents: DateComponents(day: 1))
                    query.initialResultsHandler = { _, collection, error in
                        self.queue.async {
                            defer { group.leave() }
                            if let error { results.setError(error); return }
                            guard let collection else { results.setError(EngineError.noResult); return }
                            results.set(QuerySupport.decode(collection, metric: metric,
                                                            request: request), for: metric)
                        }
                    }
                    self.store.execute(query)
                }
            }
            group.notify(queue: queue) {
                do { continuation.resume(returning: try results.snapshot(request)) }
                catch { continuation.resume(throwing: error) }
            }
        }
    }
}

// Only this small result collector uses unchecked Sendable. All mutable fields
// are protected by the same lock, including reads after the group finishes.
private final class LockedResults: @unchecked Sendable {
    private let lock = NSLock()
    private var steps: [HealthMetric] = []
    private var weights: [HealthMetric] = []
    private var error: Error?
    func set(_ values: [HealthMetric], for metric: QueryMetric) {
        lock.lock(); defer { lock.unlock() }
        if metric == .steps { steps = values } else { weights = values }
    }
    func setError(_ value: Error) {
        lock.lock(); defer { lock.unlock() }
        if error == nil { error = value }
    }
    func snapshot(_ request: HealthRequest) throws -> HealthSnapshot {
        lock.lock(); defer { lock.unlock() }
        if let error { throw error }
        return QuerySupport.snapshot(steps: steps, weights: weights, request: request)
    }
}

// Actor ownership + structured child tasks. Both engines use identical daily
// statistics, predicates, date windows, units and post-processing.
actor SwiftHealthEngine: HealthDataEngine {
    private let store = HKHealthStore()
    func fetch(_ request: HealthRequest) async throws -> HealthSnapshot {
        async let steps = read(.steps, request)
        async let weights = read(.weight, request)
        return try await QuerySupport.snapshot(steps: steps, weights: weights, request: request)
    }
    private func read(_ metric: QueryMetric, _ request: HealthRequest) async throws -> [HealthMetric] {
        let predicate = HKSamplePredicate.quantitySample(
            type: QuerySupport.type(metric), predicate: QuerySupport.predicate(metric, request))
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: predicate, options: QuerySupport.options(metric),
            anchorDate: request.end, intervalComponents: DateComponents(day: 1))
        let result = try await query.result(for: store)
        return QuerySupport.decode(result, metric: metric, request: request)
    }
}
