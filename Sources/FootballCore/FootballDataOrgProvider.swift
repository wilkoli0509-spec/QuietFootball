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
    private func queries(for interval: DateInterval, competitions: [LeagueID] = LeagueID.footballDataCompetitions) -> [[URLQueryItem]] {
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
            let query = [URLQueryItem(name: "competitions", value: competitions.compactMap(\.competitionCode).joined(separator: ",")),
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
        // Build 13 had a one-day cache, build 9 a three-day cache. Both requested only the domestic five.
        let windows = [day] + [0, -1, 1].map { offset in
            DateInterval(start: FootballCalendar.day(offset: offset - 1, relativeTo: day.start).start,
                         end: FootballCalendar.day(offset: offset + 1, relativeTo: day.start).end)
        }
        for competitions in [LeagueID.footballDataCompetitions, LeagueID.europeanDomesticLeagues] {
            var newest: (value: FootballDataV4.Matches, received: Date)?
            for window in windows {
                guard let query = queries(for: window, competitions: competitions).first else { continue }
                if let snapshot = await client.cachedWithReceipt(FootballDataV4.Matches.self, path: "matches", query: query),
                   newest.map({ $0.received < snapshot.received }) ?? true {
                    newest = snapshot
                }
            }
            if let newest { return matches(newest.value, in: day, teamIDs: nil) }
        }
        return nil
    }

    // One normal read warms yesterday/today/tomorrow. The existing client limit,
    // disk store and same-URL coalescing also apply to this bounded window.
    public func browseMatchDay(_ day: DateInterval, relativeTo now: Date) async throws -> [FootballMatch] {
        let window = FootballCalendar.nearbyMatchDays(relativeTo: now)
        guard day.start >= window.start, day.end <= window.end else {
            return try await matches(in: day, teamIDs: nil)
        }
        do {
            let rows = try await matches(in: window, teamIDs: nil)
            // A pull-to-refresh or live poll may have written a newer exact-day
            // snapshot while the shared window is still warm. Do not roll it back.
            let latest = await cachedMatches(on: day)
            try Task.checkCancellation()
            return latest ?? rows.filter { $0.kickoff >= day.start && $0.kickoff < day.end }
        } catch {
            try Task.checkCancellation()
            if let snapshot = await cachedMatches(on: day) { return snapshot }
            throw error
        }
    }

    public func matches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        try await matches(in: interval, teamIDs: teamIDs, refresh: false)
    }

    public func refreshMatches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        try await matches(in: interval, teamIDs: teamIDs, refresh: true)
    }

    private func matches(in interval: DateInterval, teamIDs: Set<Int>?, refresh: Bool) async throws -> [FootballMatch] {
        guard interval.duration > 0, teamIDs?.isEmpty != true else { return [] }
        do {
            return try await withThrowingTaskGroup(of: [FootballMatch].self) { group in
                // Transport can overlap; the client still spaces and caps all requests.
                for query in queries(for: interval) {
                    group.addTask {
                        let response = try await client.read(FootballDataV4.Matches.self, path: "matches",
                                                             query: query, ttl: 180, refresh: refresh)
                        return matches(response, in: interval, teamIDs: teamIDs)
                    }
                }
                var found: [FootballMatch] = []
                for try await rows in group { found += rows }
                return found.sorted { ($0.kickoff, $0.id) < ($1.kickoff, $1.id) }
            }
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

    public func standings(for leagueID: LeagueID) async throws -> [Standing] {
        guard let code = leagueID.competitionCode else { return [] }
        let result = try await client.read(FootballDataV4.Standings.self,
            path: "competitions/\(code)/standings", ttl: 4 * 3600)
        guard result.competition.league == leagueID else { throw URLError(.cannotParseResponse) }
        let tables = result.standings.filter { $0.type == "TOTAL" }
        // Never flatten several historical Champions League groups into a fake overall ranking.
        if leagueID == .championsLeague && tables.count != 1 { return [] }
        let emblem = result.competition.emblem.flatMap { URL(string: $0) }
        let secureEmblem = emblem?.scheme?.lowercased() == "https" && emblem?.host != nil ? emblem : nil
        return tables.flatMap(\.table).compactMap {
            $0.standing(in: leagueID, season: result.season?.label, emblem: secureEmblem)
        }.sorted { $0.rank < $1.rank }
    }

    public func cachedTeams() async -> [Team]? {
        var rows: [Team] = []
        for league in LeagueID.europeanDomesticLeagues + [.championsLeague] {
            guard let code = league.competitionCode,
                  let receipt = await client.cachedWithReceipt(FootballDataV4.Teams.self,
                                                               path: "competitions/\(code)/teams"),
                  receipt.value.competition.league == league,
                  clock().timeIntervalSince(receipt.received) <= 7 * 86_400 else { continue }
            rows += receipt.value.teams.compactMap { $0.team(in: league) }
        }
        var seen = Set<Int>()
        let unique = rows.filter { seen.insert($0.id).inserted }
        return unique.isEmpty ? nil : unique
    }

    public func teams() async throws -> [Team] {
        let leagues = LeagueID.europeanDomesticLeagues
        return try await withThrowingTaskGroup(of: (Int, [Team]).self) { group in
            for (index, league) in leagues.enumerated() {
                group.addTask { (index, try await roster(for: league)) }
            }
            group.addTask {
                (leagues.count, (try? await roster(for: .championsLeague)) ?? [])
            }
            var results: [(Int, [Team])] = []
            for try await entry in group { results.append(entry) }
            try Task.checkCancellation()
            var seen = Set<Int>()
            return results.sorted { $0.0 < $1.0 }.flatMap { $0.1 }.filter { seen.insert($0.id).inserted }
        }
    }

    private func roster(for league: LeagueID) async throws -> [Team] {
        guard let code = league.competitionCode else { return [] }
        let response = try await client.read(FootballDataV4.Teams.self,
                                             path: "competitions/\(code)/teams", ttl: 86_400)
        guard response.competition.league == league else { throw URLError(.cannotParseResponse) }
        return response.teams.compactMap { $0.team(in: league) }
    }

    public func playerProfile(_ player: Player, teamID: Int) async -> Player {
        var result = player
        if player.id < 0 {
            guard teamID > 0, player.officialName.split(separator: " ").count >= 2,
                  let club = try? await client.read(FootballDataV4.Club.self, path: "teams/\(teamID)", ttl: CachePolicy.profile),
                  club.id == teamID else { return player }
            let candidates = (club.squad ?? []).compactMap(\.player).filter {
                $0.officialName.compare(player.officialName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }
            guard candidates.count == 1, let bio = candidates.first,
                  bio.shirtNumber == nil || player.shirtNumber == nil || bio.shirtNumber == player.shirtNumber else { return player }
            result = Player(id: player.id, officialName: player.officialName, zhHansName: player.zhHansName,
                            nationality: bio.nationality, position: player.position ?? bio.position,
                            photoURL: player.photoURL, shirtNumber: player.shirtNumber, dateOfBirth: bio.dateOfBirth,
                            contractUntil: bio.contractUntil)
            result.heightCM = bio.heightCM
            return result
        }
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

    public func cachedMatchDetail(id: Int) async -> MatchDetail? {
        guard let snapshot = await client.cachedWithReceipt(FootballDataV4.Match.self, path: "matches/\(id)"),
              snapshot.value.id == id else { return nil }
        return try? snapshot.value.detail(received: snapshot.received)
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

/// Optional history feed. Do not infer past results from future fixtures or live scores.
public protocol MatchHistorySource: Sendable {
    func cachedForm(before match: FootballMatch, teamID: Int) async -> [FootballMatch]?

    func history(before match: FootballMatch, teamID: Int?) async throws -> [FootballMatch]
}

public extension MatchHistorySource {
    func cachedForm(before match: FootballMatch, teamID: Int) async -> [FootballMatch]? { nil }
}

extension FootballDataOrgProvider: MatchHistorySource {
    public func cachedForm(before match: FootballMatch, teamID: Int) async -> [FootballMatch]? {
        guard !match.leagueID.isChinaCompetition, teamID == match.home.id || teamID == match.away.id else { return nil }
        let query = [URLQueryItem(name: "limit", value: "10"), URLQueryItem(name: "status", value: "FINISHED")]
        guard let snapshot = await client.cachedWithReceipt(FootballDataV4.Matches.self, path: "teams/\(teamID)/matches", query: query),
              clock().timeIntervalSince(snapshot.received) < 86400 else { return nil }
        let rows = snapshot.value.matches.compactMap { $0.summary(received: snapshot.received) }
        return match.pastResults(rows, for: teamID, now: clock())
    }

    public func history(before match: FootballMatch, teamID: Int?) async throws -> [FootballMatch] {
        guard !match.leagueID.isChinaCompetition else { return [] }
        let path: String
        var query = [URLQueryItem(name: "limit", value: "10")]
        if let id = teamID {
            guard id == match.home.id || id == match.away.id else { return [] }
            path = "teams/\(id)/matches"
            query.append(URLQueryItem(name: "status", value: "FINISHED"))
        } else {
            path = "matches/\(match.id)/head2head"
        }
        let response = try await client.readWithReceipt(FootballDataV4.Matches.self, path: path, query: query, ttl: 3 * 3600)
        let now = clock()
        guard now.timeIntervalSince(response.received) < 86400 else { throw URLError(.resourceUnavailable) }
        let rows = response.value.matches.compactMap { $0.summary(received: response.received) }
        return match.pastResults(rows, for: teamID, now: now)
    }
}

extension FootballMatch {
    public func pastResults(_ rows: [FootballMatch], for teamID: Int?, now: Date) -> [FootballMatch] {
        var seen = Set<Int>()
        let valid = rows.filter { row in
            guard row.id != id, row.status == .finished, let score = row.score,
                  score.home >= 0, score.away >= 0, row.kickoff < min(kickoff, now) else { return false }
            let sides = Set([row.home.id, row.away.id])
            if let teamID { return sides.contains(teamID) && (teamID == home.id || teamID == away.id) }
            return sides == Set([home.id, away.id])
        }.sorted { ($0.kickoff, $0.updatedAt) > ($1.kickoff, $1.updatedAt) }
        return Array(valid.filter { seen.insert($0.id).inserted }.prefix(5))
    }
}
