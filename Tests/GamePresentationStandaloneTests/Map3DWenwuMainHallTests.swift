import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Batch 8 C: Sun Moon Lake Wenwu Temple middle hall (Wusheng Hall, 武聖殿)
/// from the local studio's `tw-landmark-wenwu-main-hall-2026-12/revision-2`
/// (#884), standing between the front and rear halls in place of the legacy
/// `Map3DSunMoonLandmark` `wenwu-temple`.
final class Map3DWenwuMainHallTests: XCTestCase {
    func testRegistrationMatchesStudioSpecsAndReplacesLegacyTemple() throws {
        let hall = try XCTUnwrap(Map3DLandmarkRegistry.registration("tw-wenwu-main-hall"))
        XCTAssertEqual(hall.map, "taiwan")
        XCTAssertEqual(hall.latitude, 23.869939, accuracy: 1e-6)
        XCTAssertEqual(hall.longitude, 120.927681, accuracy: 1e-6)
        XCTAssertEqual(hall.sink, 2, accuracy: 1e-5)
        XCTAssertEqual(hall.palette.count, 8)

        let near = hall.model(full: true)
        let far = hall.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 3_024)
        XCTAssertEqual(far.indices.count / 3, 716)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count)
        XCTAssertEqual(Set(near.vertices.map(\.color)), Set(hall.palette))

        // Legacy `wenwu-temple` is no longer placed on top of the studio middle hall.
        XCTAssertFalse(Map3DSunMoonLandmark.all.contains { $0.name == "wenwu-temple" })
    }

    func testThreeWenwuHallsStandInARowUpTheHillside() throws {
        let front = try XCTUnwrap(Map3DLandmarkRegistry.registration("tw-wenwu-front-hall"))
        let main = try XCTUnwrap(Map3DLandmarkRegistry.registration("tw-wenwu-main-hall"))
        let rear = try XCTUnwrap(Map3DLandmarkRegistry.registration("tw-wenwu-rear-hall"))

        // Middle hall sits cleanly between front (lake side) and rear (hill side).
        XCTAssertLessThan(front.latitude, main.latitude)
        XCTAssertLessThan(main.latitude, rear.latitude)
        XCTAssertLessThan(front.longitude, main.longitude)
        XCTAssertLessThan(main.longitude, rear.longitude)

        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: main.latitude, longitudeDegrees: main.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: main.latitude, longitude: main.longitude)
        let region = WorldRegion(minX: origin.x - 200 * metre, minY: origin.y - 200 * metre,
                                 maxX: origin.x + 200 * metre, maxY: origin.y + 200 * metre)
        var builder = Map3DScene.Builder(originX: origin.x, originY: origin.y, region: region, world: world, heights: nil)
        let built = builder.addHongKongLandmarks(frame: frame)
        XCTAssertTrue(built.contains("tw-wenwu-front-hall"))
        XCTAssertTrue(built.contains("tw-wenwu-main-hall"))
        XCTAssertTrue(built.contains("tw-wenwu-rear-hall"))
    }
}
