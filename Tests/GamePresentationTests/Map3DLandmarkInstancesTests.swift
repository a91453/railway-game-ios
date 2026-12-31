@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1989: the 54 pieces of the two long truss bridges and Fo Guang
/// Shan's eight pagodas (and decision 2236: Sky Gate Bridge R's truss,
/// `Map3DSkyGateBridgeTests`) drawn as instances of seven shared meshes
/// (``Map3DLandmarkPrototypes``), standing and looking as their copies in
/// the chunks did, at a fraction of the memory.
final class Map3DLandmarkInstancesTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder

    /// One of the places they stand: a new game's builder round it on
    /// Taiwan's real ground, its landmarks laid as instances or copied.
    private enum Place: CaseIterable {
        case xiluo, dashu, pagodas

        var bridge: Map3DTrussBridge? {
            switch self {
            case .xiluo: .xiluo
            case .dashu: .dashu
            case .pagodas: nil
            }
        }

        /// How many it holds of each prototype.
        var counts: [String: Int] {
            switch self {
            case .xiluo: ["tw-xiluo-span": 29, "tw-xiluo-end": 2, "tw-xiluo-pier": 1]
            case .dashu: ["tw-dashu-span": 19, "tw-dashu-pier": 3]
            case .pagodas: ["fgs-pagoda": 8]
            }
        }
    }

    private static let pagodas = Map3DLandmarkRegistry.landmarks.filter { $0.id.hasPrefix("fgs-pagoda-") }

    private func laid(_ place: Place, instancing: Bool = true, coarse: Bool = false) throws -> (builder: Builder, frame: RealWorldFrame) {
        let line = place.bridge?.line
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: line?.latitude ?? 22.7565, longitude: line?.longitude ?? 120.4434,
                                                                            half: line == nil ? 300 : 1_200)
        builder.state.sharedLandmarks.instancing = instancing
        // Decision 2211: the pagodas on their precinct's one level.
        if line == nil { builder.fixLevelledSites(frame: frame, under: builder.world.railwaySnapshot()) }
        // Decision 368: a look far enough away that every chunk is coarse.
        if coarse { builder.detail = Map3DPoint(20_000, 0, 20_000) }
        if let bridge = place.bridge {
            XCTAssertEqual(builder.addTrussBridges(frame: frame), bridge.pieces.count)
        } else {
            let built = builder.addHongKongLandmarks(frame: frame)
            XCTAssertTrue(Set(Self.pagodas.map(\.id)).isSubset(of: built))
        }
        return (builder, frame)
    }

    private func instances(_ builder: Builder) -> [Map3DLandmarkInstance] {
        builder.state.sharedLandmarks.instances.sorted { $0.key < $1.key }.flatMap(\.value)
    }

    /// A mesh's triangles, each its corners' bits, in no order.
    private func triangles(_ mesh: Map3DMesh) -> [[UInt32]] {
        stride(from: 0, to: mesh.indices.count, by: 3).map { start in
            mesh.indices[start..<(start + 3)].flatMap { index -> [UInt32] in
                let v = mesh.vertices[Int(index)]
                // `+ 0`: a zero's sign is no difference.
                return [v.x, v.y, v.z, v.nx, v.ny, v.nz, v.u, v.v, v.layer].map { ($0 + 0).bitPattern } + [v.color]
            }
        }.sorted { $0.lexicographicallyPrecedes($1) }
    }

    /// Seven shared meshes, near and far, each the model itself and one the
    /// instanced vertex stage draws as the chunk's own does.
    func testThePrototypes() throws {
        let prototypes = Map3DLandmarkPrototypes.all
        XCTAssertEqual(prototypes.map(\.name), ["tw-xiluo-span", "tw-xiluo-end", "tw-xiluo-pier", "tw-dashu-span", "tw-dashu-pier", "fgs-pagoda",
                                                  "jp-skygate-truss-span"])
        for prototype in prototypes {
            XCTAssertTrue(prototype.instanceable, prototype.name)
            let bridge = Map3DTrussBridge.allCases.first { $0.pieces.contains { $0.model == prototype.name } }
            for (mesh, full) in [(prototype.near, true), (prototype.far, false)] {
                let model = try bridge?.model(prototype.name, full: full)
                    ?? (prototype.name.hasPrefix("jp-skygate") ? Map3DSkyGateBridge.model(prototype.name, full: full) : XCTUnwrap(Self.pagodas.first).model(full: full))
                XCTAssertEqual(mesh.indices, model.indices, prototype.name)
                XCTAssertEqual(mesh.vertices.map(\.color), model.vertices.map(\.color), "\(prototype.name): its own colours, not the look's")
                XCTAssertTrue(mesh.vertices.allSatisfy(Map3DCityKitPrototypes.Prototype.drawnByInstance), prototype.name)
            }
            XCTAssertLessThan(prototype.far.triangleCount, prototype.near.triangleCount, prototype.name)
        }
        // All eight pagodas are one model.
        XCTAssertEqual(Self.pagodas.count, 8)
        for pagoda in Self.pagodas {
            XCTAssertEqual(pagoda.sharedMesh, "fgs-pagoda")
            for full in [true, false] {
                XCTAssertEqual(Map3DLandmarkRegistryTests.hash(pagoda.model(full: full)), Map3DLandmarkRegistryTests.hash(Self.pagodas[0].model(full: full)), pagoda.id)
            }
        }
        // And nothing else asks for a shared mesh there is none of.
        for landmark in Map3DLandmarkRegistry.landmarks {
            if let name = landmark.sharedMesh { XCTAssertNotNil(Map3DLandmarkPrototypes.index(of: name), landmark.id) }
        }
    }

    /// 32 and 22 pieces, each at its place along its bridge's line, turned
    /// with it (西螺大橋's far end span turned round), all on one foot.
    func testThePiecesOfTheBridges() throws {
        var total = 0
        for place in [Place.xiluo, .dashu] {
            let bridge = try XCTUnwrap(place.bridge)
            var (builder, frame) = try laid(place)
            let laid = instances(builder)
            total += laid.count
            XCTAssertEqual(laid.count, bridge.pieces.count)
            for (name, count) in place.counts {
                let prototype = try XCTUnwrap(Map3DLandmarkPrototypes.index(of: name))
                XCTAssertEqual(laid.filter { $0.prototype == prototype }.count, count, name)
            }
            let line = try XCTUnwrap(bridge.line.placed(frame: frame, origin: (builder.originX, builder.originY)))
            let foot = builder.foot(of: line), bearing = atan2(-line.along.z, line.along.x) * 180 / Float.pi
            for piece in bridge.pieces {
                let at = line.point(along: piece.along)
                let stands = try XCTUnwrap(laid.first { $0.foot.x == at.x && $0.foot.z == at.z && Map3DLandmarkPrototypes.all[$0.prototype].name == piece.model },
                                           "\(piece)")
                XCTAssertEqual(stands.foot.y, foot, "\(piece)")
                XCTAssertEqual(stands.turn, bearing + (piece.turned ? 180 : 0), "\(piece)")
                // In the chunk of its middle, as its copy was.
                XCTAssertTrue(builder.state.sharedLandmarks.instances[builder.key(of: at)]?.contains(stands) ?? false, "\(piece)")
            }
            // Its model's +X runs along the bridge.
            let c = try XCTUnwrap(laid.first).packed
            XCTAssertEqual(c.c0x, line.along.x, accuracy: 1e-5)
            XCTAssertEqual(c.c0z, line.along.z, accuracy: 1e-5)
        }
        XCTAssertEqual(total, 54)
    }

    /// The eight pagodas, each at its own place, all on the one level of
    /// their precinct (decision 2211), none turned.
    func testTheEightPagodas() throws {
        let (builder, frame) = try laid(.pagodas)
        let laid = instances(builder)
        XCTAssertEqual(laid.count, 8)
        XCTAssertEqual(Set(laid.map(\.prototype)), [try XCTUnwrap(Map3DLandmarkPrototypes.index(of: "fgs-pagoda"))])
        for pagoda in Self.pagodas {
            let place = frame.worldPosition(latitude: pagoda.latitude, longitude: pagoda.longitude)
            let at = builder.point(x: place.x, y: place.y, height: 0)
            let stands = try XCTUnwrap(laid.first { $0.foot.x == at.x && $0.foot.z == at.z }, pagoda.id)
            XCTAssertEqual(stands.turn, 0, pagoda.id)
            XCTAssertEqual(stands.foot.y, try XCTUnwrap(builder.state.landmarks.placedGround[pagoda.id]), pagoda.id)
        }
        for stands in laid { XCTAssertEqual(stands.foot.y, 60.5 - Map3DFoGuangShan.sink, accuracy: 0.001, "the walks' ramps meet every one") }
    }

    /// Drawn as instances the scene is what it was with their copies: every
    /// triangle, near and far, to the bit; each chunk's box, its city's
    /// tops (what is seen through), the roofs the boats keep clear of, the
    /// colours kept out of the look, the ground kept clear of buildings and
    /// the triangles counted.
    func testTheyDrawAsTheirCopiesDid() throws {
        for place in Place.allCases {
            let on = try laid(place).builder, off = try laid(place, instancing: false).builder
            XCTAssertTrue(instances(off).isEmpty)
            XCTAssertEqual(on.keptColours, off.keptColours)
            XCTAssertEqual(on.state.landmarks.keptColours, off.state.landmarks.keptColours)
            XCTAssertEqual(on.state.landmarks.landmarkPlans, off.state.landmarks.landmarkPlans)
            XCTAssertEqual(on.state.landmarks.placedGround, off.state.landmarks.placedGround)
            let instanced = on.chunks(), copied = off.chunks()
            XCTAssertEqual(instanced.map(\.column), copied.map(\.column))
            XCTAssertEqual(instanced.map(\.row), copied.map(\.row))
            XCTAssertEqual(instanced.reduce(0) { $0 + $1.landmarks.count }, place.counts.values.reduce(0, +))
            for (a, b) in zip(instanced, copied) {
                let name = "\(place) \(a.column),\(a.row)"
                XCTAssertTrue(b.landmarks.isEmpty)
                for full in [true, false] {
                    var drawn = full ? a.mesh : a.far
                    drawn.append(Map3DLandmarkPrototypes.copies(of: a.landmarks, full: full))
                    XCTAssertTrue(triangles(drawn) == triangles(full ? b.mesh : b.far), "\(name), \(full ? "near" : "far")")
                }
                XCTAssertEqual(a.minimum, b.minimum, name)
                XCTAssertEqual(a.maximum, b.maximum, name)
                XCTAssertEqual(a.cityTops, b.cityTops, name)
                XCTAssertEqual(a.triangleCount, b.triangleCount, name)
                XCTAssertEqual(a.farTriangleCount, b.farTriangleCount, name)
                XCTAssertEqual(a.farIsEmpty, b.farIsEmpty, name)
                func roofs(_ chunk: Map3DScene.Chunk) -> Set<Map3DScene.DrawnWater.Roof> {
                    var roofs: Set<Map3DScene.DrawnWater.Roof> = []
                    Map3DScene.DrawnWater.read(chunk, ground: { _ in }, roof: { roofs.insert($0) })
                    return roofs
                }
                XCTAssertEqual(roofs(a), roofs(b), name)
            }
        }
    }

    /// The instanced vertex stage puts every corner where the copy has it:
    /// the packed record's columns times the shared mesh's place, plus its
    /// foot (`map3dInstancePoint`), its normal turned the same way.
    func testTheRecordTheShaderReads() throws {
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.stride, 56)
        for place in Place.allCases {
            for instance in instances(try laid(place).builder) {
                let r = instance.packed, mesh = Map3DLandmarkPrototypes.all[instance.prototype].far
                XCTAssertEqual(r.stripeRGBA, 0x00FF_FFFF, "white and unlit")
                XCTAssertEqual(r.flags, 0)
                for (v, copy) in zip(mesh.vertices, instance.placed(mesh).vertices) {
                    XCTAssertEqual(r.c0x * v.x + r.c1x * v.y + r.c2x * v.z + r.c3x, copy.x, accuracy: 1e-3)
                    XCTAssertEqual(r.c0y * v.x + r.c1y * v.y + r.c2y * v.z + r.c3y, copy.y, accuracy: 1e-3)
                    XCTAssertEqual(r.c0z * v.x + r.c1z * v.y + r.c2z * v.z + r.c3z, copy.z, accuracy: 1e-3)
                    XCTAssertEqual(r.c0x * v.nx + r.c1x * v.ny + r.c2x * v.nz, copy.nx, accuracy: 1e-5)
                    XCTAssertEqual(r.c0y * v.nx + r.c1y * v.ny + r.c2y * v.nz, copy.ny, accuracy: 1e-5)
                    XCTAssertEqual(r.c0z * v.nx + r.c1z * v.ny + r.c2z * v.nz, copy.nz, accuracy: 1e-5)
                }
            }
        }
    }

    /// In full close by, the far mesh from afar: a chunk's runs are a draw
    /// a prototype, and a coarse chunk (decision 368) has the far one alone.
    func testNearAndFar() throws {
        let chunks = try laid(.xiluo).builder.chunks()
        var near = 0, far = 0
        for chunk in chunks where !chunk.landmarks.isEmpty {
            let runs = Map3DLandmarkRuns(chunk.landmarks)
            XCTAssertEqual(runs.instances.count, chunk.landmarks.count)
            XCTAssertEqual(runs.runs.map(\.prototype), Set(chunk.landmarks.map(\.prototype)).sorted())
            for run in runs.runs {
                XCTAssertEqual(Array(runs.instances[run.first..<(run.first + run.count)]), chunk.landmarks.filter { $0.prototype == run.prototype }.map(\.packed))
            }
            XCTAssertEqual(runs.nearTriangles, runs.runs.reduce(0) { $0 + $1.count * Map3DLandmarkPrototypes.all[$1.prototype].near.triangleCount })
            XCTAssertEqual(runs.farTriangles, runs.runs.reduce(0) { $0 + $1.count * Map3DLandmarkPrototypes.all[$1.prototype].far.triangleCount })
            XCTAssertLessThanOrEqual(runs.runs.count, 3, "at most a draw a prototype")
            near += runs.nearTriangles
            far += runs.farTriangles
        }
        XCTAssertEqual(near, Map3DTrussBridge.xiluo.nearTriangles)
        XCTAssertEqual(far, Map3DTrussBridge.xiluo.pieces.reduce(0) { $0 + Map3DTrussBridge.xiluo.model($1.model, full: false).indices.count / 3 })
        XCTAssertEqual(Map3DLandmarkRuns([]).runs, [])

        let on = try laid(.xiluo, coarse: true).builder, off = try laid(.xiluo, instancing: false, coarse: true).builder
        XCTAssertEqual(on.state.sharedLandmarks.nearTriangles, 0)
        XCTAssertEqual(on.state.sharedLandmarks.farTriangles, far)
        for (a, b) in zip(on.chunks(), off.chunks()) {
            XCTAssertTrue(a.coarse && b.coarse)
            XCTAssertEqual(a.minimum, b.minimum)
            XCTAssertEqual(a.maximum, b.maximum)
            XCTAssertEqual(a.cityTops, b.cityTops)
            XCTAssertEqual(a.triangleCount, b.triangleCount)
            XCTAssertEqual(a.farTriangleCount, b.farTriangleCount)
        }
    }

    /// The layer report counts them as it counted their copies.
    func testTheLayerReportCountsThem() throws {
        var on = try laid(.pagodas).builder, off = try laid(.pagodas, instancing: false).builder
        on.mark("landmarks")
        off.mark("landmarks")
        XCTAssertEqual(on.layers, off.layers)
        XCTAssertFalse(on.layers.isEmpty)
    }

    /// A chunk built apart (``Map3DScene/Builder/takeChunks(keeping:)``)
    /// holds the instances the whole build's does, and lets the rest go;
    /// one that let go of its meshes (decision 1863) keeps them.
    func testChunksTakenApart() throws {
        let builder = try laid(.dashu).builder
        for chunk in builder.chunks() where !chunk.landmarks.isEmpty {
            var apart = builder
            let taken = apart.takeChunks(keeping: [Map3DScene.ChunkKey(column: chunk.column, row: chunk.row)])
            XCTAssertEqual(taken.count, 1)
            XCTAssertEqual(taken.first?.landmarks, chunk.landmarks)
            XCTAssertEqual(taken.first?.minimum, chunk.minimum)
            XCTAssertEqual(taken.first?.maximum, chunk.maximum)
            XCTAssertTrue(apart.state.sharedLandmarks.instances.isEmpty, "the rest let go")
            var letGo = chunk
            letGo.letGoOfMeshes(keeping: Map3DScene.DrawnWater.Faces())
            XCTAssertEqual(letGo.landmarks, chunk.landmarks)
            XCTAssertEqual(letGo.triangleCount, chunk.triangleCount)
        }
    }

    /// Off, on a map under snow (whose roofs the snow covers) or for a
    /// model with no shared mesh, nothing is laid as an instance.
    func testWhereTheyAreCopied() throws {
        var (off, _) = try laid(.xiluo, instancing: false)
        XCTAssertFalse(off.addSharedLandmark("tw-xiluo-span", foot: .zero, turn: 0, at: .zero))
        var (on, _) = try laid(.xiluo)
        XCTAssertFalse(on.addSharedLandmark("tw-xiluo-road", foot: .zero, turn: 0, at: .zero))
        XCTAssertTrue(on.addSharedLandmark("tw-xiluo-span", foot: .zero, turn: 0, at: .zero))
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        let snowy = GameWorld.newOverseasGame(ground)
        var north = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: snowy.bounds), world: snowy)
        XCTAssertTrue(north.look.snow, "the measure: a map under snow")
        XCTAssertFalse(north.addSharedLandmark("tw-xiluo-span", foot: .zero, turn: 0, at: .zero))
    }

    /// Decision 2267: a chunk's own meshes, with the landmarks copied into
    /// them where they stand, go to the GPU with each vertex once and draw
    /// the triangles they did, in the order the chunk's index ranges count
    /// on (``Map3DScene/Chunk/baseIndexCount``, its far levels).
    func testAChunksMeshesKeepTheirTriangles() throws {
        let chunks = try laid(.pagodas).builder.chunks()
        var before = 0, after = 0, compacted = 0
        for chunk in chunks {
            for (mesh, name) in [(chunk.mesh, "mesh"), (chunk.far, "far"), (chunk.close, "close"), (chunk.standIn, "standIn"),
                                 (chunk.shadows, "shadows"), (chunk.facade, "facade")] where !mesh.isEmpty {
                let plain = Map3DPackedMesh(mesh, welding: false), welded = Map3DPackedMesh(mesh)
                XCTAssertEqual(welded.indices.count, plain.indices.count)
                XCTAssertNil(plain.indices.indices.first {
                    !plain.vertices[Int(plain.indices[$0])].hasSameBits(as: welded.vertices[Int(welded.indices[$0])])
                }, "\(chunk.column),\(chunk.row) \(name)")
                // Decision 2302: and at 24 bytes a vertex, its place apart.
                let compact = Map3DCompactMesh(mesh)
                XCTAssertNil(plain.indices.indices.first {
                    let at = Int(compact.indices[$0]), was = plain.vertices[Int(plain.indices[$0])]
                    let place = compact.vertices[at].textured == 0 ? SIMD2(0, 0) : compact.places[at]
                    return compact.vertices[at] != Map3DCompactVertex(was) || place.x.bitPattern != was.u.bitPattern || place.y.bitPattern != was.v.bitPattern
                }, "\(chunk.column),\(chunk.row) \(name), 24 bytes")
                before += plain.gpuBytes
                after += welded.gpuBytes
                compacted += compact.gpuBytes
            }
        }
        XCTAssertGreaterThan(chunks.reduce(0) { $0 + $1.far.triangleCount }, 4_000, "the measure: Fo Guang Shan's main hall copied into them")
        XCTAssertLessThan(after, before)
        XCTAssertLessThan(compacted, after)
        print("PACKED-MESH-2267 Fo Guang Shan's chunks: \(before) bytes, \(after) with each vertex once, \(compacted) at 24 bytes (decision 2302)")
    }

    /// What it saves on the GPU, by the landmarks' budget's count (32 bytes
    /// a packed vertex, each once since decision 2267, 4 an index, 56 an
    /// instance; decision 2302: 24 a vertex in the copies, laid into their
    /// chunks; `testTheBudgets`): six models once each and 62 records in
    /// the place of 62 copies.
    func testTheMemoryItSaves() throws {
        func bytes(_ mesh: Map3DMesh) -> Int { Map3DPackedMesh(mesh).budgetBytes }
        var copies = 0, shared = 0, records = 0
        for place in Place.allCases {
            for (name, count) in place.counts {
                let prototype = Map3DLandmarkPrototypes.all[try XCTUnwrap(Map3DLandmarkPrototypes.index(of: name))]
                copies += count * (Map3DCompactMesh(prototype.near).budgetBytes + Map3DCompactMesh(prototype.far).budgetBytes)
                shared += bytes(prototype.near) + bytes(prototype.far)
                records += count * MemoryLayout<Map3DPackedInstance>.stride
            }
        }
        XCTAssertEqual(records, 62 * 56)
        XCTAssertEqual(copies, 5_048_304)
        XCTAssertEqual(shared, 517_480)
        XCTAssertEqual(copies - shared - records, 4_527_352, "4.53 MB")
    }
}
