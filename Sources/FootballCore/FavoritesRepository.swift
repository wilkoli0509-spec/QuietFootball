import Foundation

public protocol FavoritesRepository {
    func load() -> Set<Int>
    func save(_ ids: Set<Int>)
}
// Persists only stable domain team IDs; no account or network dependency.
public final class UserDefaultsFavoritesRepository: FavoritesRepository {
    private let defaults: UserDefaults
    private let key = "quietfootball.favoriteTeamIDs.v1"
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func load() -> Set<Int> {
        Set((defaults.array(forKey: key) as? [Int] ?? []).filter { $0 > 0 })
    }
    public func save(_ ids: Set<Int>) { defaults.set(ids.sorted(), forKey: key) }
}
