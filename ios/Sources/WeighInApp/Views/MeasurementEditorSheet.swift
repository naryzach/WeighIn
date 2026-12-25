import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

/// Sheet for adding a new manual measurement or editing an existing one.
public struct MeasurementEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.weighInPalette) private var palette
    @EnvironmentObject var state: AppState

    public let existing: Measurement?

    @State private var date: Date
    @State private var weightText: String
    @State private var impedanceText: String
    @State private var fatText: String
    @State private var noteText: String

    public init(existing: Measurement? = nil, unitSystem: UnitSystem) {
        self.existing = existing
        _date = State(initialValue: existing?.date ?? Date())
        if let existing {
            let raw = Units.weightNumber(kg: existing.weightKg, system: unitSystem, decimals: 2)
            _weightText = State(initialValue: Self.trimTrailingZeros(raw))
            _impedanceText = State(initialValue: existing.impedanceOhm.map(String.init) ?? "")
            _fatText = State(initialValue: existing.fatPercent.map { String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? "")
            _noteText = State(initialValue: existing.note ?? "")
        } else {
            _weightText = State(initialValue: "")
            _impedanceText = State(initialValue: "")
            _fatText = State(initialValue: "")
            _noteText = State(initialValue: "")
        }
    }

    private var units: UnitSystem { state.unitSystem }

    private var parsedWeightKg: Double? {
        guard let v = WeighInFormatters.parseDecimal(weightText) else { return nil }
        let kg = Units.fromDisplay(value: v, system: units)
        return (kg >= 2.0 && kg <= 400.0) ? kg : nil
    }

    private var parsedImpedance: Int? {
        let trimmed = impedanceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let v = Int(trimmed), v > 0 && v <= 3000 else { return nil }
        return v
    }

    private var impedanceInvalid: Bool {
        !impedanceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && parsedImpedance == nil
    }

    private var parsedFat: Double? {
        let trimmed = fatText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let v = WeighInFormatters.parseDecimal(trimmed), v >= 2.0 && v <= 70.0 else { return nil }
        return v
    }

    private var fatInvalid: Bool {
        !fatText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && parsedFat == nil
    }

    private var isValid: Bool {
        parsedWeightKg != nil && !impedanceInvalid && !fatInvalid
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Date & Time") {
                    DatePicker("Recorded", selection: $date, displayedComponents: [.date, .hourAndMinute])
                }

                Section("Measurement") {
                    HStack {
                        Text("Weight (\(Units.weightUnit(system: units)))")
                        Spacer()
                        TextField("0.0", text: $weightText)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                    }

                    HStack {
                        Text("Impedance (Ω, optional)")
                        Spacer()
                        TextField("e.g. 500", text: $impedanceText)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                    }

                    HStack {
                        Text("Body fat % (optional)")
                        Spacer()
                        TextField("e.g. 21.5", text: $fatText)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                    }

                    TextField("Note (optional)", text: $noteText)
                }

                if let existing {
                    Section {
                        Button(role: .destructive) {
                            state.deleteMeasurement(id: existing.id, offerUndo: true)
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Label("Delete Reading", systemImage: "trash")
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle(existing == nil ? "Add a weigh-in" : "Edit weigh-in")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!isValid)
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func save() {
        guard let kg = parsedWeightKg else { return }
        let timeMs = Int64((date.timeIntervalSince1970 * 1000.0).rounded())
        if let existing {
            state.editMeasurement(
                existing,
                timeMs: timeMs,
                weightKg: kg,
                impedanceOhm: parsedImpedance,
                fatPercent: parsedFat,
                note: noteText
            )
        } else {
            state.addManualMeasurement(
                timeMs: timeMs,
                weightKg: kg,
                impedanceOhm: parsedImpedance,
                fatPercent: parsedFat,
                note: noteText
            )
        }
        dismiss()
    }

    private static func trimTrailingZeros(_ s: String) -> String {
        guard s.contains(".") else { return s }
        var out = s
        while out.hasSuffix("0") { out.removeLast() }
        if out.hasSuffix(".") { out.removeLast() }
        return out
    }
}
