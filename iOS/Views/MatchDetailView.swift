import SwiftUI
import FootballCore

@MainActor
struct MatchDetailView: View {
    let id: Int
    let dependencies: AppDependencies
    var isActive = true
    @StateObject private var model = ResourceViewModel<MatchDetail>()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var l10n: FootballEntityLocalization { dependencies.localization }
    var body: some View {
        List {
            if dependencies.isDemo { MockNotice().listRowInsets(EdgeInsets()) }
            if let message = model.errorMessage { ErrorRow(message: message) { Task { await reload() } } }
            if let detail = model.value {
                Section {
                    VStack(spacing: 12) {
                        HStack(alignment: .center) {
                            Text(l10n.team(detail.match.home.name)).frame(maxWidth: .infinity)
                            Text(detail.match.score.map { "\($0.home) : \($0.away)" } ?? "– : –")
                                .font(.title.bold()).monospacedDigit().fixedSize()
                            Text(l10n.team(detail.match.away.name)).frame(maxWidth: .infinity)
                        }.multilineTextAlignment(.center)
                        if let half = detail.match.halfTimeScore {
                            Text("半场 \(half.home) : \(half.away)").font(.caption)
                        }
                        Text(l10n.status(detail.match.status, minute: detail.match.minute)).font(.subheadline)
                        Text(FootballTime.date(detail.match.kickoff)).font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                if !detail.events.isEmpty {
                    Section("比赛事件") {
                        ForEach(detail.events) { event in
                            HStack(alignment: .top, spacing: 12) {
                                Text("\(event.minute)" + (event.addedMinute.map { "+\($0)" } ?? "") + "′")
                                    .monospacedDigit().frame(width: 45, alignment: .leading)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(l10n.event(event.kind)) · \(event.player.map(l10n.player) ?? "球员待确认")" + (event.kind == .substitution ? "（换下）" : ""))
                                    if let incoming = event.incomingPlayer {
                                        Text("换上：\(l10n.player(incoming))").font(.caption)
                                    }
                                    Text(l10n.team(event.teamID == detail.match.home.id ? detail.match.home.name : detail.match.away.name))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }.font(.subheadline).accessibilityElement(children: .combine)
                        }
                    }
                }
                if !detail.lineups.isEmpty {
                    Section("首发阵容") {
                        if horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize {
                            HStack(alignment: .top, spacing: 20) {
                                ForEach(detail.lineups, id: \.teamID) { lineup in
                                    VStack(alignment: .leading, spacing: 10) {
                                        lineupRows(lineup, match: detail.match)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        } else {
                            ForEach(detail.lineups, id: \.teamID) { lineup in
                                lineupRows(lineup, match: detail.match)
                            }
                        }
                    }
                }
                if !detail.statistics.isEmpty {
                    Section("基础统计 · 主 / 客") {
                        ForEach(detail.statistics) { statistic in
                            HStack {
                                Text("\(statistic.home)").frame(width: 40)
                                Text(l10n.statistic(statistic.kind)).frame(maxWidth: .infinity)
                                Text("\(statistic.away)").frame(width: 40)
                            }.font(.subheadline).monospacedDigit().accessibilityElement(children: .combine)
                        }
                    }
                }
            } else { LoadingOrEmpty(loading: model.isLoading, title: "暂无比赛详情", message: "请重试") }
        }
        .navigationTitle("比赛详情").navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task(id: "\(scenePhase)-\(isActive)") {
            guard isActive, scenePhase == .active else { return }
            await reload()
            guard dependencies.isDemo else { return }
            while !Task.isCancelled {
                let ttl = model.value.map { CachePolicy.matchTTL(status: $0.match.status) } ?? 45
                do { try await Task.sleep(for: .seconds(ttl)) } catch { return }
                await reload()
            }
        }
    }
    @ViewBuilder
    private func lineupRows(_ lineup: Lineup, match: FootballMatch) -> some View {
        Text(l10n.team(lineup.teamID == match.home.id ? match.home.name : match.away.name) + (lineup.formation.isEmpty ? "" : " · " + lineup.formation))
            .font(.subheadline.weight(.semibold))
        ForEach(lineup.starters) { player in
            HStack {
                Text(l10n.player(player)); Spacer()
                if let position = player.position { Text(l10n.position(position)).foregroundStyle(.secondary) }
            }.font(.subheadline)
        }
    }
    private func reload() async { await model.load { try await dependencies.read { try await $0.matchDetail(id: id) } } }
}
#Preview("比赛详情") { NavigationStack { MatchDetailView(id: 2010, dependencies: .preview()) } }
