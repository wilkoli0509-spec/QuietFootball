import Foundation

public protocol FavoritesRepository {
    func load() -> Set<Int>
    func save(_ ids: Set<Int>)
}
// Persists only stable domain team IDs; no account or network dependency.
public final class UserDefaultsFavoritesRepository: FavoritesRepository {
    private let defaults: UserDefaults
    private let key: String
    static let legacyToAPI = [
        101: 42, 102: 49, 103: 40, 104: 50, 105: 33,
        201: 541, 202: 529, 203: 530, 204: 531,
        301: 157, 302: 165, 303: 168, 304: 173,
        401: 505, 402: 489, 403: 496, 404: 492,
        501: 85, 502: 81, 503: 91, 504: 80
    ]
    public init(defaults: UserDefaults = .standard, useAPIIDs: Bool = false) {
        self.defaults = defaults
        let legacyKey = "quietfootball.favoriteTeamIDs.v1"
        key = useAPIIDs ? "quietfootball.favoriteTeamIDs.api-football.v1" : legacyKey
        if useAPIIDs && defaults.object(forKey: key) == nil {
            let old = defaults.array(forKey: legacyKey) as? [Int] ?? []
            defaults.set(old.compactMap { Self.legacyToAPI[$0] }, forKey: key)
        }
    }
    public func load() -> Set<Int> {
        Set((defaults.array(forKey: key) as? [Int] ?? []).filter { $0 > 0 })
    }
    public func save(_ ids: Set<Int>) { defaults.set(ids.sorted(), forKey: key) }
}
