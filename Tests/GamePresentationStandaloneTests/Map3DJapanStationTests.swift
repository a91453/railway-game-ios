@testable import GamePresentation
import GameCore
import XCTest

/// Decision 922: a small station in Japan is a wooden station; since its
/// later note (2026-11-29), the studio's redrawn one.
final class Map3DJapanStationTests: XCTestCase {
    private func station(_ profile: Map3DStationKit.Profile) -> Map3DStationKit.Station {
        Map3DStationKit.Station(id: "s", name: "s", system: "player", latitude: 0, longitude: 0, lines: [],
                                profile: profile, tier: 3, seed: 0, planned: false, isLandmark: false)
    }

    /// Both versions decode, stand on the ground at the studio's size
    /// (22.8 × 12.3 m, 8.32 m high, revision-1's README), and use only the
    /// palette's slots.
    func testTheModelDecodes() throws {
        let near = try XCTUnwrap(Map3DJapanStation.model())
        let far = try XCTUnwrap(Map3DJapanStation.model(far: true))
        XCTAssertLessThan(far.vertices.count, near.vertices.count, "the far one is lighter")
        for model in [near, far] {
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.05)
            XCTAssertEqual(model.maximum.x - model.minimum.x, 22.8, accuracy: 0.01)
            XCTAssertEqual(model.maximum.y - model.minimum.y, 12.3, accuracy: 0.01)
            XCTAssertEqual(model.maximum.z, 8.32, accuracy: 0.01)
            XCTAssertTrue(model.vertices.allSatisfy { Map3DJapanStation.meshPalette.contains($0.color) })
        }
        XCTAssertTrue(near.vertices.contains { $0.color == Map3DPalette.glazing }, "its windows")
        XCTAssertTrue(near.vertices.contains { $0.color == Map3DPalette.tileWhite }, "its plaster panels")
        XCTAssertFalse(far.vertices.contains { $0.color == Map3DPalette.glazing }, "afar no panes")
        XCTAssertTrue(near.vertices.contains { $0.color == Map3DPalette.timberSiding }, "its dark timber frame")
        XCTAssertEqual(near.triangleCount, 2_244)
        XCTAssertEqual(far.triangleCount, 804)
    }

    /// The studio's shape (decision 922's later note): the platform side's
    /// outermost metre is the canopy alone, high enough to walk under
    /// (above 2.8 m), and the front's farthest point is the porch in the
    /// middle, not the whole wall.
    func testTheCanopyOverThePlatformAndThePorchAtTheFront() throws {
        for far in [false, true] {
            let model = try XCTUnwrap(Map3DJapanStation.model(far: far))
            let platformSide = model.vertices.filter { $0.y > model.maximum.y - 1 }
            XCTAssertFalse(platformSide.isEmpty)
            XCTAssertGreaterThan(platformSide.map(\.z).min()!, 2.8, "far \(far): nothing low within a metre of the canopy's edge")
            let front = model.vertices.filter { $0.y < model.minimum.y + 0.01 }
            XCTAssertLessThan(front.map { abs($0.x) }.max()!, 3, "far \(far): the porch, in the middle")
        }
    }

    /// Only a regional station not yet expanded is the wooden one, and only
    /// in Japan.
    func testWhichStationsAreWooden() {
        XCTAssertTrue(Map3DJapanStation.replaces(profile: .regional, expansion: nil))
        XCTAssertFalse(Map3DJapanStation.replaces(profile: .halt, expansion: nil))
        XCTAssertFalse(Map3DJapanStation.replaces(profile: .regional, expansion: .hall))
        var japan = StationKitBuilder(), taiwan = StationKitBuilder()
        japan.japanese = true
        japan.genericHouse(station(.regional), expansion: nil)
        taiwan.genericHouse(station(.regional), expansion: nil)
        XCTAssertEqual(japan.mesh.triangleCount, Map3DJapanStation.model()!.triangleCount)
        XCTAssertNotEqual(taiwan.mesh.triangleCount, japan.mesh.triangleCount)
        var halt = StationKitBuilder()
        halt.japanese = true
        halt.genericHouse(station(.halt), expansion: nil)
        XCTAssertEqual(halt.mesh.triangleCount, Map3DGenericStation.model(.halt)!.triangleCount, "a halt keeps its shelter")
    }

    /// Its back, the canopy's edge, at x 7 by the platforms; its long side
    /// along them; its porch at the front.
    func testItFacesAwayFromItsPlatforms() throws {
        var kit = StationKitBuilder()
        kit.japanese = true
        kit.genericHouse(station(.regional), expansion: nil)
        let bounds = try XCTUnwrap(kit.mesh.bounds)
        XCTAssertEqual(bounds.min.x, 7, accuracy: 0.05)
        XCTAssertGreaterThan(bounds.max.z - bounds.min.z, bounds.max.x - bounds.min.x)
    }
}
