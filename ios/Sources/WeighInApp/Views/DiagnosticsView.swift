import SwiftUI
#if os(iOS)
import UIKit
#endif
#if canImport(WeighInKit)
import WeighInKit
#endif

/// Live BLE advertisement & GATT packet inspector plus hardware-free weigh-in simulator.
public struct DiagnosticsView: View {
    @Environment(\.weighInPalette) private var palette
    @EnvironmentObject var state: AppState
    @EnvironmentObject private var scale: ScaleManager

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("State: \(scale.state.description)")
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(palette.onSurface)

            HStack(spacing: 8) {
                Button("Simulate") {
                    scale.simulate()
                }
                .buttonStyle(.bordered)

                Button("Slowly") {
                    scale.simulate(slowdown: 4)
                }
                .buttonStyle(.bordered)

                Button("Copy") {
                    let text = scale.log.map(\.full).joined(separator: "\n")
                    #if os(iOS)
                    UIPasteboard.general.string = text
                    #endif
                    state.showToast("Log copied.")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    scale.clearLog()
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(scale.log.isEmpty ? palette.onSurfaceVariant.opacity(0.4) : palette.onSurfaceVariant)
                }
                .disabled(scale.log.isEmpty)
                .accessibilityLabel("Clear log")
            }

            Text(
                "Simulate plays a pretend weigh-in the way a scale would send it. It is saved like a real one, and Undo takes it out again."
            )
            .font(.caption)
            .foregroundColor(palette.onSurfaceVariant)

            // Live Packet Log
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        if scale.log.isEmpty {
                            Text("No Bluetooth events logged yet. Tap Simulate or step on a paired scale.")
                                .font(.caption)
                                .foregroundColor(palette.onSurfaceVariant)
                                .padding(.top, 12)
                        } else {
                            ForEach(scale.log) { line in
                                Text(line.full)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(lineColor(for: line))
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                }
                .background(palette.surfaceContainerLow)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(palette.outlineVariant, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: scale.log.last?.id) { last in
                    if let last { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
        }
        .padding(16)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Diagnostics")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func lineColor(for line: LogLine) -> Color {
        switch line.kind {
        case "err": return palette.error
        case "tx": return palette.secondary
        case "rx", "adv": return palette.primary
        default: return palette.onSurface
        }
    }
}
