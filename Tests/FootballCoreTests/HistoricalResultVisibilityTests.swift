import Foundation
import XCTest
@testable import FootballCore

final class HistoricalResultVisibilityTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func fixture(_ status: MatchStatus, age: TimeInterval) -> FootballMatch {
        let home = Team(id: 1, leagueID: .premierLeague, name: .init(id: 1, officialName: "Home"))
        let away = Team(id: 2, leagueID: .premierLeague, name: .init(id: 2, officialName: "Away"))
        return FootballMatch(id: 9, leagueID: .premierLeague, home: home, away: away,
                             kickoff: now.addingTimeInterval(-age), status: status,
                             minute: nil, score: .init(home: 1, away: 0), updatedAt: now)
    }

    func testHistoricNonFinalSnapshotsAreNotDisplayableEvenIfReceivedNow() {
        for status in [MatchStatus.inPlay, .halfTime, .scheduled, .unknown, .penalties] {
            XCTAssertTrue(ScoreRefreshPolicy.needsResultRefresh(fixture(status, age: 48 * 3600), now: now))
        }
    }

    func testActualFinalAndExplicitPostponementRemainAvailableOffline() {
        for status in [MatchStatus.finished, .cancelled, .postponed] {
            XCTAssertFalse(ScoreRefreshPolicy.needsResultRefresh(fixture(status, age: 48 * 3600), now: now))
        }
    }

    func testCurrentLiveAndFutureMatchesStayVisible() {
        XCTAssertFalse(ScoreRefreshPolicy.needsResultRefresh(fixture(.extraTime, age: 3 * 3600), now: now))
        XCTAssertFalse(ScoreRefreshPolicy.needsResultRefresh(fixture(.scheduled, age: -300), now: now))
    }

    func testOldUnresolvedSnapshotDoesNotKeepPollingPastDate() {
        let day = FootballCalendar.day(offset: -2, relativeTo: now)
        XCTAssertNil(ScoreRefreshPolicy.listInterval(day: day, matches: [fixture(.inPlay, age: 48 * 3600)], now: now))
    }
}
