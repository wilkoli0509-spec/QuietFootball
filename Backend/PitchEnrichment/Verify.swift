import Foundation

// Compile together with the same four types used in the app, without the iOS keychain client.
@main
enum CheckPitch {
    static func main() async throws {
        let path = "output/v1"
        let files = try FileManager.default.contentsOfDirectory(atPath: path).filter { $0.hasSuffix(".json") }
        precondition(files.count >= 30)
        var photos = Set<URL>()
        var shots = 0, events = 0, lineups = 0, stats = 0
        for file in files.sorted() {
            let data = try Data(contentsOf: URL(fileURLWithPath: path).appendingPathComponent(file))
            let p = try JSONDecoder().decode(PitchDetail.self, from: data)
            let league = LeagueID(rawValue: p.leagueID)!
            func team(_ id: Int) -> Team { Team(id: id, leagueID: league, name: FootballEntityName(id: id, officialName: "Club")) }
            let match = FootballMatch(id: p.matchID, leagueID: league, home: team(p.homeID), away: team(p.awayID),
                                     kickoff: Date(timeIntervalSince1970: p.kickoffEpoch), status: .finished, minute: nil,
                                     score: Score(home: p.homeScore, away: p.awayScore), updatedAt: Date())
            precondition(p.matches(match) && file == "\(match.id).json" && data.count < 180_000, file)
            if let summary = p.summary { precondition(summary.matches(match), file); shots += 1 }
            if p.statistics.count == 9 { stats += 1 }
            if p.events.count > 0 { events += 1 }
            if p.lineups.count == 2 { lineups += 1 }
            for l in p.lineups { photos.formUnion((l.starters + (l.substitutes ?? [])).compactMap(\.photoURL)) }
            if ProcessInfo.processInfo.environment["VERIFY_REMOTE"] == file {
                let remote = await PitchDetail.load(for: match)
                precondition(remote?.statistics.count == p.statistics.count, "Delivery check failed")
                print("REPORT delivered", file, p.lineups.count, p.statistics.count, p.events.count)
            }
        }
        print("REPORT Swift validated", files.count, "lineups", lineups, "statistics", stats, "events", events, "shots", shots, "unique portrait URLs", photos.count)
    }
}
