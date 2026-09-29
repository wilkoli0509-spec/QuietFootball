import SwiftUI
import FootballCore

@MainActor
struct MatchesView: View {
    let dependencies: AppDependencies
    var isActive = true
    @StateObject private var model = ResourceViewModel<[FootballMatch]>()
    @State private var selectedOffset = 0
    @State private var dayAnchor = Date()
    @State private var detailID: Int?
    @State private var leagueID: LeagueID?
    @Environment(\.scenePhase) private var scenePhase
    private var taskKey: String { "\(isActive)-\(selectedOffset)-\(scenePhase)-\(detailID ?? 0)-\(leagueID?.rawValue ?? 0)" }
    var body: some View {
        VStack(spacing: 0) {
            Picker("比赛日期", selection: $selectedOffset) {
                Text("昨天").tag(-1); Text("今天").tag(0); Text("明天").tag(1)
            }.pickerStyle(.segmented).padding(.horizontal).padding(.top, 8)
            MockNotice()
            List {
                if let message = model.errorMessage { ErrorRow(message: message) { Task { await reload() } } }
                if let matches = model.value, !matches.isEmpty {
                    ForEach(LeagueID.allCases) { league in
                        let group = matches.filter { $0.leagueID == league }
                        if !group.isEmpty {
                            Section {
                                ForEach(group) { match in
                                    Button { detailID = match.id } label: {
                                        MatchRow(match: match, localization: dependencies.localization)
                                            .foregroundStyle(.primary)
                                    }.buttonStyle(.plain)
                                    .accessibilityIdentifier("match-\(match.id)")
                                }
                            } header: {
                                Button { leagueID = league } label: {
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
                    Button(dependencies.localization.league(league)) { leagueID = league }
                }
            }
        }
        .navigationTitle("比赛")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $detailID) { MatchDetailView(id: $0, dependencies: dependencies, isActive: isActive) }
        .navigationDestination(item: $leagueID) { StandingsView(leagueID: $0, dependencies: dependencies) }
        .task(id: taskKey) {
            guard isActive, scenePhase == .active, detailID == nil, leagueID == nil else { return }
            await reload(clear: true)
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
        await model.load(clear: clear) { try await dependencies.provider.matches(in: interval, teamIDs: nil) }
    }
}
#Preview("比赛首页") { NavigationStack { MatchesView(dependencies: .preview()) } }
