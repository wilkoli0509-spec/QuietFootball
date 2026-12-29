import Foundation

// IDs belong to our domain. Future backend adapters map supplier IDs to these IDs.
public enum LeagueID: Int, CaseIterable, Codable, Sendable, Identifiable {
    // Keep the original raw IDs stable for serialized fixtures and existing installs.
    case premierLeague = 1, laLiga, bundesliga, serieA, ligue1
    case championsLeague = 6, chineseSuperLeague, chineseFACup
    public var id: Int { rawValue }
    public static let europeanDomesticLeagues: [Self] = [.premierLeague, .laLiga, .bundesliga, .serieA, .ligue1]
    public static let footballDataCompetitions = europeanDomesticLeagues + [.championsLeague]
    public var isChinaCompetition: Bool { self == .chineseSuperLeague || self == .chineseFACup }
    public var hasStandings: Bool { self != .chineseFACup }
}
public struct FootballEntityName: Codable, Hashable, Sendable {
    public let id: Int
    public let officialName: String
    public let zhHansName: String?
    public let shortName: String?
    public init(id: Int, officialName: String, zhHansName: String? = nil, shortName: String? = nil) {
        self.id = id; self.officialName = officialName
        self.zhHansName = zhHansName; self.shortName = shortName
    }
}
public struct League: Identifiable, Codable, Hashable, Sendable {
    public let id: LeagueID
    public let name: FootballEntityName
}
public struct Team: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let leagueID: LeagueID
    public let name: FootballEntityName
    public var crestURL: URL? = nil
    public var clubColors: String? = nil
}
public enum Position: String, Codable, Sendable {
    case goalkeeper, defender, midfielder, forward
}
public struct Player: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let officialName: String
    public let zhHansName: String?
    public let nationality: String? // Country name or region code supplied by the source.
    public let position: Position?
    public var shirtNumber: Int? = nil
    public let photoURL: URL?
    public let dateOfBirth: String?
    public let contractUntil: String?
    public var heightCM: Int? = nil
    public init(id: Int, officialName: String, zhHansName: String?, nationality: String?,
                position: Position?, photoURL: URL? = nil, shirtNumber: Int? = nil,
                dateOfBirth: String? = nil, contractUntil: String? = nil) {
        self.id = id; self.officialName = officialName; self.zhHansName = zhHansName
        self.nationality = nationality; self.position = position; self.photoURL = photoURL
        self.shirtNumber = shirtNumber.flatMap { $0 > 0 ? $0 : nil }
        self.dateOfBirth = PlayerProfileDate.valid(dateOfBirth)
        self.contractUntil = PlayerProfileDate.valid(contractUntil, allowMonth: true)
    }
}
public enum MatchStatus: String, Codable, Sendable, CaseIterable {
    case scheduled, firstHalf, halfTime, secondHalf, extraTime, penalties
    case finished, postponed, cancelled, suspended, inPlay, unknown
    public var isLive: Bool {
        [.inPlay, .firstHalf, .halfTime, .secondHalf, .extraTime, .penalties].contains(self)
    }
}
public struct Score: Codable, Hashable, Sendable {
    public let home: Int
    public let away: Int
}
public struct FootballMatch: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let leagueID: LeagueID
    public let home: Team
    public let away: Team
    public let kickoff: Date
    public let status: MatchStatus
    public let minute: Int?
    public let score: Score?
    public let updatedAt: Date
    public var halfTimeScore: Score? = nil
    public var matchday: Int? = nil
    public var stage: String? = nil
    public var seasonStartYear: Int? = nil
}
public enum EventKind: String, Codable, Sendable { case goal, yellowCard, redCard, substitution }
public struct MatchEvent: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let minute: Int
    public let addedMinute: Int?
    public let teamID: Int
    public let kind: EventKind
    public let player: Player?
    public let incomingPlayer: Player?
    public var assist: Player? = nil
}
public struct Lineup: Codable, Hashable, Sendable {
    public let teamID: Int
    public let formation: String
    public let starters: [Player]
    // Each row contains starter IDs, ordered left to right, from goalkeeper to attack.
    public var pitchRows: [[Int]]? = nil
    public var substitutes: [Player]? = nil
    public var coach: String? = nil
}
public enum StatisticKind: String, Codable, Sendable { case possession, shots, shotsOnTarget, corners, fouls, offsides, yellowCards, passes, passAccuracy }
public struct MatchStatistic: Identifiable, Codable, Hashable, Sendable {
    public var id: StatisticKind { kind }
    public let kind: StatisticKind
    public let home: Int
    public let away: Int
}
public struct MatchDetail: Codable, Sendable {
    public let match: FootballMatch
    public let events: [MatchEvent]
    public let lineups: [Lineup]
    public let statistics: [MatchStatistic]
    public var venue: String? = nil
}
public struct Standing: Identifiable, Codable, Hashable, Sendable {
    public var id: Int { team.id }
    public let rank: Int
    public let team: Team
    public let played: Int
    public let won: Int
    public let drawn: Int
    public let lost: Int
    public let goalDifference: Int
    public let points: Int
    public var goalsFor: Int? = nil
    public var goalsAgainst: Int? = nil
    public var seasonLabel: String? = nil
    public var competitionEmblem: URL? = nil
}
// Domain contract only in Phase 1; no transfer feed/UI is shipped yet.
public struct ConfirmedTransfer: Identifiable, Codable, Sendable {
    public let id: Int
    public let player: Player
    public let fromTeam: Team
    public let toTeam: Team
    public let confirmedAt: Date
}

// Non-final snapshots can survive a failed request; never present them as live
// indefinitely or guess a final score. Keep a buffer for extra time and feed delay.
public extension ScoreRefreshPolicy {
    static func needsResultRefresh(_ match: FootballMatch, now: Date) -> Bool {
        guard now.timeIntervalSince(match.kickoff) >= 4 * 3_600 else { return false }
        return match.status.isLive || match.status == .scheduled || match.status == .unknown
    }
}
