import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1080 (SMALLSF-BUILDING-WIREFRAME): 3D wireframe geometry
/// generation, floor/height estimation, building card ViewModels, demolition
/// preview merging and edge-case handling.
final class Map3DBuildingWireframeTests: XCTestCase {
    // MARK: - Wireframe Geometry

    func testRectangleFootprintGeneratesTwelveSegmentsAndTwentyFourVertices() {
        let footprint = Map3DBuildingWireframe.rectangleFootprint(
            centerX: 10, centerZ: -20, width: 16, depth: 12
        )
        XCTAssertEqual(footprint.count, 4)

        let mesh = Map3DBuildingWireframe.build(
            footprint: footprint,
            ground: 5,
            height: 20,
            style: .selection,
            inflation: 0.2,
            bottomLift: 0.1,
            topLift: 0.15
        )

        XCTAssertFalse(mesh.isEmpty)
        XCTAssertEqual(mesh.style, .selection)
        XCTAssertEqual(mesh.segmentCount, 12)
        XCTAssertEqual(mesh.visibleVertices.count, 24)
        XCTAssertEqual(mesh.occludedVertices.count, 24)

        let bottomSegments = mesh.segments.filter { $0.kind == .bottom }
        let topSegments = mesh.segments.filter { $0.kind == .top }
        let verticalSegments = mesh.segments.filter { $0.kind == .vertical }
        XCTAssertEqual(bottomSegments.count, 4)
        XCTAssertEqual(topSegments.count, 4)
        XCTAssertEqual(verticalSegments.count, 4)

        for seg in bottomSegments {
            XCTAssertEqual(seg.start.y, 5.1, accuracy: 1e-4)
            XCTAssertEqual(seg.end.y, 5.1, accuracy: 1e-4)
        }
        for seg in topSegments {
            XCTAssertEqual(seg.start.y, 25.15, accuracy: 1e-4)
            XCTAssertEqual(seg.end.y, 25.15, accuracy: 1e-4)
        }
        for seg in verticalSegments {
            XCTAssertEqual(seg.start.x, seg.end.x, accuracy: 1e-4)
            XCTAssertEqual(seg.start.z, seg.end.z, accuracy: 1e-4)
            XCTAssertEqual(seg.start.y, 5.1, accuracy: 1e-4)
            XCTAssertEqual(seg.end.y, 25.15, accuracy: 1e-4)
            // Inflation pushes each corner strictly outward from (10, -20).
            let dx = seg.start.x - 10
            let dz = seg.start.z - (-20)
            XCTAssertGreaterThan(hypot(dx, dz), hypot(Float(8), Float(6)))
        }
    }

    func testPolygonFootprintWithSixCornersProducesEighteenSegments() {
        // L-shaped footprint with 6 distinct corners.
        let lShape = [
            Map3DPoint(0, 0, 0),
            Map3DPoint(20, 0, 0),
            Map3DPoint(20, 0, 10),
            Map3DPoint(10, 0, 10),
            Map3DPoint(10, 0, 20),
            Map3DPoint(0, 0, 20),
        ]
        let mesh = Map3DBuildingWireframe.build(
            footprint: lShape,
            ground: 0,
            height: 15,
            style: .demolitionPreview,
            inflation: 0
        )
        XCTAssertEqual(mesh.segmentCount, 18)
        XCTAssertEqual(mesh.visibleVertices.count, 36)
        XCTAssertEqual(mesh.occludedVertices.count, 36)
        XCTAssertEqual(mesh.style, .demolitionPreview)
        XCTAssertEqual(mesh.visibleVertices.first?.color, Map3DBuildingWireframe.Style.demolitionPreview.visibleColor)
        XCTAssertEqual(mesh.occludedVertices.first?.color, Map3DBuildingWireframe.Style.demolitionPreview.occludedColor)
    }

    func testSanitizesDuplicateClosingPointAndNonFiniteCoordinates() {
        let noisy = [
            Map3DPoint(0, 0, 0),
            Map3DPoint(0, 0, 0), // consecutive duplicate
            Map3DPoint(Float.nan, 0, 5), // non-finite
            Map3DPoint(10, 0, 0),
            Map3DPoint(10, 0, 10),
            Map3DPoint(0, 0, 10),
            Map3DPoint(0, 0, 0), // closing repeat of first point
        ]
        let mesh = Map3DBuildingWireframe.build(footprint: noisy, ground: 0, height: 10)
        XCTAssertEqual(mesh.segmentCount, 12)
    }

    func testBoundaryConditionsReturnEmptyMesh() {
        let rect = Map3DBuildingWireframe.rectangleFootprint(centerX: 0, centerZ: 0, width: 10, depth: 10)
        XCTAssertTrue(Map3DBuildingWireframe.build(footprint: [], ground: 0, height: 10).isEmpty)
        XCTAssertTrue(Map3DBuildingWireframe.build(footprint: Array(rect.prefix(2)), ground: 0, height: 10).isEmpty)
        XCTAssertTrue(Map3DBuildingWireframe.build(footprint: rect, ground: 0, height: 0).isEmpty)
        XCTAssertTrue(Map3DBuildingWireframe.build(footprint: rect, ground: 0, height: -5).isEmpty)
        XCTAssertTrue(Map3DBuildingWireframe.build(footprint: rect, ground: .nan, height: 10).isEmpty)
        XCTAssertTrue(Map3DBuildingWireframe.build(footprint: rect, ground: 0, height: .infinity).isEmpty)
        XCTAssertTrue(Map3DBuildingWireframe.rectangleFootprint(centerX: 0, centerZ: 0, width: 0, depth: 10).isEmpty)
        XCTAssertTrue(Map3DBuildingWireframe.rectangleFootprint(centerX: 0, centerZ: 0, width: 10, depth: -4).isEmpty)
    }

    func testSelectionAndDemolitionStylesHaveDistinctColorsAndAlphaHierarchy() {
        let sel = Map3DBuildingWireframe.Style.selection
        let demo = Map3DBuildingWireframe.Style.demolitionPreview
        XCTAssertNotEqual(sel.visibleColor, demo.visibleColor)
        XCTAssertNotEqual(sel.occludedColor, demo.occludedColor)
        XCTAssertGreaterThan(sel.visibleColor >> 24, sel.occludedColor >> 24)
        XCTAssertGreaterThan(demo.visibleColor >> 24, demo.occludedColor >> 24)
    }

    func testMergingWireframeMeshesCombinesAllSegmentsAndVertices() {
        let a = Map3DBuildingWireframe.build(
            footprint: Map3DBuildingWireframe.rectangleFootprint(centerX: 0, centerZ: 0, width: 10, depth: 10),
            ground: 0, height: 10, style: .demolitionPreview
        )
        let b = Map3DBuildingWireframe.build(
            footprint: Map3DBuildingWireframe.rectangleFootprint(centerX: 30, centerZ: 0, width: 12, depth: 8),
            ground: 0, height: 16, style: .demolitionPreview
        )
        let merged = Map3DBuildingWireframe.Mesh.merging([a, .empty(style: .demolitionPreview), b], style: .demolitionPreview)
        XCTAssertEqual(merged.segmentCount, 24)
        XCTAssertEqual(merged.visibleVertices.count, 48)
        XCTAssertEqual(merged.occludedVertices.count, 48)
    }

    // MARK: - Floor Estimation & Point-in-Polygon

    func testFloorAndHeightEstimationAndFormatting() {
        XCTAssertEqual(Map3DBuildingInspector.estimateFloors(heightMetres: 32.0), 10)
        XCTAssertEqual(Map3DBuildingInspector.estimateFloors(heightMetres: 1.0), 1)
        XCTAssertEqual(Map3DBuildingInspector.estimateFloors(heightMetres: 0), 1)
        XCTAssertEqual(Map3DBuildingInspector.estimateFloors(heightMetres: -10), 1)
        XCTAssertEqual(Map3DBuildingInspector.estimateFloors(heightMetres: .nan), 1)

        XCTAssertEqual(Map3DBuildingInspector.estimateHeight(floors: 5), 16.0, accuracy: 1e-4)
        XCTAssertEqual(Map3DBuildingInspector.estimateHeight(floors: 0), 3.2, accuracy: 1e-4)

        XCTAssertEqual(
            Map3DBuildingInspector.formatMetrics(floors: 12, estimated: true, heightMetres: 38.4, in: .traditionalChinese),
            "約 12 層 · 38 公尺"
        )
        XCTAssertEqual(
            Map3DBuildingInspector.formatMetrics(floors: 12, estimated: false, heightMetres: 38.4, in: .traditionalChinese),
            "12 層 · 38 公尺"
        )
        XCTAssertEqual(
            Map3DBuildingInspector.formatMetrics(floors: 12, estimated: true, heightMetres: 38.4, in: .english),
            "~12 floors · 38 m"
        )
    }

    func testPointInPolygonDetectsInsideAndOutside() {
        let square = Map3DBuildingWireframe.rectangleFootprint(centerX: 0, centerZ: 0, width: 20, depth: 20)
        XCTAssertTrue(Map3DBuildingInspector.pointInPolygon((x: 0, z: 0), polygon: square))
        XCTAssertTrue(Map3DBuildingInspector.pointInPolygon((x: 9.5, z: -9.5), polygon: square))
        XCTAssertFalse(Map3DBuildingInspector.pointInPolygon((x: 11, z: 0), polygon: square))
        XCTAssertFalse(Map3DBuildingInspector.pointInPolygon((x: 0, z: 0), polygon: []))
    }

    // MARK: - Building Card ViewModels & Demolition Preview

    func testPlacedBuildingCardNormalAndDemolitionPreview() {
        let space = Map3DPick.Space(originX: 0, originY: 0)
        let flatGround: Map3DPick.Ground = { _, _ in 0 }
        let building = PlacedBuilding(
            id: PlacedBuildingID(rawValue: 7),
            kind: .office,
            centre: PlanPoint(x: 100 * WorldCoordinate.unitsPerMetre, y: 200 * WorldCoordinate.unitsPerMetre)
        )

        let normalCard = Map3DBuildingInspector.inspectPlacedBuilding(
            building, space: space, ground: flatGround, language: .traditionalChinese
        )
        XCTAssertEqual(normalCard.title, "辦公大樓")
        XCTAssertEqual(normalCard.category, .companyBuilding)
        XCTAssertEqual(normalCard.categoryLabel, "公司建物")
        XCTAssertEqual(normalCard.floors, 8)
        XCTAssertFalse(normalCard.isDemolitionPreview)
        XCTAssertNil(normalCard.demolitionNotice)
        XCTAssertEqual(normalCard.wireframe.style, .selection)
        XCTAssertEqual(normalCard.wireframe.segmentCount, 12)

        let demoCard = Map3DBuildingInspector.inspectPlacedBuilding(
            building,
            space: space,
            ground: flatGround,
            language: .traditionalChinese,
            demolitionCost: Money(500_000),
            isDemolitionPreview: true
        )
        XCTAssertTrue(demoCard.isDemolitionPreview)
        XCTAssertNotNil(demoCard.demolitionNotice)
        XCTAssertTrue(demoCard.demolitionNotice?.contains("鋪軌將拆遷此建物") == true)
        XCTAssertEqual(demoCard.wireframe.style, .demolitionPreview)
    }

    func testDemolitionPreviewMultipleBuildingsMergesWireframes() {
        let space = Map3DPick.Space(originX: 0, originY: 0)
        let flatGround: Map3DPick.Ground = { _, _ in 0 }

        XCTAssertNil(Map3DBuildingInspector.demolitionPreview(
            cleared: [], space: space, ground: flatGround, language: .traditionalChinese
        ))

        let b1 = PlacedBuilding(
            id: PlacedBuildingID(rawValue: 1),
            kind: .house,
            centre: PlanPoint(x: 0, y: 0)
        )
        let b2 = PlacedBuilding(
            id: PlacedBuildingID(rawValue: 2),
            kind: .hotel,
            centre: PlanPoint(x: 64 * WorldCoordinate.unitsPerMetre, y: 0)
        )
        let card = Map3DBuildingInspector.demolitionPreview(
            cleared: [b1, b2],
            cost: Money(1_200_000),
            space: space,
            ground: flatGround,
            language: .traditionalChinese
        )
        XCTAssertNotNil(card)
        XCTAssertEqual(card?.title, "拆遷預覽（2 棟）")
        XCTAssertTrue(card?.isDemolitionPreview == true)
        XCTAssertEqual(card?.wireframe.style, .demolitionPreview)
        XCTAssertEqual(card?.wireframe.segmentCount, 24)
        XCTAssertEqual(card?.floors, 10) // max of house (3) and hotel (10)
        XCTAssertTrue(card?.demolitionNotice?.contains("2 棟建物") == true)
    }

    func testRealBuildingInspectionWithAndWithoutLandmarkName() {
        let footprint = Map3DBuildingWireframe.rectangleFootprint(centerX: 0, centerZ: 0, width: 30, depth: 20)

        let generic = Map3DBuildingInspector.inspectRealBuilding(
            footprint: footprint,
            ground: 2,
            heightMetres: 38.4,
            storeys: 12,
            category: .commercial,
            landmarkName: nil,
            id: "b-1",
            language: .traditionalChinese
        )
        XCTAssertEqual(generic?.title, "商業大樓")
        XCTAssertEqual(generic?.category, .commercial)
        XCTAssertEqual(generic?.floors, 12)
        XCTAssertEqual(generic?.floorsEstimated, false)
        XCTAssertEqual(generic?.metricsText, "12 層 · 38 公尺")

        let landmark = Map3DBuildingInspector.inspectRealBuilding(
            footprint: footprint,
            ground: 2,
            heightMetres: 50,
            storeys: nil,
            category: .civic,
            landmarkName: "台北 101",
            id: "b-2",
            language: .traditionalChinese
        )
        XCTAssertEqual(landmark?.title, "台北 101")
        XCTAssertEqual(landmark?.category, .landmark)
        XCTAssertEqual(landmark?.categoryLabel, "地標")
        XCTAssertEqual(landmark?.floorsEstimated, true)
        XCTAssertEqual(landmark?.floors, Map3DBuildingInspector.estimateFloors(heightMetres: 50))
    }

    func testCategoryMappingsCoverAllCases() {
        for cat in Map3DBuildingCard.Category.allCases {
            XCTAssertFalse(cat.label(in: .traditionalChinese).isEmpty)
            XCTAssertFalse(cat.label(in: .english).isEmpty)
            XCTAssertFalse(cat.defaultTitle(in: .traditionalChinese).isEmpty)
            XCTAssertFalse(cat.symbolName.isEmpty)
        }
        XCTAssertEqual(Map3DBuildingInspector.category(for: .residential), .residential)
        XCTAssertEqual(Map3DBuildingInspector.category(for: .commercial), .commercial)
        XCTAssertEqual(Map3DBuildingInspector.category(for: .industrial), .industrial)
        XCTAssertEqual(Map3DBuildingInspector.category(for: .civic), .civic)
        XCTAssertEqual(Map3DBuildingInspector.category(for: .leisure), .landmark)
        XCTAssertEqual(Map3DBuildingInspector.category(forTileUsage: 401), .commercial)
        XCTAssertEqual(Map3DBuildingInspector.category(forTileUsage: 414), .residential)
        XCTAssertEqual(Map3DBuildingInspector.category(forTileUsage: 441), .industrial)
        XCTAssertEqual(Map3DBuildingInspector.category(forTileUsage: 454), .temple)
        XCTAssertEqual(Map3DBuildingInspector.category(forFootprintUse: 13, storeys: 2), .transport)
    }
}
