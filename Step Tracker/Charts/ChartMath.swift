//
//  ChartMath.swift
//  Step Tracker
//
//  Created by Jeremiah Animaku on 11/16/26.
//

import Foundation
import Algorithms

struct ChartMath {
    private static func weekdayDate(_ date: Date) -> Date {
        let calendar = Calendar.current
        let week = calendar.dateInterval(of: .weekOfYear, for: .now)!.start
        let offset = (calendar.component(.weekday, from: date) - calendar.firstWeekday + 7) % 7
        return calendar.date(byAdding: .day, value: offset, to: week)!
    }


    static func averageWeekdayCount(
        for metric: [HealthMetric]
    ) -> [WeekdayChartData] {
        let sortedByWeekday = metric.sorted {
            $0.date.weekdayInt < $1.date.weekdayInt
        }

        let weekdayArray = sortedByWeekday.chunked {
            $0.date.weekdayInt == $1.date.weekdayInt
        }

        var weekdayChartData: [WeekdayChartData] = []

        for array in weekdayArray {
            guard let firstValue = array.first else { continue }

            let total = array.reduce(0.0) { $0 + $1.value }
            let avgSteps = total / Double(array.count)

            weekdayChartData.append(
                .init(date: weekdayDate(firstValue.date), value: avgSteps)
            )
        }

        return weekdayChartData
    }

    static func averageDailyWeightDiffs(
        for weights: [HealthMetric]
    ) -> [WeekdayChartData] {
        guard weights.count >= 2 else { return [] }

        let sortedWeights = weights.sorted {
            $0.date < $1.date
        }

        var diffValues: [(date: Date, value: Double)] = []

        for i in 1..<sortedWeights.count {
            let date = sortedWeights[i].date
            let previous = sortedWeights[i - 1].date
            // A change over a missing day is not a daily change.
            let calendar = Calendar.current
            guard let nextDay = calendar.date(byAdding: .day, value: 1,
                to: calendar.startOfDay(for: previous)),
                calendar.isDate(nextDay, inSameDayAs: date) else { continue }
            let diff = sortedWeights[i].value - sortedWeights[i - 1].value

            diffValues.append((date: date, value: diff))
        }

        let sortedByWeekday = diffValues.sorted {
            $0.date.weekdayInt < $1.date.weekdayInt
        }

        let weekdayArray = sortedByWeekday.chunked {
            $0.date.weekdayInt == $1.date.weekdayInt
        }

        var weekdayChartData: [WeekdayChartData] = []

        for array in weekdayArray {
            guard let firstValue = array.first else { continue }

            let total = array.reduce(0.0) { $0 + $1.value }
            let avgWeightDiff = total / Double(array.count)

            weekdayChartData.append(
                .init(date: weekdayDate(firstValue.date), value: avgWeightDiff)
            )
        }

        return weekdayChartData
    }
}

