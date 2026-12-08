import Foundation

public struct MockFootballDataProvider: FootballDataProvider {
    public let referenceDate: Date
    public init(referenceDate: Date = Date()) { self.referenceDate = referenceDate }
    public static let leagues: [League] = zip(LeagueID.europeanDomesticLeagues,
        ["Premier League", "La Liga", "Bundesliga", "Serie A", "Ligue 1"]
    ).map { id, official in
        League(id: id, name: FootballEntityName(id: id.rawValue, officialName: official,
            zhHansName: FootballEntityLocalization().league(id), shortName: FootballEntityLocalization().league(id)))
    }
    public static let sampleTeams: [Team] = {
        let names: [[(String, String)]] = [
            [("Arsenal", "阿森纳"), ("Chelsea", "切尔西"), ("Liverpool", "利物浦"),
             ("Manchester City", "曼城"), ("Manchester United", "曼联")],
            [("Real Madrid", "皇家马德里"), ("Barcelona", "巴塞罗那"),
             ("Atletico Madrid", "马德里竞技"), ("Athletic Club", "毕尔巴鄂竞技")],
            [("Bayern Munich", "拜仁慕尼黑"), ("Borussia Dortmund", "多特蒙德"),
             ("Bayer Leverkusen", "勒沃库森"), ("RB Leipzig", "莱比锡")],
            [("Inter", "国际米兰"), ("AC Milan", "AC米兰"), ("Juventus", "尤文图斯"), ("Napoli", "那不勒斯")],
            [("Paris Saint-Germain", "巴黎圣日耳曼"), ("Marseille", "马赛"), ("Monaco", "摩纳哥"), ("Lyon", "里昂")]
        ]
        return LeagueID.europeanDomesticLeagues.enumerated().flatMap { index, league in
            names[index].enumerated().map { offset, names in
                let id = league.rawValue * 100 + offset + 1
                return Team(id: id, leagueID: league, name: FootballEntityName(
                    id: id, officialName: names.0, zhHansName: names.1, shortName: names.1))
            }
        }
    }()
    public func teams() async throws -> [Team] { Self.sampleTeams }
    public func matches(in interval: DateInterval, teamIDs: Set<Int>? = nil) async throws -> [FootballMatch] {
        try Task.checkCancellation()
        return allMatches.filter {
            $0.kickoff >= interval.start && $0.kickoff < interval.end &&
            (teamIDs == nil || teamIDs!.contains($0.home.id) || teamIDs!.contains($0.away.id))
        }.sorted { $0.kickoff == $1.kickoff ? $0.id < $1.id : $0.kickoff < $1.kickoff }
    }
    private var allMatches: [FootballMatch] {
        (-1...1).flatMap { offset in
            LeagueID.europeanDomesticLeagues.flatMap { league in
                let teams = Self.sampleTeams.filter { $0.leagueID == league }
                return (0..<2).map { pair in
                    let start = FootballCalendar.day(offset: offset, relativeTo: referenceDate).start
                    let kickoff = FootballCalendar.calendar.date(byAdding: .minute,
                        value: 21 * 60 + pair * 90, to: start)!
                    // Fixed synthetic states for predictable previews; not real fixtures or results.
                    let status: MatchStatus = offset < 0 ? .finished :
                        (offset == 0 && pair == 0 ? .secondHalf : .scheduled)
                    return FootballMatch(id: (offset + 2) * 1000 + league.rawValue * 10 + pair,
                        leagueID: league, home: teams[pair * 2], away: teams[pair * 2 + 1],
                        kickoff: kickoff, status: status, minute: status.isLive ? 67 : nil,
                        score: status == .scheduled ? nil : Score(home: 2, away: 1), updatedAt: referenceDate,
                        matchday: 15 + offset, stage: "REGULAR_SEASON")
                }
            }
        }
    }
    public func standings(for leagueID: LeagueID) async throws -> [Standing] {
        try Task.checkCancellation()
        return Self.sampleTeams.filter { $0.leagueID == leagueID }.enumerated().map { index, team in
            Standing(rank: index + 1, team: team, played: 6, won: 5 - index, drawn: 1,
                lost: index, goalDifference: 10 - index * 3, points: (5 - index) * 3 + 1)
        }
    }
    private func lineup(for team: Team) -> Lineup {
        let positions: [Position] = [.goalkeeper] + Array(repeating: .defender, count: 4) +
            Array(repeating: .midfielder, count: 3) + Array(repeating: .forward, count: 3)
        return Lineup(teamID: team.id, formation: "4-3-3", starters: positions.enumerated().map { i, position in
            Player(id: team.id * 100 + i + 1, officialName: "Demo Player \(team.id)-\(i + 1)",
                zhHansName: i == 10 ? nil : "示例球员\(i + 1)", nationality: "GB", position: position)
        })
    }
    public func matchDetail(id: Int) async throws -> MatchDetail {
        try Task.checkCancellation()
        guard let match = allMatches.first(where: { $0.id == id }) else { throw FootballDataError.matchNotFound(id) }
        guard match.status != .scheduled else { return MatchDetail(match: match, events: [], lineups: [], statistics: []) }
        let home = lineup(for: match.home), away = lineup(for: match.away)
        return MatchDetail(match: match, events: [
            MatchEvent(id: 1, minute: 12, addedMinute: nil, teamID: match.home.id, kind: .goal,
                player: home.starters[9], incomingPlayer: nil),
            MatchEvent(id: 2, minute: 28, addedMinute: nil, teamID: match.away.id, kind: .goal,
                player: away.starters[10], incomingPlayer: nil),
            MatchEvent(id: 3, minute: 40, addedMinute: nil, teamID: match.away.id, kind: .yellowCard,
                player: away.starters[2], incomingPlayer: nil),
            MatchEvent(id: 4, minute: 53, addedMinute: nil, teamID: match.home.id, kind: .goal,
                player: home.starters[8], incomingPlayer: nil),
            MatchEvent(id: 5, minute: 60, addedMinute: nil, teamID: match.home.id, kind: .substitution,
                player: home.starters[6], incomingPlayer: Player(id: match.home.id * 100 + 12,
                    officialName: "Demo Substitute", zhHansName: "示例替补", nationality: "GB", position: .midfielder)),
            MatchEvent(id: 6, minute: 65, addedMinute: nil, teamID: match.away.id, kind: .redCard,
                player: away.starters[3], incomingPlayer: nil)
        ], lineups: [home, away], statistics: [
            MatchStatistic(kind: .possession, home: 56, away: 44),
            MatchStatistic(kind: .shots, home: 12, away: 7),
            MatchStatistic(kind: .shotsOnTarget, home: 5, away: 3),
            MatchStatistic(kind: .corners, home: 6, away: 2),
            MatchStatistic(kind: .fouls, home: 8, away: 11)
        ])
    }
}
