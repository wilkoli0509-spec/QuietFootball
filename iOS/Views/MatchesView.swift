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
            dateTabs
            Divider()
            ScrollView {
                LazyVStack(spacing: 12) {
                    if dependencies.isDemo { MockNotice() }
                    if let message = model.errorMessage {
                        ErrorRow(message: message) { Task { await reload() } }
                    }
                    if let matches = model.value, !matches.isEmpty {
                        ForEach(LeagueID.allCases) { league in
                            let group = matches.filter { $0.leagueID == league }
                            if !group.isEmpty { leagueCard(league, matches: group) }
                        }
                    } else {
                        LoadingOrEmpty(loading: model.isLoading, title: "暂无比赛", message: "所选日期暂无五大联赛比赛")
                    }
                }.padding(.horizontal, 12).padding(.vertical, 14)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .refreshable { await reload() }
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
    private var dateTabs: some View {
        HStack(spacing: 0) {
            ForEach(-1...1, id: \.self) { offset in
                let title = ["昨天", "今天", "明天"][offset + 1]
                let date = FootballTime.day(FootballCalendar.day(offset: offset, relativeTo: dayAnchor).start)
                let selected = offset == selectedOffset
                Button { selectedOffset = offset } label: {
                    VStack(spacing: 3) {
                        Text(title).font(.headline.weight(selected ? .bold : .regular))
                        Text(date).font(.caption).monospacedDigit()
                    }
                    .foregroundStyle(selected ? Color.primary : .secondary)
                    .padding(.top, 6).padding(.bottom, 10)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .bottom) {
                        if selected { Capsule().fill(.primary).frame(width: 28, height: 3) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityValue(date)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.background(Color(uiColor: .systemBackground))
    }

    private func leagueCard(_ league: LeagueID, matches: [FootballMatch]) -> some View {
        let name = dependencies.localization.league(league)
        return VStack(spacing: 0) {
            NavigationLink(value: league) {
                HStack(spacing: 4) {
                    Text(name).font(.headline.bold()).foregroundStyle(.primary)
                    Spacer()
                    Text("积分榜").font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(name)积分榜")
            Divider()
            ForEach(matches) { match in
                if match.id != matches.first?.id { Divider().padding(.horizontal, 12) }
                NavigationLink(value: match.id) {
                    MatchRow(match: match, localization: dependencies.localization)
                        .padding(.horizontal, 10)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("match-\(match.id)")
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func reload(clear: Bool = false) async {
        dayAnchor = Date()
        let interval = FootballCalendar.day(offset: selectedOffset, relativeTo: dayAnchor)
        await model.load(clear: clear) { try await dependencies.read { try await $0.matches(in: interval, teamIDs: nil) } }
    }
}
#Preview("比赛首页") { NavigationStack { MatchesView(dependencies: .preview()) } }
