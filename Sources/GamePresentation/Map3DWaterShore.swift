import GameCore

// Decision 2259: where the shores are, for how near one each vertex of the
// water is (``Map3DWaterAtmosphereOptical/shoreProximity(distance:width:)``,
// written into the vertex's `u`). Two of them, one for each way the water is
// laid: the base map's water areas (``Map3DWaterShore``) and the world's own
// water cells on the 64 m grid (``Map3DWaterCells``). Both answer by the
// point alone, so a region built apart gives a vertex what the whole scene
// does, and two triangles that share a corner agree on it.

/// The shorelines of a base map's water: its areas' outlines, less the edges
/// that are no shore (where a tile ends, and where one water runs into
/// another), by the square of ground they are near.
struct Map3DWaterShore: Sendable {
    typealias Point = Map3DBaseMap.Point
    typealias Bounds = Map3DBaseMap.Bounds

    /// An edge of the shore, with the level way from it into the water.
    private struct Edge: Sendable {
        let a: Point, b: Point
        let inX: Double, inZ: Double
    }

    private struct Square: Hashable, Sendable {
        let column: Int, row: Int
    }

    /// The side of a square of the index, metres.
    private static let side: Double = 256
    /// How far from a shore it still tells.
    private static let reach = Double(Map3DWaterAtmosphereOptical.shoreReach.upperBound)
    /// How far round a region its shores are read: a vertex's nearest shore
    /// and the shore across from it.
    static let margin = reach + Double(Map3DWaterAtmosphereOptical.channelWidths.upperBound)
    /// How finely an edge near another water is asked whether it is a shore.
    private static let step: Double = 16
    /// A point this near an edge is on it, metres.
    private static let onEdge = 0.05

    private var edges: [Edge] = []
    /// The edges within ``reach`` of each square.
    private var near: [Square: [Int32]] = [:]

    var isEmpty: Bool { edges.isEmpty }

    init() {}

    /// The shores of `outlines` within ``margin`` of `region` (scene metres).
    init(outlines: [Map3DBaseMap.WaterOutline], round region: Bounds) {
        let low = Point(x: region.minX - Self.margin, z: region.minZ - Self.margin)
        let high = Point(x: region.maxX + Self.margin, z: region.maxZ + Self.margin)
        // A water's neighbours are looked for in its own tile only: each
        // tile holds all the water on it.
        var tiles: [Bounds: [Int]] = [:]
        for index in outlines.indices { tiles[outlines[index].tile, default: []].append(index) }
        var masses: [Int: Mass] = [:]
        for index in outlines.indices {
            let outline = outlines[index], tile = outline.tile
            guard let box = outline.box, box.minX <= high.x, box.maxX >= low.x, box.minZ <= high.z, box.maxZ >= low.z else { continue }
            let others = (tiles[tile] ?? []).filter { other in
                guard other != index, let beside = outlines[other].box else { return false }
                return beside.minX <= box.maxX + 1 && beside.maxX >= box.minX - 1 && beside.minZ <= box.maxZ + 1 && beside.maxZ >= box.minZ - 1
            }
            for (number, ring) in outline.rings.enumerated() where ring.count >= 3 {
                // The water lies inside the outer ring and outside its holes.
                let turn = (Map3DScene.Builder.area(ring) < 0) != (number > 0) ? -1.0 : 1.0
                var a = ring[ring.count - 1]
                for b in ring {
                    defer { a = b }
                    guard max(a.x, b.x) >= low.x, min(a.x, b.x) <= high.x, max(a.z, b.z) >= low.z, min(a.z, b.z) <= high.z,
                          !Self.isCut(a, b, by: tile) else { continue }
                    let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                    guard length > 1e-6 else { continue }
                    let inX = -dz / length * turn, inZ = dx / length * turn
                    guard !others.isEmpty else {
                        add(Edge(a: a, b: b, inX: inX, inZ: inZ))
                        continue
                    }
                    // Where another water lies half a metre past it, it is no
                    // shore: asked every ``step`` along it, for a mouth may
                    // open anywhere in a long straight coast.
                    let pieces = max(1, Int((length / Self.step).rounded(.up)))
                    func at(_ piece: Double) -> Point { Point(x: a.x + dx * piece / Double(pieces), z: a.z + dz * piece / Double(pieces)) }
                    var kept: Int?
                    for piece in 0...pieces {
                        var runsOn = piece == pieces
                        if !runsOn {
                            let middle = at(Double(piece) + 0.5), out = Point(x: middle.x - inX * 0.5, z: middle.z - inZ * 0.5)
                            runsOn = others.contains { other in
                                guard let beside = outlines[other].box, out.x >= beside.minX, out.x <= beside.maxX, out.z >= beside.minZ,
                                      out.z <= beside.maxZ else { return false }
                                if masses[other] == nil { masses[other] = Mass(outlines[other].rings) }
                                return masses[other]?.contains(out) ?? false
                            }
                        }
                        if !runsOn {
                            kept = kept ?? piece
                        } else if let first = kept {
                            add(Edge(a: first == 0 ? a : at(Double(first)), b: piece == pieces ? b : at(Double(piece)), inX: inX, inZ: inZ))
                            kept = nil
                        }
                    }
                }
            }
        }
    }

    /// Whether the edge from `a` to `b` lies on or past one side of its
    /// tile: where the tile's own clipping cut the water, in the tile's
    /// margin, or a shore the next tile has too.
    private static func isCut(_ a: Point, _ b: Point, by tile: Bounds) -> Bool {
        let slack = 0.01
        return max(a.x, b.x) <= tile.minX + slack || min(a.x, b.x) >= tile.maxX - slack
            || max(a.z, b.z) <= tile.minZ + slack || min(a.z, b.z) >= tile.maxZ - slack
    }

    private static func square(_ value: Double) -> Int { Int((value / side).rounded(.down)) }

    private mutating func add(_ edge: Edge) {
        let index = Int32(edges.count)
        edges.append(edge)
        let (a, b) = (edge.a, edge.b)
        for row in Self.square(min(a.z, b.z) - Self.reach)...Self.square(max(a.z, b.z) + Self.reach) {
            for column in Self.square(min(a.x, b.x) - Self.reach)...Self.square(max(a.x, b.x) + Self.reach) {
                near[Square(column: column, row: row), default: []].append(index)
            }
        }
    }

    /// How near the shore the water at scene point (`x`, `z`) is, 1 on it
    /// to 0 at sea.
    func proximity(x: Float, z: Float) -> Float {
        let p = Point(x: Double(x), z: Double(z))
        guard let found = near[Square(column: Self.square(p.x), row: Self.square(p.z))] else { return 0 }
        var nearest = Self.reach * Self.reach
        var from: (point: Point, edge: Edge)?
        for index in found {
            let edge = edges[Int(index)]
            let dx = edge.b.x - edge.a.x, dz = edge.b.z - edge.a.z
            let t = min(max(((p.x - edge.a.x) * dx + (p.z - edge.a.z) * dz) / (dx * dx + dz * dz), 0), 1)
            let q = Point(x: edge.a.x + dx * t, z: edge.a.z + dz * t)
            let away = (p.x - q.x) * (p.x - q.x) + (p.z - q.z) * (p.z - q.z)
            if away < nearest { (nearest, from) = (away, (q, edge)) }
        }
        guard let from else { return 0 }
        let distance = nearest.squareRoot()
        let open = Map3DWaterAtmosphereOptical.shoreProximity(distance: distance <= Self.onEdge ? 0 : Float(distance))
        guard open > Map3DWaterAtmosphereOptical.channelProximity else { return open }
        // How wide the water is there: from the shore through the point to
        // the shore across.
        let way = distance <= Self.onEdge ? (x: from.edge.inX, z: from.edge.inZ)
            : (x: (p.x - from.point.x) / distance, z: (p.z - from.point.z) / distance)
        return Map3DWaterAtmosphereOptical.shoreProximity(distance: distance <= Self.onEdge ? 0 : Float(distance),
                                                          width: width(from: from.point, toward: way, among: found))
    }

    /// How far it is from `q` on the shore, `toward` the water, to the next
    /// shore.
    private func width(from q: Point, toward way: (x: Double, z: Double), among found: [Int32]) -> Float {
        var least = Double(Map3DWaterAtmosphereOptical.channelWidths.upperBound)
        for index in found {
            let edge = edges[Int(index)]
            let dx = edge.b.x - edge.a.x, dz = edge.b.z - edge.a.z
            let across = way.x * dz - way.z * dx
            guard abs(across) > 1e-9 else { continue }
            let ax = edge.a.x - q.x, az = edge.a.z - q.z
            let along = (ax * dz - az * dx) / across, on = (ax * way.z - az * way.x) / across
            // Not the shore it starts on.
            if along > 0.5, along < least, on >= 0, on <= 1 { least = along }
        }
        return Float(least)
    }

    /// Whether points are inside a water, its edges by the 64 m band of z
    /// they cross.
    private struct Mass {
        private static let band: Double = 64
        private var bands: [Int: [(a: Point, b: Point)]] = [:]

        init(_ rings: [[Point]]) {
            for ring in rings where ring.count >= 3 {
                var a = ring[ring.count - 1]
                for b in ring {
                    for band in Int((min(a.z, b.z) / Self.band).rounded(.down))...Int((max(a.z, b.z) / Self.band).rounded(.down)) {
                        bands[band, default: []].append((a, b))
                    }
                    a = b
                }
            }
        }

        func contains(_ p: Point) -> Bool {
            var inside = false
            for (a, b) in bands[Int((p.z / Self.band).rounded(.down))] ?? []
            where (a.z > p.z) != (b.z > p.z) && p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x { inside.toggle() }
            return inside
        }
    }
}

/// The world's own water cells, for the corners of the 64 m grid between
/// `rows` and `columns`: which of the cells within three round each are land.
struct Map3DWaterCells {
    /// How many cells round a corner tell: ``Map3DWaterAtmosphereOptical/shoreReach``.
    private static let reach = 3
    /// One more, for whether a corner's cells reach open water.
    private static let margin = reach + 1

    private let firstRow: Int, firstColumn: Int, rows: Int, columns: Int
    private var land: [Bool]
    /// By how many cells off a cell of land lies, across and along.
    private static let proximities: [Float] = (0...reach * reach * 2).map { squared in
        Map3DWaterAtmosphereOptical.shoreProximity(distance: Float(squared).squareRoot() * Float(Land.cellLength) / Float(WorldCoordinate.unitsPerMetre))
    }

    /// `isLand` is asked once of each cell, those past the map's edge too.
    init(rows: ClosedRange<Int>, columns: ClosedRange<Int>, isLand: (_ row: Int, _ column: Int) -> Bool) {
        firstRow = rows.lowerBound - Self.margin
        firstColumn = columns.lowerBound - Self.margin
        self.rows = rows.count + 2 * Self.margin
        self.columns = columns.count + 2 * Self.margin
        land = []
        land.reserveCapacity(self.rows * self.columns)
        for row in firstRow..<(firstRow + self.rows) {
            for column in firstColumn..<(firstColumn + self.columns) { land.append(isLand(row, column)) }
        }
    }

    private func isLand(_ row: Int, _ column: Int) -> Bool {
        let r = row - firstRow, c = column - firstColumn
        return r >= 0 && r < rows && c >= 0 && c < columns && land[r * columns + c]
    }

    /// Whether land touches the grid's corner (`row`, `column`).
    private func isShore(_ row: Int, _ column: Int) -> Bool {
        isLand(row - 1, column - 1) || isLand(row - 1, column) || isLand(row, column - 1) || isLand(row, column)
    }

    /// How near the shore the grid's corner (`row`, `column`) is: 1 where
    /// land touches it (``Map3DWaterAtmosphereOptical/channelProximity`` on
    /// water one cell wide, whose every corner land touches), 0.45 a cell
    /// out, 0 from three.
    func proximity(row: Int, column: Int) -> Float {
        if isShore(row, column) {
            for r in (row - 1)...row {
                for c in (column - 1)...column where !isLand(r, c) {
                    if !(isShore(r, c) && isShore(r, c + 1) && isShore(r + 1, c) && isShore(r + 1, c + 1)) { return 1 }
                }
            }
            return Map3DWaterAtmosphereOptical.channelProximity
        }
        var nearest = Int.max
        for down in -Self.reach..<Self.reach {
            let dr = max(down, -down - 1)
            for along in -Self.reach..<Self.reach {
                let dc = max(along, -along - 1), away = dr * dr + dc * dc
                if away < nearest, isLand(row + down, column + along) { nearest = away }
            }
        }
        return nearest < Self.proximities.count ? Self.proximities[nearest] : 0
    }
}
