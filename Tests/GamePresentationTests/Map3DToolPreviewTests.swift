import Foundation
import GameCore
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

    /// The track tools aim at the track drawn, the others at the ground.
    func testWhatAFingerAimsAt() throws {
        let session = GameSession(world: try trackWorld())
        for (tool, aim) in [(Map3DQuickBuildTool.track, Map3DToolAim.track), (.station, .track), (.passingLoop, .track), (.depot, .track),
                            (.cableway, .ground), (.city, .ground)] {
            session.chooseMap3DTool(tool)
            XCTAssertEqual(session.map3DToolAim, aim, tool.identifier)
        }
    }
}
