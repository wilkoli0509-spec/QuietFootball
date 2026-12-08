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
