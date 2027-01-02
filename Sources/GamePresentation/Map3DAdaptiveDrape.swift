import Foundation

// Decision 2373: a finer ground laid over part of the 3D map (a steep
// hillside, a landmark on a slope, a river bank) without making the whole
// map's 64 m ground finer: one continuous height function, and a mesh that
// is fine only where the ground bends.
//
// The method is ported from the terrain drape of Slop New York
// (https://github.com/mrdoob/slop-newyork) as extended for Taipei in
// https://github.com/hebe13579/slop-taipei, both under the MIT License
// (Copyright (c) 2026 Mr.doob; `Resources/Licenses/MIT-notices.txt`).
// Decision 2373 lists what is the same and what is not.
//
// This file is the numbers alone, line by line Android's
// `Map3DAdaptiveDrapeEngine.kt`; change both together
// (`adaptive_drape_ios.txt` compares them). Nothing draws them yet.
//
// Everything is in the scene's metres: x east, y up, z south. A ring is flat,
// [x, z, x, z, …], and closes itself.

/// 0 up to 0, 1 from 1 on, level at both ends.
@inline(__always)
private func smoothstep(_ t: Double) -> Double {
    t * t * (3 - 2 * t)
}

/// A box on the ground.
public struct Map3DDrapeRect: Hashable, Sendable {
    public let minX, minZ, maxX, maxZ: Double

    public init(minX: Double, minZ: Double, maxX: Double, maxZ: Double) {
        self.minX = minX
        self.minZ = minZ
        self.maxX = maxX
        self.maxZ = maxZ
    }

    var isSound: Bool {
        minX.isFinite && minZ.isFinite && maxX.isFinite && maxZ.isFinite && minX <= maxX && minZ <= maxZ
    }

    /// 1 inside the box, falling to 0 over `feather` metres outside it; 0 for non-finite coordinates.
    public func weight(x: Double, z: Double, feather: Double) -> Double {
        guard x.isFinite, z.isFinite else { return 0 }
        let dx = max(minX - x, 0, x - maxX), dz = max(minZ - z, 0, z - maxZ)
        let distance = (dx * dx + dz * dz).squareRoot()
        if distance <= 0 { return 1 }
        guard feather.isFinite, distance < feather else { return 0 }
        return smoothstep(1 - distance / feather)
    }
}

/// Heights in whole metres at evenly spaced postings, row 0 the northernmost.
public struct Map3DDrapeGrid: Sendable {
    /// Where the north-western posting lies.
    public let originX, originZ: Double
    /// Metres between postings, east and south.
    public let stepX, stepZ: Double
    public let columns, rows: Int
    public let heights: [Int16]

    /// `nil` for a grid of less than one cell, a step that is not a length or
    /// the wrong number of heights.
    public init?(originX: Double, originZ: Double, stepX: Double, stepZ: Double, columns: Int, rows: Int, heights: [Int16]) {
        guard originX.isFinite, originZ.isFinite, stepX.isFinite, stepZ.isFinite, stepX > 0, stepZ > 0,
              (2...1 << 20).contains(columns), (2...1 << 20).contains(rows), heights.count == columns * rows
        else { return nil }
        self.originX = originX
        self.originZ = originZ
        self.stepX = stepX
        self.stepZ = stepZ
        self.columns = columns
        self.rows = rows
        self.heights = heights
    }

    /// The bilinear blend of the four postings round the point; past the
    /// grid's edge (or for non-finite coordinates), clamped to the edge.
    public func height(x: Double, z: Double) -> Double {
        let across = x.isFinite ? min(max((x - originX) / stepX, 0), Double(columns - 1)) : 0
        let down = z.isFinite ? min(max((z - originZ) / stepZ, 0), Double(rows - 1)) : 0
        let column = min(Int(across), columns - 2), row = min(Int(down), rows - 2)
        let dx = across - Double(column), dz = down - Double(row)
        let at = row * columns + column
        return Double(heights[at]) * (1 - dx) * (1 - dz) + Double(heights[at + 1]) * dx * (1 - dz)
            + Double(heights[at + columns]) * (1 - dx) * dz + Double(heights[at + columns + 1]) * dx * dz
    }
}

/// Ground held level inside a ring (a landmark's grounds, a river), easing
/// back to the hillside over `feather` metres outside it.
public struct Map3DDrapeFlatSite: Sendable {
    public let ring: [Double]
    public let feather: Double
    /// The height inside the ring; `nil` leaves the map's own ground there as
    /// it is.
    public let height: Double?
    /// The ring's box, `feather` wider all round.
    private let reach: Map3DDrapeRect?

    public init(ring: [Double], feather: Double, height: Double?) {
        let ring = ring.count.isMultiple(of: 2) ? ring : Array(ring.dropLast())
        self.ring = ring
        self.feather = max(feather, 0)
        self.height = height
        guard ring.count >= 6, ring.allSatisfy(\.isFinite), feather.isFinite, height?.isFinite ?? true else {
            reach = nil
            return
        }
        var minX = ring[0], maxX = ring[0], minZ = ring[1], maxZ = ring[1]
        for index in stride(from: 2, to: ring.count, by: 2) {
            minX = min(minX, ring[index])
            maxX = max(maxX, ring[index])
            minZ = min(minZ, ring[index + 1])
            maxZ = max(maxZ, ring[index + 1])
        }
        reach = Map3DDrapeRect(minX: minX - self.feather, minZ: minZ - self.feather, maxX: maxX + self.feather, maxZ: maxZ + self.feather)
    }

    /// Fewer than three corners, or a number that is not one: it does nothing.
    var isSound: Bool { reach != nil }

    func reaches(west: Double, north: Double, east: Double, south: Double) -> Bool {
        guard let reach else { return false }
        return east >= reach.minX && west <= reach.maxX && south >= reach.minZ && north <= reach.maxZ
    }

    /// How much of the hillside is left at a point: 0 inside the ring, 1 from
    /// `feather` metres outside it on.
    public func factor(x: Double, z: Double) -> Double {
        guard let reach, x >= reach.minX, x <= reach.maxX, z >= reach.minZ, z <= reach.maxZ else { return 1 }
        var isInside = false, nearest = Double.infinity
        var previous = ring.count - 2
        for index in stride(from: 0, to: ring.count, by: 2) {
            let ax = ring[index], az = ring[index + 1], bx = ring[previous], bz = ring[previous + 1]
            if (az > z) != (bz > z), x < (bx - ax) * (z - az) / (bz - az) + ax { isInside.toggle() }
            let dx = bx - ax, dz = bz - az, length = dx * dx + dz * dz
            let along = length > 0 ? max(0, min(1, ((x - ax) * dx + (z - az) * dz) / length)) : 0
            let offX = x - (ax + along * dx), offZ = z - (az + along * dz)
            nearest = min(nearest, offX * offX + offZ * offZ)
            previous = index
        }
        if isInside { return 0 }
        let distance = nearest.squareRoot()
        return distance < feather ? smoothstep(distance / feather) : 1
    }
}

/// The one height function everything on the draped ground asks: the ground
/// itself, the roads on it, a building's foot. With one answer there are no
/// two heights to disagree at an edge.
public struct Map3DAdaptiveDrapeField: Sendable {
    /// Metres over which the finer heights give way to the map's own ground
    /// outside a box.
    public static let feather = 200.0

    /// Off, every height is the map's own ground.
    public var isEnabled = true
    public let grid: Map3DDrapeGrid
    /// Where the finer heights hold in full.
    public let rects: [Map3DDrapeRect]
    public let feather: Double
    /// Level grounds, the ones that win where rings overlap first, and after
    /// them the water.
    let levels: [Map3DDrapeFlatSite]
    /// The map's own ground, which the drape leaves and comes back to.
    private let base: @Sendable (Double, Double) -> Double

    /// `sites` and `waters` are level only inside `rects`: across the feather
    /// they go over into the map's own ground as the hillside does. Where a
    /// site stands in the water, the site wins.
    public init(
        grid: Map3DDrapeGrid, rects: [Map3DDrapeRect], feather: Double = Map3DAdaptiveDrapeField.feather,
        sites: [Map3DDrapeFlatSite] = [], waters: [Map3DDrapeFlatSite] = [],
        base: @escaping @Sendable (_ x: Double, _ z: Double) -> Double = { _, _ in 0 }
    ) {
        self.grid = grid
        self.rects = rects.filter(\.isSound)
        self.feather = feather.isFinite ? max(feather, 0) : 0
        levels = (sites + waters).filter(\.isSound)
        self.base = base
    }

    /// 1 inside a box, 0 from `feather` metres outside every box on; the most
    /// any box gives.
    public func weight(x: Double, z: Double) -> Double {
        var most = 0.0
        for rect in rects {
            most = max(most, rect.weight(x: x, z: z, feather: feather))
            if most >= 1 { break }
        }
        return most
    }

    public func height(x: Double, z: Double) -> Double {
        guard isEnabled else { return base(x, z) }
        let weight = weight(x: x, z: z)
        guard weight > 0 else { return base(x, z) }
        let full = levelled(x: x, z: z)
        guard weight < 1 else { return full }
        let ground = base(x, z)
        return ground + (full - ground) * weight
    }

    /// Whether the ground in a box inside one cell of the grid is the grid's
    /// own bilinear blend and nothing else.
    func isPlain(west: Double, north: Double, east: Double, south: Double) -> Bool {
        isEnabled && rects.contains { $0.minX <= west && $0.maxX >= east && $0.minZ <= north && $0.maxZ >= south }
            && !levels.contains { $0.reaches(west: west, north: north, east: east, south: south) }
    }

    /// The finer heights with the level grounds and the water let into them.
    /// Between two level grounds the one nearer in its own feather counts for
    /// more, without end as its ring is reached, so each ring is met at its
    /// own height.
    private func levelled(x: Double, z: Double) -> Double {
        var least = 1.0, sum = 0.0, total = 0.0
        for level in levels {
            let factor = level.factor(x: x, z: z)
            guard factor < 1 else { continue }
            let height = level.height ?? base(x, z)
            guard factor > 1e-9 else { return height }
            let pull = (1 - factor) / factor
            sum += height * pull
            total += pull
            least = min(least, factor)
        }
        let hillside = grid.height(x: x, z: z)
        guard total > 0 else { return hillside }
        let level = sum / total
        return level + (hillside - level) * least
    }
}

/// Where the ground is worth making finer: within reach of a road. Far from
/// every road an open hillside can be coarse, for there is nothing on it to
/// bury.
public struct Map3DDrapeRefineMask: Sendable {
    public static let cell = 25.0
    public static let radius = 150.0
    private let cells: Set<Int64>

    /// `roads` are lines, flat like a ring but open.
    public init(roads: [[Double]], radius: Double = Map3DDrapeRefineMask.radius) {
        var on: Set<Int64> = []
        for road in roads where road.allSatisfy(\.isFinite) {
            for index in stride(from: 0, to: road.count - 3, by: 2) {
                let x = road[index], z = road[index + 1], dx = road[index + 2] - x, dz = road[index + 3] - z
                let pieces = max(1, Int(((dx * dx + dz * dz).squareRoot() / 10).rounded(.up)))
                for piece in 0...pieces {
                    let along = Double(piece) / Double(pieces)
                    on.insert(Self.key(Self.index(x + dx * along), Self.index(z + dz * along)))
                }
            }
        }
        let reach = Int((max(radius, 0) / Self.cell).rounded(.up))
        var cells: Set<Int64> = []
        for cell in on {
            let column = Int(Int32(truncatingIfNeeded: cell)), row = Int(cell >> 32)
            for down in -reach...reach {
                for across in -reach...reach { cells.insert(Self.key(column + across, row + down)) }
            }
        }
        self.cells = cells
    }

    public func refines(x: Double, z: Double) -> Bool {
        cells.contains(Self.key(Self.index(x), Self.index(z)))
    }

    private static func index(_ place: Double) -> Int { Int((place / cell).rounded(.down)) }
    private static func key(_ column: Int, _ row: Int) -> Int64 { Int64(row) << 32 | Int64(UInt32(truncatingIfNeeded: column)) }
}

/// The draped ground as triangles, seen from above counter-clockwise.
public struct Map3DAdaptiveDrapeMesh: Sendable {
    public struct Stats: Hashable, Sendable {
        /// Cells of the grid it covers, and how many of them could be split.
        public var cells = 0, refinedCells = 0
        /// Quads split into four, and quads left at the end.
        public var splits = 0, leaves = 0
        /// Leaves beside finer ones, drawn as a fan that takes in the finer
        /// ones' corners.
        public var stitched = 0
        public var deepest = 0
        /// Leaves still off by more than allowed when the depth ran out.
        public var capped = 0
        /// How far the leaves of the refined cells ride over the ground and
        /// sag under it, at the points looked at.
        public var worstBurial = 0.0, worstSag = 0.0
    }

    /// The scene's place that `positions` count x and z from (a map is
    /// hundreds of kilometres wide, too far for a `Float` to keep millimetres).
    public let originX, originZ: Double
    /// x, y, z of each vertex; y is the scene's own.
    public let positions: [Float]
    public let indices: [UInt32]
    public let stats: Stats

    public var vertexCount: Int { positions.count / 3 }
    public var triangleCount: Int { indices.count / 3 }
}

/// One mesh over a field's boxes and their feathers: a quad to each cell of
/// the grid, split in four, and again, only where it does not lie on the
/// ground.
///
/// The quads start on the grid's own lines because the ground bends sharply
/// there and nowhere else: a triangle across such a line is off by its width,
/// one inside a cell by the square of it, so four quads for one leave a
/// quarter of the error.
public enum Map3DAdaptiveDrapeMeshBuilder {
    /// Beyond this a cell of 58 m would be cut under 25 cm.
    static let deepestAllowed = 8

    /// `burialToleranceM` is how far a triangle may ride over the ground (and
    /// bury a road on it), `sagToleranceM` how far under it (and leave the
    /// road in the air). `mask` keeps the splitting near the roads; without
    /// one every cell may be split.
    public static func build(
        field: Map3DAdaptiveDrapeField, burialToleranceM: Double = 0.02, sagToleranceM: Double = 0.10, maxDepth: Int = 4,
        mask: Map3DDrapeRefineMask? = nil
    ) -> Map3DAdaptiveDrapeMesh {
        var work = Work(field: field, burial: burialToleranceM, sag: sagToleranceM, depth: min(max(maxDepth, 0), deepestAllowed))
        return work.build(mask: mask)
    }

    /// A corner of a level ground: a place looked at however large the quad
    /// round it, so a small pad inside one cell is not missed.
    private struct Pin {
        let x, z, height: Double
    }

    private struct Leaf {
        let u, v, side: Int
    }

    private struct Work {
        let field: Map3DAdaptiveDrapeField
        let burial, sag: Double
        /// A cell's side in lattice steps is 2 to this.
        let depth: Int
        var firstColumn = 0, firstRow = 0
        /// Every corner of every quad, by its place on the lattice.
        var known: [Int64: UInt32] = [:]
        var heights: [Double] = []
        var positions: [Float] = []
        var indices: [UInt32] = []
        var leaves: [Leaf] = []
        var stats = Map3DAdaptiveDrapeMesh.Stats()

        init(field: Map3DAdaptiveDrapeField, burial: Double, sag: Double, depth: Int) {
            self.field = field
            self.burial = burial
            self.sag = sag
            self.depth = depth
        }

        private var side: Int { 1 << depth }
        private func x(_ u: Int) -> Double { field.grid.originX + field.grid.stepX * (Double(firstColumn) + Double(u) / Double(side)) }
        private func z(_ v: Int) -> Double { field.grid.originZ + field.grid.stepZ * (Double(firstRow) + Double(v) / Double(side)) }
        private static func key(_ u: Int, _ v: Int) -> Int64 { Int64(v) << 32 | Int64(u) }

        mutating func build(mask: Map3DDrapeRefineMask?) -> Map3DAdaptiveDrapeMesh {
            let grid = field.grid
            // The cells any box or its feather reaches, each once, by row and
            // then column.
            let boxes = field.rects.map { rect in
                let left = Int(((rect.minX - field.feather - grid.originX) / grid.stepX).rounded(.down))
                let top = Int(((rect.minZ - field.feather - grid.originZ) / grid.stepZ).rounded(.down))
                let right = Int(((rect.maxX + field.feather - grid.originX) / grid.stepX).rounded(.up))
                let bottom = Int(((rect.maxZ + field.feather - grid.originZ) / grid.stepZ).rounded(.up))
                return (left: left, top: top, right: max(right, left + 1), bottom: max(bottom, top + 1))
            }
            guard let left = boxes.map(\.left).min(), let top = boxes.map(\.top).min(), let bottom = boxes.map(\.bottom).max() else {
                return Map3DAdaptiveDrapeMesh(originX: grid.originX, originZ: grid.originZ, positions: [], indices: [], stats: stats)
            }
            firstColumn = left
            firstRow = top
            let pins = field.levels.flatMap { level in
                stride(from: 0, to: level.ring.count, by: 2).map { index in
                    let x = level.ring[index], z = level.ring[index + 1]
                    return Pin(x: x, z: z, height: field.height(x: x, z: z))
                }
            }
            for row in top..<bottom {
                let spans = boxes.filter { $0.top <= row && row < $0.bottom }
                guard let first = spans.map(\.left).min(), let last = spans.map(\.right).max() else { continue }
                let v = (row - top) * side
                let rowPins = pins.filter { $0.z >= z(v) && $0.z <= z(v + side) }
                for column in first..<last where spans.contains(where: { $0.left <= column && column < $0.right }) {
                    let u = (column - left) * side
                    stats.cells += 1
                    if mask?.refines(x: x(u) + grid.stepX / 2, z: z(v) + grid.stepZ / 2) ?? true {
                        stats.refinedCells += 1
                        split(u, v, side, 0, rowPins)
                    } else {
                        _ = corners(u, v, side)
                        leaves.append(Leaf(u: u, v: v, side: side))
                    }
                }
            }
            for leaf in leaves { draw(leaf) }
            stats.leaves = leaves.count
            return Map3DAdaptiveDrapeMesh(
                originX: grid.originX + grid.stepX * Double(left), originZ: grid.originZ + grid.stepZ * Double(top),
                positions: positions, indices: indices, stats: stats
            )
        }

        private mutating func add(_ u: Int, _ v: Int, _ height: Double) -> UInt32 {
            let index = UInt32(heights.count)
            heights.append(height)
            positions.append(Float(field.grid.stepX * (Double(u) / Double(side))))
            positions.append(Float(height))
            positions.append(Float(field.grid.stepZ * (Double(v) / Double(side))))
            return index
        }

        private mutating func corner(_ u: Int, _ v: Int) -> UInt32 {
            let key = Self.key(u, v)
            if let index = known[key] { return index }
            let index = add(u, v, field.height(x: x(u), z: z(v)))
            known[key] = index
            return index
        }

        /// North-west, south-west, south-east, north-east.
        private mutating func corners(_ u: Int, _ v: Int, _ side: Int) -> (UInt32, UInt32, UInt32, UInt32) {
            (corner(u, v), corner(u, v + side), corner(u + side, v + side), corner(u + side, v))
        }

        /// How far the quad's two triangles ride over the ground and sag under
        /// it, at most. On plain ground the most is at the middle of the edge
        /// they share, so one look there is exact; where a feather bends the
        /// ground as well, a look every quarter of the quad's side and at the
        /// pins.
        private func error(_ west: Double, _ north: Double, _ east: Double, _ south: Double,
                           _ nw: Double, _ sw: Double, _ se: Double, _ ne: Double, _ pins: [Pin]) -> (over: Double, under: Double) {
            let width = east - west, length = south - north
            if field.isPlain(west: west, north: north, east: east, south: south) {
                let off = (nw + se) / 2 - field.height(x: west + width / 2, z: north + length / 2)
                return (max(off, 0), max(-off, 0))
            }
            var over = 0.0, under = 0.0
            func look(_ across: Double, _ down: Double, _ height: Double) {
                let plane = across >= down ? nw + (ne - nw) * across + (se - ne) * down : nw + (sw - nw) * down + (se - sw) * across
                over = max(over, plane - height)
                under = max(under, height - plane)
            }
            for row in 0...4 {
                for column in 0...4 {
                    let across = Double(column) / 4, down = Double(row) / 4
                    look(across, down, field.height(x: west + width * across, z: north + length * down))
                }
            }
            for pin in pins { look((pin.x - west) / width, (pin.z - north) / length, pin.height) }
            return (over, under)
        }

        private mutating func split(_ u: Int, _ v: Int, _ side: Int, _ level: Int, _ pins: [Pin]) {
            let west = x(u), north = z(v), east = x(u + side), south = z(v + side)
            let pins = pins.filter { $0.x >= west && $0.x <= east && $0.z >= north && $0.z <= south }
            let (nw, sw, se, ne) = corners(u, v, side)
            let off = error(west, north, east, south, heights[Int(nw)], heights[Int(sw)], heights[Int(se)], heights[Int(ne)], pins)
            let isWithin = off.over <= burial && off.under <= sag
            if isWithin || level >= depth {
                leaves.append(Leaf(u: u, v: v, side: side))
                stats.deepest = max(stats.deepest, level)
                if !isWithin { stats.capped += 1 }
                stats.worstBurial = max(stats.worstBurial, off.over)
                stats.worstSag = max(stats.worstSag, off.under)
                return
            }
            stats.splits += 1
            let half = side / 2
            split(u, v, half, level + 1, pins)
            split(u + half, v, half, level + 1, pins)
            split(u, v + half, half, level + 1, pins)
            split(u + half, v + half, half, level + 1, pins)
        }

        /// The corners finer quads have put on the edge from `a` to `b`, in
        /// that order. A finer quad halves the edge before it quarters it, so
        /// no corner in the middle means none at all.
        private func between(_ au: Int, _ av: Int, _ bu: Int, _ bv: Int, _ found: inout [UInt32]) {
            guard abs(bu - au) + abs(bv - av) > 1 else { return }
            let u = (au + bu) / 2, v = (av + bv) / 2
            guard let middle = known[Self.key(u, v)] else { return }
            between(au, av, u, v, &found)
            found.append(middle)
            between(u, v, bu, bv, &found)
        }

        /// Two triangles, or, beside finer quads, a fan round the middle
        /// through every corner on the edges: the edge is then the same edge
        /// from both sides, and there is no gap to see through.
        private mutating func draw(_ leaf: Leaf) {
            let (u, v, side) = (leaf.u, leaf.v, leaf.side)
            let (nw, sw, se, ne) = corners(u, v, side)
            var rim = [nw]
            between(u, v, u, v + side, &rim)
            rim.append(sw)
            between(u, v + side, u + side, v + side, &rim)
            rim.append(se)
            between(u + side, v + side, u + side, v, &rim)
            rim.append(ne)
            between(u + side, v, u, v, &rim)
            guard rim.count > 4 else {
                indices += [nw, se, ne, nw, sw, se]
                return
            }
            stats.stitched += 1
            let half = side / 2
            let middle = add(u + half, v + half, field.height(x: x(u + half), z: z(v + half)))
            for index in rim.indices {
                indices += [middle, rim[index], rim[index + 1 == rim.count ? 0 : index + 1]]
            }
        }
    }
}
