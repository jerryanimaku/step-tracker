//
//  HealthKitPermissionPrimingView.swift
//  Step Tracker
//
//  Created by Jeremiah Animaku on 11/10/26.
//

import SwiftUI
import HealthKit

struct HealthKitPermissionPrimingView: View {
    @Environment(HealthKitManager.self) private var manager
    @Environment(\.dismiss) private var dismiss
    @Binding var hasSeen: Bool
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Apple Health Integration") {
                    Text("View steps and weight, and optionally save new measurements to Apple Health.")
                    Text("Choose which data to share. You can change access later in Apple Health. An empty chart does not tell us whether read access was denied.")
                        .foregroundStyle(.secondary)
                    Button("Connect Apple Health") {
                        busy = true
                        Task {
                            await manager.requestAccess()
                            busy = false
                            if let error = manager.errorMessage { message = error }
                            else { hasSeen = true; dismiss() }
                        }
                    }.disabled(busy)
                }
                #if DEBUG && targetEnvironment(simulator)
                Section("Simulator development only") {
                    Text("Adds 29 days of sample records once. Connect Apple Health and allow writing first.")
                    Button("Add simulator demo data") {
                        busy = true
                        Task {
                            defer { busy = false }
                            do {
                                let key = "didSeedSimulatorHealthDataV1"
                                if !UserDefaults.standard.bool(forKey: key) {
                                    try await manager.addSimulatorData()
                                    UserDefaults.standard.set(true, forKey: key)
                                }
                                await manager.fetchAllData()
                                message = "Demo data is available. Close this sheet to see the dashboard."
                            } catch { message = error.localizedDescription }
                        }
                    }.disabled(busy)
                }
                #endif
                if busy { ProgressView() }
                if let message { Text(message) }
            }
            .navigationTitle("Health Access")
            .toolbar {
                Button("Done") { hasSeen = true; dismiss() }.disabled(busy)
            }
            .interactiveDismissDisabled(busy)
        }
    }
}

#Preview {
    HealthKitPermissionPrimingView(hasSeen: .constant(false))
        .environment(HealthKitManager())
}
