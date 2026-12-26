import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public enum AppRoute: Hashable {
    case settings
    case pair
    case diagnostics
    case privacy
}

public enum AppTab: Hashable {
    case today
    case trends
    case history
}

public struct MainTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.weighInPalette) private var palette
    @EnvironmentObject var state: AppState

    @State private var selectedTab: AppTab = .today
    @State private var navPath: [AppRoute] = []

    public init() {}

    public var body: some View {
        ZStack(alignment: .bottom) {
            if !state.settings.profileSet {
                OnboardingView()
            } else {
                TabView(selection: $selectedTab) {
                    NavigationStack(path: $navPath) {
                        TodayView(
                            onNavigate: { route in navPath.append(route) },
                            onOpenTrends: { selectedTab = .trends }
                        )
                        .navigationDestination(for: AppRoute.self) { route in
                            destinationView(for: route)
                        }
                    }
                    .tabItem {
                        Label("Today", systemImage: "house.fill")
                    }
                    .tag(AppTab.today)

                    NavigationStack {
                        TrendsView()
                    }
                    .tabItem {
                        Label("Trends", systemImage: "chart.xyaxis.line")
                    }
                    .tag(AppTab.trends)

                    NavigationStack {
                        HistoryView()
                    }
                    .tabItem {
                        Label("History", systemImage: "clock.arrow.circlepath")
                    }
                    .tag(AppTab.history)
                }
                .tint(palette.primary)
            }

            // Global Undo / Status Toast Banner
            if let toast = state.toast {
                HStack(spacing: 12) {
                    Text(toast.text)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(palette.inverseOnSurface)
                        .lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 8)

                    if let actionLabel = toast.actionLabel {
                        Button(actionLabel) {
                            state.performToastAction()
                        }
                        .font(.subheadline)
                        .fontWeight(.bold)
                        .foregroundColor(palette.inversePrimary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(palette.inverseSurface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                .padding(.horizontal, 16)
                .padding(.bottom, state.settings.profileSet ? 60 : 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear {
            state.onSceneActive()
        }
        .onChange(of: scenePhase) { newPhase in
            switch newPhase {
            case .active:
                state.onSceneActive()
            case .background:
                state.onSceneBackground()
            default:
                // A glance at the notifications does not end a weigh-in.
                state.flush()
            }
        }
    }

    @ViewBuilder
    private func destinationView(for route: AppRoute) -> some View {
        switch route {
        case .settings:
            SettingsView(onNavigate: { next in navPath.append(next) })
        case .pair:
            ScalePairView(onOpenDiagnostics: { navPath.append(.diagnostics) })
        case .diagnostics:
            DiagnosticsView()
        case .privacy:
            PrivacyView()
        }
    }
}
