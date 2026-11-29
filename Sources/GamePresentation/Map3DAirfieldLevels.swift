import Foundation
import GameCore

// Decision 1056 (AIRFIELD-LEVEL, the all-objects height plan's ticket G,
// the audit's O6 to O8): an airfield's ground is level. Until this a
// runway lay on the drawn ground's 64 m corners as a road does, and on an
// island's hill it rose and fell with them: Nangan's 21 m either side of
// the line between its ends, at up to 11%, 5 m from one edge to the
// other; the aircraft rolled through the rises.
//
// Each runway is now one plane: along its centre line the straight line
// fitted to the world's dry ground under it (so as little as can be is
// cut or filled), at most ``Map3DAirfieldLevels/grade`` steep, and level
// across. The 64 m cells the runways, the taxiways and the aprons lie on
// are registered as fixed levels (decision 1054,
// ``Map3DScene/Builder/fix(_:)``), the runways first: the ground itself
// is drawn at the plane there, and the paving, the lights, the terminals
// and the aircraft, which all stand on the drawn ground, follow.
//
// An airfield with one runway is all in its runway's plane. One with
// several (Taoyuan's two are 9 m apart in height) has each taxiway and
// apron between the planes, nearer the nearer runway's.
//
// The levels are those of every airfield of the map, whatever the region
// built, and worked out from the world's own ground and the whole
// network's track: so regions built apart fix the corners they share
// alike, and the kept ground (``Map3DGroundGrid``) answers the same for
// an airfield far past its scene.

/// Decision 1056: the fixed levels of a map's airfields.
struct Map3DAirfieldLevels: Sendable {
    typealias Level = Map3DFixedLevels.Level
    typealias Key = Map3DScene.ChunkKey

    /// A runway's plane: its centre line's ends, world units, and the
    /// height at each.
    struct Runway: Equatable, Sendable {
        let start: Level.Mark
        let end: Level.Mark

        /// How far world point (`x`, `y`) is from the centre line, world
        /// units, and the plane's height abeam it.
        func reading(x: Double, y: Double) -> (away: Double, height: Float) {
            let dx = end.x - start.x, dy = end.y - start.y, length = dx * dx + dy * dy
            let along = length > 0 ? min(max(((x - start.x) * dx + (y - start.y) * dy) / length, 0), 1) : 0
            let ox = x - (start.x + dx * along), oy = y - (start.y + dy * along)
            return ((ox * ox + oy * oy).squareRoot(), start.height + (end.height - start.height) * Float(along))
        }
    }

    /// The levels, in the order they are registered: each airfield's
    /// runways, then its taxiways and aprons.
    private(set) var levels: [Level] = []
    /// Every runway's plane.
    private(set) var runways: [Runway] = []
    /// The cells of every runway's own level: paved land, whatever a map
    /// of the sea says of a cell at its shore.
    private(set) var runwayCells: Set<Key> = []

    /// The steepest a runway's plane runs along it: 1.5% (ICAO Annex 14
    /// allows a runway of code 3 or 4 a slope of 1% between its ends and
    /// 1.5% at any part; of code 1 or 2, 2%).
    static let grade = 0.015
    /// Beyond a runway's edge and its ends, and beyond a taxiway's edge,
    /// metres: the cells that far out are level too.
    static let shoulder = 12.0
    static let taxiwayShoulder = 4.0
    /// How far apart the ground under a runway is read for its plane, and
    /// the marks of a taxiway's or an apron's level are, metres.
    static let reading = 32.0, marking = 64.0

    /// The levels of `fields` laid on `world` by `frame`. `raw` is the
    /// world's own ground at a corner of the 64 m grid (row, column), as
    /// every region reads it; `held` the cells of the player's track,
    /// whole network: a taxiway's or an apron's cell within two of one
    /// stays the world's, as the track's own height is (decision 124).
    init(fields: RealAirfields, frame: RealWorldFrame, world: GameWorld, held: Set<Key>, raw: (Int, Int) -> Float) {
        let cell = Double(Land.cellLength), metre = Double(WorldCoordinate.unitsPerMetre)
        let width = Double(world.bounds.width), height = Double(world.bounds.height)
        let lastRow = Int((height / cell).rounded(.down)), lastColumn = Int((width / cell).rounded(.down))
        typealias Spot = (x: Double, y: Double)
        func place(_ point: RealAirfields.Point) -> Spot {
            let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
            return (at.x, at.y)
        }
        func onMap(_ p: Spot) -> Bool { p.x >= 0 && p.y >= 0 && p.x < width && p.y < height }
        func key(_ p: Spot) -> Key { Key(column: Int((p.x / cell).rounded(.down)), row: Int((p.y / cell).rounded(.down))) }
        func onMap(_ key: Key) -> Bool { key.row >= 0 && key.column >= 0 && key.row < lastRow && key.column < lastColumn }
        /// The world's ground at `p`, between its cell's corners.
        func ground(_ p: Spot) -> Float {
            let column = Int((p.x / cell).rounded(.down)), row = Int((p.y / cell).rounded(.down))
            let fx = Float(p.x / cell - Double(column)), fy = Float(p.y / cell - Double(row))
            let north = raw(row, column) + (raw(row, column + 1) - raw(row, column)) * fx
            let south = raw(row + 1, column) + (raw(row + 1, column + 1) - raw(row + 1, column)) * fx
            return north + (south - north) * fy
        }
        /// The cells within `half` metres of the line from `a` to `b` and
        /// that far past its ends.
        func cells(from a: Spot, to b: Spot, half: Double, into found: inout Set<Key>) {
            let dx = b.x - a.x, dy = b.y - a.y, length = (dx * dx + dy * dy).squareRoot()
            guard length > 0 else { return }
            let along = (x: dx / length, y: dy / length), reach = half * metre, step = cell / 8
            let steps = Int(((length + 2 * reach) / step).rounded(.up)), across = max(1, Int((2 * reach / step).rounded(.up)))
            for i in 0...steps {
                let s = -reach + (length + 2 * reach) * Double(i) / Double(steps)
                for j in 0...across {
                    let off = -reach + 2 * reach * Double(j) / Double(across)
                    found.insert(key((a.x + along.x * s - along.y * off, a.y + along.y * s + along.x * off)))
                }
            }
        }
        func nearTrack(_ key: Key) -> Bool {
            guard !held.isEmpty else { return false }
            for dr in -2...2 {
                for dc in -2...2 where held.contains(Key(column: key.column + dc, row: key.row + dr)) { return true }
            }
            return false
        }
        /// `line` with a point every ``marking`` metres or less.
        func marked(_ line: [Spot]) -> [Spot] {
            var points: [Spot] = []
            for (a, b) in zip(line, line.dropFirst()) {
                let length = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
                let steps = max(1, Int((length / (Self.marking * metre)).rounded(.up)))
                for step in 0..<steps {
                    let t = Double(step) / Double(steps)
                    points.append((a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t))
                }
            }
            if let last = line.last { points.append(last) }
            return points
        }

        for field in fields.fields {
            // The runways' planes.
            var planes: [Runway] = [], widths: [Double] = []
            for runway in field.runways {
                guard let first = runway.line.first, let last = runway.line.last else { continue }
                let a = place(first), b = place(last)
                guard onMap(a), onMap(b) else { continue }
                let length = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot() / metre
                guard length > 1 else { continue }
                // The straight line nearest the dry ground under it.
                let steps = max(1, Int((length / Self.reading).rounded(.up)))
                var read: [(s: Double, height: Double)] = []
                for step in 0...steps {
                    let t = Double(step) / Double(steps), p: Spot = (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
                    let at = key(p)
                    guard !world.isWater(row: at.row, column: at.column) else { continue }
                    read.append((length * t, Double(ground(p))))
                }
                if read.count < 2 { read = [(0, Double(ground(a))), (length, Double(ground(b)))] }
                let count = Double(read.count)
                let meanS = read.reduce(0) { $0 + $1.s } / count, meanH = read.reduce(0) { $0 + $1.height } / count
                let spread = read.reduce(0) { $0 + ($1.s - meanS) * ($1.s - meanS) }
                var slope = spread > 0 ? read.reduce(0) { $0 + ($1.s - meanS) * ($1.height - meanH) } / spread : 0
                slope = min(max(slope, -Self.grade), Self.grade)
                planes.append(Runway(start: Level.Mark(x: a.x, y: a.y, height: Float(meanH - slope * meanS)),
                                     end: Level.Mark(x: b.x, y: b.y, height: Float(meanH + slope * (length - meanS)))))
                widths.append(Double(runway.width))
            }
            guard !planes.isEmpty else { continue }
            var taken = Set<Key>()
            for (plane, width) in zip(planes, widths) {
                var found = Set<Key>()
                cells(from: (plane.start.x, plane.start.y), to: (plane.end.x, plane.end.y), half: width / 2 + Self.shoulder, into: &found)
                found = found.filter(onMap)
                taken.formUnion(found)
                runwayCells.formUnion(found)
                levels.append(.sloping(.ground, cells: found, from: plane.start, to: plane.end))
            }
            runways += planes
            /// The airfield's height at `p`: its runway's plane abeam it;
            /// between several runways' planes, nearer the nearer one's.
            func level(_ p: Spot) -> Float {
                guard planes.count > 1 else { return planes[0].reading(x: p.x, y: p.y).height }
                var sum = 0.0, weight = 0.0
                for plane in planes {
                    let found = plane.reading(x: p.x, y: p.y), away = max(found.away / metre, 1)
                    sum += Double(found.height) / (away * away)
                    weight += 1 / (away * away)
                }
                return Float(sum / weight)
            }
            /// The cells of `found` a taxiway or an apron fixes: on the
            /// map, dry, off the runways' and clear of the track.
            func free(_ found: Set<Key>) -> Set<Key> {
                found.filter { onMap($0) && !taken.contains($0) && !world.isWater(row: $0.row, column: $0.column) && !nearTrack($0) }
            }
            var paved: [(cells: Set<Key>, line: [Spot])] = []
            for taxiway in field.taxiways {
                let line = taxiway.line.map(place)
                var found = Set<Key>()
                for (a, b) in zip(line, line.dropFirst()) { cells(from: a, to: b, half: Double(taxiway.width) / 2 + Self.taxiwayShoulder, into: &found) }
                paved.append((free(found), line))
            }
            for apron in field.aprons where apron.count >= 3 {
                let ring = apron.map(place)
                var found = Set<Key>()
                for (index, a) in ring.enumerated() { cells(from: a, to: ring[(index + 1) % ring.count], half: Self.taxiwayShoulder, into: &found) }
                let low = key((ring.map(\.x).min() ?? 0, ring.map(\.y).min() ?? 0)), high = key((ring.map(\.x).max() ?? 0, ring.map(\.y).max() ?? 0))
                let outline = ring.map { (x: Float($0.x - ring[0].x), z: Float($0.y - ring[0].y)) }
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        // A cell with its middle or a corner in the apron.
                        for (fx, fy) in [(0.5, 0.5), (0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)] {
                            let x = (Double(column) + fx) * cell - ring[0].x, y = (Double(row) + fy) * cell - ring[0].y
                            if Map3DScene.Builder.NoBuild.inside(Float(x), Float(y), outline) {
                                found.insert(Key(column: column, row: row))
                                break
                            }
                        }
                    }
                }
                paved.append((free(found), ring + [ring[0]]))
            }
            if planes.count == 1 {
                let all = paved.reduce(into: Set<Key>()) { $0.formUnion($1.cells) }
                if !all.isEmpty { levels.append(.sloping(.ground, cells: all, from: planes[0].start, to: planes[0].end)) }
            } else {
                for piece in paved where !piece.cells.isEmpty {
                    let marks = marked(piece.line).map { Level.Mark(x: $0.x, y: $0.y, height: level($0)) }
                    if let made = Level.along(.ground, cells: piece.cells, line: marks) { levels.append(made) }
                }
            }
        }
    }

    // MARK: Kept

    /// What a map's levels are of: its airfields, its track and its
    /// ground, by the ground under each airfield.
    private struct Mark: Equatable {
        let fields: Int
        let width: Int64, height: Int64
        let held: Set<Key>
        let grounds: [Float]
    }

    private static let kept = Map3DLocked<(mark: Mark, levels: Map3DAirfieldLevels)?>(nil)

    /// ``init(fields:frame:world:held:raw:)``, kept for the map last asked
    /// of: every block of a scene asks for the same levels.
    static func levels(of fields: RealAirfields, frame: RealWorldFrame, world: GameWorld, held: Set<Key>, raw: (Int, Int) -> Float) -> Map3DAirfieldLevels {
        let cell = Double(Land.cellLength)
        let grounds = fields.fields.map { field -> Float in
            let at = frame.worldPosition(latitude: field.at.latitude, longitude: field.at.longitude)
            return raw(Int((at.y / cell).rounded(.down)), Int((at.x / cell).rounded(.down)))
        }
        let mark = Mark(fields: fields.fields.count, width: world.bounds.width, height: world.bounds.height, held: held, grounds: grounds)
        if let known = kept.withLock({ $0 }), known.mark == mark { return known.levels }
        let made = Map3DAirfieldLevels(fields: fields, frame: frame, world: world, held: held, raw: raw)
        kept.withLock { $0 = (mark, made) }
        return made
    }
}

extension Map3DScene.Builder {
    /// Decision 1056: fixes the ground of `fields`' airfields at their
    /// levels (``Map3DAirfieldLevels``), `snapshot`'s track kept clear.
    /// Called once ``levelGround(under:)`` has been, before anything is
    /// laid on the ground.
    mutating func fixAirfields(_ fields: RealAirfields, frame: RealWorldFrame, under snapshot: RailwaySnapshot) {
        let world = world, file = fileGround
        let made = Map3DAirfieldLevels.levels(of: fields, frame: frame, world: world, held: shared.samples(of: snapshot).cells) {
            Self.steadyCorner(row: $0, column: $1, world: world, file: file)
        }
        fix(made.levels)
    }
}
