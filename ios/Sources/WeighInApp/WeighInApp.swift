import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

@main
public struct WeighInApp: App {
    @StateObject private var appState = AppState()

    public init() {}

    public var body: some Scene {
        WindowGroup {
            WeighInTheme(mode: appState.settings.themeMode) {
                MainTabView()
                    .environmentObject(appState)
            }
        }
    }
}
