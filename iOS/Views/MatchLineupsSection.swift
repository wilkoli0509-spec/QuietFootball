import SwiftUI
import FootballCore

struct MatchLineupsSection: View {
    let lineups: [Lineup]
    let match: FootballMatch
    let localization: FootballEntityLocalization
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
        Text(teamName(lineup) + (lineup.formation.isEmpty ? "" : " · " + lineup.formation))
            .font(.headline)
        if let rows = lineup.pitchRows, !rows.isEmpty {
            FormationPitch(rows: rows, starters: lineup.starters, localization: localization, home: lineup.teamID == match.home.id)
        }
        if let coach = lineup.coach {
            LabeledContent("主教练", value: coach).font(.subheadline)
        }
        if lineup.pitchRows != nil { Text("首发名单").font(.subheadline.bold()) }
        ForEach(lineup.starters) { player in playerRow(player) }
        if let substitutes = lineup.substitutes, !substitutes.isEmpty {
            Text("替补名单").font(.subheadline.bold())
            ForEach(substitutes) { player in playerRow(player) }
        }
    }

    private func playerRow(_ player: Player) -> some View {
        HStack {
            if let shirt = player.shirtNumber {
                Text("\(shirt)").font(.caption.monospacedDigit().weight(.semibold))
                    .frame(minWidth: 24).foregroundStyle(.secondary)
            }
            Text(localization.player(player))
            Spacer()
            if let position = player.position { Text(localization.position(position)).foregroundStyle(.secondary) }
        }.font(.subheadline).accessibilityElement(children: .combine)
    }
}

private struct FormationPitch: View {
    let rows: [[Int]]
    let starters: [Player]
    let localization: FootballEntityLocalization
    let home: Bool

    var body: some View {
        VStack(spacing: 12) {
            ForEach(rows.indices.reversed(), id: \.self) { index in
                HStack(alignment: .top, spacing: 2) {
                    ForEach(rows[index], id: \.self) { id in
                        if let player = starters.first(where: { $0.id == id }) {
                            VStack(spacing: 2) {
                                Text(player.shirtNumber.map(String.init) ?? "·")
                                    .font(.caption.bold()).monospacedDigit()
                                    .frame(minWidth: 25, minHeight: 25)
                                    .background(home ? Color(red: 0.12, green: 0.30, blue: 0.63) : Color(red: 0.53, green: 0.12, blue: 0.25), in: Circle())
                                    .overlay { Circle().strokeBorder(.white.opacity(0.85)) }
                                Text(localization.player(player)).font(.caption2.weight(.medium))
                                    .multilineTextAlignment(.center)
                            }.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 7).padding(.vertical, 16)
        .background {
            PitchMarkings().stroke(.white.opacity(0.35), lineWidth: 1)
                .padding(6).background(Color(red: 0.07, green: 0.34, blue: 0.23))
        }.clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true) // The full numbered roster follows the diagram.
    }
}

private struct PitchMarkings: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addRect(rect)
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        let radius = min(rect.width, rect.height) * 0.12
        p.addEllipse(in: CGRect(x: rect.midX - radius, y: rect.midY - radius, width: radius * 2, height: radius * 2))
        let boxWidth = rect.width * 0.52, boxHeight = rect.height * 0.14
        for y in [rect.minY, rect.maxY - boxHeight] {
            p.addRect(CGRect(x: rect.midX - boxWidth / 2, y: y, width: boxWidth, height: boxHeight))
        }
        return p
    }
}
