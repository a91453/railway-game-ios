import Foundation
import GameCore

// Decision 1057 (WATER-LEVEL, the all-objects height plan's ticket H): the
// water of a real-world map lies level. Until this a water cell's corners
// were the world's own (decisions 132, 737), the heights file read at each
// 64 m corner, and a corner a water cell shares with the land is the
// land's: the sea rose 3.67 m up Tsim Sha Tsui's shore, a lake's arm stood
// at every height of the hillsides round it, and a river's surface leaned
// over to its higher bank. Everything on the water followed: the base
// map's water areas (laid on the drawn ground), the ferries and their
// piers, the foot of a bridge's piers.
//
// The rule, of the world's water cells alone (GameCore's, untouched), so a
// region built apart, a block rebuilt and the ground kept for what moves
// (``Map3DGroundGrid``) all work out the same height for a cell:
//
// - A **closed water** (a lake, a pond: the water cells joined side to
//   side, no more than ``Map3DWaterLevels/most`` of them) is one height:
//   the lowest ground of its shore.
// - **Open water** (the sea and what runs into it, a river, a reservoir on
//   one) takes, at each cell, the lowest corner within
//   ``Map3DWaterLevels/reach`` cells along the water (a cell's corners
//   wholly in water before its shore's, where the heights read the water's
//   own surface): a river no higher than either bank and falling with them
//   down its course; and 0 m where that is within ``Map3DWaterLevels/tide``
//   of it: the sea to its shore and into its harbours.
//
// A corner a water cell touches is then at the lowest of its water cells'
// heights, so the land beside the water runs down to it within its own
// cell, as a shore does (decision 1054). The cells of a scene's region are
// registered as fixed levels of water (``Map3DScene/Builder/fix(_:)``),
// the sea's before a river's, for what asks the water's height
// (``Map3DScene/Builder/fixedLevel(at:)``, ``Map3DGroundGrid/fixedLevel(x:z:)``:
// a pier, a bridge over it); the corners themselves are answered by the
// rule wherever they are asked, past the registered cells too.
//
// Presentation only: GameCore's water cells and ground, ``TrackRise``'s
// clearance over water, the saves and the golden scenarios are untouched.
// The references keep no water level (the owner's `Simulator/` has no
// terrain; OpenTTD and Simutrans keep the sea at one height of their tile
// grid, ideas only): the rule is this project's own.

/// Decision 1057: the heights of a real-world map's water cells, worked
/// out from the world's water and its ground as each is asked for and kept.
final class Map3DWaterLevels: @unchecked Sendable {
    typealias Key = Map3DScene.ChunkKey

    /// The most cells of a water that is one height (some 16 km²: Sun Moon
    /// Lake is 2,000); a larger one is open water.
    static let most = 4_096
    /// How many cells along open water a cell reads its height from.
    static let reach = 6
    /// Open water no higher than this, in metres, is the sea's: the
    /// heights are whole metres, and read the sea and a river's mouth as 0
    /// or 1 m from corner to corner.
    static let tide: Float = 1
    /// A shore's corner this far under the middle of its shore, in
    /// metres, is a fault of the heights, not the shore's lowest.
    static let fault: Float = 30

    private let lock = NSLock()
    /// Each water cell's height worked out.
    private var levels: [Key: Float] = [:]
    /// The cells known to be of open water.
    private var open: Set<Key> = []
    /// Each open cell's own lowest corner (``low(_:_:)``).
    private var lows: [Key: Float] = [:]
    private var raws: [Key: Float] = [:]
    private var wet: [Key: Bool] = [:]
    private var corners: [Key: Float?] = [:]

    /// The world's water and ground, as whoever asks holds them.
    struct Source: Sendable {
        let world: GameWorld
        let file: Map3DScene.FileGround?
        /// The whole map's water, laid over the world by its frame: the
        /// world holds water only in the land blocks it has read
        /// (``WaterGrid/cells(frame:bounds:in:)``), and a block read later
        /// reads these same cells.
        let grid: (water: WaterGrid, frame: RealWorldFrame)?

        /// Cells that are land whatever the water says: a runway's
        /// (``Map3DScene/Builder/WaterState/dry``).
        let dry: Set<Key>

        init(world: GameWorld, file: Map3DScene.FileGround?, grid: WaterGrid?, dry: Set<Key> = []) {
            self.world = world
            self.dry = dry
            self.file = file
            self.grid = grid.flatMap { grid in RealWorldFrame(world: world).map { (grid, $0) } }
        }
    }

    /// Whether the world's cell `key` is water: the world's own, or the
    /// whole map's where its middle lies.
    private func isWater(_ key: Key, _ source: Source) -> Bool {
        if let known = wet[key] { return known }
        var found = !source.dry.contains(key) && source.world.isWater(row: key.row, column: key.column)
        if !found, !source.dry.contains(key), let grid = source.grid, key.row >= 0, key.column >= 0,
           key.row < Land.rows(in: source.world.bounds), key.column < Land.columns(in: source.world.bounds) {
            let length = Double(Land.cellLength)
            let at = grid.frame.coordinate(worldX: (Double(key.column) + 0.5) * length, worldY: (Double(key.row) + 0.5) * length)
            found = grid.water.isWater(latitude: at.latitude, longitude: at.longitude)
        }
        wet[key] = found
        return found
    }

    private static let sides = [(0, -1), (-1, 0), (1, 0), (0, 1)]
    /// The cells round a corner, from its own row and column.
    private static let round = [(-1, -1), (-1, 0), (0, -1), (0, 0)]

    /// The height of the water cell (`row`, `column`), in metres; `nil` on
    /// land.
    func level(row: Int, column: Int, of source: Source) -> Float? {
        let key = Key(column: column, row: row)
        lock.lock()
        defer { lock.unlock() }
        guard isWater(key, source) else { return nil }
        return level(key, source)
    }

    /// The height of the 64 m grid's corner (`row`, `column`) where a
    /// water cell touches it: the lowest of those cells'; `nil` where
    /// none does.
    func corner(row: Int, column: Int, of source: Source) -> Float? {
        let key = Key(column: column, row: row)
        lock.lock()
        defer { lock.unlock() }
        if let known = corners[key] { return known }
        var lowest: Float?
        for (dr, dc) in Self.round {
            let cell = Key(column: column + dc, row: row + dr)
            guard isWater(cell, source) else { continue }
            let level = level(cell, source)
            lowest = min(lowest ?? level, level)
        }
        corners[key] = .some(lowest)
        return lowest
    }

    /// Whether a water cell touches the 64 m grid's corner (`row`,
    /// `column`).
    func isWet(row: Int, column: Int, of source: Source) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let known = corners[Key(column: column, row: row)] { return known != nil }
        return Self.round.contains { isWater(Key(column: column + $0.1, row: row + $0.0), source) }
    }

    // MARK: The rule (under the lock)

    /// The world's own corner (`row`, `column`), as any region reads it
    /// (decision 406).
    private func raw(_ row: Int, _ column: Int, _ source: Source) -> Float {
        let key = Key(column: column, row: row)
        if let known = raws[key] { return known }
        let found = Map3DScene.Builder.steadyCorner(row: row, column: column, world: source.world, file: source.file)
        raws[key] = found
        return found
    }

    /// The lowest of the water cell `key`'s corners wholly in water (the
    /// cells round it all water), where the heights are the water's own;
    /// of all four where none is.
    private func low(_ key: Key, _ source: Source) -> Float {
        if let known = lows[key] { return known }
        var inside: Float?, any = Float.infinity
        for (row, column) in [(key.row, key.column), (key.row, key.column + 1), (key.row + 1, key.column), (key.row + 1, key.column + 1)] {
            let height = raw(row, column, source)
            any = min(any, height)
            let wet = [(-1, -1), (-1, 0), (0, -1), (0, 0)].allSatisfy { isWater(Key(column: column + $0.1, row: row + $0.0), source) }
            if wet { inside = min(inside ?? height, height) }
        }
        let found = inside ?? any
        lows[key] = found
        return found
    }

    private func level(_ key: Key, _ source: Source) -> Float {
        if let known = levels[key] { return known }
        if !open.contains(key), let closed = closed(from: key, source) { return closed }
        // Open water: the lowest within reach along it.
        var lowest = low(key, source)
        var seen: Set<Key> = [key], edge = [key]
        for _ in 0..<Self.reach {
            var next: [Key] = []
            for cell in edge {
                for (dr, dc) in Self.sides {
                    let beside = Key(column: cell.column + dc, row: cell.row + dr)
                    guard !seen.contains(beside), isWater(beside, source) else { continue }
                    seen.insert(beside)
                    next.append(beside)
                    lowest = min(lowest, low(beside, source))
                }
            }
            edge = next
        }
        // The sea, and a river's mouth as far as the tide: 0 m.
        if lowest <= Self.tide { lowest = 0 }
        levels[key] = lowest
        return lowest
    }

    /// The one height of the closed water `key` is of, kept for all its
    /// cells; `nil` (and its cells found so far kept as open) when it is
    /// of more than ``most`` cells.
    private func closed(from key: Key, _ source: Source) -> Float? {
        var seen: Set<Key> = [key], edge = [key]
        while !edge.isEmpty {
            var next: [Key] = []
            for cell in edge {
                for (dr, dc) in Self.sides {
                    let beside = Key(column: cell.column + dc, row: cell.row + dr)
                    guard !seen.contains(beside), isWater(beside, source) else { continue }
                    // One water: what holds an open cell is open.
                    guard !open.contains(beside), seen.count < Self.most else {
                        open.formUnion(seen)
                        return nil
                    }
                    seen.insert(beside)
                    next.append(beside)
                }
            }
            edge = next
        }
        // Its shore: the corners it shares with the land. The heights
        // inside it are not all its surface (Sun Moon Lake's read 0 to
        // 733 m at a tenth of them, under a surface at 747 m).
        var shore: [Float] = [], any = Float.infinity
        var read: Set<Key> = []
        for cell in seen {
            for (row, column) in [(cell.row, cell.column), (cell.row, cell.column + 1), (cell.row + 1, cell.column), (cell.row + 1, cell.column + 1)]
            where read.insert(Key(column: column, row: row)).inserted {
                let height = raw(row, column, source)
                any = min(any, height)
                if !Self.round.allSatisfy({ seen.contains(Key(column: column + $0.1, row: row + $0.0)) }) { shore.append(height) }
            }
        }
        shore.sort()
        // The lowest of its shore, but none a fault of the heights: more
        // than ``fault`` under the shore's middle.
        let found = shore.isEmpty ? any : shore.first { $0 >= shore[shore.count / 2] - Self.fault } ?? any
        for cell in seen { levels[cell] = found }
        return found
    }
}

extension Map3DScene.Builder {
    // MARK: Water levels

    /// Decision 976: what the water's levels are worked out of, kept
    /// while the scene is built (``LayerStates/water``).
    struct WaterState {
        /// The whole map's water, read or not: the world holds water only
        /// in the land blocks it has read. Set before
        /// ``levelGround(under:)``; `nil` leaves the world's own.
        var grid: WaterGrid?
        /// Cells that are land whatever the water says (a runway's): set
        /// before ``levelGround(under:)``, the same for every scene and
        /// block of a map (``keepRunwaysDry(_:frame:under:)``).
        var dry: Set<ChunkKey> = []
        /// The corners a water cell touches, at the bank's height
        /// (``bankGround(x:z:)``); NaN at a corner none does.
        var banks = CornerHeights()
        /// Decision 2259: the base map's shorelines, for how near one its
        /// water's vertices are. Set before its areas are laid.
        var shore = Map3DWaterShore()
    }

    /// Decision 1057: `fields`' runways' cells are land whatever the
    /// water says (``WaterState/dry``; decision 1056's planes are laid on them,
    /// ``fixAirfields(_:frame:under:)``): called before
    /// ``levelGround(under:)``, of every scene and block alike.
    mutating func keepRunwaysDry(_ fields: RealAirfields, frame: RealWorldFrame, under snapshot: RailwaySnapshot) {
        let world = world, file = fileGround
        state.water.dry = Map3DAirfieldLevels.levels(of: fields, frame: frame, world: world, held: shared.samples(of: snapshot).cells) {
            Self.steadyCorner(row: $0, column: $1, world: world, file: file)
        }.runwayCells
    }

    /// Cells round the region whose water is registered with its own.
    static let waterMargin = 2

    /// Decision 1057: the water cells of the region and ``waterMargin``
    /// round it as fixed levels of water, each height's cells one level,
    /// the lowest first (the sea before a river). Called with the ground
    /// levelled (``levelGround(under:)``), on a real-world map.
    mutating func fixWater() {
        guard let water = levelling?.waterLevels, let source = levelling?.waterSource else { return }
        let cell = Double(Land.cellLength)
        let firstColumn = Int((region.minX / cell).rounded(.down)) - Self.waterMargin
        let lastColumn = Int((region.maxX / cell).rounded(.up)) - 1 + Self.waterMargin
        let firstRow = Int((region.minY / cell).rounded(.down)) - Self.waterMargin
        let lastRow = Int((region.maxY / cell).rounded(.up)) - 1 + Self.waterMargin
        guard firstColumn <= lastColumn, firstRow <= lastRow else { return }
        var cells: [Float: Set<ChunkKey>] = [:]
        for row in firstRow...lastRow {
            for column in firstColumn...lastColumn {
                guard let level = water.level(row: row, column: column, of: source) else { continue }
                cells[level, default: []].insert(ChunkKey(column: column, row: row))
            }
        }
        fix(cells.keys.sorted().map { .flat(.water, cells: cells[$0] ?? [], height: $0) })
    }

    /// Decision 1057: the ground a road's bed is laid over at scene point
    /// (`x`, `z`): the drawn ground (``drawnGround(x:z:)``), but a corner
    /// a water cell touches read at the bank's height
    /// (``bankCorner(row:column:)``), not the water's. The drawn ground of a cell beside the water runs
    /// down to it across the whole cell (the 64 m grid has no room for a
    /// bank), and a road along the shore, or up to a bridge's end, laid
    /// on that leaned 10 to 20 % towards the water: its bed stays at the
    /// bank's height, as it was before the water lay level, on its wall
    /// (``Map3DRoadBed/wall``) where the ground falls away under it.
    /// Decision 1057: the bank's height at the 64 m grid's corner (`row`,
    /// `column`) a water cell touches: what the corner was before the
    /// water lay level, the world's own where the track holds it, else
    /// levelled with the corners round it (decision 737), wet or dry.
    func bankCorner(row: Int, column: Int) -> Float {
        guard let levelling else { return steadyCorner(row: row, column: column) }
        let dry: (Int, Int) -> Bool = { _, _ in false }
        guard !Map3DLevelledGround.holds(row: row, column: column, held: levelling.held, terraced: levelling.terraced, lastRow: levelling.lastRow,
                                         lastColumn: levelling.lastColumn, wet: dry) else { return steadyCorner(row: row, column: column) }
        return Map3DLevelledGround.levelled(row: row, column: column, fixed: Map3DFixedLevels(), raw: levelling.rawCorner, wet: dry)
    }

    mutating func bankGround(x: Float, z: Float) -> Float {
        guard let water = levelling?.waterLevels, let source = levelling?.waterSource else { return drawnGround(x: x, z: z) }
        let cell = Double(Land.cellLength)
        let worldX = originX + Double(x) * Self.metre, worldY = originY + Double(z) * Self.metre
        let column = Int((worldX / cell).rounded(.down)), row = Int((worldY / cell).rounded(.down))
        let fx = Float(worldX / cell - Double(column)), fy = Float(worldY / cell - Double(row))
        func at(_ row: Int, _ column: Int, _ builder: inout Self) -> Float {
            let bank: Float
            if let known = builder.state.water.banks[row, column] {
                bank = known
            } else {
                bank = water.isWet(row: row, column: column, of: source) ? builder.bankCorner(row: row, column: column) : .nan
                builder.state.water.banks[row, column] = bank
            }
            return bank.isNaN ? builder.groundCorner(row: row, column: column) : bank
        }
        let a = at(row, column, &self), b = at(row + 1, column, &self), c = at(row + 1, column + 1, &self), d = at(row, column + 1, &self)
        // As ``drawnGround(x:z:)``'s two triangles.
        return fy >= fx ? a + fx * (c - b) + fy * (b - a) : a + fx * (d - a) + fy * (c - d)
    }
}

extension Map3DGroundGrid {
    /// Decision 1057: the water's height at scene point (`x`, `z`), in
    /// metres, by the scene's own rule on `world` (``Map3DWaterLevels``),
    /// within the scene's region and past it: what a pier stands over, a
    /// boat floats on. `nil` on land, and on a map not of the real world.
    func waterLevel(x: Float, z: Float, world: GameWorld) -> Float? {
        guard let water = levelling?.water else { return nil }
        let cell = Double(Land.cellLength), metre = Double(WorldCoordinate.unitsPerMetre)
        let column = Int(((originX + Double(x) * metre) / cell).rounded(.down)), row = Int(((originY + Double(z) * metre) / cell).rounded(.down))
        return water.level(row: row, column: column, of: Map3DWaterLevels.Source(world: world, file: file, grid: levelling?.waterGrid, dry: levelling?.dry ?? []))
    }
}
