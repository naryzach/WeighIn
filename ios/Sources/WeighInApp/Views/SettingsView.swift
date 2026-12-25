import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct SettingsView: View {
    @Environment(\.weighInPalette) private var palette
    @EnvironmentObject var state: AppState

    public let onNavigate: (AppRoute) -> Void

    @State private var showingImporter = false
    @State private var exportFileURL: URL? = nil
    @State private var showingShareSheet = false
    @State private var showingDeleteConfirm = false
    @State private var healthBusy = false

    public init(onNavigate: @escaping (AppRoute) -> Void) {
        self.onNavigate = onNavigate
    }

    private var s: AppSettings { state.settings }

    public var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // About You
                SectionCard(title: "About you") {
                    ProfileFormView()
                    Text(
                        "Sex, age, height, and athlete mode go into the body-fat estimate. After changing them, tap Recalculate below to update older readings too."
                    )
                    .font(.caption)
                    .foregroundColor(palette.onSurfaceVariant)
                }

                // Scale
                SectionCard(title: "Scale") {
                    Text(
                        s.scaleName.map { "Paired with \($0)" }
                            ?? (s.scaleIdentifier != nil ? "Paired (\(s.scaleIdentifier!))" : "No scale paired yet.")
                    )
                    .font(.body)
                    .foregroundColor(palette.onSurface)

                    HStack(spacing: 10) {
                        Button {
                            onNavigate(.pair)
                        } label: {
                            Text(s.isScalePaired ? "Change scale" : "Set up scale")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(palette.primary)
                                .foregroundColor(palette.onPrimary)
                                .clipShape(Capsule())
                        }

                        if s.isScalePaired {
                            Button("Forget") {
                                state.forgetScale()
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    Button {
                        onNavigate(.diagnostics)
                    } label: {
                        Text("Diagnostics and raw Bluetooth log")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundColor(palette.primary)
                    }
                    .padding(.top, 2)
                }

                // Apple Health (HealthKit)
                SectionCard(title: "Apple Health (HealthKit)") {
                    if !state.healthSync.isAvailable {
                        Text("Apple Health is not available on this device.")
                            .font(.subheadline)
                            .foregroundColor(palette.onSurfaceVariant)
                    } else {
                        Toggle(isOn: Binding(
                            get: { s.healthKitEnabled },
                            set: { enabled in
                                Task {
                                    healthBusy = true
                                    await state.setHealthKitEnabled(enabled)
                                    healthBusy = false
                                }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Share weigh-ins")
                                    .font(.body)
                                    .foregroundColor(palette.onSurface)
                                Text("Writes weight and body fat percentage to Apple Health after each reading.")
                                    .font(.caption)
                                    .foregroundColor(palette.onSurfaceVariant)
                            }
                        }
                        .disabled(healthBusy)
                        .tint(palette.primary)

                        Toggle(isOn: Binding(
                            get: { s.healthKitExtras },
                            set: { enabled in
                                Task {
                                    healthBusy = true
                                    await state.setHealthKitExtras(enabled)
                                    healthBusy = false
                                }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Also share lean mass and resting burn")
                                    .font(.body)
                                    .foregroundColor(palette.onSurface)
                                Text("Writes lean body mass and basal energy burned alongside weight and body fat.")
                                    .font(.caption)
                                    .foregroundColor(palette.onSurfaceVariant)
                            }
                        }
                        .disabled(healthBusy)
                        .tint(palette.primary)

                        if s.healthKitEnabled {
                            let statusText: String = {
                                if let err = state.lastHealthSync?.error {
                                    return "Last sync failed: \(err)"
                                } else if state.pendingHealthCount > 0 {
                                    let n = state.pendingHealthCount
                                    return "\(n) reading\(n == 1 ? "" : "s") waiting to be sent."
                                } else if let last = state.lastHealthSync {
                                    return "Up to date (last sync \(WeighInFormatters.relativeTime(last.atMs)))."
                                } else {
                                    return "Up to date."
                                }
                            }()

                            Text(statusText)
                                .font(.caption)
                                .foregroundColor(state.lastHealthSync?.error != nil ? palette.error : palette.onSurfaceVariant)

                            HStack(spacing: 10) {
                                Button("Sync now") {
                                    Task {
                                        healthBusy = true
                                        await state.syncHealthNow(resendAll: false)
                                        healthBusy = false
                                    }
                                }
                                .buttonStyle(.bordered)
                                .disabled(healthBusy)

                                Button("Send all again") {
                                    Task {
                                        healthBusy = true
                                        await state.syncHealthNow(resendAll: true)
                                        healthBusy = false
                                    }
                                }
                                .buttonStyle(.bordered)
                                .disabled(healthBusy)
                            }
                        }

                        Text("WeighIn only writes to Apple Health; it never reads your other health records.")
                            .font(.caption)
                            .foregroundColor(palette.onSurfaceVariant)
                    }
                }

                // Your Data (CSV Export Share Sheet, CSV Import, Recalculate, Delete All)
                SectionCard(title: "Your data") {
                    HStack(spacing: 10) {
                        Button {
                            prepareExportAndShare()
                        } label: {
                            Label("Export CSV", systemImage: "square.and.arrow.up")
                                .font(.subheadline)
                                .fontWeight(.medium)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            showingImporter = true
                        } label: {
                            Label("Import CSV", systemImage: "square.and.arrow.down")
                                .font(.subheadline)
                                .fontWeight(.medium)
                        }
                        .buttonStyle(.bordered)
                    }

                    Text(
                        "Import reads spreadsheets from other weight apps: it detects delimiters, strips UTF-8 BOM, and locates date, weight (kg or lb), and optional body fat columns."
                    )
                    .font(.caption)
                    .foregroundColor(palette.onSurfaceVariant)

                    Button("Recalculate body composition") {
                        state.recalculateBodyComposition()
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        showingDeleteConfirm = true
                    } label: {
                        Text("Delete all readings")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundColor(palette.error)
                    }
                    .padding(.top, 2)
                }

                // Appearance (ThemeMode)
                SectionCard(title: "Appearance") {
                    Picker("Theme", selection: Binding(
                        get: { s.themeMode },
                        set: { mode in state.updateSettings { $0.themeMode = mode } }
                    )) {
                        ForEach(ThemeMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                // About & Privacy
                SectionCard(title: "About") {
                    Text("WeighIn 1.0.3")
                        .font(.body)
                        .fontWeight(.medium)
                        .foregroundColor(palette.onSurface)
                    Text(
                        "Talks to supported Bluetooth scales (Vitafit, Renpho, Xiaomi, and standard Bluetooth SIG scales) directly, with no account. Protocol decoders inspired by the openScale project."
                    )
                    .font(.caption)
                    .foregroundColor(palette.onSurfaceVariant)

                    Button {
                        onNavigate(.privacy)
                    } label: {
                        Text("What this app stores and shares")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundColor(palette.primary)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(16)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Settings")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.commaSeparatedText, .plainText, .data],
            allowsMultipleSelection: false
        ) { result in
            handleImportResult(result)
        }
        #if os(iOS)
        .sheet(isPresented: $showingShareSheet) {
            if let url = exportFileURL {
                ActivityShareSheet(items: [url])
            }
        }
        #endif
        .alert("Delete everything?", isPresented: $showingDeleteConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                state.clearAllMeasurements()
            }
        } message: {
            Text("All readings will be removed from this app. This cannot be undone. Export a CSV first if you want a copy.")
        }
    }

    private func prepareExportAndShare() {
        let csv = state.exportCsvText()
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("weighin.csv")
        do {
            try csv.write(to: tempURL, atomically: true, encoding: .utf8)
            exportFileURL = tempURL
            showingShareSheet = true
        } catch {
            state.showToast("Could not prepare CSV export.")
        }
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .failure:
            state.showToast("Could not open the selected file.")
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                guard let text = String(data: data, encoding: .utf8)
                    ?? String(data: data, encoding: .isoLatin1)
                else {
                    state.showToast("Could not decode the CSV file.")
                    return
                }
                state.importCsvText(text)
            } catch {
                state.showToast("Could not read the file.")
            }
        }
    }
}

#if os(iOS)
private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif
