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
                #if DEBUG
                .overlay(alignment: .bottomTrailing) {
                    if let gate = dependencies.uiScoreFixtureGate {
                        UIScoreFixtureControl(gate: gate)
                    }
                }
                #endif
        }
    }
}

#if DEBUG
private struct UIScoreFixtureControl: View {
    @ObservedObject var gate: UIScoreFixtureGate

    var body: some View {
        if !gate.isReleased {
            Button("继续测试") { gate.release() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("ui-release-initial-score-fixture")
                .padding()
        } else if gate.detailPending {
            Button("继续详情测试") { gate.releaseDetail() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("ui-release-detail-score-fixture")
                .padding()
        }
    }
}
#endif
