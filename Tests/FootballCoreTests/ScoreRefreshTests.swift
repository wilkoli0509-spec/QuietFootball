import Foundation
import XCTest
@testable import FootballCore

final class ScoreRefreshTests: XCTestCase {
    func testTodayRemainsEligibleAfterLastScheduledMatchFinishes() {
        let now = Date(timeIntervalSince1970: 1_796_516_400)
        let today = FootballCalendar.day(offset: 0, relativeTo: now)
        let yesterday = FootballCalendar.day(offset: -1, relativeTo: now)
        let tomorrow = FootballCalendar.day(offset: 1, relativeTo: now)
        XCTAssertEqual(ScoreRefreshPolicy.listInterval(day: today, matches: [], now: now), 60)
        XCTAssertEqual(ScoreRefreshPolicy.listInterval(day: today, matches: [fixture(.inPlay, now)], now: now), 45)
        XCTAssertEqual(ScoreRefreshPolicy.listInterval(day: today, matches: [fixture(.finished, now)], now: now), 60)
        XCTAssertNil(ScoreRefreshPolicy.listInterval(day: tomorrow, matches: [], now: now))
        XCTAssertNil(ScoreRefreshPolicy.listInterval(day: yesterday, matches: [fixture(.finished, now)], now: now))
    }

    func testYesterdayStillRefreshesWhenLateMatchIsNotFinal() {
        let day = FootballCalendar.day(offset: 0, relativeTo: Date(timeIntervalSince1970: 1_796_516_400))
        let now = day.start.addingTimeInterval(300)
        let yesterday = FootballCalendar.day(offset: -1, relativeTo: now)
        let kickoff = yesterday.end.addingTimeInterval(-3_600)
        XCTAssertEqual(ScoreRefreshPolicy.listInterval(day: yesterday, matches: [fixture(.inPlay, kickoff)], now: now), 45)
        XCTAssertEqual(ScoreRefreshPolicy.listInterval(day: yesterday, matches: [fixture(.scheduled, kickoff)], now: now), 60)
    }

    func testDetailRefreshSpeedsUpNearKickoffAndStopsAtFullTime() {
        let now = Date()
        XCTAssertEqual(ScoreRefreshPolicy.detailInterval(status: .scheduled, kickoff: now.addingTimeInterval(900), now: now), 300)
        XCTAssertEqual(ScoreRefreshPolicy.detailInterval(status: .scheduled, kickoff: now.addingTimeInterval(240), now: now), 60)
        XCTAssertEqual(ScoreRefreshPolicy.detailInterval(status: .secondHalf, kickoff: now, now: now), 45)
        XCTAssertNil(ScoreRefreshPolicy.detailInterval(status: .finished, kickoff: now, now: now))
    }

    func testForcedRefreshBypassesFreshCacheAndRetainsLastScoreWhenOffline() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let feed = ScoreSequence()
        let client = FootballDataClient(token: "test-only", directory: directory) { request in
            try await feed.reply(to: request)
        }
        let first = try await client.read(ScoreResponse.self, path: "matches", ttl: 180)
        let cached = try await client.read(ScoreResponse.self, path: "matches", ttl: 180)
        let updated = try await client.read(ScoreResponse.self, path: "matches", ttl: 180, refresh: true)
        let offline = try await client.read(ScoreResponse.self, path: "matches", ttl: 180, refresh: true)
        XCTAssertEqual([first.goals, cached.goals, updated.goals, offline.goals], [0, 0, 2, 2])
        XCTAssertTrue(updated.finished && offline.finished)
    }

    private func fixture(_ status: MatchStatus, _ kickoff: Date) -> FootballMatch {
        let home = Team(id: 1, leagueID: .premierLeague, name: FootballEntityName(id: 1, officialName: "Home"))
        let away = Team(id: 2, leagueID: .premierLeague, name: FootballEntityName(id: 2, officialName: "Away"))
        return FootballMatch(id: 1, leagueID: .premierLeague, home: home, away: away, kickoff: kickoff,
                             status: status, minute: nil, score: nil, updatedAt: kickoff)
    }
}

private struct ScoreResponse: Codable, Sendable {
    let goals: Int
    let finished: Bool
}

private actor ScoreSequence {
    private var requests = 0
    func reply(to request: URLRequest) throws -> (Data, HTTPURLResponse) {
        requests += 1
        if requests >= 3 { throw URLError(.notConnectedToInternet) }
        let second = requests == 2
        let data = try JSONEncoder().encode(ScoreResponse(goals: second ? 2 : 0, finished: second))
        return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
