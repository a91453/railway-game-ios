import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1859 (UI-D2): what each tool of the 3D map's More menu shows
/// over the ground before it is confirmed, and what its banner says.
@MainActor
final class Map3DToolPreviewTests: XCTestCase {
    private static let cell = Land.cellLength
    private static let space = Map3DPick.Space(originX: 0, originY: 0)
    private static let hill: Map3DPick.Ground = { x, _ in x / 50 }

    /// A straight single track along y = 8192 from x = 1024 to 31744.
    private func trackWorld(balance: Money = 100_000_000) throws -> GameWorld {
        var world = try makeWorld(width: 65_536, height: 16_384, balance: balance, speed: .paused)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 31_744, y: 8_192))
        try world.buildTrackEdge(from: a, to: b)
        return world
    }

    private func mesh(_ session: GameSession) throws -> Map3DBuildPreview.Mesh {
        Map3DBuildPreview.toolPreview(try XCTUnwrap(session.map3DToolPreview), space: Self.space, ground: Self.hill)
    }

    private func assertDraws(_ mesh: Map3DBuildPreview.Mesh, _ note: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(mesh.visibleTriangles.isEmpty, note, file: file, line: line)
        XCTAssertFalse(mesh.occludedTriangles.isEmpty, note, file: file, line: line)
        XCTAssertEqual(mesh.visibleTriangles.count % 3, 0, note, file: file, line: line)
        XCTAssertEqual(mesh.visibleLines.count % 2, 0, note, file: file, line: line)
        for vertex in mesh.visibleTriangles + mesh.visibleLines {
            XCTAssertTrue(vertex.position.x.isFinite && vertex.position.y.isFinite && vertex.position.z.isFinite, note, file: file, line: line)
        }
    }

    func testAToolWithNothingPickedDrawsNothing() throws {
        let session = GameSession(world: try trackWorld())
        XCTAssertNil(session.map3DToolPreview)
        for tool in Map3DQuickBuildTool.allCases {
            session.chooseMap3DTool(tool)
            XCTAssertNil(session.map3DToolPreview, tool.identifier)
        }
    }

    func testAPassingLoop() throws {
        let session = GameSession(world: try trackWorld(), language: .english)
        session.chooseMap3DTool(.passingLoop)
        XCTAssertEqual(session.map3DToolDraft?.isBegun, false)
        XCTAssertEqual(session.map3DToolDraft?.text, session.networkDraftText())
        session.tapChosenTool(at: PlanPoint(x: 16_384, y: 8_192), reach: 64)
        let loop = try XCTUnwrap(session.networkLoopPreview)
        XCTAssertNil(loop.problem, loop.problem ?? "")
        let preview = try XCTUnwrap(session.map3DToolPreview)
        XCTAssertEqual(preview.ribbons, [.init(points: loop.points, course: .track, width: Map3DBuildPreview.singleTrackWidth, tone: .valid)])
        XCTAssertEqual(preview.beacons.map(\.point), [loop.points.first, loop.points.last])
        assertDraws(try mesh(session))
        // The other side of the track draws another loop.
        session.networkLoopSide = session.networkLoopSide == .left ? .right : .left
        XCTAssertNotEqual(session.map3DToolPreview, preview)
        let draft = try XCTUnwrap(session.map3DToolDraft)
        XCTAssertTrue(draft.isBegun && draft.canConfirm && !draft.isProblem && !draft.canStepBack)
        XCTAssertEqual(draft.price, session.networkLoopPreview?.cost)

        session.cancelMap3DTool()
        XCTAssertNil(session.map3DToolPreview)
        XCTAssertEqual(session.map3DQuickBuildTool, .passingLoop, "the tool stays")
        session.tapChosenTool(at: PlanPoint(x: 16_384, y: 8_192), reach: 64)
        let edges = session.world.network.edges.count
        session.confirmMap3DTool()
        XCTAssertGreaterThan(session.world.network.edges.count, edges, session.message?.text ?? "")
        XCTAssertNil(session.map3DToolPreview, "built")
    }

    func testADepot() throws {
        let session = GameSession(world: try trackWorld(), language: .english)
        session.chooseMap3DTool(.depot)
        session.tapChosenTool(at: PlanPoint(x: 31_744, y: 8_192), reach: 64)
        let yard = try XCTUnwrap(session.networkDepotPreview)
        XCTAssertNil(yard.problem, yard.problem ?? "")
        let preview = try XCTUnwrap(session.map3DToolPreview)
        XCTAssertEqual(preview.ribbons.map(\.points), yard.tracks)
        XCTAssertEqual(preview.beacons.count, 1)
        XCTAssertTrue(preview.ribbons.allSatisfy { $0.tone == .valid })
        assertDraws(try mesh(session))
        session.networkDepotSidings += 1
        XCTAssertNotEqual(session.map3DToolPreview, preview, "a siding more")
        session.confirmMap3DTool()
        XCTAssertTrue(session.world.stations.contains(where: \.isDepot), session.message?.text ?? "")
        XCTAssertNil(session.map3DToolPreview)
    }

    /// A tool that cannot build where it was tapped says so in red.
    func testWhatCannotBeBuiltIsRed() throws {
        let session = GameSession(world: try trackWorld(balance: 10_000_000_000), language: .english)
        session.chooseMap3DTool(.cableway)
        session.cablewayPlacesAngle = true
        for column in [4, 12] {
            session.tapChosenTool(at: PlanPoint(x: Int64(column) * Self.cell + 100, y: 2_000), reach: 0)
        }
        XCTAssertNotNil(session.cablewayPreview?.problem)
        let invalid = try XCTUnwrap(session.map3DToolPreview)
        XCTAssertEqual(Set(invalid.ribbons.map(\.tone) + invalid.beacons.map(\.tone)), [.invalid])
        XCTAssertEqual(session.map3DToolDraft?.isProblem, true)
        XCTAssertEqual(session.map3DToolDraft?.canConfirm, false)
        let red = try mesh(session)

        session.stepBackMap3DTool()
        session.cablewayPlacesAngle = false
        session.tapChosenTool(at: PlanPoint(x: 12 * Self.cell + 100, y: 2_000), reach: 0)
        XCTAssertNil(session.cablewayPreview?.problem)
        let green = try mesh(session)
        XCTAssertEqual(green.visibleTriangles.map(\.position), red.visibleTriangles.map(\.position))
        XCTAssertNotEqual(green.visibleTriangles.map(\.color), red.visibleTriangles.map(\.color))
    }

    /// The rope is straight between its stops where the ground lets it, and
    /// never in the ground.
    func testACableCar() throws {
        let session = GameSession(world: try trackWorld(balance: 10_000_000_000), language: .english)
        session.chooseMap3DTool(.cableway)
        session.tapChosenTool(at: PlanPoint(x: 4 * Self.cell + 100, y: 2_000), reach: 0)
        XCTAssertEqual(session.map3DToolPreview?.ribbons, [])
        XCTAssertEqual(session.map3DToolPreview?.beacons.map(\.tone), [.valid], "a start is no mistake")
        session.tapChosenTool(at: PlanPoint(x: 14 * Self.cell + 100, y: 2_000), reach: 0)
        assertDraws(try mesh(session))
        let preview = try XCTUnwrap(session.map3DToolPreview)
        let peak: Map3DPick.Ground = { x, _ in max(0, 60 - abs(x - 600)) }
        let over = Map3DBuildPreview.toolPreview(.init(ribbons: preview.ribbons), space: Self.space, ground: peak)
        for vertex in over.visibleTriangles {
            XCTAssertGreaterThanOrEqual(vertex.position.y, peak(vertex.position.x, 0) + Map3DBuildPreview.ropeClearance - 0.01)
        }
        XCTAssertTrue(over.visibleTriangles.contains { $0.position.y > 60 }, "over the hill")
        session.confirmMap3DTool()
        XCTAssertEqual(session.world.cableways.count, 1, session.message?.text ?? "")
        XCTAssertNil(session.map3DToolPreview)
    }

    // MARK: - Buses and ferries

    /// Station A at cell (8, 5) on a road along row 8, and a lone road at
    /// (2, 40) that joins nothing.
    private func roadWorld() throws -> GameWorld {
        var world = GameWorld(bounds: try WorldBounds(width: 64 * Self.cell, height: 16 * Self.cell), economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        _ = try world.buildStation(named: "A", at: Self.middle(8, 5))
        world.setEconomyMode(.management)
        try world.setLand([LandCell(row: 8, column: 5, use: .residential, residents: 1_000, jobs: 0),
                           LandCell(row: 8, column: 26, use: .residential, residents: 200, jobs: 0)])
        world.setLandDemand(true)
        world.enableRoads()
        try world.setRoads((5...30).map { CellPosition(row: 8, column: $0) } + (40...42).map { CellPosition(row: 2, column: $0) },
                           in: (0...2).map { LandBlock(row: 0, column: $0) })
        return world
    }

    private static func middle(_ row: Int, _ column: Int) -> PlanPoint { CellPosition(row: row, column: column).middle }

    /// The station's own button opens the tool, its stops are put down, the
    /// route opens, and the tool never leaves the 3D map.
    func testABusRouteFromAStation() throws {
        let session = GameSession(world: try roadWorld(), language: .english)
        let station = try XCTUnwrap(session.world.stations.first)
        session.startBusRoute(from: station.id)
        XCTAssertEqual(session.map3DQuickBuildTool, .bus)
        XCTAssertEqual(session.map3DToolPreview?.beacons.map(\.tone), [.valid])
        XCTAssertEqual(session.map3DToolDraft?.text, session.busHintText)
        XCTAssertEqual(session.map3DToolDraft?.isBegun, true)
        session.tapChosenTool(at: Self.middle(8, 26), reach: Self.cell)
        let preview = try XCTUnwrap(session.map3DToolPreview)
        XCTAssertEqual(preview.beacons.count, 2)
        XCTAssertEqual(preview.ribbons.count, 1)
        assertDraws(try mesh(session))
        let draft = try XCTUnwrap(session.map3DToolDraft)
        XCTAssertTrue(draft.canConfirm && draft.canStepBack && !draft.isProblem)
        XCTAssertTrue(draft.text.hasPrefix("1 stop"), draft.text)
        session.confirmMap3DTool()
        XCTAssertEqual(session.world.busRoutes.count, 1, session.message?.text ?? "")
        XCTAssertNil(session.map3DToolPreview, "opened")
        XCTAssertEqual(session.map3DQuickBuildTool, .bus)

        // Move Stops, from the station's card.
        session.selectTool(.select)
        session.editBusRoute(try XCTUnwrap(session.world.busRoutes.first?.id))
        XCTAssertEqual(session.map3DQuickBuildTool, .bus)
        XCTAssertEqual(session.map3DToolPreview?.beacons.count, 2)
        XCTAssertEqual(session.map3DToolDraft?.confirmTitle, "Save Bus Route")
        XCTAssertEqual(session.map3DToolDraft?.isProblem, false, "as it is: nothing wrong")
        session.cancelMap3DTool()
        XCTAssertNil(session.map3DToolPreview)
        XCTAssertEqual(session.world.busRoutes.count, 1)
    }

    /// A stop no road joins to the station: red, with the gap.
    func testABusRouteWithAGapIsRed() throws {
        let session = GameSession(world: try roadWorld(), language: .english)
        session.chooseMap3DTool(.bus)
        session.tapChosenTool(at: Self.middle(8, 5), reach: Self.cell)
        session.tapChosenTool(at: Self.middle(2, 41), reach: Self.cell)
        XCTAssertNotNil(session.busPreview?.problem)
        let preview = try XCTUnwrap(session.map3DToolPreview)
        XCTAssertEqual(Set(preview.ribbons.map(\.tone) + preview.beacons.map(\.tone)), [.invalid])
        assertDraws(try mesh(session))
        XCTAssertEqual(session.map3DToolDraft?.isProblem, true)
        session.stepBackMap3DTool()
        XCTAssertEqual(session.map3DToolPreview?.beacons.map(\.tone), [.valid], "the stop taken back")
    }

    /// The first tap of the bus tool takes a station's platforms, drawn far
    /// longer than its mark, for the station; then taps are the road's.
    func testTheFirstBusTapFindsAStationAlongItsPlatforms() throws {
        var world = try trackWorld()
        let edge = try XCTUnwrap(world.network.edges.first?.id)
        let station = try world.buildStation(named: "A", at: PlanPoint(x: 16_384, y: 8_192))
        try world.addTrackPlatform(station.id, on: edge, from: 8_000, to: 16_000)
        let session = GameSession(world: world)
        let along = PlanPoint(x: 1_024 + 9_000, y: 8_192)
        session.chooseMap3DTool(.bus)
        XCTAssertEqual(session.map3DToolPlace(at: along, reach: 64), station.location)
        XCTAssertEqual(session.map3DToolPlace(at: PlanPoint(x: 1_024, y: 2_000), reach: 64), PlanPoint(x: 1_024, y: 2_000))
        session.startBusRoute(from: station.id)
        XCTAssertEqual(session.map3DToolPlace(at: along, reach: 64), along)
    }

    func testAFerry() throws {
        var world = try makeWorld(width: 64 * Self.cell, height: 16 * Self.cell, balance: Money(10_000_000_000))
        world.setEconomyMode(.management)
        try world.setWater((4...5).flatMap { row in (0..<64).map { CellPosition(row: row, column: $0) } })
        let session = GameSession(world: world, language: .english)
        session.chooseMap3DTool(.bus)
        let square = Map3DToolBackdrop.square(at: Self.middle(5, 10))
        XCTAssertNil(session.map3DToolBackdropKey(round: square), "no shore marked for buses")
        session.setBusMode(.ferries)
        // The shore a pier can stand on is marked, round where the camera looks.
        let key = try XCTUnwrap(session.map3DToolBackdropKey(round: square))
        let shore = session.map3DToolBackdrop(key)
        XCTAssertEqual(Set(shore.areas.map { $0.rect.minY / Self.cell }), [3, 6])
        XCTAssertTrue(shore.areas.allSatisfy { !$0.isDraft && $0.rect.maxX <= Int64(key.columns.upperBound) * Self.cell })
        let marked = Map3DBuildPreview.toolPreview(shore, space: Self.space, ground: Self.hill)
        XCTAssertFalse(marked.visibleTriangles.isEmpty)
        XCTAssertTrue(marked.occludedTriangles.isEmpty, "not through buildings")
        XCTAssertTrue(session.map3DToolBackdrop(try XCTUnwrap(session.map3DToolBackdropKey(round: CellPosition(row: 90, column: 90)))).isEmpty)

        session.tapChosenTool(at: Self.middle(6, 6), reach: 0)
        XCTAssertEqual(session.map3DToolPreview?.beacons.map(\.tone), [.valid])
        session.tapChosenTool(at: Self.middle(6, 26), reach: 0)
        XCTAssertEqual(session.map3DToolPreview?.ribbons.map(\.tone), [.valid])
        assertDraws(try mesh(session))
        XCTAssertEqual(session.map3DToolDraft?.text, "2 piers · 1,280 m · 6 min across")
        session.confirmMap3DTool()
        XCTAssertEqual(session.world.ferryRoutes.count, 1, session.message?.text ?? "")
        XCTAssertNil(session.map3DToolPreview)
    }

    // MARK: - Drawing: zones and roads

    func testAStrokeKeepsWhereItBegan() throws {
        let a = PlanPoint(x: 1, y: 1), b = PlanPoint(x: 9, y: 9), c = PlanPoint(x: 20, y: 9)
        var stroke = Map3DDrawStroke()
        XCTAssertNil(stroke.move(to: b), "no finger down")
        stroke.begin(at: a)
        XCTAssertTrue(stroke.isDrawing)
        var span = try XCTUnwrap(stroke.move(to: b))
        XCTAssertEqual([span.from, span.to], [a, b])
        span = try XCTUnwrap(stroke.move(to: nil))
        XCTAssertEqual([span.from, span.to], [a, b], "over the sky: where it last was")
        span = try XCTUnwrap(stroke.end(at: c))
        XCTAssertEqual([span.from, span.to], [a, c])
        XCTAssertFalse(stroke.isDrawing)
        stroke.begin(at: a)
        XCTAssertNotNil(stroke.cancel())
        XCTAssertNil(stroke.cancel(), "once")
        XCTAssertNil(stroke.move(to: b), "a second finger ended it: the first draws no more")
        XCTAssertNil(stroke.end(at: b))
        stroke.begin(at: nil)
        XCTAssertNil(stroke.move(to: b), "begun beside the map")
    }

    /// One finger moves the map until the player chooses Draw, for each
    /// tool anew.
    func testDrawingIsChosenAndNotKept() throws {
        let session = GameSession(world: try roadWorld(), language: .english)
        for tool in Map3DQuickBuildTool.allCases {
            session.chooseMap3DTool(tool)
            XCTAssertEqual(session.map3DOffersDrawing, tool == .zoning, tool.identifier)
            XCTAssertFalse(session.map3DFingerDraws, tool.identifier)
            session.map3DDraws = true
            XCTAssertEqual(session.map3DFingerDraws, tool == .zoning, tool.identifier)
        }
        session.chooseMap3DTool(.bus)
        session.setBusMode(.roads)
        XCTAssertTrue(session.map3DOffersDrawing)
        XCTAssertFalse(session.map3DFingerDraws, "each begins with moving")
        let moving = session.map3DToolDraft?.text
        session.map3DDraws = true
        XCTAssertNotEqual(session.map3DToolDraft?.text, moving)
        session.setBusMode(.routes)
        XCTAssertFalse(session.map3DFingerDraws)
        session.chooseMap3DTool(.zoning)
        session.map3DDraws = true
        session.leaveMap3DTool()
        XCTAssertFalse(session.map3DFingerDraws)
        session.chooseMap3DTool(.zoning)
        XCTAssertFalse(session.map3DFingerDraws)
    }

    func testZoning() throws {
        let session = GameSession(world: try roadWorld(), language: .english)
        session.chooseMap3DTool(.zoning)
        XCTAssertEqual(session.buildingMode, .zone)
        session.zoningZone = .commercial
        let from = Self.middle(2, 4), to = Self.middle(4, 9)
        session.drawOnMap3D(from: from, to: to, .moved)
        let preview = try XCTUnwrap(session.map3DToolPreview)
        XCTAssertEqual(preview.areas.first?.rect, session.zoneDrag?.planRect)
        XCTAssertEqual(preview.areas.first?.color, Map3DToolPreview.hex(CityMap.zoneColor(.commercial)))
        XCTAssertEqual(session.map3DToolDraft?.text, "18 cells")
        assertDraws(try mesh(session))
        // The mesh lies on the ground, corner by corner.
        for vertex in try mesh(session).visibleTriangles {
            XCTAssertEqual(vertex.position.y, vertex.position.x / 50 + Map3DBuildPreview.groundLift, accuracy: 0.01)
        }
        session.drawOnMap3D(from: from, to: to, .cancelled)
        XCTAssertNil(session.map3DToolPreview)
        XCTAssertTrue(session.world.zones.cells.isEmpty, "cancelled: nothing zoned")

        session.drawOnMap3D(from: from, to: to, .moved)
        session.drawOnMap3D(from: from, to: to, .ended)
        XCTAssertNil(session.map3DToolPreview)
        XCTAssertEqual(session.world.zones.cells.count, 18)
        // Zoned, it is marked: a run along each row.
        let square = Map3DToolBackdrop.square(at: from)
        let before = try XCTUnwrap(session.map3DToolBackdropKey(round: square))
        XCTAssertEqual(session.map3DToolBackdrop(before).areas.map(\.rect), [2, 3, 4].map { CellRectangle(rows: $0...$0, columns: 4...9).planRect })
        // A tap clears one cell and cuts its row's run in two.
        session.zoningZone = nil
        session.tapChosenTool(at: Self.middle(3, 6), reach: 0)
        XCTAssertEqual(session.world.zones.cells.count, 17)
        let after = try XCTUnwrap(session.map3DToolBackdropKey(round: square))
        XCTAssertNotEqual(before, after, "marked anew")
        XCTAssertEqual(session.map3DToolBackdrop(after).areas.count, 4)
    }

    func testARoad() throws {
        let session = GameSession(world: try roadWorld(), language: .english)
        session.chooseMap3DTool(.bus)
        session.setBusMode(.roads)
        let from = Self.middle(8, 20), to = Self.middle(12, 20)
        session.drawOnMap3D(from: from, to: to, .moved)
        assertDraws(try mesh(session))
        session.drawOnMap3D(from: from, to: to, .cancelled)
        XCTAssertNil(session.map3DToolPreview, "a second finger lets go of it")
        session.drawOnMap3D(from: from, to: to, .moved)
        session.drawOnMap3D(from: from, to: to, .ended)
        let preview = try XCTUnwrap(session.map3DToolPreview, "it stays to be confirmed")
        XCTAssertFalse(preview.ribbons.isEmpty)
        XCTAssertEqual(Set(preview.ribbons.map(\.tone)), [.valid])
        let draft = try XCTUnwrap(session.map3DToolDraft)
        XCTAssertTrue(draft.canConfirm && draft.canStepBack && !draft.isRemoval)
        XCTAssertGreaterThan(draft.price ?? .zero, .zero)
        session.confirmMap3DTool()
        XCTAssertNil(session.map3DToolPreview)
        let built = try XCTUnwrap(session.world.roads?.built)
        XCTAssertEqual(built.count, 4)
        let key = try XCTUnwrap(session.map3DToolBackdropKey(round: Map3DToolBackdrop.square(at: from)))
        XCTAssertEqual(session.map3DToolBackdrop(key).areas.count, 4, "the player's own, which can be taken up")

        // A tap on it: red, and taken up.
        session.tapChosenTool(at: Self.middle(10, 20), reach: 0)
        XCTAssertEqual(session.map3DToolPreview.map { Set($0.ribbons.map(\.tone)) }, [.invalid])
        XCTAssertEqual(session.map3DToolDraft?.isRemoval, true)
        session.confirmMap3DTool()
        XCTAssertEqual(session.world.roads?.built.count, 0)
        XCTAssertNil(session.map3DToolPreview)
    }

    /// The square changes about once a kilometre, on both sides of zero.
    // MARK: Taking down and buying land

    private func building(_ session: GameSession) throws -> PlacedBuilding {
        session.chooseMap3DTool(.city)
        XCTAssertTrue(session.placeBuilding(at: PlanPoint(x: 5_000, y: 5_000)), session.message?.text ?? "")
        return try XCTUnwrap(session.world.placedBuildings.first)
    }

    func testSellingABuilding() throws {
        let session = GameSession(world: try trackWorld(), language: .english)
        let house = try building(session)
        session.chooseMap3DTool(.sell)
        XCTAssertEqual(session.map3DToolDraft?.isBegun, false)
        session.tapChosenTool(at: PlanPoint(x: 5_000, y: 5_000), reach: 64)
        XCTAssertEqual(session.saleCandidate, house.id)
        XCTAssertEqual(session.map3DToolPreview?.areas,
                       [.init(rect: PlanRect(house), color: Map3DToolPreview.saleColor, opacity: 150, isDraft: true)])
        assertDraws(try mesh(session))
        let draft = try XCTUnwrap(session.map3DToolDraft)
        XCTAssertTrue(draft.isBegun && draft.canConfirm && !draft.isProblem)
        XCTAssertEqual(draft.price, session.salePreview?.quote.price)
        session.cancelMap3DTool()
        XCTAssertNil(session.map3DToolPreview)
        XCTAssertFalse(session.world.placedBuildings.isEmpty, "kept")
        session.tapChosenTool(at: PlanPoint(x: 5_000, y: 5_000), reach: 64)
        session.confirmMap3DTool()
        XCTAssertTrue(session.world.placedBuildings.isEmpty, session.message?.text ?? "")
        XCTAssertNil(session.map3DToolPreview)
        XCTAssertEqual(session.map3DQuickBuildTool, .sell, "the tool stays")
    }

    func testWhatIsTakenDownIsRed() throws {
        let session = GameSession(world: try trackWorld(), language: .english)
        let house = try building(session)
        session.chooseMap3DTool(.remove)
        session.tapMap3DRemoval(at: PlanPoint(x: 5_000, y: 5_000), reach: 64)
        XCTAssertEqual(session.map3DToolPreview?.areas.map(\.rect), [PlanRect(house)])
        XCTAssertEqual(session.map3DToolPreview?.areas.first?.color, Map3DToolPreview.refusedColor)
        session.tapMap3DRemoval(at: PlanPoint(x: 16_384, y: 8_192), reach: 64)
        let ribbon = try XCTUnwrap(session.map3DToolPreview?.ribbons.first)
        XCTAssertEqual(ribbon.tone, .invalid)
        XCTAssertEqual(ribbon.points.first, WorldCoordinate(x: 1_024, y: 8_192), "from end")
        XCTAssertEqual(ribbon.points.last, WorldCoordinate(x: 31_744, y: 8_192), "to end")
        assertDraws(try mesh(session))
        session.cancelMap3DRemoval()
        XCTAssertNil(session.map3DToolPreview)
    }

    func testBuyingLand() throws {
        var world = GameWorld.newGame(balance: 20_000_000_000, eventSeed: 9, buysMap: true)
        let length = MapExpansion.tileLength
        let session = GameSession(world: world, language: .english)
        session.chooseMap3DTool(.expandMap)
        XCTAssertNil(session.map3DToolPreview)
        XCTAssertEqual(session.map3DToolDraft?.isBegun, false)
        // The land owned is edged where the camera looks.
        let corner = PlanPoint(x: 3 * length, y: 2 * length)
        let key = try XCTUnwrap(session.map3DToolBackdropKey(round: Map3DToolBackdrop.square(at: corner)))
        XCTAssertEqual(key.kind, .land)
        let edges = session.map3DToolBackdrop(key).ribbons
        XCTAssertEqual(edges.count, 2, "its north and east edges meet here")
        XCTAssertTrue(edges.allSatisfy { $0.points.contains(WorldCoordinate(x: corner.x, y: corner.y)) })
        let whole = PlanRect(minX: 0, minY: 0, maxX: 5 * length, maxY: 5 * length)
        XCTAssertEqual(session.ownLandEdges(in: whole).count, 4)

        // Locked until enough ride: red, and not to be bought.
        let east = PlanPoint(x: 3 * length + 100, y: 2 * length + 100)
        session.tapChosenTool(at: east, reach: 64)
        XCTAssertEqual(session.map3DToolPreview?.ribbons.map(\.tone), [.invalid])
        XCTAssertEqual(session.map3DToolDraft?.canConfirm, false)
        XCTAssertEqual(session.map3DToolDraft?.text, session.chosenMapTileCaption)
        session.cancelMap3DTool()
        XCTAssertNil(session.map3DToolPreview)
        XCTAssertTrue(session.isChoosingMapTile, "the tool stays")

        // Two tiles owned: the edge between them is not marked.
        try world.buyMapTile(MapTile(row: 2, column: 3), passingMilestone: true)
        XCTAssertEqual(GameSession(world: world).ownLandEdges(in: whole).count, 6)
    }

    func testBuyingLandInFreePlay() throws {
        var world = GameWorld.newGame(balance: 3_000_000_000, eventSeed: 9, buysMap: true)
        world.setEconomyMode(.free)
        let session = GameSession(world: world, language: .english)
        let length = MapExpansion.tileLength
        session.chooseMap3DTool(.expandMap)
        session.tapChosenTool(at: PlanPoint(x: 3 * length + 100, y: 2 * length + 100), reach: 64)
        XCTAssertEqual(session.map3DToolPreview?.ribbons.map(\.tone), [.valid])
        XCTAssertEqual(session.map3DToolPreview?.ribbons.first?.points.count, 5, "all the way round")
        XCTAssertEqual(session.map3DToolDraft?.canConfirm, true)
        session.confirmMap3DTool()
        XCTAssertEqual(session.world.mapExpansion?.owned.count, 2, session.message?.text ?? "")
        XCTAssertNil(session.map3DToolPreview)
        XCTAssertEqual(session.map3DQuickBuildTool, .expandMap, "the next tile")
    }

    func testTheSquareTheCameraLooksAt() {
        let kilometre = Int64(Map3DToolBackdrop.squareLength) * Self.cell
        XCTAssertEqual(Map3DToolBackdrop.square(at: PlanPoint(x: 10, y: kilometre + 10)), CellPosition(row: 1, column: 0))
        XCTAssertEqual(Map3DToolBackdrop.square(at: PlanPoint(x: kilometre - 1, y: 0)), CellPosition(row: 0, column: 0))
        let round = Map3DToolBackdrop(kind: .shore, square: CellPosition(row: 0, column: 0), revision: 0, count: 0)
        XCTAssertEqual(round.columns.count, 2 * Map3DToolBackdrop.reach)
        XCTAssertTrue(round.columns.contains(0) && round.columns.contains(Map3DToolBackdrop.squareLength - 1))
    }

    /// The track tools aim at the track drawn, the others at the ground.
    func testWhatAFingerAimsAt() throws {
        let session = GameSession(world: try trackWorld())
        for (tool, aim) in [(Map3DQuickBuildTool.track, Map3DToolAim.track), (.station, .track), (.passingLoop, .track), (.depot, .track),
                            (.bus, .ground), (.zoning, .ground), (.cableway, .ground), (.city, .ground)] {
            session.chooseMap3DTool(tool)
            XCTAssertEqual(session.map3DToolAim, aim, tool.identifier)
        }
    }
}
