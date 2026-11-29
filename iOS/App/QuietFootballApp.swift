import SwiftUI

@main
@MainActor
struct QuietFootballApp: App {
    @StateObject private var dependencies = AppDependencies.runtime()
    private var testColorScheme: ColorScheme? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-dark") { return .dark }
        if ProcessInfo.processInfo.arguments.contains("--ui-light") { return .light }
        #endif
        return nil
    }
    var body: some Scene {
        WindowGroup {
            AppShell(dependencies: dependencies)
                .id(dependencies.isDemo)
                .preferredColorScheme(testColorScheme)
                .environment(\.locale, Locale(identifier: "zh_Hans_CN"))
        }
    }
}
