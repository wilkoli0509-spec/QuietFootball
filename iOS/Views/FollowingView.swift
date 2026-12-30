import Foundation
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
    @State private var lastQuery: FollowingQuery?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    private var taskKey: String { "\(isActive)-\(isVisible)-\(favorites.teamIDs.sorted())-\(scenePhase)-\(showTeams)" }
    private var matchesCacheKey: String { dependencies.hasChinaFeed ? "matches-china" : "matches-europe" }

    var body: some View {
        let now = Date()
        let window = FootballCalendar.followingWindow(relativeTo: now)
        let candidates = model.value?.filter { match in
            Self.belongs(match, to: favorites.teamIDs, in: window)
        }
        let visible = candidates?.filter { !ScoreRefreshPolicy.needsResultRefresh($0, now: now) } ?? []
        let waiting = !favorites.teamIDs.isEmpty && visible.isEmpty && model.errorMessage == nil &&
            (model.isLoading || model.value == nil || lastQuery != FollowingQuery(ids: favorites.teamIDs, window: window))
        VStack(spacing: 0) {
            QuietMasthead {
                Button { showTeams = true } label: {
                    Label("管理球队", systemImage: "star.circle").font(.subheadline.weight(.medium))
                }.frame(minHeight: 44)
            }
            if dependencies.isDemo { MockNotice() }
            ScrollView {
                VStack(spacing: 12) {
                    if !favorites.teamIDs.isEmpty {
                        Button { showTeams = true } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "star.fill").foregroundStyle(Color.accentColor)
                                Text("已关注 \(favorites.teamIDs.count) 支球队").font(.subheadline.weight(.semibold))
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(12)
                            .background(.background, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("已关注 \(favorites.teamIDs.count) 支球队")
                        .accessibilityHint("管理球队")
                        .accessibilityIdentifier("following-manage-local")
                    }
                    if !favorites.teamIDs.isEmpty, let message = model.errorMessage {
                        ErrorRow(message: message) { Task { await reload(refresh: true) } }
                    }
                    if favorites.teamIDs.isEmpty {
                        ContentUnavailableView {
                            Label("关注你的球队", systemImage: "star")
                        } description: { Text("收藏保存在本机，随时查看球队近期比赛") }
                        actions: { Button("选择球队") { showTeams = true } }
                    } else if !visible.isEmpty {
                        HStack {
                            Text("近 7 天及未来 7 天").font(.subheadline.weight(.semibold))
                            Spacer(minLength: 4)
                            if model.isLoading { ScoreUpdateBadge(title: "更新中") }
                        }
                        LazyVStack(spacing: 0) {
                            ForEach(visible) { match in
                                if match.id != visible.first?.id { Divider().padding(.horizontal, 12) }
                                FootballLink(destination: .matchSummary(match), select: select) {
                                    MatchRow(match: match, localization: dependencies.localization, showDate: true)
                                        .foregroundStyle(.primary)
                                }.buttonStyle(.plain)
                                .accessibilityIdentifier("following-match-\(match.id)")
                            }
                        }.padding(.horizontal, 10)
                        .background(.background, in: RoundedRectangle(cornerRadius: 14))
                    } else if waiting {
                        ScoreLoadingCard(title: "正在加载关注赛程", showsLeague: false)
                    } else if candidates?.isEmpty == false {
                        ContentUnavailableView("赛果待更新", systemImage: "clock",
                                               description: Text("数据源尚未更新这些比赛的赛果"))
                    } else if model.value != nil, model.errorMessage == nil {
                        ContentUnavailableView("近期暂无比赛", systemImage: "sportscourt",
                                               description: Text("已收藏球队在这段时间没有比赛"))
                    }
                }.padding().animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: waiting)
            }.quietEntrance().refreshable { await reload(refresh: true) }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .background(QuietSky().ignoresSafeArea())
        .sheet(isPresented: $showTeams) {
            NavigationStack { TeamSelectionView(dependencies: dependencies, favorites: favorites) }
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .task(id: taskKey) {
            guard isActive, isVisible, scenePhase == .active, !showTeams else { return }
            await reload()
            guard !dependencies.isDemo else { return }
            while !Task.isCancelled && !favorites.teamIDs.isEmpty {
                let now = Date()
                let live = model.value?.contains { $0.status.isLive &&
                    !ScoreRefreshPolicy.needsResultRefresh($0, now: now) } ?? false
                do { try await Task.sleep(for: .seconds(live ? 60 : 300)) } catch { return }
                await reload()
            }
        }
    }

    private static func belongs(_ match: FootballMatch, to ids: Set<Int>, in window: DateInterval) -> Bool {
        match.kickoff >= window.start && match.kickoff < window.end &&
        (ids.contains(match.home.id) || ids.contains(match.away.id))
    }

    private func reload(refresh: Bool = false) async {
        guard !Task.isCancelled else { return }
        let ids = favorites.teamIDs
        guard !ids.isEmpty else {
            if lastQuery != nil {
                lastQuery = nil
                await model.load(clear: true) { [] }
            }
            return
        }
        let window = FootballCalendar.followingWindow(relativeTo: Date())
        let query = FollowingQuery(ids: ids, window: window)
        // Keep visible rows through foreground transitions. They are filtered by
        // the current IDs/date in body even before this task can resume.
        let canKeepRows = model.value?.contains(where: { Self.belongs($0, to: ids, in: window) }) ?? false
        let clear = lastQuery != query && !canKeepRows
        lastQuery = query
        let cache = dependencies.followingCache
        let cacheKey = matchesCacheKey
        let provider = dependencies.provider
        let readSnapshot: (() async -> [FootballMatch]?)?
        if let cache, clear || model.value == nil {
            readSnapshot = {
                let now = Date()
                if let snapshot = await cache.read(FollowingMatches.self, key: cacheKey,
                                                   maxAge: 24 * 3600) {
                    let rows = snapshot.matches.filter { Self.belongs($0, to: ids, in: window) &&
                        !ScoreRefreshPolicy.needsResultRefresh($0, now: now) }
                    if !rows.isEmpty { return rows }
                }
                // Reuse the Matches tab's real local cache for a new favorite or before
                // Following has ever been opened. A partial snapshot never proves an empty schedule.
                var rows: [FootballMatch] = []
                for offset in [-1, 0, 1] {
                    let day = FootballCalendar.day(offset: offset, relativeTo: now)
                    if let cached = await provider.cachedMatches(on: day) {
                        rows += cached.filter { Self.belongs($0, to: ids, in: window) &&
                            !ScoreRefreshPolicy.needsResultRefresh($0, now: now) }
                    }
                }
                var seen = Set<Int>()
                return rows.isEmpty ? nil : rows.sorted { ($0.kickoff, $0.id) < ($1.kickoff, $1.id) }
                    .filter { seen.insert($0.id).inserted }
            }
        } else { readSnapshot = nil }
        let requestedAt = Date()
        await model.load(clear: clear, cached: readSnapshot, retryAfter: .seconds(12)) {
            let rows: [FootballMatch]
            if refresh { rows = try await provider.refreshMatches(in: window, teamIDs: ids) }
            else { rows = try await provider.matches(in: window, teamIDs: ids) }
            try Task.checkCancellation()
            if let cache {
                let savedAt = Date()
                let keep = rows.filter { !ScoreRefreshPolicy.needsResultRefresh($0, now: savedAt) }
                // Unresolved-only responses are not confirmed empty snapshots.
                if !keep.isEmpty || rows.isEmpty {
                    let snapshot = FollowingMatches(ids: ids, matches: keep)
                    await cache.write(snapshot, key: cacheKey, at: requestedAt)
                }
            }
            return rows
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
                if model.isLoading { ScoreUpdateBadge(title: "正在更新球队名单") }
                let filtered = dependencies.localization.filterTeams(teams, matching: query)
                if teams.isEmpty {
                    ContentUnavailableView("暂无球队名单", systemImage: "person.3",
                                           description: Text("稍后再试"))
                    Button("重新加载名单") { Task { await reload() } }
                } else if filtered.isEmpty { ContentUnavailableView.search(text: query) }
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
            } else if model.isLoading || model.errorMessage == nil { ProgressView("加载球队") }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜队名、简称或拼音")
        .navigationTitle("管理球队").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        .task { await reload() }
    }
    private func reload() async {
        let cache = dependencies.followingCache
        let provider = dependencies.provider
        let cacheKey = dependencies.hasChinaFeed ? "teams-china" : "teams-europe"
        let cached: (() async -> [Team]?)?
        if let cache, model.value == nil {
            cached = {
                if let directory = await cache.read([Team].self, key: cacheKey,
                                                    maxAge: 7 * 86_400), !directory.isEmpty {
                    return directory
                }
                if let teams = await provider.cachedTeams(), !teams.isEmpty { return teams }
                // The matches tab may be warm before the user ever opens the directory.
                var known = Set<Int>()
                var clubs: [Team] = []
                let now = Date()
                for offset in [0, -1, 1] {
                    let day = FootballCalendar.day(offset: offset, relativeTo: now)
                    for match in await provider.cachedMatches(on: day) ?? [] {
                        for team in [match.home, match.away] where known.insert(team.id).inserted {
                            clubs.append(team)
                        }
                    }
                }
                return clubs.isEmpty ? nil : clubs
            }
        } else { cached = nil }
        let requestedAt = Date()
        await model.load(cached: cached, retryAfter: .seconds(12)) {
            let teams = try await provider.teams()
            try Task.checkCancellation()
            if let cache, !teams.isEmpty {
                await cache.write(teams, key: cacheKey, at: requestedAt)
            }
            return teams
        }
    }
}
private struct FollowingQuery: Equatable {
    let ids: Set<Int>
    let window: DateInterval
}

private struct FollowingMatches: Codable, Sendable {
    let ids: Set<Int>
    let matches: [FootballMatch]
}

actor FollowingDiskCache {
    static let shared = FollowingDiskCache()

    private struct Snapshot<Value: Codable & Sendable>: Codable, Sendable {
        let savedAt: Date
        let value: Value
    }

    private let root: URL?
    init(directory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        .first?.appendingPathComponent("quietfootball-following-v1", isDirectory: true)) {
        root = directory
    }
    private var memory: [String: Data] = [:]
    private var writeTimes: [String: Date] = [:]

    func read<Value: Codable & Sendable>(_ type: Value.Type, key: String, maxAge: TimeInterval) -> Value? {
        let file = root?.appendingPathComponent(key)
        guard let data = memory[key] ?? file.flatMap({ try? Data(contentsOf: $0) }),
              let snapshot = try? JSONDecoder().decode(Snapshot<Value>.self, from: data),
              Date().timeIntervalSince(snapshot.savedAt) <= maxAge else { return nil }
        memory[key] = data
        writeTimes[key] = snapshot.savedAt
        return snapshot.value
    }

    func write<Value: Codable & Sendable>(_ value: Value, key: String, at date: Date) {
        guard writeTimes[key].map({ $0 <= date }) ?? true,
              let data = try? JSONEncoder().encode(Snapshot(savedAt: date, value: value)) else { return }
        memory[key] = data
        writeTimes[key] = date
        guard let root else { return }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? data.write(to: root.appendingPathComponent(key), options: .atomic)
    }
}

#Preview("关注") { NavigationStack { FollowingView(dependencies: .preview(), favorites: AppDependencies.preview().favorites) } }
