import SwiftUI
import FootballCore

@MainActor
struct MatchDetailView: View {
    let id: Int
    let dependencies: AppDependencies
    var isActive = true
    @StateObject private var model = ResourceViewModel<MatchDetail>()
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        PlayerProfileHost(localization: dependencies.localization, provider: dependencies.isDemo ? nil : dependencies.provider,
                          isDemo: dependencies.isDemo) { openPlayer in
            List {
                if dependencies.isDemo { MockNotice().listRowInsets(EdgeInsets()) }
                if let message = model.errorMessage { ErrorRow(message: message) { Task { await reload() } } }
                if let detail = model.value {
                    MatchDetailSections(detail: detail, localization: dependencies.localization, openPlayer: openPlayer)
                } else { LoadingOrEmpty(loading: model.isLoading, title: "暂无比赛详情", message: "请重试") }
            }
        }
        .navigationTitle("比赛详情").navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task(id: "\(id)-\(scenePhase)-\(isActive)") {
            guard isActive, scenePhase == .active else { return }
            await reload()
            guard !dependencies.isDemo else { return }
            while !Task.isCancelled {
                let match = model.value?.match
                guard let delay = ScoreRefreshPolicy.detailInterval(status: match?.status, kickoff: match?.kickoff, now: Date()) else { return }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard !Task.isCancelled else { return }
                await reload()
            }
        }
    }
    private func reload() async {
        let provider = dependencies.provider
        await model.load { try await provider.refreshMatchDetail(id: id) }
    }
}
#Preview("比赛详情") { NavigationStack { MatchDetailView(id: 2010, dependencies: .preview()) } }
