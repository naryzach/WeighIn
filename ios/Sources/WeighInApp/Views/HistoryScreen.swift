import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct HistoryScreen: View {
    @EnvironmentObject var state: AppState

    public init() {}

    private var unit: UnitSystem {
        state.unitSystem
    }

    private var reversedMeasurements: [Measurement] {
        state.measurements.reversed()
    }

    public var body: some View {
        NavigationStack {
            Group {
                if state.measurements.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "scalemass")
                            .font(.system(size: 48))
                            .foregroundColor(.secondary)
                        Text("No Weigh-Ins Recorded")
                            .font(.headline)
                        Text("Log your weight from the Home tab or pair a Bluetooth scale.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(40)
                } else {
                    List {
                        ForEach(reversedMeasurements) { m in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(Units.weight(kg: m.weightKg, system: unit))
                                        .font(.headline)

                                    HStack(spacing: 6) {
                                        Text(m.date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption)
                                            .foregroundColor(.secondary)

                                        if let fat = m.fatPercent {
                                            Text("•")
                                                .foregroundColor(.secondary)
                                            Text(String(format: "%.1f%% fat", fat))
                                                .font(.caption)
                                                .foregroundColor(.orange)
                                        }

                                        if let imp = m.impedanceOhm {
                                            Text("•")
                                                .foregroundColor(.secondary)
                                            Text("\(imp) Ω")
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                        }
                                    }

                                    if let note = m.note, !note.isEmpty {
                                        Text(note)
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                            .italic()
                                    }
                                }

                                Spacer()

                                Image(systemName: m.source == "scale" ? "wave.3.right.circle.fill" : "hand.tap.fill")
                                    .foregroundColor(.blue)
                                    .font(.title3)
                            }
                            .padding(.vertical, 4)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    state.deleteMeasurement(id: m.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("History")
        }
    }
}
