import Foundation
import XCTest
@testable import FootballCore

final class CompetitionExpansionTests: XCTestCase {
    func testChampionsLeagueMapsToExistingEuropeanTeamIDs() throws {
        let json = """
        {"id":123,"utcDate":"2026-12-08T20:00:00Z","status":"TIMED","competition":{"code":"CL"},
         "homeTeam":{"id":81,"name":"FC Barcelona"},"awayTeam":{"id":65,"name":"Manchester City FC"}}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let fixture = try decoder.decode(FootballDataV4.Match.self, from: Data(json.utf8))
        let match = try XCTUnwrap(fixture.summary(received: Date()))
        XCTAssertEqual(match.leagueID, .championsLeague)
        XCTAssertEqual(match.home.id, 81)
        XCTAssertEqual(FootballEntityLocalization().league(match.leagueID), "欧冠")
        let beijingDay = FootballCalendar.day(offset: 0, relativeTo: match.kickoff)
        XCTAssertEqual(FootballCalendar.calendar.component(.day, from: beijingDay.start), 9)
        XCTAssertFalse(LeagueID.chineseFACup.hasStandings)
        XCTAssertTrue(LeagueID.chineseSuperLeague.hasStandings)
    }

    func testChinaWithoutRelayDoesNotThrowOnEuropeanFixturesOrProduceMockChineseScores() async throws {
        let provider = CompetitionFootballProvider(europe: MockFootballDataProvider())
        let day = FootballCalendar.day(offset: 0, relativeTo: Date())
        let european = try await provider.query(in: day, competition: .premierLeague, fresh: true)
        XCTAssertFalse(european.isEmpty)
        XCTAssertTrue(european.allSatisfy { $0.leagueID == .premierLeague })
        do {
            _ = try await provider.query(in: day, competition: .chineseFACup, fresh: true)
            XCTFail("Unconfigured competition must be explicit")
        } catch {
            XCTAssertEqual(error as? FootballDataError, .competitionUnavailable(.chineseFACup))
        }
    }

    func testBrokenChinaFeedDoesNotEraseEuropeanFixtures() async throws {
        let provider = CompetitionFootballProvider(europe: MockFootballDataProvider(), china: UnavailableFeed())
        let day = FootballCalendar.day(offset: 0, relativeTo: Date())
        let mixed = try await provider.refreshMatches(in: day, teamIDs: nil)
        XCTAssertTrue(provider.hasChinaFeed)
        XCTAssertFalse(mixed.isEmpty)
        XCTAssertTrue(mixed.allSatisfy { !$0.leagueID.isChinaCompetition })
        do {
            _ = try await provider.query(in: day, competition: .chineseSuperLeague, fresh: true)
            XCTFail("A failing selected source must not be presented as no fixtures")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
        }
    }
}

private struct UnavailableFeed: FootballDataProvider {
    func matches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] { throw URLError(.notConnectedToInternet) }
    func standings(for leagueID: LeagueID) async throws -> [Standing] { throw URLError(.notConnectedToInternet) }
    func matchDetail(id: Int) async throws -> MatchDetail { throw URLError(.notConnectedToInternet) }
    func teams() async throws -> [Team] { throw URLError(.notConnectedToInternet) }
}
