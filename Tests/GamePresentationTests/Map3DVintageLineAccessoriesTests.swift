import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Vintage line-era accessories (`FUSE-LINE-ERA`, #821): decodes all five
/// studio models (near and far), verifies their dimensions, palette purity,
/// and non-glowing layers, and tests vintage catenary mast rendering in
/// ``Map3DScene/Builder/addOverheadLine()``, semaphore placement, and
/// seamless 10 m wood fence runs.
final class Map3DVintageLineAccessoriesTests: XCTestCase {
    private typealias Accessories = Map3DVintageLineAccessories
    private typealias Builder = Map3DScene.Builder

    func testAllFiveAccessoriesDecodeNearAndFarWithinTriangleBudgets() throws {
        let expected: [(Accessories.Unit, near: Int, far: Int)] = [
            (.catenaryLattice, 1108, 472),
            (.catenaryWood, 578, 194),
            (.semaphoreGo, 724, 300),
            (.semaphoreStop, 724, 300),
            (.woodFence, 780, 380),
        ]
        let allowedColours = Set(Accessories.meshPalette)
        for (unit, nearCount, farCount) in expected {
            let near = try XCTUnwrap(Accessories.model(unit, far: false), "\(unit.rawValue) near")
            let far = try XCTUnwrap(Accessories.model(unit, far: true), "\(unit.rawValue) far")
            XCTAssertEqual(near.triangleCount, nearCount, "\(unit.rawValue) near triangles")
            XCTAssertEqual(far.triangleCount, farCount, "\(unit.rawValue) far triangles")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, "\(unit.rawValue) far < half of near")
            for model in [near, far] {
                XCTAssertTrue(model.vertices.allSatisfy { allowedColours.contains($0.color) }, "\(model.name) palette only")
                XCTAssertTrue(model.vertices.allSatisfy { $0.layer == Map3DVertex.plain }, "\(model.name) no glowing or glass layers")
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, "\(model.name) seated on z = 0")
            }
        }
    }

    func testStudioDimensionsAndClearancesMatchBrief() throws {
        let go = try XCTUnwrap(Accessories.model(.semaphoreGo))
        let stop = try XCTUnwrap(Accessories.model(.semaphoreStop))
        XCTAssertEqual(go.maximum.z, 7.20, accuracy: 0.05)
        XCTAssertEqual(stop.maximum.z, 7.20, accuracy: 0.05)
        XCTAssertEqual(stop.maximum.y, 1.60, accuracy: 0.05, "horizontal stop blade reaches y = +1.60 m")
        XCTAssertLessThan(go.maximum.y, stop.maximum.y - 0.25, "45-degree clear blade has shorter horizontal reach")

        for unit in [Accessories.Unit.catenaryWood, .catenaryLattice] {
            let mast = try XCTUnwrap(Accessories.model(unit))
            XCTAssertGreaterThanOrEqual(mast.maximum.y, Builder.mastOffset, "\(unit.rawValue) cantilever reaches track centre")
            XCTAssertGreaterThanOrEqual(mast.maximum.z, 6.60, "\(unit.rawValue) tip height")
        }

        let fenceNear = try XCTUnwrap(Accessories.model(.woodFence, far: false))
        let fenceFar = try XCTUnwrap(Accessories.model(.woodFence, far: true))
        XCTAssertEqual(fenceNear.maximum.x - fenceNear.minimum.x, Accessories.fenceSegmentLength, accuracy: 0.02)
        XCTAssertEqual(fenceFar.maximum.x - fenceFar.minimum.x, Accessories.fenceSegmentLength, accuracy: 0.02)
        XCTAssertEqual(fenceNear.maximum.z, 1.35, accuracy: 0.05)
    }

    func testOverheadLineStampsVintageWoodAndLatticeMastsWhenConfigured() {
        let straight = stride(from: Float(-100), through: 100, by: 20).map { Map3DPoint($0, Map3DScene.railLift, 0) }
        func run(style: Accessories.MastStyle?) -> Builder {
            var builder = Builder(originX: 0, originY: 0,
                                  region: WorldRegion(minX: -64_000, minY: -64_000, maxX: 64_000, maxY: 64_000),
                                  world: GameWorld.newGame())
            builder.state.track.trackLines = [(straight, .surface)]
            if let style { builder.state.overhead.vintageMasts[0] = style }
            builder.addOverheadLine()
            return builder
        }

        let wood = run(style: .wood)
        let woodVertices = wood.closeMeshes.values.flatMap(\.vertices)
        XCTAssertTrue(woodVertices.contains { $0.color == Map3DPalette.trunk }, "wooden mast uses trunk colour")
        XCTAssertTrue(woodVertices.contains { $0.color == Map3DPalette.trackInsulator }, "wooden mast includes ceramic insulators")
        XCTAssertTrue(woodVertices.contains { $0.color == Map3DPalette.overheadWire }, "overhead wires still drawn")
        XCTAssertFalse(wood.state.overhead.masts.isEmpty)
        XCTAssertEqual(wood.state.overhead.masts[0].top, Map3DScene.railLift + Accessories.MastStyle.wood.mastTop, accuracy: 0.02)

        let lattice = run(style: .lattice)
        let latticeVertices = lattice.closeMeshes.values.flatMap(\.vertices)
        XCTAssertTrue(latticeVertices.contains { $0.color == Map3DPalette.steel }, "lattice mast uses steel colour")
        XCTAssertTrue(latticeVertices.contains { $0.color == Map3DPalette.trackInsulator }, "lattice mast includes ceramic insulators")
        XCTAssertEqual(lattice.state.overhead.masts[0].top, Map3DScene.railLift + Accessories.MastStyle.lattice.mastTop, accuracy: 0.02)

        let modern = run(style: nil)
        let modernVertices = modern.closeMeshes.values.flatMap(\.vertices)
        XCTAssertFalse(modernVertices.contains { $0.color == Map3DPalette.trunk }, "modern line unaffected by vintage masts")
        XCTAssertFalse(modernVertices.contains { $0.color == Map3DPalette.trackInsulator }, "modern line keeps procedural insulators")
    }

    func testSemaphoreAndSeamlessWoodFenceRunStampIntoMesh() throws {
        var mesh = Map3DMesh()
        let along = Map3DPoint(1, 0, 0)
        XCTAssertTrue(Accessories.addSemaphore(go: true, to: &mesh, at: Map3DPoint(0, 0, -2.45), facingOncoming: along))
        XCTAssertTrue(Accessories.addSemaphore(go: false, to: &mesh, at: Map3DPoint(20, 0, -2.45), facingOncoming: along))
        XCTAssertEqual(mesh.vertices.count, (724 + 724) * 3)
        XCTAssertTrue(mesh.vertices.contains { $0.color == Map3DPalette.trainRed })
        XCTAssertTrue(mesh.vertices.contains { $0.color == Map3DContainerWagon.green })

        let line = stride(from: Float(0), through: 50, by: 10).map { Map3DPoint($0, 0, 0) }
        let path = try XCTUnwrap(Map3DStreetLife.Path(line))
        var fenceMesh = Map3DMesh()
        let placed = Accessories.addWoodFenceRun(along: path, side: 1, offset: 3.0, ground: { _, _ in 0 }, into: &fenceMesh)
        XCTAssertEqual(placed, 5, "50 m track fits five 10 m wood fence modules")
        XCTAssertEqual(fenceMesh.vertices.count, 5 * 780 * 3)
        XCTAssertTrue(fenceMesh.vertices.contains { $0.color == Map3DPalette.timber })
    }

    // MARK: - Decision 1095 (FUSE-LINE-ERA)

    private func makeSingleTrackLineWorld() throws -> (world: GameWorld, lineID: LineID, edgeID: TrackEdgeID) {
        var world = try GamePresentationTests.makeWorld(width: 32_768, height: 6_144, balance: 1_000_000)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 3_072))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 31_744, y: 3_072))
        let edgeID = try world.buildTrackEdge(from: a, to: b)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 2_560, y: 3_584)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 28_160, y: 3_584)).id
        try world.addTrackPlatform(west, on: edgeID, from: 1_024, to: 4_096)
        try world.addTrackPlatform(east, on: edgeID, from: 26_624, to: 29_696)
        let lineID = try world.createLine(named: "Branch", stops: [west, east]).id
        return (world, lineID, edgeID)
    }

    @MainActor
    func testGameSessionLineEraToggleAndVintageEdgeDerivation() throws {
        let (world, lineID, edgeID) = try makeSingleTrackLineWorld()
        let session = GameSession(world: world, language: .english)

        XCTAssertEqual(session.lineEra(for: lineID), .modern)
        XCTAssertTrue(session.vintageLineIDs.isEmpty)
        XCTAssertTrue(session.vintageEdgeIDs.isEmpty)
        XCTAssertEqual(session.lineEraSignature, 0)

        session.setLineEra(.vintage, for: lineID)
        XCTAssertEqual(session.lineEra(for: lineID), .vintage)
        XCTAssertEqual(session.vintageLineIDs, [lineID])
        XCTAssertEqual(session.vintageEdgeIDs, [edgeID])
        let vintageSig = session.lineEraSignature
        XCTAssertNotEqual(vintageSig, 0)
        XCTAssertEqual(vintageSig, Accessories.signature(of: [lineID]), "signature is deterministic")

        // Unknown line ID is safely ignored and always reports .modern.
        let unknown = LineID(rawValue: 9_999)
        session.setLineEra(.vintage, for: unknown)
        XCTAssertEqual(session.lineEra(for: unknown), .modern)
        XCTAssertEqual(session.vintageLineIDs, [lineID])

        // Toggle back to modern clears vintage edges and signature.
        session.toggleLineEra(for: lineID)
        XCTAssertEqual(session.lineEra(for: lineID), .modern)
        XCTAssertTrue(session.vintageEdgeIDs.isEmpty)
        XCTAssertEqual(session.lineEraSignature, 0)
    }

    @MainActor
    func testLineEraStorePersistsPerKeyInIsolatedUserDefaults() throws {
        let suite = "Map3DLineEraStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let (world, lineID, _) = try makeSingleTrackLineWorld()
        let sessionA = GameSession(world: world)
        sessionA.attachLineEraPersistence(key: "test-save", in: defaults)
        XCTAssertEqual(sessionA.lineEra(for: lineID), .modern)

        sessionA.setLineEra(.vintage, for: lineID)
        XCTAssertEqual(Map3DLineEraStore.load(for: "test-save", in: defaults), [lineID: .vintage])

        let sessionB = GameSession(world: world)
        sessionB.attachLineEraPersistence(key: "test-save", in: defaults)
        XCTAssertEqual(sessionB.lineEra(for: lineID), .vintage)

        sessionB.setLineEra(.modern, for: lineID)
        XCTAssertTrue(Map3DLineEraStore.load(for: "test-save", in: defaults).isEmpty)
    }

    func testVintageEdgesRenderWoodMastsSemaphoresAndFencesOnSingleTrackAndLatticeOnDoubleTrack() throws {
        // Single-track branch: wood masts + semaphores + wood fences.
        let (singleWorld, _, singleEdge) = try makeSingleTrackLineWorld()
        let singleSnapshot = singleWorld.railwaySnapshot()
        let singleFrame = Map3DScene.frame(world: singleWorld, focus: nil)
        var singleBuilder = Builder(originX: singleFrame.originX, originY: singleFrame.originY,
                                    region: singleFrame.region, world: singleWorld)
        singleBuilder.state.track.vintageEdges = [singleEdge]
        _ = singleBuilder.addTrack(singleSnapshot)
        singleBuilder.addPlatforms(singleSnapshot)
        singleBuilder.addOverheadLine()

        let singleVertices = singleBuilder.closeMeshes.values.flatMap(\.vertices)
        XCTAssertTrue(singleVertices.contains { $0.color == Map3DPalette.trunk }, "single-track vintage line uses wooden masts")
        XCTAssertTrue(singleVertices.contains { $0.color == Map3DPalette.trackInsulator }, "vintage masts include ceramic insulators")
        XCTAssertTrue(singleVertices.contains { $0.color == Map3DPalette.trainRed }, "vintage line stamps semaphore red blade")
        XCTAssertTrue(singleVertices.contains { $0.color == Map3DContainerWagon.green }, "vintage line stamps semaphore green lens")
        XCTAssertTrue(singleVertices.contains { $0.color == Map3DPalette.timber }, "vintage surface line stamps trackside timber fence")
        XCTAssertFalse(singleBuilder.state.overhead.masts.isEmpty)
        XCTAssertTrue(singleBuilder.state.overhead.masts.allSatisfy {
            abs($0.top - (Map3DScene.railLift + Accessories.MastStyle.wood.mastTop)) < 0.005
        }, "single-track vintage masts use wood mastTop (6.68 m)")

        // Double-track corridor: two parallel tracks 5 m apart -> steel-lattice masts.
        var doubleWorld = try GamePresentationTests.makeWorld(width: 32_768, height: 6_144, balance: 1_000_000)
        let n1 = try doubleWorld.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 3_072))
        let n2 = try doubleWorld.buildTrackNode(at: WorldCoordinate(x: 31_744, y: 3_072))
        let e1 = try doubleWorld.buildTrackEdge(from: n1, to: n2)
        let n3 = try doubleWorld.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 3_392))
        let n4 = try doubleWorld.buildTrackNode(at: WorldCoordinate(x: 31_744, y: 3_392))
        let e2 = try doubleWorld.buildTrackEdge(from: n3, to: n4)
        let doubleSnapshot = doubleWorld.railwaySnapshot()
        let doubleFrame = Map3DScene.frame(world: doubleWorld, focus: nil)
        var doubleBuilder = Builder(originX: doubleFrame.originX, originY: doubleFrame.originY,
                                    region: doubleFrame.region, world: doubleWorld)
        doubleBuilder.state.track.vintageEdges = [e1, e2]
        _ = doubleBuilder.addTrack(doubleSnapshot)
        doubleBuilder.addOverheadLine()

        let doubleVertices = doubleBuilder.closeMeshes.values.flatMap(\.vertices)
        XCTAssertTrue(doubleVertices.contains { $0.color == Map3DPalette.steel }, "double-track vintage corridor uses steel-lattice masts")
        XCTAssertFalse(doubleBuilder.state.overhead.masts.isEmpty)
        XCTAssertTrue(doubleBuilder.state.overhead.masts.allSatisfy {
            abs($0.top - (Map3DScene.railLift + Accessories.MastStyle.lattice.mastTop)) < 0.005
        }, "double-track vintage masts use steel-lattice mastTop (6.65 m)")

        // End-to-end Map3DScene: vintageEdges expands close-detail geometry while modern default stays unchanged.
        let modernScene = Map3DScene(world: singleWorld)
        let vintageScene = Map3DScene(world: singleWorld, vintageEdges: [singleEdge])
        let modernCloseTris = modernScene.chunks.reduce(0) { $0 + $1.close.triangleCount }
        let vintageCloseTris = vintageScene.chunks.reduce(0) { $0 + $1.close.triangleCount }
        XCTAssertGreaterThan(vintageCloseTris, modernCloseTris, "vintage scene adds studio masts, semaphores and timber fences")
        XCTAssertEqual(vintageScene.chunks.map(\.farTriangleCount), modernScene.chunks.map(\.farTriangleCount),
                       "far-view geometry stays untouched")
    }

    func testLineEraCopyInEnglishChineseAndJapanese() {
        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            XCTAssertFalse(Map3DLineEra.pickerTitle(in: language).isEmpty)
            XCTAssertFalse(Map3DLineEra.note(in: language).isEmpty)
            XCTAssertFalse(Map3DLineEra.modern.title(in: language).isEmpty)
            XCTAssertFalse(Map3DLineEra.vintage.title(in: language).isEmpty)
            XCTAssertNotEqual(Map3DLineEra.modern.title(in: language), Map3DLineEra.vintage.title(in: language))
        }
        XCTAssertEqual(Map3DLineEra.pickerTitle(in: .english), "Line style")
        XCTAssertEqual(Map3DLineEra.pickerTitle(in: .traditionalChinese), "路線風格")
        XCTAssertEqual(Map3DLineEra.pickerTitle(in: .japanese), "路線スタイル")
        XCTAssertEqual(Map3DLineEra.modern.title(in: .japanese), "現代")
        XCTAssertEqual(Map3DLineEra.vintage.title(in: .japanese), "レトロ")
        XCTAssertNotEqual(Map3DLineEra.note(in: .japanese), Map3DLineEra.note(in: .english),
                          "Japanese note is translated, not English fallback")
    }
}

