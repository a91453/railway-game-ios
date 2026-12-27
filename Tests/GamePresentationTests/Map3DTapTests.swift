@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 517 續 PR 2: a tap on the 3D map selects the station under the
/// finger as a tap on the 2D map does, and its tag stands at the station.
@MainActor
final class Map3DTapTests: XCTestCase {
    private static let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
    private static let world = try! newGameLine(through: [towns[0], towns[1]])

    private func view(of station: Station) -> (camera: Map3DCamera, space: Map3DPick.Space, ground: Map3DPick.Ground) {
        let space = Map3DPick.Space(originX: Double(station.location.x) - 2_000, originY: Double(station.location.y) + 900)
        let ground = Map3DPick.ground(of: Self.world, in: space)
        let anchor = Map3DTap.anchor(of: station.id, in: Self.world, space: space, ground: ground)!
        return (Map3DCamera(target: anchor, distance: 200, heading: 0.6, viewport: (844, 390)), space, ground)
    }

    private func tap(_ session: GameSession, atX x: Float, y: Float, camera: Map3DCamera, space: Map3DPick.Space, ground: Map3DPick.Ground) -> StationID? {
        let world = session.world
        guard let hit = Map3DPick.pick(atX: x, y: y, camera: camera, space: space, bounds: world.bounds, nodes: [], ground: ground) else {
            XCTFail("no ground under (\(x), \(y))")
            return nil
        }
        return session.tapMap3D(at: hit, reach: Map3DTap.reach(at: hit.point, camera: camera))
    }

    func testTheReachIsTheTouchRadiusAtTheDepthTapped() {
        let camera = Map3DCamera(target: .zero, distance: 1_000, heading: 0, viewport: (844, 390))
        // Straight down from 1 km: 24 points of a 390-point view 35° tall.
        let expected = 2 * 1_000 * tan(35.0 / 2 * .pi / 180) / 390 * 24 * 64
        XCTAssertEqual(Double(Map3DTap.reach(at: .zero, camera: camera)), expected, accuracy: 2)
        // Farther along the view, farther reached.
        let near = Map3DCamera(target: .zero, distance: 150, heading: 0, viewport: (844, 390))
        let ahead = near.ray(throughX: 422, y: 40), behind = near.ray(throughX: 422, y: 350)
        let far = Map3DPick.ground(along: ahead, ground: { _, _ in 0 }, within: 5_000)!
        let close = Map3DPick.ground(along: behind, ground: { _, _ in 0 }, within: 5_000)!
        XCTAssertGreaterThan(Map3DTap.reach(at: far, camera: near), Map3DTap.reach(at: close, camera: near))
    }

    func testATapOnAStationSelectsItAndOneOffItLetsGo() throws {
        let session = GameSession(world: Self.world)
        let station = try XCTUnwrap(Self.world.stations.first)
        let (camera, space, ground) = view(of: station)
        let anchor = try XCTUnwrap(Map3DTap.anchor(of: station.id, in: Self.world, space: space, ground: ground))
        let seen = try XCTUnwrap(camera.screenPoint(of: anchor))
        XCTAssertEqual(seen.x, 422, accuracy: 0.5, "the camera looks at the station")
        XCTAssertEqual(tap(session, atX: seen.x + 10, y: seen.y + 6, camera: camera, space: space, ground: ground), station.id)
        XCTAssertEqual(session.selectedStationID, station.id)
        // 150 points away, on the open ground.
        XCTAssertNil(tap(session, atX: seen.x + 150, y: seen.y - 120, camera: camera, space: space, ground: ground))
        XCTAssertNil(session.selectedStationID, "the tag goes")
    }

    func testOnlyWhileLookingAtTheMap() throws {
        let session = GameSession(world: Self.world)
        let station = try XCTUnwrap(Self.world.stations.first)
        let (camera, space, ground) = view(of: station)
        let seen = try XCTUnwrap(camera.screenPoint(of: Map3DTap.anchor(of: station.id, in: Self.world, space: space, ground: ground)!))
        session.selectTool(.network)
        XCTAssertNil(tap(session, atX: seen.x, y: seen.y, camera: camera, space: space, ground: ground))
        XCTAssertNil(session.selectedStationID)
    }

    func testTheTagStandsWhereTheTrackIsDrawnAtTheStation() throws {
        let station = try XCTUnwrap(Self.world.stations.first)
        let space = Map3DPick.Space(originX: 0, originY: 0)
        let ground: Map3DPick.Ground = { _, _ in 12 }
        let anchor = try XCTUnwrap(Map3DTap.anchor(of: station.id, in: Self.world, space: space, ground: ground))
        XCTAssertEqual(anchor.y, 12 + Map3DScene.railLift)
        let back = space.worldPosition(of: anchor)
        XCTAssertEqual(back.x, Double(station.location.x), accuracy: 0.01)
        XCTAssertEqual(back.y, Double(station.location.y), accuracy: 0.01)
        XCTAssertNil(Map3DTap.anchor(of: StationID(rawValue: 9_999), in: Self.world, space: space, ground: ground))
    }
}

extension Map3DTapTests {
    func testTheTagStandsUnderTheStationAndStaysInTheView() throws {
        let viewport: (width: Float, height: Float) = (844, 390)
        // In the middle: centred, under.
        let middle = try XCTUnwrap(Map3DTap.tagOrigin(under: 422, 195, width: 160, height: 44, viewport: viewport))
        XCTAssertEqual(middle.x, 342)
        XCTAssertEqual(middle.y, 195 + Map3DTap.tagGap)
        // By the bottom: over it.
        let low = try XCTUnwrap(Map3DTap.tagOrigin(under: 422, 360, width: 160, height: 44, viewport: viewport))
        XCTAssertEqual(low.y, 360 - Map3DTap.tagGap - 44)
        // By the left, past the controls: moved in.
        let left = try XCTUnwrap(Map3DTap.tagOrigin(under: 130, 195, width: 160, height: 44, viewport: viewport,
                                                    clear: (top: 0, leading: 100, bottom: 0, trailing: 0)))
        XCTAssertEqual(left.x, 100 + Map3DTap.tagMargin)
        // Under the controls or off the view: none.
        XCTAssertNil(Map3DTap.tagOrigin(under: 60, 195, width: 160, height: 44, viewport: viewport,
                                        clear: (top: 0, leading: 100, bottom: 0, trailing: 0)))
        XCTAssertNil(Map3DTap.tagOrigin(under: 422, -30, width: 160, height: 44, viewport: viewport))
    }
}

// MARK: - Decision 1848 (UI-D): a new line from start to finish in 3D

extension Map3DTapTests {
    private static let reach: Int64 = 512

    /// A blank map, paused, with money to build.
    private func blankSession() -> GameSession {
        GameSession(world: GameWorld(
            bounds: try! WorldBounds(width: 16_384, height: 8_192),
            economy: GameEconomy(balance: Money(1_000_000), costs: testCosts), clock: GameClock(speed: .paused)
        ))
    }

    /// The ground at `point`, as a finger on the 3D map lands on it.
    private func hit(_ point: PlanPoint) -> Map3DPick.Hit {
        Map3DPick.Hit(target: .ground, point: .zero, plan: point)
    }

    /// Track along y = 2048 and a station near each end, all with the 3D
    /// map's building bar.
    private func buildTwoStations(in session: GameSession) throws -> (west: StationID, east: StationID) {
        session.chooseMap3DTool(.track)
        session.tapNetwork(at: PlanPoint(x: 1_024, y: 2_048), reach: Self.reach)
        session.tapNetwork(at: PlanPoint(x: 15_360, y: 2_048), reach: Self.reach)
        session.buildNetworkTrack()
        XCTAssertEqual(session.world.network.edges.count, 1, session.message?.text ?? "")
        session.chooseMap3DTool(.station)
        for (name, x) in [("West", Int64(3_072)), ("East", 13_312)] {
            session.tapNetwork(at: PlanPoint(x: x, y: 2_048), reach: Self.reach)
            session.stationName = name
            session.platformCars = 1
            session.addNetworkPlatform()
        }
        let west = try XCTUnwrap(session.world.stations.first { $0.name == "West" }, session.message?.text ?? "")
        let east = try XCTUnwrap(session.world.stations.first { $0.name == "East" }, session.message?.text ?? "")
        return (west.id, east.id)
    }

    private func point(of id: StationID, in session: GameSession) throws -> PlanPoint {
        try XCTUnwrap(session.world.station(id: id)).location
    }

    func testAStationTappedWhilePickingJoinsTheDraft() throws {
        let session = GameSession(world: Self.world)
        let ids = Self.world.stations.map(\.id)
        let first = try XCTUnwrap(ids.first), last = try XCTUnwrap(ids.last)
        XCTAssertNotEqual(first, last)
        // Only looking: selected, and no draft.
        session.tapMap3D(at: hit(try point(of: first, in: session)), reach: Self.reach)
        XCTAssertEqual(session.selectedStationID, first)
        XCTAssertEqual(session.lineDraft, [])

        session.startPickingLineStops()
        XCTAssertEqual(session.lineDraftSummary?.text, "Tap the line's first station")
        XCTAssertEqual(session.tapMap3D(at: hit(try point(of: first, in: session)), reach: Self.reach), first)
        XCTAssertEqual(session.lineDraft, [first])
        XCTAssertNil(session.message)

        // The same station again: refused, in the 2D map's own words.
        session.tapMap3D(at: hit(try point(of: first, in: session)), reach: Self.reach)
        XCTAssertEqual(session.lineDraft, [first])
        let flat = GameSession(world: Self.world)
        flat.startPickingLineStops()
        flat.tapMap(at: try point(of: first, in: flat), reach: Self.reach)
        flat.tapMap(at: try point(of: first, in: flat), reach: Self.reach)
        XCTAssertEqual(session.message, flat.message)
        XCTAssertEqual(session.message?.kind, .failure)

        // Beside every station: the draft stays, picking too.
        XCTAssertNil(session.tapMap3D(at: hit(PlanPoint(x: 0, y: 0)), reach: Self.reach))
        XCTAssertEqual(session.lineDraft, [first])
        XCTAssertTrue(session.isPickingLineStops)

        // A pin on the map does what the station under it does.
        XCTAssertTrue(session.pickStationOnMap3D(last))
        XCTAssertEqual(session.lineDraft, [first, last])
        XCTAssertFalse(session.pickStationOnMap3D(last))
        XCTAssertEqual(session.lineDraft, [first, last])
        XCTAssertFalse(session.pickStationOnMap3D(StationID(rawValue: 9_999)))
        let names = [first, last].compactMap { Self.world.station(id: $0)?.name }
        XCTAssertEqual(session.lineDraftNamesText, "\(names[0]) → \(names[1])")

        // Whichever tool is chosen, as on the 2D map; not in the tutorial.
        session.clearLineDraft()
        XCTAssertNil(session.lineDraftSummary)
        session.selectTool(.train)
        session.startPickingLineStops()
        session.tapMap3D(at: hit(try point(of: last, in: session)), reach: Self.reach)
        XCTAssertEqual(session.lineDraft, [last])
    }

    /// Two stations, the line, a train on it and running: with the 3D
    /// map's tools alone.
    func testALineIsOpenedFromStartToFinishIn3D() throws {
        let session = blankSession()
        XCTAssertNil(session.map3DQuickBuildTool)
        let (west, east) = try buildTwoStations(in: session)
        XCTAssertNotNil(session.lineFromBuiltTrack, "the bar offers their line")

        session.leaveMap3DTool()
        XCTAssertEqual(session.tool, .select)
        session.startPickingLineStops()
        session.tapMap3D(at: hit(try point(of: west, in: session)), reach: Self.reach)
        session.tapMap3D(at: hit(try point(of: east, in: session)), reach: Self.reach)
        XCTAssertEqual(session.lineDraftStops, [west, east])
        XCTAssertEqual(session.lineDraftSummary?.isProblem, false)
        if !session.confirmLineDraftOnMap3D() {
            XCTAssertNotNil(session.lineConfirmation, "the card, over the 3D map")
            session.createLineFromDraft()
        }
        let line = try XCTUnwrap(session.world.lines.first, session.message?.text ?? "")
        XCTAssertFalse(session.isPickingLineStops)

        if session.world.trains.isEmpty {
            session.chooseMap3DTool(.train)
            XCTAssertEqual(session.map3DQuickBuildTool, .train)
            session.purchaseTrain()
            let train = try XCTUnwrap(session.selectedTrainID, session.message?.text ?? "")
            XCTAssertEqual(session.selectedStationID, east, "the station picked last, as on the 2D map")
            session.tapMap3DTrain(at: try point(of: west, in: session), reach: Self.reach, train: nil)
            XCTAssertTrue(session.trainActionIsReady)
            session.applyTool()
            XCTAssertNotNil(session.world.train(id: train)?.position, session.message?.text ?? "")
            XCTAssertTrue(session.offersLineMenu(for: train))
            session.assignTrain(train, toLine: line.id)
            session.leaveMap3DTool()
        }
        let train = try XCTUnwrap(session.world.trains.first)
        XCTAssertEqual(session.world.assignedLine(of: train.id), line.id)
    }

    func testTheTrainToolTakesTheStationOrTheTrainTapped() throws {
        let session = blankSession()
        let (west, east) = try buildTwoStations(in: session)
        session.chooseMap3DTool(.train)
        session.purchaseTrain()
        let first = try XCTUnwrap(session.selectedTrainID)
        session.purchaseTrain()
        let second = try XCTUnwrap(session.selectedTrainID)
        XCTAssertNotEqual(first, second)
        let place = try point(of: west, in: session)
        // Right on the station: the station, a train drawn there or not.
        session.tapMap3DTrain(at: place, reach: Self.reach, train: first)
        XCTAssertEqual(session.selectedStationID, west)
        XCTAssertEqual(session.selectedTrainID, second)
        // Away from it: the train under the finger, the station kept.
        session.tapMap3DTrain(at: PlanPoint(x: place.x, y: place.y + 5_000), reach: Self.reach, train: first)
        XCTAssertEqual(session.selectedTrainID, first)
        XCTAssertEqual(session.selectedStationID, west)
        session.tapMap3DTrain(at: try point(of: east, in: session), reach: Self.reach, train: nil)
        XCTAssertEqual(session.selectedStationID, east)
        // Open ground: no station to send it to.
        session.tapMap3DTrain(at: PlanPoint(x: place.x, y: place.y + 5_000), reach: Self.reach, train: nil)
        XCTAssertNil(session.selectedStationID)
        XCTAssertFalse(session.trainActionIsReady)
    }

    func testRemovingTrackAndItsPlatformsUndoneAndRedone() throws {
        let session = blankSession()
        _ = try buildTwoStations(in: session)
        session.chooseMap3DTool(.remove)
        XCTAssertEqual(session.networkMode, .remove)
        XCTAssertNil(session.map3DRemoval)
        XCTAssertNil(session.map3DRemovalText)
        let before = session.world.network
        session.tapMap3DRemoval(at: PlanPoint(x: 8_192, y: 2_100), reach: Self.reach)
        let removal = try XCTUnwrap(session.map3DRemoval)
        guard case .track(let edge) = removal else { return XCTFail("not the track: \(removal)") }
        XCTAssertFalse(removal.isBuilding)
        XCTAssertEqual(session.map3DRemovalText, session.world.trackEdgeSummary(edge, in: .english))
        XCTAssertEqual(session.world.network, before, "picked, not taken down")
        let marks = Map3DTap.removalMarks(along: edge, in: session.world)
        XCTAssertTrue((2...24).contains(marks.count), "\(marks.count)")

        // Its platforms first, as on the 2D map: the refusal says so.
        session.confirmMap3DRemoval()
        XCTAssertEqual(session.world.network, before)
        XCTAssertEqual(session.message?.text, session.platformsBlockRemovalText(of: edge))
        XCTAssertEqual(session.map3DRemoval, removal, "still picked, its platforms' buttons beside it")

        // Open ground lets go; ✕ too.
        session.tapMap3DRemoval(at: PlanPoint(x: 8_192, y: 7_000), reach: Self.reach)
        XCTAssertNil(session.map3DRemoval)

        // A stretch without platforms goes, and comes back with Undo.
        session.chooseMap3DTool(.track)
        session.tapNetwork(at: PlanPoint(x: 1_024, y: 6_000), reach: Self.reach)
        session.tapNetwork(at: PlanPoint(x: 9_216, y: 6_000), reach: Self.reach)
        session.buildNetworkTrack()
        let edges = session.world.network.edges.count
        session.chooseMap3DTool(.remove)
        session.tapMap3DRemoval(at: PlanPoint(x: 4_096, y: 6_000), reach: Self.reach)
        session.confirmMap3DRemoval()
        XCTAssertEqual(session.world.network.edges.count, edges - 1, session.message?.text ?? "")
        XCTAssertNil(session.map3DRemoval)
        XCTAssertTrue(session.canUndo)
        session.undo()
        XCTAssertEqual(session.world.network.edges.count, edges)
        XCTAssertTrue(session.canRedo)
        session.redo()
        XCTAssertEqual(session.world.network.edges.count, edges - 1)

        // Building again on the 2D map does not open on removing.
        session.leaveMap3DTool()
        XCTAssertEqual(session.networkMode, .build)
        XCTAssertEqual(session.tool, .select)
    }

    func testRemovingABuilding() throws {
        let session = blankSession()
        let place = PlanPoint(x: 5_000, y: 5_000)
        XCTAssertTrue(session.placeBuilding(at: place), session.message?.text ?? "")
        let house = try XCTUnwrap(session.world.placedBuildings.first)
        session.chooseMap3DTool(.remove)
        // On it, and beside it within the finger's reach.
        for tap in [place, PlanPoint(x: house.maxX + 200, y: place.y)] {
            session.tapMap3DRemoval(at: tap, reach: Self.reach)
            XCTAssertEqual(session.map3DRemoval, .building(house.id))
            XCTAssertEqual(session.map3DRemoval?.isBuilding, true)
        }
        XCTAssertEqual(session.map3DRemovalText?.hasPrefix(house.kind.title(in: .english)), true)
        session.cancelMap3DRemoval()
        XCTAssertNil(session.map3DRemoval)
        session.tapMap3DRemoval(at: PlanPoint(x: house.maxX + 1_000, y: place.y), reach: Self.reach)
        XCTAssertNil(session.map3DRemoval, "out of reach")
        session.tapMap3DRemoval(at: place, reach: Self.reach)
        session.confirmMap3DRemoval()
        XCTAssertTrue(session.world.placedBuildings.isEmpty)
        XCTAssertNil(session.map3DRemoval)
        session.undo()
        XCTAssertEqual(session.world.placedBuildings.map(\.id), [house.id])
        XCTAssertNil(session.map3DRemoval, "back, not picked")
    }

    func testTheToolsOfThe3DMap() {
        let session = blankSession()
        XCTAssertNil(session.map3DQuickBuildTool)
        XCTAssertEqual(session.map3DQuickBuildTools, Map3DQuickBuildTool.main)
        XCTAssertEqual(session.map3DMoreTools, Map3DQuickBuildTool.more.filter { $0 != .expandMap }, "this game owns its whole map")
        // Decision 2303: the bar's Transit stands for the cable car.
        XCTAssertEqual(Set(Map3DQuickBuildTool.main + Map3DQuickBuildTool.more + [.cableway]), Set(Map3DQuickBuildTool.allCases))
        XCTAssertEqual(Map3DQuickBuildTool.more.map(\.identifier), ["zoning", "passingLoop", "depot", "sell", "expandMap"])
        for tool in session.map3DQuickBuildTools + [.cableway] + session.map3DMoreTools {
            session.chooseMap3DTool(tool)
            XCTAssertEqual(session.map3DQuickBuildTool, tool)
            for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
                XCTAssertFalse(tool.title(in: language).isEmpty)
            }
        }
        XCTAssertEqual(session.buildingMode, .sell)
        session.leaveMap3DTool()
        XCTAssertEqual(session.buildingMode, .build, "nor does the 2D map's building tool open on selling")
        session.chooseMap3DTool(.zoning)
        session.chooseMap3DTool(.city)
        XCTAssertEqual(session.buildingMode, .build, "the city tool builds after zoning")
        // Whatever a panel over the 3D map chooses is one of the bar's.
        for mode in BuildingToolMode.allCases {
            session.selectTool(.building)
            session.buildingMode = mode
            XCTAssertNotNil(session.map3DQuickBuildTool, "\(mode)")
        }
        for mode in NetworkToolMode.allCases {
            session.selectTool(.network)
            session.setNetworkMode(mode)
            XCTAssertNotNil(session.map3DQuickBuildTool, "\(mode)")
        }
        // Building again does not open on a tool of the More menu.
        session.chooseMap3DTool(.cableway)
        session.leaveMap3DTool()
        XCTAssertNil(session.map3DQuickBuildTool)
        XCTAssertEqual(session.networkMode, .build)
    }

    /// Decision 1859: buying land, a tap is the tile's under it whatever
    /// stands there; leaving the tool stops choosing and ends the pause.
    func testBuyingLandATapOnAStationIsTheTiles() throws {
        let session = GameSession(world: GameWorld.newGame(balance: 3_000_000_000, eventSeed: 9, buysMap: true), language: .english)
        let length = MapExpansion.tileLength
        let y = 2 * length + length / 2
        session.chooseMap3DTool(.track)
        session.tapNetwork(at: PlanPoint(x: 2 * length + 8_192, y: y), reach: Self.reach)
        session.tapNetwork(at: PlanPoint(x: 2 * length + 16_384, y: y), reach: Self.reach)
        session.buildNetworkTrack()
        session.chooseMap3DTool(.station)
        session.tapChosenTool(at: PlanPoint(x: 2 * length + 12_288, y: y), reach: Self.reach)
        session.stationName = "Middle"
        session.platformCars = 1
        session.addNetworkPlatform()
        let station = try XCTUnwrap(session.world.stations.last)
        session.leaveMap3DTool()
        session.setSpeed(.normal)

        XCTAssertTrue(session.map3DMoreTools.contains(.expandMap))
        session.chooseMap3DTool(.expandMap)
        XCTAssertEqual(session.map3DQuickBuildTool, .expandMap)
        XCTAssertTrue(session.isChoosingMapTile)
        XCTAssertTrue(session.world.clock.isPaused)
        let place = PlanPoint(x: station.location.x, y: station.location.y)
        XCTAssertTrue(session.tapChosenTool(at: session.map3DToolPlace(at: place, reach: Self.reach), reach: Self.reach))
        XCTAssertNil(session.selectedStationID, "the tap was the land's")
        XCTAssertEqual(session.message?.kind, .failure, "land owned already")
        XCTAssertTrue(session.tapChosenTool(at: PlanPoint(x: 3 * length + 100, y: y), reach: Self.reach))
        XCTAssertEqual(session.chosenMapTile, MapTile(row: 2, column: 3))
        // Another tool puts the choosing away, and so does leaving.
        session.chooseMap3DTool(.track)
        XCTAssertFalse(session.isChoosingMapTile)
        session.chooseMap3DTool(.expandMap)
        session.leaveMap3DTool()
        XCTAssertFalse(session.isChoosingMapTile)
        XCTAssertNil(session.map3DQuickBuildTool)
        XCTAssertFalse(session.world.clock.isPaused)
    }

    /// The tiles for sale, said aloud on the network overview.
    func testATileForSaleIsNamedByItsSide() throws {
        let session = GameSession(world: GameWorld.newGame(balance: 3_000_000_000, eventSeed: 9, buysMap: true), language: .english)
        session.startChoosingMapTile()
        let tiles = try XCTUnwrap(session.mapExpansionOverlay?.forSale)
        XCTAssertEqual(Set(tiles.map(session.mapTileName)), Set(["north", "west", "east", "south"].map { "\($0) · \(tiles[0].price.moneyText)" }))
        let one = WorldRegion(minX: 0, minY: 5, maxX: 10, maxY: 20)
        XCTAssertEqual(one.union(WorldRegion(minX: 4, minY: 0, maxX: 30, maxY: 8)), WorldRegion(minX: 0, minY: 0, maxX: 30, maxY: 20))
    }

    // MARK: What the app's 3D views keep to

    /// Decision 1859: no tool leaves the 3D map for the 2D one; only the
    /// tutorial's does, by its Build button or a tool of its own (decision
    /// 1866).
    func testNoToolLeavesFor2D() throws {
        let screen = try view("Map3D/Map3DPreviewScreen.swift")
        XCTAssertEqual(screen.components(separatedBy: "leaveToBuild()").count - 1, 2, "the tutorial's own tools and the function")
        // Decision 2303: the corner's button, only where there are no five
        // tools (``MapStageHUD/cornerHasBuild(canManage:isTutorial:)``).
        XCTAssertEqual(screen.components(separatedBy: "Button(action: leaveToBuild)").count - 1, 1)
        XCTAssertTrue(screen.contains("MapStageHUD.cornerHasBuild(canManage: canManage, isTutorial: session.tutorial != nil) {"))
        XCTAssertTrue(screen.contains("guard session.tutorial == nil else { return leaveToBuild() }"))
        XCTAssertFalse(try view("Map3D/Map3DOverlayViews.swift").contains("map3D.buildBar.flat"))
        let overview = try view("MiniMapView.swift")
        XCTAssertTrue(overview.contains("session.tapChosenTool(at: point, reach: 0)"))
        XCTAssertTrue(overview.contains("MapArt.drawMapExpansion("))
    }

    private func view(_ file: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views").appendingPathComponent(file), encoding: .utf8)
    }

    func testTheLinesPanelKeepsPickingAndBuildingIn3D() throws {
        let panel = try view("LinesPanel.swift")
        XCTAssertTrue(panel.contains("@Environment(\\.onMap3D) private var onMap3D"))
        XCTAssertTrue(panel.contains("if !onMap3D { session.stopPickingLineStops() }"))
        XCTAssertTrue(panel.contains("session.chooseMap3DTool(.station)"))
    }

    func testBuildAndTheNewLineStayOnThe3DMap() throws {
        let screen = try view("Map3D/Map3DPreviewScreen.swift")
        XCTAssertTrue(screen.contains("startBuild: enterQuickBuild,"), "the five tools' Build")
        XCTAssertTrue(screen.contains("Map3DLineDraftBar("))
        XCTAssertTrue(screen.contains("session.confirmLineDraftOnMap3D()"))
        let bars = try view("Map3D/Map3DOverlayViews.swift")
        for id in ["map3D.buildBar.undo", "map3D.buildBar.redo", "map3D.buildBar.remove", "map3D.buildBar.train", "map3D.buildBar.more",
                   "map3D.lineDraft.confirm", "map3D.lineDraft.cancel", "map3D.lineDraft.undo"] {
            XCTAssertEqual(bars.components(separatedBy: "\"\(id)\"").count - 1, 1, id)
        }
        XCTAssertTrue(bars.contains("session.lineDraftSummary"))
    }
}
