import SwiftUI
import UIKit
import FootballCore

@MainActor
final class AppDependencies: ObservableObject {
    @Published private(set) var isDemo: Bool
    private let configuredProvider: any FootballDataProvider
    private let configuredFavorites: FavoritesStore
    private(set) var provider: any FootballDataProvider
    var hasChinaFeed: Bool { (provider as? CompetitionFootballProvider)?.hasChinaFeed == true }
    var canRetry: Bool { isDemo && !(configuredProvider is MockFootballDataProvider) }
    private var configuredFollowingCache: FollowingDiskCache = .shared
    var followingCache: FollowingDiskCache? {
        return isDemo ? nil : configuredFollowingCache
    }
    let standingsCache = StandingsSnapshotCache()
    let localization: FootballEntityLocalization
    let pitchShots: PitchShotProvider?
    #if DEBUG
    private(set) var uiScoreFixtureGate: UIScoreFixtureGate?
    #endif
    private(set) var favorites: FavoritesStore
    init(provider: any FootballDataProvider = MockFootballDataProvider(),
         repository: any FavoritesRepository = UserDefaultsFavoritesRepository(),
         pitchShots: PitchShotProvider? = nil) {
        self.pitchShots = pitchShots
        configuredProvider = provider
        configuredFavorites = FavoritesStore(repository: repository)
        isDemo = provider is MockFootballDataProvider
        self.provider = provider
        localization = FootballEntityLocalization()
        favorites = configuredFavorites
    }
    static func runtime() -> AppDependencies {
        #if DEBUG
        if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" { return .preview() }
        if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
            let suite = "quietfootball.ui-tests"
            let defaults = UserDefaults(suiteName: suite)!
            if ProcessInfo.processInfo.arguments.contains("--reset-ui-favorites") {
                defaults.removePersistentDomain(forName: suite)
            }
            let gate = ProcessInfo.processInfo.arguments.contains("--ui-score-delay") ? UIScoreFixtureGate() : nil
            let provider: any FootballDataProvider
            let followingFixture = ProcessInfo.processInfo.arguments.contains("--ui-following-offline")
            let diagnostic = ProcessInfo.processInfo.environment["UI_DIAGNOSTIC_SAMPLE"].flatMap {
                try? JSONDecoder().decode(OfflineUIFixture.Sample.self, from: Data($0.utf8))
            }
            if let diagnostic {
                provider = OfflineUIFixture(delayFollowing: followingFixture, sample: diagnostic)
            } else if let gate {
                provider = SlowScoreFixtureProvider(initialGate: gate)
            } else {
                provider = MockFootballDataProvider()
            }
            let repository = UserDefaultsFavoritesRepository(defaults: defaults, footballDataIDs: diagnostic != nil)
            let dependencies = AppDependencies(provider: provider, repository: repository)
            // Isolate fixture favorites and disk cache from both the device user and other tests.
            if followingFixture {
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ui-following-cache")
                if ProcessInfo.processInfo.arguments.contains("--reset-ui-favorites") {
                    try? FileManager.default.removeItem(at: directory)
                    if let diagnostic { dependencies.favorites.toggle(diagnostic.detail.match.home.id) }
                }
                dependencies.configuredFollowingCache = FollowingDiskCache(directory: directory)
            }
            dependencies.uiScoreFixtureGate = gate
            dependencies.isDemo = diagnostic == nil
            return dependencies
        }
        #endif
        let data = NSDataAsset(name: "FootballDataToken")?.data
        let token = data.flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !token.isEmpty else { return AppDependencies() }
        let urlData = NSDataAsset(name: "ChinaFeedURL")?.data
        let url = urlData.flatMap { String(data: $0, encoding: .utf8) }
            .flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let china: ChinaFootballProvider?
        if let url, url.scheme?.lowercased() == "https", url.host != nil,
           url.user == nil, url.password == nil, url.query == nil, url.fragment == nil {
            china = ChinaFootballProvider(baseURL: url)
        } else { china = nil }
        let provider = CompetitionFootballProvider(europe: FootballDataOrgProvider(token: token), china: china)
        let pitchAsset = NSDataAsset(name: "PitchEnrichmentURL")?.data
        let pitchEndpoint = pitchAsset.flatMap { String(data: $0, encoding: .utf8) }
            .flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let pitchShots = pitchEndpoint.flatMap { PitchShotProvider(endpoint: $0) }
        return AppDependencies(provider: provider, repository: UserDefaultsFavoritesRepository(footballDataIDs: true),
                               pitchShots: pitchShots)
    }
    // Switch the whole session, including its favorites namespace and navigation.
    // A detail ID from a real fixture must never be looked up in the demo catalogue.
    func read<T>(_ operation: (any FootballDataProvider) async throws -> T) async throws -> T {
        do { return try await operation(provider) }
        catch {
            try Task.checkCancellation()
            guard !isDemo, !(error is CancellationError) else { throw error }
            provider = MockFootballDataProvider()
            favorites = FavoritesStore(repository: UserDefaultsFavoritesRepository())
            isDemo = true
            throw CancellationError()
        }
    }
    func retryConfiguredSource() {
        guard canRetry else { return }
        provider = configuredProvider
        favorites = configuredFavorites
        isDemo = false
    }
    static func preview() -> AppDependencies {
        AppDependencies(repository: PreviewFavoritesRepository())
    }
}
private final class PreviewFavoritesRepository: FavoritesRepository {
    private var ids: Set<Int> = [101]
    func load() -> Set<Int> { ids }
    func save(_ ids: Set<Int>) { self.ids = ids }
}

#if DEBUG
// A launch-time timer can expire before XCTest obtains its first accessibility
// snapshot. Hold transient initial scores and detail until the test observes them.
@MainActor
final class UIScoreFixtureGate: ObservableObject {
    @Published private(set) var isReleased = false
    @Published private(set) var detailPending = false
    private var detailReleased = false

    func release() { isReleased = true }

    func releaseDetail() {
        detailReleased = true
        detailPending = false
    }

    func waitForDetail() async throws {
        if !detailReleased { detailPending = true }
        while !detailReleased {
            try await Task.sleep(for: .milliseconds(50))
        }
        try Task.checkCancellation()
    }

    func wait() async throws {
        while !isReleased {
            try await Task.sleep(for: .milliseconds(50))
        }
        try Task.checkCancellation()
    }
}

private actor SlowScoreFixtureProvider: FootballDataProvider {
    private let sample = MockFootballDataProvider()
    private let initialGate: UIScoreFixtureGate
    private var deliveredInitialList = false

    init(initialGate: UIScoreFixtureGate) {
        self.initialGate = initialGate
    }

    func matches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        if deliveredInitialList {
            try await Task.sleep(for: .seconds(14))
        } else {
            try await initialGate.wait()
            deliveredInitialList = true
        }
        return try await sample.matches(in: interval, teamIDs: teamIDs)
    }

    func matchDetail(id: Int) async throws -> MatchDetail {
        try await initialGate.waitForDetail()
        return try await sample.matchDetail(id: id)
    }

    func standings(for leagueID: LeagueID) async throws -> [Standing] {
        try await sample.standings(for: leagueID)
    }

    func teams() async throws -> [Team] {
        try await sample.teams()
    }
}
// Synthetic transport data with provider IDs. No token or network is used.
private actor OfflineUIFixture: FootballDataProvider {
    struct Sample: Decodable, Sendable {
        let detail: MatchDetail
        let standings: [Standing]
    }

    private let sample: Sample
    private let delayFollowing: Bool
    private var directoryAttempts = 0
    private var followingAttempts = 0

    init(delayFollowing: Bool, sample: Sample) {
        self.delayFollowing = delayFollowing
        self.sample = sample
    }

    private func simulateNetwork(attempt: Int) async throws {
        guard delayFollowing else { return }
        if attempt == 1 { try await Task.sleep(for: .seconds(60)) }
        if attempt <= 2 { throw URLError(.notConnectedToInternet) }
    }

    func teams() async throws -> [Team] {
        directoryAttempts += 1
        try await simulateNetwork(attempt: directoryAttempts)
        return sample.standings.map(\.team)
    }

    func matches(in interval: DateInterval, teamIDs: Set<Int>?) async throws -> [FootballMatch] {
        let match = sample.detail.match
        if let teamIDs {
            followingAttempts += 1
            try await simulateNetwork(attempt: followingAttempts)
            guard teamIDs.contains(match.home.id) || teamIDs.contains(match.away.id) else { return [] }
        }
        return interval.contains(match.kickoff) ? [match] : []
    }

    func standings(for leagueID: LeagueID) async throws -> [Standing] {
        sample.standings.filter { $0.team.leagueID == leagueID }
    }

    func matchDetail(id: Int) async throws -> MatchDetail {
        guard id == sample.detail.match.id else { throw FootballDataError.matchNotFound(id) }
        return sample.detail
    }
}
#endif

@MainActor
final class StandingsSnapshotCache {
    private struct Snapshot: Codable {
        let updatedAt: Date
        let season: String?
        let rows: [Standing]
    }
    private var cached: [LeagueID: Snapshot] = [:]
    private var pending: [LeagueID: Task<[Standing], Error>] = [:]
    private let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("standings-v1", isDirectory: true)
    private var persistent: Bool {
        !ProcessInfo.processInfo.arguments.contains("--ui-testing")
    }

    private func snapshot(_ league: LeagueID) -> Snapshot? {
        if let snapshot = cached[league] { return snapshot }
        guard persistent, let data = try? Data(contentsOf: file(league)),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              snapshot.season == snapshot.rows.first?.seasonLabel else { return nil }
        cached[league] = snapshot
        return snapshot
    }

    func rows(_ league: LeagueID) -> [Standing]? {
        guard let snapshot = snapshot(league),
              Date().timeIntervalSince(snapshot.updatedAt) < 7 * 24 * 3600 else { return nil }
        return snapshot.rows
    }

    func refresh(_ league: LeagueID, provider: any FootballDataProvider,
                 force: Bool = false) async throws -> [Standing] {
        if let request = pending[league] { return try await request.value }
        if !force, let snapshot = snapshot(league),
           Date().timeIntervalSince(snapshot.updatedAt) < 4 * 3600 { return snapshot.rows }
        let request = Task {
            let rows = try await provider.standings(for: league)
            if !rows.isEmpty {
                let result = Snapshot(updatedAt: Date(), season: rows.first?.seasonLabel, rows: rows)
                cached[league] = result
                if persistent, let data = try? JSONEncoder().encode(result) {
                    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    try? data.write(to: file(league), options: .atomic)
                }
            }
            return rows.isEmpty ? (self.rows(league) ?? rows) : rows
        }
        pending[league] = request
        defer { pending[league] = nil }
        return try await request.value
    }

    private func file(_ league: LeagueID) -> URL {
        directory.appendingPathComponent("\(league.rawValue).json")
    }
}
