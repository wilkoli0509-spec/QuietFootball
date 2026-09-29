import Foundation
import Combine
import FootballCore

@MainActor
final class FavoritesStore: ObservableObject {
    @Published private(set) var teamIDs: Set<Int>
    private let repository: any FavoritesRepository
    init(repository: any FavoritesRepository) {
        self.repository = repository
        teamIDs = repository.load()
    }
    func toggle(_ id: Int) {
        if teamIDs.contains(id) { teamIDs.remove(id) } else { teamIDs.insert(id) }
        repository.save(teamIDs)
    }
}
