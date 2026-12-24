import Foundation
import GameCore

/// Decision 517 續 (BUILD3D-3, PR 3): the ground as a scene draws it, kept
/// for taps (``Map3DPick``): the heights at the 64 m grid's corners
/// (``Land/cellLength``) over the scene's region, each square split from
/// its north-west corner to its south-east one as the scene's ground quads
/// are. Until this the pick read only the world's ground
/// (``GameWorld/groundHeight(at:)``), and on a real-world map the blocks
/// the world has not read were sea level there while the scene drew the
/// heights file's hills.
///
/// Past the region (a chunk streamed in later), a corner is worked out by
/// the scene's own rule: the world's ground where it has read it, else the
/// heights file's, else 0 m; past the world's edge, the edge's.
///
/// Decision 1054 (GROUND-FIXED-LEVELS): and then settled as the scene
/// settles its own corners (``Map3DFixedLevels/settled(row:column:own:levels:levelling:)``):
/// at a fixed level's height, else levelled on a real-world map (decision
/// 737). Until this a corner past the region was the world's raw one, up
/// to ``Map3DLevelledGround/reach`` from the ground the block streamed in
/// there draws, so what moves by this grid (a bus, an aircraft, a cable
/// car, the camera) stepped 2 to 3.5 m at the region's edge on a hill and
/// stood that far off the ground beyond it.
public struct Map3DGroundGrid: Sendable {
    /// The corner of the first row and column kept.
    public let firstRow: Int
    public let firstColumn: Int
    /// How many corners each way.
    public let rows: Int
    public let columns: Int
    let heights: [Float]
    let originX: Double
    let originY: Double
    let file: Map3DScene.FileGround?
    /// Decision 1054: the scene's fixed levels, for the corners past the
    /// kept ones and for what moves over a level (``fixedLevel(x:z:)``).
    let levels: Map3DFixedLevels
    /// Decision 1054: what the scene's levelled ground (decision 737)
    /// holds as the world's; `nil` on a map not of the real world, where
    /// nothing is levelled.
    let levelling: Levelling?
    /// The corners past the kept ones, worked out once.
    private let memo = Map3DLevelledGround.Memo()

    /// Decision 1054: what ``Map3DLevelledGround`` needs besides the
    /// world's ground to level a corner as the scene did: the cells of
    /// the player's track and how far the world's corners run.
    struct Levelling: Sendable {
        let held: Set<Map3DScene.ChunkKey>
        /// Decision 1987: ``Map3DLevelledGround/terraced``.
        let terraced: Set<Map3DScene.ChunkKey>
        let lastRow: Int
        let lastColumn: Int
        /// Decision 1057: the scene's water heights (``Map3DWaterLevels``),
        /// with what it has worked out; `nil` where it levels none.
        let water: Map3DWaterLevels?
        let waterGrid: WaterGrid?
        let dry: Set<Map3DScene.ChunkKey>

        init(_ ground: Map3DLevelledGround) {
            held = ground.held
            terraced = ground.terraced
            lastRow = ground.lastRow
            lastColumn = ground.lastColumn
            water = ground.waterLevels
            waterGrid = ground.waterSource?.grid?.water
            dry = ground.waterSource?.dry ?? []
        }
    }

    init(originX: Double, originY: Double, firstRow: Int, firstColumn: Int, rows: Int, columns: Int, heights: [Float],
         file: Map3DScene.FileGround?, levels: Map3DFixedLevels = Map3DFixedLevels(), levelling: Levelling? = nil) {
        precondition(heights.count == rows * columns)
        self.originX = originX
        self.originY = originY
        self.firstRow = firstRow
        self.firstColumn = firstColumn
        self.rows = rows
        self.columns = columns
        self.heights = heights
        self.file = file
        self.levels = levels
        self.levelling = levelling
    }

    /// The kept height at the 64 m grid's corner (`row`, `column`), in
    /// metres; `nil` outside what the scene drew.
    public func corner(row: Int, column: Int) -> Float? {
        guard (0..<rows).contains(row - firstRow), (0..<columns).contains(column - firstColumn) else { return nil }
        return heights[(row - firstRow) * columns + column - firstColumn]
    }

    /// Decision 1054: the height of the 64 m grid's corner (`row`,
    /// `column`) past the kept ones, in metres, as a scene whose region
    /// holds it draws it: its water's (decision 1057); a fixed level's; on a real-world map the
    /// levelled ground's, from `world`'s corners round it; else `world`'s
    /// own.
    func settled(row: Int, column: Int, world: GameWorld) -> Float {
        // Decision 1057: a corner of the water by the scene's own rule.
        if let levelling, let level = Map3DLevelledGround.dryLevel(row: row, column: column, dry: levelling.dry, fixed: levels) { return level }
        if let levelling, let water = levelling.water {
            let source = Map3DWaterLevels.Source(world: world, file: file, grid: levelling.waterGrid, dry: levelling.dry)
            if let level = water.corner(row: row, column: column, of: source) {
                // But the world's own where a dry cell of the track holds it.
                guard Map3DLevelledGround.trackHolds(row: row, column: column, held: levelling.held, isWater: { water.level(row: $0, column: $1, of: source) != nil })
                else { return level }
                return memo.raw(Map3DScene.ChunkKey(column: column, row: row)) {
                    Map3DScene.Builder.steadyCorner(row: row, column: column, world: world, file: file)
                }
            }
        }
        if let level = levels.height(row: row, column: column) { return level }
        let key = Map3DScene.ChunkKey(column: column, row: row)
        return memo.corner(key) {
            // The world's own corner as any region reads it (decision 406).
            func raw(_ row: Int, _ column: Int) -> Float {
                memo.raw(Map3DScene.ChunkKey(column: column, row: row)) {
                    Map3DScene.Builder.steadyCorner(row: row, column: column, world: world, file: file)
                }
            }
            guard let levelling else { return raw(row, column) }
            // Decision 1057: the whole map's water, as the scene's levelling.
            let source = Map3DWaterLevels.Source(world: world, file: file, grid: levelling.waterGrid, dry: levelling.dry)
            func wet(_ row: Int, _ column: Int) -> Bool {
                levelling.water?.isWet(row: row, column: column, of: source) ?? Map3DLevelledGround.isWet(row: row, column: column, world: world)
            }
            guard !Map3DLevelledGround.holds(row: row, column: column, held: levelling.held, terraced: levelling.terraced, lastRow: levelling.lastRow,
                                             lastColumn: levelling.lastColumn, wet: wet) else { return raw(row, column) }
            return Map3DLevelledGround.levelled(row: row, column: column, fixed: levels, raw: raw, wet: wet)
        }
    }

    /// Decision 1054: the fixed level over scene point (`x`, `z`) and its
    /// height there by its own rule (``Map3DFixedLevels/level(x:y:)``):
    /// the water a pier stands over, the runway an aircraft rolls on;
    /// `nil` outside every level.
    func fixedLevel(x: Float, z: Float) -> Map3DFixedLevels.Corner? {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        return levels.level(x: originX + Double(x) * metre, y: originY + Double(z) * metre)
    }

    /// Decision 1056: the ground's height at scene point (`x`, `z`) from
    /// the kept corners alone, as ``height(x:z:world:)`` reads it; `nil`
    /// where one of its square's corners is not kept.
    func keptHeight(x: Float, z: Float) -> Float? {
        let cell = Double(Land.cellLength), metre = Double(WorldCoordinate.unitsPerMetre)
        let worldX = originX + Double(x) * metre, worldY = originY + Double(z) * metre
        let column = Int((worldX / cell).rounded(.down)), row = Int((worldY / cell).rounded(.down))
        guard let a = corner(row: row, column: column), let b = corner(row: row + 1, column: column),
              let c = corner(row: row + 1, column: column + 1), let d = corner(row: row, column: column + 1) else { return nil }
        let fx = Float(worldX / cell - Double(column)), fy = Float(worldY / cell - Double(row))
        return fy >= fx ? a + fx * (c - b) + fy * (b - a) : a + fx * (d - a) + fy * (c - d)
    }

    /// The ground's height, in metres, at scene point (`x`, `z`) as the
    /// scene draws it; outside the kept corners, by the scene's rule on
    /// `world` (``settled(row:column:world:)``).
    public func height(x: Float, z: Float, world: GameWorld) -> Float {
        let cell = Double(Land.cellLength), metre = Double(WorldCoordinate.unitsPerMetre)
        let worldX = originX + Double(x) * metre, worldY = originY + Double(z) * metre
        let column = Int((worldX / cell).rounded(.down)), row = Int((worldY / cell).rounded(.down))
        let fx = Float(worldX / cell - Double(column)), fy = Float(worldY / cell - Double(row))
        func at(_ row: Int, _ column: Int) -> Float {
            corner(row: row, column: column) ?? settled(row: row, column: column, world: world)
        }
        let a = at(row, column), b = at(row + 1, column), c = at(row + 1, column + 1), d = at(row, column + 1)
        // a (0, 0), b (0, 1), c (1, 1), d (1, 0) in (fx, fy): the
        // triangles a b c and a c d, as the scene's quads.
        return fy >= fx ? a + fx * (c - b) + fy * (b - a) : a + fx * (d - a) + fy * (c - d)
    }
}
