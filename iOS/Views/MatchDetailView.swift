import SwiftUI
import FootballCore

@MainActor
struct MatchDetailView: View {
    let id: Int
    let dependencies: AppDependencies
    var isActive = true
    var summary: FootballMatch? = nil
    @State private var selectedPanel: DetailPanel = .events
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
                    FollowMatchTeams(home: match.home, away: match.away, favorites: dependencies.favorites,
                                     localization: dependencies.localization)
                }
                if let message = model.errorMessage { ErrorRow(message: message) { Task { await reload() } } }
                if let detail {
                    detailBody(detail, openPlayer: openPlayer)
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
    @ViewBuilder
    private func detailBody(_ detail: MatchDetail, openPlayer: @escaping (Player, Team) -> Void) -> some View {
        let panels = DetailPanel.available(for: detail)
        let selected = panels.contains(selectedPanel) ? selectedPanel : panels.first
        if panels.count > 1, let selected {
            Picker("比赛详情栏目", selection: Binding(get: { selected }, set: { selectedPanel = $0 })) {
                ForEach(panels, id: \.self) { panel in
                    Text(panel == .events ? "赛况" : panel.rawValue).tag(panel)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("real-match-panels")
            .listRowBackground(Color.clear)
        }
        if selected == .events {
            KeyMatchEvents(detail: detail, localization: dependencies.localization)
        }
        if let selected {
            MatchDetailSections(detail: detail, localization: dependencies.localization,
                                visiblePanel: selected, showsHeader: false, openPlayer: openPlayer)
        } else if model.errorMessage == nil {
            Text(detail.match.status == .scheduled ? "有阵容或赛况后会显示在这里" : "数据源暂未提供本场的事件、阵容或统计")
                .font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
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


// Match details use the same persistent team list as the Following tab.
// Keep controls outside the scoreboard's combined accessibility element.
@MainActor
private struct FollowMatchTeams: View {
    let home: Team
    let away: Team
    @ObservedObject var favorites: FavoritesStore
    let localization: FootballEntityLocalization

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                followButton(home)
                followButton(away)
            }
            VStack(spacing: 6) {
                followButton(home)
                followButton(away)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowBackground(Color.clear)
    }

    private func followButton(_ team: Team) -> some View {
        let name = localization.team(team.name)
        let followed = favorites.teamIDs.contains(team.id)
        return Button {
            favorites.toggle(team.id)
        } label: {
            Label(followed ? "已关注\(name)" : "关注\(name)",
                  systemImage: followed ? "star.fill" : "star")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 8)
                .foregroundStyle(followed ? Color.accentColor : Color.primary)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("关注\(name)")
        .accessibilityValue(followed ? "已关注" : "未关注")
        .accessibilityAddTraits(followed ? .isSelected : [])
        .accessibilityIdentifier("detail-follow-team-\(team.id)")
    }
}

@MainActor
private struct KeyMatchEvents: View {
    let detail: MatchDetail
    let localization: FootballEntityLocalization

    private var incidents: [MatchEvent] {
        detail.events
            .filter { ($0.kind == .goal || $0.kind == .redCard) &&
                ($0.teamID == detail.match.home.id || $0.teamID == detail.match.away.id) }
            .sorted { ($0.minute, $0.addedMinute ?? 0, $0.id) < ($1.minute, $1.addedMinute ?? 0, $1.id) }
    }

    var body: some View {
        let events = incidents
        if !events.isEmpty {
            Section("进球与红牌") {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 14) {
                        side(detail.match.home, incidents: events)
                        Divider()
                        side(detail.match.away, incidents: events)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        side(detail.match.home, incidents: events)
                        Divider()
                        side(detail.match.away, incidents: events)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityIdentifier("key-match-events")
            }
        }
    }

    private func side(_ team: Team, incidents: [MatchEvent]) -> some View {
        let events = incidents.filter { $0.teamID == team.id }
        return VStack(alignment: .leading, spacing: 8) {
            Text(localization.team(team.name)).font(.subheadline.weight(.semibold))
            if events.isEmpty {
                Text("暂无记录").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(events) { event in
                let minute = "\(event.minute)" + (event.addedMinute.map { "+\($0)" } ?? "") + "′"
                let name = event.player.map { localization.player($0) } ?? "球员待确认"
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: event.kind == .goal ? "soccerball" : "rectangle.portrait.fill")
                        .foregroundStyle(event.kind == .redCard ? Color.red : .secondary)
                        .accessibilityHidden(true)
                    Text(minute).monospacedDigit().fixedSize()
                    Text(name).fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(localization.event(event.kind))，\(minute)，\(name)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
