import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

/// Shared editable profile form used in both OnboardingView and SettingsView.
/// Supports editing Name, Units, Sex, Age, Height (cm or ft/in), Athlete mode, and Goal weight.
public struct ProfileFormView: View {
    @Environment(\.weighInPalette) private var palette
    @EnvironmentObject var state: AppState

    @State private var nameText: String = ""
    @State private var cmText: String = ""
    @State private var feetText: String = ""
    @State private var inchesText: String = ""
    @State private var goalText: String = ""

    public init() {}

    private var s: AppSettings { state.settings }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Name
            VStack(alignment: .leading, spacing: 6) {
                Text("Name (optional)")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(palette.onSurfaceVariant)
                TextField("Your name", text: $nameText)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(palette.surfaceContainer)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.outlineVariant, lineWidth: 1))
                    .onChange(of: nameText) { newVal in
                        if newVal != s.name {
                            state.updateSettings { $0.name = newVal }
                        }
                    }
            }

            // Units
            VStack(alignment: .leading, spacing: 6) {
                Text("Units")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(palette.onSurfaceVariant)
                Picker("Units", selection: Binding(
                    get: { s.unitSystem },
                    set: { newUnit in
                        state.updateSettings { $0.unitSystem = newUnit }
                        syncFieldsFromSettings()
                    }
                )) {
                    Text("kg, cm").tag(UnitSystem.metric)
                    Text("lb, ft").tag(UnitSystem.imperial)
                }
                .pickerStyle(.segmented)
            }

            // Sex
            VStack(alignment: .leading, spacing: 6) {
                Text("Sex (used by the body-fat estimate)")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(palette.onSurfaceVariant)
                Picker("Sex", selection: Binding(
                    get: { s.sex },
                    set: { newSex in state.updateSettings { $0.sex = newSex } }
                )) {
                    Text("Male").tag(Sex.male)
                    Text("Female").tag(Sex.female)
                }
                .pickerStyle(.segmented)
            }

            // Age
            Stepper(
                value: Binding(
                    get: { s.ageYears },
                    set: { newAge in state.updateSettings { $0.ageYears = newAge } }
                ),
                in: 8...120
            ) {
                HStack {
                    Text("Age")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(palette.onSurfaceVariant)
                    Spacer()
                    Text("\(s.ageYears) years")
                        .font(.body)
                        .fontWeight(.semibold)
                        .foregroundColor(palette.onSurface)
                }
            }

            // Editable Height (cm in metric, ft/in in imperial)
            if s.unitSystem == .metric {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Height (cm)")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(palette.onSurfaceVariant)
                    TextField("175", text: $cmText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .textFieldStyle(.plain)
                        .padding(10)
                        .background(palette.surfaceContainer)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(isHeightCmValid ? palette.outlineVariant : palette.error, lineWidth: 1)
                        )
                        .onChange(of: cmText) { newVal in
                            if let cm = WeighInFormatters.parseDecimal(newVal), cm >= 100.0 && cm <= 250.0 {
                                state.updateSettings { $0.heightCm = cm }
                            }
                        }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Height (ft / in)")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(palette.onSurfaceVariant)
                    HStack(spacing: 10) {
                        HStack {
                            TextField("5", text: $feetText)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                                .textFieldStyle(.plain)
                            Text("ft")
                                .font(.caption)
                                .foregroundColor(palette.onSurfaceVariant)
                        }
                        .padding(10)
                        .background(palette.surfaceContainer)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.outlineVariant, lineWidth: 1))
                        .onChange(of: feetText) { _ in commitImperialHeight() }

                        HStack {
                            TextField("10", text: $inchesText)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                                .textFieldStyle(.plain)
                            Text("in")
                                .font(.caption)
                                .foregroundColor(palette.onSurfaceVariant)
                        }
                        .padding(10)
                        .background(palette.surfaceContainer)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.outlineVariant, lineWidth: 1))
                        .onChange(of: inchesText) { _ in commitImperialHeight() }
                    }
                }
            }

            // Athlete mode
            Toggle(isOn: Binding(
                get: { s.isAthlete },
                set: { val in state.updateSettings { $0.isAthlete = val } }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Athlete mode")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(palette.onSurface)
                    Text("Adjusts body-fat estimation for higher muscle density.")
                        .font(.caption)
                        .foregroundColor(palette.onSurfaceVariant)
                }
            }
            .tint(palette.primary)

            // Goal Weight
            VStack(alignment: .leading, spacing: 6) {
                Text("Goal weight (\(Units.weightUnit(system: s.unitSystem)), optional)")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(palette.onSurfaceVariant)
                TextField("Leave blank for no goal", text: $goalText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(palette.surfaceContainer)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.outlineVariant, lineWidth: 1))
                    .onChange(of: goalText) { newVal in
                        let trimmed = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.isEmpty {
                            state.updateSettings { $0.goalWeightKg = nil }
                        } else if let parsed = WeighInFormatters.parseDecimal(trimmed) {
                            let kg = Units.fromDisplay(value: parsed, system: s.unitSystem)
                            if kg >= 20.0 && kg <= 400.0 {
                                state.updateSettings { $0.goalWeightKg = kg }
                            }
                        }
                    }
            }
        }
        .onAppear { syncFieldsFromSettings() }
    }

    private var isHeightCmValid: Bool {
        guard let cm = WeighInFormatters.parseDecimal(cmText) else { return false }
        return cm >= 100.0 && cm <= 250.0
    }

    private func commitImperialHeight() {
        guard let f = Int(feetText.trimmingCharacters(in: .whitespaces)),
              let i = Int(inchesText.trimmingCharacters(in: .whitespaces)),
              (0...11).contains(i)
        else { return }
        let cm = Units.cmFromFeetInches(feet: f, inches: i)
        if cm >= 100.0 && cm <= 250.0 {
            state.updateSettings { $0.heightCm = cm }
        }
    }

    private func syncFieldsFromSettings() {
        nameText = s.name
        cmText = "\(Int(s.heightCm.rounded()))"
        let fi = Units.feetInches(cm: s.heightCm)
        feetText = "\(fi.feet)"
        inchesText = "\(fi.inches)"
        if let goalKg = s.goalWeightKg {
            let formatted = Units.weightNumber(kg: goalKg, system: s.unitSystem, decimals: 1)
            goalText = formatted.hasSuffix(".0") ? String(formatted.dropLast(2)) : formatted
        } else {
            goalText = ""
        }
    }
}
