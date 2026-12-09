import XCTest
@testable import FootballCore

final class VirtualMatchTests: XCTestCase {
    private let detail = VirtualMatch.detail
    private let localization = FootballEntityLocalization()

    func testScoreAndTimelineMatchTheBrief() {
        let match = detail.match
        XCTAssertEqual(match.leagueID, .laLiga)
        XCTAssertEqual(match.status, .finished)
        XCTAssertEqual(detail.venue, "里亚索球场")
        XCTAssertEqual([match.home, match.away].map { localization.team($0.name) }, ["拉科鲁尼亚", "巴塞罗那"])
        XCTAssertEqual(match.score, Score(home: 1, away: 5))
        XCTAssertEqual(match.halfTimeScore, Score(home: 1, away: 2))
        XCTAssertEqual(detail.events.map(\.minute), detail.events.map(\.minute).sorted())
        let goals = detail.events.filter { $0.kind == .goal }
        XCTAssertEqual(goals.map(\.minute), [2, 9, 20, 50, 83, 90])
        XCTAssertEqual(goals.map(\.addedMinute), [nil, nil, nil, nil, nil, 1])
        XCTAssertEqual(goals.map { $0.player.map(localization.player) }, ["亚马尔", "奥巴梅扬", "奥尔莫", "拉菲尼亚", "拉菲尼亚", "拉菲尼亚"])
        XCTAssertEqual(goals.map(\.teamID), [match.away.id, match.home.id, match.away.id, match.away.id, match.away.id, match.away.id])
        XCTAssertTrue((2...3).contains(goals.compactMap(\.assist).count))
    }

    func testFormationsRostersAndEventsAgreeOnWhoIsOnThePitch() throws {
        XCTAssertEqual(detail.lineups.map(\.formation), ["4-2-3-1", "4-3-3"])
        XCTAssertEqual(detail.lineups.map(\.teamID), [detail.match.home.id, detail.match.away.id])
        XCTAssertEqual(detail.lineups.last?.coach, "弗里克")
        for lineup in detail.lineups {
            let rows = try XCTUnwrap(lineup.pitchRows)
            XCTAssertEqual(rows.map(\.count), [1] + lineup.formation.split(separator: "-").compactMap { Int($0) })
            XCTAssertEqual(rows.flatMap { $0 }, lineup.starters.map(\.id))
            if lineup.teamID == detail.match.home.id {
                XCTAssertEqual(lineup.starters.last?.zhHansName, "奥巴梅扬")
            }
            let bench = try XCTUnwrap(lineup.substitutes)
            XCTAssertEqual(bench.count, 7)
            XCTAssertFalse(try XCTUnwrap(lineup.coach).isEmpty)
            let roster = lineup.starters + bench
            XCTAssertEqual(Set(roster.map(\.id)).count, 18)
            XCTAssertEqual(Set(roster.compactMap(\.shirtNumber)).count, 18)
            XCTAssertTrue(roster.allSatisfy { $0.photoURL == nil })
            var active = Set(lineup.starters.map(\.id))
            var available = Set(bench.map(\.id))
            let events = detail.events.filter { $0.teamID == lineup.teamID }
            XCTAssertEqual(events.filter { $0.kind == .yellowCard }.count, 1)
            XCTAssertTrue((2...3).contains(events.filter { $0.kind == .substitution }.count))
            for event in events {
                let actor = try XCTUnwrap(event.player)
                XCTAssertTrue(active.contains(actor.id))
                if let assist = event.assist {
                    XCTAssertTrue(active.contains(assist.id))
                    XCTAssertNotEqual(actor.id, assist.id)
                }
                if event.kind == .substitution {
                    let incoming = try XCTUnwrap(event.incomingPlayer)
                    XCTAssertNotNil(available.remove(incoming.id))
                    active.remove(actor.id)
                    active.insert(incoming.id)
                }
            }
        }
        XCTAssertNil(detail.match.home.crestURL)
        XCTAssertNil(detail.match.away.crestURL)
    }

    func testProfilesResolveWithinTheFictionalFixtureWithoutExternalData() throws {
        XCTAssertLessThan(detail.match.id, 0)
        for lineup in detail.lineups {
            let roster = lineup.starters + (lineup.substitutes ?? [])
            for player in roster {
                XCTAssertNotNil(player.position)
                XCTAssertNotNil(player.shirtNumber)
                XCTAssertNotNil(player.dateOfBirth)
                XCTAssertNotNil(player.nationality)
                XCTAssertNil(player.photoURL)
            }
            let events = detail.events.filter { $0.teamID == lineup.teamID }
            for event in events {
                for player in [event.player, event.incomingPlayer, event.assist].compactMap({ $0 }) {
                    XCTAssertTrue(roster.contains { $0.id == player.id })
                }
            }
        }
    }

    func testAllNineStatisticsPreserveHomeAwayOrder() {
        XCTAssertEqual(detail.statistics.map(\.kind), [.possession, .shots, .shotsOnTarget, .corners, .fouls, .offsides, .yellowCards, .passes, .passAccuracy])
        XCTAssertEqual(detail.statistics.map(\.home), [32, 7, 3, 2, 12, 1, 1, 342, 78])
        XCTAssertEqual(detail.statistics.map(\.away), [68, 18, 9, 7, 9, 3, 1, 689, 89])
    }
}
