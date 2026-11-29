import SwiftUI

@MainActor
struct AppShell: View {
    let dependencies: AppDependencies
    @State private var selectedTab = 0
    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack { MatchesView(dependencies: dependencies, isActive: selectedTab == 0) }
                .tabItem { Label("比赛", systemImage: "sportscourt") }.tag(0)
            NavigationStack { FollowingView(dependencies: dependencies, favorites: dependencies.favorites, isActive: selectedTab == 1) }
                .tabItem { Label("关注", systemImage: "star") }.tag(1)
            NavigationStack { MoreView(isDemo: dependencies.isDemo) }
                .tabItem { Label("更多", systemImage: "ellipsis") }.tag(2)
        }.tint(.blue)
    }
}
#Preview("浅色") { AppShell(dependencies: .preview()).preferredColorScheme(.light) }
#Preview("深色") { AppShell(dependencies: .preview()).preferredColorScheme(.dark) }
