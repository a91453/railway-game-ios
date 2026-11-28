import GameCore
@testable import GamePresentation
import Observation
import XCTest

/// FOLLOW-FPS-SWIFTUI: while the 3D map is open over the 2D map, a change
/// to the world tells only the views that read ``GameSession/map3DWorld``
/// (the 3D map's); the views that read ``GameSession/world`` (the 2D map,
/// its bars and panels, which are not seen) are told once, as the 3D map
/// closes, and only if something changed.
@MainActor
final class WorldUnderMap3DTests: XCTestCase {
    /// Whether reading `read` is told of what `change` does.
    private func tells(_ read: @escaping @MainActor () -> Void, of change: () -> Void) -> Bool {
        let told = Told()
        withObservationTracking(read) { told.value = true }
        change()
        return told.value
    }

    private final class Told: @unchecked Sendable {
        var value = false
    }

    func testOnTheTwoDMapBothReadsAreTold() throws {
        let session = GameSession(world: try makeWorld(speed: .normal))
        XCTAssertTrue(tells({ _ = session.world }) { session.togglePause() })
        XCTAssertTrue(tells({ _ = session.map3DWorld }) { session.togglePause() })
    }

    func testUnderTheThreeDMapOnlyItsReadIsTold() throws {
        let session = GameSession(world: try makeWorld(speed: .normal))
        session.setMap3DOpen(true)
        XCTAssertFalse(tells({ _ = session.world }) { session.togglePause() }, "the covered 2D map waits")
        XCTAssertTrue(tells({ _ = session.map3DWorld }) { session.togglePause() }, "the 3D map sees the change")
        // What the session gives is the world as it is, whichever is read.
        XCTAssertEqual(session.world.clock, session.map3DWorld.clock)
    }

    func testClosingTellsTheTwoDMapOnceWhenTheWorldChanged() throws {
        let session = GameSession(world: try makeWorld(speed: .normal))
        session.setMap3DOpen(true)
        session.togglePause()
        let paused = session.world.clock.isPaused
        XCTAssertTrue(tells({ _ = session.world }) { session.setMap3DOpen(false) })
        XCTAssertEqual(session.world.clock.isPaused, paused)
        // Closed, the next change is told as before.
        XCTAssertTrue(tells({ _ = session.world }) { session.togglePause() })
    }

    func testClosingTellsNothingWhenNothingChanged() throws {
        let session = GameSession(world: try makeWorld(speed: .normal))
        session.setMap3DOpen(true)
        XCTAssertFalse(tells({ _ = session.world }) { session.setMap3DOpen(false) })
        // A change before the 3D map opened is not told again on closing.
        session.togglePause()
        session.setMap3DOpen(true)
        XCTAssertFalse(tells({ _ = session.world }) { session.setMap3DOpen(false) })
    }

    func testTheTwoDMapsFactsAreWorkedOutAsTheThreeDMapCloses() throws {
        let session = GameSession(world: try makeWorld(speed: .fast))
        let hourBefore = session.adviceHour
        session.setMap3DOpen(true)
        // Into the next game hour under the 3D map, as the game loop would.
        var ticks = 0
        while session.world.clock.now.seconds / GameTime.secondsPerHour == hourBefore, ticks < 100_000 {
            session.advance(ticks: 1)
            ticks += 1
        }
        XCTAssertGreaterThan(session.world.clock.now.seconds / GameTime.secondsPerHour, hourBefore)
        XCTAssertEqual(session.adviceHour, hourBefore, "the 2D map's facts wait under the 3D map")
        session.setMap3DOpen(false)
        XCTAssertEqual(session.adviceHour, session.world.clock.now.seconds / GameTime.secondsPerHour)
        // Closed, a tick works them out again as before.
        session.advance(ticks: 1)
        XCTAssertEqual(session.adviceHour, session.world.clock.now.seconds / GameTime.secondsPerHour)
    }
}
