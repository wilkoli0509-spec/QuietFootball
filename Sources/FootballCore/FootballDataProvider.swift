import Foundation

public protocol FootballDataProvider: Sendable {
    func matches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch]
    func cachedMatches(on day: DateInterval) async -> [FootballMatch]?
    func standings(for leagueID: LeagueID) async throws -> [Standing]
    func matchDetail(id: Int) async throws -> MatchDetail
    func teams() async throws -> [Team]
    func playerProfile(_ player: Player, teamID: Int) async -> Player
}
public extension FootballDataProvider {
    func playerProfile(_ player: Player, teamID: Int) async -> Player { player }
    func cachedMatches(on day: DateInterval) async -> [FootballMatch]? { nil }
}

public enum FootballDataError: Error, Equatable { case matchNotFound(Int) }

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
    public static let matchDayOffsets = -90...90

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
