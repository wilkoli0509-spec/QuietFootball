import XCTest
import UIKit
@testable import QuietFootball
import FootballCore

@MainActor
final class ViewModelTests: XCTestCase {
    func testPitchInternalAsset() throws {
        guard let asset = NSDataAsset(name: "PitchFixture560708") else {
            throw XCTSkip("Requires the internal December 2026 snapshot")
        }
        let pitch = try JSONDecoder().decode(PitchDetail.self, from: asset.data)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: asset.data) as? [String: Any])
        let home = try XCTUnwrap(object["homeID"] as? Int)
        let away = try XCTUnwrap(object["awayID"] as? Int)
        let body = """
        {"match":{"id":560708,"leagueID":1,"status":"finished","score":{"home":0,"away":4},
        "kickoff":1798297200,"updatedAt":1798305000,
        "home":{"id":\(home),"leagueID":1,"name":{"id":\(home),"officialName":"Fulham"}},
        "away":{"id":\(away),"leagueID":1,"name":{"id":\(away),"officialName":"Brighton"}}},
        "events":[],"statistics":[],"lineups":[]}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let base = try decoder.decode(MatchDetail.self, from: Data(body.utf8))
        let result = pitch.applying(to: base)
        XCTAssertEqual(result.match, base.match)
        XCTAssertEqual(result.statistics.count, 9)
        XCTAssertEqual(result.lineups.flatMap(\.starters).count, 22)
        XCTAssertEqual(result.lineups.flatMap { $0.substitutes ?? [] }.count, 18)
        XCTAssertEqual(result.lineups.flatMap(\.starters).compactMap(\.photoURL).count, 22)
        XCTAssertTrue(pitch.summary?.matches(base.match) == true)
        XCTAssertTrue(DetailPanel.available(for: result).contains(.statistics))
        XCTAssertTrue(DetailPanel.available(for: result).contains(.lineups))
        print("REPORT iOS snapshot verified: Fulham v Brighton")
    }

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
    func testSlowRefreshOffersRetryAndCannotReplaceSuccessfulRetry() async {
        let model = ResourceViewModel<Int>()
        var previous: CheckedContinuation<Int, Never>?
        let slow = Task {
            await model.load(cached: { 7 }, retryAfter: .zero) {
                await withCheckedContinuation { previous = $0 }
            }
        }
        while previous == nil || model.errorMessage == nil { await Task.yield() }
        XCTAssertFalse(model.isLoading)
        XCTAssertEqual(model.value, 7)
        await model.load { 9 }
        previous?.resume(returning: 3)
        await slow.value
        XCTAssertEqual(model.value, 9)
        XCTAssertNil(model.errorMessage)
    }

    func testUncachedSlowDateStopsLoadingAndKeepsNewerSelection() async {
        let model = ResourceViewModel<Int>()
        var oldResponse: CheckedContinuation<Int, Never>?
        let request = Task {
            await model.load(clear: true, cached: { nil }, retryAfter: .zero) {
                await withCheckedContinuation { oldResponse = $0 }
            }
        }
        while oldResponse == nil || model.errorMessage == nil { await Task.yield() }
        XCTAssertNil(model.value)
        XCTAssertFalse(model.isLoading)
        XCTAssertNotNil(model.errorMessage)

        await model.load(clear: true, cached: { 2 }) { 3 }
        oldResponse?.resume(returning: 1)
        await request.value
        XCTAssertEqual(model.value, 3)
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

extension ViewModelTests {
    func testPitchAndPlayerSlotsPreserveDimensionsAtNarrowAndWideSizes() {
        for width: CGFloat in [240, 330, PitchGeometry.maximumWidth] {
            let bounds = CGRect(x: 0, y: 0, width: width, height: width / PitchGeometry.aspect)
            let pitch = PitchGeometry(bounds: bounds)
            XCTAssertEqual(pitch.field.height / pitch.field.width, 105.0 / 68, accuracy: 0.0001)
            XCTAssertEqual(pitch.circle.width / pitch.metre, 18.3, accuracy: 0.001)
            XCTAssertEqual(pitch.circle.height, pitch.circle.width)
            for top in [true, false] {
                XCTAssertEqual(pitch.box(depth: 16.5, top: top).width / pitch.metre, 40.32, accuracy: 0.001)
                XCTAssertEqual(pitch.box(depth: 16.5, top: top).height / pitch.metre, 16.5, accuracy: 0.001)
            }
            for formation in [[1, 4, 2, 3, 1], [1, 4, 3, 3]] {
                for (row, players) in formation.enumerated() {
                    for column in 0..<players {
                        let slot = pitch.slot(row: row, column: column, rows: formation.count, columns: players)
                        XCTAssertTrue(bounds.contains(slot))
                        XCTAssertGreaterThan(slot.width, 44)
                    }
                }
            }
        }
    }
}
