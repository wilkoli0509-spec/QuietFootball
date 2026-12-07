import SwiftUI
import FootballCore

@MainActor
struct MatchDetailView: View {
    let id: Int
    let dependencies: AppDependencies
    var isActive = true
    var summary: FootballMatch? = nil
    @StateObject private var model = ResourceViewModel<MatchDetail>()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        let detail = model.value.flatMap { resultIsSafe($0.match) ? $0 : nil }
        let waiting = detail == nil && model.errorMessage == nil && (model.isLoading || model.value == nil)
        PlayerProfileHost(localization: dependencies.localization, provider: dependencies.isDemo ? nil : dependencies.provider,
                          isDemo: dependencies.isDemo) { openPlayer in
            List {
                if dependencies.isDemo { MockNotice().listRowInsets(EdgeInsets()) }
                if let match = displayedMatch {
                    MatchDetailHeader(match: match, venue: model.value?.venue, localization: dependencies.localization,
                                      showResult: resultIsSafe(match))
                }
                if let message = model.errorMessage { ErrorRow(message: message) { Task { await reload() } } }
                if let detail {
                    MatchDetailSections(detail: detail, localization: dependencies.localization,
                                        showsHeader: false, openPlayer: openPlayer)
                } else if model.errorMessage == nil {
                    if waiting {
                        ScoreLoadingCard(title: "正在加载比赛详情", showsLeague: false, rows: 2)
                            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    } else {
                        ErrorRow(message: "比赛详情暂未核实") { Task { await reload() } }
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: waiting)
        }
        .toolbar {
            if detail != nil && model.isLoading {
                ToolbarItem(placement: .primaryAction) { ScoreUpdateBadge(title: "更新中") }
            }
        }
        .navigationTitle("比赛详情").navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task(id: "\(id)-\(scenePhase)-\(isActive)") {
            guard isActive, scenePhase == .active else { return }
            await reload()
            guard !dependencies.isDemo else { return }
            while !Task.isCancelled {
                let match = displayedMatch
                if let match, !resultIsSafe(match) { return }
                guard let delay = ScoreRefreshPolicy.detailInterval(status: match?.status, kickoff: match?.kickoff, now: Date()) else { return }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard !Task.isCancelled else { return }
                await reload()
            }
        }
    }
    private var displayedMatch: FootballMatch? {
        let seed = summary.flatMap { $0.id == id ? $0 : nil }
        guard let loaded = model.value?.match else { return seed }
        guard let seed else { return loaded }
        let seedSafe = resultIsSafe(seed)
        let loadedSafe = resultIsSafe(loaded)
        if seedSafe != loadedSafe { return seedSafe ? seed : loaded }
        if seed.status == .finished && loaded.status != .finished { return seed }
        if loaded.status == .finished && seed.status != .finished { return loaded }
        return seed.updatedAt > loaded.updatedAt ? seed : loaded
    }

    private func resultIsSafe(_ match: FootballMatch) -> Bool {
        dependencies.isDemo || !ScoreRefreshPolicy.needsResultRefresh(match, now: Date())
    }

    private func reload() async {
        let provider = dependencies.provider
        let readCache: (() async -> MatchDetail?)?
        if model.value == nil { readCache = { await provider.cachedMatchDetail(id: id) } }
        else { readCache = nil }
        await model.load(cached: readCache) { try await provider.refreshMatchDetail(id: id) }
    }
}
#Preview("比赛详情") { NavigationStack { MatchDetailView(id: 2010, dependencies: .preview()) } }
