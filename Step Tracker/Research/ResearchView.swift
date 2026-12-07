import SwiftUI
import Charts

struct ResearchView: View {
    @State private var model = BenchmarkModel()
    @State private var days = 365
    @State private var seedBusy = false
    @State private var seedMessage = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Research tools").font(.title2.bold())
                Text("Fixed study end: \(StudyConfiguration.end.formatted(date: .abbreviated, time: .shortened)) • \(StudyConfiguration.timeZone)")
                    .font(.caption)
                Text("GCD callbacks vs Swift Concurrency. This is a finite daily-query benchmark, not continuous streaming.")
                Button("1. Validate both engines") { Task { await model.validateAll() } }.disabled(model.running || seedBusy)
                Button("2. Run timing study (60 fetches)") { Task { await model.runStudy() } }.disabled(model.running || seedBusy)
                if let url = model.exportURL { ShareLink("Export timing CSV", item: url) }
                Divider()
                Picker("Engine", selection: $model.selectedEngine) {
                    ForEach(BenchmarkModel.EngineChoice.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                Picker("Days", selection: $days) {
                    ForEach([28, 90, 365], id: \.self) { Text("\($0) days").tag($0) }
                }
                Button("Profile selected engine once") { Task { await model.profileOnce(days: days) } }.disabled(model.running || seedBusy)
                Text(model.message).font(.callout)
                if model.running || seedBusy { ProgressView() }
                #if targetEnvironment(simulator)
                Divider()
                Text("Dedicated test simulator only").font(.headline)
                Text("Creates a deterministic dataset with 96 step samples and one weight sample per day for 366 days. Do not mix with demo data. No personal-device writes are provided.")
                Button("Seed research dataset once") {
                    seedBusy = true
                    Task {
                        defer { seedBusy = false }
                        do { seedMessage = try await ResearchSeeder.seed() }
                        catch { seedMessage = error.localizedDescription }
                    }
                }
                .disabled(model.running || seedBusy)
                Text(seedMessage)
                #endif
                if let snapshot = model.latest {
                    Text("Identical rendering for either engine").font(.headline)
                    StepBarChart(selectedStat: .steps, chartData: snapshot.steps)
                    StepPieChart(chartData: ChartMath.averageWeekdayCount(for: snapshot.steps), periodDays: snapshot.steps.count)
                    WeightLineChart(selectedStat: .weight, chartData: snapshot.weights)
                    WeightDiffBarChart(chartData: ChartMath.averageDailyWeightDiffs(for: snapshot.differenceWeights), periodDays: snapshot.steps.count)
                }
            }.padding()
        }
        .navigationTitle("Comparison")
        .interactiveDismissDisabled(model.running || seedBusy)
        .navigationBarBackButtonHidden(model.running || seedBusy)
        .safeAreaInset(edge: .bottom) {
            Button("Profile \(model.selectedEngine.rawValue) • \(days) days") {
                Task { await model.profileOnce(days: days) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.running || seedBusy)
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
        }
    }
}
