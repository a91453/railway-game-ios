import Foundation
import GameCore

// Decision 575 續 (CABLEWAY-FOOT-CLEARANCE, the placement audit of
// 2026-11-29, O11): where a cable car's halls stand and how high its
// towers are, so no hall floats or is buried and no cabin runs through the
// ground or a roof.
//
// - A hall of a real cable car laid as it is stands where the real station
//   does (``RealCableway/halls``), not at the middle of its 64 m cell; the
//   player's own stay at their cells' middles.
// - A hall's floor is the highest ground under it (at most
//   ``plinthLimit`` over the lowest), on a plinth down to the lowest.
// - The real buildings a hall stands on are not drawn, as under a building
//   of the player's (``hallSquares(_:region:originX:originY:)``).
// - A tower stands ``approach`` out of each hall and the others evenly
//   between; each is as tall as the ground and the roofs under the ropes
//   need (``Map3DCableCar/towerHeights``), and a span no towers that tall
//   clear stands more of them.

extension Map3DCableways {
    /// How far from a hall's foot the first tower of a span stands, metres;
    /// a span shorter than two of them and 30 m stands its towers evenly.
    public static let approach: Float = 26
    /// The least a cabin's floor is over the ground and over a roof under
    /// it, metres.
    public static let groundClearance: Float = 3
    public static let roofClearance: Float = 2
    /// Within ``approachReach`` of a hall's foot, where the cabins come
    /// down to the platform, the least their floors are over the ground.
    public static let approachClearance: Float = 0.5
    public static let approachReach: Float = 20
    /// What the towers are laid to clear over ``groundClearance`` and
    /// ``roofClearance``: the clutter on a roof, the bushes on a slope.
    static let spareClearance: Float = 0.6
    /// How far apart the ground and the roofs under a span are looked at,
    /// along it, metres.
    public static let sampleStep: Float = 4
    /// The most a hall's floor stands over the lowest ground under it:
    /// the Wulai cable car's two stations stand on slopes that fall 13.7 m
    /// under a hall on the map's 64 m ground, and a hall cut into the
    /// slope has the hill inside it.
    public static let plinthLimit: Float = 16
    /// How far a plinth reaches under the lowest ground.
    static let plinthFooting: Float = 0.4
    /// How far round a hall's plan the real buildings are not drawn.
    static let hallClearing: Float = 2
    /// The closest two towers of a span stand, when more are needed.
    static let closestTowers: Float = 30

    /// Where a stop's hall stands (world units), the way its +x points on
    /// the map (east, south) and its kind.
    struct HallPlace: Sendable {
        let x: Double
        let y: Double
        let along: (x: Float, z: Float)
        let kind: Map3DCableCar.Station
    }

    /// Where the halls of gondola `cableway` stand on `world`'s map: a
    /// real one's laid as it is where its stations are
    /// (``RealCableway/halls``), else at its stops' cells' middles.
    static func stopPlaces(of cableway: Cableway, in world: GameWorld) -> [(x: Double, y: Double)] {
        if cableway.kind == .aerial, let real = RealCableway.matching(cableway, in: world), let frame = RealWorldFrame(world: world) {
            let halls = real.halls
            if halls.count == cableway.stops.count {
                return halls.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
            }
        }
        return cableway.stops.map { (Double($0.cell.middle.x), Double($0.cell.middle.y)) }
    }

    /// The halls of gondola `cableway`: an end hall faces away from its
    /// span, a boarding stop between lies along the two spans' middle
    /// way, an angle station along the span into it.
    static func hallPlaces(of cableway: Cableway, in world: GameWorld) -> [HallPlace] {
        let places = stopPlaces(of: cableway, in: world)
        guard places.count >= 2 else { return [] }
        func direction(_ leg: Int) -> Map3DPoint {
            Map3DPoint(Float(places[leg + 1].x - places[leg].x), 0, Float(places[leg + 1].y - places[leg].y)).normalized ?? Map3DPoint(1, 0, 0)
        }
        let last = places.count - 1
        return places.indices.map { stop in
            let along: Map3DPoint, kind: Map3DCableCar.Station
            if stop == 0 {
                (along, kind) = (-direction(0), .terminal)
            } else if stop == last {
                (along, kind) = (direction(last - 1), .terminal)
            } else if cableway.stops[stop].boards {
                (along, kind) = ((direction(stop - 1) + direction(stop)).normalized ?? direction(stop), .through)
            } else {
                (along, kind) = (direction(stop - 1), .corner)
            }
            return HallPlace(x: places[stop].x, y: places[stop].y, along: (along.x, along.z), kind: kind)
        }
    }

    /// The ground the halls of `world`'s gondolas take that reaches
    /// `region`, in the scene of that origin: each hall's plan and
    /// ``hallClearing`` round it, as a square the scene draws no real
    /// building, footprint, temple or kit's scene on
    /// (``Map3DScene/Builder/onPlacedGround(_:)``).
    static func hallSquares(_ world: GameWorld, region: WorldRegion, originX: Double, originY: Double) -> [Map3DScene.Builder.PlacedSquare] {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var squares: [Map3DScene.Builder.PlacedSquare] = []
        for cableway in world.cableways where cableway.kind == .aerial && cableway.stops.count >= 2 {
            for hall in hallPlaces(of: cableway, in: world) {
                let plan = Map3DCableCar.plinthPlan(hall.kind)
                // Its plan's corners on the map: +x along, its left (z, −x).
                var minX = Float.infinity, minZ = Float.infinity, maxX = -Float.infinity, maxZ = -Float.infinity
                for u in [plan.along.lowerBound - hallClearing, plan.along.upperBound + hallClearing] {
                    for v in [plan.left.lowerBound - hallClearing, plan.left.upperBound + hallClearing] {
                        let x = hall.along.x * u + hall.along.z * v, z = hall.along.z * u - hall.along.x * v
                        (minX, minZ, maxX, maxZ) = (min(minX, x), min(minZ, z), max(maxX, x), max(maxZ, z))
                    }
                }
                guard hall.x + Double(maxX) * metre >= region.minX, hall.x + Double(minX) * metre <= region.maxX,
                      hall.y + Double(maxZ) * metre >= region.minY, hall.y + Double(minZ) * metre <= region.maxY else { continue }
                let x = Float((hall.x - originX) / metre), z = Float((hall.y - originY) / metre)
                squares.append(.init(minX: x + minX, minZ: z + minZ, maxX: x + maxX, maxZ: z + maxZ))
            }
        }
        return squares
    }

    /// A hall's floor at `flat` (its foot on the map, any height) lying
    /// along `along`: the highest ground under its plan, at most
    /// ``plinthLimit`` over the lowest, and the lowest.
    static func hallFloor(at flat: Map3DPoint, along: Map3DPoint, kind: Map3DCableCar.Station, ground: (Float, Float) -> Float)
        -> (floor: Float, low: Float) {
        let plan = Map3DCableCar.plinthPlan(kind), left = Map3DPoint(along.z, 0, -along.x)
        var low = Float.infinity, high = -Float.infinity
        let columns = 8, rows = 6
        for i in 0...columns {
            for j in 0...rows {
                let u = plan.along.lowerBound + (plan.along.upperBound - plan.along.lowerBound) * Float(i) / Float(columns)
                let v = plan.left.lowerBound + (plan.left.upperBound - plan.left.lowerBound) * Float(j) / Float(rows)
                let p = flat + along * u + left * v
                let height = ground(p.x, p.z)
                (low, high) = (min(low, height), max(high, height))
            }
        }
        return (min(high, low + plinthLimit), low)
    }

    /// How far to the left of a span's middle line the ground and the
    /// roofs under its cabins are looked at: each rope and a cabin's two
    /// sides.
    static let sampleLefts: [Float] = ([-1, 1] as [Float]).flatMap { side -> [Float] in
        let rope = side * Map3DCableCar.ropeSpacing / 2
        return [rope - Map3DCableCar.cabinWidth / 2, rope, rope + Map3DCableCar.cabinWidth / 2]
    }

    /// The span from hall foot `a` to `b`: a tower ``approach`` out of each
    /// hall and the others evenly between, no farther apart than
    /// ``towerSpacing``; each tower on the lowest ground under its footing
    /// and as tall (``Map3DCableCar/towerHeights``) as keeps the cabins'
    /// floors ``groundClearance`` over the ground and ``roofClearance``
    /// over `roofs` under them; where the tallest do not, more towers, no
    /// closer than ``closestTowers``.
    static func span(from a: Map3DPoint, to b: Map3DPoint, ground: (Float, Float) -> Float, roofs: Map3DCableRoofs) -> Span {
        let flat = Map3DPoint(b.x - a.x, 0, b.z - a.z)
        let length = flat.length
        let along = flat.normalized ?? Map3DPoint(1, 0, 0), left = Map3DPoint(along.z, 0, -along.x)
        let lead: Float = length >= 2 * approach + closestTowers ? approach : 0
        let inner = length - 2 * lead
        // What the rope's middle line must be over at each place along:
        // the highest the ground and the roofs under the cabins ask.
        let hallEnd = Map3DCableCar.plinthPlan(.terminal).along.upperBound
        var asked: [(at: Float, rope: Float)] = []
        let steps = max(1, Int((length / sampleStep).rounded(.up)))
        for i in 0...steps {
            let at = length * Float(i) / Float(steps)
            let fromHall = min(at, length - at)
            guard fromHall > hallEnd else { continue }
            let clear = (fromHall < approachReach ? approachClearance : groundClearance + spareClearance)
            var need = -Float.infinity
            for offset in sampleLefts {
                let p = a + along * at + left * offset
                need = max(need, ground(p.x, p.z) + clear)
                if let roof = roofs.top(x: p.x, z: p.z) { need = max(need, roof + roofClearance + spareClearance) }
            }
            asked.append((at, need + Map3DCableCar.cabinDrop))
        }
        let heights = Map3DCableCar.towerHeights
        func laid(pieces: Int) -> (span: Span, short: Float) {
            var places: [Float] = [0]
            if lead > 0 {
                places += (0...pieces).map { lead + inner * Float($0) / Float(pieces) }
            } else {
                places += (1..<max(pieces, 1)).map { length * Float($0) / Float(pieces) }
            }
            places.append(length)
            let last = places.count - 1
            // The towers' feet, on the lowest ground under their footings.
            let feet: [Map3DPoint] = (1..<last).map { index in
                let p = a + along * places[index]
                var low = ground(p.x, p.z)
                for (u, v) in [(-1.4, -1.4), (-1.4, 1.4), (1.4, -1.4), (1.4, 1.4)] as [(Float, Float)] {
                    let corner = p + along * u + left * v
                    low = min(low, ground(corner.x, corner.z))
                }
                return Map3DPoint(p.x, low, p.z)
            }
            var tall = Array(repeating: 0, count: feet.count)
            func ropes() -> [Float] {
                [a.y + Map3DCableCar.stationRopeHeight]
                    + feet.indices.map { feet[$0].y + Map3DCableCar.ropeHeight(ofTower: heights[tall[$0]]) }
                    + [b.y + Map3DCableCar.stationRopeHeight]
            }
            /// What each support's rope would have to be at for every
            /// place to be clear, and the most any place is short by.
            func wanted(_ rope: [Float]) -> (rope: [Float], short: Float) {
                var want = rope, short: Float = 0, piece = 0
                for place in asked {
                    while piece + 2 <= last, places[piece + 1] < place.at { piece += 1 }
                    let width = max(places[piece + 1] - places[piece], 0.001)
                    let t = min(max((place.at - places[piece]) / width, 0), 1)
                    let height = rope[piece] * (1 - t) + rope[piece + 1] * t - 4 * width * sagShare * t * (1 - t)
                    let by = place.rope - height
                    guard by > 0.005 else { continue }
                    short = max(short, by)
                    switch (piece > 0, piece + 1 < last) {
                    case (true, true):
                        want[piece] = max(want[piece], rope[piece] + by)
                        want[piece + 1] = max(want[piece + 1], rope[piece + 1] + by)
                    case (false, true):
                        if t > 0.05 { want[piece + 1] = max(want[piece + 1], rope[piece + 1] + by / t) }
                    case (true, false):
                        if t < 0.95 { want[piece] = max(want[piece], rope[piece] + by / (1 - t)) }
                    case (false, false):
                        break
                    }
                }
                return (want, short)
            }
            var short: Float = 0
            for _ in 0..<16 {
                let rope = ropes()
                let want = wanted(rope)
                short = want.short
                guard short > 0 else { break }
                var raised = false
                for index in feet.indices {
                    let height = want.rope[index + 1] - feet[index].y - Map3DCableCar.ropeHeight(ofTower: 0)
                    let pick = heights.firstIndex { $0 >= height } ?? heights.count - 1
                    if pick > tall[index] { (tall[index], raised) = (pick, true) }
                }
                guard raised else { break }
            }
            short = wanted(ropes()).short
            let rope = ropes()
            let supports = places.indices.map { index -> Map3DPoint in
                let p = a + along * places[index]
                return Map3DPoint(p.x, rope[index], p.z)
            }
            return (Span(supports: supports, shares: places.map { length > 0 ? $0 / length : 0 }, towers: feet,
                         towerHeights: tall.map { heights[$0] }, along: along, left: left), short)
        }
        let room = lead > 0 ? inner : length
        var pieces = max(1, Int((room / towerSpacing).rounded(.up)))
        var best = laid(pieces: pieces)
        while best.short > 0 {
            pieces += max(1, pieces / 2)
            guard room / Float(pieces) >= closestTowers else { break }
            let next = laid(pieces: pieces)
            if next.short < best.short { best = next }
        }
        return best.span
    }
}

/// Decision 575 續 (CABLEWAY-FOOT-CLEARANCE): the roofs of the real
/// buildings (decision 389's footprints) under a scene's cable cars, as
/// the scene draws them: each outline at its ground and its storeys.
struct Map3DCableRoofs: Sendable {
    struct Roof: Sendable {
        let ring: [(x: Float, z: Float)]
        let top: Float
    }

    private(set) var roofs: [Roof] = []
    private var cells: [Int64: [Int32]] = [:]
    static let cell: Float = 32

    /// No roofs: a map not of the real world, or no footprints at hand.
    init() {}

    /// These roofs.
    init(_ roofs: [Roof]) {
        for roof in roofs { add(roof) }
    }

    private mutating func add(_ roof: Roof) {
        let xs = roof.ring.map(\.x), zs = roof.ring.map(\.z)
        guard let minX = xs.min(), let maxX = xs.max(), let minZ = zs.min(), let maxZ = zs.max() else { return }
        let index = Int32(roofs.count)
        roofs.append(roof)
        for column in Int((minX / Self.cell).rounded(.down))...Int((maxX / Self.cell).rounded(.down)) {
            for row in Int((minZ / Self.cell).rounded(.down))...Int((maxZ / Self.cell).rounded(.down)) {
                cells[Self.key(column, row), default: []].append(index)
            }
        }
    }

    /// The roofs within ``reach`` of the straight lines `legs` (scene
    /// points), read from `tiles`, but the buildings on `squares` (the
    /// halls' ground, which the scene does not draw).
    init(tiles: FootprintTiles, world: GameWorld, scene: Map3DScene, legs: [(Map3DPoint, Map3DPoint)],
         squares: [Map3DScene.Builder.PlacedSquare]) {
        guard let frame = RealWorldFrame(world: world) else { return }
        let metre = Double(WorldCoordinate.unitsPerMetre)
        // The tiles under the legs: a leg's pieces of 500 m at most, each
        // its own small region (a tile is some 560 m across).
        var regions: [WorldRegion] = []
        var boxes: [(minX: Float, minZ: Float, maxX: Float, maxZ: Float)] = []
        for (a, b) in legs {
            let pieces = max(1, Int(((b - a).length / 500).rounded(.up)))
            for i in 0..<pieces {
                let p = a + (b - a) * (Float(i) / Float(pieces)), q = a + (b - a) * (Float(i + 1) / Float(pieces))
                let box = (min(p.x, q.x) - Self.reach, min(p.z, q.z) - Self.reach, max(p.x, q.x) + Self.reach, max(p.z, q.z) + Self.reach)
                boxes.append(box)
                let low = scene.worldPosition(of: Map3DPoint(box.0, 0, box.1)), high = scene.worldPosition(of: Map3DPoint(box.2, 0, box.3))
                regions.append(WorldRegion(minX: low.x, minY: low.y, maxX: high.x, maxY: high.y))
            }
        }
        var seen = Set<[Int64]>()
        for region in regions {
            for building in Map3DFootprints(tiles: tiles, frame: frame, region: region).buildings {
                guard let outline = building.rings.first, outline.count >= 3 else { continue }
                guard seen.insert([Int64(outline[0].x.rounded()), Int64(outline[0].y.rounded()), Int64(outline.count)]).inserted else { continue }
                let ring = outline.map { (x: Float(($0.x - scene.originX) / metre), z: Float(($0.y - scene.originY) / metre)) }
                let minX = ring.map(\.x).min() ?? 0, maxX = ring.map(\.x).max() ?? 0
                let minZ = ring.map(\.z).min() ?? 0, maxZ = ring.map(\.z).max() ?? 0
                guard boxes.contains(where: { minX <= $0.maxX && maxX >= $0.minX && minZ <= $0.maxZ && maxZ >= $0.minZ }) else { continue }
                // Not drawn on a hall's ground, as the scene's own rule.
                let points = ring.map { Map3DPoint($0.x, 0, $0.z) }
                let cleared = squares.contains { square in
                    guard minX <= square.maxX, maxX >= square.minX, minZ <= square.maxZ, maxZ >= square.minZ else { return false }
                    if points.indices.contains(where: { Map3DScene.Builder.crosses(points[$0], points[($0 + 1) % points.count], square) }) { return true }
                    return Self.inside((square.minX + square.maxX) / 2, (square.minZ + square.maxZ) / 2, ring)
                }
                guard !cleared else { continue }
                let middle = (x: ring.reduce(0) { $0 + $1.x } / Float(ring.count), z: ring.reduce(0) { $0 + $1.z } / Float(ring.count))
                let top = scene.drawnGround.height(x: middle.x, z: middle.z, world: world)
                    + Float(building.drawnStoreys) * Map3DScene.Builder.storeyHeight
                add(Roof(ring: ring, top: top))
            }
        }
    }

    /// How far to either side of a cable car's line its roofs are read.
    static let reach: Float = 12

    private static func key(_ column: Int, _ row: Int) -> Int64 { Int64(column) << 32 | Int64(UInt32(truncatingIfNeeded: row)) }

    static func inside(_ x: Float, _ z: Float, _ ring: [(x: Float, z: Float)]) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if (a.z > z) != (b.z > z), x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }

    /// The highest roof over the scene point (`x`, `z`); `nil` under the
    /// open sky.
    func top(x: Float, z: Float) -> Float? {
        guard let near = cells[Self.key(Int((x / Self.cell).rounded(.down)), Int((z / Self.cell).rounded(.down)))] else { return nil }
        var top: Float?
        for index in near {
            let roof = roofs[Int(index)]
            if top.map({ roof.top > $0 }) ?? true, Self.inside(x, z, roof.ring) { top = roof.top }
        }
        return top
    }
}
