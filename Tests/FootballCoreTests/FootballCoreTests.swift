import XCTest
@testable import FootballCore

final class FootballCoreTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-09-28T22:30:00Z")!
    func testFiveLeaguesAndChineseCoverage() {
        XCTAssertEqual(LeagueID.allCases.count, 8)
        XCTAssertEqual(LeagueID.ligue1.rawValue, 5)
        XCTAssertEqual(Set(MockFootballDataProvider.leagues.map(\.id)), Set(LeagueID.europeanDomesticLeagues))
        let l10n = FootballEntityLocalization()
        for team in MockFootballDataProvider.sampleTeams {
            XCTAssertNotEqual(l10n.team(team.name), team.name.officialName)
            XCTAssertFalse(l10n.team(team.name).contains("球队 #"))
        }
        XCTAssertEqual(l10n.team(MockFootballDataProvider.sampleTeams[0].name), "阿森纳")
    }
    func testLocalizationFallbackAndEditorialOverride() {
        let name = FootballEntityName(id: 100, officialName: "Unknown FC", zhHansName: " ")
        XCTAssertEqual(FootballEntityLocalization().team(name), "Unknown FC")
        XCTAssertEqual(FootballEntityLocalization(teamChineseNames: [100: "中文名"]).team(name), "中文名")
        let player = Player(id: 7, officialName: "Untranslated Player", zhHansName: nil,
                            nationality: "FR", position: .forward)
        XCTAssertEqual(FootballEntityLocalization().player(player), "Untranslated Player")
        XCTAssertEqual(FootballEntityLocalization(playerChineseNames: [7: "已审核名字"]).player(player), "已审核名字")
    }
    func testChineseAliasesAndAccentedNamesMatchWithoutRenamingUnknowns() {
        let l10n = FootballEntityLocalization()
        let real = MockFootballDataProvider.sampleTeams.first { $0.name.officialName == "Real Madrid" }!
        let barca = MockFootballDataProvider.sampleTeams.first { $0.name.officialName == "Barcelona" }!
        let bodo = Team(id: 8001, leagueID: .championsLeague,
                        name: FootballEntityName(id: 8001, officialName: "FK Bodø/Glimt"))
        let sporting = Team(id: 8002, leagueID: .championsLeague,
                            name: FootballEntityName(id: 8002, officialName: "Sporting Clube de Portugal"))
        let other = Team(id: 8003, leagueID: .championsLeague,
                         name: FootballEntityName(id: 8003, officialName: "Sporting Kansas City"))
        let teams = [real, barca, bodo, sporting, other]
        XCTAssertEqual(l10n.filterTeams(teams, matching: "皇马").map(\.id), [real.id])
        XCTAssertEqual(l10n.filterTeams(teams, matching: "Barca").map(\.id), [barca.id])
        XCTAssertEqual(l10n.filterTeams(teams, matching: " hjmdl ").map(\.id), [real.id])
        XCTAssertEqual(l10n.filterTeams(teams, matching: "BODO GLIMT").map(\.id), [bodo.id])
        XCTAssertEqual(l10n.filterTeams(teams, matching: "里斯本竞技").map(\.id), [sporting.id])
        XCTAssertEqual(l10n.team(bodo.name), "博德闪耀")
        XCTAssertEqual(l10n.team(other.name), "Sporting Kansas City")
        XCTAssertEqual(l10n.player(Player(id: 77, officialName: "Kylian Mbappe", zhHansName: nil,
                                         nationality: "France", position: .forward)), "基利安·姆巴佩")
        XCTAssertEqual(l10n.venue("Spotify Camp Nou"), "诺坎普球场")
        XCTAssertEqual(l10n.venue("Unknown Stadium"), "Unknown Stadium")
        XCTAssertNil(l10n.venue(nil))
    }

    func testShanghaiDayBoundaries() {
        let interval = FootballCalendar.day(offset: 0, relativeTo: now)
        XCTAssertEqual(interval.start, ISO8601DateFormatter().date(from: "2026-09-28T16:00:00Z"))
        XCTAssertEqual(interval.duration, 86_400)
        XCTAssertEqual(FootballCalendar.day(offset: -1, relativeTo: now).end, interval.start)
    }
    func testMatchCalendarOffsetUsesBeijingDaysAndClampsToSupportedRange() throws {
        let formatter = ISO8601DateFormatter()
        let beforeMidnight = try XCTUnwrap(formatter.date(from: "2026-12-31T15:59:59Z"))
        let afterMidnight = try XCTUnwrap(formatter.date(from: "2026-12-31T16:00:00Z"))
        XCTAssertEqual(FootballCalendar.matchDayOffset(from: beforeMidnight, to: afterMidnight), 1)
        XCTAssertEqual(FootballCalendar.matchDayOffset(from: afterMidnight, to: beforeMidnight), -1)
        XCTAssertEqual(FootballCalendar.matchDayOffset(from: afterMidnight, to: beforeMidnight.addingTimeInterval(-100 * 86400)), -90)
    }

    func testFixturesAndExclusiveEnd() async throws {
        let provider = MockFootballDataProvider(referenceDate: now)
        let today = try await provider.matches(in: FootballCalendar.day(offset: 0, relativeTo: now))
        XCTAssertEqual(today.count, 10)
        XCTAssertEqual(Set(today.map(\.leagueID)), Set(LeagueID.europeanDomesticLeagues))
        XCTAssertEqual(today.filter { $0.status.isLive }.count, 5)
        let first = try XCTUnwrap(today.first)
        let excluded = try await provider.matches(in: DateInterval(start: now, end: first.kickoff))
        XCTAssertFalse(excluded.contains { $0.id == first.id })
        let yesterday = try await provider.matches(in: FootballCalendar.day(offset: -1, relativeTo: now))
        XCTAssertTrue(yesterday.allSatisfy { $0.status == .finished && $0.score != nil })
        let tomorrow = try await provider.matches(in: FootballCalendar.day(offset: 1, relativeTo: now))
        XCTAssertTrue(tomorrow.allSatisfy { $0.status == .scheduled && $0.score == nil })
    }
    func testFavoritesFilterEitherSideWithoutDuplicates() async throws {
        let provider = MockFootballDataProvider(referenceDate: now)
        let interval = FootballCalendar.followingWindow(relativeTo: now)
        let matches = try await provider.matches(in: interval, teamIDs: [101, 102])
        XCTAssertEqual(matches.count, 3)
        XCTAssertEqual(Set(matches.map(\.id)).count, matches.count)
        XCTAssertTrue(matches.allSatisfy { $0.home.id == 101 && $0.away.id == 102 })
        let empty = try await provider.matches(in: interval, teamIDs: [])
        XCTAssertTrue(empty.isEmpty)
    }
    func testStandingsAreInternallyConsistent() async throws {
        for league in LeagueID.europeanDomesticLeagues {
            let rows = try await MockFootballDataProvider().standings(for: league)
            XCTAssertFalse(rows.isEmpty)
            for row in rows {
                XCTAssertEqual(row.team.leagueID, league)
                XCTAssertEqual(row.played, row.won + row.drawn + row.lost)
                XCTAssertEqual(row.points, row.won * 3 + row.drawn)
            }
        }
    }
    func testDetailEventsLineupsAndEmptyPregame() async throws {
        let provider = MockFootballDataProvider(referenceDate: now)
        let detail = try await provider.matchDetail(id: 2010)
        XCTAssertEqual(detail.lineups.count, 2)
        XCTAssertTrue(detail.lineups.allSatisfy { $0.starters.count == 11 })
        XCTAssertEqual(Set(detail.events.map(\.kind)), [.goal, .yellowCard, .redCard, .substitution])
        XCTAssertEqual(detail.events.filter { $0.kind == .goal && $0.teamID == detail.match.home.id }.count, detail.match.score?.home)
        XCTAssertEqual(detail.events.filter { $0.kind == .goal && $0.teamID == detail.match.away.id }.count, detail.match.score?.away)
        XCTAssertEqual(detail.statistics.count, 5)
        let pregame = try await provider.matchDetail(id: 3010)
        XCTAssertTrue(pregame.events.isEmpty && pregame.lineups.isEmpty && pregame.statistics.isEmpty)
        do { _ = try await provider.matchDetail(id: -1); XCTFail("Expected missing match") }
        catch { XCTAssertEqual(error as? FootballDataError, .matchNotFound(-1)) }
    }
    func testRoundTripBackendNeutralModels() async throws {
        let original = try await MockFootballDataProvider(referenceDate: now).matchDetail(id: 2010)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MatchDetail.self, from: data)
        XCTAssertEqual(decoded.match, original.match)
        XCTAssertEqual(decoded.events, original.events)
    }
    func testCachePolicy() {
        XCTAssertEqual(CachePolicy.matchTTL(status: .secondHalf), 45)
        XCTAssertEqual(CachePolicy.matchTTL(status: .scheduled), 300)
        XCTAssertGreaterThan(CachePolicy.matchTTL(status: .finished), 3600)
        XCTAssertEqual(CachePolicy.standings, 600)
        XCTAssertEqual(CachePolicy.profile, 86400)
        XCTAssertEqual(CachePolicy.transfers, 2700)
    }
    func testFavoritesPersistAndRemove() throws {
        let suite = "FootballCoreTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = UserDefaultsFavoritesRepository(defaults: defaults)
        XCTAssertTrue(first.load().isEmpty)
        first.save([101, 102])
        let relaunched = UserDefaultsFavoritesRepository(defaults: defaults)
        XCTAssertEqual(relaunched.load(), [101, 102])
        relaunched.save([102])
        XCTAssertEqual(first.load(), [102])
        relaunched.save([])
        XCTAssertTrue(first.load().isEmpty)
    }
}
