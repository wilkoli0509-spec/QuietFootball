import Foundation

// Keep the European source and its IDs. The optional China relay supplements it
// without blocking European-only queries or replacing real fixtures with examples.
public struct CompetitionFootballProvider: FootballDataProvider {
    private let europe: any FootballDataProvider
    private let china: (any FootballDataProvider)?
    public var hasChinaFeed: Bool { china != nil }

    public init(europe: any FootballDataProvider, china: (any FootballDataProvider)? = nil) {
        self.europe = europe
        self.china = china
    }

    public func cachedMatches(on day: DateInterval) async -> [FootballMatch]? {
        async let a = europe.cachedMatches(on: day)
        async let b = china?.cachedMatches(on: day)
        let (euro, domestic) = await (a, b)
        if euro == nil && domestic == nil { return nil }
        return Self.sorted((euro ?? []) + (domestic ?? []))
    }

    public func matches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        try await query(in: interval, teamIDs: teamIDs, competition: nil, fresh: false)
    }

    public func refreshMatches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        try await query(in: interval, teamIDs: teamIDs, competition: nil, fresh: true)
    }

    public func browseMatchDay(_ day: DateInterval, relativeTo now: Date, competition: LeagueID?) async throws -> [FootballMatch] {
        if let source = europe as? FootballDataOrgProvider,
           competition?.isChinaCompetition != true, competition != nil || china == nil {
            let rows = try await source.browseMatchDay(day, relativeTo: now)
            return rows.filter { competition == nil || $0.leagueID == competition }
        }
        return try await query(in: day, competition: competition, fresh: false)
    }

    public func query(in interval: DateInterval, teamIDs: Set<Int>? = nil,
                      competition: LeagueID?, fresh: Bool) async throws -> [FootballMatch] {
        let europeanIDs = teamIDs.map { Set($0.filter { !ChinaFootballProvider.ownsTeamID($0) }) }
        let chineseIDs = teamIDs.map { Set($0.filter { ChinaFootballProvider.ownsTeamID($0) }) }
        if let competition {
            if competition.isChinaCompetition {
                guard let china else { throw FootballDataError.competitionUnavailable(competition) }
                return try await Self.fetch(china, in: interval, teams: chineseIDs, fresh: fresh)
                    .filter { $0.leagueID == competition }
            }
            return try await Self.fetch(europe, in: interval, teams: europeanIDs, fresh: fresh)
                .filter { $0.leagueID == competition }
        }
        guard let china, chineseIDs?.isEmpty != true else {
            return try await Self.fetch(europe, in: interval, teams: europeanIDs, fresh: fresh)
        }
        if europeanIDs?.isEmpty == true {
            return try await Self.fetch(china, in: interval, teams: chineseIDs, fresh: fresh)
        }
        async let domestic = Self.outcome(china, in: interval, teams: chineseIDs, fresh: fresh)
        do {
            let primary = try await Self.fetch(europe, in: interval, teams: europeanIDs, fresh: fresh)
            let extra = await domestic
            try Task.checkCancellation()
            switch extra {
            case .success(let matches):
                return Self.sorted(primary + matches)
            case .failure(let error):
                let fallback = await china.cachedMatches(on: interval)?.filter { match in
                    chineseIDs.map { $0.contains(match.home.id) || $0.contains(match.away.id) } ?? true
                }
                try Task.checkCancellation()
                if primary.isEmpty && fallback == nil { throw error }
                return Self.sorted(primary + (fallback ?? []))
            }
        } catch {
            try Task.checkCancellation()
            if case .success(let matches) = await domestic, !matches.isEmpty { return Self.sorted(matches) }
            throw error
        }
    }

    private static func outcome(_ provider: any FootballDataProvider, in interval: DateInterval,
                                teams: Set<Int>?, fresh: Bool) async -> Result<[FootballMatch], Error> {
        do { return .success(try await fetch(provider, in: interval, teams: teams, fresh: fresh)) }
        catch { return .failure(error) }
    }

    private static func fetch(_ provider: any FootballDataProvider, in interval: DateInterval,
                              teams: Set<Int>?, fresh: Bool) async throws -> [FootballMatch] {
        guard teams?.isEmpty != true else { return [] }
        if fresh { return try await provider.refreshMatches(in: interval, teamIDs: teams) }
        return try await provider.matches(in: interval, teamIDs: teams)
    }

    private static func sorted(_ matches: [FootballMatch]) -> [FootballMatch] {
        matches.sorted { ($0.kickoff, $0.id) < ($1.kickoff, $1.id) }
    }

    public func standings(for leagueID: LeagueID) async throws -> [Standing] {
        guard leagueID.hasStandings else { return [] }
        if !leagueID.isChinaCompetition { return try await europe.standings(for: leagueID) }
        guard let china else { throw FootballDataError.competitionUnavailable(leagueID) }
        return try await china.standings(for: leagueID)
    }

    public func cachedTeams() async -> [Team]? {
        async let a = europe.cachedTeams()
        async let b = china?.cachedTeams()
        let (primary, supplemental) = await (a, b)
        let teams = (primary ?? []) + (supplemental ?? [])
        return teams.isEmpty ? nil : teams
    }

    public func teams() async throws -> [Team] {
        async let main = europe.teams()
        async let supplemental = try? china?.teams()
        let extra = await supplemental
        do {
            let teams = try await main
            try Task.checkCancellation()
            return teams + (extra ?? [])
        } catch {
            try Task.checkCancellation()
            if let extra, !extra.isEmpty { return extra }
            throw error
        }
    }

    public func cachedMatchDetail(id: Int) async -> MatchDetail? {
        if ChinaFootballProvider.ownsMatchID(id) { return await china?.cachedMatchDetail(id: id) }
        return await europe.cachedMatchDetail(id: id)
    }

    public func matchDetail(id: Int) async throws -> MatchDetail {
        if !ChinaFootballProvider.ownsMatchID(id) { return try await europe.matchDetail(id: id) }
        guard let china else { throw FootballDataError.matchNotFound(id) }
        return try await china.matchDetail(id: id)
    }

    public func refreshMatchDetail(id: Int) async throws -> MatchDetail {
        if !ChinaFootballProvider.ownsMatchID(id) { return try await europe.refreshMatchDetail(id: id) }
        guard let china else { throw FootballDataError.matchNotFound(id) }
        return try await china.refreshMatchDetail(id: id)
    }

    public func playerProfile(_ player: Player, teamID: Int) async -> Player {
        if ChinaFootballProvider.ownsTeamID(teamID) {
            return await china?.playerProfile(player, teamID: teamID) ?? player
        }
        return await europe.playerProfile(player, teamID: teamID)
    }
}


extension CompetitionFootballProvider: MatchHistorySource {
    public func cachedForm(before match: FootballMatch, teamID: Int) async -> [FootballMatch]? {
        let provider: (any FootballDataProvider)? = match.leagueID.isChinaCompetition ? china : europe
        return await (provider as? any MatchHistorySource)?.cachedForm(before: match, teamID: teamID)
    }

    public func history(before match: FootballMatch, teamID: Int?) async throws -> [FootballMatch] {
        let source: (any FootballDataProvider)? = match.leagueID.isChinaCompetition ? china : europe
        guard let available = source as? any MatchHistorySource else { return [] }
        return try await available.history(before: match, teamID: teamID)
    }
}
