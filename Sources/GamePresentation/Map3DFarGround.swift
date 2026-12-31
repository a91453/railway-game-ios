import GameCore

// Decision 2348: the ground of the 3D map, simple, from afar.
//
// On a real map the ground is cut along every road's bed (decisions 865 and
// 1182), and the track's trenches, the stations' stairs and the landmarks'
// terraces are cut out of it too: some 2,300 triangles a chunk in Japan's
// cities, where the 64 m squares alone are 128. All of it was drawn at every
// level: the levels (``Map3DFarDetail``) leave out the smallest things, and the
// ground is no small thing. From 12 km a phone sees 500 chunks, over a million
// triangles of ground cut round roads a point wide.
//
// So from ``Map3DFarDetail/groundSwapLevel`` out a chunk draws its 64 m squares
// whole instead, at the same corners in the same colours and lit the same, with
// a skirt round it. What lies on the ground (woods, parks, water, roads, track)
// is drawn as before, in its own outline. Where the ground was cut something
// lies lower than it, so there the corners go down under that
// (``Map3DScene/Builder/farGroundCorner(row:column:)``).

extension Map3DScene.Builder {
    /// The colours of the ground's corners.
    struct GroundTints: Sendable {
        /// The 64 m squares that are not plain ground.
        var kinds: [Map3DScene.ChunkKey: Map3DPalette.GroundKind] = [:]

        /// A corner's colour: its four squares' run together.
        func corner(row: Int, column: Int) -> UInt32 {
            guard !kinds.isEmpty else { return Map3DPalette.ground }
            return Map3DPalette.ground(mixing: [(row - 1, column - 1), (row - 1, column), (row, column - 1), (row, column)].map {
                kinds[Map3DScene.ChunkKey(column: $0.1, row: $0.0)] ?? .plain
            })
        }
    }

    /// Decision 2348: what the ground was laid from, kept for the simple
    /// ground of the chunks that are kept (``takeChunks(keeping:)``).
    struct FarGroundState: Sendable {
        /// The 64 m squares laid; none where there is no simple ground: a
        /// made-up map, whose ground no road cuts and whose water is squares
        /// of the ground itself.
        var rows: ClosedRange<Int>?
        var columns: ClosedRange<Int>?
        var tints = GroundTints()
        /// How many of each chunk's first indices are its ground.
        var indexCounts: [Map3DScene.ChunkKey: Int] = [:]
        /// How far the two triangles of each square asked for go down.
        var drops: [Map3DScene.ChunkKey: (southWest: Float, northEast: Float)] = [:]
    }

    /// How far under the lowest thing drawn in a cut the simple ground
    /// passes, metres.
    static let farGroundClearance: Float = 0.3
    /// How far under the edge of a chunk's simple ground its skirt lies, and
    /// how far in and out of the edge it reaches, metres: a strip under the
    /// seam, seen through any gap to a chunk beside it still drawing its
    /// ground as cut, whose edge has more points on it. Not a wall hanging
    /// from the edge: from right above, where the camera is that far out, a
    /// face seen edge on has no sure depth at a pixel's samples, and showed
    /// as a pale line through the sea over it.
    static let farGroundSkirt: Float = 8

    /// How far the two triangles of the ground's square (`row`, `column`) lie
    /// over what is drawn in the cuts through them, ``farGroundClearance``
    /// with it; 0 where nothing is cut. The south-west one (its corners a, b
    /// and c in ``addGround(water:lots:clearOf:)``), then the north-east one
    /// (a, c and d).
    private mutating func farGroundDrop(row: Int, column: Int) -> (southWest: Float, northEast: Float) {
        let key = ChunkKey(column: column, row: row)
        if let known = state.farGround.drops[key] { return known }
        let west = gridLine(column, origin: originX), east = gridLine(column + 1, origin: originX)
        let north = gridLine(row, origin: originY), south = gridLine(row + 1, origin: originY)
        let a = groundCorner(row: row, column: column), b = groundCorner(row: row + 1, column: column)
        let c = groundCorner(row: row + 1, column: column + 1), d = groundCorner(row: row, column: column + 1)
        var drop: (southWest: Float, northEast: Float) = (0, 0)
        // The same cuts as ``outsideTrenches(_:roadCuts:roadBedCuts:)``.
        let all = [trackCover.trenches, state.roadGrade.cuts, state.roadBed.cuts, state.underground.exitCuts, state.terraces.cuts]
        for (list, trenches) in all.enumerated() where !trenches.isEmpty {
            for index in trenches.pieces(minX: west, minZ: north, maxX: east, maxZ: south) {
                // A tunnel's bank fills the cut round it, over the tunnel.
                if list == 0, trenches.borePieces.contains(index) { continue }
                let ring = Self.clipX(Self.clipZ(trenches.pieces[index].ring, minZ: north, maxZ: south), minX: west, maxX: east)
                guard ring.count >= 3 else { continue }
                let floor = trenches.floors[index]
                func under(_ p: Map3DBaseMap.Point, plane: Float) -> Float {
                    plane - floor.height(x: Float(p.x), z: Float(p.z)) + Self.farGroundClearance
                }
                for p in Self.clipDiagonal(ring, westX: west, northZ: north, side: 1) {
                    let fx = Float((p.x - west) / (east - west)), fy = Float((p.z - north) / (south - north))
                    drop.southWest = max(drop.southWest, under(p, plane: a + fx * (c - b) + fy * (b - a)))
                }
                for p in Self.clipDiagonal(ring, westX: west, northZ: north, side: -1) {
                    let fx = Float((p.x - west) / (east - west)), fy = Float((p.z - north) / (south - north))
                    drop.northEast = max(drop.northEast, under(p, plane: a + fx * (d - a) + fy * (c - d)))
                }
            }
        }
        state.farGround.drops[key] = drop
        return drop
    }

    /// The simple ground's height at the 64 m grid's corner (`row`,
    /// `column`), metres: the ground's own (``groundCorner(row:column:)``),
    /// or as far under it as the triangles that meet there have to go to pass
    /// under what is drawn in the cuts through them. By the corner alone, so
    /// two chunks beside each other, built together or apart, meet.
    mutating func farGroundCorner(row: Int, column: Int) -> Float {
        let own = farGroundDrop(row: row, column: column), before = farGroundDrop(row: row - 1, column: column - 1)
        let drop = max(own.southWest, own.northEast, before.southWest, before.northEast,
                       farGroundDrop(row: row - 1, column: column).southWest, farGroundDrop(row: row, column: column - 1).northEast)
        return groundCorner(row: row, column: column) - drop
    }

    /// Chunk `key`'s ground from afar: its 64 m squares whole, two triangles
    /// each, and round them a skirt ``farGroundSkirt`` under it, in the
    /// ground's colours, before the model look; empty where that is no fewer triangles
    /// than its ground as it is, and no corner of it went down.
    mutating func farGround(of key: ChunkKey) -> Map3DMesh {
        guard let rows = state.farGround.rows, let columns = state.farGround.columns,
              let indexCount = state.farGround.indexCounts[key], indexCount > 0 else { return Map3DMesh() }
        // The squares whose middle is in the chunk, as the ground's are.
        let side = Double(Map3DScene.chunkSize)
        func inside(_ index: Int, origin: Double, chunk: Int) -> Bool {
            let middle = (Float(gridLine(index, origin: origin)) + Float(gridLine(index + 1, origin: origin))) * 0.5
            return Int((middle / Map3DScene.chunkSize).rounded(.down)) == chunk
        }
        let around = (column: gridCell(Double(key.column) * side, origin: originX), row: gridCell(Double(key.row) * side, origin: originY))
        let across = Int((side * Self.metre / Double(Land.cellLength)).rounded(.up)) + 1
        let mine = (columns: (around.column - 1...around.column + across).filter { columns.contains($0) && inside($0, origin: originX, chunk: key.column) },
                    rows: (around.row - 1...around.row + across).filter { rows.contains($0) && inside($0, origin: originY, chunk: key.row) })
        guard let west = mine.columns.first, let east = mine.columns.last, let north = mine.rows.first, let south = mine.rows.last else { return Map3DMesh() }
        let wide = east - west + 2, tall = south - north + 2
        let skirts = 2 * (wide - 1 + tall - 1)
        var mesh = Map3DMesh(), lowered = false
        var corners: [Map3DVertex] = []
        corners.reserveCapacity(wide * tall)
        for row in north...south + 1 {
            for column in west...east + 1 {
                let height = farGroundCorner(row: row, column: column)
                lowered = lowered || height != groundCorner(row: row, column: column)
                corners.append(Map3DVertex(Map3DPoint(Float(gridLine(column, origin: originX)), height, Float(gridLine(row, origin: originY))),
                                           normal: groundCornerNormal(row: row, column: column), color: state.farGround.tints.corner(row: row, column: column),
                                           u: 0, v: 0, layer: Map3DVertex.plain))
            }
        }
        let squares = (wide - 1) * (tall - 1)
        guard lowered || indexCount / 3 > 2 * squares + 2 * skirts else { return Map3DMesh() }
        // Round the edge from the north-west corner: down the west side,
        // along the south, up the east and back along the north.
        var edge: [(column: Int, row: Int)] = (0..<tall - 1).map { (0, $0) }
        edge += (0..<wide - 1).map { ($0, tall - 1) }
        edge += (1..<tall).reversed().map { (wide - 1, $0) }
        edge += (1..<wide).reversed().map { ($0, 0) }
        func skirt(out: Float) -> [Map3DVertex] {
            edge.map { at in
                var vertex = corners[at.row * wide + at.column]
                vertex.x += at.column == 0 ? -out : at.column == wide - 1 ? out : 0
                vertex.y -= Self.farGroundSkirt
                vertex.z += at.row == 0 ? -out : at.row == tall - 1 ? out : 0
                return vertex
            }
        }
        let inner = skirt(out: -Self.farGroundSkirt), outer = skirt(out: Self.farGroundSkirt)
        var indices: [UInt32] = []
        indices.reserveCapacity(6 * (squares + skirts))
        for row in 0..<tall - 1 {
            for column in 0..<wide - 1 {
                let a = UInt32(row * wide + column), b = a + UInt32(wide)
                indices += [a, b, b + 1, a, b + 1, a + 1]
            }
        }
        for place in edge.indices {
            let next = (place + 1) % edge.count, inside = corners.count, outside = inside + inner.count
            indices += [inside + place, outside + place, outside + next, inside + place, outside + next, inside + next].map { UInt32($0) }
        }
        mesh.append(vertices: corners + inner + outer, indices: indices)
        return mesh
    }
}
