import Foundation
import GameCore

// Decision 865 / 1182 (ROAD-PROFILE-UNIFIED + HK-ROAD-CUTS): every ground road computes a
// smooth longitudinal profile instead of folding at every 64 m ground corner and diagonal:
// - Motorways keep the 5% longitudinal grade cap (Decision 834, `Map3DRoadGrade`).
// - Hong Kong surveyed streets (`StreetLevelGrid`, Decision 1176) sit directly along a
//   longitudinally smoothed surveyed profile (both cutting below and filling above terrain),
//   with vertical concrete retaining walls on uphill cut faces so adjacent buildings and
//   landmark plinths are never sliced.
// - Other regions longitudinally smooth terrain samples (LOESS local linear fit over collinear
//   tile continuations, preserving steady hillside grades and road-bed tests without grid kinks).
// - Road-to-road junctions share exact elevation by explicit class hierarchy (embedded rail /
//   level crossings > motorway > trunk > primary > secondary > tertiary > minor > service;
//   through-roads over terminating branches within equal rank), and bridge/tunnel endpoints meet
//   their adjoining profiles cleanly.
struct Map3DRoadBed: Sendable {
    /// One road of the base map, kept to its tile (a road on the ground, or a bridge's).
    struct Piece: Sendable {
        let onBridge: Bool
        /// Half its bed: its lanes and a pavement, metres.
        let half: Double
        /// Half its lanes, metres (its bed's, where it has no pavement),
        /// and how far over its bed they are drawn (``Map3DScene/Builder/lift(of:)``).
        let lanes: Double
        let lift: Float
        let points: [Point]
        /// How far each point lies along it from the first, metres.
        let distances: [Double]
        /// Its bed's bends: how far along it each lies, and the bed's height there (metres);
        /// straight between them.
        var along: [Double] = []
        var levels: [Float] = []
        /// Which of them the bed turns at by more than a centimetre (ends and grade turns).
        var bent: [Bool] = []
        var kind: Map3DBaseMap.RoadKind = .minor
        var isRamp: Bool = false

        var priority: Int { kind.rawValue * 2 + (isRamp ? 0 : 1) }

        /// The point `distance` metres along it.
        func point(at distance: Double) -> Point {
            var low = 1, high = points.count - 1
            while low < high {
                let middle = (low + high) / 2
                if distances[middle] < distance { low = middle + 1 } else { high = middle }
            }
            let a = points[low - 1], b = points[low]
            let span = distances[low] - distances[low - 1]
            let share = span > 0 ? min(max((distance - distances[low - 1]) / span, 0), 1) : 0
            return Point(x: a.x + (b.x - a.x) * share, z: a.z + (b.z - a.z) * share)
        }
    }

    typealias Point = Map3DBaseMap.Point

    /// How far apart a bed's samples lie, metres.
    static let step: Double = 2
    /// Decision 2237: how far a road that ends on a landmark bridge lies under its deck, metres,
    /// so the deck shows where the two overlap.
    static let underDeck: Float = 0.03
    /// How far under the highest ground across a road its bed sits (to leave kerbs flush).
    static let slack: Float = 0.15
    /// Steepest ramp on side streets / junctions where grade isn't gentler, m/m.
    static let ramp: Float = 0.15
    /// Legacy cap constant kept for compatibility.
    static let tallest: Float = 9
    /// Transition slope when meeting embedded tram/streetcar rails.
    static let streetRamp: Float = 0.03
    /// Height band within which parallel carriageways share elevation.
    static let merged: Float = 1
    /// Parallel carriageway join margin beyond adjacent halves.
    static let join: Double = 1.5
    /// Legacy pass count constant kept for callers.
    static let passes = 3
    /// Chunk determinism reach past region bounds (smaller than `Map3DStreaming.apron = 256`).
    static let reach: Double = 250
    /// Minimum overhang to draw a concrete downhill retaining wall, metres.
    static let wall: Float = 0.5
    /// Minimum cut depth above road/sidewalk edge to draw an uphill vertical retaining wall, metres.
    static let cutWall: Float = 0.12
    /// Douglas-Peucker simplification tolerance for vertical bends, metres.
    static let tolerance: Float = 0.05
    /// Concrete wall embed depth into ground, metres.
    static let wallFoot: Float = 0.3
    /// Decision 1430: horizontal thickness, coping depth and visible drop for a rail, metres.
    static let wallThickness: Float = 0.30
    static let coping: Float = 0.08
    static let railDrop: Float = 2
    /// How high the railing stands, metres.
    static let railHeight: Float = 1
    /// Longitudinal smoothing parameters (local linear LOESS).
    static let smoothRadius: Double = 36
    static let smoothSigma: Double = 16
    static let surveyRadius: Double = 32
    static let surveySigma: Double = 14
    /// Junction anchor Hermite ramp reach limits, metres.
    static let junctionMinReach: Double = 18
    static let junctionMaxReach: Double = 65
    /// Bounds on surveyed street level deviation from bank ground (guards outlier cells).
    static let maxSurveyCut: Float = 10
    static let maxSurveyFill: Float = 8
    /// Maximum vertical gap between parallel carriageways treated as a shared dual roadway.
    static let parallelSyncLimit: Float = 2.5
    /// Decision 2378: how far under a lower road's bed the wall of a road over it reaches, and
    /// how high that wall's coping stands, metres.
    static let dropFoot: Float = 0.03
    static let dropCoping: Float = 0.15
    /// Decision 2360 / 2378: the room a cutting keeps from a building; how near its middle line a
    /// building's corner or side leaves that much of it on that side.
    static let setback: Double = 0.20
    static let tight: Double = 0.6

    var pieces: [Piece] = []
    /// The segments whose beds reach each `cell` m square.
    var cells: [Map3DScene.ChunkKey: [(piece: Int, index: Int)]] = [:]
    /// Cut corridors for non-motorway ground roads (vertical retaining walls; clips terrain & cover only).
    var cuts = Map3DTrenches()
    /// Decision 2237: where a road ends on a landmark bridge's deck.
    var deckEnds: [Point] = []

    /// Building footprint spatial index used to keep road cuts and cut walls from slicing buildings or plinths.
    struct BuildingGuard: Sendable {
        struct Entry: Sendable {
            let minX: Double, minZ: Double, maxX: Double, maxZ: Double
            let ring: [Point]
        }
        private(set) var entries: [Entry] = []
        private(set) var cells: [Map3DScene.ChunkKey: [Int]] = [:]

        var isEmpty: Bool { entries.isEmpty }

        mutating func add(_ buildings: [Map3DFootprints.Building], originX: Double, originY: Double, metre: Double) {
            for b in buildings {
                guard let first = b.rings.first, first.count >= 3 else { continue }
                let ring = first.map { Point(x: ($0.x - originX) / metre, z: ($0.y - originY) / metre) }
                add(ring: ring)
            }
        }

        mutating func add(ring: [Point]) {
            guard ring.count >= 3 else { return }
            var minX = Double.infinity, minZ = Double.infinity, maxX = -Double.infinity, maxZ = -Double.infinity
            for p in ring {
                minX = min(minX, p.x); minZ = min(minZ, p.z)
                maxX = max(maxX, p.x); maxZ = max(maxZ, p.z)
            }
            let idx = entries.count
            entries.append(Entry(minX: minX, minZ: minZ, maxX: maxX, maxZ: maxZ, ring: ring))
            let pad = 2.0
            let lo = Map3DRoadBed.key(minX - pad, minZ - pad), hi = Map3DRoadBed.key(maxX + pad, maxZ + pad)
            guard hi.column - lo.column < 100, hi.row - lo.row < 100 else { return }
            for row in lo.row...hi.row {
                for col in lo.column...hi.column {
                    cells[Map3DScene.ChunkKey(column: col, row: row), default: []].append(idx)
                }
            }
        }

        func contains(_ p: Point, margin: Double = 0.2) -> Bool {
            guard !entries.isEmpty else { return false }
            let lo = Map3DRoadBed.key(p.x - margin, p.z - margin), hi = Map3DRoadBed.key(p.x + margin, p.z + margin)
            for row in lo.row...hi.row {
                for col in lo.column...hi.column {
                    for idx in cells[Map3DScene.ChunkKey(column: col, row: row)] ?? [] {
                        let e = entries[idx]
                        guard p.x >= e.minX - margin, p.x <= e.maxX + margin, p.z >= e.minZ - margin, p.z <= e.maxZ + margin else { continue }
                        if Self.pointInPolygon(p, e.ring) { return true }
                        for (a, b) in zip(e.ring, e.ring.dropFirst() + e.ring.prefix(1)) {
                            if Map3DRoadBridges.nearest(p, a, b).distance <= margin { return true }
                        }
                    }
                }
            }
            return false
        }

        /// A wall can pass a narrow footprint between two samples. Sweep its
        /// half-width plus the cut's setback along the whole centre line.
        func blocksWall(from start: Map3DPoint, to end: Map3DPoint, halfWidth: Float) -> Bool {
            guard !isEmpty else { return false }
            let a = Point(x: Double(start.x), z: Double(start.z))
            let b = Point(x: Double(end.x), z: Double(end.z))
            let margin = Double(halfWidth) + 0.20
            let x0 = min(a.x, b.x) - margin, x1 = max(a.x, b.x) + margin
            let z0 = min(a.z, b.z) - margin, z1 = max(a.z, b.z) + margin
            let lo = Map3DRoadBed.key(x0, z0), hi = Map3DRoadBed.key(x1, z1)
            for row in lo.row...hi.row {
                for column in lo.column...hi.column {
                    for idx in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                        let e = entries[idx]
                        guard e.maxX >= x0, e.minX <= x1, e.maxZ >= z0, e.minZ <= z1 else { continue }
                        if Self.pointInPolygon(a, e.ring) { return true }
                        var c = e.ring.last!
                        for d in e.ring {
                            if Map3DRoadBridges.crossing(a, b, c, d) != nil
                                || Map3DRoadBridges.nearest(d, a, b).distance < margin
                                || Map3DRoadBridges.nearest(a, c, d).distance < margin
                                || Map3DRoadBridges.nearest(b, c, d).distance < margin { return true }
                            c = d
                        }
                    }
                }
            }
            return false
        }

        /// Returns building vertices/edges near `(p, along)` within `half` across and `alongMargin` along.
        /// Decision 2378: one that all but reaches the middle line narrows its own side to the
        /// ``setback``; only a middle line inside a building, or no room left, blocks the cut. `tight`
        /// tells of one, beside which the road's slope still keeps its height (`levelSteepRoads`).
        func clampReaches(at p: Point, along: (x: Double, z: Double), half: Double, minusReach: Double, plusReach: Double)
            -> (blocked: Bool, minus: Double, plus: Double, tight: Bool) {
            guard !entries.isEmpty else { return (false, minusReach, plusReach, false) }
            let across = (x: -along.z, z: along.x)
            let pad = half + 1.5
            let lo = Map3DRoadBed.key(p.x - pad, p.z - pad), hi = Map3DRoadBed.key(p.x + pad, p.z + pad)
            var minReach = minusReach, maxReach = plusReach, isTight = false
            var seen: Set<Int> = []
            for row in lo.row...hi.row {
                for col in lo.column...hi.column {
                    for idx in cells[Map3DScene.ChunkKey(column: col, row: row)] ?? [] where seen.insert(idx).inserted {
                        let e = entries[idx]
                        guard e.maxX >= p.x - pad, e.minX <= p.x + pad, e.maxZ >= p.z - pad, e.minZ <= p.z + pad else { continue }
                        if Self.pointInPolygon(p, e.ring) { return (true, 0, 0, true) }
                        for v in e.ring {
                            let dx = v.x - p.x, dz = v.z - p.z
                            let al = dx * along.x + dz * along.z
                            guard abs(al) <= 2.2 else { continue }
                            let u = dx * across.x + dz * across.z
                            if abs(u) <= Map3DRoadBed.tight {
                                isTight = true
                                if u < 0 { minReach = min(minReach, Map3DRoadBed.setback) } else { maxReach = min(maxReach, Map3DRoadBed.setback) }
                            } else if u < 0, -u <= half + 0.35 {
                                minReach = min(minReach, (-u) - Map3DRoadBed.setback)
                            } else if u > 0, u <= half + 0.35 {
                                maxReach = min(maxReach, u - Map3DRoadBed.setback)
                            }
                        }
                        for (va, vb) in zip(e.ring, e.ring.dropFirst() + e.ring.prefix(1)) {
                            let near = Map3DRoadBridges.nearest(p, va, vb)
                            guard near.distance <= half + 0.35 else { continue }
                            let u = (near.point.x - p.x) * across.x + (near.point.z - p.z) * across.z
                            if near.distance <= Map3DRoadBed.tight {
                                isTight = true
                                if u < 0 { minReach = min(minReach, Map3DRoadBed.setback) } else { maxReach = min(maxReach, Map3DRoadBed.setback) }
                            } else if u < -Map3DRoadBed.tight {
                                minReach = min(minReach, (-u) - Map3DRoadBed.setback)
                            } else if u > Map3DRoadBed.tight {
                                maxReach = min(maxReach, u - Map3DRoadBed.setback)
                            }
                        }
                    }
                }
            }
            if minReach + maxReach < 0.4 { return (true, 0, 0, isTight) }
            return (false, minReach, maxReach, isTight)
        }

        private static func pointInPolygon(_ p: Point, _ ring: [Point]) -> Bool {
            var inside = false
            var j = ring.count - 1
            for i in ring.indices {
                let a = ring[i], b = ring[j]
                if (a.z > p.z) != (b.z > p.z),
                   p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x {
                    inside.toggle()
                }
                j = i
            }
            return inside
        }
    }

    var buildingGuard = BuildingGuard()

    var isEmpty: Bool { pieces.isEmpty }

    /// Size of the spatial index's square, in metres.
    static let cell: Double = 32

    static func key(_ x: Double, _ z: Double) -> Map3DScene.ChunkKey {
        Map3DScene.ChunkKey(column: Int((x / cell).rounded(.down)), row: Int((z / cell).rounded(.down)))
    }

    /// Half a road's bed width (carriageway half + sidewalk), in metres.
    static func half(_ kind: Map3DBaseMap.RoadKind, ramp: Bool) -> Double {
        Double(kind.width(ramp: ramp)) / 2 + (ramp ? 0 : Double(Map3DScene.Builder.sidewalk(of: kind)))
    }

    static func taper(_ over: Float) -> Float {
        over <= 0 ? 0 : over <= merged ? over : max(0, 2 * merged - over)
    }

    static func transitionGrade(for kind: Map3DBaseMap.RoadKind, ramp: Bool) -> Double {
        switch kind {
        case .motorway: ramp ? 0.06 : 0.05
        case .trunk: 0.06
        case .primary, .secondary: 0.07
        case .tertiary: 0.085
        case .minor, .service: 0.105
        }
    }

    /// Decision 2255: the steepest a road is drawn off a bridge, a little under what the 3D
    /// audit allows its class. Motorways keep to `Map3DRoadGrade`'s.
    static func steepest(_ kind: Map3DBaseMap.RoadKind, ramp: Bool) -> Double {
        switch kind {
        case .motorway: 0.045
        case .trunk: 0.05
        case .primary, .secondary: 0.06
        case .tertiary: 0.08
        case .minor, .service: 0.09
        }
    }

    /// The bed's height `distance` metres along `along` / `levels`.
    static func level(along: [Double], levels: [Float], at distance: Double) -> Float {
        guard !levels.isEmpty else { return 0 }
        guard levels.count > 1 else { return levels[0] }
        if distance <= along[0] { return levels[0] }
        if distance >= along[along.count - 1] { return levels[levels.count - 1] }
        var low = 1, high = along.count - 1
        while low < high {
            let middle = (low + high) / 2
            if along[middle] < distance { low = middle + 1 } else { high = middle }
        }
        let span = along[low] - along[low - 1]
        let share = span > 0 ? Float((distance - along[low - 1]) / span) : 0
        return levels[low - 1] + (levels[low] - levels[low - 1]) * share
    }

    /// Height at `p` of the road running along `along` (or nearest within `beyond`), `nil` if none.
    func level(at p: Point, along: (x: Double, z: Double)?, onDeck: Bool, beyond: Double = 0.5) -> Float? {
        found(at: p, along: along, onDeck: onDeck, beyond: beyond)?.level
    }

    func found(at p: Point, along: (x: Double, z: Double)?, onDeck: Bool, beyond: Double = 0.5)
        -> (piece: Int, index: Int, travelled: Double, level: Float)? {
        var best: (distance: Double, level: Float, piece: Int, index: Int, travelled: Double)?
        for (number, index) in cells[Self.key(p.x, p.z)] ?? [] {
            let piece = pieces[number]
            guard piece.onBridge == onDeck else { continue }
            let a = piece.points[index - 1], b = piece.points[index]
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 0.01 else { continue }
            if let along, abs(dx * along.x + dz * along.z) / length < 0.9 { continue }
            let near = Map3DRoadBridges.nearest(p, a, b)
            guard near.distance <= piece.half + beyond, best.map({ near.distance < $0.distance }) ?? true else { continue }
            let travelled = piece.distances[index - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / length
            best = (near.distance, Self.level(along: piece.along, levels: piece.levels, at: travelled), number, index, travelled)
        }
        return best.map { ($0.piece, $0.index, $0.travelled, $0.level) }
    }

    /// Decision 2378: the lowest other road's bed within ``join`` of `edge`, a road's edge at
    /// `bed`, that lies more than ``parallelSyncLimit`` under it.
    func lowerBed(beside edge: Point, under bed: Float) -> Float? {
        var lowest: Float?
        for (number, index) in cells[Self.key(edge.x, edge.z)] ?? [] {
            let piece = pieces[number]
            guard !piece.onBridge else { continue }
            let a = piece.points[index - 1], b = piece.points[index]
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 0.01 else { continue }
            let near = Map3DRoadBridges.nearest(edge, a, b)
            guard near.distance <= piece.half + Self.join else { continue }
            let travelled = piece.distances[index - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / length
            let level = Self.level(along: piece.along, levels: piece.levels, at: travelled)
            if bed - level > Self.parallelSyncLimit { lowest = min(lowest ?? level, level) }
        }
        return lowest
    }

    struct Top: Sendable {
        let height: Float
        let on: Point
        let way: (x: Double, z: Double)
        let lane: (inside: Double, out: Point)?
        let past: Bool
    }

    func tops(at p: Point, onDeck: Bool) -> [Top] {
        var result: [Top] = []
        for (number, index) in cells[Self.key(p.x, p.z)] ?? [] {
            let piece = pieces[number]
            guard piece.onBridge == onDeck else { continue }
            let a = piece.points[index - 1], b = piece.points[index]
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 0.01 else { continue }
            let near = Map3DRoadBridges.nearest(p, a, b)
            guard near.distance <= piece.half else { continue }
            let travelled = piece.distances[index - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / length
            let inLanes = near.distance <= piece.lanes
            let height = Self.level(along: piece.along, levels: piece.levels, at: travelled) + (inLanes ? piece.lift : Map3DScene.Builder.sidewalkLift)
            let out = near.distance > 0.01
                ? Point(x: (p.x - near.point.x) / near.distance, z: (p.z - near.point.z) / near.distance) : Point(x: dz / length, z: -dx / length)
            let share = ((p.x - a.x) * dx + (p.z - a.z) * dz) / (length * length)
            var past = false
            if share < 0 || share > 1 {
                let joint = share < 0 ? index - 1 : index
                if joint == 0 || joint == piece.points.count - 1 {
                    past = true
                } else {
                    let c = piece.points[joint], d = piece.points[share < 0 ? joint - 1 : joint + 1]
                    guard (p.x - c.x) * (d.x - c.x) + (p.z - c.z) * (d.z - c.z) < 0 else { continue }
                }
            }
            result.append(Top(height: height, on: near.point, way: (dx / length, dz / length), lane: inLanes ? (piece.lanes - near.distance, out) : nil,
                              past: past))
        }
        return result
    }

    static func bends(along: [Double], levels: [Float], fixed: [Bool]) -> [Int] {
        guard along.count > 2 else { return Array(along.indices) }
        var kept = [0]
        var from = 0
        for to in 1..<along.count where fixed[to] || to == along.count - 1 {
            var inner: [Int] = []
            var spans = [(from, to)]
            while let (first, last) = spans.popLast() {
                guard last - first > 1 else { continue }
                let span = along[last] - along[first]
                var worst: Float = tolerance, at: Int?
                for index in (first + 1)..<last {
                    let share = span > 0 ? Float((along[index] - along[first]) / span) : 0
                    let off = abs(levels[index] - (levels[first] + (levels[last] - levels[first]) * share))
                    if off > worst { worst = off; at = index }
                }
                guard let bend = at else { continue }
                inner.append(bend)
                spans.append((first, bend))
                spans.append((bend, last))
            }
            kept += inner.sorted()
            kept.append(to)
            from = to
        }
        return kept
    }

    /// Where the bed under level point `p` bends within half a ``step`` along
    /// it of `p` (from half a step behind it up to, not with, half a step ahead,
    /// so a line asked every step finds each bend without projecting distant
    /// bends from curved or perpendicular legs of the same road onto this stretch).
    func bends(at p: Point, along: (x: Double, z: Double), onDeck: Bool, turning: Bool) -> [Point] {
        guard let hit = found(at: p, along: along, onDeck: onDeck) else { return [] }
        let piece = pieces[hit.piece]
        var low = 0, high = piece.along.count
        while low < high {
            let middle = (low + high) / 2
            if piece.along[middle] < hit.travelled - Self.step / 2 { low = middle + 1 } else { high = middle }
        }
        var result: [Point] = []
        while low < piece.along.count, piece.along[low] < hit.travelled + Self.step / 2 {
            if !turning || piece.bent[low] { result.append(piece.point(at: piece.along[low])) }
            low += 1
        }
        return result
    }
}

extension Map3DScene.Builder {
    mutating func prepareRoadCutBuildings(_ buildings: [Map3DFootprints.Building]) {
        state.roadBed.buildingGuard.add(buildings, originX: originX, originY: originY, metre: Self.metre)
    }

    /// Unified transverse-level raw terrain bed (without Hong Kong surveyed grid), used as terrain
    /// fallback and for motorways (`Map3DRoadGrade` layers its 5% grade on top of this).
    mutating func bedLevelNoLevels(at p: Map3DBaseMap.Point, along: (x: Double, z: Double), half: Double, onBridge: Bool = false) -> Float {
        let left = Map3DBaseMap.Point(x: p.x + along.z * half, z: p.z - along.x * half)
        let right = Map3DBaseMap.Point(x: p.x - along.z * half, z: p.z + along.x * half)
        var highest = -Float.infinity
        for t in splits(from: left, to: right) {
            let x = Float(left.x + (right.x - left.x) * t), z = Float(left.z + (right.z - left.z) * t)
            highest = max(highest, onBridge ? drawnGround(x: x, z: z) : bankGround(x: x, z: z))
        }
        let own = onBridge ? drawnGround(x: Float(p.x), z: Float(p.z)) : bankGround(x: Float(p.x), z: Float(p.z))
        return max(own, highest - Map3DRoadBed.slack)
    }

    /// Legacy single-point bed lookup (kept for compatibility with `Map3DRoadGrade`).
    mutating func bedLevel(at p: Map3DBaseMap.Point, along: (x: Double, z: Double), half: Double, onBridge: Bool = false) -> Float {
        let bed = bedLevelNoLevels(at: p, along: along, half: half, onBridge: onBridge)
        guard !onBridge, let levels = state.streets.levels else { return bed }
        return levels.lifted(bed, x: p.x, z: p.z)
    }

    /// Decision 865 / 1182: builds unified longitudinal profiles, resolves class-priority junctions,
    /// aligns bridge ends & railway crossings, and builds road cut corridors before terrain is laid.
    mutating func roadBed(of map: Map3DBaseMap) -> Map3DRoadBed {
        typealias Bed = Map3DRoadBed
        typealias Point = Map3DBaseMap.Point
        var result = Bed()
        result.buildingGuard = state.roadBed.buildingGuard
        let low = Point(x: (region.minX - originX) / Self.metre - Bed.reach, z: (region.minY - originY) / Self.metre - Bed.reach)
        let high = Point(x: (region.maxX - originX) / Self.metre + Bed.reach, z: (region.maxY - originY) / Self.metre + Bed.reach)
        func near(_ points: [Point]) -> Bool {
            var box = (minX: Double.infinity, minZ: Double.infinity, maxX: -Double.infinity, maxZ: -Double.infinity)
            for p in points { box = (min(box.minX, p.x), min(box.minZ, p.z), max(box.maxX, p.x), max(box.maxZ, p.z)) }
            return box.maxX >= low.x && box.minX <= high.x && box.maxZ >= low.z && box.minZ <= high.z
        }
        let lines: [(kind: Map3DBaseMap.RoadKind, isRamp: Bool, half: Double, lanes: Double, lift: Float, onBridge: Bool, points: [Point])] =
            map.groundRoads.filter { near($0.points) }.map {
                ($0.kind, $0.isRamp, Bed.half($0.kind, ramp: $0.isRamp), Double($0.kind.width(ramp: $0.isRamp) / 2),
                 Self.lift(of: $0.kind), false, $0.points)
            }
            + map.bridges.filter { near($0.points) }.map {
                ($0.kind, $0.isRamp, Bed.half($0.kind, ramp: $0.isRamp), Double($0.kind.width(ramp: $0.isRamp) / 2),
                 Self.lift(of: $0.kind), true, $0.points)
            }
        for line in lines where line.points.count >= 2 {
            var distances: [Double] = [0]
            for (a, b) in zip(line.points, line.points.dropFirst()) {
                distances.append(distances.last! + ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot())
            }
            guard distances.last! > 0.01 else { continue }
            result.pieces.append(.init(onBridge: line.onBridge, half: line.half, lanes: line.lanes, lift: line.lift,
                                       points: line.points, distances: distances, kind: line.kind, isRamp: line.isRamp))
        }
        guard !result.pieces.isEmpty else { return result }

        // 1. Sample every piece and build initial target elevations.
        var places: [[Point]] = [], ways: [[(x: Double, z: Double)]] = [], alongs: [[Double]] = []
        var raw: [[Float]] = [], fixes: [[Bool]] = [], surveyHits: [[Bool]] = []
        let cell = Double(Land.cellLength)
        let east = originX / Self.metre, south = originY / Self.metre

        for piece in result.pieces {
            var place: [Point] = [], way: [(x: Double, z: Double)] = [], along: [Double] = []
            var levels: [Float] = [], fixed: [Bool] = [], hitSurvey: [Bool] = []
            func targetElevation(at p: Point, along dir: (x: Double, z: Double)) -> (level: Float, surveyed: Bool) {
                let terrainRaw = bedLevelNoLevels(at: p, along: dir, half: piece.half, onBridge: piece.onBridge)
                guard !piece.onBridge, piece.kind != .motorway, let streetLevels = state.streets.levels,
                      let found = streetLevels.surveyed(x: p.x, z: p.z), found.weight > 0 else {
                    return (terrainRaw, false)
                }
                let center = bankGround(x: Float(p.x), z: Float(p.z))
                let clamped = min(max(found.level, center - Bed.maxSurveyCut), center + Bed.maxSurveyFill)
                let blended = terrainRaw * (1 - found.weight) + clamped * found.weight
                return (blended, true)
            }
            for index in 1..<piece.points.count {
                let a = piece.points[index - 1], b = piece.points[index]
                let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                guard length > 0.01 else { continue }
                let direction = (x: dx / length, z: dz / length)
                let first = targetElevation(at: a, along: direction)
                if let last = along.last, abs(last - piece.distances[index - 1]) < 1e-9 {
                    if !first.surveyed { levels[levels.count - 1] = max(levels[levels.count - 1], first.level) }
                    hitSurvey[hitSurvey.count - 1] = hitSurvey[hitSurvey.count - 1] || first.surveyed
                } else {
                    place.append(a); way.append(direction); along.append(piece.distances[index - 1])
                    levels.append(first.level); fixed.append(true); hitSurvey.append(first.surveyed)
                }
                let lines = Set(splits(from: a, to: b).dropFirst().dropLast())
                var between: [(travelled: Double, fixed: Bool)] = lines.map { ($0 * length, false) }
                let start = (east + a.x) * direction.x + (south + a.z) * direction.z
                var number = Int((start / Bed.step).rounded(.down)) + 1
                while Double(number) * Bed.step < start + length - 0.01 {
                    let travelled = Double(number) * Bed.step - start
                    if travelled > 0.01 && !between.contains(where: { abs($0.travelled - travelled) < 0.01 }) {
                        between.append((travelled, false))
                    }
                    number += 1
                }
                for sample in between.sorted(by: { $0.travelled < $1.travelled }) {
                    let p = Point(x: a.x + direction.x * sample.travelled, z: a.z + direction.z * sample.travelled)
                    let target = targetElevation(at: p, along: direction)
                    place.append(p); way.append(direction); along.append(piece.distances[index - 1] + sample.travelled)
                    levels.append(target.level); fixed.append(sample.fixed); hitSurvey.append(target.surveyed)
                }
                let endTarget = targetElevation(at: b, along: direction)
                place.append(b); way.append(direction); along.append(piece.distances[index])
                levels.append(endTarget.level); fixed.append(true); hitSurvey.append(endTarget.surveyed)
            }
            places.append(place); ways.append(way); alongs.append(along)
            raw.append(levels); fixes.append(fixed); surveyHits.append(hitSurvey)
        }
        _ = cell

        // 2. Discover degree-2 collinear continuations across tile seams / road splits for smooth LOESS.
        struct EndpointInfo { let piece: Int; let atStart: Bool; let point: Point; let away: (x: Double, z: Double) }
        var endBuckets: [Map3DScene.ChunkKey: [EndpointInfo]] = [:]
        func endKey(_ p: Point) -> Map3DScene.ChunkKey {
            Map3DScene.ChunkKey(column: Int((p.x / 2).rounded(.down)), row: Int((p.z / 2).rounded(.down)))
        }
        for r in result.pieces.indices where !result.pieces[r].onBridge && !places[r].isEmpty {
            let p0 = places[r][0], w0 = ways[r][0]
            let pe = places[r][places[r].count - 1], we = ways[r][ways[r].count - 1]
            let sInfo = EndpointInfo(piece: r, atStart: true, point: p0, away: w0)
            let eInfo = EndpointInfo(piece: r, atStart: false, point: pe, away: (-we.x, -we.z))
            endBuckets[endKey(p0), default: []].append(sInfo)
            endBuckets[endKey(pe), default: []].append(eInfo)
        }
        func nearEndpoints(to p: Point) -> [EndpointInfo] {
            let k = endKey(p)
            var out: [EndpointInfo] = []
            for dr in -1...1 {
                for dc in -1...1 {
                    for item in endBuckets[Map3DScene.ChunkKey(column: k.column + dc, row: k.row + dr)] ?? [] {
                        if hypot(item.point.x - p.x, item.point.z - p.z) <= 0.8 { out.append(item) }
                    }
                }
            }
            return out
        }
        // chain[r] = (prev: (piece, reversed)?, next: (piece, reversed)?)
        typealias Link = (piece: Int, reverse: Bool)
        var chainPrev: [Link?] = Array(repeating: nil, count: result.pieces.count)
        var chainNext: [Link?] = Array(repeating: nil, count: result.pieces.count)
        for r in result.pieces.indices where !result.pieces[r].onBridge && result.pieces[r].kind != .motorway && !places[r].isEmpty {
            for atStart in [true, false] {
                let p = atStart ? places[r][0] : places[r][places[r].count - 1]
                let wLast = ways[r][ways[r].count - 1]
                let myAway: (x: Double, z: Double) = atStart ? ways[r][0] : (x: -wLast.x, z: -wLast.z)
                let hits = nearEndpoints(to: p).filter { $0.piece != r || $0.atStart != atStart }
                guard hits.count == 1, let other = hits.first else { continue }
                let op = result.pieces[other.piece], rp = result.pieces[r]
                guard !op.onBridge, op.kind != .motorway, abs(op.priority - rp.priority) <= 2 else { continue }
                let dot = (-myAway.x) * other.away.x + (-myAway.z) * other.away.z
                guard dot > 0.7 else { continue }
                // Confirm the neighbor also only sees `r` here (true degree-2 vertex).
                let backHits = nearEndpoints(to: other.point).filter { $0.piece != other.piece || $0.atStart != other.atStart }
                guard backHits.count == 1 else { continue }
                if atStart { chainPrev[r] = (other.piece, other.atStart) }
                else { chainNext[r] = (other.piece, !other.atStart) }
            }
        }

        /// Piece `r`'s heights along it, with those of the roads it carries on into for `radius` metres
        /// past each end, and where its own begin among them.
        func extended(_ r: Int, by radius: Double) -> (along: [Double], levels: [Float], own: Int) {
            let myLength = alongs[r][alongs[r].count - 1]
            var extS: [Double] = []
            var extY: [Float] = []
            var visited: Set<Int> = [r]

            // Backward extension
            var backNodes: [(s: Double, y: Float)] = []
            var curLink = chainPrev[r]
            var backOffset = 0.0
            while let link = curLink, backOffset < radius, !visited.contains(link.piece), !alongs[link.piece].isEmpty {
                visited.insert(link.piece)
                let lp = link.piece
                let lLen = alongs[lp][alongs[lp].count - 1]
                if !link.reverse {
                    for idx in stride(from: alongs[lp].count - 2, through: 0, by: -1) {
                        let d = backOffset + (lLen - alongs[lp][idx])
                        if d > radius { break }
                        backNodes.append((-d, raw[lp][idx]))
                    }
                    curLink = chainPrev[lp]
                } else {
                    for idx in 1..<alongs[lp].count {
                        let d = backOffset + alongs[lp][idx]
                        if d > radius { break }
                        backNodes.append((-d, raw[lp][idx]))
                    }
                    curLink = chainNext[lp]
                }
                backOffset += lLen
            }
            for item in backNodes.reversed() { extS.append(item.s); extY.append(item.y) }
            let myStartIdx = extS.count
            for idx in alongs[r].indices { extS.append(alongs[r][idx]); extY.append(raw[r][idx]) }

            // Forward extension
            curLink = chainNext[r]
            var fwdOffset = myLength
            var visitedFwd: Set<Int> = [r]
            while let link = curLink, (fwdOffset - myLength) < radius, !visitedFwd.contains(link.piece), !alongs[link.piece].isEmpty {
                visitedFwd.insert(link.piece)
                let lp = link.piece
                let lLen = alongs[lp][alongs[lp].count - 1]
                if !link.reverse {
                    for idx in 1..<alongs[lp].count {
                        let d = alongs[lp][idx]
                        if fwdOffset + d - myLength > radius { break }
                        extS.append(fwdOffset + d); extY.append(raw[lp][idx])
                    }
                    curLink = chainNext[lp]
                } else {
                    for idx in stride(from: alongs[lp].count - 2, through: 0, by: -1) {
                        let d = lLen - alongs[lp][idx]
                        if fwdOffset + d - myLength > radius { break }
                        extS.append(fwdOffset + d); extY.append(raw[lp][idx])
                    }
                    curLink = chainPrev[lp]
                }
                fwdOffset += lLen
            }
            return (extS, extY, myStartIdx)
        }

        // Decision 2255: the elevation data's lone peaks and pits (a 20 m grid's one wrong point,
        // a crease of the 64 m ground) are no road's. Across a road's pieces, so that both sides of
        // a tile's edge lose the same ones: what a height becomes hangs on two spikes' width round it.
        let filtered = result.pieces.indices.map { r -> [Float] in
            guard !result.pieces[r].onBridge && result.pieces[r].kind != .motorway && alongs[r].count >= 2 else { return raw[r] }
            let (along, levels, own) = extended(r, by: Map3DRoadSlope.spikeWidth * 2)
            return Array(Map3DRoadSlope.withoutSpikes(levels, along: along)[own..<(own + raw[r].count)])
        }
        raw = filtered

        // 3. Longitudinal LOESS (weighted local linear fit) across each road & collinear continuations.
        var smoothed = raw
        for r in result.pieces.indices where !result.pieces[r].onBridge && result.pieces[r].kind != .motorway && alongs[r].count >= 2 {
            let isSurvey = surveyHits[r].contains(true)
            let radius = isSurvey ? Bed.surveyRadius : Bed.smoothRadius
            let sigma = isSurvey ? Bed.surveySigma : Bed.smoothSigma
            let inv2s2 = -0.5 / (sigma * sigma)
            let (extS, extY, myStartIdx) = extended(r, by: radius)

            // Evaluate local linear regression at each station on piece `r`
            var lo = 0, hi = 0
            for idx in alongs[r].indices {
                let s0 = extS[myStartIdx + idx]
                while lo < extS.count && extS[lo] < s0 - radius { lo += 1 }
                while hi < extS.count && extS[hi] <= s0 + radius { hi += 1 }
                var sumW = 0.0, sumS = 0.0, sumY = 0.0
                var minY = Float.infinity, maxY = -Float.infinity
                for j in lo..<hi {
                    let ds = extS[j] - s0
                    let w = exp(ds * ds * inv2s2)
                    sumW += w
                    sumS += w * extS[j]
                    sumY += w * Double(extY[j])
                    minY = min(minY, extY[j])
                    maxY = max(maxY, extY[j])
                }
                if sumW > 0 {
                    let sBar = sumS / sumW, yBar = sumY / sumW
                    var varS = 0.0, covSY = 0.0
                    for j in lo..<hi {
                        let ds = extS[j] - s0
                        let w = exp(ds * ds * inv2s2)
                        let dsBar = extS[j] - sBar
                        varS += w * dsBar * dsBar
                        covSY += w * dsBar * (Double(extY[j]) - yBar)
                    }
                    let yEst: Double = varS > 1.0 ? (yBar + (covSY / varS) * (s0 - sBar)) : yBar
                    let lowerBound = isSurvey ? (minY - 0.35) : max(minY - 0.35, raw[r][idx] - 0.70)
                    let upperBound = isSurvey ? (maxY + 0.35) : min(maxY + 0.35, raw[r][idx] + 0.12)
                    let clamped = min(max(Float(yEst), lowerBound), upperBound)
                    smoothed[r][idx] = clamped
                }
            }
        }

        // Preserve exact non-water fixed site levels (airfield runways, etc.); water cells keep smooth bank level.
        if !state.levels.isEmpty {
            for r in result.pieces.indices where !result.pieces[r].onBridge && result.pieces[r].kind != .motorway {
                for i in places[r].indices {
                    if let fixed = fixedLevel(at: places[r][i]), fixed.kind == .ground {
                        smoothed[r][i] = fixed.height
                        fixes[r][i] = true
                    }
                }
            }
        }

        // 4. Register spatial index on smoothed segments for junction discovery & queries.
        var segCells: [Map3DScene.ChunkKey: [(piece: Int, seg: Int)]] = [:]
        func segKey(_ x: Double, _ z: Double) -> Map3DScene.ChunkKey {
            Map3DScene.ChunkKey(column: Int((x / 16).rounded(.down)), row: Int((z / 16).rounded(.down)))
        }
        for r in result.pieces.indices where !result.pieces[r].onBridge {
            let pts = result.pieces[r].points
            for sIdx in 1..<pts.count {
                let a = pts[sIdx - 1], b = pts[sIdx]
                let pad = result.pieces[r].half + 12
                let kLo = segKey(min(a.x, b.x) - pad, min(a.z, b.z) - pad)
                let kHi = segKey(max(a.x, b.x) + pad, max(a.z, b.z) + pad)
                guard kHi.column - kLo.column < 100, kHi.row - kLo.row < 100 else { continue }
                for row in kLo.row...kHi.row {
                    for col in kLo.column...kHi.column {
                        segCells[Map3DScene.ChunkKey(column: col, row: row), default: []].append((r, sIdx))
                    }
                }
            }
        }

        // Helper: effective elevation (including `roadGrade` profile for motorways)
        func effectiveElevation(piece r: Int, at distance: Double, point: Point, along dir: (x: Double, z: Double)) -> Float {
            let bed = Bed.level(along: alongs[r], levels: smoothed[r], at: distance)
            if result.pieces[r].kind == .motorway, !state.roadGrade.isEmpty,
               let graded = state.roadGrade.profile(at: point, along: dir, onDeck: false) {
                return graded.height
            }
            return bed
        }
        func nearestSampleIndex(piece r: Int, targetS: Double) -> Int {
            let arr = alongs[r]
            var lo = 0, hi = arr.count - 1
            while lo < hi {
                let mid = (lo + hi) / 2
                if arr[mid] < targetS { lo = mid + 1 } else { hi = mid }
            }
            if lo > 0 && abs(arr[lo - 1] - targetS) < abs(arr[lo] - targetS) { return lo - 1 }
            return lo
        }

        // Build Junction Nodes & Embedded Rail / Surface Crossing anchors.
        struct JuncMember { let piece: Int; let s: Double; let isEndpoint: Bool }
        struct JunctionNode { var members: [JuncMember] = []; var anchor: Float? = nil }
        var junctions: [JunctionNode] = []
        var endpointUsed: Set<Int> = [] // piece * 2 + (isStart ? 0 : 1)

        // 4a. Endpoint-to-endpoint clusters & T-junctions
        for r in result.pieces.indices where !result.pieces[r].onBridge && !places[r].isEmpty {
            for isStart in [true, false] {
                let keyId = r * 2 + (isStart ? 0 : 1)
                guard !endpointUsed.contains(keyId) else { continue }
                let pt = isStart ? places[r][0] : places[r][places[r].count - 1]
                let sMe = isStart ? 0.0 : alongs[r][alongs[r].count - 1]
                var node = JunctionNode(members: [JuncMember(piece: r, s: sMe, isEndpoint: true)])
                endpointUsed.insert(keyId)
                // Collect matching endpoints within 0.8 m
                for ep in nearEndpoints(to: pt) {
                    let eid = ep.piece * 2 + (ep.atStart ? 0 : 1)
                    if !endpointUsed.contains(eid) {
                        endpointUsed.insert(eid)
                        let sOther = ep.atStart ? 0.0 : alongs[ep.piece][alongs[ep.piece].count - 1]
                        node.members.append(JuncMember(piece: ep.piece, s: sOther, isEndpoint: true))
                    }
                }
                // Check T-junctions onto interior segments of other ground pieces
                var seenPieces = Set(node.members.map(\.piece))
                for (other, seg) in segCells[segKey(pt.x, pt.z)] ?? [] where !seenPieces.contains(other) {
                    let pts = result.pieces[other].points
                    let a = pts[seg - 1], b = pts[seg]
                    let near = Map3DRoadBridges.nearest(pt, a, b)
                    guard near.distance <= 0.8 else { continue }
                    let dx = b.x - a.x, dz = b.z - a.z, len = (dx * dx + dz * dz).squareRoot()
                    guard len > 0.01 else { continue }
                    let travelled = result.pieces[other].distances[seg - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / len
                    seenPieces.insert(other)
                    node.members.append(JuncMember(piece: other, s: travelled, isEndpoint: false))
                }
                if node.members.count == 2,
                   node.members[0].isEndpoint, node.members[1].isEndpoint {
                    let p0 = node.members[0].piece, p1 = node.members[1].piece
                    if chainPrev[p0]?.piece == p1 || chainNext[p0]?.piece == p1 {
                        let i0 = nearestSampleIndex(piece: p0, targetS: node.members[0].s)
                        let i1 = nearestSampleIndex(piece: p1, targetS: node.members[1].s)
                        let h0 = smoothed[p0][i0], h1 = smoothed[p1][i1]
                        if result.pieces[p0].priority == result.pieces[p1].priority {
                            if abs(h0 - h1) > 0.002 {
                                let avg = (h0 + h1) * 0.5
                                smoothed[p0][i0] = avg; smoothed[p1][i1] = avg
                            }
                            continue
                        }
                    }
                }
                if node.members.count >= 2 { junctions.append(node) }
            }
        }

        // 4b. At-grade mid-segment crossings (without shared endpoints)
        var crossedPairs: Set<UInt64> = []
        for r in result.pieces.indices where !result.pieces[r].onBridge {
            let ptsA = result.pieces[r].points
            for sA in 1..<ptsA.count {
                let a1 = ptsA[sA - 1], a2 = ptsA[sA]
                let adx = a2.x - a1.x, adz = a2.z - a1.z, aLen = hypot(adx, adz)
                guard aLen > 0.01 else { continue }
                let aDir = (adx / aLen, adz / aLen)
                let kLo = segKey(min(a1.x, a2.x) - 2, min(a1.z, a2.z) - 2)
                let kHi = segKey(max(a1.x, a2.x) + 2, max(a1.z, a2.z) + 2)
                guard kHi.column - kLo.column < 100, kHi.row - kLo.row < 100 else { continue }
                var candidateSegs: [(piece: Int, seg: Int)] = []
                var seenSegKeys: Set<UInt64> = []
                for row in kLo.row...kHi.row {
                    for col in kLo.column...kHi.column {
                        for item in segCells[Map3DScene.ChunkKey(column: col, row: row)] ?? [] where item.piece > r {
                            let sk = UInt64(item.piece) << 32 | UInt64(item.seg)
                            if seenSegKeys.insert(sk).inserted { candidateSegs.append(item) }
                        }
                    }
                }
                for (other, sB) in candidateSegs {
                    let pairKey = UInt64(r) << 32 | UInt64(other)
                    guard !crossedPairs.contains(pairKey) else { continue }
                    let isMotA = result.pieces[r].kind == .motorway, isMotB = result.pieces[other].kind == .motorway
                    guard isMotA == isMotB else { continue } // motorway never at-grade crosses non-motorway
                    let ptsB = result.pieces[other].points
                    let b1 = ptsB[sB - 1], b2 = ptsB[sB]
                    guard let share = Map3DRoadBridges.crossing(a1, a2, b1, b2) else { continue }
                    let pCross = Point(x: a1.x + adx * share, z: a1.z + adz * share)
                    // Skip if they already meet at a shared endpoint nearby
                    let nearEndA = min(hypot(pCross.x - places[r][0].x, pCross.z - places[r][0].z),
                                       hypot(pCross.x - places[r].last!.x, pCross.z - places[r].last!.z))
                    let nearEndB = min(hypot(pCross.x - places[other][0].x, pCross.z - places[other][0].z),
                                       hypot(pCross.x - places[other].last!.x, pCross.z - places[other].last!.z))
                    if nearEndA < 1.5 || nearEndB < 1.5 { continue }
                    let bdx = b2.x - b1.x, bdz = b2.z - b1.z, bLen = hypot(bdx, bdz)
                    guard bLen > 0.01 else { continue }
                    let sDistA = result.pieces[r].distances[sA - 1] + aLen * share
                    let sDistB = result.pieces[other].distances[sB - 1] + ((pCross.x - b1.x) * bdx + (pCross.z - b1.z) * bdz) / bLen
                    let hA = effectiveElevation(piece: r, at: sDistA, point: pCross, along: aDir)
                    let hB = effectiveElevation(piece: other, at: sDistB, point: pCross, along: (bdx / bLen, bdz / bLen))
                    guard abs(hA - hB) <= 4.0 else { continue } // untagged overpass/underpass
                    crossedPairs.insert(pairKey)
                    junctions.append(JunctionNode(members: [
                        JuncMember(piece: r, s: sDistA, isEndpoint: false),
                        JuncMember(piece: other, s: sDistB, isEndpoint: false),
                    ]))
                }
            }
        }

        // Helper: apply piecewise C1 cubic Hermite anchor deltas to smoothed[r],
        // holding each junction plateau `[s - plateau, s + plateau]` level at `anc.target`
        // and ramping smoothly from the plateau edges (`deltaLo`, `deltaHi`) back onto terrain.
        var railTargets: [[Int: Float]] = Array(repeating: [:], count: result.pieces.count)

        func applyAnchors(piece r: Int, anchors: [(s: Double, target: Float, plateau: Double)]) {
            guard !anchors.isEmpty, result.pieces[r].kind != .motorway else { return }
            let orig = smoothed[r]
            let sorted = anchors.sorted { $0.s < $1.s }
            struct Span { let s: Double; var sLo: Double; var sHi: Double; let target: Float; var deltaLo: Float; var deltaHi: Float; var reachLo: Double; var reachHi: Double }
            var merged: [Span] = []
            let tGrade = railTargets[r].isEmpty ? Bed.transitionGrade(for: result.pieces[r].kind, ramp: result.pieces[r].isRamp) : Double(Bed.streetRamp)
            for anc in sorted {
                var loS = anc.s - anc.plateau, hiS = anc.s + anc.plateau
                let centerIdx = nearestSampleIndex(piece: r, targetS: anc.s)
                fixes[r][centerIdx] = true
                if let last = merged.last, loS <= last.sHi + 0.5 {
                    if abs(anc.target - last.target) <= 0.02 {
                        let sLo = min(last.sLo, loS), sHi = max(last.sHi, hiS)
                        let ndLo = anc.target - Bed.level(along: alongs[r], levels: orig, at: sLo)
                        let ndHi = anc.target - Bed.level(along: alongs[r], levels: orig, at: sHi)
                        let nrLo = min(Bed.junctionMaxReach, max(Bed.junctionMinReach, abs(Double(ndLo)) / tGrade))
                        let nrHi = min(Bed.junctionMaxReach, max(Bed.junctionMinReach, abs(Double(ndHi)) / tGrade))
                        merged[merged.count - 1] = Span(s: (last.s + anc.s) * 0.5, sLo: sLo, sHi: sHi, target: anc.target,
                                                        deltaLo: ndLo, deltaHi: ndHi, reachLo: max(last.reachLo, nrLo), reachHi: max(last.reachHi, nrHi))
                        for idx in alongs[r].indices where alongs[r][idx] >= sLo - 0.1 && alongs[r][idx] <= sHi + 0.1 { fixes[r][idx] = true }
                        continue
                    } else {
                        // Separate heights on a short stub: split midpoint so neither anchor clobbers the other.
                        let mid = (last.s + anc.s) * 0.5
                        let clippedLastHi = min(last.sHi, mid - 0.15)
                        merged[merged.count - 1].sHi = max(merged[merged.count - 1].s, clippedLastHi)
                        let lastOrigHi = Bed.level(along: alongs[r], levels: orig, at: merged[merged.count - 1].sHi)
                        merged[merged.count - 1].deltaHi = merged[merged.count - 1].target - lastOrigHi
                        loS = min(anc.s, max(loS, mid + 0.15))
                    }
                }
                for idx in alongs[r].indices where alongs[r][idx] >= loS - 0.1 && alongs[r][idx] <= hiS + 0.1 { fixes[r][idx] = true }
                let origLo = Bed.level(along: alongs[r], levels: orig, at: loS)
                let origHi = Bed.level(along: alongs[r], levels: orig, at: hiS)
                let dLo = anc.target - origLo, dHi = anc.target - origHi
                let rLo = min(Bed.junctionMaxReach, max(Bed.junctionMinReach, abs(Double(dLo)) / tGrade))
                let rHi = min(Bed.junctionMaxReach, max(Bed.junctionMinReach, abs(Double(dHi)) / tGrade))
                merged.append(Span(s: anc.s, sLo: loS, sHi: hiS, target: anc.target, deltaLo: dLo, deltaHi: dHi, reachLo: rLo, reachHi: rHi))
            }
            func smoothstepDown(_ u: Double) -> Float {
                let t = min(max(u, 0), 1)
                return Float(1 - t * t * (3 - 2 * t))
            }
            for i in alongs[r].indices {
                if let pinned = railTargets[r][i] {
                    smoothed[r][i] = pinned
                    fixes[r][i] = true
                    continue
                }
                let s = alongs[r][i]
                if let span = merged.first(where: { s >= $0.sLo - 0.05 && s <= $0.sHi + 0.05 }) {
                    smoothed[r][i] = span.target
                    fixes[r][i] = true
                    continue
                }
                var d: Float = 0
                if s < merged[0].sLo {
                    d = merged[0].deltaLo * smoothstepDown((merged[0].sLo - s) / merged[0].reachLo)
                } else if s > merged[merged.count - 1].sHi {
                    let last = merged[merged.count - 1]
                    d = last.deltaHi * smoothstepDown((s - last.sHi) / last.reachHi)
                } else {
                    var hi = 1
                    while hi < merged.count - 1 && merged[hi].sLo < s { hi += 1 }
                    let a = merged[hi - 1], b = merged[hi]
                    let gap = b.sLo - a.sHi
                    if gap <= a.reachHi + b.reachLo {
                        let t = gap > 0 ? (s - a.sHi) / gap : 0
                        let wB = Float(t * t * (3 - 2 * t))
                        d = a.deltaHi * (1 - wB) + b.deltaLo * wB
                    } else {
                        d = a.deltaHi * smoothstepDown((s - a.sHi) / a.reachHi) + b.deltaLo * smoothstepDown((b.sLo - s) / b.reachLo)
                    }
                }
                smoothed[r][i] = orig[i] + d
            }
        }

        // 4c. Tier 100: Surface level crossings (non-embedded railway track height never moves;
        // Decision 1196: embedded streetcars flush directly onto this unified roadbed instead of lifting roads).
        var railPinned: [Set<Int>] = Array(repeating: [], count: result.pieces.count)
        // Surface track level crossings: pin crossing spot so road matches track's ground height.
        let allSurfaceTracks = trackCover.pieces.filter { !$0.isTunnel && !$0.isViaduct && !$0.isEmbedded }
        if !allSurfaceTracks.isEmpty {
            /// Decision 2611: the surface track in the squares the road from `a` to `b` may touch, in
            /// the pieces' order: what crosses it there, without asking the whole network's track.
            func surfaceTracks(near a: Point, _ b: Point) -> [Map3DTrackCover.Piece] {
                let low = Map3DTrackCover.key(x: Float(min(a.x, b.x)), z: Float(min(a.z, b.z)))
                let high = Map3DTrackCover.key(x: Float(max(a.x, b.x)), z: Float(max(a.z, b.z)))
                // (A road so long that its squares are more than the track.)
                guard (high.column - low.column + 1) * (high.row - low.row + 1) <= allSurfaceTracks.count else { return allSurfaceTracks }
                var found: [Int] = []
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        if let here = trackCover.cells[Map3DScene.ChunkKey(column: column, row: row)] { found += here }
                    }
                }
                guard !found.isEmpty else { return [] }
                found.sort()
                var last = -1
                return found.compactMap { number in
                    guard number != last else { return nil }
                    last = number
                    let piece = trackCover.pieces[number]
                    return piece.isTunnel || piece.isViaduct || piece.isEmbedded ? nil : piece
                }
            }
            for r in result.pieces.indices where !result.pieces[r].onBridge && result.pieces[r].kind != .motorway {
                let pts = result.pieces[r].points
                var anchors: [(s: Double, target: Float, plateau: Double)] = []
                for seg in 1..<pts.count {
                    let a = pts[seg - 1], b = pts[seg]
                    let dx = b.x - a.x, dz = b.z - a.z, len = hypot(dx, dz)
                    guard len > 0.01 else { continue }
                    let way = (dx / len, dz / len)
                    for piece in surfaceTracks(near: a, b) {
                        let ta = Point(x: Double(piece.a.x), z: Double(piece.a.z)), tb = Point(x: Double(piece.b.x), z: Double(piece.b.z))
                        guard let share = Map3DRoadBridges.crossing(a, b, ta, tb) else { continue }
                        let p = Point(x: a.x + dx * share, z: a.z + dz * share)
                        guard !bridgesTrench(at: p, along: way) else { continue }
                        let tDx = tb.x - ta.x, tDz = tb.z - ta.z, tLen2 = tDx * tDx + tDz * tDz
                        let tt = tLen2 > 0 ? Float(min(max(((p.x - ta.x) * tDx + (p.z - ta.z) * tDz) / tLen2, 0), 1)) : 0
                        let trackGround = piece.groundA + (piece.groundB - piece.groundA) * tt
                        let sCross = result.pieces[r].distances[seg - 1] + len * share
                        let cur = Bed.level(along: alongs[r], levels: smoothed[r], at: sCross)
                        if abs(trackGround - cur) <= 1.5 {
                            anchors.append((sCross, trackGround, 4))
                            for i in alongs[r].indices where abs(alongs[r][i] - sCross) <= 4.0 && !railPinned[r].contains(i) {
                                railPinned[r].insert(i)
                                railTargets[r][i] = trackGround
                            }
                        }
                    }
                }
                if !anchors.isEmpty { applyAnchors(piece: r, anchors: anchors) }
            }
        }

        // Decision 2237: the roads that end on a landmark bridge brought to its deck.
        var deckAnchors: [Int: [(s: Double, target: Float, plateau: Double)]] = [:]
        bringRoadsToDecks()

        /// Raises (or lowers) each road that ends on a landmark bridge to its deck, and with it
        /// every road joined to it, by less the further along them, at no more than its grade.
        func bringRoadsToDecks() {
            let decks = bridgeDeckEnds()
            guard !decks.isEmpty else { return }
            for r in result.pieces.indices where !result.pieces[r].onBridge && result.pieces[r].kind != .motorway && places[r].count >= 2 {
                for isStart in [true, false] {
                    let end = isStart ? 0 : places[r].count - 1, way = ways[r][end], sign = isStart ? 1.0 : -1.0
                    guard let deck = decks.first(where: { $0.takes(places[r][end], away: (way.x * sign, way.z * sign)) }) else { continue }
                    deckAnchors[r, default: []].append((alongs[r][end], deck.level - Bed.underDeck - result.pieces[r].lift, 0))
                    result.deckEnds.append(places[r][end])
                }
            }
            guard !deckAnchors.isEmpty else { return }
            var links: [Int: [Map3DRoadReach.Link]] = [:]
            func link(_ a: (piece: Int, s: Double), _ b: (piece: Int, s: Double)) {
                links[a.piece, default: []].append(.init(at: a.s, road: b.piece, there: b.s))
                links[b.piece, default: []].append(.init(at: b.s, road: a.piece, there: a.s))
            }
            for junction in junctions {
                guard let first = junction.members.first else { continue }
                for member in junction.members.dropFirst() { link((first.piece, first.s), (member.piece, member.s)) }
            }
            for (r, chained) in chainNext.enumerated() {
                guard let next = chained, let end = alongs[r].last, let there = alongs[next.piece].last else { continue }
                link((r, end), (next.piece, next.reverse ? there : 0))
            }
            for (r, chained) in chainPrev.enumerated() {
                guard let previous = chained, let there = alongs[previous.piece].last else { continue }
                link((r, 0), (previous.piece, previous.reverse ? 0 : there))
            }
            let starts = deckAnchors.keys.sorted().flatMap { r in deckAnchors[r]!.map { (piece: r, s: $0.s, target: $0.target) } }
            let reached = starts.map { Map3DRoadReach(from: $0.piece, at: $0.s, limit: Bed.reach, links: links) }
            // Two carriageways onto one deck bring each other along: a few rounds settle them.
            for _ in 0..<4 {
                for (start, reach) in zip(starts, reached) {
                    let delta = start.target - smoothed[start.piece][nearestSampleIndex(piece: start.piece, targetS: start.s)]
                    guard abs(delta) > 0.01 else { continue }
                    let grade = Bed.transitionGrade(for: result.pieces[start.piece].kind, ramp: result.pieces[start.piece].isRamp)
                    let length = min(Bed.reach, max(Bed.junctionMinReach, 1.5 * abs(Double(delta)) / grade))
                    for r in reach.arrivals.keys.sorted() where result.pieces[r].kind != .motorway {
                        for i in alongs[r].indices where !railPinned[r].contains(i) {
                            guard let travelled = reach.distance(on: r, at: alongs[r][i]), travelled < length else { continue }
                            let u = travelled / length
                            smoothed[r][i] += delta * Float(1 - u * u * (3 - 2 * u))
                        }
                    }
                }
            }
        }

        // 4d. Resolve road junctions strictly from Tier 100 (rail) then highest road class down to lowest.
        func railNear(_ r: Int, at s: Double) -> Float? {
            guard !railTargets[r].isEmpty else { return nil }
            var bestDist = 6.0
            var bestIdx = Int.max
            var bestY: Float?
            for (idx, y) in railTargets[r] {
                let d = abs(alongs[r][idx] - s)
                if d < bestDist || (d == bestDist && idx < bestIdx) { bestDist = d; bestIdx = idx; bestY = y }
            }
            return bestY
        }
        func effectivePriority(_ r: Int, at s: Double) -> Int {
            railNear(r, at: s) != nil ? 100 : result.pieces[r].priority
        }
        var pieceAnchors: [[(s: Double, target: Float, plateau: Double)]] = result.pieces.indices.map { deckAnchors[$0] ?? [] }
        for rank in ([100] + Array((0...13).reversed())) {
            // Side-by-side divided carriageways (within parallelSyncLimit): match higher-priority neighbor
            for r in result.pieces.indices where !result.pieces[r].onBridge && result.pieces[r].kind != .motorway {
                guard rank < 100 && result.pieces[r].priority == rank else { continue }
                let piece = result.pieces[r]
                var parAnchors: [(s: Double, target: Float)] = []
                for i in places[r].indices where !railPinned[r].contains(i) {
                    let p = places[r][i], myWay = ways[r][i]
                    var best: (priority: Int, target: Float)?
                    for (other, seg) in segCells[segKey(p.x, p.z)] ?? [] where other != r {
                        guard chainPrev[r]?.piece != other && chainNext[r]?.piece != other else { continue }
                        let op = result.pieces[other]
                        let opt = op.points
                        let a = opt[seg - 1], b = opt[seg]
                        let dx = b.x - a.x, dz = b.z - a.z, len = hypot(dx, dz)
                        guard len > 0.01 else { continue }
                        let share = ((p.x - a.x) * dx + (p.z - a.z) * dz) / (len * len)
                        guard share >= 0 && share <= 1 else { continue }
                        let ow = (dx / len, dz / len)
                        guard abs(ow.0 * myWay.0 + ow.1 * myWay.1) >= 0.85 else { continue }
                        let near = Map3DRoadBridges.nearest(p, a, b)
                        let limit = piece.half + op.half + Bed.join
                        guard near.distance <= limit else { continue }
                        let oTravel = op.distances[seg - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / len
                        let oRank = effectivePriority(other, at: oTravel)
                        guard oRank >= rank else { continue }
                        let oh = effectiveElevation(piece: other, at: oTravel, point: near.point, along: ow)
                        let myH = smoothed[r][i]
                        if oRank > rank {
                            let targetH = oRank == 100 ? (oh + op.lift - piece.lift) : oh
                            guard abs(targetH - myH) <= Bed.parallelSyncLimit else { continue }
                            if best == nil || oRank > best!.priority { best = (oRank, targetH) }
                            continue
                        }
                        let gain = Bed.taper(oh - myH)
                        guard gain > 0 else { continue }
                        let candidate = myH + gain
                        if best == nil || oRank > best!.priority || (oRank == best!.priority && candidate > best!.target) {
                            best = (oRank, candidate)
                        }
                    }
                    if let best { parAnchors.append((alongs[r][i], best.target)) }
                }
                if !parAnchors.isEmpty {
                    for anc in parAnchors {
                        let idx = nearestSampleIndex(piece: r, targetS: anc.s)
                        smoothed[r][idx] = anc.target
                    }
                }
            }

            // Junction clusters touched by tier `rank`
            for jIdx in junctions.indices {
                let members = junctions[jIdx].members
                let hasRank = members.contains { effectivePriority($0.piece, at: $0.s) == rank }
                guard hasRank else { continue }
                let maxMemberRank = members.map { effectivePriority($0.piece, at: $0.s) }.max() ?? rank
                if rank == 100 && maxMemberRank < 100 { continue }
                func junctionDrivers() -> [JuncMember] {
                    let topMembers = members.filter { effectivePriority($0.piece, at: $0.s) == maxMemberRank }
                    let pool: [JuncMember]
                    if maxMemberRank == 100 {
                        let pinned = topMembers.filter { railPinned[$0.piece].contains(nearestSampleIndex(piece: $0.piece, targetS: $0.s)) }
                        let base = pinned.isEmpty ? topMembers : pinned
                        let maxPrio = base.map { result.pieces[$0.piece].priority }.max() ?? 0
                        pool = base.filter { result.pieces[$0.piece].priority == maxPrio }
                    } else {
                        pool = topMembers
                    }
                    let through = pool.filter { !$0.isEndpoint }
                    return through.isEmpty ? pool : through
                }
                let h: Float
                if let settled = junctions[jIdx].anchor {
                    h = settled
                } else {
                    let drivers = junctionDrivers()
                    var sum: Float = 0
                    for m in drivers {
                        let p = result.pieces[m.piece].point(at: m.s)
                        let idx = nearestSampleIndex(piece: m.piece, targetS: m.s)
                        sum += effectiveElevation(piece: m.piece, at: m.s, point: p, along: ways[m.piece][idx])
                    }
                    h = sum / Float(drivers.count)
                    junctions[jIdx].anchor = h
                }
                guard rank < 100 else { continue }
                let maxParentHalf = members.filter { effectivePriority($0.piece, at: $0.s) >= rank }.map { result.pieces[$0.piece].half }.max() ?? 0
                let collinearOnly = members.count == 2 && members[0].isEndpoint && members[1].isEndpoint
                    && (chainPrev[members[0].piece]?.piece == members[1].piece || chainNext[members[0].piece]?.piece == members[1].piece)
                let isCrossroad = members.count == 2 && !members[0].isEndpoint && !members[1].isEndpoint
                let railDriverLift: Float
                if maxMemberRank == 100 {
                    let drivers = junctionDrivers()
                    railDriverLift = drivers.map { result.pieces[$0.piece].lift }.reduce(0, +) / Float(max(1, drivers.count))
                } else {
                    railDriverLift = 0
                }
                for m in members where effectivePriority(m.piece, at: m.s) == rank {
                    if railNear(m.piece, at: m.s) != nil { continue }
                    let otherHalf = members.filter { $0.piece != m.piece }.map { result.pieces[$0.piece].half }.max() ?? maxParentHalf
                    let parentHalf = members.filter { $0.piece != m.piece && effectivePriority($0.piece, at: $0.s) >= rank }.map { result.pieces[$0.piece].half }.max() ?? maxParentHalf
                    let plateau: Double
                    if isCrossroad {
                        plateau = min(4.0, otherHalf)
                    } else {
                        plateau = (m.isEndpoint && !collinearOnly) ? parentHalf : 0
                    }
                    let targetBed = (maxMemberRank == 100 && !m.isEndpoint) ? (h + railDriverLift - result.pieces[m.piece].lift) : h
                    pieceAnchors[m.piece].append((m.s, targetBed, plateau))
                }
            }

            for r in result.pieces.indices where !result.pieces[r].onBridge && result.pieces[r].priority == rank {
                if !pieceAnchors[r].isEmpty {
                    let combined = railTargets[r].map { (alongs[r][$0.key], $0.value, 0.0) } + pieceAnchors[r]
                    applyAnchors(piece: r, anchors: combined)
                }
            }
        }

        // 4e. Decision 2255: hold each road to its class's grade, the higher classes first.
        levelSteepRoads()

        /// Cuts and fills the ground roads where they are steeper than ``Map3DRoadBed/steepest(_:ramp:)``,
        /// class by class: a class's roads meet each other at one height, and the classes over it where
        /// those have settled. Level crossings, landmark bridges' decks, fixed sites and motorways keep theirs.
        func levelSteepRoads() {
            typealias Slope = Map3DRoadSlope
            // Beside each sample, the road running along with it (as in 4d).
            func beside(_ r: Int, _ i: Int) -> [(piece: Int, s: Double)] {
                let p = places[r][i], way = ways[r][i]
                var found: [(piece: Int, s: Double)] = []
                for (other, seg) in segCells[segKey(p.x, p.z)] ?? [] where other != r {
                    guard chainPrev[r]?.piece != other && chainNext[r]?.piece != other else { continue }
                    let op = result.pieces[other], a = op.points[seg - 1], b = op.points[seg]
                    let dx = b.x - a.x, dz = b.z - a.z, len = hypot(dx, dz)
                    guard len > 0.01 else { continue }
                    let share = ((p.x - a.x) * dx + (p.z - a.z) * dz) / (len * len)
                    guard share >= 0 && share <= 1, abs(dx * way.x + dz * way.z) >= 0.85 * len else { continue }
                    guard hypot(a.x + dx * share - p.x, a.z + dz * share - p.z) <= result.pieces[r].half + op.half + Bed.join else { continue }
                    found.append((other, op.distances[seg - 1] + len * share))
                }
                return found
            }
            var meetings: [Int: [(own: Double, other: Int, there: Double)]] = [:]
            for junction in junctions {
                for m in junction.members {
                    for o in junction.members where o.piece != m.piece { meetings[m.piece, default: []].append((m.s, o.piece, o.s)) }
                }
            }
            for (chained, atStart) in [(chainPrev, true), (chainNext, false)] {
                for (r, link) in chained.enumerated() {
                    guard let link, let end = alongs[r].last, let there = alongs[link.piece].last else { continue }
                    meetings[r, default: []].append((atStart ? 0 : end, link.piece, link.reverse == atStart ? 0 : there))
                }
            }
            let level = result.pieces.indices.filter { !result.pieces[$0].onBridge && places[$0].count >= 2 }
            var first: [Int: Int] = [:], count = 0
            for r in level { first[r] = count; count += places[r].count }
            var slope = Slope()
            /// The two samples of piece `r` either side of `s`, and how far between them it is.
            func between(_ r: Int, _ s: Double) -> (Int, Int, Float) {
                let along = alongs[r], near = nearestSampleIndex(piece: r, targetS: s)
                let low = min(max(along[near] > s ? near - 1 : near, 0), along.count - 2)
                let share = (s - along[low]) / max(along[low + 1] - along[low], 1e-6)
                return (first[r]! + low, first[r]! + low + 1, Float(min(max(share, 0), 1)))
            }
            // A road keeps its height where a bridge begins: the bridge's own slope hangs on it.
            var abutments: [Int: Set<Int>] = [:]
            for bridge in result.pieces where bridge.onBridge {
                for p in [bridge.points[0], bridge.points[bridge.points.count - 1]] {
                    for (r, seg) in segCells[segKey(p.x, p.z)] ?? [] where first[r] != nil {
                        let a = result.pieces[r].points[seg - 1], near = Map3DRoadBridges.nearest(p, a, result.pieces[r].points[seg])
                        guard near.distance <= 0.8 else { continue }
                        let i = between(r, result.pieces[r].distances[seg - 1] + hypot(near.point.x - a.x, near.point.z - a.z))
                        if i.2 < 1 { abutments[r, default: []].insert(i.0 - first[r]!) }
                        if i.2 > 0 { abutments[r, default: []].insert(i.1 - first[r]!) }
                    }
                }
            }
            for r in level {
                let piece = result.pieces[r], own = first[r]!, along = alongs[r]
                let stays = piece.kind == .motorway
                let grade = Bed.steepest(piece.kind, ramp: piece.isRamp)
                let plateaus = pieceAnchors[r].filter { $0.plateau > 0 }, hasPavement = Self.sidewalk(of: piece.kind) > 0 && !piece.isRamp
                let mouths = [0, along.count - 1].filter { i in
                    map.tunnelEnds.contains { hypot($0.point.x - places[r][i].x, $0.point.z - places[r][i].z) <= 0.8 }
                }.map { along[$0] }
                for i in along.indices {
                    let p = places[r][i], h = smoothed[r][i]
                    var node = Slope.Node(x: east + p.x, z: south + p.z, height: h, low: h, high: h, rank: piece.priority)
                    let held = stays || railPinned[r].contains(i) || abutments[r]?.contains(i) == true
                        || (deckAnchors[r]?.contains { abs($0.s - along[i]) < 0.01 } ?? false)
                        || (!state.levels.isEmpty && fixedLevel(at: p)?.kind == .ground)
                    if !held {
                        let ground = drawnGround(x: Float(p.x), z: Float(p.z))
                        node.high = max(h, (surveyHits[r][i] ? min(ground, h) : ground) + Slope.tallestFill)
                        // Neither under the water's edge nor through a building.
                        let bank = bankGround(x: Float(p.x), z: Float(p.z)) - ground > 0.3
                        let beside = result.buildingGuard.clampReaches(at: p, along: ways[r][i], half: piece.half, minusReach: piece.half, plusReach: piece.half)
                        if !bank && !beside.blocked && !beside.tight {
                            node.low = min(ground - Slope.deepestCut, h - Slope.surveyedCut)
                        }
                    }
                    slope.nodes.append(node)
                    guard i > 0, !stays else { continue }
                    let length = along[i] - along[i - 1], middle = (along[i] + along[i - 1]) / 2
                    var climb = grade * length
                    if plateaus.contains(where: { abs($0.s - middle) <= $0.plateau }) {
                        climb = 0
                    } else if hasPavement, plateaus.contains(where: { abs($0.s - middle) <= $0.plateau + Slope.cornerReach }) {
                        climb *= Slope.cornerShare
                    }
                    for mouth in mouths { climb *= min(max((abs(middle - mouth) - Slope.tunnelLevel) / Slope.tunnelEase, 0), 1) }
                    slope.links.append(.init(from: own + i - 1, to: own + i, climb: Float(climb), length: Float(length)))
                }
                guard !stays else { continue }
                for meeting in meetings[r] ?? [] where first[meeting.other] != nil {
                    let i = nearestSampleIndex(piece: r, targetS: meeting.own), other = meeting.other
                    if result.pieces[other].priority == piece.priority {
                        guard other > r else { continue }
                        // One height: a crossing's middle is level, so the samples nearest it are as good as it.
                        let j = nearestSampleIndex(piece: other, targetS: meeting.there)
                        slope.links.append(.init(from: own + i, to: first[other]! + j, climb: 0, length: 0))
                    } else if result.pieces[other].priority > piece.priority {
                        let there = between(other, meeting.there)
                        slope.meetings.append(.init(node: own + i, first: there.0, second: there.1, share: there.2))
                    }
                }
                for i in along.indices {
                    for (other, s) in beside(r, i) where first[other] != nil {
                        guard abs(Bed.level(along: alongs[other], levels: smoothed[other], at: s) - smoothed[r][i]) <= Bed.merged else { continue }
                        if result.pieces[other].priority == piece.priority {
                            let j = nearestSampleIndex(piece: other, targetS: s)
                            slope.links.append(.init(from: own + i, to: first[other]! + j, climb: abs(smoothed[other][j] - smoothed[r][i]), length: 0))
                        } else if result.pieces[other].priority > piece.priority {
                            let there = between(other, s)
                            slope.meetings.append(.init(node: own + i, first: there.0, second: there.1, share: there.2))
                        }
                    }
                }
            }
            let levelled = slope.levelled()
            for r in level where result.pieces[r].kind != .motorway { smoothed[r] = Array(levelled[first[r]!..<(first[r]! + places[r].count)]) }
        }

        // 5. Align bridge ends (`onBridge == true`) cleanly with adjoining ground road elevations
        //    while skipping water-bank drop-offs where the bridge deck must clear water below.
        for r in result.pieces.indices where result.pieces[r].onBridge && !places[r].isEmpty {
            for isStart in [true, false] {
                let pt = isStart ? places[r][0] : places[r][places[r].count - 1]
                let dg = drawnGround(x: Float(pt.x), z: Float(pt.z))
                let bg = bankGround(x: Float(pt.x), z: Float(pt.z))
                var matches: [Float] = []
                for (other, seg) in segCells[segKey(pt.x, pt.z)] ?? [] where !result.pieces[other].onBridge {
                    let pts = result.pieces[other].points
                    let a = pts[seg - 1], b = pts[seg]
                    let near = Map3DRoadBridges.nearest(pt, a, b)
                    guard near.distance <= 0.8 else { continue }
                    let dx = b.x - a.x, dz = b.z - a.z, len = hypot(dx, dz)
                    guard len > 0.01 else { continue }
                    let travel = result.pieces[other].distances[seg - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / len
                    matches.append(effectiveElevation(piece: other, at: travel, point: near.point, along: (dx / len, dz / len)))
                }
                guard !matches.isEmpty else { continue }
                let target = matches.reduce(0, +) / Float(matches.count)
                if bg - dg > 0.3 && abs(target - bg) <= 0.35 { continue }
                let endIdx = isStart ? 0 : smoothed[r].count - 1
                let delta = target - smoothed[r][endIdx]
                if abs(delta) > 0.02 {
                    let sEnd = alongs[r][endIdx]
                    let reach = min(32.0, max(24.0, abs(Double(delta)) / 0.05))
                    for i in alongs[r].indices {
                        let dist = abs(alongs[r][i] - sEnd)
                        if dist < reach {
                            let u = dist / reach
                            let w = Float(1 - u * u * (3 - 2 * u))
                            smoothed[r][i] += delta * w
                        }
                    }
                    fixes[r][endIdx] = true
                }
            }
        }

        // 6. Simplify with Douglas-Peucker bends & build road cut trenches.
        var cutRuns: [[Map3DTrenches.Section]] = []
        let floorOffset = Self.bedDrop + Map3DTrenches.floorDrop
        for r in result.pieces.indices {
            let level = smoothed[r]
            let along = alongs[r]
            let kept = Bed.bends(along: along, levels: level, fixed: fixes[r])
            result.pieces[r].along = kept.map { along[$0] }
            result.pieces[r].levels = kept.map { level[$0] }
            result.pieces[r].bent = kept.indices.map { i in
                guard i > 0, i + 1 < kept.count else { return true }
                let a = along[kept[i - 1]], b = along[kept[i]], c = along[kept[i + 1]]
                let share = c > a ? Float((b - a) / (c - a)) : 0
                let bend = level[kept[i - 1]] + (level[kept[i + 1]] - level[kept[i - 1]]) * share
                return abs(level[kept[i]] - bend) > 0.01
            }

            // Build cut corridor sections for non-motorway ground roads where terrain > surface/sidewalk
            let piece = result.pieces[r]
            if !piece.onBridge && piece.kind != .motorway && kept.count >= 2 {
                let hasSidewalk = Self.sidewalk(of: piece.kind) > 0 && !piece.isRamp
                let edgeLift = hasSidewalk ? Self.sidewalkLift : piece.lift
                let widthF = Float(piece.half)
                var currentRun: [Map3DTrenches.Section] = []
                let cutOffsets: [Double] = [-piece.half, -piece.lanes, 0, piece.lanes, piece.half]
                let cutLimits: [Float] = [edgeLift + 0.05, piece.lift + 0.02, piece.lift + 0.02, piece.lift + 0.02, edgeLift + 0.05]
                /// Whether the road is cut there; how far to each side beside its buildings, and
                /// how far the ground asks for.
                func cutSpan(_ idx: Int) -> (cut: Bool, minus: Float, plus: Float, wanted: (minus: Float, plus: Float)) {
                    let p = places[r][idx], w = ways[r][idx], h = level[idx]
                    let across = (x: -w.z, z: w.x)
                    var gaps: [Float] = []
                    gaps.reserveCapacity(5)
                    var anyCut = false
                    for k in 0..<5 {
                        let u = cutOffsets[k]
                        let q = Point(x: p.x + across.x * u, z: p.z + across.z * u)
                        let gap = drawnGround(x: Float(q.x), z: Float(q.z)) - (h + cutLimits[k])
                        if gap > 0 { anyCut = true }
                        gaps.append(gap)
                    }
                    guard anyCut else { return (false, -widthF, -widthF, (-widthF, -widthF)) }
                    var minU = Double.infinity, maxU = -Double.infinity
                    for k in 0..<5 where gaps[k] > 0 {
                        minU = min(minU, cutOffsets[k])
                        maxU = max(maxU, cutOffsets[k])
                    }
                    if let firstCut = (0..<5).first(where: { gaps[$0] > 0 }), firstCut > 0 {
                        let g0 = gaps[firstCut - 1], g1 = gaps[firstCut]
                        let u0 = cutOffsets[firstCut - 1], u1 = cutOffsets[firstCut]
                        let t = g1 > g0 ? Double(g1 / (g1 - g0)) : 1.0
                        minU = max(-piece.half, u1 - min(max(t, 0), 1) * (u1 - u0) - 0.25)
                    }
                    if let lastCut = (0..<5).last(where: { gaps[$0] > 0 }), lastCut < 4 {
                        let g0 = gaps[lastCut], g1 = gaps[lastCut + 1]
                        let u0 = cutOffsets[lastCut], u1 = cutOffsets[lastCut + 1]
                        let t = g0 > g1 ? Double(g0 / (g0 - g1)) : 1.0
                        maxU = min(piece.half, u0 + min(max(t, 0), 1) * (u1 - u0) + 0.25)
                    }
                    if maxU - minU < 0.4 {
                        let mid = min(max((minU + maxU) * 0.5, -piece.half + 0.2), piece.half - 0.2)
                        minU = max(-piece.half, mid - 0.2); maxU = min(piece.half, mid + 0.2)
                    }
                    let guarded = result.buildingGuard.clampReaches(at: p, along: w, half: piece.half,
                                                                    minusReach: -minU, plusReach: maxU)
                    if guarded.blocked { return (false, -widthF, -widthF, (-widthF, -widthF)) }
                    return (true, Float(guarded.minus), Float(guarded.plus), (Float(-minU), Float(maxU)))
                }
                let cutInfo = places[r].indices.map(cutSpan)
                var runStart = 0
                while runStart < places[r].count - 1 {
                    guard cutInfo[runStart].cut || cutInfo[runStart + 1].cut else { runStart += 1; continue }
                    var runEnd = runStart + 1
                    while runEnd + 1 < places[r].count && (cutInfo[runEnd].cut || cutInfo[runEnd + 1].cut) { runEnd += 1 }
                    let useDense = !result.buildingGuard.isEmpty
                    var indices: [Int]
                    if useDense {
                        // Use finer density along building corridors so no section corner clips a footprint
                        indices = []
                        var cur = runStart
                        while cur <= runEnd {
                            if kept.contains(cur) || cur == runStart || cur == runEnd || (cutInfo[cur].cut && (cur > runStart && cutInfo[cur].minus != cutInfo[cur - 1].minus || cutInfo[cur].plus != cutInfo[cur - 1].plus)) {
                                indices.append(cur)
                            } else if !indices.isEmpty, cur - indices.last! >= 4 {
                                indices.append(cur)
                            }
                            cur += 1
                        }
                    } else {
                        indices = kept.filter { $0 >= runStart && $0 <= runEnd }
                        if indices.first != runStart { indices.insert(runStart, at: 0) }
                        if indices.last != runEnd { indices.append(runEnd) }
                    }
                    // Decision 2378: the room its buildings leave at each sample, `nil` inside one.
                    let room: [(minus: Float, plus: Float)?] = !useDense ? [] : (runStart...runEnd).map { k in
                        let left = result.buildingGuard.clampReaches(at: places[r][k], along: ways[r][k], half: piece.half,
                                                                     minusReach: piece.half, plusReach: piece.half)
                        return left.blocked ? nil : (Float(left.minus), Float(left.plus))
                    }
                    currentRun.removeAll(keepingCapacity: true)
                    for pos in indices.indices {
                        let idx = indices[pos]
                        let p = places[r][idx], w = ways[r][idx], h = level[idx]
                        let across = Map3DPoint(Float(-w.z), 0, Float(w.x))
                        let winLo = pos > 0 ? indices[pos - 1] : idx
                        let winHi = pos + 1 < indices.count ? indices[pos + 1] : idx
                        // As wide as the ground asks for anywhere up to the sections beside, and no
                        // wider than the buildings there leave. (Decision 2378: the narrowest asked
                        // for left a road covered where one side's ground came down and the
                        // other's went up.)
                        var bestMinus = -widthF, bestPlus = -widthF
                        for k in winLo...winHi where cutInfo[k].cut {
                            bestMinus = max(bestMinus, cutInfo[k].wanted.minus)
                            bestPlus = max(bestPlus, cutInfo[k].wanted.plus)
                        }
                        if useDense {
                            for k in winLo...winHi {
                                guard let left = room[k - runStart] else { continue }
                                bestMinus = min(bestMinus, left.minus)
                                bestPlus = min(bestPlus, left.plus)
                            }
                        }
                        if bestMinus + bestPlus <= 0.2 {
                            if useDense {
                                if currentRun.count >= 2 { cutRuns.append(currentRun) }
                                currentRun.removeAll(keepingCapacity: true)
                                continue
                            }
                            bestMinus = widthF; bestPlus = widthF
                        }
                        let reaches = (bestMinus, bestPlus)
                        currentRun.append(Map3DTrenches.Section(rail: Map3DPoint(Float(p.x), h + floorOffset, Float(p.z)),
                                                                across: across, floor: reaches, rim: reaches))
                    }
                    if currentRun.count >= 2 { cutRuns.append(currentRun) }
                    runStart = runEnd + 1
                }
            }

            // Register spatial hash
            for index in 1..<piece.points.count {
                let a = piece.points[index - 1], b = piece.points[index]
                let pad = piece.half + 4
                let lo = Bed.key(min(a.x, b.x) - pad, min(a.z, b.z) - pad)
                let hi = Bed.key(max(a.x, b.x) + pad, max(a.z, b.z) + pad)
                guard hi.column - lo.column < 100, hi.row - lo.row < 100 else { continue }
                for row in lo.row...hi.row {
                    for column in lo.column...hi.column { result.cells[Map3DScene.ChunkKey(column: column, row: row), default: []].append((r, index)) }
                }
            }
        }
        if !cutRuns.isEmpty {
            result.cuts = Map3DTrenches(runs: [], portalEnds: [], bores: cutRuns)
        }
        return result
    }

    /// Registers beds for player-built roads (`addOwnRoads`), snapping endpoints meeting real
    /// streets to `roadGround` and smoothing longitudinally.
    mutating func appendOwnRoadBeds(_ roads: [Map3DBaseMap.Road]) {
        typealias Bed = Map3DRoadBed
        let startIndex = state.roadBed.pieces.count
        for (offset, road) in roads.enumerated() where road.points.count >= 2 && road.bridgeLevel == 0 {
            let half = Bed.half(road.kind, ramp: road.isRamp)
            let lanes = Double(road.kind.width(ramp: road.isRamp) / 2)
            let lift = Self.lift(of: road.kind)
            var distances: [Double] = [0]
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                distances.append(distances.last! + hypot(b.x - a.x, b.z - a.z))
            }
            guard let total = distances.last, total > 0.01 else { continue }
            var along: [Double] = [], levels: [Float] = [], fixed: [Bool] = []
            for idx in 1..<road.points.count {
                let a = road.points[idx - 1], b = road.points[idx]
                let len = hypot(b.x - a.x, b.z - a.z)
                guard len > 0.01 else { continue }
                let dir = (x: (b.x - a.x) / len, z: (b.z - a.z) / len)
                if along.isEmpty {
                    along.append(distances[idx - 1])
                    let bed = state.roadBed.level(at: a, along: nil, onDeck: false, beyond: 2)
                        ?? bedLevelNoLevels(at: a, along: dir, half: half, onBridge: false)
                    levels.append(bed); fixed.append(true)
                }
                var s = Bed.step
                while s < len - 0.1 {
                    let p = Map3DBaseMap.Point(x: a.x + dir.x * s, z: a.z + dir.z * s)
                    along.append(distances[idx - 1] + s)
                    levels.append(bedLevelNoLevels(at: p, along: dir, half: half, onBridge: false))
                    fixed.append(false)
                    s += Bed.step
                }
                along.append(distances[idx])
                let endBed = idx == road.points.count - 1
                    ? (state.roadBed.level(at: b, along: nil, onDeck: false, beyond: 2)
                        ?? bedLevelNoLevels(at: b, along: dir, half: half, onBridge: false))
                    : bedLevelNoLevels(at: b, along: dir, half: half, onBridge: false)
                levels.append(endBed); fixed.append(true)
            }
            let kept = Bed.bends(along: along, levels: levels, fixed: fixed)
            let pieceIdx = startIndex + offset
            let piece = Bed.Piece(onBridge: false, half: half, lanes: lanes, lift: lift,
                                  points: road.points, distances: distances,
                                  along: kept.map { along[$0] }, levels: kept.map { levels[$0] },
                                  bent: kept.indices.map { _ in true }, kind: road.kind, isRamp: road.isRamp)
            if pieceIdx == state.roadBed.pieces.count {
                state.roadBed.pieces.append(piece)
                let realIdx = state.roadBed.pieces.count - 1
                for index in 1..<piece.points.count {
                    let a = piece.points[index - 1], b = piece.points[index]
                    let lo = Bed.key(min(a.x, b.x) - half - 4, min(a.z, b.z) - half - 4)
                    let hi = Bed.key(max(a.x, b.x) + half + 4, max(a.z, b.z) + half + 4)
                    guard hi.column - lo.column < 100, hi.row - lo.row < 100 else { continue }
                    for row in lo.row...hi.row {
                        for col in lo.column...hi.column {
                            state.roadBed.cells[Map3DScene.ChunkKey(column: col, row: row), default: []].append((realIdx, index))
                        }
                    }
                }
            }
        }
    }

    /// Decision 865 / 1182: cuts a segment along `(a, b)` at every `state.roadBed` bend.
    func bedCuts(from first: Map3DBaseMap.Point, to last: Map3DBaseMap.Point, along: (x: Double, z: Double), onDeck: Bool,
                 turning: Bool = false) -> [Double] {
        guard !state.roadBed.isEmpty else { return [] }
        let step = Map3DRoadBed.step
        let start = (originX / Self.metre + first.x) * along.x + (originY / Self.metre + first.z) * along.z
        let end = start + (last.x - first.x) * along.x + (last.z - first.z) * along.z
        guard end - start > 1e-9 else { return [] }
        var found: [Double] = []
        var number = Int((start / step).rounded(.down))
        while Double(number) * step < end + step {
            defer { number += 1 }
            let travelled = Double(number) * step - start
            for bend in state.roadBed.bends(at: Map3DBaseMap.Point(x: first.x + along.x * travelled, z: first.z + along.z * travelled),
                                            along: along, onDeck: onDeck, turning: turning) {
                let at = ((bend.x - first.x) * along.x + (bend.z - first.z) * along.z) / (end - start)
                if at > 1e-6, at < 1 - 1e-6 { found.append(at) }
            }
        }
        var cuts: [Double] = []
        for cut in found.sorted() where cuts.last.map({ cut - $0 > 1e-9 }) ?? true { cuts.append(cut) }
        return cuts
    }

    /// Decision 865 / 1182: concrete retaining walls under filled roads AND vertical concrete
    /// retaining walls on uphill cut faces (`HK-ROAD-CUTS` & cut roads).
    mutating func addRoadBedWalls(_ roads: [Map3DBaseMap.Road], look: Map3DElevatedLook = .roadBridge) {
        guard !state.roadBed.isEmpty else { return }
        typealias Point = Map3DBaseMap.Point
        let step = Map3DRoadBed.step
        let east = originX / Self.metre, south = originY / Self.metre
        let cutColour = self.look.streets == .hongKong ? Map3DPalette.paved : look.colour
        let buildings = state.roadBed.buildingGuard
        struct Edge {
            let top: Map3DPoint
            let outward: Map3DPoint
            let ground: Float
            let over: Float
            let under: Float
            let low: Bool
            let rise: Float
            /// How far down its fill wall goes, and that wall's coping.
            let foot: Float
            let coping: Float

            var drop: Float { low ? over + rise : 0 }
        }
        func needsFill(_ edge: Edge?) -> Bool { edge.map { $0.low && $0.over >= Map3DRoadBed.wall } ?? false }
        func needsCut(_ edge: Edge?) -> Bool { edge.map { $0.low && $0.under > Map3DRoadBed.cutWall } ?? false }
        func needsRail(_ edge: Edge?) -> Bool { (edge?.drop ?? 0) >= Map3DRoadBed.railDrop }

        func layWall(_ first: RoadWallSection, _ last: RoadWallSection, reversed: Bool, colour: UInt32) {
            let outer = sizing
            defer { sizing = outer }
            let middle = (first.top + last.top) * 0.5
            for (a, b) in RoadWallSection.standing(reversed ? last : first, reversed ? first : last, clearOf: buildings) {
                // Decision 2327: from afar it counts as what shows of it, looked
                // straight down on (decision 1015): how far its height leans.
                // Counted as a bridge's structure, one a metre high was drawn
                // out to 5.7 km.
                // Decision 2526: and that is its exposed face. Its back and its
                // bottom are in the soil; its ends, its coping and the railing
                // on it are each far under a metre across.
                if target == .base { sizing = max(a.top.y - a.foot, b.top.y - b.foot) * Map3DFarDetail.heightSeen }
                mesh(at: middle) { $0.addRoadWallFace(a, b, colour: colour, paint: look.paint) }
                if target == .base { sizing = Map3DRoadBed.railHeight * Map3DFarDetail.heightSeen }
                mesh(at: middle) { $0.addRoadWallBack(a, b, colour: colour, paint: look.paint) }
            }
        }
        // Keep the exposed face on the original edge. The thickness goes
        // into the retained soil, following the pavement's mitre at bends.
        func layFill(_ first: Edge, _ firstFoot: Float, _ last: Edge, _ lastFoot: Float, side: Int) {
            func section(_ edge: Edge, _ foot: Float) -> RoadWallSection {
                RoadWallSection(top: edge.top, foot: min(foot, edge.top.y - 0.01),
                                back: -edge.outward * Map3DRoadBed.wallThickness, drop: edge.drop, coping: edge.coping)
            }
            layWall(section(first, firstFoot), section(last, lastFoot), reversed: side == 0, colour: look.colour)
        }
        func layCut(_ first: Edge, _ firstTop: Float, _ last: Edge, _ lastTop: Float, side: Int) {
            func section(_ edge: Edge, _ crest: Float) -> RoadWallSection {
                let foot = edge.top.y - 0.15
                return RoadWallSection(top: Map3DPoint(edge.top.x, max(crest, foot + 0.01), edge.top.z), foot: foot,
                                       back: edge.outward * Map3DRoadBed.wallThickness, drop: 0)
            }
            layWall(section(first, firstTop), section(last, lastTop), reversed: side == 1, colour: cutColour)
        }

        for road in roads where road.points.count >= 2 && road.bridgeLevel == 0 {
            // Taiwan's freeway slopes and raised decks belong to the grade and bridge builders.
            if road.kind == .motorway && self.look.streets == .taiwan { continue }
            let half = Map3DRoadBed.half(road.kind, ramp: road.isRamp)
            let lift = (Self.sidewalk(of: road.kind) > 0 && !road.isRamp ? Self.sidewalkLift : Self.lift(of: road.kind)) - 0.02
            let allowsCutWall = road.kind != .motorway
            let ways: [(x: Double, z: Double)?] = zip(road.points, road.points.dropFirst()).map { a, b in
                let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                return length > 0.01 ? (dx / length, dz / length) : nil
            }
            func corner(before: (x: Double, z: Double), after: (x: Double, z: Double), side: Double) -> (x: Double, z: Double)? {
                let first = (x: before.z * side, z: -before.x * side), second = (x: after.z * side, z: -after.x * side)
                guard first.x * after.x + first.z * after.z < -1e-9 else { return nil }
                let cosHalf = ((1 + before.x * after.x + before.z * after.z) / 2).squareRoot()
                guard cosHalf >= 0.866 else { return nil }
                let x = first.x + second.x, z = first.z + second.z, length = (x * x + z * z).squareRoot()
                return (x / length / cosHalf, z / length / cosHalf)
            }
            func outside(before: (x: Double, z: Double), after: (x: Double, z: Double), side: Double) -> Bool {
                before.z * side * after.x - before.x * side * after.z < -1e-9
            }
            var ended: [Edge?]?
            for index in 1..<road.points.count {
                let a = road.points[index - 1], b = road.points[index]
                guard let along = ways[index - 1] else { ended = nil; continue }
                let length = ((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)).squareRoot()
                var stations: [(number: Int?, travelled: Double, bend: Bool)] = []
                let start = (east + a.x) * along.x + (south + a.z) * along.z
                var number = Int((start / step).rounded(.down)) + 1
                while Double(number) * step < start + length - 0.01 {
                    if Double(number) * step - start > 0.01 { stations.append((number, Double(number) * step - start, false)) }
                    number += 1
                }
                for cut in bedCuts(from: a, to: b, along: along, onDeck: false, turning: true) {
                    let travelled = cut * length
                    guard travelled > 0.01, travelled < length - 0.01 else { continue }
                    if let same = stations.firstIndex(where: { abs($0.travelled - travelled) < 0.01 }) {
                        stations[same].bend = true
                    } else {
                        stations.append((nil, travelled, true))
                    }
                }
                stations.sort { $0.travelled < $1.travelled }
                stations.insert((nil, 0, true), at: 0)
                stations.append((nil, length, true))
                let before = index >= 2 ? ways[index - 2] : nil, after = index < ways.count ? ways[index] : nil
                var edges: [[Edge?]] = []
                for station in stations {
                    let p = Point(x: a.x + along.x * station.travelled, z: a.z + along.z * station.travelled)
                    guard let bed = state.roadBed.level(at: p, along: along, onDeck: false) else {
                        edges.append([nil, nil])
                        continue
                    }
                    let raised = roadRise(at: p, along: along, onDeck: false)
                    let top = bed + lift + raised.rise
                    edges.append([1.0, -1.0].map { side in
                        var out = (x: along.z * side, z: -along.x * side)
                        if station.travelled == 0, let before, let turned = corner(before: before, after: along, side: side) { out = turned }
                        if station.travelled == length, let after, let turned = corner(before: along, after: after, side: side) { out = turned }
                        let edge = Point(x: p.x + out.x * half, z: p.z + out.z * half)
                        let probe = Point(x: p.x + out.x * (half + 0.6), z: p.z + out.z * (half + 0.6))
                        let ground = drawnGround(x: Float(edge.x), z: Float(edge.z))
                        let otherBed = state.roadBed.level(at: probe, along: nil, onDeck: false, beyond: 0)
                        let beside = max(ground, otherBed ?? ground)
                        let inBldg = buildings.contains(edge, margin: 0.25) || buildings.contains(probe, margin: 0.25)
                        let cutDepth = (allowsCutWall && otherBed == nil && !inBldg) ? (ground - (top + 0.02)) : 0
                        // Decision 2378: over a lower road, whose cutting took the ground away
                        // down to its bed (ground still standing over this road is its own cut's).
                        var lower = state.roadBed.lowerBed(beside: edge, under: bed)
                        if lower != nil, ground > top, state.roadBed.cuts.piece(at: edge) == nil, state.roadBed.cuts.piece(at: probe) == nil {
                            lower = nil
                        }
                        return Edge(top: Map3DPoint(Float(edge.x), top, Float(edge.z)),
                                    outward: Map3DPoint(Float(out.x), 0, Float(out.z)), ground: ground,
                                    over: lower.map { bed - $0 } ?? (bed + lift - beside), under: lower == nil ? cutDepth : 0,
                                    low: raised.rise < look.parapet && !raised.onBridge, rise: raised.rise,
                                    foot: min(ground - Self.wallFoot, lower.map { $0 - Map3DRoadBed.dropFoot } ?? .infinity),
                                    coping: lower == nil ? Map3DRoadBed.coping : Map3DRoadBed.dropCoping)
                    })
                }
                if let ended, let before, Map3DRoadMarkings.inside(a, road.bounds) {
                    for (side, sign) in [1.0, -1.0].enumerated() {
                        guard outside(before: before, after: along, side: sign), corner(before: before, after: along, side: sign) == nil,
                              let first = ended[side], let last = edges[0][side] else { continue }
                        if needsFill(first) || needsFill(last) {
                            layFill(first, first.foot, last, last.foot, side: side)
                        } else if needsCut(first) || needsCut(last) {
                            layCut(first, first.ground + 0.08, last, last.ground + 0.08, side: side)
                        }
                    }
                }
                ended = edges[edges.count - 1]
                // Decision 2237: the end of a filled road under a landmark bridge's deck closed too:
                // the bridge's abutment is narrower than the road and its pavements.
                for (place, sign) in [(0, Float(-1)), (stations.count - 1, 1)] {
                    let end = place == 0 ? a : b
                    guard place == 0 ? index == 1 : index == road.points.count - 1, Map3DRoadMarkings.inside(end, road.bounds),
                          state.roadBed.deckEnds.contains(where: { abs($0.x - end.x) < 0.01 && abs($0.z - end.z) < 0.01 }),
                          let one = edges[place][0], let other = edges[place][1], needsFill(one) || needsFill(other) else { continue }
                    let back = Map3DPoint(Float(along.x), 0, Float(along.z)) * (-sign * Map3DRoadBed.wallThickness)
                    func section(_ edge: Edge) -> RoadWallSection {
                        let top = edge.top - Map3DPoint.up * Self.wallFoot
                        return RoadWallSection(top: top, foot: min(edge.foot, top.y - 0.01), back: back, drop: 0)
                    }
                    layWall(section(other), section(one), reversed: sign < 0, colour: look.colour)
                }
                for side in 0..<2 {
                    func kept(_ place: Int) -> Bool {
                        let station = stations[place]
                        guard !station.bend, let here = edges[place][side] else { return true }
                        if let number = station.number, number % 32 == 0 { return true }
                        let before = edges[place - 1][side], after = edges[place + 1][side]
                        if needsFill(here) != needsFill(before) || needsFill(here) != needsFill(after) { return true }
                        if needsRail(here) != needsRail(before) || needsRail(here) != needsRail(after) { return true }
                        if needsCut(here) != needsCut(before) || needsCut(here) != needsCut(after) { return true }
                        if needsCut(here) || needsCut(before) || needsCut(after), let before, let after {
                            let span = stations[place + 1].travelled - stations[place - 1].travelled
                            let share = span > 0 ? Float((station.travelled - stations[place - 1].travelled) / span) : 0
                            if abs(here.ground - (before.ground + (after.ground - before.ground) * share)) > 0.05 { return true }
                        }
                        guard let before, let after else { return true }
                        guard max(abs(here.rise), abs(before.rise), abs(after.rise)) > 0.001 else { return false }
                        let span = stations[place + 1].travelled - stations[place - 1].travelled
                        let share = span > 0 ? Float((station.travelled - stations[place - 1].travelled) / span) : 0
                        return abs(here.top.y - (before.top.y + (after.top.y - before.top.y) * share)) > 0.01
                    }
                    let places = stations.indices.filter(kept)
                    for (from, to) in zip(places, places.dropFirst()) {
                        guard let first = edges[from][side], let last = edges[to][side] else { continue }
                        guard Map3DRoadMarkings.inside(Point(x: a.x + along.x * (stations[from].travelled + stations[to].travelled) / 2,
                                                             z: a.z + along.z * (stations[from].travelled + stations[to].travelled) / 2), road.bounds)
                        else { continue }
                        if needsFill(first) || needsFill(last) {
                            var firstFoot = first.foot, lastFoot = last.foot
                            let span = stations[to].travelled - stations[from].travelled
                            var proud: Float = 0
                            for place in (from + 1)..<to {
                                guard let between = edges[place][side] else { continue }
                                let share = span > 0 ? Float((stations[place].travelled - stations[from].travelled) / span) : 0
                                proud = max(proud, firstFoot + (lastFoot - firstFoot) * share - between.foot)
                            }
                            firstFoot -= proud; lastFoot -= proud
                            layFill(first, firstFoot, last, lastFoot, side: side)
                        } else if needsCut(first) || needsCut(last) {
                            var firstCrest = first.ground + 0.08, lastCrest = last.ground + 0.08
                            let span = stations[to].travelled - stations[from].travelled
                            var dip: Float = 0
                            for place in (from + 1)..<to {
                                guard let between = edges[place][side] else { continue }
                                let share = span > 0 ? Float((stations[place].travelled - stations[from].travelled) / span) : 0
                                dip = max(dip, (between.ground + 0.08) - (firstCrest + (lastCrest - firstCrest) * share))
                            }
                            firstCrest += dip; lastCrest += dip
                            layCut(first, firstCrest, last, lastCrest, side: side)
                        }
                    }
                }
            }
        }
    }

    static let wallFoot: Float = 0.3
}

/// One end of a wall. `back` runs horizontally from the exposed face
/// into the soil. Only fills carry a drop for the railing.
private struct RoadWallSection: Sendable {
    let top: Map3DPoint
    let foot: Float
    let back: Map3DPoint
    let drop: Float
    var coping = Map3DRoadBed.coping

    var bottom: Map3DPoint { Map3DPoint(top.x, foot, top.z) }
    var cap: Map3DPoint { top + Map3DPoint.up * coping }
    var centre: Map3DPoint { top + back * 0.5 }

    /// The stretches of the wall from `a` to `b` that stand clear of `buildings`.
    static func standing(_ a: RoadWallSection, _ b: RoadWallSection, clearOf buildings: Map3DRoadBed.BuildingGuard) -> [(RoadWallSection, RoadWallSection)] {
        let span = Map3DPoint(b.top.x - a.top.x, 0, b.top.z - a.top.z).length
        guard span > 0 else { return [] }
        if !buildings.isEmpty, buildings.blocksWall(from: a.centre, to: b.centre,
                                                   halfWidth: max(a.back.length, b.back.length) * 0.5) {
            // Don't lose a whole 64 m panel to one building. Keep the
            // original mesh owner, bisecting only the affected stretch.
            guard span > Float(Map3DRoadBed.step) else { return [] }
            let mid = RoadWallSection(top: (a.top + b.top) * 0.5, foot: (a.foot + b.foot) * 0.5,
                                      back: (a.back + b.back) * 0.5, drop: (a.drop + b.drop) * 0.5, coping: (a.coping + b.coping) * 0.5)
            return standing(a, mid, clearOf: buildings) + standing(mid, b, clearOf: buildings)
        }
        return [(a, b)]
    }
}

private extension Map3DMesh {
    /// Decision 1430. The exposed face runs from a to b with the soil
    /// behind it.
    mutating func addRoadWallFace(_ a: RoadWallSection, _ b: RoadWallSection, colour: UInt32, paint: Map3DPaint) {
        addQuad(a.bottom, b.bottom, b.top, a.top, color: colour, paint: paint)
    }

    /// The rest of it: in the soil its back and its bottom, the end faces
    /// that close both the wall and its coping, the coping and its railing.
    mutating func addRoadWallBack(_ a: RoadWallSection, _ b: RoadWallSection, colour: UInt32, paint: Map3DPaint) {
        let shade = Map3DColor.shaded(colour, 0.88)
        let lowA = a.bottom, lowB = b.bottom
        let highA = a.cap, highB = b.cap
        addQuad(lowB + b.back, lowA + a.back, a.top + a.back, b.top + b.back, color: shade, paint: paint)
        addQuad(lowA, lowA + a.back, lowB + b.back, lowB, color: shade, paint: paint)
        addQuad(lowA, highA, highA + a.back, lowA + a.back, color: shade, paint: paint)
        addQuad(lowB, lowB + b.back, highB + b.back, highB, color: shade, paint: paint)
        addQuad(a.top, b.top, highB, highA, color: Map3DPalette.bridge, paint: paint)
        addQuad(b.top + b.back, a.top + a.back, highA + a.back, highB + b.back, color: Map3DPalette.bridge, paint: paint)
        addQuad(highA, highB, highB + b.back, highA + a.back, color: Map3DPalette.cityRoof, paint: paint)

        // The samples either side of a threshold crossing are kept. Clip
        // just the rail to the crossing, excluding buried feet and coping.
        let limit = Map3DRoadBed.railDrop
        guard max(a.drop, b.drop) >= limit else { return }
        var first = highA + a.back * 0.25, last = highB + b.back * 0.25
        if min(a.drop, b.drop) < limit {
            let crossing = first + (last - first) * ((limit - a.drop) / (b.drop - a.drop))
            if a.drop < limit { first = crossing } else { last = crossing }
        }
        addRoadWallRail(from: first, to: last)
    }

    mutating func addRoadWallRail(from a: Map3DPoint, to b: Map3DPoint) {
        let run = Map3DPoint(b.x - a.x, 0, b.z - a.z)
        guard let along = run.normalized else { return }
        let height = Map3DRoadBed.railHeight, width: Float = 0.08
        let colour = Map3DPalette.rail
        addRibbon(along: [a, b], width: width, lift: height, depth: width, top: colour, side: colour)
        // Two intersecting strips per post, one at the centre of each
        // roughly six-metre bay. Adjacent panels never double up a post.
        let count = max(1, Int((run.length / 6).rounded(.up)))
        let up = Map3DPoint.up * (height - width)
        let half = min(width, run.length) * 0.5
        let across = along.cross(.up)
        for i in 0..<count {
            let base = a + (b - a) * ((Float(i) + 0.5) / Float(count))
            for axis in [along, across] {
                let left = base - axis * half, right = base + axis * half
                addQuad(left, right, right + up, left + up, color: colour)
            }
        }
    }
}
