import Foundation

public struct APIFootballDataProvider: FootballDataProvider {
    public static let chineseNames = Dictionary(uniqueKeysWithValues: MockFootballDataProvider.sampleTeams.compactMap { team -> (Int, String)? in
        guard let id = UserDefaultsFavoritesRepository.legacyToAPI[team.id], let name = team.name.zhHansName else { return nil }
        return (id, name)
    })
    private let client: APIFootballClient
    public init(key: String) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        client = APIFootballClient(key: key, directory: caches.appendingPathComponent("api-football-v3"))
    }
    init(client: APIFootballClient) { self.client = client }

    private static func dateString(_ date: Date) -> String {
        let c = FootballCalendar.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    // A partial outage in one competition should not discard the other four.
    private func byLeague<T>(_ load: (LeagueID) async throws -> [T]) async throws -> [T] {
        var result = [T]()
        var hadFailure = false
        var lastError: Error = APIReadError.unavailable
        for league in LeagueID.allCases {
            try Task.checkCancellation()
            do {
                result += try await load(league)
            } catch {
                hadFailure = true
                lastError = error
            }
        }
        if hadFailure && result.isEmpty { throw lastError }
        return result
    }
    public func matches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        guard interval.duration > 0, teamIDs?.isEmpty != true else { return [] }
        let first = Self.dateString(interval.start)
        let last = Self.dateString(interval.end.addingTimeInterval(-1))
        let matches: [FootballMatch] = try await byLeague { league in
            var query = ["league": String(league.apiID), "season": "2025", "timezone": "Asia/Shanghai"]
            if first == last { query["date"] = first }
            else {
                // The 15-day favorites view costs five range queries instead of 75 day queries.
                query["from"] = first
                query["to"] = last
            }
            let fixtures = try await client.snapshotRows(APIFixture.self, path: "fixtures", query: query) { saved in
                saved.addingTimeInterval(interval.end <= saved ? 86_400 : 900)
            }
            return fixtures.rows.compactMap { $0.domain(at: fixtures.received) }.filter { match in
                match.leagueID == league && match.kickoff >= interval.start && match.kickoff < interval.end &&
                (teamIDs.map { $0.contains(match.home.id) || $0.contains(match.away.id) } ?? true)
            }
        }
        return matches.sorted { ($0.kickoff, $0.id) < ($1.kickoff, $1.id) }
    }
    public func standings(for leagueID: LeagueID) async throws -> [Standing] {
        let response = try await client.rows(APIStandings.self, path: "standings",
            query: ["league": String(leagueID.apiID), "season": "2025"]) { saved in
                FootballCalendar.day(offset: 0, relativeTo: saved).end
            }
        return response.filter { $0.league.id == leagueID.apiID && $0.league.season == 2025 }
            .flatMap { $0.league.standings.flatMap { $0 } }.map { $0.domain(in: leagueID) }
            .sorted { $0.rank < $1.rank }
    }
    public func teams() async throws -> [Team] {
        // Reuse the season's standings snapshots and their real team IDs.
        try await byLeague { league in try await standings(for: league).map(\.team) }
    }
    public func matchDetail(id: Int) async throws -> MatchDetail {
        let fixtures = try await client.snapshotRows(APIFixture.self, path: "fixtures", query: ["id": String(id)]) {
            $0.addingTimeInterval(600)
        }
        guard let match = fixtures.rows.first(where: { $0.fixture.id == id })?.domain(at: fixtures.received) else {
            throw FootballDataError.matchNotFound(id)
        }
        let query = ["fixture": String(id)]
        let expiry: @Sendable (Date) -> Date = { $0.addingTimeInterval(match.status == .finished ? 86_400 : 600) }
        let events = try? await client.rows(APIEvent.self, path: "fixtures/events", query: query, expires: expiry)
        let lineups = try? await client.rows(APILineup.self, path: "fixtures/lineups", query: query, expires: expiry)
        let stats = try? await client.rows(APIStatistics.self, path: "fixtures/statistics", query: query, expires: expiry)
        return MatchDetail(match: match, events: (events ?? []).enumerated().compactMap { $0.element.domain(index: $0.offset) },
                           lineups: (lineups ?? []).compactMap(\.domain), statistics: APIStatistics.rows(stats ?? [], match: match))
    }
}
