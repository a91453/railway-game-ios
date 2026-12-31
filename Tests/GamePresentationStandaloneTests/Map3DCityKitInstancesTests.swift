import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1437: the city lots' kit layouts drawn close up as instances of
/// a shared prototype each (``Map3DCityKitPrototypes``), not copied into
/// every chunk's closest detail.
final class Map3DCityKitInstancesTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder

    private func builder(instancing: Bool = true) -> Builder {
        let world = GameWorld.newGame()
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.state.cityKits.instancing = instancing
        builder.target = .near
        return builder
    }

    /// The first layout whose prototype is drawn as instances.
    private func instanceableLayout() throws -> Builder.CityKitLayout {
        try XCTUnwrap(Builder.cityKitLayouts.first { $0.prototype.map(Map3DCityKitPrototypes.instanceable) ?? false },
                      "no kit layout can be drawn as instances")
    }

    /// Eight lots of one layout in the first chunk, facing each of four
    /// ways (one of them not along an axis).
    private static let lots: [(base: Map3DPoint, forward: Map3DPoint)] = (0..<8).map { index in
        let forwards = [Map3DPoint(1, 0, 0), Map3DPoint(0, 0, -1), Map3DPoint(-1, 0, 0), Map3DPoint(0.6, 0, 0.8)]
        return (Map3DPoint(60 + Float(index % 4) * 90, 0, 60 + Float(index / 4) * 90), forwards[index % 4])
    }

    private func laid(_ layout: Builder.CityKitLayout, instancing: Bool) -> Builder {
        var builder = builder(instancing: instancing)
        for lot in Self.lots { builder.addCityKitLayout(layout, base: lot.base, lot: layout.lot, forward: lot.forward) }
        return builder
    }

    private func triangles(_ meshes: [Map3DScene.ChunkKey: Map3DMesh]) -> Int { meshes.values.reduce(0) { $0 + $1.triangleCount } }

    /// Every layout is numbered by its place, its prototype the same
    /// models in the closest detail's look; the lists the lots pick from
    /// are drawn from it; and an instanceable prototype holds only what the
    /// instanced vertex stage draws as the chunk's own does.
    func testEveryLayoutIsAPrototype() {
        let layouts = Builder.cityKitLayouts, prototypes = Map3DCityKitPrototypes.all
        XCTAssertEqual(prototypes.count, layouts.count)
        for (index, layout) in layouts.enumerated() {
            XCTAssertEqual(layout.prototype, index)
            XCTAssertEqual(prototypes[index].triangleCount, layout.mesh.triangleCount, "layout \(index)")
            XCTAssertEqual(prototypes[index].mesh.indices, layout.mesh.indices, "layout \(index)")
            var looked = layout.mesh
            Map3DLook.restyle(&looked, strength: Map3DLook.close)
            XCTAssertEqual(prototypes[index].mesh.vertices, looked.vertices, "layout \(index) in the closest detail's look")
            if prototypes[index].instanceable {
                XCTAssertTrue(prototypes[index].mesh.vertices.allSatisfy(Map3DCityKitPrototypes.Prototype.drawnByInstance), "layout \(index)")
            }
        }
        let listed = Builder.cityKitSchools + Builder.cityKitOffices + Builder.cityKitFireStations + [Builder.cityKitWorksYard]
        XCTAssertEqual(listed.map(\.prototype), layouts.indices.map { Optional($0) })
        XCTAssertNil(Builder.cityKitWorksYard.pad, "the yard keeps its own paving")
        XCTAssertTrue(prototypes.contains { $0.instanceable }, "at least one layout is drawn as instances")
        // What the instanced stage would not draw as the chunk's stage does.
        func vertex(layer: Float, color: UInt32 = Map3DPalette.concrete, u: Float = 0) -> Map3DVertex {
            Map3DVertex(.zero, normal: .up, color: color, u: u, v: 0, layer: layer)
        }
        XCTAssertTrue(Map3DCityKitPrototypes.Prototype.drawnByInstance(vertex(layer: Map3DVertex.plain)))
        XCTAssertTrue(Map3DCityKitPrototypes.Prototype.drawnByInstance(vertex(layer: Map3DVertex.glowing)))
        XCTAssertFalse(Map3DCityKitPrototypes.Prototype.drawnByInstance(vertex(layer: Map3DVertex.trainGlass)))
        XCTAssertFalse(Map3DCityKitPrototypes.Prototype.drawnByInstance(vertex(layer: Map3DVertex.roofTiles, u: 2)))
        XCTAssertFalse(Map3DCityKitPrototypes.Prototype.drawnByInstance(vertex(layer: 3)))
        XCTAssertFalse(Map3DCityKitPrototypes.Prototype.drawnByInstance(vertex(layer: Map3DVertex.plain, color: Map3DPalette.concrete & 0x00FF_FFFF)))
    }

    /// (a) Many lots of one layout hold one prototype between them: the
    /// chunk's closest detail stays empty, each lot a 56-byte record.
    func testLotsOfOneLayoutShareItsPrototype() throws {
        let layout = try instanceableLayout()
        let prototype = try XCTUnwrap(layout.prototype)
        let on = laid(layout, instancing: true)
        XCTAssertEqual(triangles(on.closeMeshes), 0, "nothing copied close up")
        let instances = on.state.cityKits.instances.values.flatMap { $0 }
        XCTAssertEqual(instances.count, Self.lots.count)
        XCTAssertEqual(Set(instances.map(\.prototype)), [prototype])
        XCTAssertEqual(on.state.cityKits.triangles, Self.lots.count * layout.mesh.triangleCount)
        let chunks = on.chunks()
        let kits = chunks.flatMap(\.cityKits)
        XCTAssertEqual(kits.count, Self.lots.count)
        XCTAssertTrue(chunks.allSatisfy(\.close.isEmpty))
        // The renderer's record of a lot, against a copy of its models.
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.stride, 56)
        let off = laid(layout, instancing: false).chunks()
        let copied = off.reduce(0) { $0 + $1.close.vertices.count * MemoryLayout<Map3DPackedVertex>.stride + $1.close.indices.count * 4 }
        let held = kits.count * MemoryLayout<Map3DPackedInstance>.stride + Map3DCityKitPrototypes.all[prototype].gpuBytes
        XCTAssertGreaterThan(copied, 4 * held, "eight copies against one prototype and eight records")
        print("CITYKIT-1437 layout \(prototype) (lot \(layout.lot) m, \(layout.mesh.triangleCount) triangles): "
              + "\(Self.lots.count) copies \(copied) bytes, prototype and records \(held) bytes")
    }

    /// (b) What the instances draw is what the copies drew: every vertex
    /// and normal where ``Map3DMesh/append(_:at:forward:)`` put it, the
    /// copies in the closest detail's look the prototype's colours, and
    /// each instance's box the box round its copy.
    func testAnInstanceDrawsWhatItsCopyDrew() throws {
        let layout = try instanceableLayout()
        let prototype = Map3DCityKitPrototypes.all[try XCTUnwrap(layout.prototype)]
        for lot in Self.lots {
            let instance = Map3DCityKitInstance(prototype: try XCTUnwrap(layout.prototype), base: Map3DPoint(lot.base.x, 3.5, lot.base.z),
                                                forward: lot.forward * 2)
            var copy = Map3DMesh()
            copy.append(layout.mesh, at: instance.base, forward: instance.forward)
            let packed = instance.packed
            let c0 = Map3DPoint(packed.c0x, packed.c0y, packed.c0z), c1 = Map3DPoint(packed.c1x, packed.c1y, packed.c1z)
            let c2 = Map3DPoint(packed.c2x, packed.c2y, packed.c2z), c3 = Map3DPoint(packed.c3x, packed.c3y, packed.c3z)
            XCTAssertEqual(packed.flags, 0, "no paint swapped")
            XCTAssertEqual(packed.stripeRGBA, 0x00FF_FFFF, "white and unlit")
            for (index, vertex) in prototype.mesh.vertices.enumerated() where index % 7 == 0 {
                let placed = c0 * vertex.x + c1 * vertex.y + c2 * vertex.z + c3
                let normal = c0 * vertex.nx + c1 * vertex.ny + c2 * vertex.nz
                let drawn = copy.vertices[index]
                XCTAssertEqual(placed.x, drawn.x, accuracy: 1e-3)
                XCTAssertEqual(placed.y, drawn.y, accuracy: 1e-3)
                XCTAssertEqual(placed.z, drawn.z, accuracy: 1e-3)
                XCTAssertEqual(normal.x, drawn.nx, accuracy: 1e-4)
                XCTAssertEqual(normal.y, drawn.ny, accuracy: 1e-4)
                XCTAssertEqual(normal.z, drawn.nz, accuracy: 1e-4)
            }
            let box = try XCTUnwrap(Map3DCityKitPrototypes.bounds(of: instance)), copied = try XCTUnwrap(copy.bounds)
            for (a, b) in [(box.min, copied.min), (box.max, copied.max)] {
                XCTAssertEqual(a.x, b.x, accuracy: 1e-3)
                XCTAssertEqual(a.y, b.y, accuracy: 1e-3)
                XCTAssertEqual(a.z, b.z, accuracy: 1e-3)
            }
        }
        // The chunks built either way: the copies of the instances, in the
        // closest detail's look, are the closest detail as it was.
        let on = laid(layout, instancing: true), off = laid(layout, instancing: false)
        let onChunks = on.chunks(), offChunks = off.chunks()
        XCTAssertEqual(onChunks.map(\.column), offChunks.map(\.column))
        XCTAssertEqual(onChunks.map(\.row), offChunks.map(\.row))
        for (instanced, copied) in zip(onChunks, offChunks) {
            var drawn = instanced.close
            var kits = Builder.cityKitCopies(instanced.cityKits)
            Map3DLook.restyle(&kits, keeping: on.keptColours, strength: Map3DLook.close)
            drawn.append(kits)
            XCTAssertEqual(drawn.vertices, copied.close.vertices)
            XCTAssertEqual(drawn.indices, copied.close.indices)
            XCTAssertEqual(instanced.minimum.x, copied.minimum.x, accuracy: 1e-3)
            XCTAssertEqual(instanced.minimum.y, copied.minimum.y, accuracy: 1e-3)
            XCTAssertEqual(instanced.maximum.y, copied.maximum.y, accuracy: 1e-3)
            XCTAssertEqual(instanced.maximum.z, copied.maximum.z, accuracy: 1e-3)
            XCTAssertEqual(instanced.cityTops, copied.cityTops)
        }
    }

    /// (b) A chunk's runs sort its instances by prototype, keeping the
    /// order they were laid in within one; the frame's batch gathers each
    /// prototype's runs of every chunk into one draw and copies the right
    /// stretches of each chunk's buffer.
    func testTheFramesBatchIsADrawAPrototype() throws {
        XCTAssertGreaterThan(Map3DCityKitPrototypes.all.count, 3)
        func kit(_ prototype: Int, _ x: Float) -> Map3DCityKitInstance {
            Map3DCityKitInstance(prototype: prototype, base: Map3DPoint(x, 0, 0), forward: Map3DPoint(1, 0, 0))
        }
        let first = [kit(3, 0), kit(1, 1), kit(3, 2), kit(0, 3), kit(1, 4), kit(3, 5)]
        let a = Map3DCityKitRuns(first)
        XCTAssertEqual(a.runs, [.init(prototype: 0, first: 0, count: 1), .init(prototype: 1, first: 1, count: 2), .init(prototype: 3, first: 3, count: 3)])
        XCTAssertEqual(a.instances, [kit(0, 3), kit(1, 1), kit(1, 4), kit(3, 0), kit(3, 2), kit(3, 5)].map(\.packed))
        XCTAssertEqual(a.triangles, Map3DCityKitPrototypes.triangles(of: first))
        let b = Map3DCityKitRuns([kit(1, 6), kit(1, 7)])
        var runs: [Map3DPropBatch.Run] = []
        a.add(to: &runs, source: 0)
        b.add(to: &runs, source: 1)
        let batch = Map3DPropBatch(runs)
        XCTAssertEqual(batch.draws, [.init(model: 0, first: 0, count: 1), .init(model: 1, first: 1, count: 4), .init(model: 3, first: 5, count: 3)])
        XCTAssertEqual(batch.pieces, [.init(source: 0, first: 0, count: 3), .init(source: 1, first: 0, count: 2), .init(source: 0, first: 3, count: 3)])
        XCTAssertEqual(batch.instanceCount, 8)
        // The merged buffer, copied as the renderer copies it.
        let sources = [a.instances, b.instances]
        let merged = batch.pieces.flatMap { sources[$0.source][$0.first..<($0.first + $0.count)] }
        for draw in batch.draws {
            for instance in merged[draw.first..<(draw.first + draw.count)] {
                XCTAssertTrue((first + [kit(1, 6), kit(1, 7)]).contains { $0.prototype == draw.model && $0.packed == instance })
            }
        }
        XCTAssertEqual(Map3DCityKitRuns([]).runs, [])
    }

    /// (b) A chunk built apart (``Map3DScene/Builder/takeChunks(keeping:)``)
    /// holds the instances the whole build's chunk does.
    func testChunksTakenApartHoldTheirOwnInstances() throws {
        let layout = try instanceableLayout()
        var builder = builder()
        // Two chunks: four lots in the first, four in the next to the east.
        for (index, lot) in Self.lots.enumerated() {
            let base = index < 4 ? lot.base : lot.base + Map3DPoint(Map3DScene.chunkSize, 0, 0)
            builder.addCityKitLayout(layout, base: base, lot: layout.lot, forward: lot.forward)
        }
        let whole = builder.chunks()
        let kitted = whole.filter { !$0.cityKits.isEmpty }
        XCTAssertEqual(kitted.count, 2)
        for chunk in kitted {
            var apart = builder
            let taken = apart.takeChunks(keeping: [Map3DScene.ChunkKey(column: chunk.column, row: chunk.row)])
            XCTAssertEqual(taken.count, 1)
            XCTAssertEqual(taken.first?.cityKits, chunk.cityKits)
            XCTAssertEqual(taken.first?.standIn.vertices, chunk.standIn.vertices)
            XCTAssertTrue(apart.state.cityKits.instances.isEmpty, "the rest let go")
        }
    }

    /// (c) The lot's paving, its boxes from farther and its ground shadows
    /// are as they were; the layer report counts the instances' triangles
    /// close up as it counted the copies'.
    func testThePavingBoxesAndShadowsStayAsTheyWere() throws {
        let layout = try instanceableLayout()
        var on = laid(layout, instancing: true), off = laid(layout, instancing: false)
        for (a, b) in [(on.meshes, off.meshes), (on.nearMeshes, off.nearMeshes), (on.standInMeshes, off.standInMeshes), (on.shadows, off.shadows)] {
            XCTAssertEqual(Set(a.keys), Set(b.keys))
            for key in a.keys {
                XCTAssertEqual(a[key]?.vertices, b[key]?.vertices)
                XCTAssertEqual(a[key]?.indices, b[key]?.indices)
            }
        }
        XCTAssertGreaterThan(triangles(on.standInMeshes), 0, "the boxes from farther")
        XCTAssertGreaterThan(triangles(on.shadows), 0, "the shadows under them")
        on.mark("city kits")
        off.mark("city kits")
        XCTAssertEqual(on.layers, off.layers)
        XCTAssertEqual(on.layers.first?.close, Self.lots.count * layout.mesh.triangleCount)
        // The renderer's count of what they draw, and what they hold.
        let chunks = on.chunks()
        let runs = chunks.map { Map3DCityKitRuns($0.cityKits) }
        XCTAssertEqual(runs.reduce(0) { $0 + $1.triangles }, off.chunks().reduce(0) { $0 + $1.close.triangleCount })
        XCTAssertEqual(runs.reduce(0) { $0 + $1.instances.count }, Self.lots.count)
    }

    /// (d) Turned off, or for colours the scene keeps out of the look, a
    /// layout is copied into the closest detail as before; and nothing is
    /// laid in a coarse chunk either way.
    func testCopiesWhereInstancesAreNot() throws {
        let layout = try instanceableLayout()
        let prototype = try XCTUnwrap(layout.prototype)
        let off = laid(layout, instancing: false)
        XCTAssertTrue(off.state.cityKits.instances.isEmpty)
        XCTAssertEqual(triangles(off.closeMeshes), Self.lots.count * layout.mesh.triangleCount)
        XCTAssertTrue(off.chunks().allSatisfy(\.cityKits.isEmpty))
        // A colour of the layout kept out of the look: copied when the
        // chunks are made, in the colours the copies would have had.
        var keeping = laid(layout, instancing: true), keepingOff = laid(layout, instancing: false)
        let kept = try XCTUnwrap(Map3DCityKitPrototypes.all[prototype].colours.first)
        keeping.keptColours.insert(kept)
        keepingOff.keptColours.insert(kept)
        let kept1 = keeping.chunks(), kept2 = keepingOff.chunks()
        XCTAssertTrue(kept1.allSatisfy(\.cityKits.isEmpty))
        XCTAssertEqual(kept1.map(\.close.vertices), kept2.map(\.close.vertices))
        XCTAssertTrue(kept1.flatMap(\.close.vertices).contains { $0.color == kept }, "the kept colour as it is")
        // A coarse chunk (decision 368) holds none of it.
        for instancing in [true, false] {
            var coarse = builder(instancing: instancing)
            coarse.detail = Map3DPoint(100_000, 0, 100_000)
            coarse.addCityKitLayout(layout, base: Self.lots[0].base, lot: layout.lot, forward: Self.lots[0].forward)
            XCTAssertTrue(coarse.state.cityKits.instances.isEmpty)
            XCTAssertEqual(triangles(coarse.closeMeshes), 0)
        }
    }
}
