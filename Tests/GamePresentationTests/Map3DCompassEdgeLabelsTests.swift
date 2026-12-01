import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1077 (SMALLSF-COMPASS-EDGE-LABELS): directional edge labels,
/// yaw rotation, multi-region real-world resolution, deduplication,
/// localization and throttling.
final class Map3DCompassEdgeLabelsTests: XCTestCase {
    private static let taipeiAnchor = GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)!

    private func makeBlankWorld() throws -> GameWorld {
        try GameWorld(
            bounds: WorldBounds(width: 16_384 * 64, height: 16_384 * 64),
            economy: GameEconomy(balance: 1_000_000_000_000)
        )
    }

    private func makeRealWorld(anchor: GeoAnchor = taipeiAnchor) throws -> (world: GameWorld, frame: RealWorldFrame) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 16_384 * 64, height: 16_384 * 64),
            economy: GameEconomy(balance: 1_000_000_000_000)
        )
        world.geoAnchor = anchor
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        return (world, frame)
    }

    // MARK: - Formatting, Symbols & Localization

    func testFormattingSymbolsAndAccessibilityInAllThreeLanguages() {
        XCTAssertEqual(Map3DCompassEdgeLabels.format(placeName: "基隆", in: .traditionalChinese), "往基隆")
        XCTAssertEqual(Map3DCompassEdgeLabels.format(placeName: "Keelung", in: .english), "Toward Keelung")
        XCTAssertEqual(Map3DCompassEdgeLabels.format(placeName: "基隆", in: .japanese), "基隆方面")

        XCTAssertEqual(Map3DCompassEdgeLabels.Edge.ahead.symbolName, "arrow.up")
        XCTAssertEqual(Map3DCompassEdgeLabels.Edge.left.symbolName, "arrow.left")
        XCTAssertEqual(Map3DCompassEdgeLabels.Edge.right.symbolName, "arrow.right")

        let aheadZh = Map3DCompassEdgeLabels.Label(
            edge: .ahead, placeName: "基隆", text: "往基隆", distanceMetres: 24_000, bearingRadians: 0
        )
        XCTAssertEqual(aheadZh.accessibilityLabel(in: .traditionalChinese), "前方：往基隆")

        let leftEn = Map3DCompassEdgeLabels.Label(
            edge: .left, placeName: "Taoyuan", text: "Toward Taoyuan", distanceMetres: 22_000, bearingRadians: -.pi / 2
        )
        XCTAssertEqual(leftEn.accessibilityLabel(in: .english), "Left: Toward Taoyuan")

        let rightJa = Map3DCompassEdgeLabels.Label(
            edge: .right, placeName: "宜蘭", text: "宜蘭方面", distanceMetres: 40_000, bearingRadians: .pi / 2
        )
        XCTAssertEqual(rightJa.accessibilityLabel(in: .japanese), "右：宜蘭方面")
    }

    func testNormalizeAngleWrapsIntoMinusPiToPi() {
        XCTAssertEqual(Map3DCompassEdgeLabels.normalizeAngle(0), 0, accuracy: 1e-9)
        XCTAssertEqual(Map3DCompassEdgeLabels.normalizeAngle(.pi), .pi, accuracy: 1e-9)
        XCTAssertEqual(Map3DCompassEdgeLabels.normalizeAngle(-.pi), .pi, accuracy: 1e-9)
        XCTAssertEqual(Map3DCompassEdgeLabels.normalizeAngle(3 * .pi / 2), -.pi / 2, accuracy: 1e-9)
        XCTAssertEqual(Map3DCompassEdgeLabels.normalizeAngle(-3 * .pi / 2), .pi / 2, accuracy: 1e-9)
    }

    // MARK: - Blank Map & Yaw Rotation

    func testBlankMapRotatesEdgeLabelsWithCameraHeadingAndRespectsDistanceThreshold() throws {
        var world = try makeBlankWorld()
        let cx: Int64 = 8_192 * 64
        let cy: Int64 = 8_192 * 64
        let unit: Int64 = 64

        // Too close (200 m north): must be ignored as an edge label.
        _ = try world.buildStation(named: "腳下站", at: PlanPoint(x: cx, y: cy - 200 * unit))
        // Four cardinal distant stations (3 km away; world Y increases southward).
        _ = try world.buildStation(named: "北港", at: PlanPoint(x: cx, y: cy - 3_000 * unit))
        _ = try world.buildStation(named: "東山", at: PlanPoint(x: cx + 3_000 * unit, y: cy))
        _ = try world.buildStation(named: "南灣", at: PlanPoint(x: cx, y: cy + 3_000 * unit))
        _ = try world.buildStation(named: "西門", at: PlanPoint(x: cx - 3_000 * unit, y: cy))

        // Facing north (heading = 0): ahead = 北港, left = 西門, right = 東山.
        let north = Map3DCompassEdgeLabels.resolve(
            worldX: Double(cx),
            worldY: Double(cy),
            heading: 0,
            world: world,
            railways: nil,
            placeNames: nil,
            language: .traditionalChinese
        )
        XCTAssertEqual(north.ahead?.placeName, "北港")
        XCTAssertEqual(north.ahead?.text, "往北港")
        XCTAssertEqual(north.left?.placeName, "西門")
        XCTAssertEqual(north.right?.placeName, "東山")

        // Facing east (heading = +π/2): ahead = 東山, left = 北港, right = 南灣.
        let east = Map3DCompassEdgeLabels.resolve(
            worldX: Double(cx),
            worldY: Double(cy),
            heading: .pi / 2,
            world: world,
            railways: nil,
            placeNames: nil,
            language: .traditionalChinese
        )
        XCTAssertEqual(east.ahead?.placeName, "東山")
        XCTAssertEqual(east.left?.placeName, "北港")
        XCTAssertEqual(east.right?.placeName, "南灣")

        // Facing south (heading = π): ahead = 南灣, left = 東山, right = 西門.
        let south = Map3DCompassEdgeLabels.resolve(
            worldX: Double(cx),
            worldY: Double(cy),
            heading: .pi,
            world: world,
            railways: nil,
            placeNames: nil,
            language: .traditionalChinese
        )
        XCTAssertEqual(south.ahead?.placeName, "南灣")
        XCTAssertEqual(south.left?.placeName, "東山")
        XCTAssertEqual(south.right?.placeName, "西門")
    }

    // MARK: - Multi-Region Real World Resolution

    func testRealWorldDynamicallyResolvesTaiwanHongKongAndKyushu() {
        // Taiwan (Taipei): facing northeast toward Keelung (approx 67° clockwise from north).
        let taipei = RealRailways.Coordinate(latitude: 25.0478, longitude: 121.5170)
        let taipeiNE = Map3DCompassEdgeLabels.resolve(
            coordinate: taipei,
            heading: Float(65.0 * .pi / 180.0),
            railways: nil,
            placeNames: nil,
            language: .traditionalChinese
        )
        XCTAssertEqual(taipeiNE.ahead?.placeName, "基隆")
        XCTAssertEqual(taipeiNE.ahead?.text, "往基隆")
        // Facing southeast (~145°) from Taipei points toward Yilan.
        let taipeiSE = Map3DCompassEdgeLabels.resolve(
            coordinate: taipei,
            heading: Float(145.0 * .pi / 180.0),
            railways: nil,
            placeNames: nil,
            language: .traditionalChinese
        )
        XCTAssertEqual(taipeiSE.ahead?.placeName, "宜蘭")

        // Hong Kong (Kowloon): facing north points toward Shenzhen.
        let kowloon = RealRailways.Coordinate(latitude: 22.3193, longitude: 114.1694)
        let hkNorth = Map3DCompassEdgeLabels.resolve(
            coordinate: kowloon,
            heading: 0,
            railways: nil,
            placeNames: nil,
            language: .traditionalChinese
        )
        XCTAssertEqual(hkNorth.ahead?.placeName, "深圳")
        XCTAssertEqual(hkNorth.ahead?.text, "往深圳")

        // Kyushu (Fukuoka): facing south points toward Kumamoto.
        let fukuoka = RealRailways.Coordinate(latitude: 33.5898, longitude: 130.4207)
        let kyushuSouth = Map3DCompassEdgeLabels.resolve(
            coordinate: fukuoka,
            heading: .pi,
            railways: nil,
            placeNames: nil,
            language: .english
        )
        XCTAssertEqual(kyushuSouth.ahead?.placeName, "Kumamoto")
        XCTAssertEqual(kyushuSouth.ahead?.text, "Toward Kumamoto")

        // Mid-Pacific ocean: no nearby regional places -> empty.
        let ocean = RealRailways.Coordinate(latitude: 0.0, longitude: -150.0)
        let oceanLabels = Map3DCompassEdgeLabels.resolve(
            coordinate: ocean,
            heading: 0,
            railways: nil,
            placeNames: nil,
            language: .english
        )
        XCTAssertTrue(oceanLabels.isEmpty)
    }

    func testDeduplicationPreventsSameNameOnMultipleEdges() {
        let origin = RealRailways.Coordinate(latitude: 25.0, longitude: 121.5)
        // Two stations with the exact same name in adjacent directions.
        let stations: [(name: String, coordinate: RealRailways.Coordinate)] = [
            ("測試站", RealRailways.Coordinate(latitude: 25.04, longitude: 121.5)),
            ("測試站", RealRailways.Coordinate(latitude: 25.0, longitude: 121.55)),
        ]
        let result = Map3DCompassEdgeLabels.resolve(
            coordinate: origin,
            heading: 0,
            railways: nil,
            placeNames: nil,
            playerStations: stations,
            language: .traditionalChinese,
            places: []
        )
        XCTAssertEqual(result.ahead?.placeName, "測試站")
        XCTAssertNil(result.right)
    }

    // MARK: - Throttling & Debouncing Tracker

    func testTrackerThrottlesSmallMovesAndUpdatesOnRotationOrLanguageChange() throws {
        let (world, frame) = try makeRealWorld()
        let origin = frame.worldPosition(east: 0, south: 0)
        var tracker = Map3DCompassEdgeLabelsTracker(
            minimumIntervalSeconds: 0.2,
            minimumMoveMetres: 100,
            minimumHeadingDeltaRadians: 5.0 * .pi / 180.0
        )

        // First call always runs and resolves Taipei's surrounding labels.
        let firstChanged = tracker.update(
            worldX: origin.x,
            worldY: origin.y,
            heading: Float(65.0 * .pi / 180.0),
            at: 1.0,
            world: world,
            railways: nil,
            placeNames: nil,
            language: .traditionalChinese
        )
        XCTAssertTrue(firstChanged)
        XCTAssertEqual(tracker.current.ahead?.placeName, "基隆")

        // Within minimum interval -> throttled.
        XCTAssertFalse(
            tracker.shouldUpdate(
                worldX: origin.x,
                worldY: origin.y,
                heading: .pi,
                at: 1.1,
                language: .traditionalChinese,
                stationCount: world.stations.count
            )
        )

        // After interval, tiny move (10 m) and tiny rotation (1°) -> debounced.
        let smallMove = frame.worldPosition(east: 10, south: 0)
        XCTAssertFalse(
            tracker.shouldUpdate(
                worldX: smallMove.x,
                worldY: smallMove.y,
                heading: Float(66.0 * .pi / 180.0),
                at: 1.5,
                language: .traditionalChinese,
                stationCount: world.stations.count
            )
        )

        // After interval, turning toward southeast -> updates to Yilan.
        let rotatedChanged = tracker.update(
            worldX: origin.x,
            worldY: origin.y,
            heading: Float(145.0 * .pi / 180.0),
            at: 1.5,
            world: world,
            railways: nil,
            placeNames: nil,
            language: .traditionalChinese
        )
        XCTAssertTrue(rotatedChanged)
        XCTAssertEqual(tracker.current.ahead?.placeName, "宜蘭")

        // Language switch triggers immediate update even within the interval.
        let langChanged = tracker.update(
            worldX: origin.x,
            worldY: origin.y,
            heading: Float(145.0 * .pi / 180.0),
            at: 1.55,
            world: world,
            railways: nil,
            placeNames: nil,
            language: .english
        )
        XCTAssertTrue(langChanged)
        XCTAssertEqual(tracker.current.ahead?.text, "Toward Yilan")

        // Reset clears cached state.
        tracker.reset()
        XCTAssertTrue(tracker.current.isEmpty)
    }
}
