//
//  DashboardView.swift
//  Step Tracker
//
//  Created by Jeremiah Animaku on 9/22/26.
//

import SwiftUI
import Charts
import HealthKit

enum HealthMetricContext: CaseIterable, Identifiable {
    case steps, weight
    var id: Self { self }
    var title: String { self == .steps ? "Steps" : "Weight" }
}

struct DashboardView: View {
    @Environment(HealthKitManager.self) private var manager
    @AppStorage("hasSeenPermissionPriming") private var hasSeen = false
    @State private var showPermissions = false
    @State private var selectedStat: HealthMetricContext = .steps

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Picker("Data engine", selection: Binding(
                        get: { manager.engineChoice },
                        set: { choice in
                            manager.engineChoice = choice
                            Task { await manager.fetchAllData() }
                        }
                    )) {
                        ForEach(HealthKitManager.EngineChoice.allCases) {
                            Text($0.rawValue).tag($0)
                        }
                    }.pickerStyle(.segmented).disabled(manager.isLoading)
                    NavigationLink("Research comparison") { ResearchView() }
                    Picker("Metric", selection: $selectedStat) {
                        ForEach(HealthMetricContext.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented)
                    if manager.isLoading { ProgressView("Loading measurements…") }
                    if let error = manager.errorMessage {
                        VStack {
                            Text(error).foregroundStyle(.red)
                            Button("Retry") { Task { await manager.fetchAllData() } }
                        }
                    }
                    if selectedStat == .steps {
                        if manager.stepData.contains(where: { $0.value > 0 }) {
                            StepBarChart(selectedStat: .steps, chartData: manager.stepData)
                            StepPieChart(chartData: ChartMath.averageWeekdayCount(for: manager.stepData))
                        } else { emptyData }
                    } else {
                        if manager.weightData.isEmpty { emptyData }
                        else {
                            WeightLineChart(selectedStat: .weight, chartData: manager.weightData)
                            let differences = ChartMath.averageDailyWeightDiffs(for: manager.weightDiffData)
                            if differences.isEmpty {
                                Text("Weight changes need measurements on two consecutive days.")
                                    .foregroundStyle(.secondary)
                            } else { WeightDiffBarChart(chartData: differences) }
                        }
                    }
                    NavigationLink("View or add \(selectedStat.title.lowercased())", value: selectedStat)
                }.padding()
            }
            .navigationTitle("Dashboard")
            .navigationDestination(for: HealthMetricContext.self) { HealthDataListView(metric: $0) }
            .toolbar {
                Button("Health access", systemImage: "heart.text.square") { showPermissions = true }
            }
            .task {
                guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
                if hasSeen { await manager.fetchAllData() } else { showPermissions = true }
            }
            .refreshable { await manager.fetchAllData() }
            .sheet(isPresented: $showPermissions, onDismiss: {
                Task { await manager.fetchAllData() }
            }) { HealthKitPermissionPrimingView(hasSeen: $hasSeen) }
        }
        .tint(selectedStat == .steps ? .pink : .indigo)
    }

    private var emptyData: some View {
        ContentUnavailableView("No available \(selectedStat.title.lowercased()) data",
            systemImage: "chart.bar", description: Text(
                "There may be no records, or access may be restricted. Add data below or check Apple Health permissions."
            ))
    }
}

#Preview {
    let manager = HealthKitManager()
    manager.stepData = MockData.steps.sorted { $0.date < $1.date }
    manager.weightData = MockData.weights.sorted { $0.date < $1.date }
    manager.weightDiffData = manager.weightData
    return DashboardView().environment(manager)
}
