import GameCore

/// Decision 1356 (FIELD-EDGES-3D-WIRING): decision 1320's shared field
/// edges (``FieldEdgeDeduplicator``) laid into a 3D scene's chunks, with
/// their ground, as the last layer before the chunks are put together.
///
/// Nothing changes unless a caller asks: a scene built without a
/// ``Request`` (every caller today, and every map pack, which holds land
/// cover alone) builds as before, and a ``FieldEdgeDeduplicator/Detail/landCover``
/// plan has no edges, so it adds no triangle, no byte and no step either.
enum Map3DFieldEdges {
    /// The ribbon's width in metres (``FieldEdgeDeduplicator``'s 0.15 m
    /// each side): the size its far-detail part counts as, so only the
    /// nearest level draws it (``Map3DFarDetail/rank(size:)``).
    static let width: Float = 0.3

    /// How far under a track line's height a ribbon still counts as on
    /// its level: a scene keeps its lines at the rails' top
    /// (``Map3DScene/railLift`` over the ground they are laid on), so the
    /// ground under level track is within it and the ground under a
    /// viaduct is not.
    static let belowRail = Map3DScene.railLift + Map3DTrackClearance.belowRail

    /// What a scene may spend on its field edges.
    struct Request {
        /// The reusable plan, prepared once off the foreground path; cut
        /// to a block's chunks with ``FieldEdgeDeduplicator/restricted(to:)``
        /// so the pass spends nothing on the chunks it does not keep.
        let plan: FieldEdgeDeduplicator
        /// Where to resume: an earlier pass's ``FieldEdgeDeduplicator/Result/nextEdgeIndex``.
        var start = 0
        /// The best share ``Map3DSceneBudget/shares(of:within:were:)``
        /// gives the chunks built: when it is ``Map3DSceneBudget/Share/ground``
        /// or ``Map3DSceneBudget/Share/nothing``, the pass is skipped.
        var share = Map3DSceneBudget.Share.whole
        /// The still scene's bytes (``Map3DSceneBudget/bytes(memory:)``).
        let budgetBytes: Int
        /// What is already held before this scene's own ground, track
        /// and roads: the other chunks and the trains, the caller's.
        var reservedBytes = 0
        /// The chunks the caller keeps; `nil` for every chunk the scene
        /// builds. A batch for any other chunk is dropped.
        var chunks: Set<Map3DStreaming.Key>?
        let currentCameraGeneration: () -> Int
        var timeExpired: () -> Bool = { false }

        /// The bytes left for field edges once `held` (the scene's own
        /// ground, track and roads) and ``reservedBytes`` are taken out.
        func remainingBytes(after held: Int) -> Int {
            let (afterReserved, over) = budgetBytes.subtractingReportingOverflow(max(0, reservedBytes))
            guard !over else { return 0 }
            let (left, overflow) = afterReserved.subtractingReportingOverflow(max(0, held))
            return overflow ? 0 : max(0, left)
        }

        /// A pass that built nothing and stopped for `reason`, resuming
        /// where it was asked to start unless the camera moved on.
        func skipped(_ reason: FieldEdgeDeduplicator.StopReason) -> FieldEdgeDeduplicator.Result {
            let next = reason == .staleCameraGeneration || reason == .completed || start >= plan.edges.count ? nil : max(0, start)
            return FieldEdgeDeduplicator.Result(cameraGeneration: plan.cameraGeneration, batches: [], attemptCount: 0,
                                                estimatedMemoryBytes: 0, stopReason: reason, nextEdgeIndex: next)
        }
    }

    /// The bytes ``FieldEdgeDeduplicator/bytesPerEdge`` counts for `mesh`,
    /// its vertices and indices before packing.
    static func bytes(of mesh: Map3DMesh) -> Int {
        mesh.vertices.count * MemoryLayout<Map3DVertex>.stride + mesh.indices.count * MemoryLayout<UInt32>.stride
    }
}

extension Map3DScene.Builder {
    /// Decision 1356: `request`'s field edges laid on the drawn ground of
    /// the chunks built, after the ground, the track and the city, within
    /// what the budget leaves: none when the budget gives the chunks their
    /// ground alone, when no byte is left, or when the camera has moved on
    /// (the pass then keeps nothing it built). A ribbon that would cross
    /// same-level track (``trackClearanceGrid()``) is left out.
    mutating func addFieldEdges(_ request: Map3DFieldEdges.Request) -> FieldEdgeDeduplicator.Result {
        let plan = request.plan
        guard request.start < plan.edges.count else { return request.skipped(.completed) }
        guard request.currentCameraGeneration() == plan.cameraGeneration else { return request.skipped(.staleCameraGeneration) }
        guard request.share < .ground else { return request.skipped(.memoryBudget) }
        let held = meshes.values.reduce(0) { $0 + Map3DFieldEdges.bytes(of: $1) }
        let remaining = request.remainingBytes(after: held)
        guard remaining >= FieldEdgeDeduplicator.bytesPerEdge else { return request.skipped(.memoryBudget) }
        let grid = trackClearanceGrid()
        let result = plan.build(from: request.start, memoryBudgetBytes: remaining,
                                currentCameraGeneration: request.currentCameraGeneration, timeExpired: request.timeExpired,
                                clearance: grid.segments.isEmpty ? nil : grid, belowRail: Map3DFieldEdges.belowRail,
                                ground: { x, z in drawnGround(x: x, z: z) })
        // Checked again before anything is published.
        guard result.stopReason != .staleCameraGeneration, request.currentCameraGeneration() == plan.cameraGeneration else {
            return request.skipped(.staleCameraGeneration)
        }
        // Only chunks the scene lays ground in and the caller keeps.
        let kept = result.batches.filter { batch in
            meshes[ChunkKey(column: batch.chunk.column, row: batch.chunk.row)] != nil
                && request.chunks.map { $0.contains(batch.chunk) } ?? true
        }
        let rank = Map3DFarDetail.rank(size: Map3DFieldEdges.width)
        for batch in kept where !batch.mesh.isEmpty {
            let key = ChunkKey(column: batch.chunk.column, row: batch.chunk.row)
            let first = meshes[key]?.indices.count ?? 0
            meshes[key, default: Map3DMesh()].append(batch.mesh)
            baseParts[key, default: []].append(Map3DFarDetail.Part(first: first, count: batch.mesh.indices.count, rank: rank))
        }
        let bytes = kept.reduce(0) { $0 + $1.mesh.vertices.count / 4 * FieldEdgeDeduplicator.bytesPerEdge }
        return FieldEdgeDeduplicator.Result(cameraGeneration: result.cameraGeneration, batches: kept, attemptCount: result.attemptCount,
                                            estimatedMemoryBytes: bytes, stopReason: result.stopReason, nextEdgeIndex: result.nextEdgeIndex)
    }
}
