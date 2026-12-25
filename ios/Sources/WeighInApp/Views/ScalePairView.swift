import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct ScalePairView: View {
    @EnvironmentObject var state: AppState
    @State private var selectedProtocol: String = "Standard Bluetooth (0x181D)"
    @State private var isSimulatingScale: Bool = false
    @State private var simulatedWeight: Double = 0.0
    @State private var simulatedStable: Bool = false
    @State private var scaleMessage: String = "Ready to connect"

    private let protocols = [
        "Standard Bluetooth (0x181D)",
        "Xiaomi Mi Body Scale (1 & 2)",
        "Renpho / Yolanda Scale",
        "Vitafit / Fitdays Scale"
    ]

    public init() {}

    private var unit: UnitSystem {
        state.unitSystem
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Visual Scale Display Card
                    ZStack {
                        RoundedRectangle(cornerRadius: 24)
                            .fill(Color(uiColor: .secondarySystemBackground))
                            .frame(height: 220)

                        VStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 16)
                                    .fill(Color(uiColor: .tertiarySystemBackground))
                                    .frame(width: 220, height: 90)

                                if isSimulatingScale {
                                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                                        Text(Units.weightNumber(kg: simulatedWeight, system: unit))
                                            .font(.system(size: 42, weight: .bold, design: .monospaced))
                                            .foregroundColor(simulatedStable ? .green : .orange)
                                        Text(Units.weightUnit(system: unit))
                                            .font(.headline)
                                            .foregroundColor(.secondary)
                                    }
                                } else {
                                    Text("--.-")
                                        .font(.system(size: 42, weight: .bold, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }
                            }

                            Text(scaleMessage)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal)

                    // Step On Scale Simulator Button
                    Button(action: simulateWeighInSequence) {
                        Label(
                            isSimulatingScale ? "Measuring Body Composition..." : "Simulate Bluetooth Weigh-In",
                            systemImage: "waveform.circle.fill"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(isSimulatingScale ? Color.orange : Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(16)
                    }
                    .disabled(isSimulatingScale)
                    .padding(.horizontal)

                    // Protocol Configuration
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Scale Protocol & Bluetooth")
                            .font(.headline)
                            .padding(.horizontal)

                        VStack(spacing: 0) {
                            ForEach(protocols, id: \.self) { proto in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(proto)
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                    }
                                    Spacer()
                                    if selectedProtocol == proto {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(.blue)
                                    }
                                }
                                .padding()
                                .background(Color(uiColor: .secondarySystemBackground))
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedProtocol = proto
                                }

                                if proto != protocols.last {
                                    Divider()
                                }
                            }
                        }
                        .cornerRadius(14)
                        .padding(.horizontal)
                    }

                    // Diagnostics Info Card
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Diagnostics & Pairing Guide")
                            .font(.headline)
                        Text("• Step on the scale barefoot with dry feet to measure impedance.")
                        Text("• The app auto-detects scale broadcasts via CoreBluetooth.")
                        Text("• Dual-frequency BIA calculates fat mass and water volume.")
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color(uiColor: .secondarySystemBackground))
                    .cornerRadius(14)
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .navigationTitle("Scale Pairing")
        }
    }

    private func simulateWeighInSequence() {
        isSimulatingScale = true
        simulatedStable = false
        scaleMessage = "Detecting weight on scale..."

        let targetKg = state.latestMeasurement?.weightKg ?? 78.0
        let jitter = Double.random(in: -0.4...0.4)
        let finalWeight = targetKg + jitter

        // Stage 1: Fluctuating reading
        simulatedWeight = finalWeight - 1.2
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            simulatedWeight = finalWeight + 0.5
            scaleMessage = "Stabilizing..."
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            simulatedWeight = finalWeight
            simulatedStable = true
            scaleMessage = "Measuring BIA impedance..."
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            scaleMessage = "Reading transmitted via Bluetooth! Saved."
            let imp = Int.random(in: 495...535)
            state.addMeasurement(weightKg: finalWeight, impedanceOhm: imp, note: "Bluetooth scale reading")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                isSimulatingScale = false
                scaleMessage = "Ready for next weigh-in"
            }
        }
    }
}
