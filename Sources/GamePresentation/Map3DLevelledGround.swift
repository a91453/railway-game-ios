import Foundation
import GameCore

// Decision 737 (ROAD-FLATTEN; the owner, 2026-11-14: 「道路凹凸不平 可以跟
// 收購路線那種邏輯 差不多盡量鋪平嗎」): on a real-world map the 3D map's
// ground is levelled before anything is laid on it. The world's ground is
// the Copernicus surface model on 64 m corners in whole metres (decision
// 124), which counts the city's buildings and trees as ground: through flat
// central Taipei a main road rose and fell five times a kilometre at up to
// 5% (`docs/decisions/737.md`), and as the roads, their paint, the street
// furniture and the buildings all stand on the drawn ground, all of them
// rose and fell with it.
//
// As a bought line's track is laid (``TrackRise``, decision 132: the
// ground's mean over 160 m either way), each drawn corner is the Gaussian
// mean of the corners within ``Map3DLevelledGround/radius`` cells (some
// 130 m each way), moved at most ``Map3DLevelledGround/reach`` from the
// world's: a plane is left as it is, so a hillside keeps its slope, and a
// ridge or a valley floor moves at most that far. The corners the world's
// own ground must stay under are not moved: those of a cell the player's
// track runs through and the cells next to them (its heights are the
// world's, decision 124, and a station's canopy shadows and banks reach
// out flat from it), of a
// water cell (its surface is level, decision 132), and those near the
// world's edge, where the mean would lean.
//
// Decision 1054: nor are the corners of a fixed level
// (``Map3DFixedLevels``: a runway, a lake): they are at their level's
// height, and the corners round them are levelled towards it, their mean
// reading the level where one is and leaving its water out.
//
// Presentation only: GameCore's ground, the saves and the golden scenarios
// are untouched. The references have no such filter (the owner's
// `Simulator/` smooths a track's grade, not the ground; OpenTTD and
// Simutrans keep their own tile heights, ideas only): the filter is this
// project's own.

/// The 3D map's levelled ground on a real-world map (decision 737): each
/// 64 m corner worked out from the world's corners round it.
struct Map3DLevelledGround: Sendable {
    /// How many cells either way a corner's mean reaches.
    static let radius = 3
    /// The Gaussian's spread, in cells (128 m).
    static let spread = 2.0
    /// The most a corner moves from the world's, in metres.
    static let reach: Float = 3
    /// The weight of the corner `offset` cells away along one axis; a
    /// corner's is the product of its two axes'.
    static let weights: [Double] = (-radius...radius).map { offset in
        let d = Double(offset)
        return exp(-d * d / (2 * spread * spread))
    }

    /// The cells (64 m, as ``Map3DScene/ChunkKey``) whose corners stay the
    /// world's: the player's track's, whole network, but where it is deep
    /// in a tunnel (``holding(_:corner:)``).
    let held: Set<Map3DScene.ChunkKey>
    /// Decision 1987: the cells under the terraced landmarks
    /// (``Map3DLandmarkRegistration/terraces``). Track in the cells next to
    /// them does not hold their corners, only track in them: a hillside
    /// temple's ground does not move when the tram that ends below it is
    /// bought.
    let terraced: Set<Map3DScene.ChunkKey>
    /// The world's corners in rows `firstRow...`, columns `firstColumn...`,
    /// read once for the scene's region and round it; past them ``raw``.
    let firstRow: Int, firstColumn: Int, rows: Int, columns: Int
    let heights: [Float]
    let wet: [Bool]
    /// The world's corners, in cells: those within ``radius`` of them are
    /// not moved.
    let lastRow: Int, lastColumn: Int
    /// The world's corner (`row`, `column`) and whether a cell round it is
    /// water, past the kept ones.
    let raw: @Sendable (Int, Int) -> Float
    let water: @Sendable (Int, Int) -> Bool
    /// Decision 1054: the scene's fixed levels, whose corners are theirs.
    /// What was worked out before a level was registered is forgotten.
    var fixed = Map3DFixedLevels() {
        didSet { memo = Memo() }
    }
    /// Decision 1057: the heights of the world's water (``Map3DWaterLevels``)
    /// and what they are worked out of: a corner a water cell touches is at
    /// its water's height, not the world's own.
    var waterLevels: Map3DWaterLevels?
    var waterSource: Map3DWaterLevels.Source?
    /// The corners worked out, shared by the scene's copies of this
    /// ground: ``Map3DScene/Builder/ground(x:y:)`` reads them far past the
    /// kept ones (a real line's whole window).
    private(set) var memo = Memo()

    final class Memo: @unchecked Sendable {
        private let lock = NSLock()
        private var corners: [Map3DScene.ChunkKey: Float] = [:]
        private var raws: [Map3DScene.ChunkKey: Float] = [:]

        func raw(_ key: Map3DScene.ChunkKey, read: () -> Float) -> Float {
            if let known = lock.withLock({ raws[key] }) { return known }
            let found = read()
            lock.withLock { raws[key] = found }
            return found
        }

        func corner(_ key: Map3DScene.ChunkKey, workOut: () -> Float) -> Float {
            if let known = lock.withLock({ corners[key] }) { return known }
            let found = workOut()
            lock.withLock { corners[key] = found }
            return found
        }
    }

    /// Reads the world's corners over rows `rowRange` and columns
    /// `columnRange` and ``radius`` round them.
    init(held: Set<Map3DScene.ChunkKey>, terraced: Set<Map3DScene.ChunkKey> = [], rows rowRange: ClosedRange<Int>, columns columnRange: ClosedRange<Int>, lastRow: Int, lastColumn: Int,
         raw: @escaping @Sendable (Int, Int) -> Float, water: @escaping @Sendable (Int, Int) -> Bool) {
        self.held = held
        self.terraced = terraced
        self.raw = raw
        self.water = water
        self.lastRow = lastRow
        self.lastColumn = lastColumn
        let r = Self.radius
        firstRow = rowRange.lowerBound - r
        firstColumn = columnRange.lowerBound - r
        rows = rowRange.count + 2 * r
        columns = columnRange.count + 2 * r
        var heights: [Float] = [], wet: [Bool] = []
        heights.reserveCapacity(rows * columns)
        wet.reserveCapacity(rows * columns)
        for row in firstRow..<(firstRow + rows) {
            for column in firstColumn..<(firstColumn + columns) {
                heights.append(raw(row, column))
                wet.append(water(row, column))
            }
        }
        self.heights = heights
        self.wet = wet
    }

    func rawCorner(_ row: Int, _ column: Int) -> Float {
        let r = row - firstRow, c = column - firstColumn
        guard r >= 0, c >= 0, r < rows, c < columns else {
            return memo.raw(Map3DScene.ChunkKey(column: column, row: row)) { raw(row, column) }
        }
        return heights[r * columns + c]
    }

    func isWet(_ row: Int, _ column: Int) -> Bool {
        let r = row - firstRow, c = column - firstColumn
        guard r >= 0, c >= 0, r < rows, c < columns else { return water(row, column) }
        return wet[r * columns + c]
    }

    /// Decision 2468: how far under the ground, in metres, track must lie
    /// not to hold it: as deep as a cell is across, past any station's box
    /// or cutting and far past ``reach``.
    static let deep: Float = 64

    /// Decision 2468: the cells of track, each with its highest rail in
    /// world units (`highest`), whose corners stay the world's: all but
    /// those where the track is a tunnel more than ``deep`` under every
    /// corner it would hold (``holds(row:column:)``). Nothing on the ground
    /// there is laid from the rails, and a tunnel moved by two metres under
    /// Hong Kong's Mid-Levels let go of a corner 90 m above it, whose
    /// streets then tipped.
    static func holding(_ highest: [Map3DScene.ChunkKey: Int64], corner: (Int, Int) -> Float) -> Set<Map3DScene.ChunkKey> {
        let metre = Float(WorldCoordinate.unitsPerMetre)
        return Set(highest.filter { cell, rail in
            let top = Float(rail) / metre + deep
            return (-1...2).contains { dr in (-1...2).contains { dc in corner(cell.row + dr, cell.column + dc) <= top } }
        }.keys)
    }

    /// Whether corner (`row`, `column`) stays the world's: a cell round it
    /// is held track or next to it, it is water, or it is near the
    /// world's edge.
    func holds(row: Int, column: Int) -> Bool {
        Self.holds(row: row, column: column, held: held, terraced: terraced, lastRow: lastRow, lastColumn: lastColumn, wet: isWet)
    }

    /// ``holds(row:column:)`` of the track's cells `held` in a world of
    /// `lastRow` by `lastColumn` cells whose water is `wet`: for what
    /// reads the ground past a scene's region (``Map3DGroundGrid``,
    /// decision 1054) as for the scene.
    static func holds(row: Int, column: Int, held: Set<Map3DScene.ChunkKey>, terraced: Set<Map3DScene.ChunkKey>, lastRow: Int, lastColumn: Int, wet: (Int, Int) -> Bool) -> Bool {
        let r = radius
        guard row >= r, column >= r, row <= lastRow - r, column <= lastColumn - r else { return true }
        // The track's cells and one round them: what stands beside the
        // track (a station's canopy shadows, its banks) is laid flat out
        // from the track's height.
        // Decision 1987: but only its own cells' corners under a terraced
        // landmark.
        let near = !terraced.isEmpty && (-1...0).contains { dr in
            (-1...0).contains { dc in terraced.contains(Map3DScene.ChunkKey(column: column + dc, row: row + dr)) }
        } ? -1...0 : -2...1
        for dr in near {
            for dc in near where held.contains(Map3DScene.ChunkKey(column: column + dc, row: row + dr)) {
                return true
            }
        }
        return wet(row, column)
    }

    /// Decision 1057: the height of corner (`row`, `column`) where a cell
    /// round it is one of the `dry` ones (a runway's) with a level of
    /// ground among `fixed`: that level's there, whatever water touches
    /// the corner (the runway keeps its plane to its edge, and the water
    /// beside it comes up to it as to a sea wall); `nil` elsewhere.
    static func dryLevel(row: Int, column: Int, dry: Set<Map3DScene.ChunkKey>, fixed: Map3DFixedLevels) -> Float? {
        guard !dry.isEmpty, !fixed.isEmpty else { return nil }
        let cell = Double(Land.cellLength)
        for (dr, dc) in [(-1, -1), (-1, 0), (0, -1), (0, 0)] where dry.contains(Map3DScene.ChunkKey(column: column + dc, row: row + dr)) {
            if let level = fixed.level(row: row + dr, column: column + dc), level.kind == .ground {
                return level.height(x: Double(column) * cell, y: Double(row) * cell)
            }
        }
        return nil
    }

    /// Decision 1057: whether a cell round corner (`row`, `column`) is one
    /// of the track's (`held`) and dry: its corners stay the world's, the
    /// water beside it running up to them as it did.
    static func trackHolds(row: Int, column: Int, held: Set<Map3DScene.ChunkKey>, isWater: (Int, Int) -> Bool) -> Bool {
        guard !held.isEmpty else { return false }
        for (dr, dc) in [(-1, -1), (-1, 0), (0, -1), (0, 0)]
        where held.contains(Map3DScene.ChunkKey(column: column + dc, row: row + dr)) && !isWater(row + dr, column + dc) {
            return true
        }
        return false
    }

    /// Whether a cell round corner (`row`, `column`) of `world` is water,
    /// as ``water`` tells it.
    static func isWet(row: Int, column: Int, world: GameWorld) -> Bool {
        world.isWater(row: row - 1, column: column - 1) || world.isWater(row: row - 1, column: column)
            || world.isWater(row: row, column: column - 1) || world.isWater(row: row, column: column)
    }

    /// The drawn height of corner (`row`, `column`): its water's
    /// (decision 1057); a fixed level's (decision 1054); else `own` (the world's there, as the caller
    /// reads it) where it is held, else the mean of the dry corners round
    /// it, at most ``reach`` from the world's.
    func corner(row: Int, column: Int, own: Float) -> Float {
        // Decision 1057: the water's corners by its own rule, the same
        // within the cells registered and past them.
        if let waterSource, let level = Self.dryLevel(row: row, column: column, dry: waterSource.dry, fixed: fixed) { return level }
        if let waterLevels, let waterSource, let level = waterLevels.corner(row: row, column: column, of: waterSource) {
            // But a corner of a dry cell the track runs through stays the
            // world's: the track and its platforms lie at the world's
            // height there, and stood in the air over a shore let down.
            return Self.trackHolds(row: row, column: column, held: held) { waterLevels.level(row: $0, column: $1, of: waterSource) != nil } ? own : level
        }
        if let level = fixed.height(row: row, column: column) { return level }
        guard !holds(row: row, column: column) else { return own }
        // Of the world's corner as every region reads it (decision 406),
        // so the value kept is the same whoever asks first.
        return memo.corner(Map3DScene.ChunkKey(column: column, row: row)) { levelled(row: row, column: column) }
    }

    func levelled(row: Int, column: Int) -> Float {
        Self.levelled(row: row, column: column, fixed: fixed, raw: rawCorner, wet: isWet)
    }

    /// The levelled height of corner (`row`, `column`) of the world whose
    /// corners are `raw` and whose water is `wet`: the mean of the dry
    /// corners round it, at most ``reach`` from its own. Decision 1054: a
    /// corner one of the `fixed` levels holds is read at its level, and
    /// left out where that is water.
    static func levelled(row: Int, column: Int, fixed: Map3DFixedLevels, raw: (Int, Int) -> Float, wet: (Int, Int) -> Bool) -> Float {
        let own = raw(row, column)
        let r = radius
        var sum = 0.0, weight = 0.0
        for dr in -r...r {
            let across = weights[dr + r]
            for dc in -r...r {
                let level = fixed.corner(row: row + dr, column: column + dc)
                guard level?.kind != .water, !wet(row + dr, column + dc) else { continue }
                let w = across * weights[dc + r]
                sum += w * Double(level?.height ?? raw(row + dr, column + dc))
                weight += w
            }
        }
        guard weight > 0 else { return own }
        let moved = Float(sum / weight) - own
        return own + min(max(moved, -reach), reach)
    }
}
