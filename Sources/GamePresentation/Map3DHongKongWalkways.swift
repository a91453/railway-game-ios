import Foundation
import GameCore

// Decision 1463: Hong Kong's footbridges (Phase B4, `footbridges.dat`) and
// man-made slopes (Phase B5, `slopes.dat`) on its 3D map, where its pack
// has them (``HeightGrid/footbridges``, ``HeightGrid/slopes``); nothing on
// any other map.
//
// - The slopes' faces lie on the drawn ground, a little over the land
//   cover and under the pavements, in three colours: grass, shotcrete and
//   a wall's concrete. Each face is cut into triangles no longer than
//   ``slopeEdge`` a side, and each triangle is drawn by the block its
//   middle lies in, so a block built apart draws what the whole scene
//   draws there (decision 359). None on a road's bed or in a cutting.
// - A retaining wall's line stands as a thin concrete wall with a coping,
//   on the drawn ground, in pieces of ``slopeWallPiece``, each drawn by the
//   block its middle lies in; none where a road's bed reaches within
//   ``slopeWallRoadReach`` (decisions 1182 and 1430 lay their own walls
//   along a road's cut and fill there), in a cutting, in a building or
//   over the track.
// - A footbridge's line is a deck on piers, with parapets (open), a roof
//   on posts (covered) or glass walls under a roof (enclosed), its deck at
//   the surveyed level, never less than ``walkwayClearance`` over the drawn
//   ground (``walkwayUnknownClearance`` where the survey had no street
//   near). Each line is drawn by the block its middle lies in. A stretch
//   that would pass through the track's clearance is left out.
// - The stairs, ramps, escalators and lifts that land the bridges are the
//   closest detail (``Target/close``): drawn only close up.
//
// Decision 2579: a landmark clears its own ground of a slope's face and of
// its own deck, surveyed as a footbridge (``Map3DHongKongClearing``).
//
// The faces, walls and bridges are the city in full (``Target/near``):
// drawn only near, and none in a block built simplified, so the far view
// keeps its budget; as the city's, a bridge between the camera and a train
// is seen through (decision 342). No new material, shader or pass: every
// colour is the palette's.
extension Map3DScene.Builder {
    /// Decision 1463: what the Hong Kong walkways layer counts while it
    /// builds, for the tests.
    struct HongKongWalkwayState: Sendable {
        /// Footbridge lines drawn, by their bridge's category.
        var lines: [HKFootbridges.Category: Int] = [:]
        /// A line's segments left out for passing through the track's
        /// clearance.
        var segmentsOverTrack = 0
        var piers = 0
        /// Landings drawn, by kind, and those left out (in a road's lanes,
        /// a cutting, over the track, or too low).
        var landings: [HKFootbridges.LandingKind: Int] = [:]
        var landingsLeftOut = 0
        /// Slope triangles drawn, and those left out on a road's bed or in
        /// a cutting.
        var slopeTriangles = 0
        var slopeTrianglesOnRoads = 0
        /// Decision 2579: the walls round what a landmark cuts out of a slope,
        /// and the bridges' lines and landings that are a landmark's own.
        var clearedWalls = 0
        var clearedLines = 0
        var clearedLandings = 0
        /// Retaining wall pieces drawn, and those left out beside a road
        /// (decision 1182's walls), in a cutting, a building or over the
        /// track, and the wall lines too long to be a straight wall.
        var wallPieces = 0
        var wallPiecesBesideRoads = 0
        var wallPiecesLeftOut = 0
        var wallsTooLong = 0
    }

    // MARK: Sizes (metres)

    /// The slopes' faces over the drawn ground: over every land cover
    /// (``Map3DScene/Builder/lift(of:)``, 0.245 at most) and under the
    /// pavements (``sidewalkLift``, 0.26).
    static let slopeLift: Float = 0.252
    /// The longest side of a slope's triangle, so it follows the ground.
    static let slopeEdge: Double = 16
    /// A retaining wall's pieces, its thickness, how far it goes into the
    /// ground, and the least and most of it shown over the ground: the
    /// drawn ground is the 64 m grid's, smoother than the slope it holds,
    /// so half its surveyed height stands, between these.
    static let slopeWallPiece: Double = 8
    static let slopeWallThickness: Float = 0.4
    static let slopeWallFoot: Float = 0.3
    static let slopeWallLeast: Float = 1
    static let slopeWallMost: Float = 4
    /// A wall line longer than this is no straight wall (the long axis of
    /// a scattered or curved outline): its face is drawn, its line not.
    static let slopeWallLongest: Double = 300
    /// Decision 1182: no retaining wall within this much of a road's bed,
    /// where the road lays its own.
    static let slopeWallRoadReach: Double = 3
    /// A deck's depth, the parapets' height and thickness, a roof's height
    /// over the deck, the enclosed walls' sill.
    static let walkwayDeckDepth: Float = 0.55
    static let walkwayParapet: Float = 1.1
    static let walkwayParapetThickness: Float = 0.18
    static let walkwayRoof: Float = 2.9
    static let walkwayRoofDepth: Float = 0.2
    static let walkwaySill: Float = 1
    static let walkwayPostSpacing: Float = 8
    static let walkwayPierSpacing: Float = 18
    static let walkwayPierSide: Float = 0.7
    /// The least a deck stands over the drawn ground: a surveyed one, and
    /// one whose survey had no street near to measure its height from.
    static let walkwayClearance: Float = 0.6
    static let walkwayUnknownClearance: Float = 5.2
    /// How close to the track's middle line a deck, a pier or a landing
    /// may come at the track's height.
    static let walkwayTrackReach: Float = 2.4
    /// A landing's flight: its width, how steep each kind is (rise over
    /// run), the longest ramp, and the least rise drawn.
    static let landingWidth: Float = 2.2
    static let stairSlope: Float = 0.62
    static let escalatorSlope: Float = 0.577
    static let rampSlope: Float = 0.1
    static let longestRamp: Float = 40
    static let landingLeastRise: Float = 1
    static let liftSide: Float = 2.4

    // MARK: The layer

    /// Decision 1463: Hong Kong's slopes and footbridges in the region.
    mutating func addHongKongWalkways(footbridges: HKFootbridges?, slopes: HKSlopes?, frame: RealWorldFrame) {
        guard footbridges != nil || slopes != nil else { return }
        let clearance = trackClearanceGrid()
        let kept = target
        defer { target = kept }
        target = .near
        if let slopes {
            addHongKongSlopeFaces(slopes, frame: frame)
            addHongKongSlopeWalls(slopes, frame: frame, clearance: clearance)
        }
        if let footbridges {
            addHongKongFootbridges(footbridges, frame: frame, clearance: clearance)
            target = .close
            addHongKongLandings(footbridges, frame: frame, clearance: clearance)
        }
    }

    /// Where grid point (`easting`, `northing`), metres, lies: in the
    /// world (world units) and in the scene (metres).
    func hongKongPlace(easting: Double, northing: Double, frame: RealWorldFrame) -> (worldX: Double, worldY: Double, x: Float, z: Float) {
        let at = HKFootbridges.world(easting: easting, northing: northing, frame: frame)
        return (at.x, at.y, Float((at.x - originX) / Self.metre), Float((at.y - originY) / Self.metre))
    }

    // MARK: Slopes

    /// The faces' triangles whose middle lies in the region.
    mutating func addHongKongSlopeFaces(_ slopes: HKSlopes, frame: RealWorldFrame, only: Set<Int>? = nil) {
        let longest = Self.slopeEdge * Self.metre
        for number in slopes.faceNumbers(in: region, frame: frame) where only?.contains(number) ?? true {
            let face = slopes.faces[number]
            let look = Self.slopeLook(face.surface)
            // Decision 2579: what a landmark standing there cuts out of it.
            let cleared = state.hongKongClearings.rings(of: number, in: slopes)
            for ring in face.rings {
                let corners = slopes.ringCorners[ring].map { index -> (x: Double, y: Double) in
                    let corner = slopes.corners[index]
                    let at = HKFootbridges.world(easting: Double(corner.easting) / 10, northing: Double(corner.northing) / 10, frame: frame)
                    return (at.x, at.y)
                }
                guard corners.count >= 3 else { continue }
                let first = corners[0]
                let triangles = Earcut.triangulate([corners.map { (x: $0.x - first.x, y: $0.y - first.y) }])
                // Each triangle cut until no side is longer than `longest`,
                // its pieces by the block their middle lies in.
                var byChunk: [ChunkKey: (anchor: Map3DPoint, points: [Map3DPoint], normals: [Map3DPoint], triangles: [Int])] = [:]
                var index = 0
                while index + 2 < triangles.count {
                    var stack = [(corners[triangles[index]], corners[triangles[index + 1]], corners[triangles[index + 2]])]
                    index += 3
                    while let triangle = stack.popLast() {
                        let (a, b, c) = triangle
                        let ab = Self.distance(a, b), bc = Self.distance(b, c), ca = Self.distance(c, a)
                        if max(ab, bc, ca) > longest {
                            // Halve the longest side.
                            if ab >= bc, ab >= ca {
                                let m = Self.halfway(a, b)
                                stack.append((m, b, c))
                                stack.append((a, m, c))
                            } else if bc >= ca {
                                let m = Self.halfway(b, c)
                                stack.append((a, m, c))
                                stack.append((a, b, m))
                            } else {
                                let m = Self.halfway(c, a)
                                stack.append((m, b, c))
                                stack.append((a, b, m))
                            }
                            continue
                        }
                        let middle = (x: (a.x + b.x + c.x) / 3, y: (a.y + b.y + c.y) / 3)
                        guard HKFootbridges.holds(region, x: middle.x, y: middle.y) else { continue }
                        let centre = Map3DBaseMap.Point(x: (middle.x - originX) / Self.metre, z: (middle.y - originY) / Self.metre)
                        if state.roadBed.level(at: centre, along: nil, onDeck: false, beyond: 0) != nil || cutting(at: centre) != nil {
                            state.hongKongWalkways.slopeTrianglesOnRoads += 1
                            continue
                        }
                        let anchor = Map3DPoint(Float(centre.x), 0, Float(centre.z))
                        let key = key(of: anchor)
                        var batch = byChunk[key] ?? (anchor: anchor, points: [], normals: [], triangles: [])
                        guard cleared.isEmpty else {
                            let corners = [a, b, c].map { corner in
                                let x = Float((corner.x - originX) / Self.metre), z = Float((corner.y - originY) / Self.metre)
                                return Map3DPoint(x, drawnGround(x: x, z: z) + Self.slopeLift, z)
                            }
                            guard let walls = addClearedSlope(corners, rings: cleared, to: &batch) else { continue }
                            byChunk[key] = batch
                            mesh(at: anchor) { mesh in
                                for wall in walls { mesh.addQuad(wall[0], wall[1], wall[2], wall[3], color: look.colour, paint: look.paint) }
                            }
                            state.hongKongWalkways.slopeTriangles += 1
                            state.hongKongWalkways.clearedWalls += walls.count
                            continue
                        }
                        for corner in [a, b, c] {
                            let x = Float((corner.x - originX) / Self.metre), z = Float((corner.y - originY) / Self.metre)
                            batch.triangles.append(batch.points.count)
                            batch.points.append(Map3DPoint(x, drawnGround(x: x, z: z) + Self.slopeLift, z))
                            batch.normals.append(groundNormal(x: x, z: z))
                        }
                        byChunk[key] = batch
                        state.hongKongWalkways.slopeTriangles += 1
                    }
                }
                for key in byChunk.keys.sorted() {
                    guard let batch = byChunk[key] else { continue }
                    mesh(at: batch.anchor) {
                        $0.addFlat(batch.points, triangles: batch.triangles, color: look.colour, paint: look.paint, normals: batch.normals)
                    }
                }
            }
        }
    }

    /// The colour and paint of a slope's surface, all the palette's: grass
    /// as the track's banks, shotcrete as concrete, a wall as a road
    /// bridge's concrete a shade darker.
    static func slopeLook(_ surface: HKSlopes.Surface) -> (colour: UInt32, paint: Map3DPaint) {
        switch surface {
        case .green: (Map3DPalette.embankment, bank)
        case .hard: (Map3DPalette.concrete, concrete)
        case .wall: (Map3DColor.shaded(Map3DElevatedLook.roadBridge.colour, 0.9), Map3DElevatedLook.roadBridge.paint)
        }
    }

    static func distance(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
        ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
    }

    static func halfway(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> (x: Double, y: Double) {
        ((a.x + b.x) / 2, (a.y + b.y) / 2)
    }

    /// The retaining walls' pieces whose middle lies in the region.
    mutating func addHongKongSlopeWalls(_ slopes: HKSlopes, frame: RealWorldFrame, clearance: Map3DTrackClearance.Grid) {
        for number in slopes.wallNumbers(in: region, frame: frame) {
            let wall = slopes.walls[number]
            let length = wall.length
            guard length <= Self.slopeWallLongest else {
                state.hongKongWalkways.wallsTooLong += 1
                continue
            }
            guard length > 0.5 else { continue }
            let shown = min(max(wall.height * 0.5, Self.slopeWallLeast), Self.slopeWallMost)
            let pieces = max(1, Int((length / Self.slopeWallPiece).rounded(.up)))
            let from = (e: Double(wall.from.easting) / 10, n: Double(wall.from.northing) / 10)
            let to = (e: Double(wall.to.easting) / 10, n: Double(wall.to.northing) / 10)
            func along(_ share: Double) -> (e: Double, n: Double) { (from.e + (to.e - from.e) * share, from.n + (to.n - from.n) * share) }
            for piece in 0..<pieces {
                let start = along(Double(piece) / Double(pieces)), end = along(Double(piece + 1) / Double(pieces))
                let middle = hongKongPlace(easting: (start.e + end.e) / 2, northing: (start.n + end.n) / 2, frame: frame)
                guard HKFootbridges.holds(region, x: middle.worldX, y: middle.worldY) else { continue }
                let a = hongKongPlace(easting: start.e, northing: start.n, frame: frame)
                let b = hongKongPlace(easting: end.e, northing: end.n, frame: frame)
                let centre = Map3DBaseMap.Point(x: Double(middle.x), z: Double(middle.z))
                // Decision 1182: a road's bed lays its own cut and fill walls.
                if state.roadBed.level(at: centre, along: nil, onDeck: false, beyond: Self.slopeWallRoadReach) != nil
                    || state.roadBed.level(at: centre, along: nil, onDeck: true, beyond: Self.slopeWallRoadReach) != nil {
                    state.hongKongWalkways.wallPiecesBesideRoads += 1
                    continue
                }
                let groundA = drawnGround(x: a.x, z: a.z), groundB = drawnGround(x: b.x, z: b.z)
                let groundMiddle = drawnGround(x: middle.x, z: middle.z)
                let overTrack = [(a.x, a.z, groundA), (middle.x, middle.z, groundMiddle), (b.x, b.z, groundB)].contains { x, z, ground in
                    clearance.intrudes(x: x, z: z, yMin: ground - Self.slopeWallFoot, yMax: ground + shown, radius: Self.walkwayTrackReach)
                }
                if cutting(at: centre) != nil || state.roadBed.buildingGuard.contains(centre, margin: 0.3) || overTrack {
                    state.hongKongWalkways.wallPiecesLeftOut += 1
                    continue
                }
                let footA = Map3DPoint(a.x, groundA - Self.slopeWallFoot, a.z), footB = Map3DPoint(b.x, groundB - Self.slopeWallFoot, b.z)
                let topA = Map3DPoint(a.x, groundA + shown, a.z), topB = Map3DPoint(b.x, groundB + shown, b.z)
                let colour = Map3DElevatedLook.roadBridge.colour, paint = Map3DElevatedLook.roadBridge.paint
                mesh(at: Map3DPoint(middle.x, groundMiddle, middle.z)) {
                    $0.addThinWall(footA: footA, footB: footB, topA: topA, topB: topB, thickness: Self.slopeWallThickness,
                                   colour: colour, top: Map3DPalette.cityRoof, paint: paint)
                }
                state.hongKongWalkways.wallPieces += 1
            }
        }
    }

    // MARK: Footbridges

    /// The deck's height at a point of a bridge: the surveyed level, never
    /// less than `clearance` over the drawn ground.
    static func walkwayDeck(level: Float, ground: Float, clearance: Float) -> Float {
        max(level, ground + clearance)
    }

    /// How far over a deck a bridge of `category` reaches.
    static func walkwayTop(_ category: HKFootbridges.Category) -> Float {
        category == .open ? walkwayParapet : walkwayRoof
    }

    /// Whether the deck from `a` to `b` (its top), from `below` under it to
    /// `above` over it, comes within ``walkwayTrackReach`` of the track at
    /// the track's height, looked at every 2 m.
    func walkwayMeetsTrack(_ a: Map3DPoint, _ b: Map3DPoint, below: Float, above: Float, clearance: Map3DTrackClearance.Grid) -> Bool {
        let span = Map3DPoint(b.x - a.x, 0, b.z - a.z).length
        let steps = max(1, Int((span / 2).rounded(.up)))
        for step in 0...steps {
            let p = a + (b - a) * (Float(step) / Float(steps))
            if clearance.intrudes(x: p.x, z: p.z, yMin: p.y - below, yMax: p.y + above, radius: Self.walkwayTrackReach) { return true }
        }
        return false
    }

    /// The bridges' lines whose middle lies in the region.
    mutating func addHongKongFootbridges(_ data: HKFootbridges, frame: RealWorldFrame, clearance: Map3DTrackClearance.Grid) {
        for line in data.lineNumbers(in: region, frame: frame) {
            // Decision 2579: a landmark's own deck is not drawn again.
            if state.hongKongClearings.leavesOut(bridge: data.lineBridges[line], of: data) {
                state.hongKongWalkways.clearedLines += 1
                continue
            }
            let bridge = data.bridges[data.lineBridges[line]]
            let range = data.lineVertices[line]
            let middleOnGrid = HKFootbridges.middle(of: data.vertices[range])
            let middle = hongKongPlace(easting: middleOnGrid.easting, northing: middleOnGrid.northing, frame: frame)
            let floor = bridge.rise == nil ? Self.walkwayUnknownClearance : Self.walkwayClearance
            var deck: [Map3DPoint] = []
            for vertex in data.vertices[range] {
                let at = hongKongPlace(easting: Double(vertex.easting) / 100, northing: Double(vertex.northing) / 100, frame: frame)
                let height = Self.walkwayDeck(level: Float(Double(vertex.level) / 100), ground: drawnGround(x: at.x, z: at.z), clearance: floor)
                let point = Map3DPoint(at.x, height, at.z)
                if let last = deck.last, Map3DPoint(point.x - last.x, 0, point.z - last.z).length < 0.05 { continue }
                deck.append(point)
            }
            guard deck.count >= 2 else { continue }
            // The stretches clear of the track.
            let top = Self.walkwayTop(bridge.category)
            var runs: [[Map3DPoint]] = [], run = [deck[0]]
            for (a, b) in zip(deck, deck.dropFirst()) {
                if walkwayMeetsTrack(a, b, below: Self.walkwayDeckDepth, above: top, clearance: clearance) {
                    state.hongKongWalkways.segmentsOverTrack += 1
                    if run.count >= 2 { runs.append(run) }
                    run = [b]
                } else {
                    run.append(b)
                }
            }
            if run.count >= 2 { runs.append(run) }
            guard !runs.isEmpty else { continue }
            // The piers, along each stretch, off the roads, the cuttings
            // and the track.
            var piers: [(base: Map3DPoint, forward: Map3DPoint, height: Float)] = []
            for stretch in runs {
                var travelled: Float = 0, next = Self.walkwayPierSpacing / 2
                for (a, b) in zip(stretch, stretch.dropFirst()) {
                    let flat = Map3DPoint(b.x - a.x, 0, b.z - a.z), span = flat.length
                    guard span > 0, let forward = flat.normalized else { continue }
                    while next <= travelled + span {
                        let p = a + (b - a) * ((next - travelled) / span)
                        next += Self.walkwayPierSpacing
                        let ground = drawnGround(x: p.x, z: p.z), bottom = p.y - Self.walkwayDeckDepth
                        let height = bottom - (ground - Self.slopeWallFoot)
                        let spot = Map3DBaseMap.Point(x: Double(p.x), z: Double(p.z))
                        guard bottom - ground >= 2,
                              state.roadBed.level(at: spot, along: nil, onDeck: false, beyond: 0.3) == nil,
                              state.roadBed.level(at: spot, along: nil, onDeck: true, beyond: 0.3) == nil,
                              cutting(at: spot) == nil,
                              !clearance.intrudes(x: p.x, z: p.z, yMin: ground, yMax: bottom, radius: Self.walkwayTrackReach)
                        else { continue }
                        piers.append((Map3DPoint(p.x, ground - Self.slopeWallFoot, p.z), forward, height))
                    }
                    travelled += span
                }
            }
            let category = bridge.category, width = bridge.width > 0.5 ? bridge.width : 3
            mesh(at: Map3DPoint(middle.x, deck[0].y, middle.z)) { mesh in
                for stretch in runs { mesh.addFootbridge(stretch, category: category, width: width) }
                for pier in piers {
                    mesh.addBox(base: pier.base, forward: pier.forward, length: Self.walkwayPierSide, width: Self.walkwayPierSide, height: pier.height,
                                top: Map3DPalette.concrete, side: Map3DElevatedLook.roadBridge.colour, capped: false)
                }
            }
            state.hongKongWalkways.lines[category, default: 0] += 1
            state.hongKongWalkways.piers += piers.count
        }
    }

    /// The landings whose foot lies in the region, close up.
    mutating func addHongKongLandings(_ data: HKFootbridges, frame: RealWorldFrame, clearance: Map3DTrackClearance.Grid) {
        for number in data.landingNumbers(in: region, frame: frame) {
            let landing = data.landings[number]
            if state.hongKongClearings.leavesOut(bridge: landing.bridge, of: data) {
                state.hongKongWalkways.clearedLandings += 1
                continue
            }
            let bridge = data.bridges[landing.bridge]
            let footOnGrid = (e: Double(landing.easting) / 100, n: Double(landing.northing) / 100)
            let foot = hongKongPlace(easting: footOnGrid.e, northing: footOnGrid.n, frame: frame)
            // Its way up, grid north clockwise, taken to the scene.
            let heading = Double(landing.heading) / 10 * Double.pi / 180
            let ahead = hongKongPlace(easting: footOnGrid.e + 10 * sin(heading), northing: footOnGrid.n + 10 * cos(heading), frame: frame)
            guard let way = Map3DPoint(ahead.x - foot.x, 0, ahead.z - foot.z).normalized,
                  let side = roadside(at: Map3DBaseMap.Point(x: Double(foot.x), z: Double(foot.z)), onDeck: false), side.lane == nil
            else {
                state.hongKongWalkways.landingsLeftOut += 1
                continue
            }
            let footPoint = Map3DPoint(foot.x, side.height, foot.z)
            let level = Float(Double(landing.top) / 100)
            let floor = bridge.rise == nil ? Self.walkwayUnknownClearance : Self.walkwayClearance
            // The run first from the survey's rise, then the top's height
            // over the ground there.
            let surveyed = max(level - Float(Double(landing.foot) / 100), Self.landingLeastRise)
            let run = Self.landingRun(landing.kind, rise: surveyed)
            let topAt = footPoint + way * run
            let topHeight = Self.walkwayDeck(level: level, ground: drawnGround(x: topAt.x, z: topAt.z), clearance: floor)
            let rise = topHeight - footPoint.y
            let middle = footPoint + way * (run / 2)
            let middleGround = drawnGround(x: middle.x, z: middle.z)
            let overTrack = (0...4).contains { step in
                let p = footPoint + way * (run * Float(step) / 4)
                return clearance.intrudes(x: p.x, z: p.z, yMin: footPoint.y, yMax: topHeight + Self.walkwayParapet, radius: Self.walkwayTrackReach)
            }
            guard rise >= Self.landingLeastRise, !overTrack else {
                state.hongKongWalkways.landingsLeftOut += 1
                continue
            }
            let top = Map3DPoint(topAt.x, topHeight, topAt.z)
            let kind = landing.kind
            mesh(at: footPoint) {
                $0.addLanding(kind, foot: footPoint, top: top, way: way, middleGround: middleGround)
            }
            state.hongKongWalkways.landings[kind, default: 0] += 1
        }
    }

    /// How far a landing of `kind` rising `rise` metres runs, metres: a
    /// lift's tower stands at its foot.
    static func landingRun(_ kind: HKFootbridges.LandingKind, rise: Float) -> Float {
        switch kind {
        case .staircase: rise / stairSlope
        case .escalator: rise / escalatorSlope
        case .ramp: min(rise / rampSlope, longestRamp)
        case .lift: liftSide / 2
        }
    }
}

// MARK: - The shapes

extension Map3DMesh {
    /// A quad through `a b c d`, turned to face `outward`.
    fileprivate mutating func addQuad(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint, facing outward: Map3DPoint,
                                      color: UInt32, paint: Map3DPaint? = nil) {
        let normal = (b - a).cross(d - a)
        if normal.dot(outward) >= 0 {
            addQuad(a, b, c, d, color: color, paint: paint)
        } else {
            addQuad(a, d, c, b, color: color, paint: paint)
        }
    }

    /// Decision 1463: a thin wall from its feet up to its tops, `thickness`
    /// across, its top in `top`.
    fileprivate mutating func addThinWall(footA: Map3DPoint, footB: Map3DPoint, topA: Map3DPoint, topB: Map3DPoint, thickness: Float,
                                          colour: UInt32, top: UInt32, paint: Map3DPaint) {
        guard let way = Map3DPoint(topB.x - topA.x, 0, topB.z - topA.z).normalized else { return }
        let across = Map3DPoint(-way.z, 0, way.x) * (thickness / 2)
        let shade = Map3DColor.shaded(colour, 0.86)
        addQuad(footA + across, footB + across, topB + across, topA + across, facing: across, color: colour, paint: paint)
        addQuad(footA - across, footB - across, topB - across, topA - across, facing: across * -1, color: shade, paint: paint)
        addQuad(topA - across, topB - across, topB + across, topA + across, facing: .up, color: top, paint: paint)
        addQuad(footA - across, footA + across, topA + across, topA - across, facing: way * -1, color: shade, paint: paint)
        addQuad(footB - across, footB + across, topB + across, topB - across, facing: way, color: shade, paint: paint)
    }

    /// The faces under `line`, `width` wide, `drop` under it, facing down.
    fileprivate mutating func addUnderside(_ line: [Map3DPoint], width: Float, drop: Float, colour: UInt32) {
        guard line.count > 1 else { return }
        let across = Self.acrossDirections(line), half = width / 2, down = Map3DPoint(0, -drop, 0)
        for index in 0..<(line.count - 1) {
            let left0 = line[index] - across[index] * half + down, right0 = line[index] + across[index] * half + down
            let left1 = line[index + 1] - across[index + 1] * half + down, right1 = line[index + 1] + across[index + 1] * half + down
            addQuad(left0, left1, right1, right0, facing: Map3DPoint(0, -1, 0), color: colour)
        }
    }

    /// Decision 1463: a footbridge's deck along `line` (its top), with
    /// parapets (open), a roof on posts (covered) or a sill, glass and a
    /// roof (enclosed).
    fileprivate mutating func addFootbridge(_ line: [Map3DPoint], category: HKFootbridges.Category, width: Float) {
        typealias Builder = Map3DScene.Builder
        let concrete = Map3DElevatedLook.roadBridge.colour, half = width / 2
        let underside = Map3DColor.shaded(Map3DPalette.concrete, 0.72)
        addRibbon(along: line, width: width, depth: Builder.walkwayDeckDepth, top: Map3DPalette.paved, side: concrete,
                  topPaint: Builder.paving, sidePaint: Builder.concrete)
        addUnderside(line, width: width, drop: Builder.walkwayDeckDepth, colour: underside)
        let edge = half - Builder.walkwayParapetThickness / 2
        switch category {
        case .open, .covered:
            for offset in [-edge, edge] {
                addRibbon(along: line, width: Builder.walkwayParapetThickness, offset: offset, lift: Builder.walkwayParapet,
                          depth: Builder.walkwayParapet, top: Map3DPalette.concrete, side: concrete)
            }
        case .enclosed:
            for offset in [-edge, edge] {
                addRibbon(along: line, width: Builder.walkwayParapetThickness, offset: offset, lift: Builder.walkwaySill,
                          depth: Builder.walkwaySill, top: Map3DPalette.concrete, side: concrete)
                addRibbon(along: line, width: 0.08, offset: offset, lift: Builder.walkwayRoof, depth: Builder.walkwayRoof - Builder.walkwaySill,
                          top: Map3DPalette.paneSky, side: Map3DPalette.paneSky)
            }
        }
        guard category != .open else { return }
        // The roof, over the parapets' tops.
        let roofWidth = width + (category == .covered ? 0.5 : 0.3)
        addRibbon(along: line, width: roofWidth, lift: Builder.walkwayRoof, depth: Builder.walkwayRoofDepth, top: Map3DPalette.roof,
                  side: Map3DPalette.steel, topPaint: Builder.metal)
        addUnderside(line.map { $0 + Map3DPoint(0, Builder.walkwayRoof, 0) }, width: roofWidth, drop: Builder.walkwayRoofDepth,
                     colour: Map3DColor.shaded(Map3DPalette.roof, 0.7))
        guard category == .covered else { return }
        // The posts, each side, every so far along.
        var travelled: Float = 0, next = Builder.walkwayPostSpacing / 2
        let post: Float = 0.16, tall = Builder.walkwayRoof - Builder.walkwayRoofDepth
        for (a, b) in zip(line, line.dropFirst()) {
            let flat = Map3DPoint(b.x - a.x, 0, b.z - a.z), span = flat.length
            guard span > 0, let way = flat.normalized else { continue }
            let across = Map3DPoint(-way.z, 0, way.x)
            while next <= travelled + span {
                let p = a + (b - a) * ((next - travelled) / span)
                next += Builder.walkwayPostSpacing
                for offset in [-(half - 0.12), half - 0.12] {
                    addBox(base: p + across * offset, forward: way, length: post, width: post, height: tall,
                           top: Map3DPalette.steel, side: Map3DPalette.steel, capped: false)
                }
            }
            travelled += span
        }
    }

    /// Decision 1463: a landing from `foot` (on the street) up to `top`
    /// (the deck), going `way`: a flight of steps, an escalator, a ramp, or
    /// a lift's glass tower; a column under a flight's middle where it
    /// stands high, down to `middleGround`.
    fileprivate mutating func addLanding(_ kind: HKFootbridges.LandingKind, foot: Map3DPoint, top: Map3DPoint, way: Map3DPoint, middleGround: Float) {
        typealias Builder = Map3DScene.Builder
        let concrete = Map3DElevatedLook.roadBridge.colour
        if kind == .lift {
            let height = top.y - foot.y + Builder.walkwayRoof
            addBox(base: foot, forward: way, length: Builder.liftSide, width: Builder.liftSide, height: height,
                   top: Map3DPalette.roof, side: Map3DPalette.paneSky)
            return
        }
        let width = Builder.landingWidth, half = width / 2
        let across = Map3DPoint(-way.z, 0, way.x), slab: Float = 0.3
        let rise = top.y - foot.y
        if kind == .staircase {
            // A step every 0.3 m or so: a riser and a tread each.
            let steps = min(max(Int((rise / 0.3).rounded(.up)), 2), 48)
            for step in 0..<steps {
                let low = foot + (top - foot) * (Float(step) / Float(steps))
                let high = foot + (top - foot) * (Float(step + 1) / Float(steps))
                let riserTop = Map3DPoint(low.x, high.y, low.z)
                addQuad(low - across * half, low + across * half, riserTop + across * half, riserTop - across * half,
                        facing: way * -1, color: concrete, paint: Builder.concrete)
                addQuad(riserTop - across * half, riserTop + across * half, high + across * half, high - across * half,
                        facing: .up, color: Map3DPalette.paved, paint: Builder.paving)
            }
        } else {
            let surface = kind == .escalator ? Map3DPalette.dark : Map3DPalette.paved
            addQuad(foot - across * half, foot + across * half, top + across * half, top - across * half, facing: .up,
                    color: surface, paint: kind == .escalator ? nil : Builder.paving)
        }
        // The flight's underside and its two sides down to it.
        let down = Map3DPoint(0, -slab, 0)
        addQuad(foot - across * half + down, top - across * half + down, top + across * half + down, foot + across * half + down,
                facing: Map3DPoint(0, -1, 0), color: Map3DColor.shaded(concrete, 0.72))
        for sign: Float in [-1, 1] {
            let edge = across * (half * sign)
            addQuad(foot + edge + down, top + edge + down, top + edge, foot + edge, facing: across * sign,
                    color: Map3DColor.shaded(concrete, 0.82), paint: Builder.concrete)
        }
        // The balustrades: glass beside an escalator, concrete beside the rest.
        let rail = kind == .escalator ? Map3DPalette.paneSky : Map3DPalette.concrete
        for sign: Float in [-1, 1] {
            addRibbon(along: [foot, top], width: 0.1, offset: sign * (half - 0.05), lift: 1, depth: 1, top: rail, side: rail)
        }
        // A column under a high flight's middle.
        let middle = foot + (top - foot) * 0.5
        let under = middle.y - slab - (middleGround - Builder.slopeWallFoot)
        if rise > 2.5, under > 1 {
            addBox(base: Map3DPoint(middle.x, middleGround - Builder.slopeWallFoot, middle.z), forward: way, length: 0.5, width: 0.5, height: under,
                   top: Map3DPalette.concrete, side: concrete, capped: false)
        }
    }
}
