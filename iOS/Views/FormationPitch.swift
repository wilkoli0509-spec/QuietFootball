import SwiftUI
import FootballCore

struct PitchGeometry {
    static let width: CGFloat = 68
    static let length: CGFloat = 105
    static let aspect = width / length
    static let maximumWidth: CGFloat = 400

    let bounds: CGRect
    // Uniform margins preserve the playing rectangle's aspect as well as the outer card's.
    var field: CGRect { bounds.insetBy(dx: bounds.width * 0.025, dy: bounds.height * 0.025) }
    var metre: CGFloat { field.width / Self.width }
    var circle: CGRect {
        let r = 9.15 * metre
        return CGRect(x: field.midX - r, y: field.midY - r, width: 2*r, height: 2*r)
    }
    func box(depth: CGFloat, top: Bool) -> CGRect {
        let width = (7.32 + 2 * depth) * metre
        let height = depth * metre
        return CGRect(x: field.midX - width/2, y: top ? field.minY : field.maxY - height, width: width, height: height)
    }

    // The first row is the goalkeeper. Each player owns a distinct bounded label and hit area.
    func slot(row: Int, column: Int, rows: Int, columns: Int) -> CGRect {
        let width = field.width / CGFloat(columns)
        let height = field.height / CGFloat(rows)
        return CGRect(x: field.minX + CGFloat(column) * width,
                      y: field.maxY - CGFloat(row + 1) * height, width: width, height: height)
    }
}

struct FormationPitch: View {
    let rows: [[Int]]
    let starters: [Player]
    let localization: FootballEntityLocalization
    let team: Team
    let openPlayer: (Player, Team) -> Void

    var body: some View {
        Color(red: 0.07, green: 0.34, blue: 0.23)
            .aspectRatio(PitchGeometry.aspect, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let pitch = PitchGeometry(bounds: CGRect(origin: .zero, size: proxy.size))
                    PitchMarkings().stroke(.white.opacity(0.6), lineWidth: 1)
                    ForEach(rows.indices, id: \.self) { row in
                        ForEach(rows[row].indices, id: \.self) { column in
                            if let player = starters.first(where: { $0.id == rows[row][column] }) {
                                let slot = pitch.slot(row: row, column: column, rows: rows.count, columns: rows[row].count)
                                token(player, slot: slot)
                                    .position(x: slot.midX, y: slot.midY)
                            }
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .frame(maxWidth: PitchGeometry.maximumWidth)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    private func token(_ player: Player, slot: CGRect) -> some View {
        let diameter = min(46, slot.width * 0.76, slot.height * 0.62)
        let name = localization.player(player)
        return Button { openPlayer(player, team) } label: {
            VStack(spacing: 3) {
                PlayerAvatar(player: player, team: team, diameter: diameter)
                Text(name).font(.caption.weight(.semibold))
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
            .foregroundStyle(.white).padding(.horizontal, 2)
            .frame(width: slot.width, height: slot.height).clipped().contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name)
        .accessibilityIdentifier("pitch-player-\(player.id)")
    }
}

private struct PitchMarkings: Shape {
    func path(in rect: CGRect) -> Path {
        let pitch = PitchGeometry(bounds: rect)
        let field = pitch.field
        var path = Path()
        path.addRect(field)
        path.move(to: CGPoint(x: field.minX, y: field.midY))
        path.addLine(to: CGPoint(x: field.maxX, y: field.midY))
        path.addEllipse(in: pitch.circle)
        for top in [true, false] {
            path.addRect(pitch.box(depth: 16.5, top: top))
            path.addRect(pitch.box(depth: 5.5, top: top))
            let penaltyY = top ? field.minY + 11 * pitch.metre : field.maxY - 11 * pitch.metre
            path.addEllipse(in: CGRect(x: field.midX - 1.5, y: penaltyY - 1.5, width: 3, height: 3))
        }
        return path
    }
}
