import Foundation

extension LeagueID {
    var competitionCode: String? {
        switch self {
        case .premierLeague: return "PL"
        case .laLiga: return "PD"
        case .bundesliga: return "BL1"
        case .serieA: return "SA"
        case .ligue1: return "FL1"
        case .championsLeague: return "CL"
        case .chineseSuperLeague, .chineseFACup: return nil
        }
    }
}

// Transport models for football-data.org v4; null scores and folded match details are normal.
enum FootballDataV4 {
    struct Competition: Decodable {
        let code: String
        let emblem: String?
        var league: LeagueID? { LeagueID.footballDataCompetitions.first { $0.competitionCode == code } }
    }

    struct Person: Decodable {
        let id: Int?
        struct Contract: Decodable { let until: String? }
        struct CurrentTeam: Decodable { let id: Int?; let contract: Contract? }
        let name, position, dateOfBirth, nationality: String?
        let shirtNumber: Int?
        let height: Int?
        let contract: Contract?
        let currentTeam: CurrentTeam?

        // A folded or malformed optional profile field must not discard a match's other players.
        private enum CodingKeys: String, CodingKey { case id, name, position, dateOfBirth, nationality, shirtNumber, contract, currentTeam, height }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try? values.decode(Int.self, forKey: .id)
            name = try? values.decode(String.self, forKey: .name)
            position = try? values.decode(String.self, forKey: .position)
            dateOfBirth = try? values.decode(String.self, forKey: .dateOfBirth)
            nationality = try? values.decode(String.self, forKey: .nationality)
            shirtNumber = (try? values.decode(Int.self, forKey: .shirtNumber))
                ?? (try? values.decode(String.self, forKey: .shirtNumber)).flatMap { Int($0) }
            height = try? values.decode(Int.self, forKey: .height)
            contract = try? values.decode(Contract.self, forKey: .contract)
            currentTeam = try? values.decode(CurrentTeam.self, forKey: .currentTeam)
        }

        var player: Player? {
            guard let id, let name else { return nil }
            let role: Position?
            switch position?.lowercased() {
            case "goalkeeper": role = .goalkeeper
            case let p? where p.contains("back") || p == "defence" || p == "defender": role = .defender
            case let p? where p.contains("midfield"): role = .midfielder
            case let p? where p.contains("forward") || p.contains("winger") || p == "offence" || p == "attack" || p == "striker": role = .forward
            default: role = nil
            }
            var result = Player(id: id, officialName: name, zhHansName: nil, nationality: nationality, position: role,
                          shirtNumber: shirtNumber, dateOfBirth: dateOfBirth, contractUntil: contract?.until ?? currentTeam?.contract?.until)
            if let height, (130...225).contains(height) { result.heightCM = height }
            return result
        }
    }

    struct Club: Decodable {
        let id: Int?
        let name, shortName, formation, crest, clubColors: String?
        let lineup, bench, squad: [Person]?
        func team(in league: LeagueID) -> Team? {
            guard let id, let name else { return nil }
            let url = crest.flatMap { URL(string: $0) }
            return Team(id: id, leagueID: league, name: FootballEntityName(id: id, officialName: name,
                zhHansName: FootballDataClubIDs.chineseNames[id], shortName: shortName ?? name),
                crestURL: url?.scheme?.lowercased() == "https" && url?.host != nil ? url : nil, clubColors: clubColors)
        }
        var starters: Lineup? {
            let players = lineup?.compactMap(\.player) ?? []
            let subs = bench?.compactMap(\.player)
            guard let id, !players.isEmpty || subs?.isEmpty == false else { return nil }
            return Lineup(teamID: id, formation: formation ?? "", starters: players, substitutes: subs)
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
        let scorer, assist, player, playerIn, playerOut: Person?
        let card: String?

        func event(kind: EventKind, index: Int) -> MatchEvent? {
            guard let minute, let side = team?.id else { return nil }
            let actor = kind == .substitution ? playerOut : (scorer ?? player)
            return MatchEvent(id: index, minute: minute, addedMinute: injuryTime, teamID: side, kind: kind,
                              player: actor?.player, incomingPlayer: playerIn?.player, assist: assist?.player)
        }
    }

    struct Match: Decodable {
        struct Season: Decodable { let startDate: String? }
        let season: Season?
        let matchday: Int?
        let stage, venue: String?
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
                halfTimeScore: score?.halfTime?.score, matchday: matchday, stage: stage,
                seasonStartYear: season?.startDate.flatMap { Int($0.prefix(4)) })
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
                               statistics: [], venue: venue)
        }
    }

    struct Matches: Decodable { let matches: [Match] }

    struct Teams: Decodable { let competition: Competition; let teams: [Club] }

    struct Standings: Decodable {
        struct Season: Decodable {
            let startDate, endDate: String?
            var label: String? {
                guard let start = startDate.flatMap({ Int($0.prefix(4)) }),
                      let end = endDate.flatMap({ Int($0.prefix(4)) }),
                      end == start || end == start + 1 else { return nil }
                return start == end ? String(start) : "\(start)/\(String(end).suffix(2))"
            }
        }
        let season: Season?
        struct Group: Decodable {
            struct Row: Decodable {
                let position, playedGames, won, draw, lost, goalDifference, points: Int
                let team: Club
                let goalsFor, goalsAgainst: Int?
                func standing(in league: LeagueID, season: String? = nil, emblem: URL? = nil) -> Standing? {
                    guard let club = team.team(in: league) else { return nil }
                    return Standing(rank: position, team: club, played: playedGames, won: won, drawn: draw,
                                    lost: lost, goalDifference: goalDifference, points: points,
                                    goalsFor: goalsFor, goalsAgainst: goalsAgainst, seasonLabel: season,
                                    competitionEmblem: emblem)
                }
            }
            let type: String
            let table: [Row]
        }
        let competition: Competition
        let standings: [Group]
    }
}
