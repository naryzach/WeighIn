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
    private let units: UnitSystem
    /// What the fields said when the page opened. A field that was not touched keeps the exact value behind it.
    private let shownWeight: String
    private let shownFat: String

    private enum Field { case weight, fat, impedance, note }

    @State private var date: Date
    @State private var weightText: String
    @State private var impedanceText: String
    @State private var fatText: String
    @State private var noteText: String
    @FocusState private var focus: Field?

    public init(existing: Measurement? = nil, unitSystem: UnitSystem) {
        self.existing = existing
        self.units = unitSystem
        shownWeight = existing.map { WeighInFormatters.plain(Units.toDisplay(kg: $0.weightKg, system: unitSystem), decimals: 2) } ?? ""
        shownFat = existing?.fatPercent.map { WeighInFormatters.plain($0, decimals: 1) } ?? ""
        _date = State(initialValue: existing?.date ?? Date())
        _weightText = State(initialValue: shownWeight)
        _impedanceText = State(initialValue: existing?.impedanceOhm.map { String($0) } ?? "")
        _fatText = State(initialValue: shownFat)
        _noteText = State(initialValue: existing?.note ?? "")
    }

    private static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    private var parsedWeightKg: Double? {
        if let existing, weightText == shownWeight { return existing.weightKg }
        guard let v = WeighInFormatters.parseDecimal(weightText) else { return nil }
        let kg = Units.fromDisplay(value: v, system: units)
        return (kg >= 2.0 && kg <= 400.0) ? kg : nil
    }

    private var parsedImpedance: Int? {
        guard let v = Int(impedanceText.trimmingCharacters(in: .whitespacesAndNewlines)), (1...3000).contains(v) else { return nil }
        return v
    }

    private var parsedFat: Double? {
        if let existing, fatText == shownFat { return existing.fatPercent }
        guard let v = WeighInFormatters.parseDecimal(fatText), v >= 2.0 && v <= 70.0 else { return nil }
        return v
    }

    /// Why it can't be saved, below the fields.
    private var problem: String? {
        if !Self.isBlank(weightText) && parsedWeightKg == nil {
            return "The weight has to be between \(Units.weight(kg: 2, system: units, decimals: 0)) and \(Units.weight(kg: 400, system: units, decimals: 0))."
        }
        if !Self.isBlank(fatText) && parsedFat == nil { return "Body fat has to be between 2 and 70 %." }
        if !Self.isBlank(impedanceText) && parsedImpedance == nil { return "The impedance has to be between 1 and 3000 Ω." }
        return nil
    }

    private var isValid: Bool { parsedWeightKg != nil && problem == nil }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    // A reading from a phone whose clock was ahead stays as it is.
                    DatePicker("Recorded", selection: $date, in: ...max(Date(), existing?.date ?? Date()), displayedComponents: [.date, .hourAndMinute])
                }

                Section {
                    field("Weight (\(Units.weightUnit(system: units)))", placeholder: "0.0", text: $weightText, focused: .weight, keyboard: .decimalPad)
                    field("Body fat % (optional)", placeholder: "21.5", text: $fatText, focused: .fat, keyboard: .decimalPad)
                    field("Impedance in Ω (optional)", placeholder: "500", text: $impedanceText, focused: .impedance, keyboard: .numberPad)
                } footer: {
                    if let problem {
                        Text(problem).foregroundColor(palette.error)
                    } else {
                        Text("With an impedance and no body fat, the body fat is estimated for you.")
                    }
                }

                Section {
                    field("Note (optional)", placeholder: "After a run", text: $noteText, focused: .note, keyboard: .default)
                }

                if let existing {
                    Section {
                        Button(role: .destructive) {
                            state.deleteMeasurement(id: existing.id, offerUndo: true)
                            dismiss()
                        } label: {
                            Label("Delete reading", systemImage: "trash")
                                .foregroundColor(palette.error)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existing == nil ? "Add a weigh-in" : "Edit weigh-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!isValid)
                        .fontWeight(.semibold)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
        }
        .tint(palette.primary)
    }

    private func field(_ label: String, placeholder: String, text: Binding<String>, focused: Field, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundColor(palette.onSurfaceVariant)
                .accessibilityHidden(true)
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .focused($focus, equals: focused)
                .accessibilityLabel(label)
        }
        .contentShape(Rectangle())
        .onTapGesture { focus = focused }
    }

    private func save() {
        guard let kg = parsedWeightKg, problem == nil else { return }
        // The picker has no seconds; a time that was not touched keeps them.
        let timeMs = date == existing?.date ? existing?.timeMs ?? 0 : Int64((date.timeIntervalSince1970 * 1000.0).rounded())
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
}
