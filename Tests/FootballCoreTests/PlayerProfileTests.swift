import XCTest
@testable import FootballCore

final class PlayerProfileTests: XCTestCase {
    private func person(_ json: String) throws -> Player {
        try XCTUnwrap(JSONDecoder().decode(FootballDataV4.Person.self, from: Data(json.utf8)).player)
    }

    func testOptionalPersonFieldsAndBirthdayAtBeijingMidnight() throws {
        let p = try person(#"{"id":10,"name":"Lamine","shirtNumber":"10","dateOfBirth":"2007-07-13","nationality":"Spain","position":"Right Winger","currentTeam":{"id":81,"contract":{"until":"2031-06"}}}"#)
        XCTAssertEqual(p.officialName, FootballEntityLocalization().player(p))
        XCTAssertEqual(p.position, .forward)
        XCTAssertEqual(p.shirtNumber, 10)
        XCTAssertEqual(p.nationality, "Spain")
        XCTAssertEqual(p.contractUntil, "2031-06")
        let iso = ISO8601DateFormatter()
        XCTAssertEqual(p.age(on: try XCTUnwrap(iso.date(from: "2026-07-12T15:59:59Z"))), 18)
        XCTAssertEqual(p.age(on: try XCTUnwrap(iso.date(from: "2026-07-12T16:00:00Z"))), 19)
        let sparse = try person(#"{"id":10,"name":"A","shirtNumber":{},"dateOfBirth":"2007-02-29","contract":{"until":"2030-00"}}"#)
        XCTAssertNil(sparse.age())
        XCTAssertNil(sparse.dateOfBirth)
        XCTAssertNil(sparse.shirtNumber)
        XCTAssertNil(sparse.contractUntil)
        XCTAssertNil(sparse.photoURL)
    }

    func testPersonalFactsCanSurviveATransferButKitAndContractStayWithMatchTeam() throws {
        let snapshot = try person(#"{"id":10,"name":"A","shirtNumber":19}"#)
        let current = try person(#"{"id":10,"name":"A","nationality":"Spain","dateOfBirth":"2004-02-29","shirtNumber":8,"contract":{"until":"2029-06"}}"#)
        let merged = snapshot.fillingMissing(from: current, sameTeam: false)
        XCTAssertEqual(merged.shirtNumber, 19)
        XCTAssertEqual(merged.nationality, "Spain")
        XCTAssertNil(merged.contractUntil)
        XCTAssertEqual(snapshot.fillingMissing(from: current).contractUntil, "2029-06")
        let other = try person(#"{"id":99,"name":"A","nationality":"England"}"#)
        XCTAssertEqual(snapshot.fillingMissing(from: other), snapshot)
    }

    func testMatchBenchAndAssistCanSupplyProfileActions() throws {
        let club = try JSONDecoder().decode(FootballDataV4.Club.self, from: Data(#"{"id":81,"name":"Barcelona","lineup":[{"id":1,"name":"Starter","shirtNumber":9}],"bench":[{"id":2,"name":"Sub","position":"Defence","dateOfBirth":"1999-02-01"}]}"#.utf8))
        let lineup = try XCTUnwrap(club.starters)
        XCTAssertEqual(lineup.starters.first?.shirtNumber, 9)
        XCTAssertEqual(lineup.substitutes?.first?.dateOfBirth, "1999-02-01")
        let incident = try JSONDecoder().decode(FootballDataV4.Incident.self, from: Data(#"{"minute":10,"team":{"id":81},"scorer":{"id":1,"name":"Starter"},"assist":{"id":2,"name":"Sub"}}"#.utf8))
        XCTAssertEqual(incident.event(kind: .goal, index: 0)?.assist?.id, 2)
    }

    func testDeniedPersonLookupUsesCachedTeamSquadAndKeepsMatchNumber() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let client = FootballDataClient(token: "offline-test", directory: directory) { request in
            let url = try XCTUnwrap(request.url)
            let roster = url.path == "/v4/teams/81"
            XCTAssertTrue(roster || url.path == "/v4/persons/10")
            let body = roster ? #"{"id":81,"squad":[{"id":10,"name":"A","position":"Attack","nationality":"Spain","shirtNumber":7,"contract":{"until":"2029-06"}}]}"# : "{}"
            return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: roster ? 200 : 403, httpVersion: nil, headerFields: nil)!)
        }
        let source = FootballDataOrgProvider(client: client, clock: { Date() })
        let base = try person(#"{"id":10,"name":"A","shirtNumber":19}"#)
        let enriched = await source.playerProfile(base, teamID: 81)
        XCTAssertEqual(enriched.shirtNumber, 19)
        XCTAssertEqual(enriched.contractUntil, "2029-06")
        XCTAssertEqual(enriched.position, .forward)
        XCTAssertEqual(enriched.nationality, "Spain")
        XCTAssertNil(enriched.dateOfBirth)
    }

    func testOfflineFixtureHasBirthdaysAndNationalitiesForAll36Players() {
        let players = VirtualMatch.detail.lineups.flatMap { $0.starters + ($0.substitutes ?? []) }
        XCTAssertEqual(players.count, 36)
        for player in players {
            XCTAssertNotNil(player.age(), player.officialName)
            XCTAssertNotNil(player.nationality, player.officialName)
            XCTAssertNil(player.photoURL)
        }
        XCTAssertEqual(players.first { $0.zhHansName == "亚马尔" }?.contractUntil, "2031-06-30")
        XCTAssertEqual(players.first { $0.zhHansName == "奥巴梅扬" }?.contractUntil, "2028-06")
    }
}
