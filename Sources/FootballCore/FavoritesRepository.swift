import Foundation

public protocol FavoritesRepository {
    func load() -> Set<Int>
    func save(_ ids: Set<Int>)
}
// Persists only stable domain team IDs; no account or network dependency.
public final class UserDefaultsFavoritesRepository: FavoritesRepository {
    private let defaults: UserDefaults
    private let key: String
    public init(defaults: UserDefaults = .standard, footballDataIDs: Bool = false) {
        self.defaults = defaults
        let legacy = "quietfootball.favoriteTeamIDs.v1"
        key = footballDataIDs ? "quietfootball.favoriteTeamIDs.football-data.v1" : legacy
        if footballDataIDs && defaults.object(forKey: key) == nil {
            let previous = defaults.array(forKey: legacy) as? [Int] ?? []
            defaults.set(previous.compactMap { FootballDataClubIDs.fromMock[$0] }, forKey: key)
        }
    }
    public func load() -> Set<Int> {
        Set((defaults.array(forKey: key) as? [Int] ?? []).filter { $0 > 0 })
    }
    public func save(_ ids: Set<Int>) { defaults.set(ids.sorted(), forKey: key) }
}

// Legacy curated demo teams mapped to football-data.org club identifiers.
enum FootballDataClubIDs {
    static let fromMock = [
        101: 57, 102: 61, 103: 64, 104: 65, 105: 66,
        201: 86, 202: 81, 203: 78, 204: 77,
        301: 5, 302: 4, 303: 3, 304: 721,
        401: 108, 402: 98, 403: 109, 404: 113,
        501: 524, 502: 516, 503: 548, 504: 523
    ]
    static let chineseNames = Dictionary(uniqueKeysWithValues: MockFootballDataProvider.sampleTeams.compactMap { team -> (Int, String)? in
        guard let id = fromMock[team.id], let name = team.name.zhHansName else { return nil }
        return (id, name)
    })
}
