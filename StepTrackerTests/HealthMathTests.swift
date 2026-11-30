//
//  HealthMathTests.swift
//  HealthMathTests
//
//  Created by Jeremiah Animaku on 11/29/26.
//

import XCTest
@testable import Step_Tracker

@MainActor
final class HealthMathTests: XCTestCase {
    private func date(_ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: day, hour: 12))!
    }
    func testEmptyAndSingleWeightsProduceNoDifferences() {
        XCTAssertTrue(ChartMath.averageDailyWeightDiffs(for: []).isEmpty)
        XCTAssertTrue(ChartMath.averageDailyWeightDiffs(for: [HealthMetric(date: date(1), value: 170)]).isEmpty)
    }
    func testUnsortedConsecutiveWeightsAreSortedBeforeSubtracting() {
        let values = [HealthMetric(date: date(2), value: 168), HealthMetric(date: date(1), value: 170)]
        let result = ChartMath.averageDailyWeightDiffs(for: values)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].value, -2, accuracy: 0.000001)
    }
    func testMissingDayDoesNotBecomeDailyChange() {
        let values = [HealthMetric(date: date(1), value: 170), HealthMetric(date: date(3), value: 168)]
        XCTAssertTrue(ChartMath.averageDailyWeightDiffs(for: values).isEmpty)
    }
    func testWeekdayAverageUsesBothWeeks() {
        let values = [HealthMetric(date: date(1), value: 1000), HealthMetric(date: date(8), value: 3000)]
        let result = ChartMath.averageWeekdayCount(for: values)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].value, 2000, accuracy: 0.000001)
    }
    func testZeroStepDayRemainsPartOfAverage() {
        let values = [HealthMetric(date: date(1), value: 0), HealthMetric(date: date(8), value: 4000)]
        XCTAssertEqual(ChartMath.averageWeekdayCount(for: values)[0].value, 2000, accuracy: 0.000001)
    }
}
