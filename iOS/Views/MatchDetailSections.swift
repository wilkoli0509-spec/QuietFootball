import SwiftUI
import FootballCore

enum DetailPanel: String, CaseIterable {
    case events = "事件", lineups = "阵容", statistics = "统计"

    static func available(for detail: MatchDetail) -> [Self] {
        allCases.filter { panel in
            switch panel {
            case .events: !detail.events.isEmpty
            case .lineups: !detail.lineups.isEmpty
            case .statistics: !detail.statistics.isEmpty
            }
        }
    }
}

@MainActor
struct VirtualMatchView: View {
    let localization: FootballEntityLocalization
    @State private var panel = DetailPanel.events

    var body: some View {
        PlayerProfileHost(localization: localization, isDemo: true) { openPlayer in
            List {
                Label("这是一场虚构比赛。真实比赛只显示数据源提供的内容。", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("virtual-match-notice")
                MatchDetailSections(detail: VirtualMatch.detail, localization: localization, panel: $panel, openPlayer: openPlayer)
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("虚拟数据演示").navigationBarTitleDisplayMode(.inline)
    }
}

@MainActor
struct MatchDetailSections: View {
    let detail: MatchDetail
    let localization: FootballEntityLocalization
    var panel: Binding<DetailPanel>? = nil
    var visiblePanel: DetailPanel? = nil
    var showsHeader = true
    let openPlayer: (Player, Team) -> Void

    var body: some View {
        if showsHeader {
            MatchDetailHeader(match: detail.match, venue: detail.venue, localization: localization, showsDate: panel == nil)
        }
        if let panel {
            Picker("详情栏目", selection: panel) {
                ForEach(DetailPanel.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
            }.pickerStyle(.segmented).accessibilityIdentifier("detail-panels")
        }
        if !detail.events.isEmpty && shows(.events) {
            Section("比赛事件") {
                ForEach(detail.events) { event in
                    eventRow(event)
                }
            }
        }
        if !detail.lineups.isEmpty && shows(.lineups) {
            MatchLineupsSection(lineups: detail.lineups, events: detail.events, match: detail.match, localization: localization, openPlayer: openPlayer)
        }
        if !detail.statistics.isEmpty && shows(.statistics) {
            Section("基础统计 · 主 / 客") {
                HStack {
                    Text(localization.team(detail.match.home.name))
                    Spacer()
                    Text(localization.team(detail.match.away.name))
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(detail.statistics) { statistic in
                    StatisticRow(stat: statistic, title: localization.statistic(statistic.kind))
                }
            }
        }
    }

    private func shows(_ item: DetailPanel) -> Bool {
        (panel?.wrappedValue ?? visiblePanel).map { $0 == item } ?? true
    }

    private func eventRow(_ event: MatchEvent) -> some View {
        let team = event.teamID == detail.match.home.id ? detail.match.home : detail.match.away
        return HStack(alignment: .top, spacing: 10) {
            Text("\(event.minute)" + (event.addedMinute.map { "+\($0)" } ?? "") + "′")
                .font(.subheadline.weight(.semibold)).monospacedDigit().frame(minWidth: 42, alignment: .leading)
            Group {
                switch event.kind {
                case .goal: Image(systemName: "soccerball")
                case .yellowCard: Image(systemName: "rectangle.portrait.fill").foregroundStyle(.yellow)
                case .redCard: Image(systemName: "rectangle.portrait.fill").foregroundStyle(.red)
                case .substitution: Image(systemName: "arrow.left.arrow.right").foregroundStyle(.secondary)
                }
            }.frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                if let actor = event.player {
                    playerButton(actor, team: team, prefix: localization.event(event.kind) + " · ",
                                 suffix: event.kind == .substitution ? "（换下）" : "")
                        .font(.subheadline.weight(.medium))
                } else { Text("\(localization.event(event.kind)) · 球员待确认") }
                if let assist = event.assist { playerButton(assist, team: team, prefix: "助攻：") }
                if let incoming = event.incomingPlayer { playerButton(incoming, team: team, prefix: "换上：") }
                Text(localization.team(team.name)).foregroundStyle(.secondary)
            }.font(.caption)
        }.padding(.vertical, 2).accessibilityElement(children: .contain)
    }

    private func playerButton(_ player: Player, team: Team, prefix: String, suffix: String = "") -> some View {
        Button {
            let lineup = detail.lineups.first { $0.teamID == team.id }
            let squad = (lineup?.starters ?? []) + (lineup?.substitutes ?? [])
            let member = squad.first { $0.id == player.id }
            openPlayer(member.map { player.fillingMissing(from: $0) } ?? player, team)
        } label: {
            HStack(spacing: 6) {
                if player.photoURL != nil { PlayerAvatar(player: player, team: team, diameter: 32) }
                Text(prefix + localization.player(player) + suffix).foregroundStyle(prefix.hasPrefix("助攻") || prefix.hasPrefix("换上") ? Color.secondary : Color.primary)
            }
        }.buttonStyle(.borderless)
        .accessibilityIdentifier("event-player-\(player.id)")
    }
}

private struct StatisticRow: View {
    let stat: MatchStatistic
    let title: String

    var body: some View {
        let percent = stat.kind == .possession || stat.kind == .passAccuracy
        let scale = percent ? 100 : max(1, max(stat.home, stat.away))
        VStack(spacing: 8) {
            HStack {
                Text("\(stat.home)" + (percent ? "%" : "")).fontWeight(.semibold)
                Spacer()
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Text("\(stat.away)" + (percent ? "%" : "")).fontWeight(.semibold)
            }.font(.subheadline).monospacedDigit()
            HStack(spacing: 4) {
                bar(value: stat.home, scale: scale, home: true)
                bar(value: stat.away, scale: scale, home: false)
            }.accessibilityHidden(true)
        }.padding(.vertical, 6).accessibilityElement(children: .combine)
    }

    private func bar(value: Int, scale: Int, home: Bool) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: home ? .trailing : .leading) {
                Capsule().fill(Color(uiColor: .tertiarySystemFill))
                Capsule().fill(home ? QuietStyle.accent : .orange)
                    .frame(width: geometry.size.width * CGFloat(min(max(0, value), scale)) / CGFloat(scale))
            }
        }.frame(height: 7)
    }
}

@MainActor
struct MatchDetailHeader: View {
    let match: FootballMatch
    let venue: String?
    let localization: FootballEntityLocalization
    var showResult = true
    var showsDate = true

    var body: some View {
        Section {
            VStack(spacing: 8) {
                if showsDate {
                    let context = [localization.league(match.leagueID), localization.round(for: match)]
                        .compactMap { $0 }.joined(separator: " · ")
                    Text(context).font(.subheadline.weight(.semibold)).foregroundStyle(showsDate ? Color.white.opacity(0.83) : .secondary)
                        .accessibilityIdentifier("detail-competition-context")
                    if let stadium = localization.venue(venue) {
                        Text(stadium).font(.caption).foregroundStyle(showsDate ? Color.white.opacity(0.83) : .secondary)
                    }
                } else if let stadium = localization.venue(venue) {
                    // Keep the deliberately compact More > demo header independent of live details.
                    Text("\(localization.league(match.leagueID)) · \(stadium)")
                        .font(.subheadline.weight(.medium)).foregroundStyle(showsDate ? Color.white.opacity(0.83) : .secondary)
                }
                if showResult {
                    Group {
                        if showsDate { hero } else { MatchRow(match: match, localization: localization) }
                    }
                    .accessibilityIdentifier("detail-score-\(match.id)")
                    if let half = match.halfTimeScore {
                        Text("半场 \(half.home) : \(half.away)").font(.caption)
                    }
                } else {
                    HStack(spacing: 5) {
                        teamLabel(match.home, home: true)
                        TeamCrest(team: match.home)
                        Text("赛果待更新").font(.caption2).foregroundStyle(showsDate ? Color.white.opacity(0.83) : .secondary)
                        TeamCrest(team: match.away)
                        teamLabel(match.away, home: false)
                    }
                    .frame(minHeight: 54)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("detail-result-pending-\(match.id)")
                }
                if showsDate {
                    Text("北京时间 \(FootballTime.date(match.kickoff))").font(.caption).foregroundStyle(showsDate ? Color.white.opacity(0.83) : .secondary)
                }
            }.frame(maxWidth: .infinity).padding(.vertical, 8)
            .foregroundStyle(showsDate ? Color.white : .primary)
            .listRowBackground(headerBackground)
        }
    }

    @ViewBuilder private var headerBackground: some View {
        if showsDate {
            LinearGradient(colors: [Color(red: 0.02, green: 0.45, blue: 0.32),
                                    Color(red: 0.015, green: 0.21, blue: 0.19)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Color(uiColor: .secondarySystemGroupedBackground)
        }
    }

    private var result: String {
        if match.status == .scheduled { return FootballTime.time(match.kickoff) }
        guard let score = match.score else { return "–" }
        return "\(score.home) - \(score.away)"
    }

    private var hero: some View {
        HStack(spacing: 4) {
            club(match.home)
            VStack(spacing: 5) {
                Text(result).font(.system(size: 45, weight: .light)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.52)
                Text(localization.status(match.status, minute: match.minute))
                    .font(.caption).foregroundStyle(.white.opacity(0.85))
            }
            .frame(maxWidth: .infinity)
            club(match.away)
        }
        .padding(.vertical, 1)
        .accessibilityElement(children: .combine)
    }

    private func club(_ team: Team) -> some View {
        VStack(spacing: 6) {
            TeamCrest(team: team, size: 49)
            Text(localization.team(team.name)).font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
        }.frame(maxWidth: .infinity)
    }

    private func teamLabel(_ team: Team, home: Bool) -> some View {
        Text(localization.team(team.name))
            .font(.subheadline)
            .multilineTextAlignment(home ? .trailing : .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: home ? .trailing : .leading)
    }
}

