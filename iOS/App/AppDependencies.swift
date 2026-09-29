import SwiftUI
import FootballCore

@MainActor
final class AppDependencies: ObservableObject {
    let provider: any FootballDataProvider
    let localization: FootballEntityLocalization
    let favorites: FavoritesStore
    init(provider: any FootballDataProvider = MockFootballDataProvider(),
         repository: any FavoritesRepository = UserDefaultsFavoritesRepository()) {
        self.provider = provider
        localization = FootballEntityLocalization()
        favorites = FavoritesStore(repository: repository)
    }
    static func runtime() -> AppDependencies {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
            let suite = "quietfootball.ui-tests"
            let defaults = UserDefaults(suiteName: suite)!
            if ProcessInfo.processInfo.arguments.contains("--reset-ui-favorites") {
                defaults.removePersistentDomain(forName: suite)
            }
            return AppDependencies(repository: UserDefaultsFavoritesRepository(defaults: defaults))
        }
        #endif
        return AppDependencies()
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
