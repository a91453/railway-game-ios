import GameCore

// Decision 2579: what a landmark clears out of Hong Kong's man-made slopes
// (`slopes.dat`) and footbridges (`footbridges.dat`, decision 1463).
//
// The game lays a slope's faces on the drawn ground as if nothing had been
// built there, also where a landmark's terrace (decision 1987) has cut that
// ground away: there the face hangs in the air over the paving. And the survey
// has a campus' own deck as one of the city's footbridges: drawn again, its
// deck, roof and posts go through the landmark.
//
// A landmark names those faces and bridges by their numbers, each with its
// first corner in the file, so with another edition of the file, where that
// number is something else, nothing is cleared (`Map3DDecision2579LandmarksTests`
// holds the files' hashes). They are cleared only while the landmark stands;
// with none of them on the map every slope and bridge is drawn as before.

/// Decision 2579: what one landmark clears out of Hong Kong's slopes and
/// footbridges.
struct Map3DHongKongClearing: Sendable {
    /// One face of `slopes.dat` and what is cut out of it.
    struct Slope: Sendable {
        /// Its number in the file, from nought, and its first corner,
        /// decimetres on the HK1980 Grid.
        let face: Int
        let first: HKSlopes.Corner
        /// Convex, anticlockwise, metres east and north of the landmark's
        /// middle. They may overlap, and reach beyond the face.
        let rings: [[(x: Double, y: Double)]]
    }

    /// One bridge of `footbridges.dat`, left out with its landings.
    struct Bridge: Sendable {
        /// Its number in the file, from nought, and its first point.
        let number: Int
        let first: HKFootbridges.Vertex
    }

    var slopes: [Slope] = []
    var bridges: [Bridge] = []

    /// By the landmark's id.
    static let all: [String: Map3DHongKongClearing] = [
        Map3DHKOldMarinePoliceHQ.registration.id: Map3DHKOldMarinePoliceHQ.clearing,
        Map3DHKUniversityHall.registration.id: Map3DHKUniversityHall.clearing,
    ]
}

extension Map3DScene.Builder {
    /// Decision 2579: what the standing landmarks clear in this region.
    struct HongKongClearingState: Sendable {
        /// By the face's number: its first corner, and the rings in metres
        /// east and north of the scene's middle.
        var slopes: [Int: [(first: HKSlopes.Corner, rings: [[(x: Double, y: Double)]])]] = [:]
        /// By the bridge's number, its first point.
        var bridges: [Int: HKFootbridges.Vertex] = [:]

        /// What is cut out of face `number`.
        func rings(of number: Int, in slopes: HKSlopes) -> [[(x: Double, y: Double)]] {
            guard let cuts = self.slopes[number], let ring = slopes.faces[number].rings.first else { return [] }
            let first = slopes.corners[slopes.ringCorners[ring].lowerBound]
            return cuts.filter { $0.first == first }.flatMap(\.rings)
        }

        /// Whether bridge `number` is a landmark's own deck.
        func leavesOut(bridge number: Int, of data: HKFootbridges) -> Bool {
            guard let first = bridges[number], let line = data.bridges[number].lines.first else { return false }
            return data.vertices[data.lineVertices[line].lowerBound] == first
        }
    }

    /// Decision 2579: plans what the landmarks that reach the region clear
    /// out of Hong Kong's slopes and footbridges, after their terraces: whole
    /// whatever the region, so blocks built apart clear the same.
    mutating func planHongKongClearings(_ snapshot: RailwaySnapshot, frame: RealWorldFrame?) {
        guard let frame else { return }
        for landmark in Map3DLandmarkRegistry.landmarks {
            guard landmark.map == OverseasMap.hongKong.packFolder, let clearing = Map3DHongKongClearing.all[landmark.id] else { continue }
            let place = frame.worldPosition(ofLandmark: landmark.id, latitude: landmark.latitude, longitude: landmark.longitude)
            // Its bridge's lines and its slopes' faces reach no farther than this.
            let bounds = world.bounds, reach = Double(Map3DPoint(landmark.size.x, landmark.size.y, 0).length + 100) * Self.metre
            guard place.x >= 0, place.y >= 0, place.x < Double(bounds.width), place.y < Double(bounds.height),
                  place.x > region.minX - reach, place.x < region.maxX + reach, place.y > region.minY - reach, place.y < region.maxY + reach
            else { continue }
            let centre = point(x: place.x, y: place.y, height: 0)
            guard state.terraces.stands[landmark.id] ?? isClearOfTrack(landmark, centre: centre, snapshot: snapshot) else { continue }
            for slope in clearing.slopes {
                let rings = slope.rings.map { ring in ring.map { (x: Double(centre.x) + $0.x, y: Double(-centre.z) + $0.y) } }
                state.hongKongClearings.slopes[slope.face, default: []].append((slope.first, rings))
            }
            for bridge in clearing.bridges { state.hongKongClearings.bridges[bridge.number] = bridge.first }
        }
    }

    /// Decision 2579: a slope's triangle (`corners`, scene metres, over the
    /// ground) with `rings` cut out of it, into `batch`; gives the walls that
    /// close its cut edges down to the ground, each facing into the cut, and
    /// `nil` where nothing of the triangle is left.
    mutating func addClearedSlope(_ corners: [Map3DPoint], rings: [[(x: Double, y: Double)]],
                                  to batch: inout (anchor: Map3DPoint, points: [Map3DPoint], normals: [Map3DPoint], triangles: [Int])) -> [[Map3DPoint]]? {
        let whole = corners.map { Map3DSlopeCut.Corner(x: Double($0.x), y: Double(-$0.z), z: Double($0.y)) }
        let pieces = Map3DSlopeCut.cut(whole, by: rings)
        guard !pieces.isEmpty else { return nil }
        var walls: [[Map3DPoint]] = []
        for piece in pieces {
            let start = batch.points.count
            for corner in piece {
                let x = Float(corner.x), z = Float(-corner.y)
                batch.points.append(Map3DPoint(x, Float(corner.z), z))
                batch.normals.append(groundNormal(x: x, z: z))
            }
            for index in 1..<(piece.count - 1) { batch.triangles += [start, start + index, start + index + 1] }
            for rim in Map3DSlopeCut.rims(piece, on: rings) {
                let tops = [rim.from, rim.to].map { Map3DPoint(Float($0.x), Float($0.z), Float(-$0.y)) }
                let feet = tops.map { Map3DPoint($0.x, min($0.y, drawnGround(x: $0.x, z: $0.z) - Self.slopeWallFoot), $0.z) }
                let into = Map3DPoint(Float(rim.into.x), 0, Float(-rim.into.y))
                let isTurned = (feet[1] - feet[0]).cross(tops[0] - feet[0]).dot(into) >= 0
                walls.append(isTurned ? [feet[0], feet[1], tops[1], tops[0]] : [feet[0], tops[0], tops[1], feet[1]])
            }
        }
        return walls
    }
}

/// Decision 2579: convex rings taken out of a slope's triangle. No triangle is
/// dropped or kept by its middle: each is split along the rings' sides, and the
/// new corners take their height from the triangle's own plane.
enum Map3DSlopeCut {
    /// Metres east, north and up in the scene.
    struct Corner: Sendable {
        var x: Double, y: Double, z: Double
    }

    /// Pieces smaller than this (square metres) are numbers' crumbs.
    static let least = 1e-6
    /// Edges shorter than this (metres) get no wall.
    static let shortest = 1e-4

    /// The part of a convex piece left (`side` 1) or right (-1) of the line from `a` to `b`.
    static func half(_ piece: [Corner], _ a: (x: Double, y: Double), _ b: (x: Double, y: Double), side: Double) -> [Corner] {
        let away = piece.map { ((b.x - a.x) * ($0.y - a.y) - (b.y - a.y) * ($0.x - a.x)) * side }
        var out: [Corner] = []
        for i in piece.indices {
            let j = (i + 1) % piece.count, p = piece[i], q = piece[j]
            if away[i] >= 0 { out.append(p) }
            if (away[i] >= 0) != (away[j] >= 0) {
                let t = away[i] / (away[i] - away[j])
                out.append(Corner(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t, z: p.z + (q.z - p.z) * t))
            }
        }
        return out
    }

    static func area(_ piece: [Corner]) -> Double {
        guard let first = piece.first else { return 0 }
        var twice = 0.0
        for i in piece.indices {
            let p = piece[i], q = piece[(i + 1) % piece.count]
            twice += (p.x - first.x) * (q.y - first.y) - (q.x - first.x) * (p.y - first.y)
        }
        return abs(twice) / 2
    }

    /// What is left of a triangle outside the rings: convex pieces in its own
    /// plane.
    static func cut(_ triangle: [Corner], by rings: [[(x: Double, y: Double)]]) -> [[Corner]] {
        var left = [triangle]
        for ring in rings {
            var next: [[Corner]] = []
            for whole in left {
                var inner = whole, outer: [[Corner]] = []
                for i in ring.indices {
                    let a = ring[i], b = ring[(i + 1) % ring.count]
                    let out = half(inner, a, b, side: -1)
                    if out.count >= 3, area(out) > least { outer.append(out) }
                    inner = half(inner, a, b, side: 1)
                    if inner.count < 3 || area(inner) <= least {
                        inner = []
                        break
                    }
                }
                // Nothing of it inside: left in one piece.
                if inner.isEmpty { next.append(whole) } else { next += outer }
            }
            left = next
        }
        return left
    }

    /// The parts of a piece's edges that lie on a ring, each in the piece's own
    /// order and with the way into the cut. An edge may run on past a ring's
    /// corner, where the cut ends and the face does not: what it shares with the
    /// ring's side is taken, never all or nothing.
    static func rims(_ piece: [Corner], on rings: [[(x: Double, y: Double)]]) -> [(from: Corner, to: Corner, into: (x: Double, y: Double))] {
        var out: [(from: Corner, to: Corner, into: (x: Double, y: Double))] = []
        for i in piece.indices {
            let p = piece[i], q = piece[(i + 1) % piece.count], run = (x: q.x - p.x, y: q.y - p.y)
            let square = run.x * run.x + run.y * run.y, length = square.squareRoot()
            guard length >= shortest else { continue }
            var shared: [(start: Double, end: Double, into: (x: Double, y: Double))] = []  // As shares of the edge, from `p`.
            for ring in rings {
                for k in ring.indices {
                    let u = ring[k], v = ring[(k + 1) % ring.count]
                    let side = ((v.x - u.x) * (v.x - u.x) + (v.y - u.y) * (v.y - u.y)).squareRoot()
                    let into = (x: (u.y - v.y) / side, y: (v.x - u.x) / side)
                    let offP = (p.x - u.x) * into.x + (p.y - u.y) * into.y, offQ = (q.x - u.x) * into.x + (q.y - u.y) * into.y
                    guard abs(offP) < 1e-6, abs(offQ) < 1e-6 else { continue }
                    let atU = ((u.x - p.x) * run.x + (u.y - p.y) * run.y) / square, atV = ((v.x - p.x) * run.x + (v.y - p.y) * run.y) / square
                    shared.append((max(min(atU, atV), 0), min(max(atU, atV), 1), into))
                }
            }
            shared.sort { $0.start < $1.start }
            // No stretch is walled twice where two rings share a line.
            var done = 0.0
            for part in shared {
                let start = max(part.start, done)
                guard (part.end - start) * length >= shortest else { continue }
                out.append((between(p, q, start), between(p, q, part.end), part.into))
                done = part.end
            }
        }
        return out
    }

    /// The point at a share of the way from `p` to `q`; the ends themselves are
    /// kept to the last digit.
    private static func between(_ p: Corner, _ q: Corner, _ share: Double) -> Corner {
        if share <= 0 { return p }
        if share >= 1 { return q }
        return Corner(x: p.x + (q.x - p.x) * share, y: p.y + (q.y - p.y) * share, z: p.z + (q.z - p.z) * share)
    }
}
