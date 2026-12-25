import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct OnboardingView: View {
    @Environment(\.weighInPalette) private var palette
    @EnvironmentObject var state: AppState

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Welcome to WeighIn")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .foregroundColor(palette.onBackground)

                Text(
                    "Your scale sends two things: your weight and how much your body resists a tiny electrical current. WeighIn turns that into body fat, lean mass, and water using published equations, which need a few facts about you. Everything stays on this phone."
                )
                .font(.body)
                .foregroundColor(palette.onSurfaceVariant)

                SectionCard(title: "About you") {
                    ProfileFormView()
                }

                SectionCard(title: "Bluetooth scale ready") {
                    Text(
                        "Pair your scale after setup and every weigh-in lands here directly—no account, no cloud. Supported out of the box:"
                    )
                    .font(.subheadline)
                    .foregroundColor(palette.onSurfaceVariant)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("• Vitafit / Fitdays (VT701, Senssun, Runstar, Wellue)")
                        Text("• Renpho / Yolanda (Elis, QN-Scale, ES series)")
                        Text("• Xiaomi Mi Scale (Scale 1 & Body Composition Scale 2)")
                        Text("• Standard Bluetooth SIG scales (Beurer, Sanitas, A&D, Omron)")
                    }
                    .font(.caption)
                    .foregroundColor(palette.onSurface)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceContainerHigh)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Button {
                    state.updateSettings { $0.profileSet = true }
                } label: {
                    Text("Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(palette.primary)
                        .foregroundColor(palette.onPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(.top, 4)
            }
            .padding(16)
        }
        .background(palette.background.ignoresSafeArea())
    }
}
