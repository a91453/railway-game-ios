/// Decision 1320. A plan for an optional layer above the farmland fill.
/// Prepare it once off the foreground path, then build as much of it as
/// the scene can afford after its ground, track and trains.
struct FieldEdgeDeduplicator: Sendable {
    typealias Chunk = Map3DStreaming.Key

    /// A landcover class alone says nothing about individual field boundaries.
    enum Detail: Sendable {
        case landCover
        case parcels
    }

    /// Scene centimetres, x east and z south. Limit either coordinate to
    /// 10,000 km so the line's cross product fits in Int64.
    struct Point: Hashable, Comparable, Sendable {
        let x: Int64
        let z: Int64

        static func < (a: Self, b: Self) -> Bool { (a.x, a.z) < (b.x, b.z) }

        fileprivate var metres: Map3DBaseMap.Point {
            .init(x: Double(x) / 100, z: Double(z) / 100)
        }

        fileprivate static func snapped(_ p: Map3DBaseMap.Point) -> Self? {
            guard abs(p.x) <= 10_000_000, abs(p.z) <= 10_000_000 else { return nil }
            return Self(x: Int64((p.x * 100).rounded()), z: Int64((p.z * 100).rounded()))
        }

        /// Reject a whole malformed ring rather than connecting the two
        /// neighbours of a bad vertex. Repeated closing points are harmless.
        fileprivate static func ring(_ raw: [Map3DBaseMap.Point]) -> [Self]? {
            let points = raw.compactMap(snapped)
            guard points.count == raw.count, points.count >= 3,
                  let first = points.first, let other = points.first(where: { $0 != first }),
                  let base = Edge(first, other) else { return nil }
            let line = Line(base)
            return points.allSatisfy(line.contains) ? nil : points
        }
    }

    struct Edge: Hashable, Comparable, Sendable {
        let a: Point
        let b: Point

        fileprivate init?(_ first: Point, _ last: Point) {
            guard first != last else { return nil }
            a = min(first, last)
            b = max(first, last)
        }

        static func < (lhs: Self, rhs: Self) -> Bool { (lhs.a, lhs.b) < (rhs.a, rhs.b) }

        /// After cutting at chunk lines the midpoint belongs to just one
        /// half-open square. On a seam this picks the east or south chunk,
        /// independently of which neighbours are loaded.
        var owner: Chunk {
            let divisor = 2 * Double(Map3DScene.chunkSize) * 100
            return Chunk(column: Int((Double(a.x + b.x) / divisor).rounded(.down)),
                         row: Int((Double(a.z + b.z) / divisor).rounded(.down)))
        }

        fileprivate func splitAtChunks(into pieces: inout Set<Edge>) {
            let side = Int64(Map3DScene.chunkSize) * 100
            var cuts: [Double] = []
            func crossings(_ from: Int64, _ to: Int64) {
                let low = min(from, to), high = max(from, to)
                var line = Int64((Double(low) / Double(side)).rounded(.down)) * side + side
                while line < high {
                    cuts.append(Double(line - from) / Double(to - from))
                    line += side
                }
            }
            crossings(a.x, b.x)
            crossings(a.z, b.z)
            guard !cuts.isEmpty else {
                pieces.insert(self)
                return
            }
            var start = a
            for t in cuts.sorted() {
                let end = Point(x: Int64((Double(a.x) + t * Double(b.x - a.x)).rounded()),
                                z: Int64((Double(a.z) + t * Double(b.z - a.z)).rounded()))
                if let edge = Edge(start, end) { pieces.insert(edge) }
                start = end
            }
            if let edge = Edge(start, b) { pieces.insert(edge) }
        }
    }

    /// Primitive direction and signed offset identify the infinite line
    /// exactly, including vertical lines and either winding of a ring.
    private struct Line: Hashable {
        let dx: Int64
        let dz: Int64
        let offset: Int64

        init(_ edge: Edge) {
            let x = edge.b.x - edge.a.x, z = edge.b.z - edge.a.z
            var divisor = x, remainder = abs(z)
            while remainder != 0 { (divisor, remainder) = (remainder, divisor % remainder) }
            dx = x / divisor
            dz = z / divisor
            offset = dx * edge.a.z - dz * edge.a.x
        }

        func contains(_ p: Point) -> Bool { dx * p.z - dz * p.x == offset }

        /// On a steep descending line two clipped endpoints can round to
        /// the same x. Keep their order along the original direction.
        func precedes(_ a: Point, _ b: Point) -> Bool {
            if a.x != b.x { return a.x < b.x }
            return dz < 0 ? a.z > b.z : a.z < b.z
        }
    }

    let cameraGeneration: Int
    /// In streaming key order, then endpoint order within each chunk.
    let edges: [Edge]

    /// Pass original parcel rings, including buffered neighbours, in one
    /// scene coordinate system. Clip individual sides to their source tiles.
    /// Closing a clipped polygon here would invent a border along the cut.
    init(areas: [Map3DBaseMap.Area], detail: Detail, cameraGeneration: Int, chunks: Set<Chunk>? = nil) {
        self.cameraGeneration = cameraGeneration
        guard detail == .parcels else {
            edges = []
            return
        }
        var events: [Line: [Point: Int]] = [:]
        for area in areas where area.cover == .farmland {
            func snap(_ value: Double) -> Double { (value * 100).rounded() / 100 }
            let bounds = Map3DBaseMap.Bounds(minX: snap(area.bounds.minX), minZ: snap(area.bounds.minZ),
                                             maxX: snap(area.bounds.maxX), maxZ: snap(area.bounds.maxZ))
            guard bounds.minX < bounds.maxX, bounds.minZ < bounds.maxZ else { continue }
            for ring in area.rings {
                guard let points = Point.ring(ring) else { continue }
                for i in points.indices {
                    guard let side = Edge(points[i], points[(i + 1) % points.count]),
                          let (start, end) = Map3DScene.Builder.clipSegment(side.a.metres, side.b.metres, to: bounds),
                          let a = Point.snapped(start), let b = Point.snapped(end), a != b else { continue }
                    // Rounding a cut to centimetres can change its slope.
                    // Only the original side determines collinearity.
                    let line = Line(side)
                    events[line, default: [:]][a, default: 0] += 1
                    events[line, default: [:]][b, default: 0] -= 1
                }
            }
        }

        // Sweep each line once. Keep even a zero-net event (one side
        // ends and another begins) and never bridge an uncovered gap.
        var pieces = Set<Edge>()
        for (line, changes) in events {
            var depth = 0
            let stops = changes.keys.sorted(by: line.precedes)
            for (a, b) in zip(stops, stops.dropFirst()) {
                depth += changes[a]!
                if depth > 0, let edge = Edge(a, b) { edge.splitAtChunks(into: &pieces) }
            }
        }
        if let chunks { pieces = pieces.filter { chunks.contains($0.owner) } }
        edges = pieces.sorted { ($0.owner, $0) < ($1.owner, $1) }
    }

    private init(cameraGeneration: Int, edges: [Edge]) {
        self.cameraGeneration = cameraGeneration
        self.edges = edges
    }

    /// Decision 1356: the edges owned by `chunks`, in the same order: one
    /// block's share of a plan prepared once for a wider area, as the
    /// initializer's `chunks` gives without sweeping the rings again. A
    /// resumed pass passes the same chunks, so its indices mean the same
    /// edges.
    func restricted(to chunks: Set<Chunk>) -> FieldEdgeDeduplicator {
        FieldEdgeDeduplicator(cameraGeneration: cameraGeneration, edges: edges.filter { chunks.contains($0.owner) })
    }

    enum StopReason: Equatable, Sendable {
        case completed, memoryBudget, timeBudget, staleCameraGeneration
    }

    struct Batch: Sendable {
        let chunk: Chunk
        let mesh: Map3DMesh
        /// Append consecutive batches for this chunk until it is complete.
        let isComplete: Bool
    }

    struct Result: Sendable {
        let cameraGeneration: Int
        let batches: [Batch]
        var preparedChunkCount: Int { batches.count(where: \.isComplete) }
        /// Chunks attempted this pass, including a memory refusal.
        let attemptCount: Int
        let estimatedMemoryBytes: Int
        let stopReason: StopReason
        /// Resume on the same plan only. Stale results have no continuation.
        let nextEdgeIndex: Int?
    }

    /// CPU mesh payload before packing, excluding the reusable edge plan.
    static let bytesPerEdge = 4 * MemoryLayout<Map3DVertex>.stride + 6 * MemoryLayout<UInt32>.stride

    /// Pass the remaining share of Map3DSceneBudget.bytes for this pass,
    /// or zero for ground alone. The caller supplies the deadline check and
    /// camera generation so this value has no clock or shared mutable state.
    /// Check the generation again before publishing a background result.
    /// Decision 1356: `belowRail` is how far under a track line's height
    /// the ground it is laid on lies; a scene keeps its lines at the
    /// rails' top (``Map3DFieldEdges/belowRail``).
    func build(
        from start: Int = 0, memoryBudgetBytes: Int,
        currentCameraGeneration: () -> Int, timeExpired: () -> Bool,
        clearance: Map3DTrackClearance.Grid? = nil,
        belowRail: Float = Map3DTrackClearance.belowRail,
        ground: (Float, Float) -> Float = { _, _ in 0 }
    ) -> Result {
        var index = max(0, start), attempts = 0, bytes = 0
        var batches: [Batch] = []
        var reason = StopReason.completed
        while index < edges.count {
            let chunk = edges[index].owner
            var mesh = Map3DMesh()
            let first = index
            repeat {
                guard currentCameraGeneration() == cameraGeneration else { reason = .staleCameraGeneration; break }
                guard !timeExpired() else { reason = .timeBudget; break }
                if index == first { attempts += 1 }
                guard bytes + Self.bytesPerEdge <= memoryBudgetBytes else { reason = .memoryBudget; break }
                let edge = edges[index]
                if edge.append(to: &mesh, clearance: clearance, belowRail: belowRail, ground: ground) { bytes += Self.bytesPerEdge }
                index += 1
            } while index < edges.count && edges[index].owner == chunk
            if index > first {
                batches.append(Batch(chunk: chunk, mesh: mesh, isComplete: reason == .completed))
            }
            if reason != .completed { break }
        }
        if reason == .staleCameraGeneration || currentCameraGeneration() != cameraGeneration {
            return Result(cameraGeneration: cameraGeneration, batches: [], attemptCount: attempts,
                          estimatedMemoryBytes: 0, stopReason: .staleCameraGeneration, nextEdgeIndex: nil)
        }
        return Result(cameraGeneration: cameraGeneration, batches: batches, attemptCount: attempts,
                      estimatedMemoryBytes: bytes, stopReason: reason, nextEdgeIndex: index < edges.count ? index : nil)
    }
}

private extension FieldEdgeDeduplicator.Edge {
    /// A narrow ribbon between the farmland and grass layers. Check the
    /// whole footprint so a track through the middle cannot escape detection.
    func append(to mesh: inout Map3DMesh, clearance: Map3DTrackClearance.Grid?, belowRail: Float,
                ground: (Float, Float) -> Float) -> Bool {
        let start = Map3DPoint(Float(a.metres.x), 0, Float(a.metres.z))
        let end = Map3DPoint(Float(b.metres.x), 0, Float(b.metres.z))
        guard let along = (end - start).normalized else { return false }
        let across = Map3DPoint(-along.z, 0, along.x) * 0.15
        let lift = (Map3DScene.Builder.lift(of: .farmland) + Map3DScene.Builder.lift(of: .grass)) / 2
        func raised(_ p: Map3DPoint) -> Map3DPoint {
            Map3DPoint(p.x, ground(p.x, p.z) + lift, p.z)
        }
        let p = raised(start - across), q = raised(start + across)
        let r = raised(end + across), s = raised(end - across)
        guard p.y.isFinite, q.y.isFinite, r.y.isFinite, s.y.isFinite else { return false }
        if let clearance, clearance.intrudesPolygon([p, q, r, s], yMin: min(p.y, q.y, r.y, s.y),
                                                   yMax: max(p.y, q.y, r.y, s.y), radius: Map3DTrackClearance.buildingRadius,
                                                   belowRail: belowRail) {
            return false
        }
        let before = mesh.indices.count
        mesh.addQuad(p, q, r, s, color: Map3DColor.shaded(Map3DPalette.farm, 0.8))
        return mesh.indices.count > before
    }
}
