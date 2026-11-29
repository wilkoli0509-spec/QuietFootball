import XCTest
@testable import FootballCore

private actor OfflineTransport {
    private(set) var requests = [URLRequest]()
    let fixture: String
    let status: Int
    init(_ fixture: String, status: Int = 200) {
        self.fixture = fixture
        self.status = status
    }
    func send(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        XCTAssertEqual(request.url?.host, "api.football-data.org")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Auth-Token"), "offline-test")
        let file = try XCTUnwrap(Bundle.module.url(forResource: fixture, withExtension: "json", subdirectory: "Fixtures"))
        return (try Data(contentsOf: file), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

final class FootballDataOrgTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let now = ISO8601DateFormatter().date(from: "2026-11-29T04:00:00Z")!
    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }
    private func client(_ transport: OfflineTransport) -> FootballDataClient {
        FootballDataClient(token: "offline-test", directory: directory, transport: { try await transport.send($0) })
    }
    private func provider(_ stub: OfflineTransport) -> FootballDataOrgProvider {
        FootballDataOrgProvider(client: client(stub), clock: { [now] in now })
    }

    func testThreeBeijingDaysShareOneUTCQueryAndFilterAtMidnight() async throws {
        let stub = OfflineTransport("matches")
        let source = provider(stub)
        async let yesterday = source.matches(in: FootballCalendar.day(offset: -1, relativeTo: now), teamIDs: nil)
        async let today = source.matches(in: FootballCalendar.day(offset: 0, relativeTo: now), teamIDs: [61])
        let (first, second) = try await (yesterday, today)
        let third = try await source.matches(in: FootballCalendar.day(offset: 1, relativeTo: now), teamIDs: nil)
        XCTAssertEqual(first.map(\.id), [9000])
        XCTAssertEqual(second.map(\.id), [9001])
        XCTAssertEqual(third.map(\.id), [9002])
        XCTAssertNil(third.first?.score)
        XCTAssertEqual(second.first?.home.id, 57)
        XCTAssertEqual(second.first?.score, Score(home: 2, away: 1))
        XCTAssertEqual(second.first?.halfTimeScore, Score(home: 1, away: 0))
        let calls = await stub.requests
        XCTAssertEqual(calls.count, 1)
        let url = try XCTUnwrap(calls.first?.url)
        XCTAssertEqual(url.path, "/v4/matches")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(query, [URLQueryItem(name: "competitions", value: "PL,PD,BL1,SA,FL1"),
                               URLQueryItem(name: "dateFrom", value: "2026-11-27"), URLQueryItem(name: "dateTo", value: "2026-12-01")])
    }

    func testTotalStandingsAndPersistentSnapshot() async throws {
        let stub = OfflineTransport("standings")
        let result = try await provider(stub).standings(for: .premierLeague)
        XCTAssertEqual(result.map(\.points), [13])
        XCTAssertEqual(result.first?.team.id, 57)
        let requests = await stub.requests
        XCTAssertEqual(requests.first?.url?.path, "/v4/competitions/PL/standings")
        let offline = OfflineTransport("standings", status: 503)
        let second = try await provider(offline).standings(for: .premierLeague)
        XCTAssertEqual(second, result)
        // Force an expired read to exercise stale-on-error after a fresh client launch.
        let stale = try await client(offline).read(FootballDataV4.Standings.self, path: "competitions/PL/standings", ttl: 0)
        XCTAssertEqual(stale.competition.code, "PL")
        let count = await offline.requests.count
        XCTAssertEqual(count, 1)
    }

    func testDetailMapsOnlyReturnedEventsAndStartingPlayers() async throws {
        let stub = OfflineTransport("detail")
        let detail = try await provider(stub).matchDetail(id: 9001)
        XCTAssertEqual(detail.events.map(\.kind), [.redCard, .goal, .substitution])
        XCTAssertEqual(detail.events[1].addedMinute, 2)
        XCTAssertEqual(detail.events.last?.incomingPlayer?.id, 24)
        XCTAssertEqual(detail.lineups.map(\.formation), ["4-3-3"])
        XCTAssertEqual(detail.lineups.first?.starters.first?.position, .midfielder)
        XCTAssertTrue(detail.statistics.isEmpty)
        let calls = await stub.requests
        XCTAssertEqual(calls.map { $0.url?.path }, ["/v4/matches/9001"])
        let file = try XCTUnwrap(Bundle.module.url(forResource: "matches", withExtension: "json", subdirectory: "Fixtures"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let folded = try decoder.decode(FootballDataV4.Matches.self, from: Data(contentsOf: file)).matches[0].detail(received: now)
        XCTAssertTrue(folded.events.isEmpty && folded.lineups.isEmpty && folded.statistics.isEmpty)
    }

    func testRollingMinuteAndPersistedServerCooldown() async throws {
        var window = FootballDataClient.Window()
        for i in 0..<10 {
            let date = now.addingTimeInterval(Double(i))
            XCTAssertEqual(window.delay(at: date), 0)
            window.starts.append(date)
        }
        XCTAssertEqual(window.delay(at: now.addingTimeInterval(10)), 50)
        XCTAssertEqual(window.delay(at: now.addingTimeInterval(60)), 0)
        let stub = OfflineTransport("detail", status: 429)
        do { _ = try await provider(stub).matchDetail(id: 9001); XCTFail("Expected HTTP 429") }
        catch FootballDataClient.Failure.http(429) {}
        do { _ = try await provider(stub).matchDetail(id: 9002); XCTFail("Cooldown should survive relaunch") }
        catch FootballDataClient.Failure.throttled {}
        let count = await stub.requests.count
        XCTAssertEqual(count, 1)
    }

    func testMigrateKnownMockIDsOnlyOnce() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let demo = UserDefaultsFavoritesRepository(defaults: defaults)
        demo.save([101, 9999])
        let real = UserDefaultsFavoritesRepository(defaults: defaults, footballDataIDs: true)
        XCTAssertEqual(real.load(), [57])
        real.save([])
        XCTAssertEqual(UserDefaultsFavoritesRepository(defaults: defaults, footballDataIDs: true).load(), [])
        XCTAssertEqual(demo.load(), [101, 9999])
    }
}

extension FootballDataOrgTests {
    func testEveryClubIn2026SeasonSnapshotHasAChineseName() throws {
        struct Roster: Decodable {
            let competition, startDate: String
            let teams: [FootballDataV4.Club]
        }
        let file = try XCTUnwrap(Bundle.module.url(forResource: "clubs-2026-27", withExtension: "json", subdirectory: "Fixtures"))
        let rosters = try JSONDecoder().decode([Roster].self, from: Data(contentsOf: file))
        let expected = ["PL": 20, "PD": 20, "BL1": 18, "SA": 20, "FL1": 18]
        XCTAssertEqual(Set(rosters.map(\.competition)), Set(expected.keys))
        var ids = Set<Int>()
        let localization = FootballEntityLocalization()
        for roster in rosters {
            let league = try XCTUnwrap(LeagueID.allCases.first { $0.competitionCode == roster.competition })
            XCTAssertTrue(roster.startDate.hasPrefix("2026-"))
            XCTAssertEqual(roster.teams.count, expected[roster.competition])
            for club in roster.teams {
                let team = try XCTUnwrap(club.team(in: league))
                XCTAssertTrue(ids.insert(team.id).inserted)
                let name = try XCTUnwrap(team.name.zhHansName, team.name.officialName)
                XCTAssertTrue(name.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }, name)
                XCTAssertEqual(localization.team(team.name), name)
                XCTAssertEqual(team.crestURL?.absoluteString, club.crest)
            }
        }
        XCTAssertEqual(ids.count, 96)
        XCTAssertEqual(FootballDataClubIDs.chineseNames[560], "拉科鲁尼亚")
        XCTAssertEqual(FootballDataClubIDs.chineseNames[322], "赫尔城")
    }

    func testUnlistedClubKeepsEnglishAndMissingCrest() throws {
        let data = Data(#"{"id":999999,"name":"Unlisted Football Club","shortName":"Unlisted"}"#.utf8)
        let club = try JSONDecoder().decode(FootballDataV4.Club.self, from: data)
        let team = try XCTUnwrap(club.team(in: .premierLeague))
        XCTAssertEqual(FootballEntityLocalization().team(team.name), "Unlisted")
        XCTAssertNil(team.crestURL)
    }
}
