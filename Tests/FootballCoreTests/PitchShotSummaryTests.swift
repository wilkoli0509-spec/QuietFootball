import XCTest
@testable import FootballCore

final class PitchShotSummaryTests: XCTestCase {
    func testValidatesPrimaryMatchStatusKickoffScoreAndAggregate() async throws {
        let reference = Date(timeIntervalSince1970: 1_796_724_000)
        let provider = MockFootballDataProvider(referenceDate: reference)
        let yesterday = FootballCalendar.day(offset: -1, relativeTo: reference)
        let matches = try await provider.matches(in: yesterday)
        let fixture = try XCTUnwrap(matches.first)
        let score = try XCTUnwrap(fixture.score)

        func decode(_ kickoff: Double, _ homeScore: Int, _ homeXG: Double) throws -> PitchShotSummary {
            let source = """
            {
              "matchID":\(fixture.id), "kickoffEpoch":\(kickoff), "homeScore":\(homeScore),
              "awayScore":\(score.away), "homeXG":\(homeXG), "awayXG":0,
              "shots":[{"side":"home","x":96,"y":30,"xg":0.3,"goal":true,"ownGoal":false}]
            }
            """
            return try JSONDecoder().decode(PitchShotSummary.self, from: Data(source.utf8))
        }
        XCTAssertTrue(try decode(fixture.kickoff.timeIntervalSince1970, score.home, 0.3).matches(fixture))
        XCTAssertFalse(try decode(fixture.kickoff.timeIntervalSince1970, score.home + 1, 0.3).matches(fixture))
        XCTAssertFalse(try decode(fixture.kickoff.timeIntervalSince1970 + 60, score.home, 0.3).matches(fixture))
        XCTAssertFalse(try decode(fixture.kickoff.timeIntervalSince1970, score.home, 0.2).matches(fixture))
    }

    func testOnlyAcceptsHTTPSRelayAndNeverAcceptsPitchAPIOrigin() {
        XCTAssertNil(PitchShotProvider(endpoint: URL(string: "http://relay.example.com")!))
        XCTAssertNil(PitchShotProvider(endpoint: URL(string: "https://api.pitchapi.dev")!))
        XCTAssertNil(PitchShotProvider(endpoint: URL(string: "https://api.pitchapi.dev.")!))
        XCTAssertNil(PitchShotProvider(endpoint: URL(string: "https://relay.example.com?token=unwanted")!))
        XCTAssertNotNil(PitchShotProvider(endpoint: URL(string: "https://relay.example.com/")!))
    }

    func testSupplementFailClosedAndPreservesPrimary() async throws {
        let date = Date(timeIntervalSince1970: 1_796_724_000)
        let matches = try await MockFootballDataProvider(referenceDate: date).matches(in: FootballCalendar.day(offset: -1, relativeTo: date))
        let m = try XCTUnwrap(matches.first)
        let score = try XCTUnwrap(m.score)
        let base = MatchDetail(match: m, events: [], lineups: [], statistics: [], venue: "主场")
        func decode(_ home: Int, _ value: Int) throws -> PitchDetail {
            let body = """
            {"matchID":\(m.id),"leagueID":\(m.leagueID.rawValue),"homeID":\(home),"awayID":\(m.away.id),
             "homeScore":\(score.home),"awayScore":\(score.away),"kickoffEpoch":\(m.kickoff.timeIntervalSince1970),
             "lineups":[],"events":[],"statistics":[{"kind":"possession","home":\(value),"away":44}]}
            """
            return try JSONDecoder().decode(PitchDetail.self, from: Data(body.utf8))
        }
        let enriched = try decode(m.home.id, 56).applying(to: base)
        XCTAssertEqual(enriched.statistics.first?.home, 56)
        XCTAssertEqual(enriched.venue, base.venue)
        XCTAssertEqual(enriched.match, m)
        XCTAssertTrue(try decode(m.away.id, 56).applying(to: base).statistics.isEmpty)
        XCTAssertFalse(try decode(m.home.id, 101).matches(m))
    }

    func testRealProjectionWhenAvailable() throws {
        guard let path = ProcessInfo.processInfo.environment["QF_SAMPLE_DIR"] else { return }
        let files = try FileManager.default.contentsOfDirectory(atPath: path).filter { $0.hasSuffix(".json") }
        XCTAssertGreaterThanOrEqual(files.count, 30)
        for file in files {
            let data = try Data(contentsOf: URL(fileURLWithPath: path).appendingPathComponent(file))
            let p = try JSONDecoder().decode(PitchDetail.self, from: data)
            let league = try XCTUnwrap(LeagueID(rawValue: p.leagueID))
            func team(_ id: Int) -> Team {
                Team(id: id, leagueID: league, name: FootballEntityName(id: id, officialName: "Club"))
            }
            let m = FootballMatch(id: p.matchID, leagueID: league, home: team(p.homeID), away: team(p.awayID),
                                  kickoff: Date(timeIntervalSince1970: p.kickoffEpoch), status: .finished, minute: nil,
                                  score: Score(home: p.homeScore, away: p.awayScore), updatedAt: Date())
            XCTAssertTrue(p.matches(m), file)
            if let summary = p.summary { XCTAssertTrue(summary.matches(m), file) }
        }
        print("REPORT Swift decoded \(files.count) match files")
    }
}
