import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class Map3DPlayableStep2Tests: XCTestCase {
    private func flatSpace() -> Map3DPick.Space {
        Map3DPick.Space(originX: 0, originY: 0)
    }

    private func flatGround(_ elevation: Float = 0) -> Map3DPick.Ground {
        { _, _ in elevation }
    }

    // MARK: - 3D Catchment Radius Ring

    func testCatchmentRingDrapesOverSlopedTerrainAndProducesOuterPerimeter() {
        let centre = PlanPoint(x: 0, y: 0)
        let slopedGround: Map3DPick.Ground = { x, z in 10 + x * 0.05 + z * 0.02 }
        let mesh = Map3DBuildPreview.catchmentRing(
            around: centre,
            radiusMetres: 200,
            space: flatSpace(),
            ground: slopedGround,
            style: .placementValid,
            segments: 32
        )

        XCTAssertFalse(mesh.isEmpty)
        XCTAssertEqual(mesh.visibleTriangles.count % 3, 0)
        XCTAssertEqual(mesh.occludedTriangles.count % 3, 0)
        XCTAssertEqual(mesh.visibleLines.count % 2, 0)
        XCTAssertEqual(mesh.occludedLines.count % 2, 0)
        // Every vertex should sit above the sloped ground directly beneath it.
        for vertex in mesh.visibleLines {
            let expectedGround = slopedGround(vertex.position.x, vertex.position.z)
            XCTAssertGreaterThan(vertex.position.y, expectedGround, "Ring lines must sit cleanly above sloped terrain")
        }
    }

    func testCatchmentRingValidAndInvalidUseDistinctColors() {
        let valid = Map3DBuildPreview.catchmentRing(
            around: PlanPoint(x: 0, y: 0),
            radiusMetres: 150,
            space: flatSpace(),
            ground: flatGround(),
            style: .placementValid,
            segments: 24
        )
        let invalid = Map3DBuildPreview.catchmentRing(
            around: PlanPoint(x: 0, y: 0),
            radiusMetres: 150,
            space: flatSpace(),
            ground: flatGround(),
            style: .placementInvalid,
            segments: 24
        )
        let selected = Map3DBuildPreview.catchmentRing(
            around: PlanPoint(x: 0, y: 0),
            radiusMetres: 150,
            space: flatSpace(),
            ground: flatGround(),
            style: .selectedStation,
            segments: 24
        )

        XCTAssertNotEqual(valid.visibleLines.first?.color, invalid.visibleLines.first?.color)
        XCTAssertNotEqual(valid.visibleLines.first?.color, selected.visibleLines.first?.color)
    }

    // MARK: - 3D Station Placement Ghost + Catchment Ring

    func testStationPlacementCombinesCatchmentRingAndGhostPlatformSlab() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let world = try newGameLine(through: [towns[0], towns[1]])
        guard let edge = world.network.edges.first,
              let geometry = world.trackGeometry(of: edge.id) else {
            XCTFail("Expected at least one track edge")
            return
        }
        let length = min(edge.length, 80 * WorldCoordinate.unitsPerMetre)
        let stretch = (edge: edge.id, start: Int64(0), end: length)
        let site = geometry.location(at: length / 2).position.plan

        let ringOnly = Map3DBuildPreview.catchmentRing(
            around: site,
            space: flatSpace(),
            ground: flatGround(),
            style: .placementValid
        )
        let combined = Map3DBuildPreview.stationPlacement(
            stretch: stretch,
            site: site,
            in: world,
            space: flatSpace(),
            ground: flatGround(),
            canBuild: true
        )

        XCTAssertGreaterThan(combined.visibleTriangles.count, ringOnly.visibleTriangles.count)
        XCTAssertGreaterThan(combined.visibleLines.count, ringOnly.visibleLines.count)
    }

    // MARK: - 3D Track Ghost Preview

    func testTrackPreviewBuildsRibbonSleepersAndBeacons() {
        let metre = WorldCoordinate.unitsPerMetre
        let preview = NetworkPreview(
            curve: .straight,
            profile: .uniform,
            points: [
                WorldCoordinate(x: 0, y: 0, z: 0),
                WorldCoordinate(x: 100 * metre, y: 0, z: 0),
                WorldCoordinate(x: 200 * metre, y: 0, z: 0),
            ],
            length: 200 * metre,
            startHeight: 0,
            endHeight: 0,
            joinsStart: false,
            joinsEnd: false,
            cost: Money(50_000),
            problem: nil
        )

        let single = Map3DBuildPreview.trackPreview(preview, space: flatSpace(), ground: flatGround(), isDouble: false)
        let double = Map3DBuildPreview.trackPreview(preview, space: flatSpace(), ground: flatGround(), isDouble: true)

        XCTAssertFalse(single.isEmpty)
        XCTAssertEqual(single.visibleTriangles.count % 3, 0)
        XCTAssertEqual(single.visibleLines.count % 2, 0)

        // Mid-span double track ribbon spans wider laterally than single track (excluding end beacons).
        let singleMaxZ = single.visibleTriangles.filter { $0.position.x > 40 && $0.position.x < 160 }.map { abs($0.position.z) }.max() ?? 0
        let doubleMaxZ = double.visibleTriangles.filter { $0.position.x > 40 && $0.position.x < 160 }.map { abs($0.position.z) }.max() ?? 0
        XCTAssertGreaterThan(doubleMaxZ, singleMaxZ)
    }

    func testElevatedTrackPreviewAddsSupportPiersDownToGround() {
        let metre = WorldCoordinate.unitsPerMetre
        let surfacePreview = NetworkPreview(
            curve: .straight,
            profile: .uniform,
            points: [
                WorldCoordinate(x: 0, y: 0, z: 0),
                WorldCoordinate(x: 120 * metre, y: 0, z: 0),
            ],
            length: 120 * metre,
            startHeight: 0,
            endHeight: 0,
            joinsStart: false,
            joinsEnd: false,
            cost: Money(40_000),
            problem: nil
        )
        let elevatedPreview = NetworkPreview(
            curve: .straight,
            profile: .uniform,
            points: [
                WorldCoordinate(x: 0, y: 0, z: 10 * metre),
                WorldCoordinate(x: 120 * metre, y: 0, z: 10 * metre),
            ],
            length: 120 * metre,
            startHeight: 10 * metre,
            endHeight: 10 * metre,
            joinsStart: false,
            joinsEnd: false,
            cost: Money(90_000),
            problem: nil
        )

        let surfaceMesh = Map3DBuildPreview.trackPreview(surfacePreview, space: flatSpace(), ground: flatGround(0))
        let elevatedMesh = Map3DBuildPreview.trackPreview(elevatedPreview, space: flatSpace(), ground: flatGround(0))

        XCTAssertGreaterThan(
            elevatedMesh.visibleLines.count,
            surfaceMesh.visibleLines.count,
            "Elevated track ghost should add vertical support pier lines down to terrain"
        )
    }

    func testInvalidTrackPreviewUsesCoralWarningTint() {
        let metre = WorldCoordinate.unitsPerMetre
        let validPreview = NetworkPreview(
            curve: .straight,
            profile: .uniform,
            points: [WorldCoordinate(x: 0, y: 0, z: 0), WorldCoordinate(x: 80 * metre, y: 0, z: 0)],
            length: 80 * metre,
            startHeight: 0,
            endHeight: 0,
            joinsStart: false,
            joinsEnd: false,
            cost: Money(20_000),
            problem: nil
        )
        let invalidPreview = NetworkPreview(
            curve: .straight,
            profile: .uniform,
            points: [WorldCoordinate(x: 0, y: 0, z: 0), WorldCoordinate(x: 80 * metre, y: 0, z: 0)],
            length: 80 * metre,
            startHeight: 0,
            endHeight: 0,
            joinsStart: false,
            joinsEnd: false,
            cost: nil,
            problem: "Too steep"
        )

        let validMesh = Map3DBuildPreview.trackPreview(validPreview, space: flatSpace(), ground: flatGround())
        let invalidMesh = Map3DBuildPreview.trackPreview(invalidPreview, space: flatSpace(), ground: flatGround())
        XCTAssertNotEqual(validMesh.visibleTriangles.first?.color, invalidMesh.visibleTriangles.first?.color)
    }

    func testPendingBuiltRendersNewlyAddedEdgesUntilSceneCatchesUp() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let builtWorld = try newGameLine(through: [towns[0], towns[1]])
        let emptyWorld = GameWorld(
            bounds: builtWorld.bounds,
            economy: GameEconomy(balance: 100_000_000, costs: testCosts)
        )

        // When renderedWorld is already up to date, pendingBuilt should be empty.
        let caughtUp = Map3DBuildPreview.pendingBuilt(
            in: builtWorld,
            comparedTo: builtWorld,
            space: flatSpace(),
            ground: flatGround()
        )
        XCTAssertTrue(caughtUp.isEmpty)

        // When builtWorld has newly laid edges/platforms not yet in renderedWorld,
        // pendingBuilt produces immediate 3D track & platform geometry.
        let pending = Map3DBuildPreview.pendingBuilt(
            in: builtWorld,
            comparedTo: emptyWorld,
            space: flatSpace(),
            ground: flatGround()
        )
        XCTAssertFalse(pending.isEmpty)
        XCTAssertGreaterThan(pending.visibleTriangles.count, 0)
        XCTAssertGreaterThan(pending.visibleLines.count, 0)
    }
}
