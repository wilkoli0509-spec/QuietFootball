import SwiftUI
import FootballCore

@MainActor
struct StandingsView: View {
    let leagueID: LeagueID
    let dependencies: AppDependencies
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .caption) private var rankWidth: CGFloat = 30
    @ScaledMetric(relativeTo: .caption) private var playedWidth: CGFloat = 30
    @ScaledMetric(relativeTo: .caption) private var differenceWidth: CGFloat = 47
    @ScaledMetric(relativeTo: .caption) private var pointsWidth: CGFloat = 35
    @StateObject private var model = ResourceViewModel<[Standing]>()
    @State private var selected: Standing?

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                if dependencies.isDemo { MockNotice().padding(.horizontal, -16) }
                Text(dependencies.isDemo ? "积分榜 · 示例节选" : "积分榜")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                if let message = model.errorMessage {
                    ErrorRow(message: message) { Task { await reload() } }
                }
                if let rows = model.value, !rows.isEmpty {
                    standingsCard(rows)
                    Text("点按球队，查看胜、平、负")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    LoadingOrEmpty(loading: model.isLoading, title: "暂无积分榜", message: "稍后下拉刷新")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: 664)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .accessibilityIdentifier("standings-scroll")
        .background(Color(uiColor: .systemGroupedBackground))
        .refreshable { await reload() }
        .navigationTitle(dependencies.localization.league(leagueID))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: leagueID) {
            selected = nil
            await reload(clear: true)
        }
        .sheet(item: $selected) { row in
            StandingRecordSheet(row: row, teamName: teamName(row), isDemo: dependencies.isDemo)
        }
    }

    private func standingsCard(_ rows: [Standing]) -> some View {
        VStack(spacing: 0) {
            if !textSize.isAccessibilitySize { columnHeader }
            ForEach(rows) { row in
                if !textSize.isAccessibilitySize || row.id != rows.first?.id { Divider().padding(.horizontal, 12) }
                Button { selected = row } label: {
                    Group {
                        if textSize.isAccessibilitySize {
                            stackedRow(row)
                        } else {
                            compactRow(row)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StandingsTapStyle())
                .accessibilityLabel(teamName(row))
                .accessibilityValue("第\(row.rank)名，赛\(row.played)场，净胜球\(row.goalDifference)，\(row.points)分")
                .accessibilityHint("查看胜平负")
                .accessibilityIdentifier("standings-team-\(row.id)")
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var columnHeader: some View {
        HStack(spacing: 6) {
            Text("排名").frame(width: rankWidth)
            Text("球队").frame(maxWidth: .infinity, alignment: .leading)
            Text("场次").frame(width: playedWidth)
            Text("净胜球").frame(width: differenceWidth)
            Text("积分").frame(width: pointsWidth).fontWeight(.semibold)
            Color.clear.frame(width: 8, height: 1)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 11)
        .accessibilityHidden(true)
    }

    private func compactRow(_ row: Standing) -> some View {
        HStack(spacing: 6) {
            rank(row).frame(width: rankWidth)
            team(row)
            number("\(row.played)", width: playedWidth)
            number(difference(row.goalDifference), width: differenceWidth)
            points(row).frame(width: pointsWidth)
            chevron
        }
        .padding(.vertical, 7)
    }

    private func stackedRow(_ row: Standing) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                rank(row)
                team(row)
                chevron
            }
            Text("场次 \(row.played) · 净胜球 \(difference(row.goalDifference))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("积分 \(row.points)")
                .font(.subheadline.bold())
        }
        .padding(.vertical, 11)
        .monospacedDigit()
    }

    private func rank(_ row: Standing) -> some View {
        Text("\(row.rank)")
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(row.rank == 1 ? Color.primary : Color.secondary)
    }

    private func team(_ row: Standing) -> some View {
        HStack(spacing: 7) {
            TeamCrest(team: row.team)
            Text(teamName(row))
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func number(_ value: String, width: CGFloat) -> some View {
        Text(value)
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(width: width)
    }

    private func points(_ row: Standing) -> some View {
        Text("\(row.points)")
            .font(.subheadline.bold())
            .monospacedDigit()
            .foregroundStyle(.primary)
            .frame(minWidth: 27, minHeight: 26)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 6))
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(.tertiary)
            .frame(width: 8)
            .accessibilityHidden(true)
    }

    private func difference(_ value: Int) -> String { value > 0 ? "+\(value)" : "\(value)" }
    private func teamName(_ row: Standing) -> String { dependencies.localization.team(row.team.name) }

    private func reload(clear: Bool = false) async {
        await model.load(clear: clear) { try await dependencies.provider.standings(for: leagueID) }
    }
}

// A genuine tap should open records. The default plain Button can also fire
// when an iOS horizontal drag starts and ends within this full-width row.
@MainActor
private struct StandingsTapStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onTapGesture { configuration.trigger() }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { configuration.trigger() }
    }
}

@MainActor
private struct StandingRecordSheet: View {
    let row: Standing
    let teamName: String
    let isDemo: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if isDemo { Text("示例节选 · 非真实积分榜").font(.footnote).foregroundStyle(.secondary) }
                Section("联赛战绩") {
                    LabeledContent("排名", value: "第\(row.rank)名")
                    LabeledContent("场次", value: "\(row.played)")
                    LabeledContent("胜", value: "\(row.won)")
                    LabeledContent("平", value: "\(row.drawn)")
                    LabeledContent("负", value: "\(row.lost)")
                    LabeledContent("净胜球", value: "\(row.goalDifference)")
                    LabeledContent("积分", value: "\(row.points)")
                }
                .monospacedDigit()
            }
            .navigationTitle(teamName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .accessibilityIdentifier("standings-record-close")
                }
            }
        }
    }
}

#Preview("积分榜") {
    NavigationStack { StandingsView(leagueID: .premierLeague, dependencies: .preview()) }
}
