import Foundation
import Observation
import os

@MainActor @Observable
final class BenchmarkModel {
    var running = false
    var message = "Validate first, then run the timing study."
    var rows: [TimingRow] = []
    var latest: HealthSnapshot?
    var exportURL: URL?
    var selectedEngine = EngineChoice.swift
    private let gcd = GCDHealthEngine()
    private let modern = SwiftHealthEngine()
    private let log = OSLog(subsystem: "co.jerryanimaku.Step-Tracker", category: .pointsOfInterest)

    enum EngineChoice: String, CaseIterable, Identifiable {
        case gcd = "GCD", swift = "Swift"
        var id: String { rawValue }
    }
    struct TimingRow {
        let session: String
        let days: Int
        let pair: Int
        let order: Int
        let engine: String
        let milliseconds: Double
        let stepDays: Int
        let weightDays: Int
    }
    private func request(_ days: Int) -> HealthRequest {
        HealthRequest(days: days, end: StudyConfiguration.end)
    }
    private func fetch(_ choice: EngineChoice, _ request: HealthRequest) async throws -> HealthSnapshot {
        switch choice {
        case .gcd: return try await gcd.fetch(request)
        case .swift: return try await modern.fetch(request)
        }
    }
    private func same(_ a: [HealthMetric], _ b: [HealthMetric]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy {
            $0.date == $1.date && abs($0.value - $1.value) <= 0.000001
        }
    }
    private func equal(_ a: HealthSnapshot, _ b: HealthSnapshot) -> Bool {
        same(a.steps, b.steps) && same(a.weights, b.weights)
            && same(a.differenceWeights, b.differenceWeights)
    }
    private func validate(_ request: HealthRequest) async throws -> HealthSnapshot {
        let a = try await gcd.fetch(request)
        let b = try await modern.fetch(request)
        guard equal(a, b) else { throw EngineError.mismatch }
        guard a.steps.contains(where: { $0.value > 0 }), !a.weights.isEmpty else {
            throw EngineError.noSamples
        }
        return a
    }
    func validateAll() async {
        guard !running else { return }
        running = true
        defer { running = false }
        do {
            try StudyConfiguration.verifyTimeZone()
            for days in [28, 90, 365] { latest = try await validate(request(days)) }
            message = "PASS: dates, values and counts match for 28, 90 and 365 days."
        } catch { message = error.localizedDescription }
    }
    func runStudy() async {
        guard !running else { return }
        running = true
        rows = []; exportURL = nil
        defer { running = false }
        let session = UUID().uuidString
        do {
            try StudyConfiguration.verifyTimeZone()
            for days in [28, 90, 365] {
                let input = request(days)
                let expected = try await validate(input)
                // Two warm-ups per engine, excluded from exported measurements.
                for _ in 0..<2 {
                    _ = try await gcd.fetch(input)
                    _ = try await modern.fetch(input)
                }
                for pair in 1...10 {
                    let order: [EngineChoice] = pair.isMultiple(of: 2) ? [.swift, .gcd] : [.gcd, .swift]
                    for (index, choice) in order.enumerated() {
                        let id = OSSignpostID(log: log)
                        os_signpost(.begin, log: log, name: "HealthFetch", signpostID: id,
                                    "engine=%{public}@ days=%d pair=%d", choice.rawValue as NSString, days, pair)
                        let start = ProcessInfo.processInfo.systemUptime
                        let output: HealthSnapshot
                        do { output = try await fetch(choice, input) }
                        catch {
                            os_signpost(.end, log: log, name: "HealthFetch", signpostID: id)
                            throw error
                        }
                        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
                        os_signpost(.end, log: log, name: "HealthFetch", signpostID: id)
                        guard equal(expected, output) else { throw EngineError.mismatch }
                        rows.append(TimingRow(session: session, days: days, pair: pair,
                            order: index + 1, engine: choice.rawValue, milliseconds: elapsed,
                            stepDays: output.steps.count, weightDays: output.weights.count))
                        message = "Timing: \(days) days, pair \(pair)/10, \(choice.rawValue)"
                        // Cooldown excluded from the stopwatch; no Thread.sleep.
                        try await Task.sleep(for: .milliseconds(300))
                    }
                }
                latest = expected
            }
            try export()
            message = "Finished 60 measured fetches. Export CSV; CPU, memory and UI measurements still require Instruments."
        } catch { message = "Study stopped: \(error.localizedDescription). Discard incomplete results." }
    }
    func profileOnce(days: Int) async {
        guard !running else { return }
        running = true
        defer { running = false }
        let id = OSSignpostID(log: log)
        os_signpost(.begin, log: log, name: "ProfileFetch", signpostID: id,
                    "engine=%{public}@ days=%d", selectedEngine.rawValue as NSString, days)
        defer { os_signpost(.end, log: log, name: "ProfileFetch", signpostID: id) }
        do {
            try StudyConfiguration.verifyTimeZone()
            latest = try await fetch(selectedEngine, request(days))
            message = "Loaded \(days) days using \(selectedEngine.rawValue)."
        } catch { message = error.localizedDescription }
    }
    private func export() throws {
        var csv = "session,days,pair,order,engine,duration_ms,step_days,weight_days,study_end_epoch,time_zone\n"
        for row in rows {
            csv += "\(row.session),\(row.days),\(row.pair),\(row.order),\(row.engine),\(row.milliseconds),\(row.stepDays),\(row.weightDays),\(StudyConfiguration.end.timeIntervalSince1970),\(StudyConfiguration.timeZone)\n"
        }
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = directory.appendingPathComponent("timings-\(UUID().uuidString).csv")
        try csv.write(to: url, atomically: true, encoding: .utf8)
        exportURL = url
    }
}
