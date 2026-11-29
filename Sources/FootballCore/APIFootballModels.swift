import Foundation

extension LeagueID {
    var apiID: Int {
        switch self {
        case .premierLeague: return 39
        case .laLiga: return 140
        case .bundesliga: return 78
        case .serieA: return 135
        case .ligue1: return 61
        }
    }
}

struct APITeam: Decodable, Sendable {
    let id: Int
    let name: String
    func domain(in league: LeagueID) -> Team {
        Team(id: id, leagueID: league, name: FootballEntityName(id: id, officialName: name))
    }
}

struct APIFixture: Decodable, Sendable {
    struct Fixture: Decodable, Sendable {
        struct Status: Decodable, Sendable { let short: String; let elapsed: Int? }
        let id: Int
        let timestamp: TimeInterval
        let status: Status
    }
    struct League: Decodable, Sendable { let id: Int; let season: Int }
    struct Teams: Decodable, Sendable { let home, away: APITeam }
    struct Goals: Decodable, Sendable { let home, away: Int? }
    let fixture: Fixture
    let league: League
    let teams: Teams
    let goals: Goals
    func domain(at date: Date) -> FootballMatch? {
        guard league.season == 2025, let leagueID = LeagueID.allCases.first(where: { $0.apiID == league.id }) else { return nil }
        let status: MatchStatus
        switch fixture.status.short {
        case "NS", "TBD": status = .scheduled
        case "1H", "LIVE": status = .firstHalf
        case "HT", "BT": status = .halfTime
        case "2H": status = .secondHalf
        case "ET": status = .extraTime
        case "P": status = .penalties
        case "FT", "AET", "PEN", "AWD", "WO": status = .finished
        case "PST": status = .postponed
        case "CANC", "ABD": status = .cancelled
        case "INT", "SUSP": status = .suspended
        default: status = .unknown
        }
        let score = goals.home.flatMap { home in goals.away.map { Score(home: home, away: $0) } }
        return FootballMatch(id: fixture.id, leagueID: leagueID, home: teams.home.domain(in: leagueID),
                             away: teams.away.domain(in: leagueID), kickoff: Date(timeIntervalSince1970: fixture.timestamp),
                             status: status, minute: fixture.status.elapsed, score: status == .scheduled ? nil : score, updatedAt: date)
    }
}

struct APIStandings: Decodable, Sendable {
    struct League: Decodable, Sendable {
        let id, season: Int
        let standings: [[Row]]
    }
    struct Row: Decodable, Sendable {
        struct Record: Decodable, Sendable { let played, win, draw, lose: Int }
        let rank, points, goalsDiff: Int
        let team: APITeam
        let all: Record
        func domain(in league: LeagueID) -> Standing {
            Standing(rank: rank, team: team.domain(in: league), played: all.played, won: all.win,
                     drawn: all.draw, lost: all.lose, goalDifference: goalsDiff, points: points)
        }
    }
    let league: League
}

struct APIPlayer: Decodable, Sendable {
    let id: Int?
    let name, pos: String?
    var domain: Player? {
        guard let id, let name else { return nil }
        let positions: [String: Position] = ["G": .goalkeeper, "D": .defender, "M": .midfielder, "F": .forward]
        return Player(id: id, officialName: name, zhHansName: nil, nationality: "", position: positions[pos ?? ""] ?? .unknown)
    }
}

struct APIEvent: Decodable, Sendable {
    struct Time: Decodable, Sendable { let elapsed, extra: Int? }
    struct Side: Decodable, Sendable { let id: Int? }
    let type: String
    let detail: String?
    let time: Time
    let team: Side
    let player, assist: APIPlayer?
    func domain(index: Int) -> MatchEvent? {
        let kind: EventKind
        switch (type.lowercased(), (detail ?? "").lowercased()) {
        case ("goal", "normal goal"), ("goal", "own goal"), ("goal", "penalty"): kind = .goal
        case ("card", "yellow card"): kind = .yellowCard
        case ("card", "red card"), ("card", "yellow-red card"), ("card", "second yellow card"): kind = .redCard
        case ("subst", _): kind = .substitution
        default: return nil
        }
        guard let minute = time.elapsed, let teamID = team.id else { return nil }
        return MatchEvent(id: index, minute: minute, addedMinute: time.extra, teamID: teamID,
                          kind: kind, player: player?.domain, incomingPlayer: kind == .substitution ? assist?.domain : nil)
    }
}

struct APILineup: Decodable, Sendable {
    struct Starter: Decodable, Sendable { let player: APIPlayer }
    let team: APITeam
    let formation: String?
    let startXI: [Starter]?
    var domain: Lineup? {
        let players = (startXI ?? []).compactMap { $0.player.domain }
        guard !players.isEmpty else { return nil }
        return Lineup(teamID: team.id, formation: formation ?? "", starters: players)
    }
}

struct APIStatistics: Decodable, Sendable {
    struct Entry: Decodable, Sendable {
        let type: String
        let value: Int?
        enum Keys: String, CodingKey { case type, value }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            type = try c.decode(String.self, forKey: .type)
            if let n = try? c.decode(Int.self, forKey: .value) { value = n }
            else if let s = try? c.decode(String.self, forKey: .value) {
                value = Int(s.trimmingCharacters(in: CharacterSet(charactersIn: "% ")))
            } else { value = nil }
        }
    }
    let team: APITeam
    let statistics: [Entry]
    static func rows(_ response: [Self], match: FootballMatch) -> [MatchStatistic] {
        let home = response.first { $0.team.id == match.home.id }
        let away = response.first { $0.team.id == match.away.id }
        let types: [(String, StatisticKind)] = [("Ball Possession", .possession), ("Total Shots", .shots),
            ("Shots on Goal", .shotsOnTarget), ("Corner Kicks", .corners), ("Fouls", .fouls)]
        return types.compactMap { name, kind in
            guard let h = home?.statistics.first(where: { $0.type == name })?.value,
                  let a = away?.statistics.first(where: { $0.type == name })?.value else { return nil }
            return MatchStatistic(kind: kind, home: h, away: a)
        }
    }
}
