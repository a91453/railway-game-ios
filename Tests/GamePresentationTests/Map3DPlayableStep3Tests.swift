import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class Map3DPlayableStep3Tests: XCTestCase {
    private func flatSpace() -> Map3DPick.Space {
        Map3DPick.Space(originX: 0, originY: 0)
    }

    private func flatGround(_ elevation: Float = 0) -> Map3DPick.Ground {
        { _, _ in elevation }
    }

    // MARK: - Station layout 3D ghost geometry

    func testStationPlacementReflectsAllFiveStationLayouts() throws {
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

        var meshes: [StationLayout: Map3DBuildPreview.Mesh] = [:]
        for layout in StationLayout.allCases {
            let mesh = Map3DBuildPreview.stationPlacement(
                stretch: stretch,
                site: site,
                in: world,
                space: flatSpace(),
                ground: flatGround(),
                canBuild: true,
                layout: layout
            )
            XCTAssertFalse(mesh.isEmpty, "\(layout) should produce geometry")
            XCTAssertEqual(mesh.visibleTriangles.count % 3, 0)
            XCTAssertEqual(mesh.occludedTriangles.count % 3, 0)
            XCTAssertEqual(mesh.visibleLines.count % 2, 0)
            XCTAssertEqual(mesh.occludedLines.count % 2, 0)
            meshes[layout] = mesh
        }

        // Passing-loop / multi-platform layouts emit more platform/corridor geometry than singleSide.
        let singleSideTris = meshes[.singleSide]!.visibleTriangles.count
        let singleIslandTris = meshes[.singleIsland]!.visibleTriangles.count
        let doubleSideTris = meshes[.doubleSide]!.visibleTriangles.count
        let doubleTwoIslandsTris = meshes[.doubleTwoIslands]!.visibleTriangles.count

        XCTAssertGreaterThan(singleIslandTris, singleSideTris)
        XCTAssertGreaterThan(doubleSideTris, singleSideTris)
        XCTAssertGreaterThan(doubleTwoIslandsTris, doubleSideTris)
    }

    // MARK: - City building 3D ghost preview

    func testBuildingPlacementDrawsExtrudedVolumeWithDistinctValidAndInvalidColors() {
        let world = GameWorld.newGame()
        let centre = PlanPoint(x: 2_000 * WorldCoordinate.unitsPerMetre, y: 2_000 * WorldCoordinate.unitsPerMetre)
        let quote = PlacedBuildingQuote(building: Money(100_000), land: Money(50_000))

        let validHouse = BuildingPreview(kind: .house, centre: centre, cost: Money(150_000), problem: nil, quote: quote)
        let invalidHouse = BuildingPreview(kind: .house, centre: centre, cost: nil, problem: "On water", quote: quote)
        let validHotel = BuildingPreview(kind: .hotel, centre: centre, cost: Money(800_000), problem: nil, quote: quote)

        let validMesh = Map3DBuildPreview.buildingPlacement(validHouse, in: world, space: flatSpace(), ground: flatGround(5))
        let invalidMesh = Map3DBuildPreview.buildingPlacement(invalidHouse, in: world, space: flatSpace(), ground: flatGround(5))
        let hotelMesh = Map3DBuildPreview.buildingPlacement(validHotel, in: world, space: flatSpace(), ground: flatGround(5))

        XCTAssertFalse(validMesh.isEmpty)
        XCTAssertEqual(validMesh.visibleTriangles.count % 3, 0)
        XCTAssertEqual(validMesh.visibleLines.count % 2, 0)
        XCTAssertNotEqual(validMesh.visibleTriangles.first?.color, invalidMesh.visibleTriangles.first?.color)

        let houseTop = validMesh.visibleTriangles.map(\.position.y).max() ?? 0
        let hotelTop = hotelMesh.visibleTriangles.map(\.position.y).max() ?? 0
        XCTAssertGreaterThan(hotelTop, houseTop + 20, "14-storey hotel ghost must rise well above 2-storey house")
        XCTAssertGreaterThan(hotelMesh.visibleLines.count, validMesh.visibleLines.count, "Tall buildings add mid-floor bands")
    }

    func testParkAndCivicBuildingsIncludeInfluenceRingAndBuyoutHighlights() {
        let world = GameWorld.newGame()
        let centre = PlanPoint(x: 2_000 * WorldCoordinate.unitsPerMetre, y: 2_000 * WorldCoordinate.unitsPerMetre)
        let emptyQuote = PlacedBuildingQuote(building: Money(100_000), land: Money(50_000))
        let clearedQuote = PlacedBuildingQuote(
            building: Money(100_000),
            land: Money(50_000),
            buyOut: Money(80_000),
            cleared: [CellPosition(row: 10, column: 10)]
        )

        let shopPreview = BuildingPreview(kind: .shop, centre: centre, cost: Money(150_000), problem: nil, quote: emptyQuote)
        let parkPreview = BuildingPreview(kind: .park, centre: centre, cost: Money(150_000), problem: nil, quote: emptyQuote)
        let buyoutPreview = BuildingPreview(kind: .shop, centre: centre, cost: Money(230_000), problem: nil, quote: clearedQuote)

        let shopMesh = Map3DBuildPreview.buildingPlacement(shopPreview, in: world, space: flatSpace(), ground: flatGround())
        let parkMesh = Map3DBuildPreview.buildingPlacement(parkPreview, in: world, space: flatSpace(), ground: flatGround())
        let buyoutMesh = Map3DBuildPreview.buildingPlacement(buyoutPreview, in: world, space: flatSpace(), ground: flatGround())

        XCTAssertGreaterThan(parkMesh.visibleTriangles.count, shopMesh.visibleTriangles.count, "Park preview should include its land-value influence ring")
        XCTAssertGreaterThan(buyoutMesh.visibleTriangles.count, shopMesh.visibleTriangles.count, "Buyout preview should highlight cleared city building lots")
        XCTAssertGreaterThan(buyoutMesh.visibleLines.count, shopMesh.visibleLines.count)
    }

    func testPendingBuiltRendersNewlyPlacedCityBuildingsAtZeroLatency() throws {
        var world = GameWorld(
            bounds: GameWorld.newGameBounds,
            economy: GameEconomy(balance: 100_000_000, costs: testCosts)
        )
        let before = world
        let site = PlanPoint(x: 3_000 * WorldCoordinate.unitsPerMetre, y: 3_000 * WorldCoordinate.unitsPerMetre)
        _ = try world.placeBuilding(.departmentStore, at: site)

        let pending = Map3DBuildPreview.pendingBuilt(
            in: world,
            comparedTo: before,
            around: site,
            space: flatSpace(),
            ground: flatGround()
        )
        XCTAssertFalse(pending.isEmpty)
        XCTAssertGreaterThan(pending.visibleTriangles.count, 0)
        XCTAssertGreaterThan(pending.visibleLines.count, 0)

        let caughtUp = Map3DBuildPreview.pendingBuilt(
            in: world,
            comparedTo: world,
            around: site,
            space: flatSpace(),
            ground: flatGround()
        )
        XCTAssertTrue(caughtUp.isEmpty)
    }
}
