@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1597 (REVIEW-L55 P2-4, decision 1451's H2c): a scene's build
/// looks at its cancel between its layers and stops at the first that
/// says so, rather than build the whole scene for nothing; one never
/// cancelled is the scene built as before.
final class Map3DSceneCancelTests: XCTestCase {
    private let world = GameWorld(bounds: GameWorld.newGameBounds, economy: GameEconomy(balance: 100_000_000, costs: testCosts))

    func testABuildNeverCancelledIsTheSceneAsBefore() throws {
        var looks = 0
        let cancellable = try Map3DScene(world: world, isCancelled: {
            looks += 1
            return false
        })
        let plain = Map3DScene(world: world)
        XCTAssertGreaterThan(looks, 10, "it looks between its layers, not only before and after")
        XCTAssertEqual(cancellable.region, plain.region)
        XCTAssertEqual(cancellable.chunks.count, plain.chunks.count)
        XCTAssertEqual(cancellable.triangleCount, plain.triangleCount)
    }

    func testABuildStopsAtTheFirstLookAfterItIsCancelled() throws {
        var total = 0
        _ = try Map3DScene(world: world, isCancelled: {
            total += 1
            return false
        })
        // Cancelled before it starts, part of the way and at its last look:
        // each time it stops at the look that said so and looks no more.
        for cancelledAt in Set([1, 2, total / 2, total]) {
            var looks = 0
            XCTAssertThrowsError(try Map3DScene(world: world, isCancelled: {
                looks += 1
                return looks >= cancelledAt
            }), "cancelled at look \(cancelledAt)") { error in
                XCTAssertEqual(error as? Map3DSceneCancelled, Map3DSceneCancelled())
            }
            XCTAssertEqual(looks, cancelledAt, "it stops at once")
        }
    }
}
