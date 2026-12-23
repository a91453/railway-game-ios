import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class Map3DPlayableStep1Tests: XCTestCase {
    // MARK: - Map3DTrainPick

    func testTrainPickHitsHeadAndLongBodySegment() {
        let camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 200, viewport: (width: 800, height: 600))
        var head = Map3DTrains.Head(
            train: TrainID(rawValue: 7),
            point: Map3DPoint(0, 6, -40),
            forward: Map3DPoint(0, 0, -1),
            nose: Map3DPoint(0, 1, -40)
        )
        head.middle = Map3DPoint(0, 2, 0)
        head.length = 80

        guard let midScreen = camera.screenPoint(of: Map3DPoint(0, 2, 0)),
              let rearScreen = camera.screenPoint(of: Map3DPoint(0, 2, 35)) else {
            XCTFail("Expected train points to project on screen")
            return
        }

        XCTAssertEqual(Map3DTrainPick.pick(atX: midScreen.x, y: midScreen.y, heads: [head], camera: camera), TrainID(rawValue: 7))
        XCTAssertEqual(Map3DTrainPick.pick(atX: rearScreen.x + 8, y: rearScreen.y, heads: [head], camera: camera), TrainID(rawValue: 7))
        XCTAssertNil(Map3DTrainPick.pick(atX: 10, y: 10, heads: [head], camera: camera))
    }

    func testTrainPickSkipsTunnelTrainsUnlessUndergroundVisible() {
        let camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 180, viewport: (width: 800, height: 600))
        let buried = Map3DTrains.Head(
            train: TrainID(rawValue: 12),
            point: Map3DPoint(0, 4, 0),
            inTunnel: true
        )
        guard let pt = camera.screenPoint(of: buried.point) else {
            XCTFail("Expected buried point to project")
            return
        }

        XCTAssertNil(Map3DTrainPick.pick(atX: pt.x, y: pt.y, heads: [buried], camera: camera, showsUnderground: false))
        XCTAssertEqual(Map3DTrainPick.pick(atX: pt.x, y: pt.y, heads: [buried], camera: camera, showsUnderground: true), TrainID(rawValue: 12))
    }

    func testTrainPickPrefersCloserTrainOnOverlap() {
        let camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 200, viewport: (width: 800, height: 600))
        let near = Map3DTrains.Head(train: TrainID(rawValue: 1), point: Map3DPoint(0, 5, 10))
        let far = Map3DTrains.Head(train: TrainID(rawValue: 2), point: Map3DPoint(0, 5, 10) + (camera.target - camera.eye).normalized! * 15)
        guard let nearPt = camera.screenPoint(of: near.point) else {
            XCTFail("Expected near point to project")
            return
        }

        XCTAssertEqual(Map3DTrainPick.pick(atX: nearPt.x, y: nearPt.y, heads: [far, near], camera: camera), TrainID(rawValue: 1))
    }

    // MARK: - Map3DAlertProjection

    func testAlertProjectionGroupsSameStationAndFoldsOverflow() {
        let camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 260, viewport: (width: 800, height: 600))
        let s1 = StationID(rawValue: 1)
        let s2 = StationID(rawValue: 2)
        let s3 = StationID(rawValue: 3)

        let fullBubble = MapMarks.Bubble(
            alert: MapAlert(kind: .full(waiting: 300), station: s1, location: PlanPoint(x: 0, y: 0)),
            lineName: nil, trainName: nil, sight: nil, waitReason: nil
        )
        let shortBubble = MapMarks.Bubble(
            alert: MapAlert(kind: .materialsShort, station: s1, location: PlanPoint(x: 0, y: 0)),
            lineName: nil, trainName: nil, sight: nil, waitReason: nil
        )
        let noTrainBubble = MapMarks.Bubble(
            alert: MapAlert(kind: .lineWithoutTrains(LineID(rawValue: 1)), station: s2, location: PlanPoint(x: 20_000, y: 0)),
            lineName: "R1", trainName: nil, sight: nil, waitReason: nil
        )
        let farBubble = MapMarks.Bubble(
            alert: MapAlert(kind: .crowded(waiting: 90), station: s3, location: PlanPoint(x: 9_000_000, y: 0)),
            lineName: nil, trainName: nil, sight: nil, waitReason: nil
        )

        let anchors = [
            Map3DAlertProjection.Anchor(bubble: shortBubble, position: Map3DPoint(0, 26, 0)),
            Map3DAlertProjection.Anchor(bubble: fullBubble, position: Map3DPoint(0, 26, 0)),
            Map3DAlertProjection.Anchor(bubble: noTrainBubble, position: Map3DPoint(40, 26, 0)),
            Map3DAlertProjection.Anchor(bubble: farBubble, position: Map3DPoint(9000, 26, 0)),
        ]

        let layout = Map3DAlertProjection.layout(anchors: anchors, camera: camera, limit: 1)
        // Only the highest-urgency on-screen group (s1: full + materialsShort) floats on map with +1.
        XCTAssertEqual(layout.onMap.count, 1)
        XCTAssertEqual(layout.onMap[0].bubble.alert.kind, .full(waiting: 300))
        XCTAssertEqual(layout.onMap[0].more, 1)
        // Overflow includes s1's secondary alert, s2's capped on-screen alert, and s3's far alert.
        XCTAssertEqual(layout.folded.count, 3)
        XCTAssertEqual(layout.folded.first?.alert.kind, .lineWithoutTrains(LineID(rawValue: 1)))
    }

    // MARK: - Map3DFramePacing

    func testFramePacingThrottlesOnSheetOrPausedStillCamera() {
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 60, coveredBySheet: true, isPaused: false, isCameraStill: false, isFollowing: true),
            Map3DFramePacing.sheetCoveredFPS
        )
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 60, coveredBySheet: false, isPaused: true, isCameraStill: true, isFollowing: false),
            Map3DFramePacing.pausedIdleFPS
        )
        // Moving camera, unpaused sim, or following a vehicle stays at full base FPS.
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 60, coveredBySheet: false, isPaused: true, isCameraStill: false, isFollowing: false),
            60
        )
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 60, coveredBySheet: false, isPaused: false, isCameraStill: true, isFollowing: false),
            60
        )
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 60, coveredBySheet: false, isPaused: true, isCameraStill: true, isFollowing: true),
            60
        )
        // Never exceeds a low-power base cap.
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 10, coveredBySheet: true, isPaused: true, isCameraStill: true, isFollowing: false),
            10
        )
        XCTAssertTrue(Map3DFramePacing.isThrottled(base: 60, effective: 15))
        XCTAssertFalse(Map3DFramePacing.isThrottled(base: 60, effective: 60))
    }

    func testIdleCameraTrackerDetectsStillnessAndWakesOnActivity() {
        var tracker = Map3DIdleCameraTracker()
        let cam1 = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 300, viewport: (width: 800, height: 600))
        let cam2 = Map3DCamera(target: Map3DPoint(10, 0, 0), distance: 300, viewport: (width: 800, height: 600))

        XCTAssertFalse(tracker.isStill(camera: cam1, at: 10.0))
        XCTAssertFalse(tracker.isStill(camera: cam1, at: 10.5))
        XCTAssertTrue(tracker.isStill(camera: cam1, at: 11.3))

        tracker.noteActivity(at: 11.5)
        XCTAssertFalse(tracker.isStill(camera: cam1, at: 12.0))
        XCTAssertTrue(tracker.isStill(camera: cam1, at: 12.8))

        // Camera move resets stillness immediately.
        XCTAssertFalse(tracker.isStill(camera: cam2, at: 13.0))
        XCTAssertTrue(tracker.isStill(camera: cam2, at: 14.3))
    }

    /// Decision 1267: the picture easing aside for a panel wakes full FPS,
    /// and once it has landed the camera is still again after the delay.
    func testIdleCameraTrackerWakesOnFramingShiftAndRestsAfterItLands() {
        var tracker = Map3DIdleCameraTracker()
        var camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 300, viewport: (width: 800, height: 600))

        XCTAssertFalse(tracker.isStill(camera: camera, at: 10.0))
        XCTAssertTrue(tracker.isStill(camera: camera, at: 11.3))

        // A panel opens: the shift eases toward its goal frame by frame.
        let goal = CameraFramingShift(x: -0.22, y: 0)
        var time = 11.3
        for _ in 0..<5 {
            time += 0.05
            camera.framingShift = camera.framingShift.eased(toward: goal, elapsed: 0.05)
            XCTAssertFalse(tracker.isStill(camera: camera, at: time), "easing shift at \(time) must wake full FPS")
        }
        XCTAssertEqual(
            Map3DFramePacing.targetFramesPerSecond(base: 60, coveredBySheet: false, isPaused: true,
                                                   isCameraStill: tracker.isStill(camera: camera, at: time), isFollowing: false),
            60
        )

        // Landed: still again only after the idle delay.
        camera.framingShift = goal
        time += 0.05
        XCTAssertFalse(tracker.isStill(camera: camera, at: time))
        XCTAssertFalse(tracker.isStill(camera: camera, at: time + 1.0))
        XCTAssertTrue(tracker.isStill(camera: camera, at: time + Map3DFramePacing.idleDelaySeconds + 0.05))

        // A change below the threshold is not motion.
        camera.framingShift = CameraFramingShift(x: goal.x + 5e-5, y: goal.y)
        XCTAssertTrue(tracker.isStill(camera: camera, at: time + 1.5))

        // Closing the panel moves it back toward the middle: awake again.
        camera.framingShift = camera.framingShift.eased(toward: .none, elapsed: 0.05)
        XCTAssertFalse(tracker.isStill(camera: camera, at: time + 2.0))
        XCTAssertTrue(tracker.isStill(camera: camera, at: time + 2.0 + Map3DFramePacing.idleDelaySeconds + 0.05))
    }

    /// Decision 1866: every game starts in 3D, a blank map and one with no
    /// line yet too; the tutorial, the setting off, quality Off and an
    /// automated run stay in 2D.
    @MainActor
    func testEveryGameButTheTutorialStartsIn3D() throws {
        XCTAssertTrue(Map3DPlayableSettings.defaultStartIn3D)
        func stage(_ world: GameWorld, prefers3D: Bool = Map3DPlayableSettings.defaultStartIn3D,
                   quality: Map3DQuality = .automatic, isAutomatedTest: Bool = false) -> MapStage {
            GameSession(world: world).mapStage(prefers3D: prefers3D, quality: quality, isAutomatedTest: isAutomatedTest)
        }
        let taipei = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170))
        let newReal = GameWorld.newGame(anchor: taipei), newBlank = GameWorld.newGame()
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let withLine = try newGameLine(through: [towns[0], towns[1]])
        XCTAssertTrue(newReal.lines.isEmpty && newBlank.lines.isEmpty)
        XCTAssertFalse(withLine.lines.isEmpty)
        XCTAssertEqual(stage(newReal), .scene3D, "a real-world map with no line yet")
        XCTAssertEqual(stage(newBlank), .scene3D, "a blank map with no line yet")
        XCTAssertEqual(stage(withLine), .scene3D, "a blank map with a line")
        for world in [newReal, newBlank, withLine] {
            XCTAssertEqual(stage(world, prefers3D: false), .flat(.playerPrefers2D))
            XCTAssertEqual(stage(world, quality: .off), .flat(.quality3DOff))
            XCTAssertEqual(stage(world, isAutomatedTest: true), .flat(.automatedTest))
        }
        XCTAssertEqual(stage(GameWorld.newGame(lesson: Lesson.all[0])), .flat(.tutorial))
        XCTAssertEqual(stage(GameWorld.newGame(lesson: try XCTUnwrap(Lesson.all.last))), .flat(.tutorial))
    }

    /// Decision 1866: a new game with no line opens over land it owns, near
    /// enough to see a town: a map bought tile by tile, its one tile.
    func testANewGameWithNoLinesOpensOverItsOneTile() throws {
        for world in [GameWorld.newGame(buysMap: true), GameWorld.newGame()] {
            XCTAssertTrue(world.lines.isEmpty && world.stations.isEmpty && world.network.edges.isEmpty)
            let plan = Map3DPlayableSettings.openingPlan(for: world)
            // Where the 2D map would open.
            let flat = try XCTUnwrap(WorldRegion.opening(in: world))
            XCTAssertEqual(plan.x, (flat.minX + flat.maxX) / 2, accuracy: 1)
            XCTAssertEqual(plan.y, (flat.minY + flat.maxY) / 2, accuracy: 1)
            let land = WorldRegion.owned(in: world) ?? WorldRegion(bounds: world.bounds)
            XCTAssertTrue((land.minX...land.maxX).contains(plan.x) && (land.minY...land.maxY).contains(plan.y), "over the player's own land")
            let scene = Map3DScene(world: world, focus: (x: plan.x, y: plan.y))
            let metre = Double(WorldCoordinate.unitsPerMetre)
            let span = Float(max(scene.region.maxX - scene.region.minX, scene.region.maxY - scene.region.minY) / metre)
            for height in [844.0, 390, 1_366] {
                let distance = Map3DHandoff.openingDistance(of: plan, sceneSpan: span, viewportHeight: height)
                XCTAssertTrue((Map3DCamera.nearest...Map3DCamera.farthest).contains(distance))
                XCTAssertLessThan(distance, 6_000, "a town, not a speck")
            }
        }
        XCTAssertEqual(GameWorld.newGame(buysMap: true).mapExpansion?.owned.count, 1, "one tile owned")
    }

    func testIn3DGestureHintShowsOnceOnFirstPlayableVisitAndHidesAfterSeen() {
        XCTAssertEqual(Map3DPlayableSettings.hasSeenGestureHintKey, "map3D.hasSeenGestureHint")
        XCTAssertEqual(Map3DPlayableSettings.gestureHintAutoDismissSeconds, 8)

        // First visit to playable in-game 3D shows the gesture hint above the dock.
        XCTAssertTrue(Map3DPlayableSettings.shouldShowIn3DGestureHint(
            canManageIn3D: true,
            hasSeenGestureHint: false
        ))
        // Once seen (after first camera gesture, tap dismiss, or 8s timeout), stays hidden.
        XCTAssertFalse(Map3DPlayableSettings.shouldShowIn3DGestureHint(
            canManageIn3D: true,
            hasSeenGestureHint: true
        ))
        // Settings preview (`canManageIn3D == false`) uses the non-dock branch instead.
        XCTAssertFalse(Map3DPlayableSettings.shouldShowIn3DGestureHint(
            canManageIn3D: false,
            hasSeenGestureHint: false
        ))
        // Suppressed during clean screenshots, tutorials, quick build, follow/drive, or tour.
        XCTAssertFalse(Map3DPlayableSettings.shouldShowIn3DGestureHint(
            canManageIn3D: true, hasSeenGestureHint: false, screenshotClean: true
        ))
        XCTAssertFalse(Map3DPlayableSettings.shouldShowIn3DGestureHint(
            canManageIn3D: true, hasSeenGestureHint: false, hasTutorial: true
        ))
        XCTAssertFalse(Map3DPlayableSettings.shouldShowIn3DGestureHint(
            canManageIn3D: true, hasSeenGestureHint: false, isQuickBuilding: true
        ))
        XCTAssertFalse(Map3DPlayableSettings.shouldShowIn3DGestureHint(
            canManageIn3D: true, hasSeenGestureHint: false, isDrivingOrFollowing: true
        ))
        XCTAssertFalse(Map3DPlayableSettings.shouldShowIn3DGestureHint(
            canManageIn3D: true, hasSeenGestureHint: false, hasDiscoveryTour: true
        ))
    }

    @MainActor
    func testIsRealWorldMapDistinguishesRealWorldFromBlankAndLessons() throws {
        XCTAssertFalse(Map3DPlayableSettings.isRealWorldMap(GameWorld.newGame()))
        XCTAssertFalse(Map3DPlayableSettings.isRealWorldMap(GameWorld.newGame(lesson: Lesson.all[0])))
        XCTAssertTrue(Map3DPlayableSettings.isRealWorldMap(GameWorld.newWholeTaiwanGame()))

        let taipei = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170))
        let expansion = try XCTUnwrap(RealWorldExpansion(around: taipei))
        XCTAssertTrue(Map3DPlayableSettings.isRealWorldMap(
            GameWorld.newRealWorldExpansionGame(expansion, ridersStep: 10_000)
        ))

        let overseasAnchors = [
            try XCTUnwrap(GeoAnchor(latitudeDegrees: 22.3049, longitudeDegrees: 114.1615)), // Hong Kong
            try XCTUnwrap(GeoAnchor(latitudeDegrees: 33.5902, longitudeDegrees: 130.4207)), // Fukuoka / Kyushu
            try XCTUnwrap(GeoAnchor(latitudeDegrees: 66.5039, longitudeDegrees: 25.7294)),  // Rovaniemi
        ]
        for anchor in overseasAnchors {
            XCTAssertTrue(Map3DPlayableSettings.isRealWorldMap(GameWorld.newGame(anchor: anchor)))
        }
    }

    func testOpeningPlanFocusesOwnedStartCityStationOrAnchor() throws {
        let metre = Double(WorldCoordinate.unitsPerMetre)

        // New Taiwan tile-expansion map focuses on the player's picked city (owned tiles),
        // not the geometric center of all of Taiwan.
        let taipei = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170))
        let expansion = try XCTUnwrap(RealWorldExpansion(around: taipei))
        let taipeiWorld = GameWorld.newRealWorldExpansionGame(expansion, ridersStep: 10_000)
        let taipeiPlan = Map3DPlayableSettings.openingPlan(for: taipeiWorld)
        let picked = expansion.frame.worldPosition(latitude: taipei.latitudeDegrees, longitude: taipei.longitudeDegrees)
        XCTAssertEqual(taipeiPlan.x, picked.x, accuracy: 2 * metre)
        XCTAssertEqual(taipeiPlan.y, picked.y, accuracy: 2 * metre)
        XCTAssertGreaterThan(abs(taipeiPlan.y - Double(taipeiWorld.bounds.height) / 2), 50_000 * metre)

        // A real-world map with built stations focuses on the selected station, else first station.
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let builtWorld = try newGameLine(through: [towns[0], towns[1]], in: .newGame(anchor: taipei))
        guard builtWorld.stations.count >= 2 else {
            XCTFail("Expected two stations in built real-world game")
            return
        }
        let firstStationPlan = Map3DPlayableSettings.openingPlan(for: builtWorld)
        XCTAssertEqual(firstStationPlan.x, Double(builtWorld.stations[0].location.x), accuracy: 1)
        XCTAssertEqual(firstStationPlan.y, Double(builtWorld.stations[0].location.y), accuracy: 1)

        let selectedPlan = Map3DPlayableSettings.openingPlan(for: builtWorld, station: builtWorld.stations[1].id)
        XCTAssertEqual(selectedPlan.x, Double(builtWorld.stations[1].location.x), accuracy: 1)
        XCTAssertEqual(selectedPlan.y, Double(builtWorld.stations[1].location.y), accuracy: 1)

        // Single-extent real-world map with nothing built yet focuses on its geographic center.
        let rovaniemi = try XCTUnwrap(GeoAnchor(latitudeDegrees: 66.5039, longitudeDegrees: 25.7294))
        let rovaniemiWorld = GameWorld.newGame(anchor: rovaniemi)
        let rovaniemiPlan = Map3DPlayableSettings.openingPlan(for: rovaniemiWorld)
        XCTAssertEqual(rovaniemiPlan.x, Double(rovaniemiWorld.bounds.width) / 2, accuracy: 1)
        XCTAssertEqual(rovaniemiPlan.y, Double(rovaniemiWorld.bounds.height) / 2, accuracy: 1)
    }

    func testAlertProjectionRespectsAsymmetricLandscapeSafeAreas() {
        let camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 260, viewport: (width: 852, height: 393))
        let bubble = MapMarks.Bubble(
            alert: MapAlert(kind: .full(waiting: 120), station: StationID(rawValue: 1), location: PlanPoint(x: 0, y: 0)),
            lineName: nil, trainName: nil, sight: nil, waitReason: nil
        )
        let anchor = Map3DAlertProjection.Anchor(bubble: bubble, position: Map3DPoint(-40, 26, 0))
        guard let pt = camera.screenPoint(of: anchor.position), pt.x > 20, pt.x < 832 else {
            XCTFail("Expected test anchor inside landscape viewport")
            return
        }
        // When clearLeading exceeds the projected x (landscape Dynamic Island on left), bubble folds.
        let clipped = Map3DAlertProjection.layout(
            anchors: [anchor],
            camera: camera,
            clearTop: 10,
            clearBottom: 10,
            clearLeading: pt.x + 10,
            clearTrailing: 10
        )
        XCTAssertTrue(clipped.onMap.isEmpty, "Bubble inside landscape Dynamic Island inset should fold instead of overlapping")
        XCTAssertEqual(clipped.folded.count, 1)

        // When clearLeading is smaller than projected x, bubble stays visible on map.
        let visible = Map3DAlertProjection.layout(
            anchors: [anchor],
            camera: camera,
            clearTop: 10,
            clearBottom: 10,
            clearLeading: max(0, pt.x - 10),
            clearTrailing: 10
        )
        XCTAssertEqual(visible.onMap.count, 1)
        XCTAssertTrue(visible.folded.isEmpty)
    }

    func testPlatformTapMatchesStationAlongPlatformPolyline() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let world = try newGameLine(through: [towns[0], towns[1]])
        guard let platform = world.network.platforms.first,
              let points = world.trackGeometry(of: platform.edge)?.points,
              let endPoint = points.last else {
            XCTFail("Expected at least one platform with geometry")
            return
        }
        let tapped = PlanPoint(x: endPoint.x + 5 * WorldCoordinate.unitsPerMetre, y: endPoint.y)
        XCTAssertEqual(
            Map3DTap.stationOnPlatform(near: tapped, in: world, within: 10 * WorldCoordinate.unitsPerMetre),
            platform.station
        )
        let farAway = PlanPoint(x: endPoint.x + 5_000 * WorldCoordinate.unitsPerMetre, y: endPoint.y + 5_000 * WorldCoordinate.unitsPerMetre)
        XCTAssertNil(Map3DTap.stationOnPlatform(near: farAway, in: world, within: 10 * WorldCoordinate.unitsPerMetre))
    }

    func testBusStopTapInspectsPlayerBusRouteStop() throws {
        let cell = Land.cellLength
        var world = GameWorld(
            bounds: try WorldBounds(width: 32 * cell, height: 16 * cell),
            economy: GameEconomy(balance: 100_000_000, costs: testCosts)
        )
        world.enableRoads()
        world.setUnlimitedFunds(true)
        let stopA = CellPosition(row: 6, column: 6)
        let stopB = CellPosition(row: 6, column: 8)
        try world.setRoads([stopA, CellPosition(row: 6, column: 7), stopB], in: [LandBlock(row: 0, column: 0)])
        try world.createBusRoute(
            to: nil,
            stops: [stopA, stopB],
            legMetres: [128],
            service: .every(minutes: 10),
            buses: 2
        )
        guard let route = world.busRoutes.first else {
            XCTFail("Expected city bus route")
            return
        }
        let scene = Map3DScene(world: world, focus: (x: Double(stopA.middle.x), y: Double(stopA.middle.y)))
        let space = Map3DPick.Space(scene: scene)
        let scenePt = space.point(WorldCoordinate(x: stopA.middle.x, y: stopA.middle.y))
        let hit = Map3DPick.Hit(target: .ground, point: scenePt, plan: stopA.middle)
        let card = try XCTUnwrap(Map3DBuildingInspector.inspectBusStop(at: hit, in: world, scene: scene, language: .traditionalChinese))
        XCTAssertEqual(card.category, .transport)
        XCTAssertEqual(card.busRouteID, route.id)
        XCTAssertEqual(card.categoryLabel, "公車站牌")
    }

    func testBusStopProjectionShowsNamesCloseAndDeduplicatesOverlap() throws {
        let cell = Land.cellLength
        var world = GameWorld(
            bounds: try WorldBounds(width: 32 * cell, height: 16 * cell),
            economy: GameEconomy(balance: 100_000_000, costs: testCosts)
        )
        world.enableRoads()
        world.setUnlimitedFunds(true)
        let stopA = CellPosition(row: 6, column: 6)
        let stopB = CellPosition(row: 6, column: 9)
        try world.setRoads(
            [stopA, CellPosition(row: 6, column: 7), CellPosition(row: 6, column: 8), stopB],
            in: [LandBlock(row: 0, column: 0)]
        )
        try world.createBusRoute(to: nil, stops: [stopA, stopB], legMetres: [192], service: .every(minutes: 10), buses: 1)
        let scene = Map3DScene(world: world, focus: (x: Double(stopA.middle.x), y: Double(stopA.middle.y)))
        let space = Map3DPick.Space(scene: scene)
        let ground = Map3DPick.ground(of: scene, world: world)
        let anchors = Map3DBusStopProjection.anchors(in: world, space: space, ground: ground, language: .traditionalChinese)
        XCTAssertEqual(anchors.count, 2)

        let closeCam = Map3DCamera(target: anchors[0].position, distance: 300, heading: 0, viewport: (800, 400))
        let closePlaced = Map3DBusStopProjection.layout(anchors: anchors, camera: closeCam)
        XCTAssertFalse(closePlaced.isEmpty)
        XCTAssertTrue(closePlaced.allSatisfy(\.named), "Bus stops closer than namedWithinMetres should show names")

        let mediumCam = Map3DCamera(target: anchors[0].position, distance: 1_200, heading: 0, viewport: (800, 400))
        let mediumPlaced = Map3DBusStopProjection.layout(anchors: anchors, camera: mediumCam)
        XCTAssertFalse(mediumPlaced.isEmpty)
        XCTAssertTrue(mediumPlaced.allSatisfy { !$0.named }, "Bus stops at medium range should show compact icons")

        let farCam = Map3DCamera(target: anchors[0].position, distance: 4_000, heading: 0, viewport: (800, 400))
        let farPlaced = Map3DBusStopProjection.layout(anchors: anchors, camera: farCam)
        XCTAssertTrue(farPlaced.isEmpty, "Bus stops beyond maxDistanceMetres should cull cleanly")

        // Duplicate anchors at the exact same spot should collapse to one pin.
        let duplicatePlaced = Map3DBusStopProjection.layout(anchors: [anchors[0], anchors[0]], camera: closeCam)
        XCTAssertEqual(duplicatePlaced.count, 1)
    }
}
