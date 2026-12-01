import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1074 (CURRENT-PLACE-NAME): camera focus station, street and place
/// resolution, bilingual formatting and throttling/debouncing.
final class CurrentPlaceNameTests: XCTestCase {
    private static let bundledPlaceNames: PlaceNames? = {
        let directory = BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("RealWorld")
        guard var names = (try? Data(contentsOf: directory.appendingPathComponent("taiwan_place_names.json")))
            .flatMap({ try? PlaceNames(data: $0) })
        else { return nil }
        names.landmarks = (try? Data(contentsOf: directory.appendingPathComponent("taiwan_station_landmarks.json")))
            .flatMap { try? StationLandmarks(data: $0) }
        return names
    }()

    private static let taipeiAnchor = GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)!

    private func makeBlankWorld() throws -> GameWorld {
        try GameWorld(
            bounds: WorldBounds(width: 4_096 * 64, height: 4_096 * 64),
            economy: GameEconomy(balance: 1_000_000_000_000)
        )
    }

    private func makeRealWorld() throws -> (world: GameWorld, frame: RealWorldFrame) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 16_384 * 64, height: 16_384 * 64),
            economy: GameEconomy(balance: 1_000_000_000_000)
        )
        world.geoAnchor = Self.taipeiAnchor
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        return (world, frame)
    }

    // MARK: - Formatting & Localization

    func testTextSymbolAndAccessibilityLabelInAllThreeLanguages() {
        let station = CurrentPlaceName(primary: "台北車站", secondary: "Taipei", kind: .station)
        XCTAssertEqual(station.symbolName, "tram.fill")
        XCTAssertEqual(station.text, "台北車站 · Taipei")
        XCTAssertEqual(station.accessibilityLabel(in: .traditionalChinese), "目前位置：台北車站 · Taipei")
        XCTAssertEqual(station.accessibilityLabel(in: .english), "Current location: 台北車站 · Taipei")
        XCTAssertEqual(station.accessibilityLabel(in: .japanese), "現在地：台北車站 · Taipei")

        let street = CurrentPlaceName(primary: "民權西路", secondary: nil, kind: .street)
        XCTAssertEqual(street.symbolName, "road.lanes")
        XCTAssertEqual(street.text, "民權西路")

        let place = CurrentPlaceName(primary: "中正區", secondary: "Zhongzheng District", kind: .place)
        XCTAssertEqual(place.symbolName, "mappin.and.ellipse")
        XCTAssertEqual(place.text, "中正區 · Zhongzheng District")
    }

    // MARK: - Blank Map & Player Station Priority

    func testBlankMapShowsNearestPlayerStationWithinReachAndNilBeyond() throws {
        var world = try makeBlankWorld()
        let cx: Int64 = 2_048 * 64
        let cy: Int64 = 2_048 * 64
        _ = try world.buildStation(named: "中央", at: PlanPoint(x: cx, y: cy))
        _ = try world.buildStation(named: "東門", at: PlanPoint(x: cx + 250 * 64, y: cy))

        // Focus near 中央 (100 m east)
        let nearFirst = CurrentPlaceName.resolve(
            worldX: Double(cx + 100 * 64),
            worldY: Double(cy),
            world: world,
            railways: nil,
            placeNames: nil,
            language: .traditionalChinese
        )
        XCTAssertEqual(nearFirst, CurrentPlaceName(primary: "中央", secondary: nil, kind: .station))

        // Focus closer to 東門 (200 m east -> 50 m from 東門)
        let nearSecond = CurrentPlaceName.resolve(
            worldX: Double(cx + 200 * 64),
            worldY: Double(cy),
            world: world,
            railways: nil,
            placeNames: nil,
            language: .traditionalChinese
        )
        XCTAssertEqual(nearSecond, CurrentPlaceName(primary: "東門", secondary: nil, kind: .station))

        // Focus far away (1000 m north) -> nil on blank map
        let farAway = CurrentPlaceName.resolve(
            worldX: Double(cx),
            worldY: Double(cy - 1_000 * 64),
            world: world,
            railways: nil,
            placeNames: nil,
            language: .traditionalChinese
        )
        XCTAssertNil(farAway)
    }

    // MARK: - Real World Bundled Data (Roads, Places, Sea)

    func testBundledTaiwanDataResolvesRoadAndPlaceWithBilingualNames() throws {
        let placeNames = try XCTUnwrap(Self.bundledPlaceNames)

        // Minquan West Road (known road from StationLandmarkNamingTests)
        let minquan = RealRailways.Coordinate(latitude: 25.06270, longitude: 121.51800)
        let streetZh = CurrentPlaceName.resolve(
            coordinate: minquan,
            railways: nil,
            placeNames: placeNames,
            language: .traditionalChinese
        )
        XCTAssertEqual(streetZh?.kind, .street)
        XCTAssertEqual(streetZh?.primary, "民權西路")

        let streetEn = CurrentPlaceName.resolve(
            coordinate: minquan,
            railways: nil,
            placeNames: placeNames,
            language: .english
        )
        XCTAssertEqual(streetEn?.kind, .street)
        if streetEn?.primary != "民權西路" {
            XCTAssertEqual(streetEn?.secondary, "民權西路")
        }

        // Open ocean far from Taiwan -> nil
        let ocean = RealRailways.Coordinate(latitude: 23.0, longitude: 125.0)
        XCTAssertNil(
            CurrentPlaceName.resolve(
                coordinate: ocean,
                railways: nil,
                placeNames: placeNames,
                language: .traditionalChinese
            )
        )
    }

    func testPlayerStationTakesPrecedenceOverRoadAndPlace() throws {
        let placeNames = try XCTUnwrap(Self.bundledPlaceNames)
        var (world, frame) = try makeRealWorld()
        let minquan = RealRailways.Coordinate(latitude: 25.06270, longitude: 121.51800)
        let pos = frame.worldPosition(latitude: minquan.latitude, longitude: minquan.longitude)
        _ = try world.buildStation(
            named: "自建民權",
            at: PlanPoint(x: Int64(pos.x.rounded()), y: Int64(pos.y.rounded()))
        )

        let resolved = CurrentPlaceName.resolve(
            worldX: pos.x,
            worldY: pos.y,
            world: world,
            railways: nil,
            placeNames: placeNames,
            language: .traditionalChinese
        )
        XCTAssertEqual(resolved, CurrentPlaceName(primary: "自建民權", secondary: nil, kind: .station))
    }

    func testRealStationPrecedenceAndBilingualFallback() throws {
        let placeNames = try XCTUnwrap(Self.bundledPlaceNames)
        let loaded = try BundledRealData.railways()

        // Taipei Main Station coordinates
        let taipei = RealRailways.Coordinate(latitude: 25.0478, longitude: 121.5170)
        let zh = CurrentPlaceName.resolve(
            coordinate: taipei,
            railways: loaded,
            placeNames: placeNames,
            language: .traditionalChinese
        )
        XCTAssertEqual(zh?.kind, .station)
        XCTAssertNotNil(zh?.primary)
        XCTAssertNotNil(zh?.secondary)

        let en = CurrentPlaceName.resolve(
            coordinate: taipei,
            railways: loaded,
            placeNames: placeNames,
            language: .english
        )
        XCTAssertEqual(en?.kind, .station)
        XCTAssertNotNil(en?.primary)
        XCTAssertNotNil(en?.secondary)
        XCTAssertNotEqual(en?.primary, en?.secondary)
    }

    // MARK: - Throttling & Debouncing Tracker

    func testTrackerThrottlesByIntervalAndDebouncesByDistance() throws {
        var world = try makeBlankWorld()
        let cx: Int64 = 2_048 * 64
        let cy: Int64 = 2_048 * 64
        _ = try world.buildStation(named: "北站", at: PlanPoint(x: cx, y: cy))
        _ = try world.buildStation(named: "南站", at: PlanPoint(x: cx, y: cy + 1_000 * 64))

        let dcx = Double(cx)
        let dcy = Double(cy)
        var tracker = CurrentPlaceNameTracker(minimumIntervalSeconds: 0.2, minimumMoveMetres: 25.0)

        // First call always runs and changes current from nil -> 北站
        XCTAssertTrue(tracker.update(worldX: dcx, worldY: dcy, at: 10.0, world: world, railways: nil, placeNames: nil, language: .traditionalChinese))
        XCTAssertEqual(tracker.current?.primary, "北站")

        // Moving far within 0.1 s (< 0.2 s) is throttled
        XCTAssertFalse(tracker.shouldUpdate(worldX: dcx, worldY: dcy + 1_000 * 64, at: 10.1, language: .traditionalChinese, stationCount: 2))
        XCTAssertFalse(tracker.update(worldX: dcx, worldY: dcy + 1_000 * 64, at: 10.1, world: world, railways: nil, placeNames: nil, language: .traditionalChinese))
        XCTAssertEqual(tracker.current?.primary, "北站")

        // After 0.3 s, moving only 10 m (< 25 m) is debounced
        XCTAssertFalse(tracker.shouldUpdate(worldX: dcx + 10 * 64, worldY: dcy, at: 10.3, language: .traditionalChinese, stationCount: 2))

        // After 0.3 s, moving 50 m (>= 25 m) runs lookup, but still nearest to 北站 -> returns false (no UI churn)
        XCTAssertTrue(tracker.shouldUpdate(worldX: dcx + 50 * 64, worldY: dcy, at: 10.3, language: .traditionalChinese, stationCount: 2))
        XCTAssertFalse(tracker.update(worldX: dcx + 50 * 64, worldY: dcy, at: 10.3, world: world, railways: nil, placeNames: nil, language: .traditionalChinese))
        XCTAssertEqual(tracker.current?.primary, "北站")

        // After another 0.3 s, moving to 南站 changes current -> returns true
        XCTAssertTrue(tracker.update(worldX: dcx, worldY: dcy + 1_000 * 64, at: 10.6, world: world, railways: nil, placeNames: nil, language: .traditionalChinese))
        XCTAssertEqual(tracker.current?.primary, "南站")

        // Language change bypasses interval and distance guards
        XCTAssertTrue(tracker.shouldUpdate(worldX: dcx, worldY: dcy + 1_000 * 64, at: 10.61, language: .english, stationCount: 2))

        // Station count change bypasses interval and distance guards
        XCTAssertTrue(tracker.shouldUpdate(worldX: dcx, worldY: dcy + 1_000 * 64, at: 10.61, language: .traditionalChinese, stationCount: 3))

        // Reset clears cached state
        tracker.reset()
        XCTAssertNil(tracker.current)
        XCTAssertTrue(tracker.shouldUpdate(worldX: dcx, worldY: dcy, at: 10.61, language: .traditionalChinese, stationCount: 2))
    }
}
