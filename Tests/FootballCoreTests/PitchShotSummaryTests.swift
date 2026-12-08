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
}
