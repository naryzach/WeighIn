import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct HomeScreen: View {
    @EnvironmentObject var state: AppState
    @State private var showingLogModal: Bool = false
    @State private var inputWeightValue: Double = 170.0
    @State private var inputImpedance: Int = 510
    @State private var inputNote: String = ""

    public init() {}

    private var unit: UnitSystem {
        state.unitSystem
    }

    private var latest: Measurement? {
        state.latestMeasurement
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Big Weight Card
                    VStack(spacing: 8) {
                        Text("CURRENT WEIGHT")
                            .font(.caption)
                            .fontWeight(.bold)
                            .foregroundColor(.secondary)
                            .tracking(1.5)

                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(latest != nil ? Units.weightNumber(kg: latest!.weightKg, system: unit) : "--")
                                .font(.system(size: 64, weight: .bold, design: .rounded))
                                .foregroundColor(.primary)

                            Text(Units.weightUnit(system: unit))
                                .font(.title)
                                .fontWeight(.semibold)
                                .foregroundColor(.secondary)
                        }

                        // 7-day Trend Badge
                        if let d7 = state.change7DaysKg {
                            HStack(spacing: 4) {
                                Image(systemName: d7 <= 0 ? "arrow.down.right" : "arrow.up.right")
                                Text("\(Units.delta(kg: d7, system: unit)) past 7 days")
                                    .fontWeight(.semibold)
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(d7 <= 0 ? Color.green.opacity(0.15) : Color.orange.opacity(0.15))
                            .foregroundColor(d7 <= 0 ? .green : .orange)
                            .cornerRadius(12)
                        }

                        if let m = latest {
                            Text("Last recorded \(m.date.formatted(date: .abbreviated, time: .shortened)) via \(m.source.capitalized)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .background(Color(uiColor: .secondarySystemBackground))
                    .cornerRadius(20)
                    .padding(.horizontal)

                    // Body Composition Metrics 2x2 Grid
                    if let m = latest {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            MetricPill(
                                title: "BMI",
                                value: state.currentBMI != nil ? String(format: "%.1f", state.currentBMI!) : "--",
                                subtitle: bmiClassification(state.currentBMI),
                                icon: "figure.stand",
                                color: .blue
                            )

                            MetricPill(
                                title: "Body Fat",
                                value: m.fatPercent != nil ? String(format: "%.1f%%", m.fatPercent!) : "--",
                                subtitle: m.fatMassKg != nil ? Units.weight(kg: m.fatMassKg!, system: unit) : "Estimated",
                                icon: "percent",
                                color: .orange
                            )

                            MetricPill(
                                title: "Lean Mass",
                                value: m.leanKg != nil ? Units.weight(kg: m.leanKg!, system: unit) : "--",
                                subtitle: "Muscle & bone",
                                icon: "dumbbell.fill",
                                color: .green
                            )

                            MetricPill(
                                title: "Total Water",
                                value: m.waterPercent != nil ? String(format: "%.1f%%", m.waterPercent!) : "--",
                                subtitle: m.waterKg != nil ? Units.weight(kg: m.waterKg!, system: unit) : "Hydration",
                                icon: "drop.fill",
                                color: .cyan
                            )
                        }
                        .padding(.horizontal)
                    }

                    // Goal Target Progress Card
                    if let goalKg = state.goalWeightKg, let currentKg = latest?.weightKg {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Weight Goal")
                                    .font(.headline)
                                Spacer()
                                Text(Units.weight(kg: goalKg, system: unit))
                                    .font(.subheadline)
                                    .fontWeight(.bold)
                                    .foregroundColor(.blue)
                            }

                            let diff = currentKg - goalKg
                            let remainingText = diff > 0 ? "\(Units.weightNumber(kg: diff, system: unit)) \(Units.weightUnit(system: unit)) to go" : "Goal reached!"

                            Text(remainingText)
                                .font(.caption)
                                .foregroundColor(.secondary)

                            if let eta = state.goalEtaDate, diff > 0 {
                                HStack(spacing: 4) {
                                    Image(systemName: "calendar.badge.clock")
                                    Text("Estimated completion: \(eta.formatted(date: .abbreviated, time: .omitted))")
                                }
                                .font(.caption2)
                                .foregroundColor(.blue)
                            }
                        }
                        .padding()
                        .background(Color(uiColor: .secondarySystemBackground))
                        .cornerRadius(16)
                        .padding(.horizontal)
                    }

                    // Quick Log Weigh-In Button
                    Button(action: {
                        if let currentKg = latest?.weightKg {
                            inputWeightValue = Units.toDisplay(kg: currentKg, system: unit)
                        }
                        showingLogModal = true
                    }) {
                        Label("Log Weigh-In", systemImage: "plus.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .cornerRadius(14)
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .navigationTitle("WeighIn")
            .sheet(isPresented: $showingLogModal) {
                NavigationStack {
                    Form {
                        Section("New Reading") {
                            HStack {
                                Text("Weight (\(Units.weightUnit(system: unit)))")
                                Spacer()
                                TextField("Weight", value: $inputWeightValue, format: .number)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 100)
                            }

                            HStack {
                                Text("BIA Impedance (Ohms)")
                                Spacer()
                                TextField("Impedance", value: $inputImpedance, format: .number)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 100)
                            }

                            TextField("Optional note", text: $inputNote)
                        }
                    }
                    .navigationTitle("Log Weight")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showingLogModal = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                let kg = Units.fromDisplay(value: inputWeightValue, system: unit)
                                state.addMeasurement(
                                    weightKg: kg,
                                    impedanceOhm: inputImpedance > 0 ? inputImpedance : nil,
                                    note: inputNote.isEmpty ? nil : inputNote
                                )
                                showingLogModal = false
                            }
                        }
                    }
                }
            }
        }
    }

    private func bmiClassification(_ bmi: Double?) -> String {
        guard let b = bmi else { return "" }
        if b < 18.5 { return "Underweight" }
        if b < 25.0 { return "Normal weight" }
        if b < 30.0 { return "Overweight" }
        return "Obese"
    }
}

private struct MetricPill: View {
    let title: String
    let value: String
    let subtitle: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(color)
                    .font(.caption)
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
            }

            Text(value)
                .font(.title3)
                .fontWeight(.bold)

            Text(subtitle)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding()
        .background(Color(uiColor: .secondarySystemBackground))
        .cornerRadius(14)
    }
}
