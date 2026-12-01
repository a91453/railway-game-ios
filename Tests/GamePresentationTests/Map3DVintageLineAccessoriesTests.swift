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
}
