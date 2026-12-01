import Foundation

extension LeagueID {
    var competitionCode: String {
        switch self {
        case .premierLeague: return "PL"
        case .laLiga: return "PD"
        case .bundesliga: return "BL1"
        case .serieA: return "SA"
        case .ligue1: return "FL1"
        }
    }
}

// Transport models for football-data.org v4; null scores and folded match details are normal.
enum FootballDataV4 {
    struct Competition: Decodable {
        let code: String
        var league: LeagueID? { LeagueID.allCases.first { $0.competitionCode == code } }
    }

    struct Person: Decodable {
        let id: Int?
        let name, position: String?
        var player: Player? {
            guard let id, let name else { return nil }
            let role: Position?
            switch position?.lowercased() {
            case "goalkeeper": role = .goalkeeper
            case let p? where p.contains("back") || p == "defence" || p == "defender": role = .defender
            case let p? where p.contains("midfield"): role = .midfielder
            case let p? where p.contains("forward") || p.contains("winger") || p == "offence" || p == "striker": role = .forward
            default: role = nil
            }
            return Player(id: id, officialName: name, zhHansName: nil, nationality: nil, position: role)
        }
    }

    struct Club: Decodable {
        let id: Int?
        let name, shortName, formation, crest: String?
        let lineup: [Person]?
        func team(in league: LeagueID) -> Team? {
            guard let id, let name else { return nil }
            let url = crest.flatMap { URL(string: $0) }
            return Team(id: id, leagueID: league, name: FootballEntityName(id: id, officialName: name,
                zhHansName: FootballDataClubIDs.chineseNames[id], shortName: shortName ?? name),
                crestURL: url?.scheme?.lowercased() == "https" && url?.host != nil ? url : nil)
        }
        var starters: Lineup? {
            guard let id, let players = lineup?.compactMap(\.player), !players.isEmpty else { return nil }
            return Lineup(teamID: id, formation: formation ?? "", starters: players)
        }
    }

    struct Result: Decodable {
        struct Pair: Decodable {
            let home, away: Int?
            var score: Score? {
                guard let home, let away else { return nil }
                return Score(home: home, away: away)
            }
        }
        let fullTime, halfTime: Pair?
    }

    struct Incident: Decodable {
        struct Side: Decodable { let id: Int? }
        let minute, injuryTime: Int?
        let team: Side?
        let scorer, player, playerIn, playerOut: Person?
        let card: String?

        func event(kind: EventKind, index: Int) -> MatchEvent? {
            guard let minute, let side = team?.id else { return nil }
            let actor = kind == .substitution ? playerOut : (scorer ?? player)
            return MatchEvent(id: index, minute: minute, addedMinute: injuryTime, teamID: side, kind: kind,
                              player: actor?.player, incomingPlayer: playerIn?.player)
        }
    }

    struct Match: Decodable {
        let id: Int
        let utcDate: Date
        let lastUpdated: Date?
        let status: String
        let minute: Int?
        let competition: Competition
        let homeTeam, awayTeam: Club
        let score: Result?
        let goals, bookings, substitutions: [Incident]?

        func summary(received: Date) -> FootballMatch? {
            guard let league = competition.league, let home = homeTeam.team(in: league),
                  let away = awayTeam.team(in: league) else { return nil }
            let state: MatchStatus
            switch status {
            case "SCHEDULED", "TIMED": state = .scheduled
            case "IN_PLAY", "LIVE": state = .inPlay
            case "PAUSED": state = .halfTime
            case "FINISHED", "AWARDED": state = .finished
            case "SUSPENDED": state = .suspended
            case "POSTPONED": state = .postponed
            case "CANCELLED": state = .cancelled
            default: state = .unknown
            }
            return FootballMatch(id: id, leagueID: league, home: home, away: away, kickoff: utcDate,
                status: state, minute: minute, score: score?.fullTime?.score, updatedAt: lastUpdated ?? received,
                halfTimeScore: score?.halfTime?.score)
        }

        func detail(received: Date) throws -> MatchDetail {
            guard let match = summary(received: received) else { throw FootballDataError.matchNotFound(id) }
            var events: [MatchEvent] = []
            func append(_ incident: Incident, _ kind: EventKind) {
                if let event = incident.event(kind: kind, index: events.count),
                   event.teamID == match.home.id || event.teamID == match.away.id { events.append(event) }
            }
            for goal in goals ?? [] { append(goal, .goal) }
            for booking in bookings ?? [] {
                switch booking.card {
                case "YELLOW": append(booking, .yellowCard)
                case "RED", "YELLOW_RED": append(booking, .redCard)
                default: continue
                }
            }
            for sub in substitutions ?? [] { append(sub, .substitution) }
            events.sort { ($0.minute, $0.addedMinute ?? 0, $0.id) < ($1.minute, $1.addedMinute ?? 0, $1.id) }
            return MatchDetail(match: match, events: events, lineups: [homeTeam.starters, awayTeam.starters].compactMap { $0 },
                               statistics: [])
        }
    }

    struct Matches: Decodable { let matches: [Match] }

    struct Teams: Decodable { let competition: Competition; let teams: [Club] }

    struct Standings: Decodable {
        struct Group: Decodable {
            struct Row: Decodable {
                let position, playedGames, won, draw, lost, goalDifference, points: Int
                let team: Club
                func standing(in league: LeagueID) -> Standing? {
                    guard let club = team.team(in: league) else { return nil }
                    return Standing(rank: position, team: club, played: playedGames, won: won, drawn: draw,
                                    lost: lost, goalDifference: goalDifference, points: points)
                }
            }
            let type: String
            let table: [Row]
        }
        let competition: Competition
        let standings: [Group]
    }
}
