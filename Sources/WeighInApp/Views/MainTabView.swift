import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct MainTabView: View {
    @EnvironmentObject var state: AppState
    @State private var selectedTab: Int = 0

    public init() {}

    public var body: some View {
        TabView(selection: $selectedTab) {
            HomeScreen()
                .tabItem {
                    Label("Home", systemImage: "scalemass.fill")
                }
                .tag(0)

            TrendsScreen()
                .tabItem {
                    Label("Trends", systemImage: "chart.xyaxis.line")
                }
                .tag(1)

            HistoryScreen()
                .tabItem {
                    Label("History", systemImage: "calendar")
                }
                .tag(2)

            ScalePairView()
                .tabItem {
                    Label("Scale", systemImage: "wave.3.right.circle.fill")
                }
                .tag(3)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
                .tag(4)
        }
        .tint(.blue)
    }
}
