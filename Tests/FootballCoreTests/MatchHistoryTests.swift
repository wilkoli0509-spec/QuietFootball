import XCTest
@testable import FootballCore

final class MatchHistoryTests: XCTestCase {
    func testFormAndHeadToHeadExcludeNonResultsAndDuplicates() throws {
        func match(_ id: Int, _ home: Int, _ away: Int, _ state: String = "finished") throws -> FootballMatch {
            let bytes = """
            {"id":\(id),"leagueID":1,"home":{"id":\(home),"leagueID":1,"name":{"id":\(home),"officialName":"Home"}},
            "away":{"id":\(away),"leagueID":1,"name":{"id":\(away),"officialName":"Away"}},
            "status":"\(state)","score":{"home":1,"away":2},"updatedAt":0,"kickoff":\(id)}
            """
            return try JSONDecoder().decode(FootballMatch.self, from: Data(bytes.utf8))
        }
        let next = try match(20, 1, 2, "scheduled")
        let data = try [match(3,2,1), match(3,2,1), match(7,1,2), match(6,1,4), match(4,2,3),
                        match(5,1,2,"inPlay"), match(25,1,2), match(11,1,2), match(2,1,3), match(1,1,4)]
        let now = Date(timeIntervalSinceReferenceDate: 10)
        XCTAssertEqual(next.pastResults(data, for: nil, now: now).map(\.id), [7,3])
        XCTAssertEqual(next.pastResults(data, for: 1, now: now).map(\.id), [7,6,3,2,1])
        XCTAssertEqual(next.pastResults(data, for: 2, now: now).map(\.id), [7,4,3])
        XCTAssertTrue(next.pastResults(data, for: 3, now: now).isEmpty)
    }
}
