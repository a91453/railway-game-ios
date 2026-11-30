@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1068 (`OLD-STATION-INTEGRATION` priority 2): elevated stations in
/// Japan (under-viaduct houses `s`/`l`, 76 m island and side roofed box
/// stations, vertical stretch, and station pier exclusion with boundary piers).
final class Map3DOldElevatedStationTests: XCTestCase {
    private typealias Old = Map3DOldElevatedStation
    private typealias Builder = Map3DScene.Builder

    /// Every model decodes in the 13-colour palette, at the studio's sizes,
    /// with every `-far` variant lighter than its near mesh.
    func testAllModelsDecodeWithValidPaletteAndSizes() throws {
        let pairs: [(String, Float, Float)] = [
            ("s", 40.0, 5.12),
            ("l", 60.0, 5.88),
            ("roofed-base-2side", 60.0, 27.70),
            ("roofed-base-2side-low", 60.0, 27.70),
            ("roofed-body", 20.0, 20.96),
            ("roofed-body-stairs", 20.0, 20.96),
            ("roofed-end", 8.0, 20.96),
            ("roofed-body-side", 20.0, 20.96),
            ("roofed-body-stairs-side", 20.0, 20.96),
            ("roofed-end-side", 8.0, 20.96),
        ]
        for (name, length, width) in pairs {
            let near = try XCTUnwrap(Old.model(name), name)
            let far = try XCTUnwrap(Old.model(name, far: true), name + "-far")
            XCTAssertLessThan(far.triangleCount, near.triangleCount, name)
            for model in [near, far] {
                XCTAssertEqual(model.maximum.x - model.minimum.x, length, accuracy: 0.1, name)
                XCTAssertEqual(model.maximum.y - model.minimum.y, width, accuracy: 0.1, name)
                XCTAssertTrue(model.vertices.allSatisfy { Old.meshPalette.contains($0.color) }, name)
            }
        }
        for name in ["s-narrow", "l-wide", "roofed-roof", "roofed-roof-end"] {
            let model = try XCTUnwrap(Old.model(name), name)
            XCTAssertTrue(model.vertices.allSatisfy { Old.meshPalette.contains($0.color) }, name)
        }
    }

    /// Vertical stretch preserves exact girder underside, box join, end sill,
    /// and rigid upper window heights across 6 m, 10 m, and 15 m rail tops.
    func testVerticalStretchMatchesStudioRules() {
        for h: Float in [6, 10, 15] {
            XCTAssertEqual(Old.Stretch.underViaduct.apply(7.85, railTop: h), h - 2.15, accuracy: 0.001)
            // Rigid 2F window band [2.05, 4.10] keeps exact 2.05 m height.
            let winBot = Old.Stretch.underViaduct.apply(2.05, railTop: h)
            let winTop = Old.Stretch.underViaduct.apply(4.10, railTop: h)
            XCTAssertEqual(winTop - winBot, 2.05, accuracy: 0.001)

            XCTAssertEqual(Old.Stretch.roofedBody.apply(8.70, railTop: h), h - 1.30, accuracy: 0.001)
            XCTAssertEqual(Old.Stretch.roofedBody.apply(15.60, railTop: h), h + 5.60, accuracy: 0.001)
            XCTAssertEqual(Old.Stretch.roofedEnd.apply(6.30, railTop: h), h - 3.70, accuracy: 0.001)
            XCTAssertEqual(Old.Stretch.roofedEnd.apply(15.60, railTop: h), h + 5.60, accuracy: 0.001)
            XCTAssertEqual(Old.Stretch.roofedRoof.apply(16.00, railTop: h), h + 6.00, accuracy: 0.001)
        }
        XCTAssertEqual(Old.Stretch.roofedBaseStandard.apply(8.70, railTop: 12), 10.70, accuracy: 0.001)
        XCTAssertEqual(Old.Stretch.roofedBaseLow.apply(4.70, railTop: 8), 6.70, accuracy: 0.001)
    }

    /// Plan selection picks under-viaduct `s`/`l` for conventional stations,
    /// `roofedIsland` for island Shinkansen/expanded stations, and
    /// `roofedSide` for side-platform Shinkansen/expanded stations.
    func testPlanSelectionIslandSideAndUnderViaduct() {
        let islandBody = [Map3DStationFootbridge.Body(low: -3.9, high: 3.9, fits: true)]
        let islandTracks: [Float] = [-5.5, 5.5]
        let sideBodies = [
            Map3DStationFootbridge.Body(low: -7.3, high: -4.1, fits: true),
            Map3DStationFootbridge.Body(low: 4.1, high: 7.3, fits: true),
        ]
        let sideTracks: [Float] = [-2.5, 2.5]

        XCTAssertEqual(
            Old.plan(bodies: islandBody, tracks: islandTracks, highSpeed: false, expansion: nil, platformCount: 2, longestLength: 160)?.kind,
            .underViaduct(large: false)
        )
        XCTAssertEqual(
            Old.plan(bodies: islandBody, tracks: islandTracks, highSpeed: false, expansion: nil, platformCount: 4, longestLength: 160)?.kind,
            .underViaduct(large: true)
        )
        XCTAssertEqual(
            Old.plan(bodies: islandBody, tracks: islandTracks, highSpeed: true, expansion: nil, platformCount: 2, longestLength: 160)?.kind,
            .roofedIsland
        )
        XCTAssertEqual(
            Old.plan(bodies: sideBodies, tracks: sideTracks, highSpeed: true, expansion: nil, platformCount: 2, longestLength: 160)?.kind,
            .roofedSide
        )
        XCTAssertEqual(
            Old.plan(bodies: sideBodies, tracks: sideTracks, highSpeed: false, expansion: .concourse, platformCount: 2, longestLength: 160)?.kind,
            .roofedSide
        )
        // Too short for 76 m roofed box -> falls back to under-viaduct.
        XCTAssertEqual(
            Old.plan(bodies: sideBodies, tracks: sideTracks, highSpeed: true, expansion: nil, platformCount: 2, longestLength: 60)?.kind,
            .underViaduct(large: false)
        )
    }

    private func japanWorld() throws -> GameWorld {
        GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 33.5897, longitudeDegrees: 130.4207)))
    }

    /// A double-track elevated viaduct passing through a 76 m roofed side
    /// station omits all game piers inside the station and places one paired
    /// boundary pier just outside each end.
    func testPierExclusionOmitsInnerPiersAndAddsBoundaryPiers() throws {
        let world = try japanWorld()
        var builder = Builder(originX: 0, originY: 0,
                              region: WorldRegion(minX: -64_000, minY: -64_000, maxX: 64_000, maxY: 64_000),
                              world: world)
        let railY: Float = 10
        let trackA = stride(from: Float(-120), through: 120, by: 20).map { Map3DPoint($0, railY, -2.5) }
        let trackB = stride(from: Float(-120), through: 120, by: 20).map { Map3DPoint($0, railY, 2.5) }
        let grounds = [Float](repeating: 0, count: trackA.count)
        builder.state.elevated.viaducts.add(trackA, grounds: grounds, kind: .viaduct, viaduct: .highSpeed)
        builder.state.elevated.viaducts.add(trackB, grounds: grounds, kind: .viaduct, viaduct: .highSpeed)

        let plan = Old.Plan(kind: .roofedSide, centre: 0)
        let placed = Builder.PlacedElevatedStation(
            plan: plan,
            origin: Map3DPoint(0, 0, 0),
            forward: Map3DPoint(1, 0, 0),
            left: Map3DPoint(0, 0, -1),
            railTop: railY
        )
        builder.state.stations.elevatedPierExclusions.append(placed.pierExclusion)
        builder.addViaducts()

        let pierXs = builder.state.elevated.piers.map(\.x).sorted()
        XCTAssertFalse(pierXs.isEmpty)
        // Zero piers inside the station's exclusion range [-40, +40].
        XCTAssertTrue(pierXs.allSatisfy { abs($0) > plan.pierHalfLength - 0.01 }, "no inner piers: \(pierXs)")
        // Boundary piers just outside both ends (±41.5 m).
        XCTAssertTrue(pierXs.contains { abs($0 - plan.endPierAlong) < 0.2 }, "missing +X boundary pier: \(pierXs)")
        XCTAssertTrue(pierXs.contains { abs($0 + plan.endPierAlong) < 0.2 }, "missing -X boundary pier: \(pierXs)")
    }

    /// Adding a 76 m roofed side station and a 76 m roofed island station
    /// builds both near and far meshes and records the station footprint.
    func testAddElevatedStationBuildsNearAndFarMeshes() throws {
        for kind in [Old.Kind.roofedIsland, .roofedSide, .underViaduct(large: false), .underViaduct(large: true)] {
            var builder = Builder(originX: 0, originY: 0,
                                  region: WorldRegion(minX: -64_000, minY: -64_000, maxX: 64_000, maxY: 64_000),
                                  world: try japanWorld())
            let placed = Builder.PlacedElevatedStation(
                plan: Old.Plan(kind: kind, centre: 0),
                origin: Map3DPoint(0, 0, 0),
                forward: Map3DPoint(1, 0, 0),
                left: Map3DPoint(0, 0, -1),
                railTop: 10
            )
            let cells = builder.addElevatedStation(placed)
            XCTAssertFalse(cells.isEmpty, "\(kind)")
            XCTAssertEqual(builder.state.stations.houseFootprints.count, 1, "\(kind)")
            let nearTris = builder.ownColourNear.values.reduce(0) { $0 + $1.triangleCount }
            let farTris = builder.ownColourFar.values.reduce(0) { $0 + $1.triangleCount }
            XCTAssertGreaterThan(nearTris, 0, "\(kind)")
            XCTAssertGreaterThan(farTris, 0, "\(kind)")
            XCTAssertLessThan(farTris, nearTris, "\(kind)")
        }
    }
}
