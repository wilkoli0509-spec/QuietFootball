import SwiftUI
import FootballCore

@MainActor
struct FollowingView: View {
    let dependencies: AppDependencies
    @ObservedObject var favorites: FavoritesStore
    var isActive = true
    var select: ((FootballDestination?) -> Void)? = nil
    @StateObject private var model = ResourceViewModel<[FootballMatch]>()
    @State private var showTeams = false
    @State private var isVisible = true
    @Environment(\.scenePhase) private var scenePhase
    private var taskKey: String { "\(isActive)-\(isVisible)-\(favorites.teamIDs.sorted())-\(scenePhase)-\(showTeams)" }
    var body: some View {
        VStack(spacing: 0) {
            if dependencies.isDemo { MockNotice() }
            ScrollView {
                VStack(spacing: 12) {
                    if let message = model.errorMessage { ErrorRow(message: message) { Task { await reload() } } }
                    if favorites.teamIDs.isEmpty {
                        ContentUnavailableView {
                            Label("关注你的球队", systemImage: "star")
                        } description: { Text("收藏保存在本机，随时查看球队近期比赛") }
                        actions: { Button("选择球队") { showTeams = true } }
                    } else if let matches = model.value, !matches.isEmpty {
                        Text("近 7 天及未来 7 天").font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        LazyVStack(spacing: 0) {
                            ForEach(matches) { match in
                                if match.id != matches.first?.id { Divider().padding(.horizontal, 12) }
                                FootballLink(destination: .match(match.id), select: select) {
                                    MatchRow(match: match, localization: dependencies.localization, showDate: true)
                                        .foregroundStyle(.primary)
                                }.buttonStyle(.plain)
                            }
                        }.padding(.horizontal, 10)
                        .background(.background, in: RoundedRectangle(cornerRadius: 14))
                    } else {
                        LoadingOrEmpty(loading: model.isLoading, title: "近期暂无比赛", message: "已收藏球队在这段时间没有比赛")
                    }
                }.padding()
            }.background(Color(uiColor: .systemGroupedBackground)).refreshable { await reload() }
        }
        .navigationTitle("关注").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("管理球队") { showTeams = true } }
        .sheet(isPresented: $showTeams) {
            NavigationStack { TeamSelectionView(dependencies: dependencies, favorites: favorites) }
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .task(id: taskKey) {
            guard isActive, isVisible, scenePhase == .active, !showTeams else { return }
            await reload(clear: true)
            guard dependencies.isDemo else { return }
            while !Task.isCancelled && !favorites.teamIDs.isEmpty {
                let live = model.value?.contains { $0.status.isLive } ?? false
                do { try await Task.sleep(for: .seconds(live ? 45 : 300)) } catch { return }
                await reload()
            }
        }
    }
    private func reload(clear: Bool = false) async {
        let ids = favorites.teamIDs
        await model.load(clear: clear) {
            guard !ids.isEmpty else { return [] }
            return try await dependencies.read { try await $0.matches(in: FootballCalendar.followingWindow(relativeTo: Date()), teamIDs: ids) }
        }
    }
}
@MainActor
struct TeamSelectionView: View {
    let dependencies: AppDependencies
    @ObservedObject var favorites: FavoritesStore
    @StateObject private var model = ResourceViewModel<[Team]>()
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            if let message = model.errorMessage { ErrorRow(message: message) { Task { await reload() } } }
            if let teams = model.value {
                let filtered = dependencies.localization.filterTeams(teams, matching: query)
                if filtered.isEmpty { ContentUnavailableView.search(text: query) }
                ForEach(LeagueID.allCases) { league in
                    let group = filtered.filter { $0.leagueID == league }
                    if !group.isEmpty {
                        Section(dependencies.localization.league(league)) {
                            ForEach(group) { team in
                                Button { favorites.toggle(team.id) } label: {
                                    HStack {
                                        TeamCrest(team: team)
                                        Text(dependencies.localization.team(team.name)).foregroundStyle(.primary)
                                        Spacer()
                                        Image(systemName: favorites.teamIDs.contains(team.id) ? "star.fill" : "star")
                                    }
                                }.accessibilityValue(favorites.teamIDs.contains(team.id) ? "已关注" : "未关注")
                                .accessibilityIdentifier("favorite-team-\(team.id)")
                            }
                        }
                    }
                }
            } else if model.isLoading { ProgressView("加载球队") }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索中文或英文队名")
        .navigationTitle("管理球队").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        .task { await reload() }
    }
    private func reload() async { await model.load { try await dependencies.read { try await $0.teams() } } }
}
#Preview("关注") { NavigationStack { FollowingView(dependencies: .preview(), favorites: AppDependencies.preview().favorites) } }
