import Foundation

/// Decision 1212: cross-chunk batch range planning for instanced distant city
/// boxes (``Map3DBoxInstance``) in both the main pass and the sun shadow pass.
///
/// Main-pass boxes stay in caller-supplied front-to-back order (`visibleNearest`)
/// and split into at most one solid batch (`.farBoxSolid`) and one see-through
/// batch (`.farBoxSeeThrough`), keeping brand-new revealing chunks (0.28 s) in
/// a separate fallback list. Sun-pass boxes gather all non-detailed chunks
/// eligible at `sunLevel` into one `.farBoxShadow` batch (1 draw call).
public enum Map3DFarBoxBatch {
    /// A chunk's pre-filtered distant box range.
    public struct Entry: Equatable, Sendable {
        public let source: Int
        /// Decision 1418: the first box of `source`'s buffer it draws (0:
        /// the city's; the tree clumps start after them).
        public let first: Int
        public let count: Int
        public let triangles: Int
        public let seen: Bool
        public let reveal: Float

        public init(source: Int, first: Int = 0, count: Int, triangles: Int, seen: Bool = false, reveal: Float = 1) {
            self.source = source
            self.first = first
            self.count = count
            self.triangles = triangles
            self.seen = seen
            self.reveal = reveal
        }
    }

    /// A chunk's distant box metadata before threshold filtering (`farLevel` / `sunLevel`).
    public struct ChunkSlice: Equatable, Sendable {
        public let source: Int
        public let detailed: Bool
        public let share: Map3DSceneBudget.Share
        public let farLevels: [Map3DFarDetail.Counts]
        public let hasBoxes: Bool
        public let seen: Bool
        public let reveal: Float

        public init(
            source: Int,
            detailed: Bool,
            share: Map3DSceneBudget.Share,
            farLevels: [Map3DFarDetail.Counts],
            hasBoxes: Bool,
            seen: Bool = false,
            reveal: Float = 1
        ) {
            self.source = source
            self.detailed = detailed
            self.share = share
            self.farLevels = farLevels
            self.hasBoxes = hasBoxes
            self.seen = seen
            self.reveal = reveal
        }

        /// Returns the active box entry at `level`, or `nil` when the chunk draws
        /// full detail, ground-only/nothing, or zero boxes at `level`.
        public func entry(at level: Int) -> Entry? {
            guard !detailed, share < .ground, hasBoxes, farLevels.indices.contains(level) else { return nil }
            let counts = farLevels[level]
            guard counts.boxes > 0 else { return nil }
            return Entry(source: source, count: counts.boxes, triangles: counts.boxTriangles, seen: seen, reveal: reveal)
        }
    }

    /// One contiguous slice of `Map3DBoxInstance`s copied from `source`'s buffer.
    public struct Piece: Equatable, Sendable {
        public let source: Int
        /// Decision 1418: the first box of `source`'s buffer copied.
        public let first: Int
        public let count: Int

        public init(source: Int, first: Int = 0, count: Int) {
            self.source = source
            self.first = first
            self.count = count
        }
    }

    /// One merged draw batch of distant boxes.
    public struct Group: Equatable, Sendable {
        public let pieces: [Piece]
        public let instanceCount: Int
        public let triangleCount: Int

        public static let empty = Group(pieces: [], instanceCount: 0, triangleCount: 0)

        public var isEmpty: Bool { instanceCount == 0 }
        public var byteCount: Int { instanceCount * MemoryLayout<Map3DBoxInstance>.stride }

        public init(pieces: [Piece], instanceCount: Int, triangleCount: Int) {
            self.pieces = pieces
            self.instanceCount = instanceCount
            self.triangleCount = triangleCount
        }
    }

    /// Main-pass partition of distant city boxes.
    public struct MainPlan: Equatable, Sendable {
        public let solid: Group
        public let seeThrough: Group
        public let revealing: [Entry]
        public var isEmpty: Bool { solid.isEmpty && seeThrough.isEmpty && revealing.isEmpty }
    }

    /// Partitions main-pass `entries` into one solid batch, transient revealing
    /// chunks (if `allowsReveal`), and one see-through batch.
    public static func mainPlan(_ entries: [Entry], allowsReveal: Bool = true) -> MainPlan {
        var solidPieces: [Piece] = []
        var solidCount = 0
        var solidTriangles = 0
        var seePieces: [Piece] = []
        var seeCount = 0
        var seeTriangles = 0
        var revealing: [Entry] = []

        for entry in entries where entry.count > 0 {
            if entry.seen {
                seePieces.append(Piece(source: entry.source, first: entry.first, count: entry.count))
                seeCount += entry.count
                seeTriangles += entry.triangles
            } else if allowsReveal, entry.reveal < 0.999 {
                revealing.append(entry)
            } else {
                solidPieces.append(Piece(source: entry.source, first: entry.first, count: entry.count))
                solidCount += entry.count
                solidTriangles += entry.triangles
            }
        }
        return MainPlan(
            solid: Group(pieces: solidPieces, instanceCount: solidCount, triangleCount: solidTriangles),
            seeThrough: Group(pieces: seePieces, instanceCount: seeCount, triangleCount: seeTriangles),
            revealing: revealing
        )
    }

    /// Filters `slices` at `farLevel` and partitions them for the main pass.
    public static func mainPlan(from slices: [ChunkSlice], farLevel: Int, allowsReveal: Bool = true) -> MainPlan {
        mainPlan(slices.compactMap { $0.entry(at: farLevel) }, allowsReveal: allowsReveal)
    }

    /// Merges all `entries` into one sun-shadow batch.
    public static func shadowGroup(_ entries: [Entry]) -> Group {
        var pieces: [Piece] = []
        var count = 0
        var triangles = 0
        for entry in entries where entry.count > 0 {
            pieces.append(Piece(source: entry.source, first: entry.first, count: entry.count))
            count += entry.count
            triangles += entry.triangles
        }
        return Group(pieces: pieces, instanceCount: count, triangleCount: triangles)
    }

    /// Filters `slices` at `sunLevel` and merges them into one sun-shadow batch.
    public static func shadowGroup(from slices: [ChunkSlice], sunLevel: Int) -> Group {
        shadowGroup(slices.compactMap { $0.entry(at: sunLevel) })
    }
}

/// Decision 1212: cross-chunk batching for `Map3DSignIn` (64 B / 16 floats per
/// instance) shared by both the opaque sign pass and the additive night sign-glow
/// pass (`signBatch`, 1 draw call each).
public enum Map3DSignBatch {
    public struct Entry: Equatable, Sendable {
        public let source: Int
        public let count: Int

        public init(source: Int, count: Int) {
            self.source = source
            self.count = count
        }
    }

    public struct Piece: Equatable, Sendable {
        public let source: Int
        public let count: Int

        public init(source: Int, count: Int) {
            self.source = source
            self.count = count
        }
    }

    public struct Plan: Equatable, Sendable {
        public let pieces: [Piece]
        public let instanceCount: Int

        public var isEmpty: Bool { instanceCount == 0 }
        public var triangleCount: Int { instanceCount * 2 }
        public var byteCount: Int { instanceCount * Map3DSign.stride }

        public init(_ entries: [Entry]) {
            var pieces: [Piece] = []
            var total = 0
            for entry in entries where entry.count > 0 {
                pieces.append(Piece(source: entry.source, count: entry.count))
                total += entry.count
            }
            self.pieces = pieces
            instanceCount = total
        }
    }
}

/// Decision 1212: static chunk metadata classifying whether a `shadows` mesh
/// contains dark ground/AO shadows (`rgb == 0 && alpha > 0`) and/or glowing
/// street light pools (`any(rgb > 0)`), computed once during `makeChunk` so the
/// main render pass skips chunks with only inactive contributions (e.g., pools
/// by day or dark blobs when inactive).
public struct Map3DShadowKinds: Equatable, Sendable {
    public let hasDarkShadow: Bool
    public let hasLightPool: Bool

    public init(hasDarkShadow: Bool, hasLightPool: Bool) {
        self.hasDarkShadow = hasDarkShadow
        self.hasLightPool = hasLightPool
    }

    public init(mesh: Map3DMesh) {
        guard !mesh.isEmpty else {
            hasDarkShadow = false
            hasLightPool = false
            return
        }
        var dark = false
        var pool = false
        for vertex in mesh.vertices {
            let rgb = vertex.color & 0x00FF_FFFF
            if rgb != 0 {
                pool = true
            } else if (vertex.color >> 24) > 0 {
                dark = true
            }
            if dark && pool { break }
        }
        hasDarkShadow = dark
        hasLightPool = pool
    }

    /// Whether any visible geometry in this mesh contributes when dark shadows
    /// (`uniforms.shade.x > 0`) and/or light pools (`uniforms.shade.y > 0`) are
    /// active this frame.
    public func draws(darkShadowsActive: Bool, lightPoolsActive: Bool) -> Bool {
        (darkShadowsActive && hasDarkShadow) || (lightPoolsActive && hasLightPool)
    }
}
