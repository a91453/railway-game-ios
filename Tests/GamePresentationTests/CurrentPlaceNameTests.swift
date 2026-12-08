import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1074 (CURRENT-PLACE-NAME): camera focus station, street and place
/// resolution, bilingual formatting and throttling/debouncing.
final class CurrentPlaceNameTests: XCTestCase {
    static let bundledPlaceNames: PlaceNames? = {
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

    // MARK: - Decision 1238: Coarse Granularity & O(1) Township Hint

    func testCoarseModeReturnsStationWithin350Metres() throws {
        let placeNames = try XCTUnwrap(Self.bundledPlaceNames)
        let loaded = try BundledRealData.railways()

        // Player station within 350 m takes precedence in .coarse mode too.
        var (world, frame) = try makeRealWorld()
        let minquan = RealRailways.Coordinate(latitude: 25.06270, longitude: 121.51800)
        let pos = frame.worldPosition(latitude: minquan.latitude, longitude: minquan.longitude)
        _ = try world.buildStation(
            named: "高鐵試站",
            at: PlanPoint(x: Int64(pos.x.rounded()), y: Int64(pos.y.rounded()))
        )
        let playerStation = CurrentPlaceName.resolve(
            worldX: pos.x + 200 * 64,
            worldY: pos.y,
            world: world,
            railways: nil,
            placeNames: placeNames,
            language: .traditionalChinese,
            granularity: .coarse
        )
        XCTAssertEqual(playerStation, CurrentPlaceName(primary: "高鐵試站", secondary: nil, kind: .station))

        // Real railway station within 350 m still resolves as .station in .coarse mode.
        let taipei = RealRailways.Coordinate(latitude: 25.0478, longitude: 121.5170)
        let realStation = CurrentPlaceName.resolve(
            coordinate: taipei,
            railways: loaded,
            placeNames: placeNames,
            language: .traditionalChinese,
            granularity: .coarse
        )
        XCTAssertEqual(realStation?.kind, .station)
        XCTAssertNotNil(realStation?.primary)
        XCTAssertNotNil(realStation?.secondary)
    }

    func testCoarseModeSkipsRoadAndRuralSettlementForBilingualTownship() throws {
        let placeNames = try XCTUnwrap(Self.bundledPlaceNames)

        // 1. Over a known road (民權西路): detailed returns street, coarse returns bilingual township.
        let minquan = RealRailways.Coordinate(latitude: 25.06270, longitude: 121.51800)
        let detailedRoad = CurrentPlaceName.resolve(
            coordinate: minquan,
            railways: nil,
            placeNames: placeNames,
            language: .traditionalChinese,
            granularity: .detailed
        )
        XCTAssertEqual(detailedRoad?.kind, .street)
        XCTAssertEqual(detailedRoad?.primary, "民權西路")

        let expectedMinquanTownship = try XCTUnwrap(placeNames.township(containing: minquan))
        let coarseRoadZh = CurrentPlaceName.resolve(
            coordinate: minquan,
            railways: nil,
            placeNames: placeNames,
            language: .traditionalChinese,
            granularity: .coarse
        )
        XCTAssertEqual(coarseRoadZh?.kind, .place)
        XCTAssertEqual(coarseRoadZh?.primary, expectedMinquanTownship.chinese)
        XCTAssertEqual(coarseRoadZh?.secondary, expectedMinquanTownship.english)

        let coarseRoadEn = CurrentPlaceName.resolve(
            coordinate: minquan,
            railways: nil,
            placeNames: placeNames,
            language: .english,
            granularity: .coarse
        )
        XCTAssertEqual(coarseRoadEn?.kind, .place)
        XCTAssertEqual(coarseRoadEn?.primary, expectedMinquanTownship.english ?? expectedMinquanTownship.chinese)
        if expectedMinquanTownship.english != nil {
            XCTAssertEqual(coarseRoadEn?.secondary, expectedMinquanTownship.chinese)
        }

        // 2. Over a rural hamlet (中社 Zhongshe): detailed returns hamlet, coarse returns containing township.
        let zhongshe = RealRailways.Coordinate(latitude: 23.23796, longitude: 120.32754)
        let detailedHamlet = CurrentPlaceName.resolve(
            coordinate: zhongshe,
            railways: nil,
            placeNames: placeNames,
            language: .traditionalChinese,
            granularity: .detailed
        )
        XCTAssertEqual(detailedHamlet?.kind, .place)
        XCTAssertEqual(detailedHamlet?.primary, "中社")

        let expectedZhongsheTownship = try XCTUnwrap(placeNames.township(containing: zhongshe))
        XCTAssertNotEqual(expectedZhongsheTownship.chinese, "中社")
        let coarseHamlet = CurrentPlaceName.resolve(
            coordinate: zhongshe,
            railways: nil,
            placeNames: placeNames,
            language: .traditionalChinese,
            granularity: .coarse
        )
        XCTAssertEqual(coarseHamlet?.kind, .place)
        XCTAssertEqual(coarseHamlet?.primary, expectedZhongsheTownship.chinese)
        XCTAssertEqual(coarseHamlet?.secondary, expectedZhongsheTownship.english)
    }

    func testTrackerCoarseThrottleAndImmediateGranularitySwitch() throws {
        let placeNames = try XCTUnwrap(Self.bundledPlaceNames)
        let (world, frame) = try makeRealWorld()
        let minquan = RealRailways.Coordinate(latitude: 25.06270, longitude: 121.51800)
        let start = frame.worldPosition(latitude: minquan.latitude, longitude: minquan.longitude)

        var tracker = CurrentPlaceNameTracker()

        // First coarse update succeeds immediately and resolves township (skipping street).
        XCTAssertTrue(tracker.update(
            worldX: start.x,
            worldY: start.y,
            at: 20.0,
            world: world,
            railways: nil,
            placeNames: placeNames,
            language: .traditionalChinese,
            granularity: .coarse
        ))
        let townshipName = try XCTUnwrap(placeNames.township(containing: minquan)?.chinese)
        XCTAssertEqual(tracker.current?.kind, .place)
        XCTAssertEqual(tracker.current?.primary, townshipName)

        // Coarse throttle: 0.5 s (< 1.0 s) even with 800 m movement is throttled.
        XCTAssertFalse(tracker.shouldUpdate(
            worldX: start.x + 800 * 64,
            worldY: start.y,
            at: 20.5,
            language: .traditionalChinese,
            stationCount: 0,
            granularity: .coarse
        ))

        // Coarse debounce: 1.2 s (>= 1.0 s) with only 250 m (< 500 m) is debounced.
        XCTAssertFalse(tracker.shouldUpdate(
            worldX: start.x + 250 * 64,
            worldY: start.y,
            at: 21.2,
            language: .traditionalChinese,
            stationCount: 0,
            granularity: .coarse
        ))

        // Coarse permits lookup once >= 1.0 s AND >= 500 m.
        XCTAssertTrue(tracker.shouldUpdate(
            worldX: start.x + 500 * 64,
            worldY: start.y,
            at: 21.0,
            language: .traditionalChinese,
            stationCount: 0,
            granularity: .coarse
        ))

        // Switching granularity from .coarse -> .detailed forces immediate refresh even at dt = 0.01 s, dx = 0 m.
        XCTAssertTrue(tracker.shouldUpdate(
            worldX: start.x,
            worldY: start.y,
            at: 20.01,
            language: .traditionalChinese,
            stationCount: 0,
            granularity: .detailed
        ))
        XCTAssertTrue(tracker.update(
            worldX: start.x,
            worldY: start.y,
            at: 20.01,
            world: world,
            railways: nil,
            placeNames: placeNames,
            language: .traditionalChinese,
            granularity: .detailed
        ))
        XCTAssertEqual(tracker.current?.kind, .street)
        XCTAssertEqual(tracker.current?.primary, "民權西路")

        // Detailed mode keeps tight 0.2 s / 25 m thresholds.
        XCTAssertFalse(tracker.shouldUpdate(
            worldX: start.x + 30 * 64,
            worldY: start.y,
            at: 20.1,
            language: .traditionalChinese,
            stationCount: 0,
            granularity: .detailed
        ))
        XCTAssertTrue(tracker.shouldUpdate(
            worldX: start.x + 30 * 64,
            worldY: start.y,
            at: 20.25,
            language: .traditionalChinese,
            stationCount: 0,
            granularity: .detailed
        ))

        // Switching back .detailed -> .coarse also forces immediate refresh.
        XCTAssertTrue(tracker.shouldUpdate(
            worldX: start.x,
            worldY: start.y,
            at: 20.02,
            language: .traditionalChinese,
            stationCount: 0,
            granularity: .coarse
        ))
        XCTAssertTrue(tracker.update(
            worldX: start.x,
            worldY: start.y,
            at: 20.02,
            world: world,
            railways: nil,
            placeNames: placeNames,
            language: .traditionalChinese,
            granularity: .coarse
        ))
        XCTAssertEqual(tracker.current?.kind, .place)
        XCTAssertEqual(tracker.current?.primary, townshipName)
    }

    func testTownshipHintIndexMatchesFullScanAcrossBoundaryCrossings() throws {
        let placeNames = try XCTUnwrap(Self.bundledPlaceNames)

        // Points stepping down Taiwan's west-coast corridor across multiple townships,
        // including consecutive points inside the same township (O(1) hit) and sea (nil).
        let corridor: [RealRailways.Coordinate] = [
            .init(latitude: 25.0478, longitude: 121.5170), // Taipei Zhongzheng
            .init(latitude: 25.0420, longitude: 121.5150), // Same township (O(1) hit)
            .init(latitude: 25.0143, longitude: 121.4637), // Banqiao
            .init(latitude: 25.0100, longitude: 121.4600), // Same township (O(1) hit)
            .init(latitude: 25.0128, longitude: 121.2150), // Zhongli / Taoyuan HSR
            .init(latitude: 24.8080, longitude: 121.0402), // Zhubei
            .init(latitude: 24.1118, longitude: 120.6157), // Wuri (Taichung HSR)
            .init(latitude: 23.2379, longitude: 120.3275), // Liuying
            .init(latitude: 22.6874, longitude: 120.3075), // Zuoying
            .init(latitude: 23.0000, longitude: 125.0000), // Open sea -> nil
            .init(latitude: 25.0478, longitude: 121.5170), // Back to Zhongzheng
        ]

        var hint: Int? = nil
        var distinctIndices = Set<Int>()
        for coordinate in corridor {
            let fullScan = placeNames.township(containing: coordinate)
            let hinted = placeNames.township(containing: coordinate, hintIndex: hint)
            XCTAssertEqual(hinted?.name, fullScan, "Hinted lookup must match full scan at \(coordinate)")
            if let index = hinted?.index {
                distinctIndices.insert(index)
                // Re-querying the same point with its own index must hit the exact same index.
                let repeatHit = placeNames.township(containing: coordinate, hintIndex: index)
                XCTAssertEqual(repeatHit?.index, index)
                XCTAssertEqual(repeatHit?.name, fullScan)
            }
            hint = hinted?.index
        }
        XCTAssertGreaterThanOrEqual(distinctIndices.count, 6, "Corridor should cross multiple distinct townships")

        // Out-of-bounds hints safely fall back to full scan without crashing.
        let taipei = corridor[0]
        let expected = placeNames.township(containing: taipei)
        XCTAssertEqual(placeNames.township(containing: taipei, hintIndex: -1)?.name, expected)
        XCTAssertEqual(placeNames.township(containing: taipei, hintIndex: 999_999)?.name, expected)
    }

    func testGranularitySelectionForFollowedTrainsAndVehicles() throws {
        var world = try makeBlankWorld()
        let hsrTrain = try world.purchaseTrain(named: "700T", as: .highSpeed)
        let conventionalTrain = try world.purchaseTrain(named: "EMU3000", as: .emu3000)
        let metroTrain = try world.purchaseTrain(named: "C381", as: .c381)
        let customFastTrain = try world.purchaseTrain(named: "Fast")
        try world.setTrainPerformance(customFastTrain.id, to: .highSpeed)

        // Free browsing stays detailed.
        XCTAssertEqual(CurrentPlaceName.granularity(following: nil, in: world), .detailed)

        // High-speed train type & high-speed performance use coarse even while stopped.
        XCTAssertEqual(CurrentPlaceName.granularity(following: Map3DFollow(train: hsrTrain.id, view: .cab), in: world), .coarse)
        XCTAssertEqual(CurrentPlaceName.granularity(following: Map3DFollow(train: customFastTrain.id, view: .back), in: world), .coarse)

        // Conventional train & metro stay detailed under 160 km/h, but switch to coarse at >= 160 km/h.
        XCTAssertEqual(
            CurrentPlaceName.granularity(following: Map3DFollow(train: conventionalTrain.id, view: .cab), in: world, manualDriveSpeedKMH: 130),
            .detailed
        )
        XCTAssertEqual(
            CurrentPlaceName.granularity(following: Map3DFollow(train: metroTrain.id, view: .cab), in: world, manualDriveSpeedKMH: 80),
            .detailed
        )
        XCTAssertEqual(
            CurrentPlaceName.granularity(following: Map3DFollow(train: conventionalTrain.id, view: .cab), in: world, manualDriveSpeedKMH: 160),
            .coarse
        )
        XCTAssertEqual(
            CurrentPlaceName.granularity(following: Map3DFollow(train: conventionalTrain.id, view: .cab), in: world, manualDriveSpeedKMH: 220),
            .coarse
        )

        // Real timetable high-speed systems use coarse; conventional real systems stay detailed.
        XCTAssertEqual(
            CurrentPlaceName.granularity(following: Map3DFollow(realTrain: RealTrainID(system: "thsr", line: "THSR", place: "0101"), view: .cab), in: world),
            .coarse
        )
        XCTAssertEqual(
            CurrentPlaceName.granularity(following: Map3DFollow(realTrain: RealTrainID(system: "kyushushinkansen", line: "KS", place: "1"), view: .cab), in: world),
            .coarse
        )
        XCTAssertEqual(
            CurrentPlaceName.granularity(following: Map3DFollow(realTrain: RealTrainID(system: "sanyoshinkansen", line: "SY", place: "1"), view: .cab), in: world),
            .coarse
        )
        XCTAssertEqual(
            CurrentPlaceName.granularity(following: Map3DFollow(realTrain: RealTrainID(system: "tra", line: "TRA", place: "101"), view: .cab), in: world),
            .detailed
        )
        XCTAssertEqual(
            CurrentPlaceName.granularity(following: Map3DFollow(realTrain: RealTrainID(system: "mrt", line: "BL", place: "1"), view: .cab), in: world),
            .detailed
        )

        // Buses, cable cars and ferries stay detailed.
        XCTAssertEqual(CurrentPlaceName.granularity(following: Map3DFollow(bus: BusID(route: BusRouteID(rawValue: 1), run: 0), view: .back), in: world), .detailed)
        XCTAssertEqual(CurrentPlaceName.granularity(following: Map3DFollow(cabin: CabinID(cableway: CablewayID(rawValue: 1), number: 0), view: .window), in: world), .detailed)
        XCTAssertEqual(CurrentPlaceName.granularity(following: Map3DFollow(ferry: FerryBoatID(route: FerryRouteID(rawValue: 1), number: 0), view: .back), in: world), .detailed)
    }
}
