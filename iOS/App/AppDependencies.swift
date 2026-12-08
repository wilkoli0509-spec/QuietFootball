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
            if let gate {
                provider = SlowScoreFixtureProvider(initialGate: gate)
            } else {
                provider = MockFootballDataProvider()
            }
            let dependencies = AppDependencies(provider: provider, repository: UserDefaultsFavoritesRepository(defaults: defaults))
            // Slow test fixtures remain visibly marked demo and never poll the network.
            dependencies.uiScoreFixtureGate = gate
            dependencies.isDemo = true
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
#endif
