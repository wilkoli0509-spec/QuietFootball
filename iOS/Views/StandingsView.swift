import SwiftUI
import FootballCore

@MainActor
struct StandingsView: View {
    let leagueID: LeagueID
    let dependencies: AppDependencies
    @StateObject private var model = ResourceViewModel<[Standing]>()
    var body: some View {
        VStack(spacing: 0) {
            if dependencies.isDemo { MockNotice() }
            Text(dependencies.isDemo ? "积分榜 · 示例节选" : "积分榜").font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
            if let message = model.errorMessage { ErrorRow(message: message) { Task { await reload() } }.padding() }
            if let rows = model.value, !rows.isEmpty {
                ScrollView([.vertical, .horizontal]) {
                    Grid(alignment: .leading, horizontalSpacing: 15, verticalSpacing: 16) {
                        GridRow {
                            ForEach(["排名", "球队", "场次", "胜", "平", "负", "净胜球", "积分"], id: \.self) {
                                Text($0).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Divider().gridCellUnsizedAxes(.horizontal)
                        ForEach(rows) { row in
                            GridRow {
                                Text("\(row.rank)")
                                Text(dependencies.localization.team(row.team.name)).frame(minWidth: 112, alignment: .leading)
                                Text("\(row.played)"); Text("\(row.won)"); Text("\(row.drawn)")
                                Text("\(row.lost)"); Text("\(row.goalDifference)")
                                Text("\(row.points)").fontWeight(.semibold)
                            }.font(.subheadline).monospacedDigit().accessibilityElement(children: .combine)
                        }
                    }.padding()
                }.refreshable { await reload() }
            } else {
                LoadingOrEmpty(loading: model.isLoading, title: "暂无积分榜", message: "稍后下拉刷新")
                Spacer()
            }
        }
        .navigationTitle(dependencies.localization.league(leagueID))
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
    }
    private func reload() async { await model.load { try await dependencies.read { try await $0.standings(for: leagueID) } } }
}
#Preview("积分榜") { NavigationStack { StandingsView(leagueID: .premierLeague, dependencies: .preview()) } }
