import SwiftUI
import FootballCore

@MainActor
struct MatchesView: View {
    let dependencies: AppDependencies
    var isActive = true
    @StateObject private var model = ResourceViewModel<[FootballMatch]>()
    @State private var selectedOffset = 0
    @State private var dayAnchor = Date()
    @State private var isVisible = true
    @Environment(\.scenePhase) private var scenePhase
    private var taskKey: String { "\(isActive)-\(isVisible)-\(selectedOffset)-\(scenePhase)" }
    var body: some View {
        VStack(spacing: 0) {
            Picker("比赛日期", selection: $selectedOffset) {
                Text("昨天").tag(-1); Text("今天").tag(0); Text("明天").tag(1)
            }.pickerStyle(.segmented).padding(.horizontal).padding(.top, 8)
            if dependencies.isDemo { MockNotice() }
            List {
                if let message = model.errorMessage { ErrorRow(message: message) { Task { await reload() } } }
                if let matches = model.value, !matches.isEmpty {
                    ForEach(LeagueID.allCases) { league in
                        let group = matches.filter { $0.leagueID == league }
                        if !group.isEmpty {
                            Section {
                                ForEach(group) { match in
                                    NavigationLink(value: match.id) {
                                        MatchRow(match: match, localization: dependencies.localization)
                                            .foregroundStyle(.primary)
                                    }.buttonStyle(.plain)
                                    .accessibilityIdentifier("match-\(match.id)")
                                }
                            } header: {
                                NavigationLink(value: league) {
                                    HStack {
                                        Text(dependencies.localization.league(league)); Spacer()
                                        Text("积分榜"); Image(systemName: "chevron.right")
                                    }
                                }.accessibilityLabel("\(dependencies.localization.league(league))积分榜")
                            }
                        }
                    }
                } else {
                    LoadingOrEmpty(loading: model.isLoading, title: "暂无比赛", message: "所选日期暂无五大联赛比赛")
                }
            }.listStyle(.insetGrouped).refreshable { await reload() }
        }
        .toolbar {
            Menu("积分榜") {
                ForEach(LeagueID.allCases) { league in
                    NavigationLink(dependencies.localization.league(league), value: league)
                }
            }
        }
        .navigationTitle("比赛")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: Int.self) { MatchDetailView(id: $0, dependencies: dependencies, isActive: isActive) }
        .navigationDestination(for: LeagueID.self) { StandingsView(leagueID: $0, dependencies: dependencies) }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .task(id: taskKey) {
            guard isActive, isVisible, scenePhase == .active else { return }
            await reload(clear: true)
            guard dependencies.isDemo else { return }
            while !Task.isCancelled {
                let live = model.value?.contains { $0.status.isLive } ?? false
                do { try await Task.sleep(for: .seconds(live ? 45 : 300)) } catch { return }
                await reload()
            }
        }
    }
    private func reload(clear: Bool = false) async {
        dayAnchor = Date()
        let interval = FootballCalendar.day(offset: selectedOffset, relativeTo: dayAnchor)
        await model.load(clear: clear) { try await dependencies.read { try await $0.matches(in: interval, teamIDs: nil) } }
    }
}
#Preview("比赛首页") { NavigationStack { MatchesView(dependencies: .preview()) } }
