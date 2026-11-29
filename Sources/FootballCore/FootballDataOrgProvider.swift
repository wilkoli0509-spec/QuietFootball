import Foundation

public struct FootballDataOrgProvider: FootballDataProvider {
    private let client: FootballDataClient
    private let clock: @Sendable () -> Date
    public init(token: String) {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        client = FootballDataClient(token: token, directory: base.appendingPathComponent("football-data-v4"))
        clock = { Date() }
    }
    init(client: FootballDataClient, clock: @escaping @Sendable () -> Date) {
        self.client = client
        self.clock = clock
    }

    public func matches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        guard interval.duration > 0, teamIDs?.isEmpty != true else { return [] }
        let now = clock()
        let threeDays = DateInterval(start: FootballCalendar.day(offset: -1, relativeTo: now).start,
                                     end: FootballCalendar.day(offset: 1, relativeTo: now).end)
        let window = interval.start >= threeDays.start && interval.end <= threeDays.end ? threeDays : interval
        // v4 filters UTC dates with an exclusive dateTo. Cover the entire Beijing
        // window in one request for the picker, then trim both UTC boundary days locally.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = utc.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        var start = utc.startOfDay(for: window.start)
        let end = utc.date(byAdding: .day, value: 1, to: utc.startOfDay(for: window.end.addingTimeInterval(-1)))!
        var found = [FootballMatch]()
        while start < end {
            let stop = min(end, utc.date(byAdding: .day, value: 10, to: start)!)
            let query = [URLQueryItem(name: "competitions", value: LeagueID.allCases.map(\.competitionCode).joined(separator: ",")),
                         URLQueryItem(name: "dateFrom", value: formatter.string(from: start)),
                         URLQueryItem(name: "dateTo", value: formatter.string(from: stop))]
            let response = try await client.read(FootballDataV4.Matches.self, path: "matches", query: query, ttl: 180)
            found += response.matches.compactMap { $0.summary(received: now) }.filter { match in
                match.kickoff >= interval.start && match.kickoff < interval.end &&
                    (teamIDs.map { $0.contains(match.home.id) || $0.contains(match.away.id) } ?? true)
            }
            start = stop
        }
        return found.sorted { ($0.kickoff, $0.id) < ($1.kickoff, $1.id) }
    }

    public func standings(for leagueID: LeagueID) async throws -> [Standing] {
        let result = try await client.read(FootballDataV4.Standings.self,
            path: "competitions/\(leagueID.competitionCode)/standings", ttl: 4 * 3600)
        guard result.competition.league == leagueID else { throw URLError(.cannotParseResponse) }
        return result.standings.filter { $0.type == "TOTAL" }.flatMap(\.table)
            .compactMap { $0.standing(in: leagueID) }.sorted { $0.rank < $1.rank }
    }

    public func teams() async throws -> [Team] {
        var teams = [Team]()
        for league in LeagueID.allCases { teams += try await standings(for: league).map(\.team) }
        return teams
    }

    public func matchDetail(id: Int) async throws -> MatchDetail {
        let match = try await client.read(FootballDataV4.Match.self, path: "matches/\(id)", ttl: 180)
        guard match.id == id else { throw FootballDataError.matchNotFound(id) }
        return try match.detail(received: clock())
    }
}
