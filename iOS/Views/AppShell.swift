import SwiftUI
import FootballCore

enum FootballDestination: Hashable {
    case virtualMatch
    case match(Int)
    case matchSummary(FootballMatch)

    @MainActor @ViewBuilder
    func view(dependencies: AppDependencies, isActive: Bool = true) -> some View {
        switch self {
        case .virtualMatch: VirtualMatchView(localization: dependencies.localization)
        case let .match(id): MatchDetailView(id: id, dependencies: dependencies, isActive: isActive)
        case let .matchSummary(match):
            MatchDetailView(id: match.id, dependencies: dependencies, isActive: isActive, summary: match)
        }
    }
}

// Compact width pushes onto its stack. Regular width keeps the list visible.
@MainActor
struct FootballLink<Label: View>: View {
    let destination: FootballDestination
    let select: ((FootballDestination?) -> Void)?
    @ViewBuilder let label: () -> Label

    var body: some View {
        if let select {
            Button { select(destination) } label: { label() }
        } else {
            NavigationLink(value: destination, label: label)
        }
    }
}

@MainActor
struct AppShell: View {
    private enum Page: Hashable { case scores, following, standings, more }

    let dependencies: AppDependencies
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.scenePhase) private var scenePhase
    @State private var portrait = false
    @State private var selectedTab: Page = .scores
    @State private var scorePath: [FootballDestination] = []
    @State private var followingPath: [FootballDestination] = []
    @State private var morePath: [FootballDestination] = []
    @State private var selectedOffset = 0
    @State private var filter: LeagueID?
    @State private var liveOnly = false
    @State private var room = false

    private var split: Bool { width == .regular && room }
    private var selection: FootballDestination? {
        get {
            switch selectedTab {
            case .scores: scorePath.last
            case .following: followingPath.last
            case .more: morePath.last
            case .standings: nil
            }
        }
        nonmutating set {
            let path = newValue.map { [$0] } ?? []
            switch selectedTab {
            case .scores: scorePath = path
            case .following: followingPath = path
            case .more: morePath = path
            case .standings: break
            }
        }
    }
    @State private var standingsLeague: LeagueID = .premierLeague
    @State private var columns = NavigationSplitViewVisibility.all

    private var tableLeagues: [LeagueID] { LeagueID.allCases.filter(\.hasStandings) }

    var body: some View {
        Group {
            if split && (portrait || UIDevice.current.userInterfaceIdiom == .phone) && selectedTab == .standings {
                VStack(spacing: 0) {
                    regularTabs
                        .background(QuietSky())
                    standings
                }
            } else if split {
                NavigationSplitView(columnVisibility: $columns) {
                    VStack(spacing: 0) {
                        regularTabs
                        switch selectedTab {
                        case .scores:
                            MatchesView(dependencies: dependencies, offset: $selectedOffset, filter: $filter, live: $liveOnly, usesSidebarDates: true, select: { selection = $0 })
                        case .following:
                            FollowingView(dependencies: dependencies, favorites: dependencies.favorites,
                                          select: { selection = $0 })
                        case .standings:
                            standingsSidebar
                        case .more:
                            NavigationStack { MoreView(dependencies: dependencies, select: { selection = $0 }) }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationSplitViewColumnWidth(min: 294, ideal: portrait ? 306 : 374, max: 440)
                } detail: {
                    if selectedTab == .standings {
                        standings
                    } else if let selection {
                        selection.view(dependencies: dependencies).id(selection)
                    } else {
                        ContentUnavailableView("选择一场比赛", systemImage: "soccerball", description: Text("在这里查看事件、阵容和统计"))
                    }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                TabView(selection: $selectedTab) {
                    NavigationStack(path: $scorePath) {
                        MatchesView(dependencies: dependencies, offset: $selectedOffset, filter: $filter, live: $liveOnly, isActive: selectedTab == .scores)
                            .navigationDestination(for: FootballDestination.self) {
                                $0.view(dependencies: dependencies, isActive: selectedTab == .scores)
                            }
                    }.tabItem { Label("比分", systemImage: "sportscourt") }.tag(Page.scores)
                    NavigationStack(path: $followingPath) {
                        FollowingView(dependencies: dependencies, favorites: dependencies.favorites,
                                      isActive: selectedTab == .following)
                            .navigationDestination(for: FootballDestination.self) {
                                $0.view(dependencies: dependencies, isActive: selectedTab == .following)
                            }
                    }.tabItem { Label("关注球队", systemImage: "star") }.tag(Page.following)
                    NavigationStack {
                        standings
                    }.tabItem { Label("积分榜", systemImage: "list.number") }.tag(Page.standings)
                    NavigationStack(path: $morePath) {
                        MoreView(dependencies: dependencies)
                            .navigationDestination(for: FootballDestination.self) { $0.view(dependencies: dependencies) }
                    }.tabItem { Label("更多", systemImage: "ellipsis") }.tag(Page.more)
                }
            }
        }
        .onGeometryChange(for: Bool.self, of: { $0.size.height > $0.size.width }) { portrait = $0 }
        .onGeometryChange(for: Bool.self, of: { $0.size.width >= 640 }) { room = $0 }
        .background(QuietSky().ignoresSafeArea())
        .tint(QuietStyle.accent)
        .task {
            await Task.detached(priority: .utility) { FootballEntityLocalization.preparePlayerNames() }.value
        }
        .task(id: scenePhase) {
            guard scenePhase == .active, !dependencies.isDemo,
                  !ProcessInfo.processInfo.arguments.contains("--ui-testing") else { return }
            while !Task.isCancelled {
                let leagues = [standingsLeague] + tableLeagues.filter { $0 != standingsLeague }
                for league in leagues where !league.isChinaCompetition || dependencies.hasChinaFeed {
                    do { try await Task.sleep(for: .seconds(12)) } catch { return }
                    guard !Task.isCancelled, !dependencies.isDemo else { return }
                    // Keep background league refreshes out of the pre-match request window.
                    while selection != nil {
                        do { try await Task.sleep(for: .seconds(12)) } catch { return }
                        guard !Task.isCancelled, !dependencies.isDemo else { return }
                    }
                    _ = try? await dependencies.standingsCache.refresh(league, provider: dependencies.provider)
                }
                do { try await Task.sleep(for: .seconds(4 * 3600)) } catch { return }
            }
        }
    }

    private var regularTabs: some View {
        Picker("页面", selection: $selectedTab) {
            Text("比分").tag(Page.scores)
            Text("关注球队").tag(Page.following)
            Text("积分榜").tag(Page.standings)
            Text("更多").tag(Page.more)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 620)
        .padding(.horizontal).padding(.vertical, 8)
        .accessibilityIdentifier("sidebar-tabs")
    }

    private var standings: some View {
        StandingsView(leagueID: standingsLeague, dependencies: dependencies,
                      leaguePicker: split && !portrait && UIDevice.current.userInterfaceIdiom != .phone ? nil : { AnyView(standingsMenu) })
            .id(standingsLeague)
    }

    private var standingsSidebar: some View {
        List {
            Section("选择赛事") {
                ForEach(tableLeagues) { league in
                    Button {
                        standingsLeague = league
                    } label: {
                        HStack {
                            Text(dependencies.localization.league(league))
                                .foregroundStyle(.primary)
                            Spacer()
                            if standingsLeague == league {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(standingsLeague == league ? .isSelected : [])
                    .accessibilityIdentifier("standings-league-\(league.rawValue)")
                }
            }
        }
        .listStyle(.sidebar)
    }

    private var standingsMenu: some View {
        Menu {
            ForEach(tableLeagues) { league in
                Button {
                    standingsLeague = league
                } label: {
                    if league == standingsLeague {
                        Label(dependencies.localization.league(league), systemImage: "checkmark")
                    } else {
                        Text(dependencies.localization.league(league))
                    }
                }
                .accessibilityIdentifier("standings-league-\(league.rawValue)")
            }
        } label: {
            Label("切换联赛", systemImage: "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(QuietStyle.accent)
                .padding(.horizontal, 10).frame(minHeight: 39)
                .quietSurface(22)
        }
        .tint(QuietStyle.accent)
        .accessibilityLabel("选择积分榜赛事")
        .accessibilityValue(dependencies.localization.league(standingsLeague))
        .accessibilityIdentifier("standings-league-picker")
    }
}
#Preview("浅色") { AppShell(dependencies: .preview()).preferredColorScheme(.light) }
#Preview("深色") { AppShell(dependencies: .preview()).preferredColorScheme(.dark) }
