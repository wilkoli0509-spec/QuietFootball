import SwiftUI
import FootballCore

struct MatchLineupsSection: View {
    let lineups: [Lineup]
    let events: [MatchEvent]
    let match: FootballMatch
    let localization: FootballEntityLocalization
    let openPlayer: (Player, Team) -> Void
    @State private var selectedID: Int?
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Section("首发阵容") {
            if lineups.count > 1 && lineups.contains(where: { $0.pitchRows != nil }) {
                let active = lineups.first { $0.teamID == selectedID } ?? lineups[0]
                Picker("球队阵容", selection: Binding(get: { active.teamID }, set: { selectedID = $0 })) {
                    ForEach(lineups, id: \.teamID) { lineup in
                        Text(teamName(lineup)).tag(lineup.teamID)
                    }
                }.pickerStyle(.segmented).accessibilityIdentifier("lineup-teams")
                lineupRows(active)
            } else if width == .regular && !textSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 20) {
                    ForEach(lineups, id: \.teamID) { side in
                        VStack(alignment: .leading, spacing: 10) { lineupRows(side) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                ForEach(lineups, id: \.teamID) { side in lineupRows(side) }
            }
        }
    }

    private func teamName(_ lineup: Lineup) -> String {
        localization.team(lineup.teamID == match.home.id ? match.home.name : match.away.name)
    }

    @ViewBuilder
    private func lineupRows(_ lineup: Lineup) -> some View {
        let team = lineup.teamID == match.home.id ? match.home : match.away
        Text(teamName(lineup) + (lineup.formation.isEmpty ? "" : " · " + lineup.formation))
            .font(.headline)
        let changes = events.filter { $0.kind == .substitution && $0.teamID == team.id }
        if let rows = lineup.pitchRows, !rows.isEmpty,
           rows.flatMap({ $0 }).sorted() == lineup.starters.map(\.id).sorted() {
            FormationPitch(rows: rows, starters: lineup.starters, localization: localization, team: team,
                           changes: changes, openPlayer: openPlayer)
        } else {
            ForEach(lineup.starters) { player in playerRow(player, team: team, changes: changes) }
        }
        if let substitutes = lineup.substitutes, !substitutes.isEmpty {
            Text("替补名单").font(.subheadline.bold())
            ForEach(substitutes) { player in playerRow(player, team: team, changes: changes) }
        }
        if let coach = lineup.coach {
            LabeledContent("主教练", value: coach).font(.subheadline)
        }
    }

    private func playerRow(_ player: Player, team: Team, changes: [MatchEvent]) -> some View {
        Button { openPlayer(player, team) } label: {
            HStack {
                PlayerAvatar(player: player, team: team, diameter: 32)
                    .overlay(alignment: .topLeading) { ChangeArrows(player: player, changes: changes) }
                if player.photoURL != nil, let shirt = player.shirtNumber {
                    Text("\(shirt)").font(.caption.monospacedDigit().weight(.semibold))
                        .frame(minWidth: 24).foregroundStyle(.secondary)
                }
                Text(localization.player(player))
                Spacer()
                if let position = player.position { Text(localization.position(position)).foregroundStyle(.secondary) }
            }.font(.subheadline)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
        }.buttonStyle(.plain).accessibilityIdentifier("roster-player-\(player.id)")
    }
}

struct ChangeArrows: View {
    let player: Player
    let changes: [MatchEvent]

    var body: some View {
        VStack(spacing: 1) {
            if changes.contains(where: { $0.incomingPlayer?.id == player.id }) {
                marker("arrow.up", .green, "换上")
            }
            if changes.contains(where: { $0.player?.id == player.id }) {
                marker("arrow.down", .red, "换下")
            }
        }.allowsHitTesting(false)
    }

    private func marker(_ symbol: String, _ color: Color, _ title: String) -> some View {
        Image(systemName: symbol).font(.system(size: 10, weight: .heavy))
            .foregroundStyle(color).frame(width: 15, height: 15)
            .background(.white, in: Circle()).accessibilityLabel(title)
    }
}
