import Foundation
import XCTest
@testable import FootballCore

final class ChinaFootballProviderTests: XCTestCase {
    func testChinaFixturesUseBeijingDateAndStableNamespacedIDs() async throws {
        let iso = ISO8601DateFormatter()
        let day = FootballCalendar.day(offset: 0, relativeTo: iso.date(from: "2026-12-05T17:00:00Z")!)
        let provider = makeProvider { request in
            XCTAssertEqual(request.url?.path, "/v1/china/fixtures")
            XCTAssertEqual(request.url?.query, "from=2026-12-06&to=2026-12-06")
            XCTAssertNil(request.value(forHTTPHeaderField: "x-apisports-key"))
            return Self.reply(request, body: """
            {"fetchedAt":1796490000,"response":[
              {"competition":"csl","fixture":{"id":10,"timestamp":1796486400,"status":{"short":"FT","elapsed":90}},
                "teams":{"home":{"id":1,"name":"Dalian Yingbo"},"away":{"id":2,"name":"Shanghai Shenhua"}},
                "goals":{"home":2,"away":1},"score":{"halftime":{"home":1,"away":1}}},
              {"competition":"fa-cup","fixture":{"id":11,"timestamp":1796486401,"status":{"short":"FT","elapsed":90}},
                "teams":{"home":{"id":1,"name":"Dalian Yingbo"},"away":{"id":3,"name":"Beijing Guoan"}},
                "goals":{"home":1,"away":0}},
              {"competition":"fa-cup","fixture":{"id":12,"timestamp":1796486399,"status":{"short":"FT","elapsed":90}},
                "teams":{"home":{"id":1,"name":"Dalian Yingbo"},"away":{"id":3,"name":"Beijing Guoan"}},
                "goals":{"home":1,"away":0}},
              {"competition":"other","fixture":{"id":13,"timestamp":1796486401,"status":{"short":"FT","elapsed":90}},
                "teams":{"home":{"id":1,"name":"Dalian Yingbo"},"away":{"id":3,"name":"Beijing Guoan"}},
                "goals":{"home":1,"away":0}}
            ]}
            """)
        }
        let matches = try await provider.matches(in: day, teamIDs: [100_000_001])
        XCTAssertEqual(matches.map(\.id), [100_000_010, 100_000_011])
        XCTAssertEqual(matches.map(\.leagueID), [.chineseSuperLeague, .chineseFACup])
        XCTAssertEqual(matches.map(\.home.id), [100_000_001, 100_000_001])
        XCTAssertEqual(matches.first?.home.name.zhHansName, "大连英博")
        XCTAssertEqual(matches.first?.score?.home, 2)
        XCTAssertEqual(matches.first?.halfTimeScore?.away, 1)
        let cached = await provider.cachedMatches(on: day)
        XCTAssertEqual(cached, matches)
        let ignored = try await provider.matches(in: day, teamIDs: [1])
        XCTAssertTrue(ignored.isEmpty)
    }

    func testCupDetailAndStandingsDoNotConflateCompetitionKinds() async throws {
        let provider = makeProvider { request in
            XCTAssertEqual(request.url?.path, "/v1/china/detail")
            XCTAssertEqual(request.url?.query, "id=11")
            return Self.reply(request, body: """
            {"fetchedAt":1796490000,"response":[{
              "competition":"fa-cup","fixture":{"id":11,"timestamp":1796486401,"status":{"short":"PEN","elapsed":120}},
              "teams":{"home":{"id":1,"name":"Dalian Yingbo"},"away":{"id":3,"name":"Beijing Guoan"}},
              "goals":{"home":1,"away":1},
              "events":[{"type":"Goal","detail":"Normal Goal","time":{"elapsed":90},"team":{"id":1},"player":{"id":8,"name":"Player"}}]
            }]}
            """)
        }
        let cup = try await provider.matchDetail(id: 100_000_011)
        XCTAssertEqual(cup.match.leagueID, .chineseFACup)
        XCTAssertEqual(cup.match.status, .finished)
        XCTAssertEqual(cup.events.first?.teamID, cup.match.home.id)
        XCTAssertEqual(cup.events.first?.player?.id, 100_000_008)
        let standings = try await provider.standings(for: .chineseFACup)
        XCTAssertTrue(standings.isEmpty)
        XCTAssertFalse(ChinaFootballProvider.ownsMatchID(11))
        XCTAssertTrue(ChinaFootballProvider.ownsTeamID(100_000_001))
    }

    func testOptionalChinaFeedRejectsInsecureRelayBeforeTransport() async {
        let provider = ChinaFootballProvider(baseURL: URL(string: "http://example.invalid")!) { _ in
            XCTFail("Non-HTTPS relay must not be contacted.")
            throw URLError(.badURL)
        }
        do {
            _ = try await provider.matchDetail(id: 100_000_011)
            XCTFail("Expected bad configuration.")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .badURL)
        }
    }

    private func makeProvider(_ transport: @escaping ChinaRelayClient.Transport) -> ChinaFootballProvider {
        ChinaFootballProvider(baseURL: URL(string: "https://example.invalid")!, transport: transport)
    }

    private static func reply(_ request: URLRequest, body: String) -> (Data, HTTPURLResponse) {
        (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
