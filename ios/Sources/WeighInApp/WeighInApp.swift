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
                    .environmentObject(appState.scaleManager)
                    .alert(appState.problem?.title ?? "", isPresented: Binding(get: { appState.problem != nil }, set: { if !$0 { appState.problem = nil } }), presenting: appState.problem) { _ in
                        Button("OK", role: .cancel) {}
                    } message: { problem in
                        Text(problem.message)
                    }
            }
        }
    }
}
