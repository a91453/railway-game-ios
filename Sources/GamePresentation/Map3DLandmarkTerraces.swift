import GameCore

// Decision 1987: the terraces of a landmark built down a hillside.
//
// The drawn ground is the 64 m grid (``Map3DScene/Builder/drawnGround``):
// two triangles a cell. A temple on nine terraces that climb 15 m within
// 60 m, or a shrine whose stairs climb 48 m over 230 m, cannot stand on
// it: wherever the grid passes over a terrace the hillside covers its
// paving. Moving the grid's corners does not help (no heights of them
// clear every terrace of the shrine, and they would pull the houses and
// roads 64 m round along). So where the ground lies over a terrace's
// paving it is cut away, with the base map's land and roads on it, as an
// underground station's entrance cuts its stairwell (decision 1241,
// ``Map3DTrenches/init(cutouts:)``), and a retaining wall stands round the
// cut, from the paving up to the ground beside it. The ground outside the
// terraces is left as it is, and with it every house, road and tram track.

/// Decision 1987: one level or evenly sloping paved piece of a landmark's
/// own ground: a terrace, or a flight of its stairs.
struct Map3DLandmarkTerrace: Sendable {
    /// Its corners (convex, either turn), metres east and north of the
    /// landmark's middle and over its foot, all on one plane.
    let ring: [(x: Float, y: Float, z: Float)]
    /// The sides (from corner `n` to the next) where a road or a street
    /// comes onto it: no parapet there, only a kerb up to the ground.
    let open: Set<Int>
    /// What is laid on it, at its own height: something the landmark's model
    /// has no paving for (decision 2041), or natural ground cut away with no
    /// retaining wall round it (decision 2061); `nil` for paving of the
    /// landmark's own between walls.
    let surface: Surface?

    /// Decisions 2041 and 2061: a terrace's surface.
    enum Surface: Sendable {
        /// A pond lying lower than the ground round it, its walls the
        /// stone banks: the base map's lake there is cut away with
        /// the ground (``Map3DBaseMap/sinkingLakes(in:)``).
        case water
        /// Stone paving: a path down from the ground to the model's.
        case stone
        /// Decision 2122: the turf of an islet in such a pond, laid over
        /// its water as low as the real one, not as high as the ground
        /// round the pond.
        case islet
        /// A wooded slope, the ground of the base map's woods.
        case bank
        /// Decision 2158: a park's lawn, sloping down to a pond.
        case lawn
        /// A temple's gravel court, the pale ground of a town.
        case gravel
        /// A stream over the bed of a ravine, which its banks cut.
        case stream

        /// Decision 2061: whether it is the ground of a natural cut, up to
        /// where the drawn ground meets it, with no walls.
        var isNatural: Bool {
            switch self {
            case .bank, .lawn, .gravel, .stream: true
            case .water, .stone, .islet: false
            }
        }
    }

    init(_ ring: [(x: Float, y: Float, z: Float)], open: Set<Int> = [], surface: Surface? = nil) {
        self.ring = ring
        self.open = open
        self.surface = surface
    }

    /// Decision 2171: whether it covers any ground at all: a ring of fewer
    /// than three corners is no terrace, and is left out of everything.
    var isArea: Bool { ring.count >= 3 }

    /// Whether the point `x` east and `y` north of the landmark's middle is
    /// on it.
    func holds(x: Float, y: Float) -> Bool {
        guard isArea else { return false }
        var left = false, right = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
            let turn = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)
            if turn > 1e-3 { left = true } else if turn < -1e-3 { right = true }
        }
        return !(left && right)
    }

    /// Its paving over the landmark's foot at `x` east and `y` north.
    func floor(x: Float, y: Float) -> Float {
        guard isArea, let a = ring.first else { return ring.first?.z ?? 0 }
        for index in 1..<(ring.count - 1) {
            let b = ring[index], c = ring[index + 1]
            let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            guard abs(area) > 0.01 else { continue }
            let toB = ((x - a.x) * (c.y - a.y) - (y - a.y) * (c.x - a.x)) / area
            let toC = ((b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)) / area
            return a.z + (b.z - a.z) * toB + (c.z - a.z) * toC
        }
        return a.z
    }
}

extension Map3DScene.Builder {
    /// Decision 1987: what the terraced landmarks do to the ground, planned
    /// before it is laid.
    struct LandmarkTerraceState {
        /// By the landmark's id, whether it stands (no track runs through
        /// it), for each planned: one that does not leaves the ground whole.
        var stands: [String: Bool] = [:]
        /// What is cut out of the ground, the base map's land and roads.
        var cuts = Map3DTrenches()
        /// The retaining walls round the cuts and the ground under them, by
        /// the landmark's id.
        var walls: [String: Map3DMesh] = [:]
        /// Decision 2041: the terraces that are ponds, scene metres.
        var ponds: [[Map3DBaseMap.Point]] = []
        /// Decision 2061: the ground of the natural cuts, convex pieces.
        var beds: [(ring: [Map3DPoint], surface: Map3DLandmarkTerrace.Surface)] = []
    }

    /// Ground less than this under a terrace's paving is cut away too: the
    /// base map's land and roads lie up to 0.42 m over it.
    static let terraceClearance = Map3DTrenches.clearance
    /// Decision 2061: a natural cut reaches out to where its ground is this
    /// far over the drawn ground, about as high as the base map's land and
    /// roads lie, so no gap shows between their edge and its own.
    static let bedClearance: Float = 0.2
    /// How far a retaining wall stands over the ground behind it: over the
    /// land and roads on it, as a low parapet; at an open side a kerb.
    static let terraceParapet: Float = 0.5, terraceKerb: Float = 0.03
    /// How thick the walls are, out from the terrace's edge.
    static let terraceWall: Float = 0.35
    /// How far under the paving the walls start and the ground is laid
    /// again, out of sight under the model's own.
    static let terraceTuck: Float = 0.12

    /// Decision 1987: the 64 m cells the terraces of the landmarks on this
    /// map lie in (``Map3DLevelledGround/terraced``).
    func terracedCells(frame: RealWorldFrame, of landmarks: [Map3DLandmarkRegistration] = Map3DLandmarkRegistry.landmarks) -> Set<Map3DScene.ChunkKey> {
        let cell = Double(Land.cellLength), bounds = world.bounds
        var cells = Set<Map3DScene.ChunkKey>()
        for landmark in landmarks where !landmark.terraces.isEmpty {
            let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            guard place.x >= 0, place.y >= 0, place.x < Double(bounds.width), place.y < Double(bounds.height) else { continue }
            func index(_ start: Double, _ metres: Float) -> Int { Int(((start + Double(metres) * Self.metre) / cell).rounded(.down)) }
            for terrace in landmark.terraces where terrace.isArea {
                guard let x = Self.reach(of: terrace.ring.map(\.x)), let y = Self.reach(of: terrace.ring.map(\.y)) else { continue }
                // The world's y runs south.
                for row in index(place.y, -y.upperBound)...index(place.y, -y.lowerBound) {
                    for column in index(place.x, x.lowerBound)...index(place.x, x.upperBound) { cells.insert(Map3DScene.ChunkKey(column: column, row: row)) }
                }
            }
        }
        return cells
    }

    /// Decision 2171: from the least of `values` to the greatest; `nil` of
    /// none.
    private static func reach<Value: Comparable>(of values: [Value]) -> ClosedRange<Value>? {
        guard let least = values.min(), let greatest = values.max(), least <= greatest else { return nil }
        return least...greatest
    }

    /// Decision 1987: plans the cuts and walls of every terraced landmark
    /// that reaches the region, whole whatever the region, so chunks built
    /// apart cut the same ground.
    mutating func planLandmarkTerraces(_ snapshot: RailwaySnapshot, frame: RealWorldFrame?,
                                       of landmarks: [Map3DLandmarkRegistration] = Map3DLandmarkRegistry.landmarks) {
        guard let frame else { return }
        var cutouts: [(ring: [Map3DBaseMap.Point], floor: Float, along: Map3DPoint)] = [], lowFloors: [Float] = []
        for landmark in landmarks where !landmark.terraces.isEmpty {
            let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            // Decisions 2041 and 2061: a pond or a natural cut may reach
            // beyond the model's box.
            let far = landmark.terraces.flatMap(\.ring).map { Map3DPoint($0.x, $0.y, 0).length }.max() ?? 0
            let bounds = world.bounds, reach = Double(max(Map3DPoint(landmark.size.x, landmark.size.y, 0).length / 2, far) + 8) * Self.metre
            guard place.x >= 0, place.y >= 0, place.x < Double(bounds.width), place.y < Double(bounds.height),
                  place.x > region.minX - reach, place.x < region.maxX + reach, place.y > region.minY - reach, place.y < region.maxY + reach
            else { continue }
            let centre = point(x: place.x, y: place.y, height: 0)
            let stands = isClearOfTrack(landmark, centre: centre, snapshot: snapshot)
            state.terraces.stands[landmark.id] = stands
            guard stands else { continue }
            let foot = max(steadyGround(x: centre.x, z: centre.z), landmark.baseHeight) - landmark.sink
            var walls = Map3DMesh()
            for (index, terrace) in landmark.terraces.enumerated() where terrace.isArea {
                if let surface = terrace.surface, surface.isNatural {
                    for cut in terraceCuts(terrace, centre: centre, foot: foot, clearance: Self.bedClearance) {
                        let bed = cut.map { p in
                            let x = Float(p.x), z = Float(p.z)
                            return Map3DPoint(x, foot + terrace.floor(x: x - centre.x, y: centre.z - z), z)
                        }
                        if surface != .stream {
                            cutouts.append((cut, foot, Map3DPoint(1, 0, 0)))
                            lowFloors.append(bed.map(\.y).min() ?? foot)
                        }
                        state.terraces.beds.append((bed, surface))
                    }
                    continue
                }
                if terrace.surface == .water {
                    state.terraces.ponds.append(terrace.ring.map { Map3DBaseMap.Point(x: Double(centre.x + $0.x), z: Double(centre.z - $0.y)) })
                }
                let under = terrace.surface == nil ? 2 * Self.terraceTuck : 0
                for cut in terraceCuts(terrace, centre: centre, foot: foot) {
                    cutouts.append((cut, foot, Map3DPoint(1, 0, 0)))
                    let bed = cut.map { p in
                        let x = Float(p.x), z = Float(p.z)
                        return Map3DPoint(x, foot + terrace.floor(x: x - centre.x, y: centre.z - z) - under, z)
                    }
                    lowFloors.append(bed.map(\.y).min() ?? foot)
                    let start = walls.vertices.count
                    walls.addFlat(bed, triangles: Self.fan(bed.count), color: terrace.surface.map(Self.colour) ?? LandmarkMesh.plinthStone)
                    if terrace.surface == .water { walls.makeWater(from: start) }
                }
                addTerraceWalls(index, of: landmark.terraces, centre: centre, foot: foot, to: &walls)
                addTerraceEdges(index, of: landmark.terraces, centre: centre, foot: foot, to: &walls)
            }
            state.terraces.walls[landmark.id] = walls
        }
        state.terraces.cuts = Map3DTrenches(cutouts: cutouts, lowFloors: lowFloors)
    }

    /// Decision 2041: the colour of a terrace's own surface.
    private static func colour(of surface: Map3DLandmarkTerrace.Surface) -> UInt32 {
        switch surface {
        case .water, .stream: Map3DPalette.cover(.water)
        case .stone: Map3DPalette.limestoneWarm
        case .islet: Map3DPalette.cover(.grass)
        case .bank: Map3DPalette.cover(.wood)
        case .lawn: Map3DPalette.cover(.park)
        case .gravel: Map3DPalette.ground
        }
    }

    /// Whether none of `snapshot`'s track above the ground runs through the
    /// rectangle round `landmark` (its ``Map3DLandmarkRegistration/body``,
    /// decision 2077, or the box round it where it has none of three corners
    /// or more), as ``isClearOfTrack(_:)`` asks once the track is laid.
    /// Decision 2231: a body of more than four corners as it is, as there.
    func isClearOfTrack(_ landmark: Map3DLandmarkRegistration, centre: Map3DPoint, snapshot: RailwaySnapshot) -> Bool {
        let half = (x: landmark.size.x / 2, y: landmark.size.y / 2)
        let body = landmark.body.flatMap { $0.count >= 3 ? $0 : nil } ?? [(-half.x, -half.y), (half.x, -half.y), (half.x, half.y), (-half.x, half.y)]
        let sides = [(body[0], body[1]), (body[1], body[2])].map { Map3DPoint($1.x - $0.x, 0, $0.y - $1.y) }
        let middle = centre + Map3DPoint((body[0].x + body[2].x) / 2, 0, -(body[0].y + body[2].y) / 2)
        let ponds = landmark.terraces.filter { $0.surface == .water }
        let outline = body.count > 4 ? body.map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) } : []
        func inside(_ coordinate: WorldCoordinate) -> Bool {
            let p = point(coordinate), d = p - middle
            let within = outline.isEmpty ? sides.allSatisfy { abs(d.dot($0)) < ($0.length / 2 + 4) * $0.length } : Self.comes(p, within: 4, of: outline)
            // Decision 2041: nor through a pond of its own beyond the box.
            return within || ponds.contains { $0.holds(x: p.x - centre.x, y: centre.z - p.z) }
        }
        for entry in snapshot.edges {
            for span in entry.edge.sectionSpans where span.kind != .tunnel && span.end > span.start {
                if entry.geometry.points(from: span.start, to: span.end).contains(where: inside) { return false }
            }
        }
        return !snapshot.platforms.contains { $0.structure != .tunnel && $0.points.contains(where: inside) }
    }

    /// Decision 2061: the ground of the landmarks' natural cuts in the
    /// region, laid with the trenches'.
    mutating func addTerraceBeds() {
        for bed in state.terraces.beds {
            let middle = bed.ring.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(bed.ring.count))
            guard contains(x: originX + Double(middle.x) * Self.metre, y: originY + Double(middle.z) * Self.metre) else { continue }
            var built = Map3DMesh()
            let fan = Self.fan(bed.ring.count)
            guard bed.surface != .stream else {
                built.addFlat(bed.ring, triangles: fan, color: Self.colour(of: bed.surface))
                built.makeWater(from: 0)
                mesh(at: middle) { $0.append(built) }
                continue
            }
            let colour = Self.colour(of: bed.surface)
            let paint = bed.surface == .bank || bed.surface == .lawn ? Self.grass : nil
            built.addFlat(bed.ring, triangles: fan, color: colour, paint: paint)
            // Its rim, a step over the ground beside it, down to that ground.
            for (a, b) in zip(bed.ring, bed.ring.dropFirst() + bed.ring.prefix(1)) {
                let under = [a, b].map { Map3DPoint($0.x, steadyGround(x: $0.x, z: $0.z), $0.z) }
                guard a.y - under[0].y > Self.bedClearance - 0.01, b.y - under[1].y > Self.bedClearance - 0.01 else { continue }
                let outward = Map3DPoint((a.x + b.x) / 2 - middle.x, 0, (a.z + b.z) / 2 - middle.z)
                let facing = (b - a).cross(under[1] - a).dot(outward) >= 0
                built.addQuad(facing ? a : b, facing ? b : a, facing ? under[1] : under[0], facing ? under[0] : under[1], color: colour, paint: paint)
            }
            mesh(at: middle) { $0.append(built) }
        }
    }

    /// Decision 2061: the trees and other props that stand on the drawn
    /// ground over a natural cut, down on the cut's own ground.
    mutating func seatPropsOnTerraceBeds() {
        let beds = state.terraces.beds.filter { $0.surface != .stream }.compactMap { bed in
            Self.reach(of: bed.ring.map(\.x)).flatMap { x in Self.reach(of: bed.ring.map(\.z)).map { z in (bed.ring, x: x, z: z) } }
        }
        guard !beds.isEmpty else { return }
        for (key, instances) in props {
            var moved = instances
            for index in moved.indices {
                let x = moved[index].transform[12], z = moved[index].transform[14]
                for bed in beds where bed.x.contains(x) && bed.z.contains(z) {
                    // Its ring as a terrace's: east and north, over the sea.
                    let ground = Map3DLandmarkTerrace(bed.0.map { ($0.x, -$0.z, $0.y) })
                    guard ground.holds(x: x, y: -z) else { continue }
                    moved[index].lower(by: steadyGround(x: x, z: z) - ground.floor(x: x, y: -z))
                    break
                }
            }
            props[key] = moved
        }
    }

    /// The parts of `terrace` the drawn ground lies over or less than
    /// `clearance` under, each on one triangle of the ground: level convex
    /// rings.
    private func terraceCuts(_ terrace: Map3DLandmarkTerrace, centre: Map3DPoint, foot: Float,
                             clearance: Float = terraceClearance) -> [[Map3DBaseMap.Point]] {
        let ring = terrace.ring.map { Map3DBaseMap.Point(x: Double(centre.x + $0.x), z: Double(centre.z - $0.y)) }
        let cell = Double(Land.cellLength) / Self.metre, atX = originX / Self.metre, atZ = originY / Self.metre
        guard terrace.isArea, let x = Self.reach(of: ring.map(\.x)), let z = Self.reach(of: ring.map(\.z)) else { return [] }
        let columns = Int(((atX + x.lowerBound) / cell).rounded(.down))...Int(((atX + x.upperBound) / cell).rounded(.down))
        let rows = Int(((atZ + z.lowerBound) / cell).rounded(.down))...Int(((atZ + z.upperBound) / cell).rounded(.down))
        /// How far the ground is over the lowest it may stay.
        func over(_ p: Map3DBaseMap.Point) -> Double {
            let x = Float(p.x), z = Float(p.z)
            return Double(steadyGround(x: x, z: z) - foot - terrace.floor(x: x - centre.x, y: centre.z - z) + clearance)
        }
        var cuts: [[Map3DBaseMap.Point]] = []
        for row in rows {
            for column in columns {
                let west = Double(column) * cell - atX, north = Double(row) * cell - atZ
                var square = Self.clip(ring) { $0.x - west }
                square = Self.clip(square) { west + cell - $0.x }
                square = Self.clip(square) { $0.z - north }
                square = Self.clip(square) { north + cell - $0.z }
                // The square's two triangles, along its diagonal from its
                // north-west corner.
                for side in [1.0, -1.0] {
                    let half = Self.clip(square) { side * (($0.z - north) - ($0.x - west)) }
                    let heights = half.map(over)
                    guard half.count >= 3, heights.contains(where: { $0 > 0 }) else { continue }
                    // Both the ground and the paving are planes here.
                    let cut = heights.allSatisfy { $0 >= 0 } ? half : Self.clip(half, over)
                    if cut.count >= 3, abs(Self.area(cut)) > 0.01 { cuts.append(cut) }
                }
            }
        }
        return cuts
    }

    /// The walls along the sides of terrace `index` where the ground beside
    /// it is higher than its paving and no other terrace joins it.
    private func addTerraceWalls(_ index: Int, of terraces: [Map3DLandmarkTerrace], centre: Map3DPoint, foot: Float, to mesh: inout Map3DMesh) {
        let terrace = terraces[index], ring = terrace.ring
        let middle = ring.reduce((x: Float(0), y: Float(0))) { ($0.x + $1.x / Float(ring.count), $0.y + $1.y / Float(ring.count)) }
        let others = terraces.indices.filter { $0 != index }.map { terraces[$0] }
        for side in ring.indices {
            let a = ring[side], b = ring[(side + 1) % ring.count]
            let length = Map3DPoint(b.x - a.x, b.y - a.y, 0).length
            guard length > 0.05 else { continue }
            let way = (x: (b.x - a.x) / length, y: (b.y - a.y) / length)
            var out = (x: way.y, y: -way.x)
            if (middle.x - a.x) * out.x + (middle.y - a.y) * out.y > 0 { out = (-out.x, -out.y) }
            let rise = terrace.open.contains(side) ? Self.terraceKerb : Self.terraceParapet
            func at(_ t: Float, _ reach: Float) -> (x: Float, y: Float) {
                (a.x + (b.x - a.x) * t + out.x * reach, a.y + (b.y - a.y) * t + out.y * reach)
            }
            func ground(_ p: (x: Float, y: Float)) -> Float { steadyGround(x: centre.x + p.x, z: centre.z - p.y) - foot }
            func paving(_ t: Float) -> Float { a.z + (b.z - a.z) * t }
            /// How far the wall's top is over the paving.
            func shows(_ t: Float) -> Float { ground(at(t, 0)) + rise - paving(t) }
            func joined(_ t: Float) -> Bool {
                let p = at(t, 0.3)
                return others.contains { $0.holds(x: p.x, y: p.y) }
            }
            // Where the ground bends under the side, where the wall starts
            // and where another terrace does.
            let from = Map3DBaseMap.Point(x: Double(centre.x + a.x), z: Double(centre.z - a.y))
            let to = Map3DBaseMap.Point(x: Double(centre.x + b.x), z: Double(centre.z - b.y))
            let bends = splits(from: from, to: to).map { Float($0) }
            var stops = bends
            for (low, high) in zip(bends, bends.dropFirst()) {
                let (first, last) = (shows(low), shows(high))
                if first * last < 0 { stops.append(low + (high - low) * first / (first - last)) }
            }
            let steps = max(1, Int(length.rounded(.up)))
            for step in 0..<steps {
                var low = Float(step) / Float(steps), high = Float(step + 1) / Float(steps)
                let start = joined(low)
                guard start != joined(high) else { continue }
                for _ in 0..<12 {
                    let half = (low + high) / 2
                    if joined(half) == start { low = half } else { high = half }
                }
                stops.append((low + high) / 2)
            }
            stops.sort()
            for (low, high) in zip(stops, stops.dropFirst()) {
                let half = (low + high) / 2
                guard (high - low) * length > 0.02, shows(half) > 0, !joined(half) else { continue }
                // On past a corner, so two walls meet round it.
                let wall = Self.terraceWall / length
                let start = low == 0 && !joined(-wall) ? low - wall : low, end = high == 1 && !joined(1 + wall) ? high + wall : high
                func corner(_ t: Float, _ reach: Float, _ height: Float) -> Map3DPoint {
                    let p = at(t, reach)
                    return Map3DPoint(centre.x + p.x, foot + height, centre.z - p.y)
                }
                func top(_ t: Float) -> Float { max(ground(at(min(max(t, 0), 1), 0)) + rise, paving(min(max(t, 0), 1)) - Self.terraceTuck) }
                func base(_ t: Float) -> Float { min(paving(min(max(t, 0), 1)), ground(at(t, Self.terraceWall))) - Self.terraceTuck }
                let (footA, footB, topA, topB) = (base(start), base(end), top(start), top(end))
                let thick = Self.terraceWall
                let facing = Map3DPoint(out.x, 0, -out.y), along = Map3DPoint(way.x, 0, -way.y)
                func face(_ p: [Map3DPoint], _ toward: Map3DPoint, _ colour: UInt32) {
                    let turned = (p[1] - p[0]).cross(p[3] - p[0]).dot(toward) >= 0
                    mesh.addQuad(p[0], p[turned ? 1 : 3], p[2], p[turned ? 3 : 1], color: colour)
                }
                let stone = LandmarkMesh.plinthStone
                face([corner(start, 0, footA), corner(end, 0, footB), corner(end, 0, topB), corner(start, 0, topA)], facing * -1, stone)
                face([corner(start, thick, footA), corner(end, thick, footB), corner(end, thick, topB), corner(start, thick, topA)], facing, stone)
                face([corner(start, 0, topA), corner(end, 0, topB), corner(end, thick, topB), corner(start, thick, topA)], .up, Map3DPalette.limestoneWarm)
                face([corner(start, 0, footA), corner(start, thick, footA), corner(start, thick, topA), corner(start, 0, topA)], along * -1, stone)
                face([corner(end, 0, footB), corner(end, thick, footB), corner(end, thick, topB), corner(end, 0, topB)], along, stone)
            }
        }
    }
}

extension Map3DScene.Builder {
    /// Decision 2122: the stone edge of terrace `index` down into the pond
    /// wherever its paving or turf ends over the water.
    private func addTerraceEdges(_ index: Int, of terraces: [Map3DLandmarkTerrace], centre: Map3DPoint, foot: Float, to mesh: inout Map3DMesh) {
        let terrace = terraces[index], ring = terrace.ring
        guard let surface = terrace.surface, surface != .water, !surface.isNatural else { return }
        let ponds = terraces.filter { $0.surface == .water }
        guard !ponds.isEmpty else { return }
        let others = terraces.indices.filter { $0 != index && terraces[$0].surface != .water }.map { terraces[$0] }
        let middle = ring.reduce((x: Float(0), y: Float(0))) { ($0.x + $1.x / Float(ring.count), $0.y + $1.y / Float(ring.count)) }
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
            let length = Map3DPoint(b.x - a.x, b.y - a.y, 0).length
            guard length > 0.05 else { continue }
            var out = (x: (b.y - a.y) / length, y: -(b.x - a.x) / length)
            if (middle.x - a.x) * out.x + (middle.y - a.y) * out.y > 0 { out = (-out.x, -out.y) }
            let steps = max(1, Int(length.rounded(.up)))
            for step in 0..<steps {
                func at(_ t: Float) -> (x: Float, y: Float, z: Float) { (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t) }
                let from = at(Float(step) / Float(steps)), to = at(Float(step + 1) / Float(steps))
                let beside = (x: (from.x + to.x) / 2 + out.x * 0.3, y: (from.y + to.y) / 2 + out.y * 0.3)
                guard let pond = ponds.first(where: { $0.holds(x: beside.x, y: beside.y) }),
                      !others.contains(where: { $0.holds(x: beside.x, y: beside.y) }) else { continue }
                let water = pond.floor(x: beside.x, y: beside.y) - Self.terraceTuck
                guard min(from.z, to.z) > water else { continue }
                func corner(_ p: (x: Float, y: Float, z: Float), _ height: Float) -> Map3DPoint {
                    Map3DPoint(centre.x + p.x, foot + height, centre.z - p.y)
                }
                let face = [corner(from, water), corner(to, water), corner(to, to.z), corner(from, from.z)]
                let turned = (face[1] - face[0]).cross(face[3] - face[0]).dot(Map3DPoint(out.x, 0, -out.y)) >= 0
                mesh.addQuad(face[0], face[turned ? 1 : 3], face[2], face[turned ? 3 : 1], color: LandmarkMesh.plinthStone)
            }
        }
    }
}

extension Map3DBaseMap {
    /// Decision 2041: the map with the lakes that lie in `ponds`, which a
    /// landmark's terraces lay at their own lower level, no lakes: the
    /// ground is cut away under them and their water with it, nothing is
    /// set on them, and no duck swims at the ground's height over the pond.
    func sinkingLakes(in ponds: [[Point]]) -> Map3DBaseMap {
        let ponds = ponds.filter { $0.count >= 3 }
        guard !ponds.isEmpty else { return self }
        let middles = ponds.map { ring in
            (x: ring.map(\.x).reduce(0, +) / Double(ring.count), y: ring.map(\.z).reduce(0, +) / Double(ring.count))
        }
        var map = self
        for index in map.areas.indices where map.areas[index].isLake {
            guard let shore = map.areas[index].rings.first?.map({ (x: $0.x, y: $0.z) }) else { continue }
            if middles.contains(where: { Map3DOceanParkRides.contains(shore, x: $0.x, y: $0.y) }) { map.areas[index].isLake = false }
        }
        return map
    }
}
