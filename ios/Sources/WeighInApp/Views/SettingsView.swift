import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @State private var showingResetAlert: Bool = false
    @State private var showingExportSheet: Bool = false
    @State private var exportText: String = ""

    // Profile form state
    @State private var profileSex: Sex = .male
    @State private var profileAge: Int = 30
    @State private var profileHeightCm: Double = 180.0
    @State private var goalWeightDisplay: Double = 170.0

    public init() {}

    private var unit: UnitSystem {
        state.unitSystem
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Body Profile") {
                    Picker("Biological Sex", selection: $profileSex) {
                        ForEach(Sex.allCases, id: \.self) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }

                    Stepper("Age: \(profileAge) years", value: $profileAge, in: 10...120)

                    if unit == .imperial {
                        let fi = Units.feetInches(cm: profileHeightCm)
                        HStack {
                            Text("Height")
                            Spacer()
                            Text("\(fi.feet)'\(fi.inches)\"")
                                .foregroundColor(.secondary)
                        }
                    } else {
                        HStack {
                            Text("Height")
                            Spacer()
                            Text("\(Int(profileHeightCm)) cm")
                                .foregroundColor(.secondary)
                        }
                    }

                    Button("Update Profile") {
                        let updated = BodyProfile(sex: profileSex, ageYears: profileAge, heightCm: profileHeightCm)
                        state.updateProfile(updated)
                    }
                    .foregroundColor(.blue)
                }

                Section("Weight Goal") {
                    HStack {
                        Text("Target Goal Weight (\(Units.weightUnit(system: unit)))")
                        Spacer()
                        TextField("Goal", value: $goalWeightDisplay, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                    }

                    Button("Save Goal Weight") {
                        let goalKg = Units.fromDisplay(value: goalWeightDisplay, system: unit)
                        state.updateGoalWeight(goalKg)
                    }
                    .foregroundColor(.blue)
                }

                Section("Preferences") {
                    Picker("Units", selection: Binding(
                        get: { state.unitSystem },
                        set: {
                            state.updateUnitSystem($0)
                            if let goalKg = state.goalWeightKg {
                                goalWeightDisplay = Units.toDisplay(kg: goalKg, system: $0)
                            }
                        }
                    )) {
                        ForEach(UnitSystem.allCases, id: \.self) { u in
                            Text(u.rawValue).tag(u)
                        }
                    }
                }

                Section("Data Management") {
                    Button(action: exportCSV) {
                        Label("Export Measurements (CSV)", systemImage: "square.and.arrow.up")
                    }

                    Button(role: .destructive, action: { showingResetAlert = true }) {
                        Label("Reset to 60-Day Demo History", systemImage: "arrow.counterclockwise")
                    }
                }

                Section("About WeighIn") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0.0 (Native Swift)")
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("Platform")
                        Spacer()
                        Text("iOS 16+ / SwiftUI")
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("Architecture")
                        Spacer()
                        Text("WeighInKit + App")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                profileSex = state.profile.sex
                profileAge = state.profile.ageYears
                profileHeightCm = state.profile.heightCm
                if let goalKg = state.goalWeightKg {
                    goalWeightDisplay = Units.toDisplay(kg: goalKg, system: unit)
                }
            }
            .alert("Reset Measurements?", isPresented: $showingResetAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Reset", role: .destructive) {
                    state.resetToDefaults()
                }
            } message: {
                Text("This will replace all weigh-ins with 60 days of sample data.")
            }
            .sheet(isPresented: $showingExportSheet) {
                NavigationStack {
                    TextEditor(text: .constant(exportText))
                        .font(.system(.body, design: .monospaced))
                        .padding()
                        .navigationTitle("CSV Export")
                        #if os(iOS)
                        .navigationBarTitleDisplayMode(.inline)
                        #endif
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showingExportSheet = false }
                            }
                        }
                }
            }
        }
    }

    private func exportCSV() {
        var csv = "timestamp,iso_date,weight_kg,impedance_ohm,fat_pct,lean_kg,water_kg,source,note\n"
        let df = ISO8601DateFormatter()
        for m in state.measurements {
            let iso = df.string(from: m.date)
            let imp = m.impedanceOhm != nil ? "\(m.impedanceOhm!)" : ""
            let fat = m.fatPercent != nil ? String(format: "%.1f", m.fatPercent!) : ""
            let lean = m.leanKg != nil ? String(format: "%.1f", m.leanKg!) : ""
            let water = m.waterKg != nil ? String(format: "%.1f", m.waterKg!) : ""
            let note = m.note ?? ""
            csv += "\(m.timeMs),\(iso),\(String(format: "%.2f", m.weightKg)),\(imp),\(fat),\(lean),\(water),\(m.source),\"\(note)\"\n"
        }
        exportText = csv
        showingExportSheet = true
    }
}
