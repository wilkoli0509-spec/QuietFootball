import XCTest
@testable import FootballCore

final class Quiet017Tests: XCTestCase {
    private actor Counter {
        var count = 0
        func record() { count += 1 }
    }

    func testAliasCoverageAndCollisionSafety() {
        let local = FootballEntityLocalization()
        let entries = PlayerDisplayNames.entries
        XCTAssertEqual(entries.count, 2569)
        XCTAssertEqual(entries.values.reduce(0) { $0 + $1.count }, 2573)
        for (id, names) in entries {
            for name in names.keys {
                let player = Player(id: id, officialName: name, zhHansName: nil, nationality: nil, position: nil)
                let label = local.player(player)
                XCTAssertNotNil(label.range(of: "[一-龥]", options: .regularExpression), name)
            }
        }
        let reused = entries.first { $0.value["Yanis Kharbouch"] != nil }
        XCTAssertEqual(reused?.value["Nilas Yacubi"], "雅库比")
        XCTAssertEqual(reused?.value["Yanis Kharbouch"], "哈尔布什")
        let unknown = Player(id: reused?.key ?? 0, officialName: "New Name", zhHansName: nil, nationality: nil, position: nil)
        XCTAssertEqual(local.player(unknown), "New Name")
        func mapped(_ name: String) -> String {
            local.player(Player(id: 12345, officialName: name, zhHansName: nil, nationality: nil, position: nil))
        }
        XCTAssertEqual(mapped("Jobe Bellingham"), "乔布·贝林厄姆")
        XCTAssertEqual(mapped("Kharbouch"), "Kharbouch")
    }

    func testWarmHistoryHasNoExtraRequest() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let calls = Counter()
        let client = FootballDataClient(token: "fixture", directory: dir) { request in
            await calls.record()
            try await Task.sleep(for: .milliseconds(180))
            let bytes = """
            {"matches":[{"id":9,"utcDate":"2024-01-01T10:00:00Z","status":"FINISHED","competition":{"code":"PL"},"homeTeam":{"id":1,"name":"A"},"awayTeam":{"id":2,"name":"B"},"score":{"fullTime":{"home":3,"away":1}}}]}
            """
            return (Data(bytes.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let source = FootballDataOrgProvider(client: client, clock: { Date() })
        let data = """
        {"id":12,"leagueID":1,"home":{"id":1,"leagueID":1,"name":{"id":1,"officialName":"A"}},
         "away":{"id":2,"leagueID":1,"name":{"id":2,"officialName":"B"}},"kickoff":1800000000,"status":"scheduled","updatedAt":0}
        """
        let fixture = try JSONDecoder().decode(FootballMatch.self, from: Data(data.utf8))
        let clock = ContinuousClock()
        let t = clock.now
        let first = try await source.history(before: fixture, teamID: 1)
        let cold = t.duration(to: clock.now)
        let t2 = clock.now
        let second = await source.cachedForm(before: fixture, teamID: 1)
        let warm = t2.duration(to: clock.now)
        print("QF_FORM simulated transport 180ms, cold", cold, "cached", warm)
        let third = try await source.history(before: fixture, teamID: 1)
        let count = await calls.count
        XCTAssertEqual(first.map(\.id), [9])
        XCTAssertEqual(second, first)
        XCTAssertEqual(third, first)
        XCTAssertEqual(count, 1)
        let tomorrow = FootballDataOrgProvider(client: client, clock: { Date().addingTimeInterval(86401) })
        let expired = await tomorrow.cachedForm(before: fixture, teamID: 1)
        XCTAssertNil(expired)
        do {
            _ = try await tomorrow.history(before: fixture, teamID: 1)
            XCTFail("An expired result must not be displayed")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .resourceUnavailable)
        }
    }
}
