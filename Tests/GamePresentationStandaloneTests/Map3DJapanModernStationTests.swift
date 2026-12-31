@testable import GamePresentation
import GameCore
import XCTest

/// Decision 922's later note (2026-12-02): some of Japan's small stations
/// are the studio's JR Kyushu modern station (`Map3DJapanModernStation`).
final class Map3DJapanModernStationTests: XCTestCase {
    private func station(_ profile: Map3DStationKit.Profile, seed: UInt32) -> Map3DStationKit.Station {
        Map3DStationKit.Station(id: "s", name: "s", system: "player", latitude: 0, longitude: 0, lines: [],
                                profile: profile, tier: 3, seed: seed, planned: false, isLandmark: false)
    }

    /// A seed that picks the modern station, and one that keeps the wooden.
    private let modernSeed: UInt32 = 1 << 16, woodenSeed: UInt32 = 0

    /// Both versions decode, stand on the ground at the studio's size
    /// (22.2 × 12.0 m, 5.8 m high, revision-1's README), and use only the
    /// palette's slots.
    func testTheModelDecodes() throws {
        let near = try XCTUnwrap(Map3DJapanModernStation.model())
        let far = try XCTUnwrap(Map3DJapanModernStation.model(far: true))
        for model in [near, far] {
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01)
            XCTAssertEqual(model.maximum.x - model.minimum.x, 22.2, accuracy: 0.01)
            XCTAssertEqual(model.maximum.y - model.minimum.y, 12.0, accuracy: 0.01)
            XCTAssertEqual(model.maximum.y, 6.4, accuracy: 0.01, "the canopy's edge")
            XCTAssertEqual(model.maximum.z, 5.8, accuracy: 0.01)
            XCTAssertTrue(model.vertices.allSatisfy { Map3DJapanModernStation.meshPalette.contains($0.color) })
            XCTAssertTrue(model.vertices.contains { $0.color == Map3DPalette.trainRed }, "the name board's red band")
            XCTAssertTrue(model.vertices.contains { $0.color == Map3DPalette.shadedGlass }, "its glass front")
        }
        XCTAssertEqual(near.triangleCount, 1_740)
        XCTAssertEqual(far.triangleCount, 636)
    }

    /// The platform side's outermost metre is the canopy alone, high
    /// enough to walk under (above 2.8 m).
    func testTheCanopyOverThePlatform() throws {
        for far in [false, true] {
            let model = try XCTUnwrap(Map3DJapanModernStation.model(far: far))
            let platformSide = model.vertices.filter { $0.y > model.maximum.y - 1 }
            XCTAssertFalse(platformSide.isEmpty)
            XCTAssertGreaterThan(platformSide.map(\.z).min()!, 2.8, "far \(far): nothing low within a metre of the canopy's edge")
        }
    }

    /// Only a station that would be the wooden one can be the modern one:
    /// with shops, always; without, by its seed, about half of them.
    func testWhichStationsAreModern() {
        func modern(_ profile: Map3DStationKit.Profile = .regional, _ expansion: StationExpansion? = nil,
                    _ commerce: StationCommerceLevel? = nil, seed: UInt32) -> Bool {
            Map3DJapanModernStation.replaces(profile: profile, expansion: expansion, commerce: commerce, seed: seed)
        }
        XCTAssertTrue(modern(seed: modernSeed))
        XCTAssertFalse(modern(seed: woodenSeed))
        XCTAssertTrue(modern(.regional, nil, .convenienceStore, seed: woodenSeed), "a station with shops is rebuilt")
        XCTAssertFalse(modern(.halt, seed: modernSeed), "a halt keeps its shelter")
        XCTAssertFalse(modern(.regional, .hall, seed: modernSeed), "an expanded one is the ground station")
        // The game's own stations' seeds (``Map3DStationKit/recipe``):
        // about half of a run of ids.
        let count = (1...400).filter { id in
            modern(seed: UInt32(truncatingIfNeeded: id &* 2_654_435_761))
        }.count
        XCTAssertGreaterThan(count, 150)
        XCTAssertLessThan(count, 250)
    }

    /// In Japan the kit lays it as the wooden one: its back, the canopy's
    /// edge, at x 7 by the platforms, its long side along them; near and
    /// far the studio's own versions. Elsewhere nothing changes.
    func testTheKitLaysIt() throws {
        for far in [false, true] {
            var japan = StationKitBuilder(), taiwan = StationKitBuilder()
            japan.japanese = true
            japan.genericHouse(station(.regional, seed: modernSeed), expansion: nil, far: far)
            taiwan.genericHouse(station(.regional, seed: modernSeed), expansion: nil, far: far)
            XCTAssertEqual(japan.mesh.triangleCount, Map3DJapanModernStation.model(far: far)!.triangleCount)
            XCTAssertNotEqual(taiwan.mesh.triangleCount, japan.mesh.triangleCount)
            let bounds = try XCTUnwrap(japan.mesh.bounds)
            XCTAssertEqual(bounds.min.x, 7, accuracy: 0.05)
            XCTAssertGreaterThan(bounds.max.z - bounds.min.z, bounds.max.x - bounds.min.x)
        }
        var wooden = StationKitBuilder()
        wooden.japanese = true
        wooden.genericHouse(station(.regional, seed: woodenSeed), expansion: nil)
        XCTAssertEqual(wooden.mesh.triangleCount, Map3DJapanStation.model()!.triangleCount)
        var shops = StationKitBuilder()
        shops.japanese = true
        shops.commerce = .arcade
        shops.genericHouse(station(.regional, seed: woodenSeed), expansion: nil)
        XCTAssertEqual(shops.mesh.triangleCount, Map3DJapanModernStation.model()!.triangleCount)
    }
}
