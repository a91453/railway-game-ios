// Decision 1437 (PREP-B G06-A): the kit layouts decision 1134 stands on
// the city's civic and factory lots (``Map3DScene/Builder/CityKitLayout``:
// schools, clinics, offices, fire stations, the works yard) are drawn
// close up as instances of one shared prototype each, not as a copy of
// every model in each chunk's closest detail (``Map3DScene/Chunk/close``).
// A lot keeps its paving, its wall, its boxes from farther and its ground
// shadows as before; only the models close up become a record of which
// prototype stands where, facing which way (``Map3DCityKitInstance``).
//
// The prototypes are drawn by the street furniture's instanced vertex
// stage (decision 230's `Map3DInstance`, 56 bytes), which places each
// vertex as ``Map3DMesh/append(_:at:forward:)`` placed it. That stage
// keeps a vertex's colour, its glow and nothing of a pattern or texture,
// so only a prototype whose every vertex is plain or glowing and opaque
// is drawn so (``Map3DCityKitPrototypes/Prototype/instanceable``); any
// other, and any whose colours the scene keeps out of the model look
// (``Map3DScene/Builder/keptColours``), is copied into the closest detail
// as before (``Map3DScene/Builder/CityKitState/take(_:keeping:into:)``).
// ``Map3DCityKitPrototypes/useInstancedPrototypes`` turns the whole of it
// off.

/// Decision 1437: one kit layout standing close up: its prototype
/// (``Map3DCityKitPrototypes/all``), its foot and the way its front faces,
/// as ``Map3DMesh/append(_:at:forward:)`` reads them.
public struct Map3DCityKitInstance: Equatable, Sendable {
    public let prototype: Int
    public let base: Map3DPoint
    public let forward: Map3DPoint

    public init(prototype: Int, base: Map3DPoint, forward: Map3DPoint) {
        self.prototype = prototype
        self.base = base
        self.forward = forward
    }

    /// Its front made level and a metre long, as ``Map3DMesh/append(_:at:forward:)``
    /// makes it.
    public var along: Map3DPoint { Map3DPoint(forward.x, 0, forward.z).normalized ?? Map3DPoint(1, 0, 0) }

    /// The prototype's point `p` (+x its front, +y up, +z its right) where
    /// this instance stands, worked out as ``Map3DMesh/append(_:at:forward:)``
    /// works it out.
    func placed(_ p: Map3DPoint) -> Map3DPoint {
        let along = self.along, right = along.cross(.up)
        return base + (along * p.x + Map3DPoint(0, p.y, 0) + right * p.z)
    }

    /// The record the instanced vertex stage reads: its columns the front,
    /// up, the right and the foot (so a vertex lands where
    /// ``Map3DMesh/append(_:at:forward:)`` put it and its normal turns the
    /// same way), white and unlit (every vertex of an instanceable
    /// prototype is opaque, so its own colour shows), no paint swapped.
    public var packed: Map3DPackedInstance {
        let along = self.along, right = along.cross(.up)
        let instance = Map3DInstance(model: prototype,
                                     transform: [along.x, along.y, along.z, 0, 0, 1, 0, 0, right.x, right.y, right.z, 0, base.x, base.y, base.z, 1],
                                     stripe: (1, 1, 1))
        return Map3DPackedInstance(instance)
    }
}

/// Decision 1437: the city's kit layouts as prototypes, one shared mesh
/// each, numbered as ``Map3DScene/Builder/cityKitLayouts``.
public enum Map3DCityKitPrototypes {
    /// Whether the city's kit layouts are drawn as instances of their
    /// prototypes; `false` copies each into its chunk's closest detail, as
    /// before decision 1437.
    public static let useInstancedPrototypes = true

    /// One prototype: its mesh as the closest detail draws it, and what
    /// the builder needs to know of it.
    public struct Prototype: Sendable {
        /// Its models in the closest detail's look (``Map3DLook/close``),
        /// no colour kept out of it.
        public let mesh: Map3DMesh
        /// What the builder asks of it, without its mesh.
        let facts: Facts

        /// Whether the instanced vertex stage draws it as the chunk's own
        /// draws its copy: every vertex plain or glowing, opaque, with no
        /// texture place.
        public var instanceable: Bool { facts.instanceable }
        var colours: Set<UInt32> { facts.colours }

        public var triangleCount: Int { mesh.triangleCount }

        /// The bytes its vertex and index buffers take on the GPU
        /// (``Map3DPackedMesh``, 16-bit indices where they fit).
        public var gpuBytes: Int { Map3DPackedMesh(mesh).gpuBytes }

        init(_ raw: Map3DMesh) {
            var looked = raw
            Map3DLook.restyle(&looked, strength: Map3DLook.close)
            mesh = looked
            facts = Facts(
                instanceable: !raw.isEmpty && looked.vertices.allSatisfy(Self.drawnByInstance),
                triangleCount: looked.triangleCount,
                colours: Set(raw.vertices.map(\.color)),
                outline: Self.outline(of: raw.vertices),
                low: raw.vertices.map(\.y).min() ?? 0,
                high: raw.vertices.map(\.y).max() ?? 0
            )
        }

        /// Whether the instanced vertex stage passes `vertex` on as the
        /// chunk's packed vertex stage does: a plain or glowing layer (it
        /// sets every other to plain), no texture place, and an opaque
        /// colour (it mixes in the instance's colour by the alpha).
        static func drawnByInstance(_ vertex: Map3DVertex) -> Bool {
            (vertex.layer == Map3DVertex.plain || vertex.layer == Map3DVertex.glowing)
                && vertex.u == 0 && vertex.v == 0 && vertex.color >> 24 == 0xFF
        }

        /// The convex outline of `vertices` seen from above, its corners
        /// (Andrew's monotone chain): whatever way an instance turns, its
        /// furthest points east, west, north and south are among them.
        static func outline(of vertices: [Map3DVertex]) -> [Map3DPoint] {
            var points: [Map3DPoint] = []
            var seen = Set<Map3DPoint>()
            for vertex in vertices {
                let point = Map3DPoint(vertex.x, 0, vertex.z)
                if seen.insert(point).inserted { points.append(point) }
            }
            points.sort { $0.x < $1.x || ($0.x == $1.x && $0.z < $1.z) }
            guard points.count > 2 else { return points }
            func turn(_ o: Map3DPoint, _ a: Map3DPoint, _ b: Map3DPoint) -> Float { (a.x - o.x) * (b.z - o.z) - (a.z - o.z) * (b.x - o.x) }
            var lower: [Map3DPoint] = [], upper: [Map3DPoint] = []
            for point in points {
                while lower.count >= 2, turn(lower[lower.count - 2], lower[lower.count - 1], point) <= 0 { lower.removeLast() }
                lower.append(point)
            }
            for point in points.reversed() {
                while upper.count >= 2, turn(upper[upper.count - 2], upper[upper.count - 1], point) <= 0 { upper.removeLast() }
                upper.append(point)
            }
            return Array(lower.dropLast() + upper.dropLast())
        }
    }

    /// Decision 2361: what the builder asks of a prototype, kept when its
    /// mesh is let go of, so that laying a lot does not make it again.
    struct Facts: Sendable {
        let instanceable: Bool
        let triangleCount: Int
        /// Its colours before the look, for the colours a scene keeps
        /// (``Map3DScene/Builder/keptColours``).
        let colours: Set<UInt32>
        /// The corners of its outline seen from above (+x, +z; y 0), and
        /// how low and high it reaches, for an instance's exact box.
        let outline: [Map3DPoint]
        let low: Float
        let high: Float
    }

    private static let cache = Map3DEvictableCache<Prototype, Facts>(
        count: Map3DScene.Builder.cityKitLayouts.count, make: { Prototype(Map3DScene.Builder.cityKitLayouts[$0].mesh) }, facts: \.facts
    )

    /// Every prototype, at its layout's place in ``Map3DScene/Builder/cityKitLayouts``,
    /// each made when it is first read here (decision 2361).
    public static let all = Map3DPrototypeList(cache)

    static func facts(_ prototype: Int) -> Facts { cache.facts(prototype) }

    /// Decision 2361: lets go of the meshes held, when memory runs short:
    /// those drawn are on the GPU. The next read is made again, the same.
    public static func evictCachedPrototypes() { cache.evict() }

    /// The prototypes held now (for the tests).
    static var cachedIndices: [Int] { cache.held }

    /// Whether prototype `index` is drawn as instances.
    static func instanceable(_ index: Int) -> Bool {
        all.indices.contains(index) && facts(index).instanceable
    }

    /// The smallest box round `instance` as it is drawn: the box round its
    /// copy (``Map3DMesh/bounds``), to the float's last place. `nil` for
    /// a prototype there is none of.
    public static func bounds(of instance: Map3DCityKitInstance) -> (min: Map3DPoint, max: Map3DPoint)? {
        guard all.indices.contains(instance.prototype) else { return nil }
        let prototype = facts(instance.prototype)
        guard let first = prototype.outline.first else { return nil }
        var low = instance.placed(first), high = low
        for corner in prototype.outline.dropFirst() {
            let p = instance.placed(corner)
            low = Map3DPoint(min(low.x, p.x), low.y, min(low.z, p.z))
            high = Map3DPoint(max(high.x, p.x), high.y, max(high.z, p.z))
        }
        low.y = instance.base.y + prototype.low
        high.y = instance.base.y + prototype.high
        return (low, high)
    }

    /// The triangles `instances` draw.
    public static func triangles(of instances: [Map3DCityKitInstance]) -> Int {
        instances.reduce(0) { $0 + (all.indices.contains($1.prototype) ? facts($1.prototype).triangleCount : 0) }
    }
}

/// Decision 1437: a chunk's kit buildings as the renderer keeps them: their
/// records sorted by prototype (in the order they were laid within one),
/// and where each prototype's run of them starts. The frame gathers every
/// chunk's runs into one ``Map3DPropBatch`` (its `model` the prototype),
/// a draw a prototype, as the street furniture's.
public struct Map3DCityKitRuns: Equatable, Sendable {
    public struct Run: Equatable, Sendable {
        public let prototype: Int
        public let first: Int
        public let count: Int
    }

    public let instances: [Map3DPackedInstance]
    public let runs: [Run]
    /// The triangles all of them draw.
    public let triangles: Int

    public init(_ kits: [Map3DCityKitInstance]) {
        let sorted = kits.indices.sorted { (kits[$0].prototype, $0) < (kits[$1].prototype, $1) }.map { kits[$0] }
        var runs: [Run] = []
        var first = 0
        while first < sorted.count {
            var end = first + 1
            while end < sorted.count, sorted[end].prototype == sorted[first].prototype { end += 1 }
            runs.append(Run(prototype: sorted[first].prototype, first: first, count: end - first))
            first = end
        }
        instances = sorted.map(\.packed)
        self.runs = runs
        triangles = Map3DCityKitPrototypes.triangles(of: kits)
    }

    /// This chunk's runs for the frame's batch, its buffer at `source` in
    /// the frame's list of them, added to `batch`.
    public func add(to batch: inout [Map3DPropBatch.Run], source: Int) {
        for run in runs { batch.append(Map3DPropBatch.Run(source: source, model: run.prototype, first: run.first, count: run.count)) }
    }
}

extension Map3DScene.Builder {
    /// Decision 1437: the kit layouts laid as instances, by chunk.
    struct CityKitState {
        /// Whether a kit layout is laid as an instance of its prototype
        /// where it can be (``Map3DCityKitPrototypes/useInstancedPrototypes``;
        /// the tests turn it off to compare).
        var instancing = Map3DCityKitPrototypes.useInstancedPrototypes
        var instances: [ChunkKey: [Map3DCityKitInstance]] = [:]
        /// The triangles laid so, for the layer report (``mark(_:)``).
        var triangles = 0

        /// `key`'s instances whose prototype's colours `keeping` leaves to
        /// the look; the others copied into `close` (before the look, which
        /// keeps their kept colours as it would have), in the order laid.
        mutating func take(_ key: ChunkKey, keeping: Set<UInt32>, into close: inout Map3DMesh) -> [Map3DCityKitInstance] {
            guard let laid = instances.removeValue(forKey: key) else { return [] }
            var drawn: [Map3DCityKitInstance] = []
            drawn.reserveCapacity(laid.count)
            for instance in laid {
                if keeping.isEmpty || Map3DCityKitPrototypes.facts(instance.prototype).colours.isDisjoint(with: keeping) {
                    drawn.append(instance)
                } else {
                    close.append(Map3DScene.Builder.cityKitLayouts[instance.prototype].mesh, at: instance.base, forward: instance.forward)
                }
            }
            return drawn
        }
    }

    /// Decision 1437: lays `layout`'s models close up as an instance of its
    /// prototype standing on `base`, its front along `forward`; `false`
    /// where it is to be copied into the closest detail instead (instancing
    /// off, a layout with no prototype, or one the instanced stage does not
    /// draw as it is). As ``mesh(at:_:)``, nothing in a coarse chunk.
    mutating func addCityKitInstance(_ layout: CityKitLayout, base: Map3DPoint, forward: Map3DPoint) -> Bool {
        guard state.cityKits.instancing, let prototype = layout.prototype, Map3DCityKitPrototypes.instanceable(prototype) else { return false }
        let key = key(of: base)
        // Decision 368: none of the city in full in a coarse chunk.
        guard !isCoarse(key) else { return true }
        state.cityKits.instances[key, default: []].append(Map3DCityKitInstance(prototype: prototype, base: base, forward: forward))
        state.cityKits.triangles += Map3DCityKitPrototypes.facts(prototype).triangleCount
        return true
    }

    /// Decision 1437: `instances` copied as the closest detail held them
    /// before the look, as decision 1134 laid them (for the tests).
    static func cityKitCopies(_ instances: [Map3DCityKitInstance]) -> Map3DMesh {
        var mesh = Map3DMesh()
        for instance in instances {
            mesh.append(cityKitLayouts[instance.prototype].mesh, at: instance.base, forward: instance.forward)
        }
        return mesh
    }

    /// Decision 1437: the closest detail laid so far by chunk, with the kit
    /// layouts laid as instances copied in after it (for the tests that
    /// look at what is drawn close up, whichever way it is kept).
    var closeMeshesWithCityKits: [ChunkKey: Map3DMesh] {
        var meshes = closeMeshes
        for (key, instances) in state.cityKits.instances {
            meshes[key, default: Map3DMesh()].append(Self.cityKitCopies(instances))
        }
        return meshes
    }
}
