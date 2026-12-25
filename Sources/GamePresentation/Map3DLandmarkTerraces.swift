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
    /// Decision 2041: what is laid on it, at its own height, where the
    /// landmark's model has no paving of its own.
    let surface: Surface?

    /// Decision 2041: a terrace's surface.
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
    }

    init(_ ring: [(x: Float, y: Float, z: Float)], open: Set<Int> = [], surface: Surface? = nil) {
        self.ring = ring
        self.open = open
        self.surface = surface
    }

    /// Whether the point `x` east and `y` north of the landmark's middle is
    /// on it.
    func holds(x: Float, y: Float) -> Bool {
        var left = false, right = false
        for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
            let turn = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)
            if turn > 1e-3 { left = true } else if turn < -1e-3 { right = true }
        }
        return !(left && right)
    }

    /// Its paving over the landmark's foot at `x` east and `y` north.
    func floor(x: Float, y: Float) -> Float {
        let a = ring[0]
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
    }

    /// Ground less than this under a terrace's paving is cut away too: the
    /// base map's land and roads lie up to 0.42 m over it.
    static let terraceClearance = Map3DTrenches.clearance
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
            for ring in landmark.terraces.map(\.ring) {
                let xs = ring.map(\.x), ys = ring.map(\.y)
                // The world's y runs south.
                for row in index(place.y, -ys.max()!)...index(place.y, -ys.min()!) {
                    for column in index(place.x, xs.min()!)...index(place.x, xs.max()!) { cells.insert(Map3DScene.ChunkKey(column: column, row: row)) }
                }
            }
        }
        return cells
    }

    /// Decision 1987: plans the cuts and walls of every terraced landmark
    /// that reaches the region, whole whatever the region, so chunks built
    /// apart cut the same ground.
    mutating func planLandmarkTerraces(_ snapshot: RailwaySnapshot, frame: RealWorldFrame?,
                                       of landmarks: [Map3DLandmarkRegistration] = Map3DLandmarkRegistry.landmarks) {
        guard let frame else { return }
        var cutouts: [(ring: [Map3DBaseMap.Point], floor: Float, along: Map3DPoint)] = []
        for landmark in landmarks where !landmark.terraces.isEmpty {
            let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            // Decision 2041: a pond may reach beyond the model's box.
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
            for (index, terrace) in landmark.terraces.enumerated() {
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
                    let start = walls.vertices.count
                    walls.addFlat(bed, triangles: Self.fan(bed.count), color: terrace.surface.map(Self.colour) ?? LandmarkMesh.plinthStone)
                    if terrace.surface == .water { walls.makeWater(from: start) }
                }
                addTerraceWalls(index, of: landmark.terraces, centre: centre, foot: foot, to: &walls)
                addTerraceEdges(index, of: landmark.terraces, centre: centre, foot: foot, to: &walls)
            }
            state.terraces.walls[landmark.id] = walls
        }
        state.terraces.cuts = Map3DTrenches(cutouts: cutouts)
    }

    /// Decision 2041: the colour of a terrace's own surface.
    private static func colour(of surface: Map3DLandmarkTerrace.Surface) -> UInt32 {
        switch surface {
        case .water: Map3DPalette.cover(.water)
        case .stone: Map3DPalette.limestoneWarm
        case .islet: Map3DPalette.cover(.grass)
        }
    }

    /// Whether none of `snapshot`'s track above the ground runs through the
    /// box round `landmark`, as ``isClearOfTrack(_:)`` asks once the track
    /// is laid.
    private func isClearOfTrack(_ landmark: Map3DLandmarkRegistration, centre: Map3DPoint, snapshot: RailwaySnapshot) -> Bool {
        let half = (x: landmark.size.x / 2 + 4, z: landmark.size.y / 2 + 4)
        let ponds = landmark.terraces.filter { $0.surface == .water }
        func inside(_ coordinate: WorldCoordinate) -> Bool {
            let p = point(coordinate), x = p.x - centre.x, z = p.z - centre.z
            // Decision 2041: nor through a pond of its own beyond the box.
            return (abs(x) < half.x && abs(z) < half.z) || ponds.contains { $0.holds(x: x, y: -z) }
        }
        for entry in snapshot.edges {
            for span in entry.edge.sectionSpans where span.kind != .tunnel && span.end > span.start {
                if entry.geometry.points(from: span.start, to: span.end).contains(where: inside) { return false }
            }
        }
        return !snapshot.platforms.contains { $0.structure != .tunnel && $0.points.contains(where: inside) }
    }

    /// The parts of `terrace` the drawn ground lies over or just under, each
    /// on one triangle of the ground: level convex rings.
    private func terraceCuts(_ terrace: Map3DLandmarkTerrace, centre: Map3DPoint, foot: Float) -> [[Map3DBaseMap.Point]] {
        let ring = terrace.ring.map { Map3DBaseMap.Point(x: Double(centre.x + $0.x), z: Double(centre.z - $0.y)) }
        let cell = Double(Land.cellLength) / Self.metre, atX = originX / Self.metre, atZ = originY / Self.metre
        let columns = Int(((atX + ring.map(\.x).min()!) / cell).rounded(.down))...Int(((atX + ring.map(\.x).max()!) / cell).rounded(.down))
        let rows = Int(((atZ + ring.map(\.z).min()!) / cell).rounded(.down))...Int(((atZ + ring.map(\.z).max()!) / cell).rounded(.down))
        /// How far the ground is over the lowest it may stay.
        func over(_ p: Map3DBaseMap.Point) -> Double {
            let x = Float(p.x), z = Float(p.z)
            return Double(steadyGround(x: x, z: z) - foot - terrace.floor(x: x - centre.x, y: centre.z - z) + Self.terraceClearance)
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
        guard let surface = terrace.surface, surface != .water else { return }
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
