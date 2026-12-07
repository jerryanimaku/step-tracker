//
//  HealthDataListView.swift
//  Step Tracker
//
//  Created by Jeremiah Animaku on 10/5/26.
//

import SwiftUI

struct HealthDataListView: View {
    @Environment(HealthKitManager.self) private var manager
    @State private var isShowingAddData = false
    @State private var addDataDate = Date()
    @State private var valueToAdd = ""
    @State private var isSaving = false
    @State private var saveError: String?
    var metric: HealthMetricContext

    private var measurements: [HealthMetric] {
        (metric == .steps ? manager.stepData : manager.weightData)
            .sorted { $0.date > $1.date }
    }
    private var parsedValue: Double? {
        let formatter = NumberFormatter()
        formatter.locale = .current
        formatter.numberStyle = .decimal
        formatter.isLenient = false
        let text = valueToAdd.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.decimalDigits.union(
            CharacterSet(charactersIn: formatter.decimalSeparator ?? ".")
        )
        guard !text.isEmpty, text.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        let separator = formatter.decimalSeparator ?? "."
        guard text.components(separatedBy: separator).count <= 2 else { return nil }
        return formatter.number(from: text)?.doubleValue
    }
    private var validInput: Bool {
        guard let value = parsedValue, value.isFinite, value > 0, addDataDate <= Date() else { return false }
        return metric == .steps ? value.rounded() == value && value <= 200_000 : value <= 1_500
    }

    var body: some View {
        List {
            if let error = manager.errorMessage {
                Text(error).foregroundStyle(.red)
            }
            Section("Daily summaries • Last 28 days") {
                ForEach(measurements) { measurement in
                    HStack {
                        Text(measurement.date, format: .dateTime.month().day().year())
                        Spacer()
                        Text(measurement.value, format: .number.precision(
                            .fractionLength(metric == .steps ? 0 : 1)
                        ))
                        Text(metric == .steps ? "steps" : "lb").foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .overlay {
            if measurements.isEmpty {
                ContentUnavailableView("No measurements", systemImage: "heart.text.square",
                    description: Text("Add a record or check access in Apple Health."))
            }
        }
        .navigationTitle(metric.title)
        .refreshable { await manager.fetchAllData() }
        .toolbar {
            Button("Add Data", systemImage: "plus") {
                saveError = nil
                valueToAdd = ""
                addDataDate = Date()
                isShowingAddData = true
            }
        }
        .sheet(isPresented: $isShowingAddData) { addDataView }
    }

    private var addDataView: some View {
        NavigationStack {
            Form {
                DatePicker("Date and time", selection: $addDataDate, in: ...Date())
                TextField(metric == .steps ? "Steps to add" : "Weight in pounds", text: $valueToAdd)
                    .keyboardType(metric == .steps ? .numberPad : .decimalPad)
                Text(metric == .steps
                    ? "This adds steps to the selected day's total; it does not replace existing steps."
                    : "The chart uses the most recent weight measurement for each day.")
                    .font(.footnote).foregroundStyle(.secondary)
                if isSaving { ProgressView("Saving…") }
                if let saveError { Text(saveError).foregroundStyle(.red) }
            }
            .navigationTitle("Add \(metric.title)")
            .interactiveDismissDisabled(isSaving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { isShowingAddData = false }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let value = parsedValue else { return }
                        isSaving = true
                        saveError = nil
                        Task {
                            defer { isSaving = false }
                            do {
                                try await manager.save(value: value, date: addDataDate, metric: metric)
                                isShowingAddData = false
                            } catch { saveError = error.localizedDescription }
                        }
                    }.disabled(!validInput || isSaving)
                }
            }
        }
    }
}

#Preview {
    NavigationStack { HealthDataListView(metric: .weight) }
        .environment(HealthKitManager())
}
