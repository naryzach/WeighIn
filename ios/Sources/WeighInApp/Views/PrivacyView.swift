import SwiftUI

public struct PrivacyView: View {
    @Environment(\.weighInPalette) private var palette

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                section(
                    title: "What is stored",
                    body: "Your weigh-ins (time, weight, the scale's impedance reading, and the body composition estimated from it), your profile (optional name, sex, age, height, athlete mode), and your goal weight. All of it lives on this phone in the app's private storage. There is no account, no analytics, and no server."
                )
                section(
                    title: "Bluetooth",
                    body: "WeighIn uses Bluetooth only to discover and talk directly to your smart scale (Vitafit, Renpho, Xiaomi, or standard Bluetooth SIG scales). Bluetooth data never leaves your device."
                )
                section(
                    title: "Apple Health (HealthKit)",
                    body: "If you turn sharing on in Settings, WeighIn writes your weight and body fat percentage (and, only if you also turn those on, lean body mass and BMI) to Apple Health. A reading you delete here is deleted there too. WeighIn is write-only; it never reads your other health records. You can turn sharing off at any time."
                )
                section(
                    title: "Backups & CSV Export",
                    body: "Your standard iOS device backup may include local app storage according to your iOS settings. Exporting a CSV from Settings gives you a plain, portable spreadsheet you fully control."
                )
            }
            .padding(16)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Privacy")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func section(title: String, body: String) -> some View {
        SectionCard(title: title) {
            Text(body)
                .font(.subheadline)
                .foregroundColor(palette.onSurfaceVariant)
        }
    }
}
