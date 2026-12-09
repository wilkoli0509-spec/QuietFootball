import Foundation
import XCTest
@testable import FootballCore

final class FollowingLocalCacheTests: XCTestCase {
    func testPartialLeagueRosterCanOpenOfflineAfterRelaunch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = "competitions/PL/teams"
        let warm = FootballDataClient(token: "test", directory: directory) { request in
            let payload = Data(#"{"competition":{"code":"PL"},"teams":[{"id":57,"name":"Arsenal FC"}]}"#.utf8)
            let response = try XCTUnwrap(HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: 200,
                                                          httpVersion: nil, headerFields: nil))
            return (payload, response)
        }
        _ = try await warm.read(FootballDataV4.Teams.self, path: path, ttl: 1)
        let offline = FootballDataClient(token: "test", directory: directory) { _ in
            XCTFail("Reading a partial league roster must not call the transport")
            throw URLError(.notConnectedToInternet)
        }
        let provider = FootballDataOrgProvider(client: offline, clock: { Date() })
        let combined = CompetitionFootballProvider(europe: provider)
        let teams = await combined.cachedTeams()
        XCTAssertEqual(teams?.map(\.id), [57])
        XCTAssertEqual(teams?.first?.leagueID, .premierLeague)

        let oldProvider = FootballDataOrgProvider(client: offline, clock: {
            Date().addingTimeInterval(8 * 86_400)
        })
        let expired = await oldProvider.cachedTeams()
        XCTAssertNil(expired)
    }
}
