import SwiftUI
import FootballCore

enum FootballDestination: Hashable {
    case virtualMatch
    case match(Int)
    case matchSummary(FootballMatch)
    case standings(LeagueID)

    @MainActor @ViewBuilder
    func view(dependencies: AppDependencies, isActive: Bool = true) -> some View {
        switch self {
        case .virtualMatch: VirtualMatchView(localization: dependencies.localization)
        case let .match(id): MatchDetailView(id: id, dependencies: dependencies, isActive: isActive)
        case let .matchSummary(match):
            MatchDetailView(id: match.id, dependencies: dependencies, isActive: isActive, summary: match)
        case let .standings(league): StandingsView(leagueID: league, dependencies: dependencies)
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
    let dependencies: AppDependencies
    @Environment(\.horizontalSizeClass) private var width
    @State private var selectedTab = 0
    @State private var selection: FootballDestination?
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        Group {
            if width == .regular {
                NavigationSplitView(columnVisibility: $columns) {
                    VStack(spacing: 0) {
                        Picker("页面", selection: $selectedTab) {
                            Text("比赛").tag(0)
                            Text("关注").tag(1)
                            Text("更多").tag(2)
                        }
                        .pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 8)
                        .accessibilityIdentifier("sidebar-tabs")
                        switch selectedTab {
                        case 0: MatchesView(dependencies: dependencies, usesSidebarDates: true, select: { selection = $0 })
                        case 1: FollowingView(dependencies: dependencies, favorites: dependencies.favorites,
                                              select: { selection = $0 })
                        default: NavigationStack { MoreView(dependencies: dependencies, select: { selection = $0 }) }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationSplitViewColumnWidth(min: 300, ideal: 400, max: 440)
                } detail: {
                    if let selection {
                        selection.view(dependencies: dependencies).id(selection)
                    } else {
                        ContentUnavailableView("请选择左侧内容", systemImage: "sportscourt")
                    }
                }
                .navigationSplitViewStyle(.balanced)
                .onChange(of: selectedTab) { selection = nil }
            } else {
                TabView(selection: $selectedTab) {
                    NavigationStack {
                        MatchesView(dependencies: dependencies, isActive: selectedTab == 0)
                            .navigationDestination(for: FootballDestination.self) { $0.view(dependencies: dependencies, isActive: selectedTab == 0) }
                    }.tabItem { Label("比赛", systemImage: "sportscourt") }.tag(0)
                    NavigationStack {
                        FollowingView(dependencies: dependencies, favorites: dependencies.favorites, isActive: selectedTab == 1)
                            .navigationDestination(for: FootballDestination.self) { $0.view(dependencies: dependencies, isActive: selectedTab == 1) }
                    }.tabItem { Label("关注", systemImage: "star") }.tag(1)
                    NavigationStack {
                        MoreView(dependencies: dependencies)
                            .navigationDestination(for: FootballDestination.self) { $0.view(dependencies: dependencies) }
                    }
                        .tabItem { Label("更多", systemImage: "ellipsis") }.tag(2)
                }
            }
        }.tint(.blue)
    }
}
#Preview("浅色") { AppShell(dependencies: .preview()).preferredColorScheme(.light) }
#Preview("深色") { AppShell(dependencies: .preview()).preferredColorScheme(.dark) }
