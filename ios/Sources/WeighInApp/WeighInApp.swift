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
            MainTabView()
                .environmentObject(appState)
        }
    }
}
