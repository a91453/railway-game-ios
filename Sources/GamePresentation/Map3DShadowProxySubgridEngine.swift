import Foundation

// Decision 1576 (MAP3D-SHADOW-PROXY-64M-BUDGET-SPEC): the formulas of
// ``Map3DShadowProxySubgridRegistry``. Every number the engine uses is read
// from the registry; the audit checks that it writes none of its own.

/// One building of a chunk, in metres from the chunk's north-west corner.
public struct Map3DShadowProxySubgridLot: Sendable, Equatable, Codable {
    /// Its place among the lots tried in its chunk.
    public var id: Int
    public var minX: Int
    public var minZ: Int
    public var maxX: Int
    public var maxZ: Int
    public var heightMeters: Int
    /// A tower on a podium: two boxes.
    public var stepped: Bool
    /// The Morton code of its 64 m square (by its middle).
    public var mortonCode: Int
}

/// One 64 m square's slice of a chunk's shadow proxy index buffer.
public struct Map3DShadowProxySubgridCell: Sendable, Equatable, Codable {
    public var mortonCode: Int
    /// `[indexStart, indexStart + indexCount)` of the chunk's proxy indices.
    public var indexStart: Int
    public var indexCount: Int
    /// The union of its buildings' footprints (which may reach past the
    /// square) and their greatest height; all zero when it has none.
    public var minX: Int
    public var minZ: Int
    public var maxX: Int
    public var maxZ: Int
    public var maxHeightMeters: Int
}

/// A chunk as built: its lots, its proxy's 64 squares in Morton order and
/// the bytes of each part.
public struct Map3DShadowProxySubgridChunk: Sendable, Equatable {
    public var column: Int
    public var row: Int
    public var lots: [Map3DShadowProxySubgridLot]
    public var cells: [Map3DShadowProxySubgridCell]
    public var proxyIndices: Int
    public var proxyBytes: Int
    public var bodyBytes: Int
    public var detailBytes: Int
    public var detailVertices: Int
    /// The indices today's shadow pass draws of this chunk's buildings: the
    /// full meshes, body and detail.
    public var baselineIndices: Int
    /// The indices of the bodies alone.
    public var bodyIndices: Int
    public var maxHeightMeters: Int
    /// What is kept once the detail is dropped.
    public var summaryBytes: Int
    /// FNV-1a 64 of the lots the detail is replayed from.
    public var digest: UInt64
}

/// What is kept of a chunk's dropped detail: enough to replay it.
public struct Map3DShadowProxySubgridDetailSummary: Sendable, Equatable, Codable {
    public var column: Int
    public var row: Int
    public var seed: UInt64
    public var lots: Int
    public var detailTriangles: Int
    public var digest: UInt64
}

/// The ranges a shadow pass draws of one chunk's proxy.
public struct Map3DShadowProxySubgridRangePlan: Sendable, Equatable {
    /// `[start, end)` index ranges, in index order.
    public var ranges: [ClosedOpenRange]
    /// The chosen squares' own indices.
    public var exactIndices: Int
    /// Runs before merging down to the limit.
    public var rawRuns: Int

    public struct ClosedOpenRange: Sendable, Equatable {
        public var start: Int
        public var end: Int
    }

    public var drawnIndices: Int { ranges.reduce(0) { sum, range in sum + range.end - range.start } }
}

/// The shadow pass at a scenario's last frame, over the chunks with a body.
public struct Map3DShadowProxySubgridShadowTotals: Sendable, Equatable {
    public var selectedCells = 0
    public var nonEmptyCells = 0
    public var ranges = 0
    public var drawnIndices = 0
    public var exactIndices = 0
    public var baselineIndices = 0
    public var bodyIndices = 0
    public var savingsPermille = 0
    public var bodyOnlySavingsPermille = 0
}

/// A scenario's run, frame by frame.
public struct Map3DShadowProxySubgridRun: Sendable, Equatable {
    public var chunks = 0
    public var lots = 0
    public var firstChunkDigest: UInt64 = 0
    public var shadow = Map3DShadowProxySubgridShadowTotals()
    public var peakBytes = 0
    public var finalBytes = 0
    public var state = Map3DShadowProxySubgridLedgerState.normal
    public var transitions = 0
    public var sheddingFrames = 0
    public var loads = 0
    public var drops = 0
    public var dropUsMax = 0
    public var dropDeferredFrames = 0
    public var rebuilds = 0
    public var rebuildUsMax = 0
    public var rebuildDeferredFrames = 0
    public var detailMisses = 0
    public var summaryBytes = 0
    /// The states frame by frame.
    public var states: [Map3DShadowProxySubgridLedgerState] = []
}

public enum Map3DShadowProxySubgridEngine {
    private typealias R = Map3DShadowProxySubgridRegistry
    public typealias State = Map3DShadowProxySubgridLedgerState

    // MARK: 1. Morton order on the 8 x 8 grid

    /// The Z-order code of square (`column`, `row`): the column's bits on
    /// the even places, the row's on the odd ones; `nil` off the grid.
    public static func mortonEncode(column: Int, row: Int) -> Int? {
        guard (0..<R.subgridCellsPerSide).contains(column), (0..<R.subgridCellsPerSide).contains(row) else { return nil }
        var code = 0
        for bit in 0..<R.mortonBitsPerAxis {
            code |= ((column >> bit) & 1) << (bit + bit)
            code |= ((row >> bit) & 1) << (bit + bit + 1)
        }
        return code
    }

    /// The square of a Z-order code; `nil` past the grid.
    public static func mortonDecode(_ code: Int) -> (column: Int, row: Int)? {
        guard (0..<R.subgridCellCount).contains(code) else { return nil }
        var column = 0
        var row = 0
        for bit in 0..<R.mortonBitsPerAxis {
            column |= ((code >> (bit + bit)) & 1) << bit
            row |= ((code >> (bit + bit + 1)) & 1) << bit
        }
        return (column, row)
    }

    // MARK: Lots

    /// SplitMix64: the next state and its output.
    public static func splitMix(_ state: UInt64) -> (state: UInt64, value: UInt64) {
        let next = state &+ R.splitMixIncrement
        var z = next
        z = (z ^ (z >> R.splitMixShiftA)) &* R.splitMixMultiplierA
        z = (z ^ (z >> R.splitMixShiftB)) &* R.splitMixMultiplierB
        return (next, z ^ (z >> R.splitMixShiftC))
    }

    public static func chunkSeed(_ seed: UInt64, column: Int, row: Int) -> UInt64 {
        seed &+ UInt64(row) &* R.chunkSeedRowMultiplier &+ UInt64(column) &* R.chunkSeedColumnMultiplier
    }

    /// The buildings of one chunk, in the order they were tried; those in an
    /// empty square are not built.
    public static func lots(seed: UInt64, lots count: Int, steppedPermille: Int, emptyCellMask: UInt64,
                            maxHeightMeters: Int, column: Int, row: Int) -> [Map3DShadowProxySubgridLot] {
        let size = UInt64(R.chunkSizeMeters)
        let span = UInt64(R.lotHalfSpanMeters)
        let heights = UInt64(maxHeightMeters - R.lotMinHeightMeters + 1)
        var state = chunkSeed(seed, column: column, row: row)
        var out: [Map3DShadowProxySubgridLot] = []
        for id in 0..<count {
            let drawn = splitMix(state)
            state = drawn.state
            var v = drawn.value
            let cx = Int(v % size)
            v /= size
            let cz = Int(v % size)
            v /= size
            let halfWidth = R.lotHalfMinMeters + Int(v % span)
            v /= span
            let halfDepth = R.lotHalfMinMeters + Int(v % span)
            v /= span
            let height = R.lotMinHeightMeters + Int(v % heights)
            v /= heights
            let stepped = Int(v % UInt64(R.permilleBase)) < steppedPermille
            let cellColumn = cx / R.subgridCellMeters
            let cellRow = cz / R.subgridCellMeters
            if (emptyCellMask >> UInt64(cellRow * R.subgridCellsPerSide + cellColumn)) & 1 == 1 { continue }
            out.append(Map3DShadowProxySubgridLot(
                id: id, minX: max(cx - halfWidth, 0), minZ: max(cz - halfDepth, 0),
                maxX: min(cx + halfWidth, R.chunkSizeMeters), maxZ: min(cz + halfDepth, R.chunkSizeMeters),
                heightMeters: height, stepped: stepped,
                mortonCode: mortonEncode(column: cellColumn, row: cellRow) ?? 0))
        }
        return out
    }

    /// Triangles, indices and corners of one building's shadow proxy.
    public static func proxyShape(stepped: Bool) -> (triangles: Int, indices: Int, vertices: Int) {
        stepped
            ? (R.steppedBoxTriangles, R.steppedBoxIndices, R.steppedBoxVertices)
            : (R.singleBoxTriangles, R.singleBoxIndices, R.singleBoxVertices)
    }

    /// Builds a chunk of a scenario: lots sorted by (Morton code, id) into
    /// one proxy index buffer, a slice for each of the 64 squares.
    public static func chunk(_ scenario: Map3DShadowProxySubgridScenario, column: Int, row: Int) -> Map3DShadowProxySubgridChunk {
        let built = lots(seed: scenario.seed, lots: scenario.lots, steppedPermille: scenario.steppedPermille,
                         emptyCellMask: scenario.emptyCellMask, maxHeightMeters: scenario.maxHeightMeters,
                         column: column, row: row)
        let sorted = built.sorted { a, b in (a.mortonCode, a.id) < (b.mortonCode, b.id) }
        var cells: [Map3DShadowProxySubgridCell] = []
        var start = 0
        var k = 0
        var bodyTriangles = 0
        var detailTriangles = 0
        var proxyIndices = 0
        var proxyVertices = 0
        var baseline = 0
        var bodyIndices = 0
        for code in 0..<R.subgridCellCount {
            var cell = Map3DShadowProxySubgridCell(mortonCode: code, indexStart: start, indexCount: 0,
                                                   minX: 0, minZ: 0, maxX: 0, maxZ: 0, maxHeightMeters: 0)
            while k < sorted.count, sorted[k].mortonCode == code {
                let lot = sorted[k]
                let shape = proxyShape(stepped: lot.stepped)
                proxyVertices += shape.vertices
                let body = lot.stepped ? scenario.bodyTrianglesStepped : scenario.bodyTrianglesSingle
                bodyTriangles += body
                detailTriangles += scenario.detailTriangles
                baseline += (body + scenario.detailTriangles) * R.indicesPerTriangle
                bodyIndices += body * R.indicesPerTriangle
                if cell.indexCount == 0 {
                    cell.minX = lot.minX
                    cell.minZ = lot.minZ
                    cell.maxX = lot.maxX
                    cell.maxZ = lot.maxZ
                    cell.maxHeightMeters = lot.heightMeters
                } else {
                    cell.minX = min(cell.minX, lot.minX)
                    cell.minZ = min(cell.minZ, lot.minZ)
                    cell.maxX = max(cell.maxX, lot.maxX)
                    cell.maxZ = max(cell.maxZ, lot.maxZ)
                    cell.maxHeightMeters = max(cell.maxHeightMeters, lot.heightMeters)
                }
                cell.indexCount += shape.indices
                k += 1
            }
            cells.append(cell)
            start += cell.indexCount
            proxyIndices += cell.indexCount
        }
        let triangleBytes = R.indicesPerTriangle * (R.sceneVertexStrideBytes + R.indexBytes)
        return Map3DShadowProxySubgridChunk(
            column: column, row: row, lots: sorted, cells: cells, proxyIndices: proxyIndices,
            proxyBytes: proxyVertices * R.proxyVertexStrideBytes + proxyIndices * R.indexBytes,
            bodyBytes: bodyTriangles * triangleBytes, detailBytes: detailTriangles * triangleBytes,
            detailVertices: detailTriangles * R.indicesPerTriangle, baselineIndices: baseline, bodyIndices: bodyIndices,
            maxHeightMeters: sorted.reduce(0) { most, lot in max(most, lot.heightMeters) },
            summaryBytes: R.detailSummaryBytesPerChunk + R.detailSummaryBytesPerLot * sorted.count,
            digest: lotDigest(sorted, column: column, row: row, detailTriangles: scenario.detailTriangles))
    }

    /// FNV-1a 64 of a chunk's lots, the detail's replay key.
    public static func lotDigest(_ lots: [Map3DShadowProxySubgridLot], column: Int, row: Int, detailTriangles: Int) -> UInt64 {
        let lines = lots.map { lot in
            "\(lot.id):\(lot.minX),\(lot.minZ),\(lot.maxX),\(lot.maxZ),\(lot.heightMeters),\(lot.stepped ? 1 : 0),\(lot.mortonCode)"
        }
        return fnv1a64("\(column),\(row),\(detailTriangles)\n" + lines.joined(separator: "\n"))
    }

    // MARK: 2. Detail summary and replay

    public static func detailSummary(of chunk: Map3DShadowProxySubgridChunk,
                                     in scenario: Map3DShadowProxySubgridScenario) -> Map3DShadowProxySubgridDetailSummary {
        Map3DShadowProxySubgridDetailSummary(column: chunk.column, row: chunk.row, seed: scenario.seed, lots: chunk.lots.count,
                                             detailTriangles: scenario.detailTriangles, digest: chunk.digest)
    }

    /// Rebuilds the lots from a summary and its scenario and hashes them:
    /// the same digest means the same detail comes back.
    public static func replayDigest(_ summary: Map3DShadowProxySubgridDetailSummary,
                                    in scenario: Map3DShadowProxySubgridScenario) -> UInt64 {
        let rebuilt = chunk(scenario, column: summary.column, row: summary.row)
        return lotDigest(rebuilt.lots, column: summary.column, row: summary.row, detailTriangles: summary.detailTriangles)
    }

    // MARK: 1. The shadow pass

    /// The asked half side clamped to `Map3DSunShadow`'s `220 ... 1_800 m`.
    public static func clampExtent(_ meters: Int) -> Int {
        min(max(meters, R.shadowExtentMinMeters), R.shadowExtentMaxMeters)
    }

    /// The half side of the ground box the turned shadow square can cover.
    public static func cover(_ meters: Int) -> Int {
        clampExtent(meters) * R.shadowCoverPermille / R.permilleBase
    }

    /// How far past its footprint a building of `height` can cast.
    public static func casterMargin(_ height: Int) -> Int {
        height * R.casterReachPermille / R.permilleBase
    }

    /// Whether the chunk (with its casters' reach) meets the square round
    /// (`x`, `z`): today's pass then draws its whole city.
    public static func meetsRegion(_ chunk: Map3DShadowProxySubgridChunk, x: Int, z: Int, cover: Int) -> Bool {
        let west = chunk.column * R.chunkSizeMeters
        let north = chunk.row * R.chunkSizeMeters
        let margin = casterMargin(chunk.maxHeightMeters)
        return west - margin <= x + cover && west + R.chunkSizeMeters + margin >= x - cover
            && north - margin <= z + cover && north + R.chunkSizeMeters + margin >= z - cover
    }

    /// The Morton codes of the chunk's built squares that (with their
    /// casters' reach) meet the square round (`x`, `z`).
    public static func selectedCells(_ chunk: Map3DShadowProxySubgridChunk, x: Int, z: Int, cover: Int) -> [Int] {
        let west = chunk.column * R.chunkSizeMeters
        let north = chunk.row * R.chunkSizeMeters
        var out: [Int] = []
        for cell in chunk.cells where cell.indexCount > 0 {
            let margin = casterMargin(cell.maxHeightMeters)
            if west + cell.minX - margin <= x + cover, west + cell.maxX + margin >= x - cover,
               north + cell.minZ - margin <= z + cover, north + cell.maxZ + margin >= z - cover {
                out.append(cell.mortonCode)
            }
        }
        return out
    }

    /// The index ranges of the chosen squares: runs of adjacent slices (an
    /// empty square between two chosen ones is no gap), then either one
    /// range over all, or the two runs with the smallest gap merged (the
    /// first such pair on a tie) until at most `maxMergedRanges` are left.
    public static func ranges(cells: [Map3DShadowProxySubgridCell], selected: [Int],
                              mode: Map3DShadowProxySubgridRangeMode) -> Map3DShadowProxySubgridRangePlan {
        typealias Span = Map3DShadowProxySubgridRangePlan.ClosedOpenRange
        var runs: [Span] = []
        var exact = 0
        for code in selected.sorted() {
            let cell = cells[code]
            guard cell.indexCount > 0 else { continue }
            exact += cell.indexCount
            if let last = runs.last, last.end == cell.indexStart {
                runs[runs.count - 1].end = cell.indexStart + cell.indexCount
            } else {
                runs.append(Span(start: cell.indexStart, end: cell.indexStart + cell.indexCount))
            }
        }
        let raw = runs.count
        if mode == .singleDrawRange, let first = runs.first, let last = runs.last {
            runs = [Span(start: first.start, end: last.end)]
        }
        while runs.count > R.maxMergedRanges {
            var best = 0
            for index in 1..<(runs.count - 1)
            where runs[index + 1].start - runs[index].end < runs[best + 1].start - runs[best].end {
                best = index
            }
            runs[best].end = runs[best + 1].end
            runs.remove(at: best + 1)
        }
        return Map3DShadowProxySubgridRangePlan(ranges: runs, exactIndices: exact, rawRuns: raw)
    }

    // MARK: 3. The ledger

    /// The body and detail radii of a device in a state.
    public static func radii(_ device: Map3DShadowProxySubgridDeviceClass, state: State) -> (body: Int, detail: Int) {
        let budget = R.budget(device)
        switch state {
        case .normal:
            return (budget.bodyRadiusMeters, budget.detailRadiusMeters)
        case .sheddingActive:
            return (budget.bodyRadiusMeters * R.sheddingBodyRadiusPermille / R.permilleBase,
                    budget.detailRadiusMeters * R.sheddingDetailRadiusPermille / R.permilleBase)
        case .emergencyShedding:
            return (budget.bodyRadiusMeters * R.emergencyBodyRadiusPermille / R.permilleBase,
                    budget.detailRadiusMeters * R.emergencyDetailRadiusPermille / R.permilleBase)
        }
    }

    /// The gate: over the threshold starts shedding, over the hard ceiling
    /// is an emergency; shedding ends only at or under the threshold less
    /// the band, and an emergency eases to shedding at or under the hard
    /// ceiling less the band. Exactly at a limit is not over it.
    public static func transition(_ device: Map3DShadowProxySubgridDeviceClass, from state: State, totalBytes: Int,
                                  hysteresisMiB: Int = Map3DShadowProxySubgridRegistry.hysteresisMiB) -> State {
        let budget = R.budget(device)
        let mib = R.mebibyteBytes
        let over = totalBytes > budget.thresholdMiB * mib
        let aboveHard = totalBytes > budget.hardCeilingMiB * mib
        let released = totalBytes <= (budget.thresholdMiB - hysteresisMiB) * mib
        switch state {
        case .normal:
            return aboveHard ? .emergencyShedding : (over ? .sheddingActive : .normal)
        case .sheddingActive:
            return aboveHard ? .emergencyShedding : (released ? .normal : .sheddingActive)
        case .emergencyShedding:
            if released { return .normal }
            return totalBytes <= (budget.hardCeilingMiB - hysteresisMiB) * mib ? .sheddingActive : .emergencyShedding
        }
    }

    /// The most the ledger may hold after a detail rebuild: the threshold
    /// for detail near the camera, the release level for a prefetch ahead.
    public static func admission(_ device: Map3DShadowProxySubgridDeviceClass, near: Bool,
                                 hysteresisMiB: Int = Map3DShadowProxySubgridRegistry.hysteresisMiB) -> Int {
        let threshold = R.budget(device).thresholdMiB
        return (near ? threshold : threshold - hysteresisMiB) * R.mebibyteBytes
    }

    // MARK: 4. Frame slices

    /// Takes costs in order; the first is always taken, so the queue moves;
    /// stops at the first that does not fit.
    public static func slice(_ costs: [Int], budget: Int) -> (taken: Int, spent: Int) {
        var spent = 0
        var taken = 0
        for cost in costs {
            if taken > 0, spent + cost > budget { break }
            spent += cost
            taken += 1
        }
        return (taken, spent)
    }

    public static func dropCost(bytes: Int) -> Int {
        R.dropFixedCostUs + bytes / R.dropBytesPerMicrosecond
    }

    public static func rebuildCost(vertices: Int) -> Int {
        R.rebuildFixedCostUs + vertices / R.rebuildVerticesPerMicrosecond
    }

    /// Rebuilds of these vertex counts, queued, a frame's slice at a time;
    /// a rebuild longer than a slice goes on in the next frame. The
    /// microseconds of each frame.
    public static func rebuildFrames(vertices: [Int]) -> [Int] {
        let costs = vertices.map { count in rebuildCost(vertices: count) }
        var progress = [Int](repeating: 0, count: costs.count)
        var done = [Bool](repeating: false, count: costs.count)
        var frames: [Int] = []
        while done.contains(false) {
            var available = R.rebuildSliceBudgetUs
            for k in costs.indices where !done[k] {
                if available == 0 { break }
                let remaining = costs[k] - progress[k]
                if remaining > available {
                    progress[k] += available
                    available = 0
                    break
                }
                available -= remaining
                done[k] = true
            }
            frames.append(R.rebuildSliceBudgetUs - available)
        }
        return frames
    }

    /// Metres a train at `speedKmh` covers in the lookahead.
    public static func lookaheadMeters(speedKmh: Int) -> Int {
        speedKmh * R.prefetchLookaheadSeconds * R.metresPerKilometre / R.secondsPerHour
    }

    /// Millimetres covered in `frames` frames, from frame 0 (no drift).
    public static func positionMillimetres(speedKmh: Int, frames: Int) -> Int {
        speedKmh * R.frameMilliseconds * frames * R.metresPerKilometre / R.secondsPerHour
    }

    /// The square of the distance from (`x`, `z`) to the chunk's nearest point.
    public static func nearestSquared(_ chunk: Map3DShadowProxySubgridChunk, x: Int, z: Int) -> Int {
        let west = chunk.column * R.chunkSizeMeters
        let north = chunk.row * R.chunkSizeMeters
        let dx = max(west - x, 0, x - west - R.chunkSizeMeters)
        let dz = max(north - z, 0, z - north - R.chunkSizeMeters)
        return dx * dx + dz * dz
    }

    public static func spikeMiB(_ scenario: Map3DShadowProxySubgridScenario, frame: Int) -> Int {
        guard scenario.spikeMiB > 0 else { return 0 }
        let phase = scenario.spikePeriodFrames > 0 ? frame % scenario.spikePeriodFrames : frame
        return (scenario.spikeFromFrame..<scenario.spikeUntilFrame).contains(phase) ? scenario.spikeMiB : 0
    }

    // MARK: The run

    private struct Want {
        var body: Bool
        var detail: Bool
        var nearSquared: Int
        var aheadSquared: Int
        var near: Bool
    }

    /// Runs a scenario frame by frame. Each frame: the gate from the
    /// ledger; the bodies wanted (round the camera or the point ahead)
    /// loaded at once, as streaming does; unwanted detail, then unwanted
    /// bodies, released within the slice (out of view first, farthest
    /// first); then, unless in an emergency, wanted detail rebuilt within
    /// its slice, near the camera first, as far as the admission allows.
    public static func run(_ scenario: Map3DShadowProxySubgridScenario, lookahead: Bool = true,
                           hysteresisMiB: Int = Map3DShadowProxySubgridRegistry.hysteresisMiB) -> Map3DShadowProxySubgridRun {
        let device = scenario.device
        let mib = R.mebibyteBytes
        let size = R.chunkSizeMeters
        let half = size >> 1
        let lag = R.residencyHysteresisMeters
        var chunks: [Map3DShadowProxySubgridChunk] = []
        for j in 0..<scenario.rows {
            for i in 0..<scenario.columns {
                chunks.append(chunk(scenario, column: scenario.originColumn + i, row: scenario.originRow + j))
            }
        }
        let n = chunks.count
        let hx = scenario.headingX
        let hz = scenario.headingZ
        let ahead = lookahead ? lookaheadMeters(speedKmh: scenario.speedKmh) : 0
        var body = [Bool](repeating: false, count: n)
        var detail = [Bool](repeating: false, count: n)
        var kept = [Bool](repeating: false, count: n)
        var progress = [Int](repeating: 0, count: n)
        var segments = 0
        var state = State.normal
        var out = Map3DShadowProxySubgridRun()
        out.chunks = n
        out.lots = chunks.reduce(0) { sum, chunk in sum + chunk.lots.count }
        out.firstChunkDigest = chunks.first?.digest ?? 0

        func base(_ frame: Int) -> Int { (scenario.fixedResidentMiB + spikeMiB(scenario, frame: frame)) * mib }
        func position(_ frame: Int) -> (x: Int, z: Int) {
            let moved = positionMillimetres(speedKmh: scenario.speedKmh, frames: frame) / R.metresPerKilometre
            return (scenario.startX + hx * moved, scenario.startZ + hz * moved)
        }
        func wants(_ k: Int, _ p: (x: Int, z: Int), _ q: (x: Int, z: Int), _ radii: (body: Int, detail: Int)) -> Want {
            let dp = nearestSquared(chunks[k], x: p.x, z: p.z)
            let dq = state == .emergencyShedding ? dp : nearestSquared(chunks[k], x: q.x, z: q.z)
            let lb = radii.body + (body[k] ? lag : 0)
            let ld = radii.detail + (detail[k] ? lag : 0)
            let wb = dp < lb * lb || dq < lb * lb
            let near = wb && dp < ld * ld
            let wd = near || (wb && state == .normal && dq < ld * ld)
            return Want(body: wb, detail: wd, nearSquared: dp, aheadSquared: dq, near: near)
        }

        // Warm start: the first build loads every wanted body, then the
        // wanted detail, near first, as far as the admission allows.
        var p = position(0)
        var q = (x: p.x + hx * ahead, z: p.z + hz * ahead)
        var radii = radii(device, state: state)
        var first: [(rank: Int, distance: Int, row: Int, column: Int, k: Int, near: Bool)] = []
        for k in 0..<n {
            let want = wants(k, p, q, radii)
            if want.body {
                body[k] = true
                segments += chunks[k].bodyBytes + chunks[k].proxyBytes
            }
            if want.detail {
                first.append((want.near ? 0 : 1, min(want.nearSquared, want.aheadSquared), chunks[k].row, chunks[k].column, k, want.near))
            }
        }
        first.sort { a, b in (a.rank, a.distance, a.row, a.column) < (b.rank, b.distance, b.row, b.column) }
        for entry in first where base(0) + segments + chunks[entry.k].detailBytes
            <= admission(device, near: entry.near, hysteresisMiB: hysteresisMiB) {
            detail[entry.k] = true
            segments += chunks[entry.k].detailBytes
        }
        out.peakBytes = base(0) + segments

        for frame in 0..<scenario.frames {
            p = position(frame)
            q = (x: p.x + hx * ahead, z: p.z + hz * ahead)
            let next = transition(device, from: state, totalBytes: base(frame) + segments, hysteresisMiB: hysteresisMiB)
            if next != state { out.transitions += 1 }
            state = next
            out.states.append(state)
            if state != .normal { out.sheddingFrames += 1 }
            radii = Self.radii(device, state: state)
            var info: [Want] = []
            for k in 0..<n {
                let want = wants(k, p, q, radii)
                if want.body, !body[k] {
                    body[k] = true
                    segments += chunks[k].bodyBytes + chunks[k].proxyBytes
                    out.loads += 1
                }
                info.append(want)
            }

            // Releases: detail before bodies, out of view first, farthest first.
            var drops: [(segment: Int, seen: Int, far: Int, row: Int, column: Int, k: Int, bytes: Int)] = []
            for k in 0..<n {
                let centreX = chunks[k].column * size + half
                let centreZ = chunks[k].row * size + half
                let inView = (centreX - p.x) * hx + (centreZ - p.z) * hz >= 0 || info[k].nearSquared < radii.detail * radii.detail
                let seen = inView ? 1 : 0
                if detail[k], !info[k].detail {
                    drops.append((0, seen, -info[k].nearSquared, chunks[k].row, chunks[k].column, k, chunks[k].detailBytes))
                }
                if body[k], !info[k].body {
                    drops.append((1, seen, -info[k].nearSquared, chunks[k].row, chunks[k].column, k,
                                  chunks[k].bodyBytes + chunks[k].proxyBytes))
                }
            }
            drops.sort { a, b in (a.segment, a.seen, a.far, a.row, a.column) < (b.segment, b.seen, b.far, b.row, b.column) }
            let budget = state == .emergencyShedding ? R.emergencyDropSliceBudgetUs : R.dropSliceBudgetUs
            let dropped = slice(drops.map { drop in dropCost(bytes: drop.bytes) }, budget: budget)
            if dropped.taken < drops.count { out.dropDeferredFrames += 1 }
            for drop in drops.prefix(dropped.taken) {
                segments -= drop.bytes
                if drop.segment == 1 {
                    body[drop.k] = false
                } else {
                    detail[drop.k] = false
                    kept[drop.k] = true
                }
            }
            out.drops += dropped.taken
            out.dropUsMax = max(out.dropUsMax, dropped.spent)

            // Rebuilds: near the camera first, then nearest, within the slice.
            for k in 0..<n where !info[k].detail { progress[k] = 0 }
            if state != .emergencyShedding {
                var wanted: [(rank: Int, distance: Int, row: Int, column: Int, k: Int)] = []
                for k in 0..<n where info[k].detail && body[k] && !detail[k] {
                    wanted.append((info[k].near ? 0 : 1, min(info[k].nearSquared, info[k].aheadSquared), chunks[k].row, chunks[k].column, k))
                }
                wanted.sort { a, b in (a.rank, a.distance, a.row, a.column) < (b.rank, b.distance, b.row, b.column) }
                var available = R.rebuildSliceBudgetUs
                var done = 0
                for entry in wanted {
                    if available == 0 { break }
                    let k = entry.k
                    if base(frame) + segments + chunks[k].detailBytes > admission(device, near: info[k].near, hysteresisMiB: hysteresisMiB) {
                        continue
                    }
                    let remaining = rebuildCost(vertices: chunks[k].detailVertices) - progress[k]
                    if remaining > available {
                        progress[k] += available
                        available = 0
                        break
                    }
                    available -= remaining
                    progress[k] = 0
                    detail[k] = true
                    kept[k] = false
                    segments += chunks[k].detailBytes
                    done += 1
                }
                if done < wanted.count { out.rebuildDeferredFrames += 1 }
                out.rebuilds += done
                out.rebuildUsMax = max(out.rebuildUsMax, R.rebuildSliceBudgetUs - available)
            }
            for k in 0..<n where body[k] && !detail[k] && info[k].nearSquared < radii.detail * radii.detail {
                out.detailMisses += 1
            }
            out.peakBytes = max(out.peakBytes, base(frame) + segments)
        }

        let last = max(scenario.frames - 1, 0)
        p = position(last)
        let reach = cover(scenario.shadowExtentMeters)
        var shadow = Map3DShadowProxySubgridShadowTotals()
        for k in 0..<n where body[k] && meetsRegion(chunks[k], x: p.x, z: p.z, cover: reach) {
            let chosen = selectedCells(chunks[k], x: p.x, z: p.z, cover: reach)
            let plan = ranges(cells: chunks[k].cells, selected: chosen, mode: scenario.rangeMode)
            shadow.selectedCells += chosen.count
            shadow.nonEmptyCells += chunks[k].cells.filter { cell in cell.indexCount > 0 }.count
            shadow.ranges += plan.ranges.count
            shadow.drawnIndices += plan.drawnIndices
            shadow.exactIndices += plan.exactIndices
            shadow.baselineIndices += chunks[k].baselineIndices
            shadow.bodyIndices += chunks[k].bodyIndices
        }
        if shadow.baselineIndices > 0 {
            shadow.savingsPermille = (shadow.baselineIndices - shadow.drawnIndices) * R.permilleBase / shadow.baselineIndices
        }
        if shadow.bodyIndices > 0 {
            shadow.bodyOnlySavingsPermille = (shadow.bodyIndices - shadow.drawnIndices) * R.permilleBase / shadow.bodyIndices
        }
        out.shadow = shadow
        out.state = state
        out.finalBytes = base(last) + segments
        out.summaryBytes = (0..<n).filter { k in kept[k] }.reduce(0) { sum, k in sum + chunks[k].summaryBytes }
        return out
    }

    // MARK: Summaries

    /// A scenario's line: the run with the lookahead, and the detail misses
    /// without it.
    public static func summary(of scenario: Map3DShadowProxySubgridScenario) -> String {
        let r = run(scenario)
        let without = run(scenario, lookahead: false).detailMisses
        let mib = R.mebibyteBytes
        let s = r.shadow
        return "device=\(scenario.device.rawValue);chunks=\(r.chunks);lots=\(r.lots);firstChunk=\(hex(r.firstChunkDigest));"
            + "shadow=cells:\(s.selectedCells)/\(s.nonEmptyCells),ranges:\(s.ranges),drawn:\(s.drawnIndices),"
            + "exact:\(s.exactIndices),baseline:\(s.baselineIndices),savings:\(s.savingsPermille),"
            + "bodyOnlySavings:\(s.bodyOnlySavingsPermille);"
            + "peakMiB=\(r.peakBytes / mib);finalMiB=\(r.finalBytes / mib);state=\(r.state.rawValue);"
            + "transitions=\(r.transitions);sheddingFrames=\(r.sheddingFrames);loads=\(r.loads);drops=\(r.drops);"
            + "dropUsMax=\(r.dropUsMax);dropDeferred=\(r.dropDeferredFrames);rebuilds=\(r.rebuilds);"
            + "rebuildUsMax=\(r.rebuildUsMax);rebuildDeferred=\(r.rebuildDeferredFrames);detailMisses=\(r.detailMisses);"
            + "missesWithoutLookahead=\(without);summaryBytes=\(r.summaryBytes)"
    }

    private static func codes(lo: Int, hi: Int) -> [Int] {
        let value = UInt64(lo) | (UInt64(hi) << UInt64(R.subgridCellCount >> 1))
        return (0..<R.subgridCellCount).filter { code in (value >> UInt64(code)) & 1 == 1 }
    }

    private static func joined(_ values: [Int]) -> String {
        values.map { value in String(value) }.joined(separator: ",")
    }

    /// A case's outcome.
    public static func outcome(of check: Map3DShadowProxySubgridCase) -> String {
        let x = check.inputs
        switch check.kind {
        case .mortonEncode:
            return "code=\(mortonEncode(column: x[0], row: x[1]).map { code in String(code) } ?? "nil")"
        case .mortonDecode:
            guard let square = mortonDecode(x[0]) else { return "nil" }
            return "column=\(square.column);row=\(square.row)"
        case .mortonBijection:
            let side = R.subgridCellsPerSide
            var codes: [Int] = []
            var back = 0
            for row in 0..<side {
                for column in 0..<side {
                    guard let code = mortonEncode(column: column, row: row) else { continue }
                    codes.append(code)
                    if let square = mortonDecode(code), square.column == column, square.row == row { back += 1 }
                }
            }
            let rejected = (mortonEncode(column: side, row: 0) == nil ? 1 : 0) + (mortonEncode(column: 0, row: -1) == nil ? 1 : 0)
                + (mortonDecode(R.subgridCellCount) == nil ? 1 : 0)
            return "cells=\(codes.count);distinct=\(Set(codes).count);roundTrip=\(back);rejected=\(rejected)"
        case .proxyBox:
            let one = proxyShape(stepped: false)
            let two = proxyShape(stepped: true)
            let triangles = x[0] * one.triangles + x[1] * two.triangles
            let indices = x[0] * one.indices + x[1] * two.indices
            let vertices = x[0] * one.vertices + x[1] * two.vertices
            return "triangles=\(triangles);indices=\(indices);vertices=\(vertices);"
                + "bytes=\(vertices * R.proxyVertexStrideBytes + indices * R.indexBytes)"
        case .rangeMerge:
            // single (1) or merged, indices a built square, the chosen
            // squares' mask (low, high word), the built squares' mask.
            var rest = x[...]
            let single = rest.popFirst() == 1
            let perSquare = rest.popFirst() ?? 0
            let chosen = codes(lo: rest.popFirst() ?? 0, hi: rest.popFirst() ?? 0)
            let built = Set(codes(lo: rest.popFirst() ?? 0, hi: rest.popFirst() ?? 0))
            var cells: [Map3DShadowProxySubgridCell] = []
            var start = 0
            for code in 0..<R.subgridCellCount {
                let count = built.contains(code) ? perSquare : 0
                cells.append(Map3DShadowProxySubgridCell(mortonCode: code, indexStart: start, indexCount: count,
                                                         minX: 0, minZ: 0, maxX: 0, maxZ: 0, maxHeightMeters: 0))
                start += count
            }
            let plan = ranges(cells: cells, selected: chosen, mode: single ? .singleDrawRange : .mergedRanges)
            let spans = plan.ranges.map { range in "\(range.start)..\(range.end)" }.joined(separator: ",")
            return "runs=\(plan.rawRuns);ranges=\(plan.ranges.count);spans=\(spans);drawn=\(plan.drawnIndices);"
                + "exact=\(plan.exactIndices);waste=\(plan.drawnIndices - plan.exactIndices)"
        case .extentClamp:
            return "extents=\(joined(x.map(clampExtent)));cover=\(joined(x.map(cover)))"
        case .residency:
            let device = Map3DShadowProxySubgridDeviceClass.allCases[x[0]]
            let state = State.allCases[x[1]]
            let radii = radii(device, state: state)
            let lag = R.residencyHysteresisMeters
            var parts: [String] = []
            var rest = x.dropFirst().dropFirst()
            while let distance = rest.popFirst(), let bodyResident = rest.popFirst(), let detailResident = rest.popFirst() {
                let lb = radii.body + (bodyResident == 1 ? lag : 0)
                let ld = radii.detail + (detailResident == 1 ? lag : 0)
                let wb = distance < lb
                let wd = wb && distance < ld
                parts.append("\(distance):\(wd ? "body+detail" : (wb ? "body" : "none"))")
            }
            return "radii=\(radii.body)/\(radii.detail);" + parts.joined(separator: ",")
        case .ledger:
            let device = Map3DShadowProxySubgridDeviceClass.allCases[x[0]]
            var state = State.normal
            var states: [String] = []
            var moves = 0
            for value in x.dropFirst() {
                let next = transition(device, from: state, totalBytes: value * R.mebibyteBytes)
                if next != state { moves += 1 }
                state = next
                states.append(state.rawValue)
            }
            return "states=\(states.joined(separator: ","));transitions=\(moves)"
        case .dropSlice:
            let result = slice(Array(x.dropFirst()), budget: x[0])
            return "taken=\(result.taken);spentUs=\(result.spent);deferred=\(x.count - 1 - result.taken)"
        case .rebuildSlice:
            let frames = rebuildFrames(vertices: x)
            return "costs=\(joined(x.map { count in rebuildCost(vertices: count) }));frames=\(frames.count);spentUs=\(joined(frames))"
        case .lookahead:
            return "lookahead=\(joined(x.map { speed in lookaheadMeters(speedKmh: speed) }));"
                + "millimetresPerFrame=\(joined(x.map { speed in positionMillimetres(speedKmh: speed, frames: 1) }))"
        }
    }

    // MARK: Digest

    public static func fnv1a64(_ text: String) -> UInt64 {
        var hash = R.fnvOffsetBasis
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* R.fnvPrime
        }
        return hash
    }

    /// Sixteen lower-case hex digits.
    public static func hex(_ value: UInt64) -> String {
        let digits = String(value, radix: R.hexRadix)
        return String(repeating: "0", count: max(R.digestHexDigits - digits.count, 0)) + digits
    }

    /// Every scenario's and case's line, `<id> <outcome>`, as computed now.
    public static func lines() -> [String] {
        R.scenarios.map { scenario in "\(scenario.id) \(summary(of: scenario))" }
            + R.cases.map { check in "\(check.id) \(outcome(of: check))" }
    }

    /// FNV-1a 64 of ``lines()`` joined by a line feed.
    public static func digest(of lines: [String]) -> String {
        hex(fnv1a64(lines.joined(separator: "\n")))
    }

    /// The scenarios and cases whose computed line differs from the registry's.
    public static func mismatches() -> [String] {
        var out: [String] = []
        for scenario in R.scenarios where summary(of: scenario) != scenario.expected { out.append(scenario.id) }
        for check in R.cases where outcome(of: check) != check.expected { out.append(check.id) }
        return out
    }
}
