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

    // A Beijing day spans two UTC dates. v4 treats dateTo as exclusive.
    private func queries(for interval: DateInterval) -> [[URLQueryItem]] {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = utc.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        var start = utc.startOfDay(for: interval.start)
        let end = utc.date(byAdding: .day, value: 1, to: utc.startOfDay(for: interval.end.addingTimeInterval(-1)))!
        var queries = [[URLQueryItem]]()
        while start < end {
            let stop = min(end, utc.date(byAdding: .day, value: 10, to: start)!)
            let query = [URLQueryItem(name: "competitions", value: LeagueID.allCases.map(\.competitionCode).joined(separator: ",")),
                         URLQueryItem(name: "dateFrom", value: formatter.string(from: start)),
                         URLQueryItem(name: "dateTo", value: formatter.string(from: stop))]
            queries.append(query)
            start = stop
        }
        return queries
    }

    private func matches(_ response: FootballDataV4.Matches, in interval: DateInterval, teamIDs: Set<Int>?) -> [FootballMatch] {
        let received = clock()
        return response.matches.compactMap { $0.summary(received: received) }.filter { match in
            match.kickoff >= interval.start && match.kickoff < interval.end &&
                (teamIDs.map { $0.contains(match.home.id) || $0.contains(match.away.id) } ?? true)
        }.sorted { ($0.kickoff, $0.id) < ($1.kickoff, $1.id) }
    }

    public func cachedMatches(on day: DateInterval) async -> [FootballMatch]? {
        // Also read the three-day cache keys written by build 9 for days they cover.
        let windows = [day] + [0, -1, 1].map { offset in
            DateInterval(start: FootballCalendar.day(offset: offset - 1, relativeTo: day.start).start,
                         end: FootballCalendar.day(offset: offset + 1, relativeTo: day.start).end)
        }
        for window in windows {
            guard let query = queries(for: window).first else { continue }
            if let snapshot = await client.cached(FootballDataV4.Matches.self, path: "matches", query: query) {
                return matches(snapshot, in: day, teamIDs: nil)
            }
        }
        return nil
    }

    public func matches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        try await matches(in: interval, teamIDs: teamIDs, refresh: false)
    }

    public func refreshMatches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        try await matches(in: interval, teamIDs: teamIDs, refresh: true)
    }

    private func matches(in interval: DateInterval, teamIDs: Set<Int>?, refresh: Bool) async throws -> [FootballMatch] {
        guard interval.duration > 0, teamIDs?.isEmpty != true else { return [] }
        var found = [FootballMatch]()
        for query in queries(for: interval) {
            do {
                let response = try await client.read(FootballDataV4.Matches.self, path: "matches", query: query, ttl: 180, refresh: refresh)
                found += matches(response, in: interval, teamIDs: teamIDs)
            } catch {
                try Task.checkCancellation()
                if interval == FootballCalendar.day(offset: 0, relativeTo: interval.start),
                   let cached = await cachedMatches(on: interval) {
                    return cached.filter { match in
                        teamIDs.map { $0.contains(match.home.id) || $0.contains(match.away.id) } ?? true
                    }
                }
                throw error
            }
        }
        return found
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
        for league in LeagueID.allCases {
            let roster = try await client.read(FootballDataV4.Teams.self,
                path: "competitions/\(league.competitionCode)/teams", ttl: 86_400)
            guard roster.competition.league == league else { throw URLError(.cannotParseResponse) }
            teams += roster.teams.compactMap { $0.team(in: league) }
        }
        return teams
    }

    public func playerProfile(_ player: Player, teamID: Int) async -> Player {
        var result = player
        if let person = try? await client.read(FootballDataV4.Person.self, path: "persons/\(player.id)", ttl: CachePolicy.profile),
           let bio = person.player {
            result = result.fillingMissing(from: bio, sameTeam: person.currentTeam?.id == teamID)
        }
        if !Task.isCancelled, result.needsProfileFields,
           let club = try? await client.read(FootballDataV4.Club.self, path: "teams/\(teamID)", ttl: CachePolicy.profile),
           club.id == teamID, let member = club.squad?.first(where: { $0.id == player.id })?.player {
            result = result.fillingMissing(from: member)
        }
        return result
    }

    public func matchDetail(id: Int) async throws -> MatchDetail {
        try await matchDetail(id: id, refresh: false)
    }

    public func refreshMatchDetail(id: Int) async throws -> MatchDetail {
        try await matchDetail(id: id, refresh: true)
    }

    private func matchDetail(id: Int, refresh: Bool) async throws -> MatchDetail {
        let match = try await client.read(FootballDataV4.Match.self, path: "matches/\(id)", ttl: 180, refresh: refresh)
        guard match.id == id else { throw FootballDataError.matchNotFound(id) }
        return try match.detail(received: clock())
    }
}
