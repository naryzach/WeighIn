import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct HistoryView: View {
    @Environment(\.weighInPalette) private var palette
    @EnvironmentObject var state: AppState

    @State private var showingAddSheet = false
    @State private var editingMeasurement: Measurement? = nil

    public init() {}

    private var units: UnitSystem { state.unitSystem }

    private struct HistoryEntry: Identifiable {
        let measurement: Measurement
        let previous: Measurement?
        var id: UUID { measurement.id }
    }

    private struct MonthGroup: Identifiable {
        let month: String
        let entries: [HistoryEntry]
        var id: String { month }
    }

    private var groupedEntries: [MonthGroup] {
        let rows = state.measurements
        var paired: [HistoryEntry] = []
        paired.reserveCapacity(rows.count)
        for i in rows.indices {
            paired.append(HistoryEntry(measurement: rows[i], previous: i > 0 ? rows[i - 1] : nil))
        }
        paired.reverse()

        var groups: [MonthGroup] = []
        for entry in paired {
            let mLabel = WeighInFormatters.formatMonth(entry.measurement.timeMs)
            if let lastIdx = groups.indices.last, groups[lastIdx].month == mLabel {
                var list = groups[lastIdx].entries
                list.append(entry)
                groups[lastIdx] = MonthGroup(month: mLabel, entries: list)
            } else {
                groups.append(MonthGroup(month: mLabel, entries: [entry]))
            }
        }
        return groups
    }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if state.measurements.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("History")
                                .font(.largeTitle)
                                .fontWeight(.bold)
                                .foregroundColor(palette.onBackground)

                            Text(
                                "Nothing here yet. Weigh-ins from the scale appear automatically; tap + to add one by hand or import a CSV from Settings."
                            )
                            .font(.body)
                            .foregroundColor(palette.onSurfaceVariant)
                            .padding(.top, 16)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    }
                    .background(palette.background.ignoresSafeArea())
                } else {
                    List {
                        Section {
                            Text("History")
                                .font(.largeTitle)
                                .fontWeight(.bold)
                                .foregroundColor(palette.onBackground)
                                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }

                        ForEach(groupedEntries) { group in
                            Section {
                                ForEach(group.entries) { entry in
                                    Button {
                                        editingMeasurement = entry.measurement
                                    } label: {
                                        HistoryRowView(
                                            measurement: entry.measurement,
                                            previous: entry.previous,
                                            units: units
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityHint("Edits this weigh-in")
                                    .listRowBackground(palette.background)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        // Only red, without the role "destructive": with it the system takes the row away on its own.
                                        // When the readings change in the middle of that, the list miscounts its rows and the app
                                        // crashes. For the same reason the reading goes after the swipe has ended.
                                        Button {
                                            let id = entry.measurement.id
                                            DispatchQueue.main.async {
                                                withAnimation { state.deleteMeasurement(id: id, offerUndo: true) }
                                            }
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                        .tint(.red)
                                    }
                                }
                            } header: {
                                Text(group.month)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundColor(palette.primary)
                                    .textCase(nil)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 6)
                                    .background(palette.background)
                                    .listRowInsets(EdgeInsets())
                            }
                        }

                        // Spacer so FAB doesn't obscure last row
                        Section {
                            Color.clear
                                .frame(height: 64)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(palette.background.ignoresSafeArea())
                }
            }

            // Floating Action Button (+)
            Button {
                showingAddSheet = true
            } label: {
                Image(systemName: "plus")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundColor(palette.onPrimaryContainer)
                    .frame(width: 56, height: 56)
                    .background(palette.primaryContainer)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
            }
            .padding(20)
            .accessibilityLabel("Add a weigh-in")
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .sheet(isPresented: $showingAddSheet) {
            MeasurementEditorSheet(existing: nil, unitSystem: units)
                .environmentObject(state)
        }
        .sheet(item: $editingMeasurement) { measurement in
            MeasurementEditorSheet(existing: measurement, unitSystem: units)
                .environmentObject(state)
        }
    }
}

private struct HistoryRowView: View {
    @Environment(\.weighInPalette) private var palette
    let measurement: Measurement
    let previous: Measurement?
    let units: UnitSystem

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(WeighInFormatters.formatDay(measurement.timeMs))
                    .font(.body)
                    .fontWeight(.medium)
                    .foregroundColor(palette.onSurface)

                let sourceLabel: String = {
                    switch measurement.source {
                    case MeasurementSource.scale: return ""
                    case MeasurementSource.manual: return "  ·  entered by hand"
                    default: return "  ·  imported"
                    }
                }()
                Text(WeighInFormatters.formatTime(measurement.timeMs) + sourceLabel)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .font(.caption)
                    .foregroundColor(palette.onSurfaceVariant)

                if let note = measurement.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundColor(palette.onSurfaceVariant)
                        .italic()
                        .lineLimit(1)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text(Units.weight(kg: measurement.weightKg, system: units))
                    .font(.headline)
                    .fontWeight(.semibold)
                    .foregroundColor(palette.onSurface)

                if !subtitleText.isEmpty {
                    Text(subtitleText)
                        .font(.caption)
                        .foregroundColor(palette.onSurfaceVariant)
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private var subtitleText: String {
        var parts: [String] = []
        if let prev = previous {
            parts.append(Units.delta(kg: measurement.weightKg - prev.weightKg, system: units))
        }
        if let fat = measurement.fatPercent {
            parts.append(String(format: "%.1f%% fat", locale: Locale(identifier: "en_US_POSIX"), fat))
        }
        return parts.joined(separator: "  ·  ")
    }
}
