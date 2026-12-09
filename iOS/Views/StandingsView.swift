import SwiftUI
import FootballCore

@MainActor
struct StandingsView: View {
    let leagueID: LeagueID
    let dependencies: AppDependencies
    @Environment(\.dynamicTypeSize) private var textSize
    @StateObject private var model = ResourceViewModel<[Standing]>()
    @State private var full = true

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        AsyncImage(url: model.value?.first?.competitionEmblem) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFit()
                            } else {
                                Image(systemName: "shield.lefthalf.filled").foregroundStyle(.tint)
                            }
                        }
                        .frame(width: 24, height: 24).accessibilityHidden(true)
                        Text(dependencies.localization.league(leagueID)).font(.headline)
                        if let season = model.value?.first?.seasonLabel {
                            Text("\(season) 赛季").font(.subheadline)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(Color.accentColor.opacity(0.10))
                    if dependencies.isDemo { MockNotice() }
                    if let message = model.errorMessage {
                        ErrorRow(message: message) { Task { await reload() } }.padding(12)
                    }
                    if let rows = model.value, !rows.isEmpty {
                        HStack {
                            Picker("积分榜显示", selection: $full) {
                                Text("精简数据").tag(false)
                                Text("完整数据").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 190)
                            Spacer()
                            Text(dependencies.isDemo ? "总排名 · 示例节选" : "总排名")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        Divider()
                        table(rows, width: width)
                    } else if model.errorMessage == nil {
                        LoadingOrEmpty(loading: model.isLoading, title: "暂无积分榜", message: "稍后下拉刷新")
                    }
                }
            }
            .accessibilityIdentifier("standings-scroll")
            .refreshable { await reload() }
        }
        .background(Color(uiColor: .systemBackground))
        .navigationTitle("积分榜")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: leagueID) { await reload(clear: true) }
    }

    private func table(_ rows: [Standing], width: CGFloat) -> some View {
        let large = textSize.isAccessibilitySize
        let scale = min(1.6, max(0.92, width / 375))
        return VStack(spacing: 0) {
            if !large {
                HStack(spacing: 0) {
                    Text("排名").lineLimit(1).minimumScaleFactor(0.8).frame(width: 28 * scale)
                    Text("球队").frame(maxWidth: .infinity, alignment: .leading)
                    statistics(nil, scale: scale)
                }
                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(Color(uiColor: .secondarySystemBackground))
            }
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 0) {
                        Text("\(row.rank)").foregroundStyle(.secondary).frame(minWidth: 28 * scale)
                        TeamCrest(team: row.team)
                        Text(dependencies.localization.team(row.team.name))
                            .padding(.leading, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !large { statistics(row, scale: scale) }
                    }
                    if large {
                        Text(record(row)).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline).monospacedDigit()
                .padding(.horizontal, 8).padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("第\(row.rank)名，\(dependencies.localization.team(row.team.name))")
                .accessibilityValue(record(row))
                .accessibilityIdentifier("standings-team-\(row.id)")
                Divider()
            }
        }
    }

    // Header and numbers use the same column widths. The team name takes the remainder.
    @ViewBuilder
    private func statistics(_ row: Standing?, scale: CGFloat) -> some View {
        cell("场", row.map { String($0.played) }, width: 20 * scale)
        if full {
            cell("胜", row.map { String($0.won) }, width: 20 * scale)
            cell("平", row.map { String($0.drawn) }, width: 20 * scale)
            cell("负", row.map { String($0.lost) }, width: 20 * scale)
            cell("进:失", row.map(goals), width: 45 * scale)
        }
        cell("净胜", row.map { difference($0.goalDifference) }, width: 31 * scale)
        cell("积分", row.map { String($0.points) }, width: 30 * scale).fontWeight(.bold)
    }

    private func cell(_ heading: String, _ value: String?, width: CGFloat) -> some View {
        Text(value ?? heading).lineLimit(1).minimumScaleFactor(0.75)
            .monospacedDigit().frame(width: width)
    }
    private func goals(_ row: Standing) -> String {
        guard let scored = row.goalsFor, let conceded = row.goalsAgainst else { return "—" }
        return "\(scored):\(conceded)"
    }
    private func difference(_ n: Int) -> String { n > 0 ? "+\(n)" : String(n) }

    private func record(_ row: Standing) -> String {
        var parts = ["\(row.played)场"]
        if full {
            parts += ["\(row.won)胜", "\(row.drawn)平", "\(row.lost)负"]
            if let scored = row.goalsFor, let conceded = row.goalsAgainst {
                parts += ["进\(scored)球", "失\(conceded)球"]
            }
        }
        parts += ["净胜\(difference(row.goalDifference))", "\(row.points)分"]
        return parts.joined(separator: "，")
    }

    private func reload(clear: Bool = false) async {
        await model.load(clear: clear) { try await dependencies.provider.standings(for: leagueID) }
    }
}

#Preview("积分榜") {
    NavigationStack { StandingsView(leagueID: .premierLeague, dependencies: .preview()) }
}
