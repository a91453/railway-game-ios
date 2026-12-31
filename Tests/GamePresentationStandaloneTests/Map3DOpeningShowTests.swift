import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2173: the opening's ten seconds of fireworks: how long, how
/// bright by day, how many stars, where, and the same each time.
final class Map3DOpeningShowTests: XCTestCase {
    private let begins = Date(timeIntervalSinceReferenceDate: 790_000_000)
    private let camera = Map3DCamera(target: Map3DPoint(300, 0, -200), distance: 1_000)

    private func show(_ camera: Map3DCamera? = nil) -> Map3DOpeningShow {
        Map3DOpeningShow(at: begins, camera: camera ?? self.camera) { _, _ in 12 }
    }

    private func stars(_ show: Map3DOpeningShow, _ seconds: Double, night: Float = 1, light: Bool = false) -> [Map3DNewYearFireworks.Star] {
        show.stars(at: begins.addingTimeInterval(seconds), night: night, light: light, eye: camera.eye)
    }

    func testItLastsTenSecondsAndEveryStarIsOutByThen() {
        let show = show()
        XCTAssertEqual(Map3DOpeningShow.seconds, 10)
        XCTAssertFalse(show.isOver(at: begins))
        XCTAssertFalse(show.isOver(at: begins.addingTimeInterval(9.99)))
        XCTAssertTrue(show.isOver(at: begins.addingTimeInterval(10)))
        XCTAssertTrue(show.isOver(at: begins.addingTimeInterval(-1)), "a clock set back does not leave it hanging")
        XCTAssertLessThanOrEqual(Map3DOpeningShow.shells.map(\.ends).max() ?? .infinity, 10, "none is cut off")
        XCTAssertEqual(stars(show, 10).count, 0)
        // Something is in the air all along.
        for second in stride(from: 0.5, through: 9, by: 0.25) { XCTAssertGreaterThan(stars(show, second).count, 0, "\(second) s") }
    }

    /// At noon, when the New Year's has none, nearly as bright as at night.
    func testItShowsByDay() throws {
        let day = stars(show(), 2, night: 0), night = stars(show(), 2, night: 1)
        XCTAssertEqual(day.count, night.count)
        let brightest = try XCTUnwrap(day.map(\.light).max()), byNight = try XCTUnwrap(night.map(\.light).max())
        XCTAssertGreaterThan(brightest, 0.7)
        XCTAssertLessThan(brightest, byNight)
    }

    /// No more stars than the New Year's may have, half as many on a
    /// lighter device.
    func testItsStarsStayWithinTheNewYearsMost() {
        let show = show()
        for light in [false, true] {
            let most = stride(from: 0, through: 10, by: 0.1).map { stars(show, $0, light: light).count }.max() ?? 0
            XCTAssertGreaterThan(most, 50)
            XCTAssertLessThanOrEqual(most, Map3DNewYearFireworks.mostStars(light: light))
        }
    }

    func testTheSameMomentAlwaysLooksTheSame() {
        for second in stride(from: 0.0, to: 10, by: 0.7) { XCTAssertEqual(stars(show(), second), stars(show(), second)) }
    }

    /// Over what the camera looks at, larger from farther away; ahead of a
    /// camera riding along with a train.
    func testItGoesUpWhereTheCameraLooks() {
        let near = show(), far = show(Map3DCamera(target: camera.target, distance: 4_000))
        XCTAssertEqual(near.base, Map3DPoint(300, 12, -200))
        XCTAssertEqual(near.scale, 1)
        XCTAssertEqual(far.scale, 4)
        XCTAssertGreaterThanOrEqual(show(Map3DCamera(target: camera.target, distance: 60)).scale, Map3DOpeningShow.leastScale)
        var riding = Map3DCamera(target: camera.target, distance: 60)
        riding.pitch = 1.4
        let eye = riding.eye, reach = riding.target - eye, ahead = show(riding)
        XCTAssertEqual(ahead.scale, Map3DOpeningShow.aheadScale)
        let away = Map3DPoint(ahead.base.x - eye.x, 0, ahead.base.z - eye.z)
        XCTAssertEqual(away.length, Map3DOpeningShow.ahead, accuracy: 0.5)
        XCTAssertGreaterThan(away.x * reach.x + away.z * reach.z, 0, "in front, not behind")
    }

    /// Only the fireworks' colours the palette has.
    func testItsColoursAreThePalettes() {
        let allowed: Set<UInt32> = [Map3DPalette.fireworkGold, Map3DPalette.fireworkRed, Map3DPalette.fireworkCream, Map3DPalette.fireworkBlue,
                                    Map3DPalette.fireworkOrange]
        for shell in Map3DOpeningShow.shells { XCTAssertTrue(allowed.isSuperset(of: [shell.colours.outer, shell.colours.inner])) }
    }
}
