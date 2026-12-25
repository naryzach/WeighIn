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

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("State: \(state.scaleManager.state.description)")
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(palette.onSurface)

            HStack(spacing: 8) {
                Button("Simulate") {
                    state.scaleManager.simulate()
                }
                .buttonStyle(.bordered)

                Button("Slowly") {
                    state.scaleManager.simulate(slowdown: 4)
                }
                .buttonStyle(.bordered)

                Button("Copy") {
                    let text = state.scaleManager.log.joined(separator: "\n")
                    #if os(iOS)
                    UIPasteboard.general.string = text
                    #endif
                    state.showToast("Log copied.")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    state.scaleManager.clearLog()
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(state.scaleManager.log.isEmpty ? palette.onSurfaceVariant.opacity(0.4) : palette.onSurfaceVariant)
                }
                .disabled(state.scaleManager.log.isEmpty)
                .accessibilityLabel("Clear log")
            }

            Text(
                "The simulation runs the exact same code as a real scale (Vitafit frame assembly, stabilization state machine, body composition, saving, and Apple Health sync) without Bluetooth. It adds a reading to your history (with Undo)."
            )
            .font(.caption)
            .foregroundColor(palette.onSurfaceVariant)

            // Live Packet Log
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        if state.scaleManager.log.isEmpty {
                            Text("No Bluetooth events logged yet. Tap Simulate or step on a paired scale.")
                                .font(.caption)
                                .foregroundColor(palette.onSurfaceVariant)
                                .padding(.top, 12)
                        } else {
                            ForEach(Array(state.scaleManager.log.enumerated()), id: \.offset) { idx, line in
                                Text(line)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(lineColor(for: line))
                                    .textSelection(.enabled)
                                    .id(idx)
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
                .onChange(of: state.scaleManager.log.count) { count in
                    if count > 0 {
                        withAnimation {
                            proxy.scrollTo(count - 1, anchor: .bottom)
                        }
                    }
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

    private func lineColor(for line: String) -> Color {
        if line.contains(" err ") { return palette.error }
        if line.contains(" tx ") { return palette.secondary }
        if line.contains(" rx ") || line.contains(" adv ") { return palette.primary }
        return palette.onSurface
    }
}
