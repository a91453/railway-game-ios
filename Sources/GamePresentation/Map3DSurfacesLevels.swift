import GameCore

// Decision 1054 (GROUND-FIXED-LEVELS, the all-objects height plan's
// ticket D): the shared height layer (decision 1051, `Map3DSurfaces.swift`)
// answers for four surfaces, the terrain, a roadbed, a deck and a cutting.
// The audit of 2026-11-29 (the private assets repository's
// `docs/audits/all-objects-height-placement-2026-11-29/`) found a fifth
// that every layer had worked out its own way or not at all: a **fixed
// level**, a stretch of ground whose height a rule sets and the 64 m
// terrain does not: a runway (a plane between its two ends, level across),
// the sea (0 m), a lake (one level), a river (falling along its course,
// level across). A runway on Nangan rose and fell 21 m along its length
// and Sun Moon Lake's surface stood at 263 heights, because each followed
// the terrain's corners.
//
// A fixed level is registered here once (``Map3DScene/Builder/fix(_:)``),
// before anything reads the ground, and from then on the ground itself is
// at that level there: the 64 m corners of the level's cells take its
// rule's height (``Map3DScene/Builder/groundCorner(row:column:)``), are not
// levelled (decision 737, as a corner the track holds is not), and the
// corners round them are levelled towards them. Everything that stands on
// the drawn ground (the paving, the lights, the buildings, what moves by
// the kept grid, ``Map3DGroundGrid``) then follows without a rule of its
// own.
//
// This ticket registers nothing: with no level registered every scene
// builds as it did. The airfields (ticket G) and the water (ticket H)
// register theirs.

/// Decision 1054: the fixed levels of a 3D scene: the cells of the 64 m
/// grid whose ground a rule sets, and what each corner of them is fixed at.
struct Map3DFixedLevels: Sendable {
    /// One fixed level: its cells and the rule of its height.
    struct Level: Equatable, Sendable {
        /// What lies at the level. Where two levels meet, the water's
        /// stands: water lies level, and the land beside it runs down to
        /// it within its own cell, as a shore does.
        enum Kind: Hashable, Sendable {
            case water
            case ground
        }

        /// A point of a level's rule: a place on the map, in world
        /// units, and the height there, in metres over the sea.
        struct Mark: Equatable, Sendable {
            let x: Double
            let y: Double
            let height: Float
        }

        let kind: Kind
        /// The cells of the 64 m grid (``Land/cellLength``) the level
        /// covers, by column and row. All four corners of each are fixed.
        let cells: Set<Map3DScene.ChunkKey>
        /// The rule: the height along a line of marks, level across it.
        /// One mark is one height everywhere.
        let line: [Mark]

        /// One height over all of `cells`: the sea, a lake.
        static func flat(_ kind: Kind, cells: Set<Map3DScene.ChunkKey>, height: Float) -> Level {
            Level(kind: kind, cells: cells, line: [Mark(x: 0, y: 0, height: height)])
        }

        /// A plane over `cells` from `start` to `end`, level across the
        /// line between them and at each end's height past it: a runway
        /// between its two thresholds.
        static func sloping(_ kind: Kind, cells: Set<Map3DScene.ChunkKey>, from start: Mark, to end: Mark) -> Level {
            Level(kind: kind, cells: cells, line: [start, end])
        }

        /// The heights along `line` over `cells`, level across it: a
        /// river down its course. `nil` without a mark.
        static func along(_ kind: Kind, cells: Set<Map3DScene.ChunkKey>, line: [Mark]) -> Level? {
            line.isEmpty ? nil : Level(kind: kind, cells: cells, line: line)
        }

        /// The level's height at world point (`x`, `y`), in metres: that
        /// of the nearest point of its line, between the marks either
        /// side of it.
        func height(x: Double, y: Double) -> Float {
            guard line.count > 1 else { return line.first?.height ?? 0 }
            var best = Double.infinity, height = line[0].height
            for (a, b) in zip(line, line.dropFirst()) {
                let dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
                let along = length > 0 ? min(max(((x - a.x) * dx + (y - a.y) * dy) / length, 0), 1) : 0
                let ox = x - (a.x + dx * along), oy = y - (a.y + dy * along), away = ox * ox + oy * oy
                if away < best {
                    best = away
                    height = a.height + (b.height - a.height) * Float(along)
                }
            }
            return height
        }
    }

    /// What a corner of the 64 m grid is fixed at.
    struct Corner: Equatable, Sendable {
        let height: Float
        let kind: Level.Kind
    }

    /// The levels registered, in the order they were.
    private(set) var levels: [Level] = []
    /// Each fixed corner (by column and row), and each covered cell's
    /// level (its place in ``levels``).
    private var corners: [Map3DScene.ChunkKey: Corner] = [:]
    private var cells: [Map3DScene.ChunkKey: Int] = [:]

    var isEmpty: Bool { levels.isEmpty && corners.isEmpty }

    /// Registers `level`. A corner or a cell two levels claim is the
    /// water's before the ground's, and of two of a kind the one
    /// registered first: so regions built apart register the levels of a
    /// kind that touch in the same order (the sea before a river, a
    /// runway before its taxiways), and fix the corners they share alike.
    mutating func add(_ level: Level) {
        let cell = Double(Land.cellLength), index = levels.count
        levels.append(level)
        func yields(_ kind: Level.Kind?) -> Bool { kind == nil || (kind == .ground && level.kind == .water) }
        for key in level.cells {
            if yields(cells[key].map { levels[$0].kind }) { cells[key] = index }
            for (row, column) in [(key.row, key.column), (key.row, key.column + 1), (key.row + 1, key.column), (key.row + 1, key.column + 1)] {
                let corner = Map3DScene.ChunkKey(column: column, row: row)
                guard yields(corners[corner]?.kind) else { continue }
                corners[corner] = Corner(height: level.height(x: Double(column) * cell, y: Double(row) * cell), kind: level.kind)
            }
        }
    }

    /// Decision 2061: fixes one corner of the ground at `height` without a
    /// level over the cells round it: they stay ordinary ground, whose roads
    /// are smoothed as everywhere. A corner a level holds is left the level's.
    mutating func fix(row: Int, column: Int, height: Float) {
        let corner = Map3DScene.ChunkKey(column: column, row: row)
        if corners[corner] == nil { corners[corner] = Corner(height: height, kind: .ground) }
    }

    /// What the 64 m grid's corner (`row`, `column`) is fixed at; `nil`
    /// where no level's cell touches it.
    func corner(row: Int, column: Int) -> Corner? {
        corners.isEmpty ? nil : corners[Map3DScene.ChunkKey(column: column, row: row)]
    }

    /// The height the corner (`row`, `column`) is fixed at, in metres.
    func height(row: Int, column: Int) -> Float? {
        corner(row: row, column: column)?.height
    }

    /// The level over the 64 m cell (`row`, `column`); `nil` outside all.
    func level(row: Int, column: Int) -> Level? {
        cells[Map3DScene.ChunkKey(column: column, row: row)].map { levels[$0] }
    }

    /// The fixed level at world point (`x`, `y`) by its own rule (the
    /// drawn ground there runs between its cell's corners, which a
    /// neighbouring level may hold): the water's height a pier stands
    /// over, the runway's an aircraft rolls on. `nil` outside every level.
    func level(x: Double, y: Double) -> Corner? {
        guard !cells.isEmpty else { return nil }
        let cell = Double(Land.cellLength)
        guard let level = level(row: Int((y / cell).rounded(.down)), column: Int((x / cell).rounded(.down))) else { return nil }
        return Corner(height: level.height(x: x, y: y), kind: level.kind)
    }

    /// The drawn height of the 64 m grid's corner (`row`, `column`) whose
    /// own height (the world's) is `own`: a fixed level's; else, on a
    /// real-world map, the levelled ground's (decision 737); else its own.
    static func settled(row: Int, column: Int, own: Float, levels: Map3DFixedLevels, levelling: Map3DLevelledGround?) -> Float {
        // The levelled ground holds the levels too, and asks them first.
        if let levelling { return levelling.corner(row: row, column: column, own: own) }
        return levels.height(row: row, column: column) ?? own
    }
}

extension Map3DScene.Builder {
    // MARK: Fixed levels

    /// Decision 1054: registers `levels` (``Map3DFixedLevels/add(_:)``),
    /// in their order. Called before anything is laid on the ground, as
    /// ``levelGround(under:)`` is: what was worked out of the ground so
    /// far is forgotten, not what was already built on it.
    mutating func fix(_ levels: [Map3DFixedLevels.Level]) {
        guard !levels.isEmpty else { return }
        for level in levels { state.levels.add(level) }
        levelling?.fixed = state.levels
        corners = CornerHeights(region: region)
    }

    /// Decision 1054: the drawn height of the 64 m grid's corner (`row`,
    /// `column`) whose own height is `own`
    /// (``Map3DFixedLevels/settled(row:column:own:levels:levelling:)``).
    func settledCorner(row: Int, column: Int, own: Float) -> Float {
        Map3DFixedLevels.settled(row: row, column: column, own: own, levels: state.levels, levelling: levelling)
    }

    /// Decision 1054: the fixed level holding level point `p` and its
    /// height there by its own rule; `nil` outside every level.
    func fixedLevel(at p: Map3DBaseMap.Point) -> Map3DFixedLevels.Corner? {
        state.levels.level(x: originX + p.x * Self.metre, y: originY + p.z * Self.metre)
    }
}
