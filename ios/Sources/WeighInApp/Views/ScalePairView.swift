import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct ScalePairView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.weighInPalette) private var palette
    @EnvironmentObject var state: AppState

    public let onOpenDiagnostics: () -> Void

    @State private var showUnnamed = false

    public init(onOpenDiagnostics: @escaping () -> Void) {
        self.onOpenDiagnostics = onOpenDiagnostics
    }

    private var shownDevices: [FoundDevice] {
        state.scaleManager.found.filter { showUnnamed || ($0.name != nil && !$0.name!.isEmpty) }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !state.scaleManager.hasPermissions {
                    SectionCard(title: "Bluetooth permission needed") {
                        Text("WeighIn needs permission to scan for nearby Bluetooth scales. Enable Bluetooth for WeighIn in iOS Settings.")
                            .font(.body)
                            .foregroundColor(palette.onSurfaceVariant)
                    }
                } else if !state.scaleManager.isBluetoothOn {
                    SectionCard(title: "Bluetooth is off") {
                        Text("Turn Bluetooth on so your iPhone can discover nearby scales.")
                            .font(.body)
                            .foregroundColor(palette.onSurfaceVariant)
                    }
                } else {
                    Text(
                        "Step on the scale with bare feet and keep standing there. It only shows up here while it is awake. Close manufacturer apps (like Vitafit or Renpho) first, because a scale talks to one app at a time."
                    )
                    .font(.subheadline)
                    .foregroundColor(palette.onSurfaceVariant)

                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(palette.primary)

                    Toggle("Also show devices without a name", isOn: $showUnnamed)
                        .font(.subheadline)
                        .foregroundColor(palette.onSurface)
                        .tint(palette.primary)

                    if shownDevices.isEmpty {
                        Text("Looking for nearby Bluetooth devices…")
                            .font(.subheadline)
                            .foregroundColor(palette.onSurfaceVariant)
                            .padding(.vertical, 8)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(shownDevices) { device in
                                Button {
                                    state.pairScale(identifier: device.id, name: device.name)
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(device.name ?? "Unnamed device")
                                            .font(.headline)
                                            .fontWeight(.semibold)
                                            .foregroundColor(device.likely ? palette.onPrimaryContainer : palette.onSurface)

                                        let hint: String = {
                                            if let brand = device.brandHint { return "\(brand)  ·  " }
                                            if device.hasScaleService { return "Smart scale service  ·  " }
                                            return ""
                                        }()

                                        Text("\(hint)signal \(device.rssi) dBm")
                                            .font(.caption)
                                            .foregroundColor(device.likely ? palette.onPrimaryContainer.opacity(0.85) : palette.onSurfaceVariant)

                                        if let svcs = device.servicesSummary {
                                            Text("Services: \(svcs)")
                                                .font(.caption2)
                                                .foregroundColor(device.likely ? palette.onPrimaryContainer.opacity(0.75) : palette.onSurfaceVariant)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(14)
                                    .background(device.likely ? palette.primaryContainer : palette.surfaceContainerLow)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(palette.outlineVariant.opacity(0.5), lineWidth: 0.75)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Hardware-free testing card
                SectionCard(title: "Test without a scale") {
                    Text("Run a simulated Bluetooth weigh-in through the full frame decoder, stabilization state machine, and body-composition pipeline.")
                        .font(.caption)
                        .foregroundColor(palette.onSurfaceVariant)

                    HStack(spacing: 10) {
                        Button {
                            let targetKg = (state.latestMeasurement?.weightKg ?? 74.2) + Double.random(in: -0.3...0.3)
                            let ohm = Int.random(in: 460...520)
                            state.scaleManager.simulate(kg: (targetKg * 10).rounded() / 10.0, ohm: ohm)
                            dismiss()
                        } label: {
                            Label("Simulate weigh-in", systemImage: "waveform.path.ecg")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.primary)

                        Button("Diagnostics") {
                            onOpenDiagnostics()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 8)
            }
            .padding(16)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Set up your scale")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            state.scaleManager.startDiscovery()
        }
        .onDisappear {
            state.scaleManager.stopDiscovery()
        }
    }
}
