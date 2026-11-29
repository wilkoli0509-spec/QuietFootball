import XCTest
@testable import FootballCore

private actor StubAPI {
    private(set) var requests = [URLRequest]()
    let respond: @Sendable (URLRequest) throws -> (String, Int)
    init(_ respond: @escaping @Sendable (URLRequest) throws -> (String, Int)) { self.respond = respond }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let (json, status) = try respond(request)
        let http = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(json.utf8), http)
    }
}

final class APIFootballTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }
    private static let fixture = #"{"fixture":{"id":888,"timestamp":1755360000,"status":{"short":"2H","elapsed":67}},"league":{"id":39,"season":2025},"teams":{"home":{"id":42,"name":"Arsenal"},"away":{"id":49,"name":"Chelsea"}},"goals":{"home":2,"away":0}}"#
    private static func ok(_ rows: String) -> String { #"{"errors":[],"response":["# + rows + "]}" }

    func testFixturesUseBeijingDateRealIDsAndCoalesceRefreshes() async throws {
        let stub = StubAPI { request in
            XCTAssertEqual(request.url?.host, "v3.football.api-sports.io")
            XCTAssertEqual(request.url?.path, "/fixtures")
            XCTAssertNotNil(request.value(forHTTPHeaderField: "x-apisports-key"))
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
            XCTAssertTrue(items.contains(URLQueryItem(name: "timezone", value: "Asia/Shanghai")))
            XCTAssertTrue(items.contains(URLQueryItem(name: "date", value: "2025-08-17")))
            XCTAssertTrue(items.contains(URLQueryItem(name: "season", value: "2025")))
            return (Self.ok(items.contains(URLQueryItem(name: "league", value: "39")) ? Self.fixture : ""), 200)
        }
        let provider = APIFootballDataProvider(client: APIFootballClient(key: "test", directory: directory, transport: stub.send))
        let day = FootballCalendar.day(offset: 0, relativeTo: Date(timeIntervalSince1970: 1755360000))
        async let first = provider.matches(in: day, teamIDs: [49])
        async let second = provider.matches(in: day, teamIDs: nil)
        let (a, b) = try await (first, second)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.first?.away.id, 49)
        XCTAssertEqual(a.first?.minute, 67)
        XCTAssertEqual(a.first?.score?.away, 0)
        let calls = await stub.requests
        XCTAssertEqual(calls.count, 5)
    }

    func testFixtureStatesAndCardEventsWithIncompletePlayerData() throws {
        let states: [(String, MatchStatus)] = [("NS", .scheduled), ("1H", .firstHalf), ("HT", .halfTime),
            ("2H", .secondHalf), ("ET", .extraTime), ("P", .penalties), ("FT", .finished),
            ("AET", .finished), ("PEN", .finished)]
        for (code, expected) in states {
            let json = Self.fixture.replacingOccurrences(of: "2H", with: code)
            let match = try XCTUnwrap(JSONDecoder().decode(APIFixture.self, from: Data(json.utf8)).domain(at: Date()))
            XCTAssertEqual(match.status, expected)
            if expected == .scheduled { XCTAssertNil(match.score) }
        }
        let card = #"{"type":"Card","detail":"Yellow-Red Card","time":{"elapsed":72},"team":{"id":42},"player":{"id":null,"name":null}}"#
        let event = try XCTUnwrap(JSONDecoder().decode(APIEvent.self, from: Data(card.utf8)).domain(index: 0))
        XCTAssertEqual(event.kind, .redCard)
        XCTAssertNil(event.player)
    }

    func testLazyDetailRoutesAndMissingStatistics() async throws {
        let stub = StubAPI { request in
            let rows: String
            switch request.url!.path {
            case "/fixtures": rows = Self.fixture
            case "/fixtures/events":
                rows = #"{"time":{"elapsed":56,"extra":1},"team":{"id":49},"player":{"id":11,"name":"Player A"},"assist":{"id":12,"name":"Player B"},"type":"subst","detail":"Substitution 1"}"#
            case "/fixtures/lineups":
                rows = #"{"team":{"id":42,"name":"Arsenal"},"formation":"4-3-3","startXI":[{"player":{"id":1,"name":"Keeper","pos":"G"}}]}"#
            case "/fixtures/statistics":
                rows = #"{"team":{"id":49,"name":"Chelsea"},"statistics":[{"type":"Total Shots","value":null},{"type":"Ball Possession","value":"43%"}]},{"team":{"id":42,"name":"Arsenal"},"statistics":[{"type":"Total Shots","value":0},{"type":"Ball Possession","value":"57%"}]}"#
            default: throw APIReadError.unavailable
            }
            return (Self.ok(rows), 200)
        }
        let provider = APIFootballDataProvider(client: APIFootballClient(key: "test", directory: directory, transport: stub.send))
        let detail = try await provider.matchDetail(id: 888)
        XCTAssertEqual(detail.events.first?.kind, .substitution)
        XCTAssertEqual(detail.events.first?.addedMinute, 1)
        XCTAssertEqual(detail.lineups.first?.formation, "4-3-3")
        XCTAssertEqual(detail.lineups.first?.starters.first?.position, .goalkeeper)
        XCTAssertEqual(detail.statistics, [MatchStatistic(kind: .possession, home: 57, away: 43)])
        _ = try await provider.matchDetail(id: 888)
        let count = await stub.requests.count
        XCTAssertEqual(count, 4)
    }

    func testDiskFallbackAndDailyQuotaAcrossLaunches() async throws {
        let path = "standings", query = ["league":"39","season":"2025"]
        let now = Date(timeIntervalSince1970: 1755360000)
        let online = StubAPI { _ in (Self.ok("42"), 200) }
        let original = APIFootballClient(key: "test", directory: directory, clock: { now }, transport: online.send)
        _ = try await original.rows(Int.self, path: path, query: query) { $0.addingTimeInterval(1) }
        let exhausted = StubAPI { _ in (#"{"errors":{"requests":"You have reached the request limit for the day"},"response":[]}"#, 200) }
        let restart = APIFootballClient(key: "test", directory: directory, clock: { now.addingTimeInterval(60) }, transport: exhausted.send)
        let old = try await restart.rows(Int.self, path: path, query: query) { $0.addingTimeInterval(1) }
        XCTAssertEqual(old, [42])
        let again = APIFootballClient(key: "test", directory: directory, clock: { now.addingTimeInterval(120) }, transport: exhausted.send)
        do {
            _ = try await again.rows(Int.self, path: "fixtures", query: [:]) { $0 }
            XCTFail("Uncached data cannot be served after quota exhaustion")
        } catch APIReadError.quota {}
        let calls = await exhausted.requests.count
        XCTAssertEqual(calls, 1)
    }

    func testStandingsDirectoryAndFavoritesMigration() async throws {
        let stub = StubAPI { request in
            let league = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "league" }!.value!
            let row = #"{"rank":1,"team":{"id":42,"name":"Arsenal"},"points":12,"goalsDiff":6,"all":{"played":5,"win":4,"draw":0,"lose":1}}"#
            return (Self.ok(league == "39" ? #"{"league":{"id":39,"season":2025,"standings":[["# + row + "]]}}" : ""), 200)
        }
        let provider = APIFootballDataProvider(client: APIFootballClient(key: "test", directory: directory, transport: stub.send))
        let table = try await provider.standings(for: .premierLeague)
        let teams = try await provider.teams()
        XCTAssertEqual(table.first?.points, 12)
        XCTAssertEqual(teams.map(\.id), [42])
        let count = await stub.requests.count
        XCTAssertEqual(count, 5)
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        UserDefaultsFavoritesRepository(defaults: defaults).save([101, 102])
        let favorites = UserDefaultsFavoritesRepository(defaults: defaults, useAPIIDs: true)
        XCTAssertEqual(favorites.load(), [42, 49])
        favorites.save([])
        XCTAssertEqual(UserDefaultsFavoritesRepository(defaults: defaults, useAPIIDs: true).load(), [])
    }
}
