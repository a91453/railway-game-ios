// Decision 1989: the landmarks made of one model many times over (the 54
// pieces of the two long truss bridges, decision 1033, and Fo Guang Shan's
// eight pagodas, decision 1018) are drawn as instances of one shared mesh
// each, near and far, not as a copy of the model in every chunk they
// stand in (``Map3DScene/Chunk/mesh``, ``Map3DScene/Chunk/far``). A chunk
// keeps only which prototype stands where, facing which way
// (``Map3DLandmarkInstance``, 56 bytes on the GPU).
//
// Where each one stands, whether it does (no track within it), the ground
// it keeps clear of buildings and the colours it keeps out of the look are
// worked out as before from its copy, which is then thrown away. The
// instances are drawn by decision 230's instanced vertex stage, as the
// city's kit layouts are (decision 1437), and that stage passes on a
// vertex that is plain or glowing, opaque and without a texture place as
// the chunk's own does: a model with any other vertex, and any landmark
// on a map under snow (which covers its roofs), is copied into its chunk
// as before. ``Map3DLandmarkPrototypes/useSharedMeshes`` turns the whole
// of it off.

import Foundation

/// Decision 1989: one landmark standing on the map as an instance: its
/// prototype (``Map3DLandmarkPrototypes/all``), the point its model's
/// middle and foot stand on, and the degrees it is turned about the up
/// axis, as ``LandmarkMesh/placed(origin:ground:rotation:)`` reads them.
public struct Map3DLandmarkInstance: Equatable, Sendable {
    public let prototype: Int
    /// Its model's middle, its height the ground its foot stands on.
    public let foot: Map3DPoint
    public let turn: Float
    /// Decision 2236: how much of its modelled length, along its own east, it
    /// takes: a bridge's span between its joints on the map, a hair shorter.
    public let stretch: Float

    public init(prototype: Int, foot: Map3DPoint, turn: Float, stretch: Float = 1) {
        self.prototype = prototype
        self.foot = foot
        self.turn = turn
        self.stretch = stretch
    }

    /// The cosine and sine of its turn.
    private var facing: (c: Float, s: Float) {
        let r = turn * .pi / 180
        return (cos(r), sin(r))
    }

    /// `mesh` (a prototype's, its middle at the origin) where this
    /// instance stands, to the bit where ``LandmarkMesh/placed(origin:ground:rotation:)``
    /// puts the model itself.
    func placed(_ mesh: Map3DMesh) -> Map3DMesh {
        let (c, s) = facing
        return Map3DMesh(vertices: mesh.vertices.map { v in
            let x = v.x * stretch
            return Map3DVertex(Map3DPoint(x * c + v.z * s + foot.x, v.y + foot.y, v.z * c - x * s + foot.z),
                        normal: Map3DPoint(v.nx * c + v.nz * s, v.ny, v.nz * c - v.nx * s),
                        color: v.color, u: v.u, v: v.v, layer: v.layer)
        }, indices: mesh.indices)
    }

    /// The record the instanced vertex stage reads: its columns the way
    /// its model's east, up and south turn, and its foot; white and unlit
    /// (every vertex of an instanceable prototype is opaque, so its own
    /// colour shows), no paint swapped.
    public var packed: Map3DPackedInstance {
        let (c, s) = facing
        return Map3DPackedInstance(Map3DInstance(model: prototype,
                                                 transform: [c * stretch, 0, -s * stretch, 0, 0, 1, 0, 0, s, 0, c, 0, foot.x, foot.y, foot.z, 1],
                                                 stripe: (1, 1, 1)))
    }
}

/// Decision 1989: the landmarks' shared meshes, one near and one far each.
public enum Map3DLandmarkPrototypes {
    /// Whether the repeated landmarks are drawn as instances of their
    /// shared meshes; `false` copies each into its chunk, as before
    /// decision 1989.
    public static let useSharedMeshes = true

    /// One model: its meshes with its middle at the origin and its foot
    /// on 0, as a chunk's own hold them once in the look.
    public struct Prototype: Sendable {
        /// Its near model's name in its mesh file.
        public let name: String
        public let near: Map3DMesh
        public let far: Map3DMesh
        /// Whether the instanced vertex stage draws both as the chunk's
        /// own draws a copy of them.
        public let instanceable: Bool

        init(name: String, near: LandmarkMesh, far: LandmarkMesh) {
            func looked(_ model: LandmarkMesh) -> Map3DMesh {
                var mesh = model.placed(origin: .zero, ground: 0, rotation: 0)
                // Its colours are kept out of the look
                // (``Map3DScene/Builder/keptColours``), which only marks
                // what is a road's.
                Map3DLook.restyle(&mesh, keeping: Set(mesh.vertices.map(\.color)))
                return mesh
            }
            self.name = name
            self.near = looked(near)
            self.far = looked(far)
            instanceable = !self.near.isEmpty && !self.far.isEmpty
                && self.near.vertices.allSatisfy(Map3DCityKitPrototypes.Prototype.drawnByInstance)
                && self.far.vertices.allSatisfy(Map3DCityKitPrototypes.Prototype.drawnByInstance)
        }
    }

    /// Decision 2361: what each prototype is made of: its name, and its
    /// model in full or from afar. Naming them decodes nothing.
    private static let sources: [(name: String, model: @Sendable (_ full: Bool) -> LandmarkMesh)] = {
        func bridge(_ bridge: Map3DTrussBridge, _ names: [String]) -> [(name: String, model: @Sendable (Bool) -> LandmarkMesh)] {
            names.map { name in (name, { @Sendable full in bridge.model(name, full: full) }) }
        }
        return bridge(.xiluo, ["tw-xiluo-span", "tw-xiluo-end", "tw-xiluo-pier"])
            + bridge(.dashu, ["tw-dashu-span", "tw-dashu-pier"])
            + [(Map3DFoGuangShanPagodas.sharedMesh, { @Sendable full in Map3DFoGuangShanPagodas.first.model(full: full) })]
            + [("jp-skygate-truss-span", { @Sendable full in Map3DSkyGateBridge.model("jp-skygate-truss-span", full: full) })]
    }()

    /// Decision 2361: what laying and counting instances asks of a
    /// prototype, kept when its meshes are let go of, so that neither
    /// decodes it again.
    struct Facts: Sendable {
        let instanceable: Bool
        let nearTriangles: Int
        let farTriangles: Int
    }

    private static let cache = Map3DEvictableCache<Prototype, Facts>(count: sources.count, make: { index in
        let source = sources[index]
        return Prototype(name: source.name, near: source.model(true), far: source.model(false))
    }, facts: {
        Facts(instanceable: $0.instanceable, nearTriangles: $0.near.triangleCount, farTriangles: $0.far.triangleCount)
    })

    /// The prototypes: the pieces of 西螺大橋 and 大樹舊鐵橋, Fo Guang
    /// Shan's pagoda, and Sky Gate Bridge R's truss span. Each is decoded
    /// when it is first read here (decision 2361), so a map keeps only its
    /// own.
    public static let all = Map3DPrototypeList(cache)

    static func facts(_ prototype: Int) -> Facts { cache.facts(prototype) }

    /// Decision 2361: lets go of the meshes held, when memory runs short:
    /// those drawn are on the GPU. The next read is decoded again, the same.
    public static func evictCachedPrototypes() { cache.evict() }

    /// The names of the prototypes held now (for the tests).
    static var cachedNames: [String] { cache.held.map { sources[$0].name } }

    /// The prototype called `name`, `nil` for none.
    static func index(of name: String) -> Int? { sources.firstIndex { $0.name == name } }

    /// `instances` copied in turn, in full (`full`) or as from afar, as a
    /// chunk's own mesh would hold them.
    static func copies(of instances: [Map3DLandmarkInstance], full: Bool) -> Map3DMesh {
        var mesh = Map3DMesh()
        for instance in instances where all.indices.contains(instance.prototype) {
            mesh.append(instance.placed(full ? all[instance.prototype].near : all[instance.prototype].far))
        }
        return mesh
    }

    /// The triangles `instances` draw, in full (`full`) or from afar.
    public static func triangles(of instances: [Map3DLandmarkInstance], full: Bool) -> Int {
        instances.reduce(0) { sum, instance in
            guard all.indices.contains(instance.prototype) else { return sum }
            let facts = facts(instance.prototype)
            return sum + (full ? facts.nearTriangles : facts.farTriangles)
        }
    }
}

/// Decision 1989: a chunk's shared landmarks as the renderer keeps them:
/// their records sorted by prototype (in the order they were laid within
/// one), and where each prototype's run of them starts: a draw a run.
public struct Map3DLandmarkRuns: Equatable, Sendable {
    public let instances: [Map3DPackedInstance]
    public let runs: [Map3DCityKitRuns.Run]
    /// The triangles all of them draw in full, and from afar.
    public let nearTriangles: Int
    public let farTriangles: Int

    public init(_ landmarks: [Map3DLandmarkInstance]) {
        let sorted = landmarks.indices.sorted { (landmarks[$0].prototype, $0) < (landmarks[$1].prototype, $1) }.map { landmarks[$0] }
        var runs: [Map3DCityKitRuns.Run] = []
        var first = 0
        while first < sorted.count {
            var end = first + 1
            while end < sorted.count, sorted[end].prototype == sorted[first].prototype { end += 1 }
            runs.append(Map3DCityKitRuns.Run(prototype: sorted[first].prototype, first: first, count: end - first))
            first = end
        }
        instances = sorted.map(\.packed)
        self.runs = runs
        nearTriangles = Map3DLandmarkPrototypes.triangles(of: landmarks, full: true)
        farTriangles = Map3DLandmarkPrototypes.triangles(of: landmarks, full: false)
    }
}

extension Map3DScene.Builder {
    /// Decision 1989: the landmarks laid as instances, by chunk.
    struct SharedLandmarkState {
        /// Whether a landmark with a shared mesh is laid as an instance of
        /// it (``Map3DLandmarkPrototypes/useSharedMeshes``; the tests turn
        /// it off to compare).
        var instancing = Map3DLandmarkPrototypes.useSharedMeshes
        var instances: [ChunkKey: [Map3DLandmarkInstance]] = [:]
        /// The triangles laid so, for the layer report (``mark(_:)``).
        var nearTriangles = 0
        var farTriangles = 0
    }

    /// Decision 1989: lays the landmark model `name` as an instance of its
    /// shared mesh in `anchor`'s chunk, its middle and foot on `foot`,
    /// turned `turn` degrees; `false` where it is to be copied into the
    /// chunk instead (instancing off, a map under snow, a model with no
    /// shared mesh, or one the instanced stage does not draw as it is).
    mutating func addSharedLandmark(_ name: String, foot: Map3DPoint, turn: Float, stretch: Float = 1, at anchor: Map3DPoint) -> Bool {
        guard state.sharedLandmarks.instancing, !look.snow, let prototype = Map3DLandmarkPrototypes.index(of: name) else { return false }
        let facts = Map3DLandmarkPrototypes.facts(prototype)
        guard facts.instanceable else { return false }
        let key = key(of: anchor)
        state.sharedLandmarks.instances[key, default: []].append(Map3DLandmarkInstance(prototype: prototype, foot: foot, turn: turn, stretch: stretch))
        // Decision 368: a coarse chunk shows only its far model.
        if !isCoarse(key) { state.sharedLandmarks.nearTriangles += facts.nearTriangles }
        state.sharedLandmarks.farTriangles += facts.farTriangles
        return true
    }
}
