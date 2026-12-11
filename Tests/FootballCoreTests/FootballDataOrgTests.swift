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

    func testEachSelectedBeijingDayUsesOneCombinedQueryAndFiltersAtMidnight() async throws {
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
        let again = try await source.matches(in: FootballCalendar.day(offset: 0, relativeTo: now), teamIDs: nil)
        XCTAssertEqual(again.map(\.id), [9001])
        let afterRevisit = await stub.requests
        XCTAssertEqual(calls.count, 3)
        XCTAssertEqual(afterRevisit.count, 3)
        let url = try XCTUnwrap(calls.compactMap(\.url).first { $0.query?.contains("dateFrom=2026-11-28") == true })
        XCTAssertEqual(url.path, "/v4/matches")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(query, [URLQueryItem(name: "competitions", value: "PL,PD,BL1,SA,FL1,CL"),
                               URLQueryItem(name: "dateFrom", value: "2026-11-28"), URLQueryItem(name: "dateTo", value: "2026-11-30")])
    }

    func testNearbyDatesReuseOneRequestAndWarmTomorrowBeforeNextDailyLaunch() async throws {
        let stub = OfflineTransport("matches")
        let source = CompetitionFootballProvider(europe: provider(stub))
        let yesterday = FootballCalendar.day(offset: -1, relativeTo: now)
        let today = FootballCalendar.day(offset: 0, relativeTo: now)
        let tomorrow = FootballCalendar.day(offset: 1, relativeTo: now)
        let a = try await source.browseMatchDay(today, relativeTo: now, competition: nil)
        let b = try await source.browseMatchDay(tomorrow, relativeTo: now, competition: nil)
        let c = try await source.browseMatchDay(yesterday, relativeTo: now, competition: nil)
        XCTAssertEqual(a.map(\.id), [9001])
        XCTAssertEqual(b.map(\.id), [9002])
        XCTAssertEqual(c.map(\.id), [9000])
        let calls = await stub.requests
        XCTAssertEqual(calls.count, 1)
        let relaunchTransport = OfflineTransport("matches", status: 503)
        let relaunched = CompetitionFootballProvider(europe: provider(relaunchTransport))
        let cached = await relaunched.cachedMatches(on: tomorrow)
        XCTAssertEqual(cached?.map(\.id), [9002])
        let beforeNetwork = await relaunchTransport.requests.count
        XCTAssertEqual(beforeNetwork, 0)
    }

    func testReturningToDateDoesNotReplaceNewerLivePollWithOlderSharedWindow() async throws {
        let today = FootballCalendar.day(offset: 0, relativeTo: now)
        let fixture = OfflineTransport("matches")
        let client = FootballDataClient(token: "offline-test", directory: directory) { request in
            let (body, response) = try await fixture.send(request)
            let isTodayOnly = request.url?.query?.contains("dateFrom=2026-11-28") == true
            let data = isTodayOnly
                ? Data(String(decoding: body, as: UTF8.self).replacingOccurrences(of: #""home": 2"#, with: #""home": 3"#).utf8)
                : body
            return (data, response)
        }
        let source = FootballDataOrgProvider(client: client, clock: { [now] in now })
        let first = try await source.browseMatchDay(today, relativeTo: now)
        XCTAssertEqual(first.first?.score, Score(home: 2, away: 1))
        let fresh = try await source.refreshMatches(in: today, teamIDs: nil)
        XCTAssertEqual(fresh.first?.score, Score(home: 3, away: 1))
        let later = try await source.browseMatchDay(today, relativeTo: now)
        XCTAssertEqual(later.first?.score, Score(home: 3, away: 1))
        let calls = await fixture.requests
        XCTAssertEqual(calls.count, 2)
    }

    func testTotalStandingsAndPersistentSnapshot() async throws {
        let stub = OfflineTransport("standings")
        let result = try await provider(stub).standings(for: .premierLeague)
        XCTAssertEqual(result.map(\.points), [13])
        XCTAssertEqual(result.first?.goalsFor, 13)
        XCTAssertEqual(result.first?.goalsAgainst, 8)
        XCTAssertEqual(result.first?.seasonLabel, "2025/26")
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

extension FootballDataOrgTests {
    func testExpiredDiskDayIsAvailableBeforeRevalidationWithoutARequest() async throws {
        let today = FootballCalendar.day(offset: 0, relativeTo: now)
        let seed = OfflineTransport("matches")
        _ = try await provider(seed).matches(in: today, teamIDs: nil)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let file = try XCTUnwrap(files.first { $0.lastPathComponent != "request-window" })
        var snapshot = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        snapshot["received"] = Date.distantPast.timeIntervalSinceReferenceDate
        try JSONSerialization.data(withJSONObject: snapshot).write(to: file)

        let stub = OfflineTransport("matches")
        let relaunched = provider(stub)
        let cached = await relaunched.cachedMatches(on: today)
        XCTAssertEqual(cached?.map(\.id), [9001])
        let beforeRefresh = await stub.requests
        XCTAssertTrue(beforeRefresh.isEmpty)
        _ = try await relaunched.matches(in: today, teamIDs: nil)
        let afterRefresh = await stub.requests
        XCTAssertEqual(afterRefresh.map { $0.url?.path }, ["/v4/matches"])
    }

    func testUpgradeCanDisplayBuildNineSnapshotOffline() async throws {
        let today = FootballCalendar.day(offset: 0, relativeTo: now)
        let query = [URLQueryItem(name: "competitions", value: "PL,PD,BL1,SA,FL1"),
                     URLQueryItem(name: "dateFrom", value: "2026-11-27"), URLQueryItem(name: "dateTo", value: "2026-12-01")]
        _ = try await client(OfflineTransport("matches")).read(FootballDataV4.Matches.self, path: "matches", query: query, ttl: 180)
        let unavailable = OfflineTransport("matches", status: 503)
        let relaunched = provider(unavailable)
        let cached = await relaunched.cachedMatches(on: today)
        XCTAssertEqual(cached?.map(\.id), [9001])
        let result = try await relaunched.matches(in: today, teamIDs: nil)
        XCTAssertEqual(result.map(\.id), [9001])
    }

    func testDateStripSpans181BeijingDaysAcrossLeapDayAndYearBoundary() throws {
        let anchor = try XCTUnwrap(ISO8601DateFormatter().date(from: "2024-02-28T16:01:00Z"))
        let offsets = FootballCalendar.matchDayOffsets
        let days = offsets.map { FootballCalendar.day(offset: $0, relativeTo: anchor) }
        XCTAssertEqual(days.count, 181)
        XCTAssertEqual(days[0].start, ISO8601DateFormatter().date(from: "2023-11-30T16:00:00Z"))
        XCTAssertEqual(days[180].start, ISO8601DateFormatter().date(from: "2024-05-28T16:00:00Z"))
        for (previous, next) in zip(days, days.dropFirst()) { XCTAssertEqual(previous.end, next.start) }
        XCTAssertEqual([-2, -1, 0, 1, 2].map { FootballCalendar.matchDayTitle(offset: $0, date: days[90 + $0].start) },
                       ["周二", "昨天", "今天", "明天", "周六"])
    }

    func testMatchDetailLocalizesStagesWithoutGuessingOldFormat() throws {
        func fixture(_ stage: String, year: Int?) throws -> MatchDetail {
            let season = year.map { ",\"season\":{\"startDate\":\"\($0)-09-01\"}" } ?? ""
            let json = """
                {"id":500,"utcDate":"2026-12-08T20:00:00Z","status":"TIMED","competition":{"code":"CL"},
                 "homeTeam":{"id":81,"name":"FC Barcelona"},"awayTeam":{"id":86,"name":"Real Madrid CF"},
                 "matchday":6,"stage":"\(stage)","venue":"Spotify Camp Nou"\(season)}
                """
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(FootballDataV4.Match.self, from: Data(json.utf8)).detail(received: Date())
        }
        let l10n = FootballEntityLocalization()
        let latest = try fixture("GROUP_STAGE", year: 2026)
        XCTAssertEqual(l10n.round(for: latest.match), "联赛阶段 第6轮")
        XCTAssertEqual(l10n.round(for: try fixture("GROUP_STAGE", year: 2023).match), "小组赛 第6轮")
        XCTAssertEqual(l10n.round(for: try fixture("QUARTER_FINALS", year: nil).match), "1/4决赛")
        XCTAssertNil(l10n.round(for: try fixture("UNRECOGNIZED", year: 2026).match))
        XCTAssertEqual(l10n.venue(latest.venue), "诺坎普球场")
        // Optional presentation metadata is backward compatible with existing snapshots.
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(latest.match)) as? [String: Any])
        for key in ["matchday", "stage", "seasonStartYear"] { legacy.removeValue(forKey: key) }
        let old = try JSONDecoder().decode(FootballMatch.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertNil(l10n.round(for: old))
    }

    func testTeamSearchMatchesChineseOfficialAndShortNames() throws {
        let data = Data(#"[{"id":263,"name":"Deportivo Alavés","shortName":"Alavés"},{"id":560,"name":"RC Deportivo La Coruña","shortName":"Dépor"}]"#.utf8)
        let teams = try JSONDecoder().decode([FootballDataV4.Club].self, from: data).compactMap { $0.team(in: .laLiga) }
        let l10n = FootballEntityLocalization()
        func ids(_ q: String) -> [Int] { l10n.filterTeams(teams, matching: q).map(\.id) }
        XCTAssertEqual(ids("科鲁"), [560])
        XCTAssertEqual(ids(" ALAVES "), [263])
        XCTAssertEqual(ids("EPORTIVO"), [263, 560])
        XCTAssertEqual(ids("  "), [263, 560])
        XCTAssertEqual(ids("毕尔巴鄂"), [])
        let alias = Team(id: 57, leagueID: .premierLeague,
                         name: FootballEntityName(id: 57, officialName: "Arsenal FC", zhHansName: "阿森纳", shortName: "Gunners"))
        XCTAssertEqual(l10n.filterTeams([alias], matching: "unner").map(\.id), [57])
    }
}
