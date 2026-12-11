import Foundation

/// Domestic competitions are served by an explicitly configured relay. No upstream credential is in the app.
public struct ChinaFootballProvider: FootballDataProvider {
    private static let offset = 100_000_000
    private let relay: ChinaRelayClient

    public init(baseURL: URL) { relay = ChinaRelayClient(baseURL: baseURL) }
    init(baseURL: URL, transport: @escaping ChinaRelayClient.Transport) {
        relay = ChinaRelayClient(baseURL: baseURL, transport: transport)
    }

    public static func ownsMatchID(_ id: Int) -> Bool { (offset..<(offset * 2)).contains(id) }
    public static func ownsTeamID(_ id: Int) -> Bool { ownsMatchID(id) }

    fileprivate static func namespaced(_ id: Int) -> Int? {
        guard (1..<offset).contains(id) else { return nil }
        return offset + id
    }

    private static func isoDay(_ date: Date) -> String {
        let c = FootballCalendar.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    private func fixturesQuery(_ interval: DateInterval) -> [String: String] {
        ["from": Self.isoDay(interval.start), "to": Self.isoDay(interval.end.addingTimeInterval(-1))]
    }

    private func matches(_ result: ChinaRelayResult<ChinaFixture>, in interval: DateInterval,
                         teamIDs: Set<Int>?) -> [FootballMatch] {
        result.response.compactMap { $0.domain(updatedAt: result.fetchedAt) }
            .filter { match in
                interval.start <= match.kickoff && match.kickoff < interval.end &&
                (teamIDs.map { $0.contains(match.home.id) || $0.contains(match.away.id) } ?? true)
            }
            .sorted { ($0.kickoff, $0.id) < ($1.kickoff, $1.id) }
    }

    public func matches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        guard interval.duration > 0,
              teamIDs.map({ $0.contains(where: Self.ownsTeamID) }) ?? true else { return [] }
        let result = try await relay.read(ChinaFixture.self, path: "fixtures", query: fixturesQuery(interval))
        return matches(result, in: interval, teamIDs: teamIDs)
    }

    public func cachedMatches(on day: DateInterval) async -> [FootballMatch]? {
        guard let result = await relay.cached(ChinaFixture.self, path: "fixtures", query: fixturesQuery(day)) else { return nil }
        return matches(result, in: day, teamIDs: nil)
    }

    public func standings(for leagueID: LeagueID) async throws -> [Standing] {
        guard leagueID == .chineseSuperLeague else { return [] }
        let result = try await relay.read(ChinaTable.self, path: "standings", query: [:])
        return result.response.flatMap { table in
            table.league.standings.flatMap { $0 }.compactMap { $0.standing(season: table.league.season) }
        }.sorted { $0.rank < $1.rank }
    }

    public func teams() async throws -> [Team] {
        var seen = Set<Int>()
        return try await standings(for: .chineseSuperLeague).map(\.team).filter { seen.insert($0.id).inserted }
    }

    public func cachedMatchDetail(id: Int) async -> MatchDetail? {
        guard Self.ownsMatchID(id),
              let result = await relay.cached(ChinaFixture.self, path: "detail",
                                              query: ["id": String(id - Self.offset)]) else { return nil }
        return try? detail(result, id: id)
    }

    public func matchDetail(id: Int) async throws -> MatchDetail {
        guard Self.ownsMatchID(id) else { throw FootballDataError.matchNotFound(id) }
        let result = try await relay.read(ChinaFixture.self, path: "detail", query: ["id": String(id - Self.offset)])
        return try detail(result, id: id)
    }

    private func detail(_ result: ChinaRelayResult<ChinaFixture>, id: Int) throws -> MatchDetail {
        guard let fixture = result.response.first(where: { Self.namespaced($0.fixture.id) == id }),
              let match = fixture.domain(updatedAt: result.fetchedAt) else { throw FootballDataError.matchNotFound(id) }
        return MatchDetail(match: match, events: (fixture.events ?? []).enumerated().compactMap { $0.element.domain(index: $0.offset) },
                           lineups: (fixture.lineups ?? []).compactMap(\.domain),
                           statistics: ChinaStatistics.domain(fixture.statistics ?? [], match: match),
                           venue: fixture.fixture.venue?.name)
    }
}

struct ChinaRelayResult<Row: Decodable & Sendable>: Decodable, Sendable {
    let fetchedAt: Date
    let response: [Row]
}

actor ChinaRelayClient {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    private let baseURL: URL
    private let transport: Transport
    private var cache: [URL: Data] = [:]
    private var pending: [URL: Task<Data, Error>] = [:]
    init(baseURL: URL, transport: @escaping Transport = ChinaRelayClient.fetch) {
        self.baseURL = baseURL
        self.transport = transport
    }

    private static let session = URLSession(configuration: .ephemeral, delegate: ChinaRelayNoRedirects(), delegateQueue: nil)
    private static let fetch: Transport = { request in
        let (data, reply) = try await session.data(for: request)
        guard let http = reply as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    private func endpoint(_ path: String, query: [String: String]) throws -> URL {
        guard baseURL.scheme?.lowercased() == "https", baseURL.host != nil,
              baseURL.user == nil, baseURL.password == nil, baseURL.query == nil, baseURL.fragment == nil,
              var parts = URLComponents(url: baseURL.appendingPathComponent("v1").appendingPathComponent("china")
                    .appendingPathComponent(path), resolvingAgainstBaseURL: false) else { throw URLError(.badURL) }
        if !query.isEmpty {
            parts.queryItems = query.keys.sorted().map { URLQueryItem(name: $0, value: query[$0]) }
        }
        guard let url = parts.url else { throw URLError(.badURL) }
        return url
    }

    private static func decode<R: Decodable & Sendable>(_ type: R.Type, _ data: Data) throws -> ChinaRelayResult<R> {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(ChinaRelayResult<R>.self, from: data)
    }

    func cached<R: Decodable & Sendable>(_ type: R.Type, path: String, query: [String: String]) -> ChinaRelayResult<R>? {
        guard let url = try? endpoint(path, query: query), let data = cache[url] else { return nil }
        return try? Self.decode(type, data)
    }

    func read<R: Decodable & Sendable>(_ type: R.Type, path: String, query: [String: String]) async throws -> ChinaRelayResult<R> {
        try Task.checkCancellation()
        let url = try endpoint(path, query: query)
        let previous = cache[url]
        do {
            let task: Task<Data, Error>
            if let existing = pending[url] { task = existing }
            else {
                task = Task {
                    defer { pending[url] = nil }
                    let (bytes, reply) = try await transport(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                                                       timeoutInterval: 12))
                    guard reply.statusCode == 200 else {
                        if reply.statusCode == 404 && path == "detail" { throw URLError(.fileDoesNotExist) }
                        throw URLError(.badServerResponse)
                    }
                    _ = try Self.decode(type, bytes)
                    if cache.count >= 64 && cache[url] == nil { cache.removeAll(keepingCapacity: true) }
                    cache[url] = bytes
                    return bytes
                }
                pending[url] = task
            }
            let data = try await task.value
            try Task.checkCancellation()
            return try Self.decode(type, data)
        } catch {
            try Task.checkCancellation()
            if let previous, let result = try? Self.decode(type, previous) { return result }
            throw error
        }
    }
}

private final class ChinaRelayNoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private struct ChinaSide: Decodable, Sendable {
    let id: Int?
    let name, logo: String?
    func domain(_ league: LeagueID) -> Team? {
        guard let id, let name, let key = ChinaFootballProvider.namespaced(id), !name.isEmpty else { return nil }
        let url = logo.flatMap { URL(string: $0) }
        return Team(id: key, leagueID: league,
                    name: FootballEntityName(id: key, officialName: name,
                                             zhHansName: ChineseClubName.resolve(name), shortName: name),
                    crestURL: url?.scheme?.lowercased() == "https" && url?.host != nil ? url : nil)
    }
}

private enum ChineseClubName {
    private static let groups: [(String, [String])] = [
        ("上海海港", ["Shanghai Port", "Shanghai SIPG"]),
        ("上海申花", ["Shanghai Shenhua"]),
        ("成都蓉城", ["Chengdu Rongcheng", "Chengdu Better City"]),
        ("北京国安", ["Beijing Guoan", "Beijing Sinobo Guoan"]),
        ("山东泰山", ["Shandong Taishan", "Shandong Luneng"]),
        ("浙江队", ["Zhejiang", "Zhejiang FC", "Zhejiang Professional", "Hangzhou Greentown"]),
        ("天津津门虎", ["Tianjin Jinmen Tiger", "Tianjin Teda"]),
        ("河南队", ["Henan", "Henan FC", "Henan Jianye", "Henan Songshan Longmen"]),
        ("武汉三镇", ["Wuhan Three Towns"]),
        ("青岛海牛", ["Qingdao Hainiu", "Qingdao Jonoon"]),
        ("青岛西海岸", ["Qingdao West Coast", "Qingdao Youth Island"]),
        ("深圳新鹏城", ["Shenzhen Peng City", "Shenzhen Xinpengcheng", "Sichuan Jiuniu"]),
        ("梅州客家", ["Meizhou Hakka"]),
        ("云南玉昆", ["Yunnan Yukun"]),
        ("大连英博", ["Dalian Yingbo", "Dalian Zhixing"]),
        ("长春亚泰", ["Changchun Yatai"]),
        ("辽宁铁人", ["Liaoning Tieren", "Liaoning Shenyang Urban", "Shenyang Urban"]),
        ("重庆铜梁龙", ["Chongqing Tongliang Long", "Chongqing Tonglianglong"]),
        ("广东广州豹", ["Guangdong GZ-Power", "Guangdong Guangzhou Power", "Guangzhou E-Power"]),
        ("佛山南狮", ["Foshan Nanshi", "Dongguan Guanlian"]),
        ("南京城市", ["Nanjing City"]),
        ("苏州东吴", ["Suzhou Dongwu"]),
        ("上海嘉定汇龙", ["Shanghai Jiading Huilong"]),
        ("陕西联合", ["Shaanxi Union", "Shaanxi Chang'an Union"]),
        ("广西平果", ["Guangxi Pingguo", "Guangxi Pingguo Haliao"]),
        ("石家庄功夫", ["Shijiazhuang Gongfu"]),
        ("延边龙鼎", ["Yanbian Longding"]),
        ("黑龙江冰城", ["Heilongjiang Ice City"]),
        ("无锡吴钩", ["Wuxi Wugou"]),
        ("南通支云", ["Nantong Zhiyun"]),
        ("江西庐山", ["Jiangxi Lushan"]),
        ("广州队", ["Guangzhou FC", "Guangzhou Evergrande"]),
        ("宁波队", ["Ningbo FC"]),
        ("深圳青年人", ["Shenzhen Juniors", "Shenzhen Youth"]),
        ("贵州筑城竞技", ["Guizhou Zhucheng Athletic"]),
        ("大连鲲城", ["Dalian Kuncheng"]),
        ("昆山队", ["Kunshan FC"])
    ]
    private static let names = Dictionary(uniqueKeysWithValues: groups.flatMap { group in
        group.1.map { ($0.lowercased(), group.0) }
    })
    static func resolve(_ value: String) -> String? {
        let key = value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let localized = names[key] { return localized }
        if key.hasSuffix(" fc") { return names[String(key.dropLast(3))] }
        return nil
    }
}

private struct ChinaFixture: Decodable, Sendable {
    struct Fixture: Decodable, Sendable {
        struct Status: Decodable, Sendable { let short: String; let elapsed: Int? }
        struct Venue: Decodable, Sendable { let name: String? }
        let id: Int
        let timestamp: TimeInterval
        let status: Status
        let venue: Venue?
    }
    struct Teams: Decodable, Sendable { let home, away: ChinaSide }
    struct Goals: Decodable, Sendable {
        let home, away: Int?
        var domain: Score? { home.flatMap { h in away.map { Score(home: h, away: $0) } } }
    }
    struct SegmentScores: Decodable, Sendable { let halftime: Goals? }
    let competition: String
    let fixture: Fixture
    let teams: Teams
    let goals: Goals
    let score: SegmentScores?
    let events: [ChinaEvent]?
    let lineups: [ChinaLineup]?
    let statistics: [ChinaStatistics]?

    func domain(updatedAt: Date) -> FootballMatch? {
        let league: LeagueID
        switch competition {
        case "csl": league = .chineseSuperLeague
        case "fa-cup": league = .chineseFACup
        default: return nil
        }
        guard let id = ChinaFootballProvider.namespaced(fixture.id),
              let home = teams.home.domain(league), let away = teams.away.domain(league) else { return nil }
        let status: MatchStatus
        switch fixture.status.short {
        case "NS", "TBD": status = .scheduled
        case "1H": status = .firstHalf
        case "HT", "BT": status = .halfTime
        case "2H": status = .secondHalf
        case "ET": status = .extraTime
        case "P": status = .penalties
        case "LIVE": status = .inPlay
        case "FT", "AET", "PEN", "AWD", "WO": status = .finished
        case "PST": status = .postponed
        case "CANC", "ABD": status = .cancelled
        case "INT", "SUSP": status = .suspended
        default: status = .unknown
        }
        return FootballMatch(id: id, leagueID: league, home: home, away: away,
                             kickoff: Date(timeIntervalSince1970: fixture.timestamp), status: status,
                             minute: fixture.status.elapsed, score: status == .scheduled ? nil : goals.domain,
                             updatedAt: updatedAt, halfTimeScore: score?.halftime?.domain)
    }
}

private struct ChinaTable: Decodable, Sendable {
    struct League: Decodable, Sendable {
        let season: Int?
        let standings: [[Row]]
    }
    struct Row: Decodable, Sendable {
        struct Record: Decodable, Sendable {
            struct Goals: Decodable, Sendable { let `for`, against: Int? }
            let played, win, draw, lose: Int
            let goals: Goals?
        }
        let rank, points, goalsDiff: Int
        let team: ChinaSide
        let all: Record
        func standing(season: Int?) -> Standing? {
            guard let side = team.domain(.chineseSuperLeague) else { return nil }
            return Standing(rank: rank, team: side, played: all.played, won: all.win,
                            drawn: all.draw, lost: all.lose, goalDifference: goalsDiff, points: points,
                            goalsFor: all.goals?.for, goalsAgainst: all.goals?.against,
                            seasonLabel: season.map { String($0) })
        }
    }
    let league: League
}

private struct ChinaPlayer: Decodable, Sendable {
    let id: Int?
    let name, pos: String?
    let number: Int?
    var domain: Player? {
        guard let id, let name, let key = ChinaFootballProvider.namespaced(id) else { return nil }
        let positions: [String: Position] = ["G": .goalkeeper, "D": .defender, "M": .midfielder, "F": .forward]
        return Player(id: key, officialName: name, zhHansName: nil, nationality: nil,
                      position: positions[pos ?? ""], shirtNumber: number)
    }
}
private struct ChinaEvent: Decodable, Sendable {
    struct Time: Decodable, Sendable { let elapsed, extra: Int? }
    struct Side: Decodable, Sendable { let id: Int? }
    let type: String
    let detail: String?
    let time: Time
    let team: Side
    let player, assist: ChinaPlayer?
    func domain(index: Int) -> MatchEvent? {
        let kind: EventKind
        switch (type.lowercased(), (detail ?? "").lowercased()) {
        case ("goal", "normal goal"), ("goal", "own goal"), ("goal", "penalty"): kind = .goal
        case ("card", "yellow card"): kind = .yellowCard
        case ("card", "red card"), ("card", "yellow-red card"), ("card", "second yellow card"): kind = .redCard
        case ("subst", _): kind = .substitution
        default: return nil
        }
        guard let minute = time.elapsed, let id = team.id, let teamID = ChinaFootballProvider.namespaced(id) else { return nil }
        return MatchEvent(id: index, minute: minute, addedMinute: time.extra, teamID: teamID,
                          kind: kind, player: player?.domain,
                          incomingPlayer: kind == .substitution ? assist?.domain : nil,
                          assist: kind == .goal ? assist?.domain : nil)
    }
}
private struct ChinaLineup: Decodable, Sendable {
    struct Slot: Decodable, Sendable { let player: ChinaPlayer }
    let team: ChinaSide
    let formation: String?
    let startXI, substitutes: [Slot]?
    var domain: Lineup? {
        let players = (startXI ?? []).compactMap { $0.player.domain }
        guard let rawID = team.id, let id = ChinaFootballProvider.namespaced(rawID), !players.isEmpty else { return nil }
        return Lineup(teamID: id, formation: formation ?? "", starters: players,
                      substitutes: substitutes?.compactMap { $0.player.domain })
    }
}
private struct ChinaStatistics: Decodable, Sendable {
    struct Entry: Decodable, Sendable {
        let type: String
        let value: Int?
        enum Keys: String, CodingKey { case type, value }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            type = try c.decode(String.self, forKey: .type)
            if let n = try? c.decode(Int.self, forKey: .value) { value = n }
            else if let s = try? c.decode(String.self, forKey: .value) {
                value = Int(s.trimmingCharacters(in: CharacterSet(charactersIn: "% ")))
            } else { value = nil }
        }
    }
    let team: ChinaSide
    let statistics: [Entry]
    static func domain(_ response: [Self], match: FootballMatch) -> [MatchStatistic] {
        let home = response.first { $0.team.id.flatMap(ChinaFootballProvider.namespaced) == match.home.id }
        let away = response.first { $0.team.id.flatMap(ChinaFootballProvider.namespaced) == match.away.id }
        let types: [(String, StatisticKind)] = [("Ball Possession", .possession), ("Total Shots", .shots),
            ("Shots on Goal", .shotsOnTarget), ("Corner Kicks", .corners), ("Fouls", .fouls), ("Offsides", .offsides),
            ("Yellow Cards", .yellowCards), ("Total passes", .passes), ("Passes %", .passAccuracy)]
        return types.compactMap { name, kind in
            guard let h = home?.statistics.first(where: { $0.type == name })?.value,
                  let a = away?.statistics.first(where: { $0.type == name })?.value else { return nil }
            return MatchStatistic(kind: kind, home: h, away: a)
        }
    }
}
