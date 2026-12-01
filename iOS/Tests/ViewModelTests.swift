import XCTest
@testable import QuietFootball
import FootballCore

@MainActor
final class ViewModelTests: XCTestCase {
    func testResourceSuccessAndFailureKeepsLastValue() async {
        let model = ResourceViewModel<Int>()
        await model.load { 42 }
        XCTAssertEqual(model.value, 42)
        XCTAssertFalse(model.isLoading)
        await model.load { throw FootballDataError.matchNotFound(0) }
        XCTAssertEqual(model.value, 42)
        XCTAssertNotNil(model.errorMessage)
        await model.load(clear: true) { 17 }
        XCTAssertEqual(model.value, 17)
        XCTAssertNil(model.errorMessage)
    }
    func testCancelledRequestDoesNotPublishError() async {
        let model = ResourceViewModel<Int>()
        await model.load { throw CancellationError() }
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isLoading)
    }
    func testOldResponseCannotReplaceNewSelection() async {
        let model = ResourceViewModel<Int>()
        var continuation: CheckedContinuation<Int, Never>?
        let old = Task { @MainActor in
            await model.load { await withCheckedContinuation { continuation = $0 } }
        }
        // Yield to start the first operation, without depending on wall clock sleeps.
        while continuation == nil { await Task.yield() }
        await model.load { 2 }
        continuation?.resume(returning: 1)
        await old.value
        XCTAssertEqual(model.value, 2)
    }
    func testFavoritesStoreWritesOnToggle() {
        let repository = MemoryFavorites()
        let store = FavoritesStore(repository: repository)
        store.toggle(101)
        XCTAssertEqual(repository.load(), [101])
        store.toggle(101)
        XCTAssertTrue(repository.load().isEmpty)
    }
}
private final class MemoryFavorites: FavoritesRepository {
    private var ids: Set<Int> = []
    func load() -> Set<Int> { ids }
    func save(_ ids: Set<Int>) { self.ids = ids }
}

extension ViewModelTests {
    func testSourceFailureSwitchesSessionToDemoAndAllowsRetry() async throws {
        let dependencies = AppDependencies(provider: FootballDataOrgProvider(token: "offline-test"), repository: MemoryFavorites())
        XCTAssertFalse(dependencies.isDemo)
        do {
            let _: Void = try await dependencies.read { _ in throw URLError(.notConnectedToInternet) }
            XCTFail("Expected the original view to be discarded")
        } catch is CancellationError {}
        XCTAssertTrue(dependencies.provider is MockFootballDataProvider)
        XCTAssertTrue(dependencies.isDemo && dependencies.canRetry)
        let teams = try await dependencies.read { try await $0.teams() }
        XCTAssertEqual(teams.first?.id, 101)
        dependencies.retryConfiguredSource()
        XCTAssertFalse(dependencies.isDemo)
    }
}

extension ViewModelTests {
    func testCachedValueIsVisibleWhileRefreshIsSuspended() async {
        let model = ResourceViewModel<Int>()
        var refresh: CheckedContinuation<Int, Never>?
        let request = Task {
            await model.load(clear: true, cached: { 7 }) {
                await withCheckedContinuation { refresh = $0 }
            }
        }
        while refresh == nil { await Task.yield() }
        XCTAssertTrue(model.isLoading)
        XCTAssertEqual(model.value, 7)
        refresh?.resume(returning: 9)
        await request.value
        XCTAssertFalse(model.isLoading)
        XCTAssertEqual(model.value, 9)
    }
}
