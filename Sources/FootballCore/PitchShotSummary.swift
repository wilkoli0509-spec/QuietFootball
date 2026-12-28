import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct PitchShotSummary: Decodable, Sendable {
    public struct Shot: Decodable, Sendable {
        public enum Side: String, Decodable, Sendable { case home, away }
        public let side: Side
        public let x: Double
        public let y: Double
        public let xg: Double
        public let goal: Bool
        public let ownGoal: Bool
    }

    public let matchID: Int
    public let kickoffEpoch: Double
    public let homeScore: Int
    public let awayScore: Int
    public let homeXG: Double
    public let awayXG: Double
    public let shots: [Shot]

    public func matches(_ match: FootballMatch) -> Bool {
        guard match.id == matchID, match.status == .finished, !match.leagueID.isChinaCompetition,
              abs(match.kickoff.timeIntervalSince1970 - kickoffEpoch) < 1,
              let score = match.score, score.home == homeScore, score.away == awayScore,
              (1...250).contains(shots.count),
              shots.allSatisfy({ (0...105).contains($0.x) && (0...68).contains($0.y) && (0...1).contains($0.xg) }) else { return false }
        let normalShots = shots.filter { !$0.ownGoal }
        guard !normalShots.isEmpty else { return false }
        func total(_ side: Shot.Side) -> Double {
            normalShots.filter { $0.side == side }.reduce(0) { $0 + $1.xg }
        }
        return (0...250).contains(homeXG) && (0...250).contains(awayXG) &&
            abs(total(.home) - homeXG) < 0.00001 && abs(total(.away) - awayXG) < 0.00001
    }
}

public struct PitchShotProvider: Sendable {
    private let endpoint: URL

    public init?(endpoint: URL) {
        guard endpoint.scheme?.lowercased() == "https", let host = endpoint.host?.lowercased(),
              !host.trimmingCharacters(in: CharacterSet(charactersIn: ".")).hasSuffix(".pitchapi.dev"),
              host.trimmingCharacters(in: CharacterSet(charactersIn: ".")) != "pitchapi.dev",
              endpoint.user == nil, endpoint.password == nil, endpoint.query == nil, endpoint.fragment == nil
        else { return nil }
        self.endpoint = endpoint
    }

    public func summary(for match: FootballMatch) async -> PitchShotSummary? {
        guard match.status == .finished, match.id > 0, !match.leagueID.isChinaCompetition, match.score != nil else { return nil }
        var request = URLRequest(url: endpoint.appendingPathComponent("v1").appendingPathComponent("match-shots")
            .appendingPathComponent(String(match.id)), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, reply) = try? await URLSession.shared.data(for: request),
              let http = reply as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme?.lowercased() == "https", http.url?.host?.lowercased() == endpoint.host?.lowercased(),
              data.count < 65_536, let result = try? JSONDecoder().decode(PitchShotSummary.self, from: data),
              result.matches(match) else { return nil }
        return result
    }
}

// Only a validated supplement can extend an existing, finished primary fixture.
public struct PitchDetail: Decodable, Sendable {
    let matchID, leagueID, homeID, awayID, homeScore, awayScore: Int
    let kickoffEpoch: Double
    let events: [MatchEvent]
    let lineups: [Lineup]
    let statistics: [MatchStatistic]
    public let summary: PitchShotSummary?

    public func matches(_ m: FootballMatch) -> Bool {
        guard m.status == .finished, m.id == matchID, !m.leagueID.isChinaCompetition,
              m.leagueID.rawValue == leagueID, m.home.id == homeID, m.away.id == awayID, homeID != awayID,
              m.score?.home == homeScore, m.score?.away == awayScore,
              abs(m.kickoff.timeIntervalSince1970 - kickoffEpoch) < 1 else { return false }
        let teams = [homeID, awayID]
        func valid(_ p: Player) -> Bool {
            guard p.id < 0, !p.officialName.isEmpty else { return false }
            guard let url = p.photoURL else { return true }
            return url.absoluteString.range(of: #"^https://cdn\.pitchapi\.dev/images/players/[0-9a-f]{64}\.webp$"#,
                                            options: .regularExpression) != nil
        }
        for l in lineups {
            let squad = l.starters + (l.substitutes ?? [])
            guard teams.contains(l.teamID), l.starters.count == 11, squad.count <= 45,
                  Set(squad.map(\.id)).count == squad.count, squad.allSatisfy(valid) else { return false }
            if let rows = l.pitchRows {
                let ids = rows.flatMap { $0 }
                guard ids.count == 11, Set(ids) == Set(l.starters.map(\.id)), rows.first?.count == 1,
                      rows.allSatisfy({ (1...6).contains($0.count) }) else { return false }
            }
        }
        for event in events {
            guard teams.contains(event.teamID), (0...130).contains(event.minute),
                  [event.player, event.incomingPlayer, event.assist].compactMap({ $0 }).allSatisfy(valid) else { return false }
        }
        if !events.isEmpty {
            for team in teams {
                let goals = events.filter { $0.kind == .goal && $0.teamID == team }.count
                guard goals == (team == homeID ? homeScore : awayScore) else { return false }
            }
        }
        return Set(events.map(\.id)).count == events.count && Set(lineups.map(\.teamID)).count == lineups.count &&
            Set(statistics.map(\.kind)).count == statistics.count && statistics.allSatisfy {
                let limit = $0.kind == .possession || $0.kind == .passAccuracy ? 100 : 3000
                return (0...limit).contains($0.home) && (0...limit).contains($0.away)
            }
    }

    public func applying(to base: MatchDetail) -> MatchDetail {
        guard matches(base.match) else { return base }
        let squads = [homeID, awayID].compactMap { id in
            lineups.first { $0.teamID == id } ?? base.lineups.first { $0.teamID == id }
        }
        let timeline = events.count > base.events.count || base.events.isEmpty ? events : base.events
        return MatchDetail(match: base.match, events: timeline, lineups: squads,
                           statistics: base.statistics + statistics.filter { item in
                               !base.statistics.contains { $0.kind == item.kind }
                           }, venue: base.venue)
    }

    public static func load(for m: FootballMatch) async -> PitchDetail? {
        guard m.status == .finished, m.id > 0, !m.leagueID.isChinaCompetition, m.score != nil else { return nil }
        let path = "wilkoli0509-spec/QuietFootball"
        for root in ["https://raw.githubusercontent.com/\(path)/qf-match-cache", "https://cdn.jsdelivr.net/gh/\(path)@qf-match-cache"] {
            guard !Task.isCancelled, let url = URL(string: "\(root)/v1/\(m.id).json") else { return nil }
            let request = URLRequest(url: url, timeoutInterval: 5)
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
                  data.count < 180_000, let result = try? JSONDecoder().decode(Self.self, from: data),
                  result.matches(m) else { continue }
            return result
        }
        return nil
    }
}
