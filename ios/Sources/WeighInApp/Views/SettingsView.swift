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
    @State private var exported: ExportedFile?
    @State private var showingDeleteConfirm = false

    public init(onNavigate: @escaping (AppRoute) -> Void) {
        self.onNavigate = onNavigate
    }

    private struct ExportedFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    private var s: AppSettings { state.settings }
    private var healthBusy: Bool { state.isHealthBusy }

    private static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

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
                        Button(s.isScalePaired ? "Change scale" : "Set up scale") { onNavigate(.pair) }
                            .buttonStyle(FilledButtonStyle())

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
                                Task { await state.setHealthKitEnabled(enabled) }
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
                                Task { await state.setHealthKitExtras(enabled) }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Also share lean mass and BMI")
                                    .font(.body)
                                    .foregroundColor(palette.onSurface)
                                Text("Turning this off takes them out of Apple Health again.")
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
                                    return "\(n) change\(n == 1 ? "" : "s") waiting to be sent."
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
                                    Task { await state.syncHealthNow(resendAll: false) }
                                }
                                .buttonStyle(.bordered)
                                .disabled(healthBusy)

                                Button("Send all again") {
                                    Task { await state.syncHealthNow(resendAll: true) }
                                }
                                .buttonStyle(.bordered)
                                .disabled(healthBusy)
                            }
                        }

                        Text("WeighIn only writes to Apple Health; it never reads your other health records. A reading you edit or delete here changes there too.")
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
                        "Import also reads CSV files from other weight apps. The file needs a column with the date and one with the weight in kg or lb. Readings you already have are left out."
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
                    Text("WeighIn \(Self.version)")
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
        .scrollDismissesKeyboard(.interactively)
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
        .sheet(item: $exported) { file in
            ActivityShareSheet(items: [file.url])
        }
        .alert("Delete everything?", isPresented: $showingDeleteConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                state.clearAllMeasurements()
            }
        } message: {
            Text("All readings will be removed from this app\(s.healthKitEnabled ? " and from Apple Health" : ""). This cannot be undone. Export a CSV first if you want a copy.")
        }
    }

    private func prepareExportAndShare() {
        let csv = state.exportCsvText()
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("weighin.csv")
        do {
            try csv.write(to: tempURL, atomically: true, encoding: .utf8)
            exported = ExportedFile(url: tempURL)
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
            Task {
                // Not on the main thread: a file in iCloud may have to be downloaded first.
                guard let data = await Task.detached(operation: { Self.read(url) }).value else {
                    state.showToast("Could not read the file.")
                    return
                }
                state.importCsvText(Self.text(from: data))
            }
        }
    }

    private nonisolated static func read(_ url: URL) -> Data? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        var data: Data?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: nil) { data = try? Data(contentsOf: $0) }
        return data
    }

    /// Spreadsheet programs write UTF-8, or UTF-16 with a mark at the start, or an old one-byte encoding.
    private nonisolated static func text(from data: Data) -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16) { return text }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
