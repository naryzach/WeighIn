import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

/// Shared editable profile form used in both OnboardingView and SettingsView.
/// Supports editing Name, Units, Sex, Age, Height (cm or ft/in), Athlete mode, and Goal weight.
///
/// The fields show rounded numbers. What is stored only changes when something was typed: filling in the fields
/// must not turn 178.4 cm into 178 cm.
public struct ProfileFormView: View {
    @Environment(\.weighInPalette) private var palette
    @EnvironmentObject var state: AppState

    private enum Field { case name, cm, feet, inches, goal }

    @State private var nameText: String = ""
    @State private var cmText: String = ""
    @State private var feetText: String = ""
    @State private var inchesText: String = ""
    @State private var goalText: String = ""
    @FocusState private var focus: Field?

    public init() {}

    private var s: AppSettings { state.settings }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            labelled("Name (optional)") {
                field("Name (optional)", placeholder: "Your name", text: $nameText, focused: .name)
                    .textContentType(.givenName)
                    .onChange(of: nameText) { text in
                        if text != s.name { state.updateSettings { $0.name = text } }
                    }
            }

            labelled("Units") {
                Picker("Units", selection: Binding(
                    get: { s.unitSystem },
                    set: { newUnit in
                        focus = nil
                        state.updateSettings { $0.unitSystem = newUnit }
                        syncFieldsFromSettings()
                    }
                )) {
                    Text("kg, cm").tag(UnitSystem.metric)
                    Text("lb, ft").tag(UnitSystem.imperial)
                }
                .pickerStyle(.segmented)
            }

            labelled("Sex (used by the body-fat estimate)") {
                Picker("Sex", selection: Binding(
                    get: { s.sex },
                    set: { newSex in state.updateSettings { $0.sex = newSex } }
                )) {
                    Text("Male").tag(Sex.male)
                    Text("Female").tag(Sex.female)
                }
                .pickerStyle(.segmented)
            }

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

            if s.unitSystem == .metric {
                labelled("Height (cm)", problem: cmProblem) {
                    field("Height (cm)", placeholder: "175", text: $cmText, focused: .cm, keyboard: .decimalPad, isWrong: cmProblem != nil)
                        .onChange(of: cmText) { _ in commitMetricHeight() }
                }
            } else {
                labelled("Height (ft / in)", problem: feetProblem) {
                    HStack(spacing: 10) {
                        field("Height, feet", placeholder: "5", text: $feetText, focused: .feet, keyboard: .numberPad, suffix: "ft", isWrong: feetProblem != nil)
                            .onChange(of: feetText) { _ in commitImperialHeight() }
                        field("Height, inches", placeholder: "10", text: $inchesText, focused: .inches, keyboard: .numberPad, suffix: "in", isWrong: feetProblem != nil)
                            .onChange(of: inchesText) { _ in commitImperialHeight() }
                    }
                }
            }

            Toggle(isOn: Binding(
                get: { s.isAthlete },
                set: { val in state.updateSettings { $0.isAthlete = val } }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Athlete mode")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(palette.onSurface)
                    Text("Adjusts the body-fat estimate for people with a lot of muscle.")
                        .font(.caption)
                        .foregroundColor(palette.onSurfaceVariant)
                }
            }
            .tint(palette.primary)

            labelled("Goal weight (\(Units.weightUnit(system: s.unitSystem)), optional)", problem: goalProblem) {
                field(
                    "Goal weight (optional)", placeholder: "Leave blank for no goal", text: $goalText,
                    focused: .goal, keyboard: .decimalPad, isWrong: goalProblem != nil
                )
                .onChange(of: goalText) { _ in commitGoal() }
            }
        }
        .toolbar {
            // The number keys have no key that closes them.
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
        }
        .onAppear { syncFieldsFromSettings() }
    }

    // MARK: - Parts

    private func labelled<Content: View>(_ title: String, problem: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(palette.onSurfaceVariant)
                .accessibilityHidden(true)
            content()
            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundColor(palette.error)
            }
        }
    }

    private func field(
        _ label: String, placeholder: String, text: Binding<String>, focused: Field,
        keyboard: UIKeyboardType = .default, suffix: String? = nil, isWrong: Bool = false
    ) -> some View {
        HStack {
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .textFieldStyle(.plain)
                .focused($focus, equals: focused)
                .accessibilityLabel(label)
            if let suffix {
                Text(suffix)
                    .font(.caption)
                    .foregroundColor(palette.onSurfaceVariant)
                    .accessibilityHidden(true)
            }
        }
        .padding(10)
        .background(palette.surfaceContainer)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isWrong ? palette.error : palette.outlineVariant, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { focus = focused }
    }

    // MARK: - What the fields say

    private static let heights = 100.0...250.0
    private static let goals = 20.0...400.0

    private var shownCm: String { WeighInFormatters.plain(s.heightCm, decimals: 1) }

    private var shownGoal: String {
        s.goalWeightKg.map { WeighInFormatters.plain(Units.toDisplay(kg: $0, system: s.unitSystem), decimals: 1) } ?? ""
    }

    private var typedCm: Double? {
        guard let cm = WeighInFormatters.parseDecimal(cmText), Self.heights.contains(cm) else { return nil }
        return cm
    }

    private var typedFeetInches: (feet: Int, inches: Int)? {
        guard let feet = Int(feetText.trimmingCharacters(in: .whitespaces)), (0...9).contains(feet) else { return nil }
        let inchesPart = inchesText.trimmingCharacters(in: .whitespaces)
        guard let inches = inchesPart.isEmpty ? 0 : Int(inchesPart), (0...11).contains(inches),
              Self.heights.contains(Units.cmFromFeetInches(feet: feet, inches: inches))
        else { return nil }
        return (feet, inches)
    }

    private var typedGoalKg: Double? {
        guard let value = WeighInFormatters.parseDecimal(goalText) else { return nil }
        let kg = Units.fromDisplay(value: value, system: s.unitSystem)
        return Self.goals.contains(kg) ? kg : nil
    }

    private var goalIsBlank: Bool { goalText.allSatisfy(\.isWhitespace) }

    // While a field is being typed in, a number that is not finished is no mistake yet.
    private var cmProblem: String? {
        focus != .cm && typedCm == nil && !cmText.isEmpty ? "The height has to be between 100 and 250 cm." : nil
    }

    private var feetProblem: String? {
        focus != .feet && focus != .inches && typedFeetInches == nil && !feetText.isEmpty
            ? "The height has to be between 3 ft 4 in and 8 ft 2 in, with 0 to 11 inches." : nil
    }

    private var goalProblem: String? {
        guard focus != .goal, !goalIsBlank, typedGoalKg == nil else { return nil }
        let from = Units.weight(kg: Self.goals.lowerBound, system: s.unitSystem, decimals: 0)
        let to = Units.weight(kg: Self.goals.upperBound, system: s.unitSystem, decimals: 0)
        return "The goal has to be between \(from) and \(to)."
    }

    // MARK: - Storing

    private func commitMetricHeight() {
        guard s.unitSystem == .metric, cmText != shownCm, let cm = typedCm else { return }
        state.updateSettings { $0.heightCm = cm }
    }

    private func commitImperialHeight() {
        guard s.unitSystem == .imperial, let typed = typedFeetInches else { return }
        let stored = Units.feetInches(cm: s.heightCm)
        guard typed.feet != stored.feet || typed.inches != stored.inches else { return }
        state.updateSettings { $0.heightCm = Units.cmFromFeetInches(feet: typed.feet, inches: typed.inches) }
    }

    private func commitGoal() {
        guard goalText != shownGoal else { return }
        if goalIsBlank {
            if s.goalWeightKg != nil { state.updateSettings { $0.goalWeightKg = nil } }
        } else if let kg = typedGoalKg {
            state.updateSettings { $0.goalWeightKg = kg }
        }
    }

    private func syncFieldsFromSettings() {
        nameText = s.name
        cmText = shownCm
        let height = Units.feetInches(cm: s.heightCm)
        feetText = "\(height.feet)"
        inchesText = "\(height.inches)"
        goalText = shownGoal
    }
}
