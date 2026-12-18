import Foundation

public protocol FootballDataProvider: Sendable {
    func matches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch]
    func refreshMatches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch]
    func refreshMatchDetail(id: Int) async throws -> MatchDetail
    func cachedMatches(on day: DateInterval) async -> [FootballMatch]?
    func cachedMatchDetail(id: Int) async -> MatchDetail?
    func standings(for leagueID: LeagueID) async throws -> [Standing]
    func matchDetail(id: Int) async throws -> MatchDetail
    func cachedTeams() async -> [Team]?
    func teams() async throws -> [Team]
    func playerProfile(_ player: Player, teamID: Int) async -> Player
}
public extension FootballDataProvider {
    func playerProfile(_ player: Player, teamID: Int) async -> Player { player }
    func refreshMatches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        try await matches(in: interval, teamIDs: teamIDs)
    }
    func refreshMatchDetail(id: Int) async throws -> MatchDetail { try await matchDetail(id: id) }
    func cachedMatches(on day: DateInterval) async -> [FootballMatch]? { nil }
    func cachedMatchDetail(id: Int) async -> MatchDetail? { nil }
    func cachedTeams() async -> [Team]? { nil }
}

public enum FootballDataError: Error, Equatable {
    case matchNotFound(Int)
    case competitionUnavailable(LeagueID)
}

public enum FootballCalendar {
    // V0.1 Chinese football match-day definition is always Asia/Shanghai.
    public static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return value
    }
    public static func day(offset: Int, relativeTo now: Date) -> DateInterval {
        let start = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!
        let end = calendar.date(byAdding: .day, value: 1, to: start)!
        return DateInterval(start: start, end: end)
    }
    // All three visible days share a single provider query anchored to Beijing today.
    public static func nearbyMatchDays(relativeTo now: Date) -> DateInterval {
        DateInterval(start: day(offset: -1, relativeTo: now).start,
                     end: day(offset: 1, relativeTo: now).end)
    }
    public static let matchDayOffsets = -90...90

    public static func matchDayOffset(from now: Date, to date: Date) -> Int {
        let local = calendar
        let difference = local.dateComponents([.day], from: local.startOfDay(for: now),
                                              to: local.startOfDay(for: date)).day ?? 0
        return min(matchDayOffsets.upperBound, max(matchDayOffsets.lowerBound, difference))
    }

    public static func matchDayTitle(offset: Int, date: Date) -> String {
        switch offset {
        case -1: return "昨天"
        case 0: return "今天"
        case 1: return "明天"
        default: return ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][calendar.component(.weekday, from: date) - 1]
        }
    }

    public static func followingWindow(relativeTo now: Date) -> DateInterval {
        DateInterval(start: day(offset: -7, relativeTo: now).start,
                     end: day(offset: 8, relativeTo: now).start)
    }
}
public enum ScoreRefreshPolicy {
    // The free feed can report kickoffs and full time late. Keep checking today even
    // if the last snapshot had no live matches. Also follow late games across midnight.
    public static func listInterval(day: DateInterval, matches: [FootballMatch], now: Date) -> TimeInterval? {
        if matches.contains(where: { $0.status.isLive && !needsResultRefresh($0, now: now) }) { return 45 }
        let today = FootballCalendar.day(offset: 0, relativeTo: now)
        if day.start == today.start { return 60 }
        if day.end == today.start && matches.contains(where: {
            $0.status == .scheduled && now.timeIntervalSince($0.kickoff) >= 0 && now.timeIntervalSince($0.kickoff) < 4 * 3_600
        }) { return 60 }
        return nil
    }

    public static func detailInterval(status: MatchStatus?, kickoff: Date?, now: Date) -> TimeInterval? {
        guard let status else { return 60 }
        if status == .finished || status == .cancelled { return nil }
        if status == .scheduled, let kickoff {
            return kickoff.timeIntervalSince(now) <= 300 ? 60 : 300
        }
        return CachePolicy.matchTTL(status: status)
    }
}

public enum CachePolicy {
    public static func matchTTL(status: MatchStatus) -> TimeInterval {
        if status.isLive { return 45 }
        switch status {
        case .finished: return 21_600 // six hours; post-match corrections remain possible
        case .scheduled: return 300
        case .postponed, .cancelled, .suspended: return 300
        default: return 45
        }
    }
    public static let standings: TimeInterval = 600
    public static let profile: TimeInterval = 86_400
    public static let transfers: TimeInterval = 2_700
}
