import GameCore

// SHALUN-ONE-ISLAND (2026-11-19, the owner on 140: 「濱海沙崙實際好像只有
// 一島」, and the choice 「照真實共用一座島」): the real Blue Coast Line's
// trains run from Hongshulin over the Green Mountain Line's track and leave
// it just west of Binhai Shalun, whose one island platform the two lines
// share. Bought after the Green Mountain Line (as the two are sold together,
// decision 862), the Blue Coast Line was laid from Binhai Shalun with an end
// of its own there, four platform tracks 10 m beside the Green Mountain
// Line's island, and its trains turned back there.
//
// Now it is laid from the far ends of the Green Mountain Line's platform
// tracks at Binhai Shalun, and its trains run the whole real timetable from
// Hongshulin, calling at the Green Mountain Line's platforms: Binhai Shalun
// has the one island. GRADE-CROSSING-SHALUN (decision 885, later): as the
// real ones, its trains toward Fisherman's Wharf stop on the island's north
// face and run straight on west, over the Green Mountain Line's track to
// Hongshulin where it turns north, on the flat (a diamond, decision 887's
// way, GameCore's since decisions 26 and 29); those coming back come in on
// its second track to the south face. Before, the game had no way to lay
// the diamond: both ways took the south face, the trains toward the wharf
// crossed to it over a crossover east of the station, and there they
// waited for the Green Mountain Line's trains toward Hongshulin
// (SHALUN-WAIT). Its trains stand overnight two at Hongshulin and the rest
// on its own track (``overnightOnOwnTrack(_:stops:tracks:elsewhere:)``).
// Where it cannot join the track so, it is laid as before it joined
// (its own end beside the island).
//
// Neither reference lays a bought line onto another's track: native.

extension RealLineAcquisition {
    /// SHALUN-ONE-ISLAND: how far the track of a line leaving another's
    /// runs on along that track's way before it turns onto its own
    /// drawing.
    static let joinLead = 30 * metre
}

extension RealLineLaying {
    /// Decision 1255 (KUMAMOTO-TRAM-THROUGH): Kumamoto's Line B, laid
    /// from Karashimacho onto Line A's track (``RealBranchLine/leavesToTheRight``),
    /// shares Line A's street some 190 m west of the station before it
    /// leaves it north: its first track leaves Line A's near track this far
    /// along its drawing,
    static let throughNear = 120 * RealLineAcquisition.metre
    /// its second Line A's far track this far along, crossing the near
    /// track on a diamond,
    static let throughAcross = 180 * RealLineAcquisition.metre
    /// its first track running this far off the drawing beside Line A's,
    static let throughOffset = 10 * RealLineAcquisition.metre
    /// easing out over this much,
    static let throughEase = 45 * RealLineAcquisition.metre
    /// the whole way off as far as this along (where Line A has turned
    /// away south),
    static let throughShared = 211 * RealLineAcquisition.metre
    /// and back on its drawing this far along.
    static let throughBack = 280 * RealLineAcquisition.metre

    /// Decision 1255 (KUMAMOTO-TRAM-THROUGH): where on the company's track
    /// `theirs` a line leaving it to the right leaves it, past the
    /// station whose platform tracks end at `near` (the one its drawing
    /// runs on from, `traced`, which starts there) and `across`: its first
    /// track's turnout on the near track ``throughNear`` along the
    /// drawing, its second's on the far track ``throughAcross`` along,
    /// and the first track's way (`path`, on to `end`): along the
    /// drawing, easing out ``throughOffset`` to the side it leaves to over
    /// ``throughEase``, back in to the drawing by ``throughBack`` once the
    /// other line has turned away. `crossed`: the near track's edges, which
    /// the second track crosses. `nil` where a turnout falls within a
    /// junction's reach of a node, or not on the company's track.
    static func throughSplit(
        traced: WorldPath, near: WorldCoordinate, across: WorldCoordinate, theirs: Set<TrackEdgeID>, end: [WorldVector], in world: GameWorld
    ) -> (path: WorldPath, first: (at: WorldCoordinate, way: WorldVector), second: (at: WorldCoordinate, way: WorldVector), crossed: Set<TrackEdgeID>)? {
        let m = RealLineAcquisition.metre
        let s0 = throughNear, s1 = throughAcross, off = throughOffset, ease = throughEase, shared = throughShared, back = throughBack
        guard traced.length > back + 60 * m else { return nil }
        let start = WorldVector(near.plan)
        // The side it leaves to: away from the far track.
        let side: Double = traced.tangent(at: 0).normal.dot(WorldVector(across.plan) - start) > 0 ? -1 : 1
        guard let first = onTrack(nearest: traced.point(at: s0), among: theirs, in: world),
              let second = onTrack(nearest: traced.point(at: s1) - traced.tangent(at: s1).normal * (side * HighSpeedDemo.trackOffset), among: theirs, in: world),
              first.edge != second.edge
        else { return nil }
        // The near track's edges: those within the stretch whose middle
        // lies on the drawing.
        let nearEdges = Set(theirs.filter { id in
            guard let geometry = world.trackGeometry(of: id), let middle = geometry.points.dropFirst(geometry.points.count / 2).first else { return false }
            let point = WorldVector(middle.plan)
            return (point - start).length < back + 60 * m && traced.nearest(point).away < 1.5 * m
        })
        guard nearEdges.contains(first.edge), !nearEdges.contains(second.edge) else { return nil }
        let out = stride(from: s0 + 12 * m, through: back, by: 10 * m).map { distance -> WorldVector in
            let share = distance < s0 + ease ? (distance - s0) / ease : distance <= shared ? 1 : max(0, (back - distance) / (back - shared))
            return traced.point(at: distance) + traced.tangent(at: distance).normal * (side * off * share)
        }
        let path = WorldPath([WorldVector(first.at.plan)] + out + zip(traced.points, traced.distances).filter { $0.1 > back }.map(\.0) + end)
        return (path, (first.at, first.way), (second.at, second.way), nearEdges)
    }

    /// Decision 2386: where on the company's track `theirs` a line drawn on
    /// it past the station it leaves (Kansai's two airport lines, some 300 m
    /// past Hineno and 530 m past Izumisano) leaves it to the right: where the
    /// two drawings part, clear of the crossovers its trains turn back over,
    /// not at a set distance as ``throughSplit(traced:near:across:theirs:end:in:)``.
    /// Its first track runs straight on along its drawing (`traced`, from the
    /// platforms' end `near`) as the near track turns away from under it; its
    /// second from the far track beside, over the near one on a diamond
    /// (`crossing`: how far along the way, and the height there). `nil` where
    /// the two do not part so or a turnout does not fit.
    static func partingSplit(
        traced: WorldPath, near: WorldCoordinate, across: WorldCoordinate, theirs: Set<TrackEdgeID>, end: [WorldVector], in world: GameWorld
    ) -> (path: WorldPath, first: (at: WorldCoordinate, way: WorldVector), second: (at: WorldCoordinate, way: WorldVector), crossed: Set<TrackEdgeID>, crossing: (along: Double, z: Int64))? {
        let m = RealLineAcquisition.metre, start = WorldVector(near.plan)
        let side: Double = traced.tangent(at: 0).normal.dot(WorldVector(across.plan) - start) > 0 ? -1 : 1
        let reach = min(partingReach, traced.length - 200 * m)
        guard reach > 0 else { return nil }
        // The tracks the drawing lies on: edges long enough to be the way on
        // past the station, not a crossover.
        let tracks = theirs.sorted().compactMap { id -> (id: TrackEdgeID, path: WorldPath)? in
            guard let geometry = world.trackGeometry(of: id) else { return nil }
            let path = WorldPath(geometry.points.map { WorldVector($0.plan) })
            return path.nearest(start).away < reach + path.length ? (id, path) : nil
        }
        func away(_ distance: Double) -> Double {
            let point = traced.point(at: distance)
            return tracks.map { $0.path.nearest(point).away }.min() ?? .infinity
        }
        let step = 5 * m
        guard let parts = Array(stride(from: 0, through: reach, by: step)).last(where: { away($0) < partingApart }), parts < reach - step else { return nil }
        // The first's turnout, there or the nearest before it that fits.
        var first: (at: WorldCoordinate, way: WorldVector, edge: TrackEdgeID)?, firstAlong = 0.0
        for back in stride(from: 0.0, through: min(partingTries, parts), by: step) where first == nil {
            first = onTrack(nearest: traced.point(at: parts - back), among: theirs, orLeft: true, in: world)
            firstAlong = parts - back
        }
        guard let first else { return nil }
        // The track across, and the near one's edges from the turnout on.
        func lies(_ track: WorldPath, _ offset: Double) -> Bool {
            [0.0, 0.25, 0.5, 0.75, 1].contains { share in
                let point = track.point(at: track.length * share), on = traced.nearest(point)
                guard on.along > firstAlong - track.length, on.along > 0, on.along < parts + partingApart else { return false }
                return abs((point - traced.point(at: on.along)).dot(traced.tangent(at: on.along).normal) + side * offset) < 1.5 * m
            }
        }
        let nearEdges = Set(tracks.filter { lies($0.path, 0) }.map(\.id)).union([first.edge])
        let farEdges = Set(tracks.filter { !nearEdges.contains($0.id) && lies($0.path, HighSpeedDemo.trackOffset) }.map(\.id))
        // The second's turnout, the nearest to the first's from which it
        // crosses the near track no flatter than a diamond may be laid.
        for on in stride(from: 0, through: partingTries, by: step) {
            let along = parts + on, point = traced.point(at: along)
            let nearest = tracks.filter { farEdges.contains($0.id) }.map { track in track.path.point(at: track.path.nearest(point).along) }
                .min { ($0 - point).length < ($1 - point).length }
            guard let nearest, let second = onTrack(nearest: nearest, among: farEdges, orLeft: true, in: world) else { continue }
            let way = second.way.dot(traced.tangent(at: along)) > 0 ? second.way : second.way.reversed
            for ahead in stride(from: 30 * m, through: 75 * m, by: step) {
                let onto = traced.point(at: along + ahead) - traced.tangent(at: along + ahead).normal * (side * HighSpeedDemo.trackOffset)
                let reach = (onto - WorldVector(second.at.plan)).length / 3
                let curve = TrackCurve.cubic((WorldVector(second.at.plan) + way * reach).plan, (onto - traced.tangent(at: along + ahead) * reach).plan)
                guard let geometry = TrackGeometry(from: second.at, to: onto.coordinate(z: second.at.z), curve: curve) else { continue }
                let drawn = WorldPath(geometry.points.map { WorldVector($0.plan) })
                guard let crossing = nearEdges.sorted().lazy.compactMap({ flatCrossing(of: drawn, with: $0, orLeft: true, in: world) }).first,
                      crossing.along > RealWorldDemo.shortestEdge / 2, crossing.along < drawn.length - 5 * m else { continue }
                var points = [WorldVector(first.at.plan)]
                for (point, at) in zip(traced.points, traced.distances) where at > firstAlong + 12 * m { points.append(point) }
                let path = WorldPath(points + end)
                return (path, (first.at, first.way), (second.at, second.way), nearEdges, (path.nearest(WorldVector(crossing.at.plan)).along, crossing.at.z))
            }
        }
        return nil
    }

    /// Decision 2386: how far past the station the two drawings are followed,
    /// how far apart they have parted, and how far short of it a turnout may
    /// be laid.
    static let partingReach = 1_200 * RealLineAcquisition.metre
    static let partingApart = 0.75 * RealLineAcquisition.metre
    static let partingTries = 100 * RealLineAcquisition.metre

    /// Decision 1255: the point of the company's track `among` nearest
    /// `point`, at the track's height, the way the track runs there (as
    /// its edge is drawn), and its edge; `nil` within a junction's reach
    /// of either of the edge's ends, or more than 3 m off.
    /// Decision 1297: iterate edges in `TrackEdgeID` order so exact
    /// distance ties are deterministic.
    /// Decision 2386: with `orLeft`, at the plain node standing there (joining
    /// two edges, within a metre): where the line's own turnout was, its
    /// purchase taken back and made again.
    static func onTrack(
        nearest point: WorldVector, among edges: Set<TrackEdgeID>, orLeft: Bool = false, in world: GameWorld
    ) -> (at: WorldCoordinate, way: WorldVector, edge: TrackEdgeID)? {
        var best: (distance: Double, at: WorldCoordinate, way: WorldVector, edge: TrackEdgeID, chainage: Int64, length: Int64)?
        for id in edges.sorted() {
            guard let geometry = world.trackGeometry(of: id) else { continue }
            var chainage: Int64 = -32
            while chainage + 32 <= geometry.length {
                chainage += 32
                let location = geometry.location(at: chainage)
                let distance = (WorldVector(location.position.plan) - point).length
                if distance < best?.distance ?? .infinity {
                    let way = WorldVector(x: Double(location.direction.dx), y: Double(location.direction.dy)).unit
                    best = (distance, location.position, way, id, chainage, geometry.length)
                }
            }
        }
        if orLeft, let best, best.distance <= 3 * RealLineAcquisition.metre, let edge = world.network.edge(best.edge) {
            for (end, id) in [(Int64(0), edge.from), (best.length, edge.to)] where abs(best.chainage - end) < GameWorld.minimumSplitPiece {
                guard let node = world.network.node(id), node.ends.count == 2,
                      (WorldVector(node.position.plan) - WorldVector(best.at.plan)).length <= RealLineAcquisition.metre else { continue }
                return (node.position, best.way, best.edge)
            }
        }
        guard let best, best.distance <= 3 * RealLineAcquisition.metre,
              best.chainage >= GameWorld.minimumSplitPiece, best.length - best.chainage >= GameWorld.minimumSplitPiece else { return nil }
        return (best.at, best.way, best.edge)
    }

    /// Decision 1255 (KUMAMOTO-TRAM-THROUGH): the second track `piece` of
    /// a line leaving the other's track to the right, laid from `start`
    /// (its turnout on the other line's far track, ``throughSplit``):
    /// from there over one of the other line's edges `crossed` (its near
    /// track), on a diamond, onto the piece at the first point of it 20
    /// to 80 m on that it reaches so at a crossing a diamond may be laid
    /// at, then on as the piece runs, its tangent kept there. `kept`: the
    /// index of the first of the piece's nodes the new piece keeps, which
    /// it has as its fourth (after `start`, the crossing and the point it
    /// meets the piece at). `nil` where none is reached so.
    static func crossingFromAcross(
        _ piece: RealLineAcquisition.Piece, from start: (at: WorldCoordinate, way: WorldVector), over crossed: Set<TrackEdgeID>, in world: GameWorld
    ) -> (piece: RealLineAcquisition.Piece, kept: Int)? {
        let from = WorldVector(start.at.plan), m = RealLineAcquisition.metre
        func bezier(_ p: [WorldVector], _ t: Double) -> WorldVector {
            let u = 1 - t
            return p[0] * (u * u * u) + p[1] * (3 * u * u * t) + p[2] * (3 * u * t * t) + p[3] * (t * t * t)
        }
        for edge in piece.nodes.indices.dropLast() where edge < piece.curves.count {
            let a = WorldVector(piece.nodes[edge].plan), b = WorldVector(piece.nodes[edge + 1].plan)
            let controls: [WorldVector]
            switch piece.curves[edge] {
            case .cubic(let c1, let c2): controls = [a, WorldVector(c1), WorldVector(c2), b]
            case .straight: controls = [a, a + (b - a) * (1.0 / 3), a + (b - a) * (2.0 / 3), b]
            }
            for step in 1..<40 {
                let t = Double(step) / 40
                let onto = bezier(controls, t)
                let ahead = (onto - from).length
                guard ahead >= 20 * m, ahead <= 80 * m else { continue }
                let tangent = (bezier(controls, min(1, t + 0.001)) - bezier(controls, max(0, t - 0.001))).unit
                let way = (onto - from).dot(start.way) > 0 ? start.way : start.way.reversed
                guard tangent.dot(way) > 0 else { continue }
                let reach = ahead / 3
                let p = [from, from + way * reach, onto - tangent * reach, onto]
                let z = piece.nodes[edge].z + Int64(Double(piece.nodes[edge + 1].z - piece.nodes[edge].z) * t)
                let ontoAt = WorldCoordinate(x: Int64(onto.x.rounded()), y: Int64(onto.y.rounded()), z: z)
                guard let geometry = TrackGeometry(from: start.at, to: ontoAt, curve: .cubic(p[1].plan, p[2].plan)) else { continue }
                let drawn = WorldPath(geometry.points.map { WorldVector($0.plan) })
                var found: (along: Double, at: WorldCoordinate)?
                for id in crossed.sorted() {
                    if let crossing = flatCrossing(of: drawn, with: id, in: world), crossing.along > 2 * m, crossing.along < drawn.length - 2 * m {
                        found = crossing
                        break
                    }
                }
                guard let found else { continue }
                // Split each curve where the new piece meets it.
                func split(_ q: [WorldVector], _ s: Double) -> (left: [WorldVector], right: [WorldVector]) {
                    func lerp(_ x: WorldVector, _ y: WorldVector) -> WorldVector { x + (y - x) * s }
                    let a1 = lerp(q[0], q[1]), b1 = lerp(q[1], q[2]), c1 = lerp(q[2], q[3])
                    let a2 = lerp(a1, b1), b2 = lerp(b1, c1), mid = lerp(a2, b2)
                    return ([q[0], a1, a2, mid], [mid, b2, c1, q[3]])
                }
                // The Bézier parameter at the crossing (its arc length's
                // share is not it): the nearest of fine samples, so the two
                // halves meet there with one tangent, as a diamond's legs do.
                let target = WorldVector(found.at.plan)
                var s = 0.5, best = Double.infinity
                for k in 0...4000 {
                    let u = Double(k) / 4000
                    let d = (bezier(p, u) - target).length
                    if d < best { best = d; s = u }
                }
                let over = split(p, s), rest = split(controls, t)
                // Both halves' handles on one line through the crossing as
                // laid (on the crossed track, a few decimetres off the
                // curve): a kink there over 1 in 16 and no train may run
                // on across it (``TrackNodeEnd/exits``).
                var cross = found.at
                if let under = Self.edge(under: found.at, in: world), let crossedGeometry = world.trackGeometry(of: under.edge) {
                    let point = crossedGeometry.location(at: under.distance).position
                    cross = WorldCoordinate(x: point.x, y: point.y, z: found.at.z)
                }
                let x = WorldVector(cross.plan)
                let through = (over.right[1] - over.left[2]).unit
                let inHandle = x - through * (over.left[3] - over.left[2]).length
                let outHandle = x + through * (over.right[1] - over.right[0]).length
                let curves: [TrackCurve] = [
                    .cubic(over.left[1].plan, inHandle.plan), .cubic(outHandle.plan, over.right[2].plan),
                    .cubic(rest.right[1].plan, rest.right[2].plan),
                ]
                let surveyed = NetworkBuilding.groundCover(of: geometry)
                let base = piece.distances.first ?? 0
                let at = WorldVector(found.at.plan)
                var laid = RealLineAcquisition.Piece(
                    nodes: [start.at, cross, ontoAt] + piece.nodes[(edge + 1)...], start: nil, end: piece.end,
                    curves: curves + piece.curves[(edge + 1)...],
                    distances: [base, base + (at - from).length, base + drawn.length] + piece.distances[(edge + 1)...],
                    structure: piece.structure, together: piece.together,
                    ground: [start.at.plan, cross.plan, ontoAt.plan] + surveyed + piece.ground
                )
                laid.crossings = [0, 1]
                laid.structures = piece.structures.map { [$0[edge], $0[edge], $0[edge]] + $0[(edge + 1)...] }
                laid.mountain = piece.mountain
                return (laid, edge + 1)
            }
        }
        return nil
    }

    /// SHALUN-ONE-ISLAND: where a line leaves the company's station
    /// nearest `point` toward `next`: the far end of one of its platform
    /// tracks there, the one on the side the line leaves toward from the
    /// way that track runs on (GRADE-CROSSING-SHALUN: and `across`, the
    /// far end of the one across the station, with the edges each runs on
    /// along), so the line's second track crosses none of the
    /// station's others. Its station, the node, and the way the track runs
    /// out of the station there. `nil` where the station has no two
    /// platform tracks running on toward `next` from a plain node each.
    static func leavingNode(
        at point: WorldVector, toward next: WorldVector, in world: GameWorld
    ) -> (station: StationID, node: WorldCoordinate, way: WorldVector, across: (node: WorldCoordinate, way: WorldVector, onward: TrackEdgeID), onward: TrackEdgeID)? {
        guard let station = world.stations
            .filter({ !$0.isDepot && (WorldVector($0.location) - point).length <= RealLineAcquisition.junctionReach })
            .min(by: { (WorldVector($0.location) - point).length < (WorldVector($1.location) - point).length })
        else { return nil }
        let centre = WorldVector(station.location)
        var candidates: [(node: WorldCoordinate, way: WorldVector, onward: WorldVector, edge: TrackEdgeID)] = []
        for platform in world.network.platforms(of: station.id) {
            guard let edge = world.network.edge(platform.edge), let geometry = world.trackGeometry(of: platform.edge) else { continue }
            for atEnd in [true, false] {
                let id = atEnd ? edge.to : edge.from
                guard let node = world.network.node(id) else { continue }
                let direction = geometry.location(at: atEnd ? geometry.length : 0).direction
                let along = WorldVector(x: Double(direction.dx), y: Double(direction.dy)).unit
                let way = atEnd ? along : along.reversed
                let position = WorldVector(node.position.plan)
                guard way.dot(next - position) > 0 else { continue }
                let others = world.network.edges.filter { $0.id != edge.id && ($0.from == id || $0.to == id) }
                guard others.count == 1, let other = others.first,
                      let far = world.network.node(other.from == id ? other.to : other.from) else { continue }
                candidates.append((node.position, way, (WorldVector(far.position.plan) - position).unit, other.id))
            }
        }
        guard candidates.count > 1 else { return nil }
        let zero = WorldVector(x: 0, y: 0)
        let way = candidates.reduce(zero) { $0 + $1.way }.unit, onward = candidates.reduce(zero) { $0 + $1.onward }.unit
        let lateral = way.normal
        // Positive where the line leaves to the lateral's side of the way
        // the station's track runs on.
        let leaves = ((next - centre).unit - onward).dot(lateral)
        let side = { (candidate: (node: WorldCoordinate, way: WorldVector, onward: WorldVector, edge: TrackEdgeID)) in
            (WorldVector(candidate.node.plan) - centre).dot(lateral) * leaves
        }
        guard leaves != 0, let best = candidates.max(by: { side($0) < side($1) }),
              let far = candidates.min(by: { side($0) < side($1) }), far.node != best.node else { return nil }
        return (station.id, best.node, best.way, (far.node, far.way, far.edge), best.edge)
    }

    /// SHALUN-ONE-ISLAND: where the trains of a line laid only from where
    /// it leaves the other line's track stand overnight, by its stops'
    /// names (`stops`, the stretch laid): as many as the whole line's
    /// real timetable (`full`) leaves anywhere but the `elsewhere` standing at
    /// the other line's platforms, at its far end while its
    /// tracks there have room, then one at each station before it.
    static func overnightOnOwnTrack(_ full: RealLineRuns, stops: [String], tracks: [String: Int], elsewhere: Int = 0) -> [String: Int] {
        var left = full.overnight.values.reduce(0, +) - elsewhere
        guard let last = stops.last else { return [:] }
        var standing: [String: Int] = [:]
        let atEnd = min(left, tracks[last] ?? 1)
        standing[last] = atEnd
        left -= atEnd
        for name in stops.dropFirst().dropLast().reversed() where left > 0 {
            standing[name] = 1
            left -= 1
        }
        return standing.filter { $0.value > 0 }
    }
}

extension RealLineLaying {
    /// SHALUN-ONE-ISLAND: the platforms a line on the track of the line
    /// it joins (``RealLineAcquisition/Joining``) takes at that line's
    /// stations, by the line's stops (`stations`, the first line's own
    /// order; its route runs them the other way round): at the station
    /// it leaves the track past, the platform track it leaves, both ways;
    /// at those before it, the platforms the other line's trains take
    /// between the same two stations.
    static func routesOnTrack(of joins: RealLineAcquisition.Joining, stations: [StationID], keepingRight: Bool = true, in world: GameWorld) throws(GameError) -> [LineRoutePreference] {
        // SANYO-HAKATA-SHARED (decision 1032): at its first stop, the
        // other line's platforms it takes there, both ways (its trains
        // turn back on them).
        if joins.stop == 0 {
            guard let first = stations.first, stations.count > 1,
                  let other = world.acquisition(of: joins.line)?.line else { throw .invalidTrackGeometry }
            var platforms = platformsAtJoinedEnd(station: first, line: other, in: world)
            let end = stations.count - 1
            // Leaving it, the way keeping left where its own two tracks
            // start: the second a few metres longer on a curve, the
            // shortest way (``GameWorld/preferredPath(from:preference:length:)``
            // without a walk) took the trains of both ways along the
            // first, head on. With the walk named, a train joins it on
            // the lead (decision 228), and the plan's way under block
            // sections keeps left too.
            // Decision 1279: from the end its second track starts on, where
            // both of that line's tracks run on past its station.
            var leaving = leavingWalk(from: joins.inbound ?? joins.at, off: joins.line, to: stations[1], leg: (end, end - 1), in: world)
            // Decision 2386: Kansai's airport lines turn back on the loops
            // beside the platform that walk begins on. A walk holds only
            // for a train on it, and theirs went out along the track of
            // the trains coming in, head on: only the platform it leads to
            // is named. The outer loop first: its turnout is the farther
            // out, so a train to or from it takes less of the main line.
            if let walk = leaving, RealBranchLine.partingLines.contains(where: { $0.host == joins.line }),
               !platforms.contains(where: { $0.edge == walk.tracks.first?.edge }) {
                leaving = LineRoutePreference(from: walk.from, to: walk.to, platform: walk.platform)
                platforms.reverse()
            }
            guard let platform = platforms.first else { throw .invalidTrackGeometry }
            var routes = [LineRoutePreference(from: end - 1, to: end, platform: platform, alternates: Array(platforms.dropFirst()))]
            if let leaving { routes.append(leaving) }
            return routes
        }
        func platform(at node: WorldCoordinate) -> TrackPlatform? {
            world.network.platforms(of: stations[joins.stop]).first { platform in
                world.network.edge(platform.edge).map { edge in
                    [edge.from, edge.to].contains { world.network.node($0)?.position == node }
                } ?? false
            }
        }
        guard stations.indices.contains(joins.stop),
              let other = world.acquisition(of: joins.line)?.line.flatMap({ world.line(id: $0) }),
              let first = platform(at: joins.at), let second = joins.inbound.map(platform(at:)) ?? first
        else { throw .invalidTrackGeometry }
        let lineStops = Array(stations.reversed())
        let leaving = lineStops.count - 1 - joins.stop
        // GRADE-CROSSING-SHALUN / decision 1067: coming back from its
        // terminal's side (`leaving - 1`), on the second track (`inbound`,
        // near) when keeping right, or on the first (`at`, across) when
        // keeping left; toward its terminal (`leaving + 1`), the other.
        var routes = [leaving - 1, leaving + 1].filter { lineStops.indices.contains($0) }.map {
            LineRoutePreference(from: $0, to: leaving, platform: ($0 < leaving) == keepingRight ? second : first)
        }
        let before = Set(stations.prefix(joins.stop))
        for route in other.routePreferences where other.stops.indices.contains(route.from) && other.stops.indices.contains(route.to) {
            let to = other.stops[route.to]
            guard before.contains(to), let i = lineStops.firstIndex(of: other.stops[route.from]), let j = lineStops.firstIndex(of: to), abs(i - j) == 1
            else { continue }
            if joins.line == "hanshin:HS", j == lineStops.count - 1 {
                let turnbacks = amagasakiTurnbacks(in: world, at: to)
                guard let first = turnbacks.first else { throw .invalidTrackGeometry }
                routes.append(LineRoutePreference(from: i, to: j, platform: first, alternates: Array(turnbacks.dropFirst())))
                continue
            }
            // Decision 1307: with its lane (decision 1304): a leg with a
            // lane's preference beside its leg of none would otherwise be
            // two of no lane, which the line refuses.
            routes.append(LineRoutePreference(from: i, to: j, tracks: route.tracks, platform: route.platform, alternates: route.alternates, lane: route.lane))
        }
        return routes
    }

    /// Decision 2386: whether a track may not be cut only because a line's leg
    /// names the way over it.
    static func isOnANamedWalk(_ error: GameError) -> Bool {
        if case .trackEdgeInLineRoute = error { true } else { false }
    }

    /// Decision 2386: cuts edge `id` as `GameWorld.splitTrackEdge(_:at:)`
    /// does, where a line's leg names the way over it too
    /// (``leavingWalk(from:off:to:leg:in:)``): the leg names the two parts
    /// in its place.
    static func splitKeepingWalks(_ id: TrackEdgeID, at distance: Int64, in world: inout GameWorld) throws(GameError) -> TrackNodeID {
        guard let refusal = world.trackEdgeSplitRefusal(id, at: distance), isOnANamedWalk(refusal), let edge = world.network.edge(id) else {
            return try world.splitTrackEdge(id, at: distance)
        }
        var trial = world
        var walks: [(line: LineID, pattern: Int?, routes: [LineRoutePreference])] = []
        func replacing(_ routes: [LineRoutePreference], _ walk: ([TrackTraversal]) -> [TrackTraversal]) -> [LineRoutePreference] {
            routes.map { route in
                guard route.tracks.contains(where: { $0.edge == id }) else { return route }
                return LineRoutePreference(from: route.from, to: route.to, tracks: walk(route.tracks), platform: route.platform, alternates: route.alternates, lane: route.lane)
            }
        }
        for line in world.lines {
            for (pattern, routes) in [(nil, line.routePreferences)] + line.patterns.indices.map({ ($0, line.patterns[$0].routePreferences) })
            where routes.contains(where: { $0.tracks.contains { $0.edge == id } }) {
                walks.append((line.id, pattern, routes))
                try trial.setLineRoutePreferences(line.id, to: replacing(routes) { _ in [] }, pattern: pattern)
            }
        }
        let node = try trial.splitTrackEdge(id, at: distance)
        guard let first = trial.network.edges.last(where: { $0.from == edge.from && $0.to == node }),
              let second = trial.network.edges.last(where: { $0.from == node && $0.to == edge.to }) else { throw refusal }
        for walk in walks {
            try trial.setLineRoutePreferences(walk.line, to: replacing(walk.routes) { tracks in
                tracks.flatMap { track in
                    guard track.edge == id else { return [track] }
                    let parts = track.direction == .forward ? [first.id, second.id] : [second.id, first.id]
                    return parts.map { TrackTraversal(edge: $0, direction: track.direction) }
                }
            }, pattern: walk.pattern)
        }
        world = trial
        return node
    }

    /// Decision 2386: the legs of a line calling at `stops` into its stop
    /// `to`, which stands on the platforms of the first of `hosts` that calls
    /// there (``SharedCorridorSpec/calls``): each way at the platform the
    /// host's trains take coming in most nearly the same way, with the ones
    /// it lists after it. From the stops either side, and from those a run
    /// (`runs`) comes from without calling between.
    static func routesOnHosts(_ hosts: [ServiceLine], to: Int, stops: [StationID], runs: [LineRun], in world: GameWorld) -> [LineRoutePreference] {
        guard stops.indices.contains(to), let here = world.station(id: stops[to]).map({ WorldVector($0.location) }),
              let host = hosts.first(where: { $0.stops.contains(stops[to]) }), let at = host.stops.firstIndex(of: stops[to]) else { return [] }
        func way(from other: StationID) -> WorldVector? {
            guard let there = world.station(id: other).map({ WorldVector($0.location) }), (here - there).length > 0 else { return nil }
            return (here - there).unit
        }
        let legs = host.routePreferences.filter { $0.to == at && host.stops.indices.contains($0.from) }.compactMap { leg in
            way(from: host.stops[leg.from]).map { (leg: leg, way: $0) }
        }
        var sources: Set<Int> = [to - 1, to + 1]
        for run in runs where run.from != to && !run.passes.contains(to) && min(run.from, run.to) <= to && max(run.from, run.to) >= to {
            let step = run.to >= run.from ? 1 : -1
            if let call = stride(from: to - step, through: run.from, by: -step).first(where: { !run.passes.contains($0) }) { sources.insert(call) }
        }
        return sources.filter(stops.indices.contains).sorted().compactMap { from in
            guard let mine = way(from: stops[from]), let best = legs.max(by: { $0.way.dot(mine) < $1.way.dot(mine) }) else { return nil }
            return LineRoutePreference(from: from, to: to, platform: best.leg.platform, alternates: best.leg.alternates)
        }
    }

    /// Decision 2416: line `id`'s legs, the one over a stretch of another
    /// line's track whose stations it runs through (``SharedCorridorSpec``'s
    /// `merge` to its first call: Haruka's between Tennoji and Hineno on the
    /// Hanwa Line's) named by its shortest way, which keeps to the straight
    /// tracks. Keeping left, the game took it over every station's loop, too
    /// slow for its timetable, and then planned it past no train.
    static func straightPastTheHost(_ id: LineID, of realLine: String, in world: GameWorld) -> [LineRoutePreference] {
        guard let line = world.line(id: id) else { return [] }
        var routes = line.routePreferences
        for spec in SharedCorridorSpec.declared(of: realLine) {
            guard case .tracesMeet(let after, _) = spec.merge, let call = spec.calls.first, let host = world.acquisition(of: spec.host)?.track.map(Set.init),
                  let a = line.stops.firstIndex(where: { world.station(id: $0)?.name == after }),
                  let b = line.stops.firstIndex(where: { world.station(id: $0)?.name == call }), abs(a - b) == 1 else { continue }
            // Not over a loop its trains stand aside on, the shorter way
            // round where the line bends (Higashi-Kaizuka).
            let loops = world.acquisition(of: spec.host)?.line.flatMap { world.line(id: $0) }.map { line in
                line.routePreferences.filter { RealBranchLine.hanwaPassingStations.contains(world.station(id: line.stops[$0.to])?.name ?? "") }.map(\.platform.edge)
            } ?? []
            let edges = Set(world.network.edges.map(\.id)).subtracting(loops)
            for (from, to) in [(a, b), (b, a)] {
                // Standing where it came in from the stop before.
                guard let standing = routes.first(where: { $0.to == from && $0.from == 2 * from - to })?.platform,
                      let leg = routes.firstIndex(where: { $0.from == from && $0.to == to && $0.tracks.isEmpty }) else { continue }
                let ways = [TrackEdgeDirection.forward, .backward].compactMap {
                    quadWalk(from: TrackTraversal(edge: standing.edge, direction: $0), to: routes[leg].platform.edge, keeping: [], tracks: [:], allowed: edges, in: world)
                }
                func length(_ way: [TrackTraversal]) -> Int64 { way.reduce(0) { $0 + (world.network.edge($1.edge)?.length ?? 0) } }
                guard let way = ways.min(by: { length($0) < length($1) }), way.contains(where: { host.contains($0.edge) }) else { continue }
                // No alternates: standing at another platform, it would be
                // sent off the straight tracks to reach it.
                routes[leg] = LineRoutePreference(from: from, to: to, tracks: way, platform: routes[leg].platform, lane: routes[leg].lane)
            }
        }
        return routes
    }

    /// The two loops outside the Main Line's through platforms.
    static func amagasakiTurnbacks(in world: GameWorld, at station: StationID) -> [TrackPlatform] {
        guard let id = world.acquisition(of: "hanshin:HS")?.line, let main = world.line(id: id) else { return [] }
        let through = Set(main.routePreferences.map(\.platform))
        return world.network.platforms(of: station).filter { !through.contains($0) }.sorted { $0.edge < $1.edge }
    }

    /// SANYO-HAKATA-SHARED (decision 1032): the leg `leg` of a line whose
    /// own two tracks start at `node`, the end of line `realLine`'s track,
    /// named by its walk: along that line's last edge out to there and on,
    /// keeping left (decision 202), to the station `next`'s nearest
    /// platform. `nil` where there is no such edge or way.
    static func leavingWalk(from node: WorldCoordinate, off realLine: String, to next: StationID, leg: (from: Int, to: Int), in world: GameWorld) -> LineRoutePreference? {
        let theirs = Set(world.acquisition(of: realLine)?.track ?? [])
        guard let end = world.network.nodes.first(where: { $0.position == node }),
              let edge = world.network.edges.first(where: { theirs.contains($0.id) && ($0.from == end.id || $0.to == end.id) })
        else { return nil }
        let first = TrackTraversal(edge: edge.id, direction: edge.to == end.id ? .forward : .backward)
        guard let path = world.path(from: .onEdge(first, offset: 0), toStation: next),
              let platform = world.network.platforms(of: next).first(where: { $0.edge == (path.traversals.last ?? first).edge })
        else { return nil }
        return LineRoutePreference(from: leg.from, to: leg.to, tracks: [first] + path.traversals, platform: platform)
    }
}

extension RealLineLaying {
    /// SANYO-HAKATA-SHARED (decision 1032): where a line whose first stop
    /// is on another line's track joins it: the end of the track that
    /// runs out of the company's station nearest `point` toward `next`,
    /// past its platform tracks (the Kyushu Shinkansen's six at Hakata
    /// come together on one track running 440 m on past the platforms'
    /// north end, the run-on its end is laid with). Its station, the
    /// node, and the way the track runs out there. `nil` where no end of
    /// the company's track within ``continuingReach`` of the station runs
    /// toward `next` and back to one of its platforms.
    ///
    /// Decision 1279 (HAKATA-SHINKANSEN-DOUBLE-THROAT): `inbound`, where
    /// both of that line's tracks run on past the station
    /// (``RealLineTerminalThroat/Form/bothTracksRunOnPast``), the end of
    /// the other one, beside it on the left of the way (where a line's second track is
    /// laid), for the joining line's second track; `node` is then the end
    /// of the one on the right, for its first. `nil` with one track
    /// running on, as every end laid before.
    static func continuingNode(
        at point: WorldVector, toward next: WorldVector, on track: Set<TrackEdgeID>? = nil, in world: GameWorld
    ) -> (station: StationID, node: WorldCoordinate, way: WorldVector, inbound: WorldCoordinate?)? {
        guard let station = world.stations
            .filter({ !$0.isDepot && (WorldVector($0.location) - point).length <= RealLineAcquisition.junctionReach })
            .min(by: { (WorldVector($0.location) - point).length < (WorldVector($1.location) - point).length })
        else { return nil }
        // Only `track`'s where given (the line run onto's): Hakata's
        // subway lines, bought before, end there too, the Nanakuma Line's
        // tunnel pointing on toward Kokura.
        let platformEdges = Set(world.network.platforms(of: station.id).map(\.edge).filter { track?.contains($0) ?? true })
        guard !platformEdges.isEmpty else { return nil }
        // Decision 1301: measure `continuingReach` from the joined line's own
        // platforms (falling back to `station.location`) so an interchange
        // created earlier by a crossing line a block away (Osaka Metro Midosuji
        // Shin-Osaka, 246 m west of the Shinkansen platforms) does not push the
        // ~880 m double-throat run-on past `continuingReach` (1,000 m).
        let platformCentres = platformEdges.compactMap { edgeID -> WorldVector? in
            guard let edge = world.network.edge(edgeID),
                  let from = world.network.node(edge.from),
                  let to = world.network.node(edge.to) else { return nil }
            return (WorldVector(from.position.plan) + WorldVector(to.position.plan)) * 0.5
        }
        let centre = platformCentres.isEmpty
            ? WorldVector(station.location)
            : platformCentres.reduce(WorldVector(x: 0, y: 0), +) * (1 / Double(platformCentres.count))
        func near(_ id: TrackNodeID) -> Bool {
            world.network.node(id).map { (WorldVector($0.position.plan) - centre).length <= continuingReach } ?? false
        }
        // Whether the track from node `from` reaches a platform track of
        // the station without leaving its reach.
        func reachesPlatform(from start: TrackNodeID) -> Bool {
            var seen: Set<TrackNodeID> = [start], queue = [start]
            while let id = queue.popLast() {
                for edge in world.network.node(id)?.ends.map(\.edge) ?? [] {
                    if platformEdges.contains(edge) { return true }
                    guard let found = world.network.edge(edge) else { continue }
                    let other = found.from == id ? found.to : found.from
                    if near(other), seen.insert(other).inserted { queue.append(other) }
                }
            }
            return false
        }
        var best: (node: WorldCoordinate, way: WorldVector, away: Double)?
        var ends: [(node: WorldCoordinate, way: WorldVector)] = []
        for node in world.network.nodes where node.ends.count == 1 && near(node.id) {
            guard let end = node.ends.first, let edge = world.network.edge(end.edge), !platformEdges.contains(edge.id), track?.contains(edge.id) ?? true,
                  let geometry = world.trackGeometry(of: edge.id) else { continue }
            let atEnd = edge.to == node.id
            let direction = geometry.location(at: atEnd ? geometry.length : 0).direction
            let along = WorldVector(x: Double(direction.dx), y: Double(direction.dy)).unit
            let way = atEnd ? along : along.reversed
            let position = WorldVector(node.position.plan), toward = next - position
            // Out of the station toward the next stop.
            guard toward.length > 0, way.dot(toward.unit) > 0.5, (position - centre).dot(toward.unit) > 0 else { continue }
            let away = (position - centre).length
            guard reachesPlatform(from: node.id) else { continue }
            ends.append((node.position, way))
            guard away < best?.away ?? .infinity else { continue }
            best = (node.position, way, away)
        }
        guard let best else { return nil }
        // Decision 1279: the other track's end, a track's spacing or so
        // across the way from it.
        let at = WorldVector(best.node.plan)
        let beside = ends.filter { end in
            let across = WorldVector(end.node.plan) - at
            return end.node != best.node && abs(across.dot(best.way)) < 30 * RealLineAcquisition.metre
                && abs(across.dot(best.way.normal)) < 3 * HighSpeedDemo.trackOffset
        }.min { (WorldVector($0.node.plan) - at).length < (WorldVector($1.node.plan) - at).length }
        guard let other = beside else { return (station.id, best.node, best.way, nil) }
        // The second track is laid on the left of the way (a negative
        // offset along its normal), so it starts from the end on that side.
        let otherOnTheLeft = (WorldVector(other.node.plan) - at).dot(best.way.normal) < 0
        return otherOnTheLeft
            ? (station.id, best.node, best.way, other.node)
            : (station.id, other.node, other.way, best.node)
    }

    /// SANYO-HAKATA-SHARED: how far from its station's point the track
    /// run out past its platforms may end, for
    /// ``continuingNode(at:toward:in:)``: past a high-speed end's deepest
    /// loops and its run-on (Hakata's ends 559 m out).
    /// Decision 1279: on past the crossover on the run-on there too
    /// (some 880 m out).
    static let continuingReach = 1_000 * RealLineAcquisition.metre

    /// Decision 1279 (HAKATA-SHINKANSEN-DOUBLE-THROAT): `line`'s depots
    /// that stable the trains of its end `name` overnight
    /// (``RealLineDepotSite/stablesFor``): the Hakata General Depot, where
    /// the Sanyo Shinkansen's Hakata sets go for the night, rather than
    /// stand on the Kyushu Shinkansen's platforms there.
    static func depotsStabling(_ name: String, of line: LineID, in world: GameWorld) -> [StationID] {
        guard let realLine = world.acquisitions.first(where: { $0.line == line })?.realLine,
              let depots = world.line(id: line)?.depots else { return [] }
        let names = Set(RealLineDepotSite.sites(of: realLine).filter { $0.stablesFor == name }.flatMap { [$0.english, $0.chinese] })
        return depots.filter { depot in world.stations.contains { $0.id == depot && names.contains($0.name) } }
    }

    /// SANYO-HAKATA-SHARED (decision 1032): the platforms of `station`
    /// that the trains of a line joining line `line`'s track there take,
    /// best first, at most as many as a leg may name: those on the side of
    /// the station with more platforms that `line`'s trains do not stop at
    /// by preference, from its platform out, the nearest first. Hakata:
    /// the Kyushu Shinkansen's trains stop at its main track's platform on
    /// the west island (as JR Kyushu's own end at 11 and 12), and the
    /// Sanyo Shinkansen's at the four to the east, 13 first and 16 last
    /// (the owner's research of 2026-11-27, from JR West's Hakata
    /// timetable: its own trains leave north mostly from 13, also 12 and
    /// 14; 16 sees three trains a day).
    static func platformsAtJoinedEnd(station: StationID, line: LineID, in world: GameWorld) -> [TrackPlatform] {
        guard let other = world.line(id: line) else { return [] }
        // On that line's own track: at a station other lines stop at too
        // (Hakata, with the Relay Kamome and the subway bought before it),
        // not theirs.
        let track = Set(world.acquisitions.first { $0.line == line }?.track ?? [])
        let all = world.network.platforms(of: station).filter { track.contains($0.edge) }
        let theirs = (other.routePreferences + other.patterns.flatMap(\.routePreferences))
            .flatMap { [$0.platform] + $0.alternates }.filter { $0.station == station }
        guard let reference = theirs.first, let geometry = world.trackGeometry(of: reference.edge) else { return [] }
        let location = geometry.location(at: (reference.start + reference.end) / 2)
        let origin = WorldVector(location.position.plan)
        let normal = WorldVector(x: Double(location.direction.dx), y: Double(location.direction.dy)).unit.normal
        let taken = Set(theirs.map(\.edge))
        let sides = all.filter { !taken.contains($0.edge) }.compactMap { platform -> (platform: TrackPlatform, side: Double)? in
            guard let geometry = world.trackGeometry(of: platform.edge) else { return nil }
            let middle = WorldVector(geometry.location(at: (platform.start + platform.end) / 2).position.plan)
            return (platform, (middle - origin).dot(normal))
        }
        let right = sides.filter { $0.side > 0 }, left = sides.filter { $0.side < 0 }
        // Both ladders at Osaka-Namba lead on to Kintetsu. Its first
        // departure uses the spare platform on the outer ladder.
        if world.acquisition(of: "hanshin:HSN")?.line == line {
            return sides.sorted { $0.platform.edge > $1.platform.edge }
                .prefix(LineRoutePreference.maximumAlternates + 1).map(\.platform)
        }
        let chosen = right.count >= left.count ? right : left
        return chosen.sorted { abs($0.side) < abs($1.side) }.prefix(LineRoutePreference.maximumAlternates + 1).map(\.platform)
    }

    /// SHALUN-ONE-ISLAND: another line whose trains stop at a platform on
    /// the track bought with line `id` (the Blue Coast Line's at the Green
    /// Mountain Line's stations), if any.
    ///
    /// CORRIDOR-REMOVE-REBUY (decision 1289): or one laid onto that track
    /// between its own stations (decision 1281: Hong Kong's Airport
    /// Express on the Tung Chung Line's from west of Tsing Yi), whose
    /// trains pass over it and stop at none of its platforms.
    static func lineRunning(onTrackOf id: LineID, in world: GameWorld) -> ServiceLine? {
        guard let bought = world.acquisitions.first(where: { $0.line == id }), let track = bought.track.map(Set.init), !track.isEmpty else { return nil }
        let stopping = world.lines.first { other in
            other.id != id && (other.routePreferences + other.patterns.flatMap(\.routePreferences)).contains { route in
                track.contains(route.platform.edge)
            }
        }
        if let stopping { return stopping }
        for guest in world.acquisitions {
            let specs = SharedCorridorSpec.declared(of: guest.realLine).filter { $0.host == bought.realLine }
            guard !specs.isEmpty, let line = guest.line.flatMap({ world.line(id: $0) }), line.id != id, let own = guest.track.map(Set.init),
                  passes(line, laidOn: own, over: track, first: specs.flatMap(\.junctionStops), in: world) else { continue }
            return line
        }
        return nil
    }

    /// Decision 1289: whether the trains of `line`, whose purchase laid
    /// the track `own`, run over `track` (another line's) between two of
    /// its stops next to each other, either way: from each of its own
    /// platforms at the one, the way to the other. Asked only where the
    /// two lines' tracks meet at a node (a junction onto the other's):
    /// lines each on a lane of their own, as nearly all are, cost no way
    /// found. The stops named `first` (those the line comes onto the
    /// track after, or leaves it before) are tried first, so a line that
    /// does run over it is found in a way or two (the removal's
    /// confirmation asks each time it is drawn).
    ///
    /// Decision 2305: two stops its own track joins from platform to
    /// platform are not asked. The way found is the shortest to any
    /// platform at the next stop, the other line's too, so the line laid
    /// first (Nankai's, its track whole) would be found on the track of the
    /// one laid onto it, each would hold the other, and neither could be
    /// removed.
    static func passes(
        _ line: ServiceLine, laidOn own: Set<TrackEdgeID>, over track: Set<TrackEdgeID>, first: [String] = [], in world: GameWorld
    ) -> Bool {
        let meet = world.network.nodes.contains { node in
            node.ends.contains { own.contains($0.edge) } && node.ends.contains { track.contains($0.edge) }
        }
        guard meet else { return false }
        let whole = joined(own, in: world)
        func platforms(at stop: StationID) -> [TrackPlatform] { world.network.platforms(of: stop).filter { own.contains($0.edge) } }
        func isWhole(_ from: StationID, _ to: StationID) -> Bool {
            !Set(platforms(at: from).compactMap { whole[$0.edge] }).isDisjoint(with: platforms(at: to).compactMap { whole[$0.edge] })
        }
        let named = Set(line.stops.filter { stop in world.station(id: stop).map { first.contains($0.name) } == true })
        let legs = zip(line.stops, line.stops.dropFirst()).filter { !isWhole($0, $1) }.flatMap { [($0, $1), ($1, $0)] }
        for (from, to) in legs.filter({ named.contains($0.0) }) + legs.filter({ !named.contains($0.0) }) {
            for platform in platforms(at: from) {
                for direction in [TrackEdgeDirection.forward, .backward] {
                    let offset = direction == .forward ? platform.end : (world.network.edge(platform.edge)?.length ?? 0) - platform.start
                    let start = TrainPosition.onEdge(TrackTraversal(edge: platform.edge, direction: direction), offset: offset)
                    if world.path(from: start, toStation: to)?.traversals.contains(where: { track.contains($0.edge) }) == true { return true }
                }
            }
        }
        return false
    }

    /// Decision 2305: which of `edges` are joined to one another at nodes,
    /// by those edges alone: the same number for each of a joined piece.
    private static func joined(_ edges: Set<TrackEdgeID>, in world: GameWorld) -> [TrackEdgeID: Int] {
        var piece: [TrackEdgeID: Int] = [:]
        for first in edges.sorted() where piece[first] == nil {
            let number = piece.count
            piece[first] = number
            var open = [first]
            while let next = open.popLast() {
                guard let edge = world.network.edge(next) else { continue }
                for end in [edge.from, edge.to].flatMap({ world.network.node($0)?.ends ?? [] })
                where edges.contains(end.edge) && piece[end.edge] == nil {
                    piece[end.edge] = number
                    open.append(end.edge)
                }
            }
        }
        return piece
    }
}

extension RealLineLaying {
    /// GRADE-CROSSING-SHALUN: where `path` (a line's first track, from the
    /// platform track across the station it leaves) first crosses edge
    /// `crossed` (the other line's track turning off from the near platform
    /// track): how far along `path`, and the point on the edge, at its
    /// height there. `nil` where it does not cross it, or crosses it flatter
    /// than a diamond may be laid (``NetworkDiamond/minimumSine``) or too
    /// near either of the edge's ends to split it there.
    ///
    /// Decision 2386: with `orLeft`, also where it crosses beside the plain
    /// node its diamond left, not only at it: asked only whether it may cross
    /// there, before its second track is laid to that node.
    static func flatCrossing(of path: WorldPath, with crossed: TrackEdgeID, orLeft: Bool = false, in world: GameWorld) -> (along: Double, at: WorldCoordinate)? {
        // The line bought again after it was removed: its diamond's node
        // stays on the other line's track, a plain node joining two
        // edges, where it crosses again.
        guard let edge = world.network.edge(crossed) else { return nil }
        var edges = [crossed]
        if let far = world.network.node(edge.to), far.ends.count == 2, let next = far.ends.map(\.edge).first(where: { $0 != crossed }) {
            edges.append(next)
        }
        for index in path.points.indices.dropLast() {
            for edge in edges {
                // Where it meets the track, the crossing, or `nil` where it
                // may not cross there.
                if let found = crossing(of: path, segment: index, with: edge, orLeft: orLeft, in: world) { return found }
            }
        }
        return nil
    }

    /// Where segment `index` of `path` meets edge `crossed`: `nil` where
    /// it does not, `.some(nil)` where it meets it but may not cross it
    /// there, else the crossing.
    private static func crossing(
        of path: WorldPath, segment index: Int, with crossed: TrackEdgeID, orLeft: Bool, in world: GameWorld
    ) -> (along: Double, at: WorldCoordinate)?? {
        guard let track = world.trackGeometry(of: crossed), let edge = world.network.edge(crossed) else { return nil }
        let a = path.points[index], b = path.points[index + 1]
        let r = b - a
        for segment in track.points.indices.dropLast() {
            let c = WorldVector(track.points[segment].plan), d = WorldVector(track.points[segment + 1].plan)
            let s = d - c
            let denominator = r.x * s.y - r.y * s.x
            let lengths = r.length * s.length
            guard lengths > 0, denominator != 0 else { continue }
            let u = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / denominator
            let v = ((c.x - a.x) * r.y - (c.y - a.y) * r.x) / denominator
            guard (0...1).contains(u), (0...1).contains(v) else { continue }
            let start = Double(track.distances[segment]), end = Double(track.distances[segment + 1])
            let chainage = Int64((start + v * (end - start)).rounded())
            guard abs(denominator) >= NetworkDiamond.minimumSine * lengths else { return .some(nil) }
            let point = c + s * v
            let along = path.distances[index] + u * r.length
            let here = (along, WorldCoordinate(x: Int64(point.x.rounded()), y: Int64(point.y.rounded()), z: track.height(at: chainage)))
            // At a plain node of the track's already (bought again).
            for (end, id) in [(Int64(0), edge.from), (track.length, edge.to)] where abs(chainage - end) < GameWorld.minimumSplitPiece {
                guard let node = world.network.node(id), node.ends.count == 2 else { return .some(nil) }
                if orLeft { return here }
                guard (WorldVector(node.position.plan) - point).length <= RealLineAcquisition.metre else { return .some(nil) }
                return (along, node.position)
            }
            return here
        }
        return nil
    }

    /// GRADE-CROSSING-SHALUN: the edge of `world` that a node of a piece
    /// at `position` (``RealLineAcquisition/Piece/crossings``) stands on,
    /// and how far along it: the one passing nearest, within a metre.
    static func edge(
        under position: WorldCoordinate, in world: GameWorld, reach: [TrackEdgeID: PlanRect] = [:]
    ) -> (edge: TrackEdgeID, distance: Int64)? {
        let point = WorldVector(position.plan)
        var best: (edge: TrackEdgeID, distance: Int64, away: Double)?
        for edge in world.network.edges {
            if let box = reach[edge.id],
               position.x < box.minX || position.x > box.maxX || position.y < box.minY || position.y > box.maxY { continue }
            guard let track = world.trackGeometry(of: edge.id) else { continue }
            for segment in track.points.indices.dropLast() {
                let c = WorldVector(track.points[segment].plan), d = WorldVector(track.points[segment + 1].plan)
                let s = d - c, length = s.length
                guard length > 0 else { continue }
                let t = min(1, max(0, (point - c).dot(s) / (length * length)))
                let away = (c + s * t - point).length
                guard away <= RealLineAcquisition.metre, away < best?.away ?? .infinity else { continue }
                let start = Double(track.distances[segment]), end = Double(track.distances[segment + 1])
                best = (edge.id, Int64((start + t * (end - start)).rounded()), away)
            }
        }
        return best.map { ($0.edge, $0.distance) }
    }
}

extension RealBranchLine {
    /// HONGSHULIN-TURN: `runs` with more tracks at an end of this line
    /// that a line bought after it runs on to over its track
    /// (``leavesAt``): enough for both lines' trains the real timetables
    /// leave there at midnight, as many as the end can be laid with. The
    /// Green Mountain Line's Hongshulin: 6 tracks for its own 4 trains
    /// and its turns, 7 with the Blue Coast Line's 3. With 6, only two of
    /// the Blue Coast Line's stood there and the third at Tamsui
    /// Fisherman's Wharf, so Hongshulin was a train short all day and its
    /// runs from there left up to 20 minutes late. `runs` as it is for
    /// any other line, and for a line laid after another.
    func joinedTracks(_ runs: RealLineRuns, in railways: RealRailways) -> RealLineRuns {
        guard isUrban, after == nil, let first = runs.stops.first, let last = runs.stops.last else { return runs }
        var joined = runs
        let layout = stationLayout
        for other in Self.urbanLines + Self.overseasLines where other.shares == id && Self.leavesAt(system: other.system, network: other.network) != nil {
            let otherId = "\(Self.dataSystem(of: other.system)):\(other.network)"
            guard let full = railways.metroRuns["\(otherId) through \(id)"] ?? Self.metroRuns(of: otherId, after: nil, in: railways) else { continue }
            let endLayout = layout.ends(of: self, at: first)
            for name in Set([first, last]) {
                guard let theirs = full.overnight[name], theirs > 0 else { continue }
                let stationLayout = name == first ? endLayout : layout.ends(of: self, at: name)
                let most = 1 + RealLineLaying.endStationSides(of: self, name: name, loops: 0, layout: stationLayout).count
                let wanted = min(most, max(runs.tracks[name] ?? 1, runs.overnight[name] ?? 0) + theirs)
                joined.tracks[name] = max(runs.tracks[name] ?? 1, wanted)
            }
        }
        return joined
    }
}

extension RealLineLaying {
    /// Decision 1255: the runs of `other`, the line a line runs through
    /// onto, that start or end at `station`, where that line leaves its
    /// track, by their place in its runs. With the line bought they are
    /// taken off `other`'s timetable (``GameWorld/removeLineRuns(_:at:)``,
    /// as decision 1126 took the Kyushu Shinkansen's through runs).
    ///
    /// The Kumamoto tram's Line A has six with their days at Karashimachō
    /// (three to it on a weekday; one to it and two from it on a rest
    /// day): the real trams go on to Kami-Kumamoto as Line B's, or come
    /// from there. In the game a tram that ended there stood on the main
    /// line's westbound platform, 2.8 km from its depot at Ōe, and its
    /// empty run there is one leg, back over the crossover onto the
    /// eastbound track: it follows the trams ahead only while each of them
    /// is moving with its own route held. With Line A's trams alone a gap
    /// came within a minute; with Line B's on the same track, in the
    /// morning peak, none came (Wednesday 07:53, under the realistic
    /// rules), the trams behind it stood, and after six minutes the
    /// deadlock rescue sent one of them along the other track against the
    /// trams coming: 27 trams stood by noon. And a tram out of the depot
    /// for a run from there, one leg the other way, came too late for the
    /// second of a rest day's two (17 minutes late with Line A's trams
    /// alone, not sent with Line B's among them).
    static func runsTurning(at station: StationID, of other: ServiceLine) -> [Int] {
        other.runs.indices.filter { index in
            let run = other.runs[index]
            guard run.from != run.to, other.stops.indices.contains(run.from), other.stops.indices.contains(run.to) else { return false }
            return other.stops[run.from] == station || other.stops[run.to] == station
        }
    }
}

extension RealLineAcquisition.Piece {
    /// Decision 1255: the piece with its first node taken from `start` and
    /// its last from `end` (another piece's nodes), all else as it is.
    func with(start: RealLineAcquisition.NodeAt?, end: RealLineAcquisition.NodeAt?) -> RealLineAcquisition.Piece {
        var piece = RealLineAcquisition.Piece(
            nodes: nodes, start: start, end: end, curves: curves, distances: distances,
            structure: structure, together: together, ground: ground, startsOnTrack: startsOnTrack
        )
        piece.crossings = crossings
        piece.structures = structures
        piece.mountain = mountain
        piece.folds = folds
        piece.gaps = gaps
        return piece
    }
}

// MARK: - SHARED-CORRIDOR-AEL-WIRING (decision 1281)
//
// A line that runs on another line's track between stations
// (``SharedCorridorSpec``): Hong Kong's Airport Express, from west of Tsing
// Yi over the Lantau Link to where it turns off for the airport, on the
// Tung Chung Line's two tracks. Bought with that line the company's, its
// own two tracks are laid as far as the stretch and from its far end on,
// and nothing between (``RealLineAcquisition/Piece/gaps``): at each end a
// double junction joins them to the other line's, each track to the one
// of its own way. The track further off joins the near one on the level;
// the track nearer the other line's climbs beside it, passes over both of
// the other line's and comes down onto the far one from beyond it, so no
// train crosses another's way on the level. (Laid first with a diamond
// instead, a train held its whole way to its next stop with the diamond
// in it: the Airport Express kept the Tung Chung Line's trains off it
// for four minutes in ten, and sixteen of their runs a day were late.)
// Only where trains run in block sections (as decision 993 sells the
// High Speed Rail): without them a train sets off only when no train
// stands on its way to its next stop, and the express's way passes Sunny
// Bay's platforms.
//
// On in the game since decision 1289 (``GameSession/sharesCorridors``).
// With the two lines' tracks joined, a train sent empty out of a depot to
// a station the two share stopped at any free platform there, the other
// line's too, and was then on the wrong track for its run (82 Tung Chung
// Line runs a day late against 1): the core keeps an empty run to its own
// line's platforms since decision 1286. And a line of the pair, removed,
// is bought again since decision 1289: the line whose track the other
// runs on is not removed while it does (``lineRunning(onTrackOf:in:)``),
// and the track the other leaves is taken up
// (``RealLineClearing/corridorTrackLeft(in:)``).
//
// Neither reference lays a bought line onto another's track: native.

extension RealLineLaying {
    /// Decision 1281: the angle a joining track turns toward the other
    /// line's tracks by, 17 degrees.
    /// Its cosine, its sine and the tangent of its half.
    static let corridorCrossing = (cosine: 0.956305, sine: 0.292372, halfTangent: 0.149451)
    /// Decision 1281: how far a line's own track is from the other's for
    /// the two to be joined: no nearer than a track's offset and a
    /// train's width, no further than a lane and a station's tracks.
    static let corridorApart = (7 * RealLineAcquisition.metre)...(60 * RealLineAcquisition.metre)
    /// Decision 2612: how far apart the outer two of four tracks are, from
    /// between stations (15 m) to two islands (27 m).
    static let corridorOuterApart = (12 * RealLineAcquisition.metre)...(30 * RealLineAcquisition.metre)
    /// Decision 2612: how much further on than it need be a track of a
    /// junction may come onto the other line's, for a node that one has.
    static let corridorNodeReach = 320 * RealLineAcquisition.metre

    /// A point on a track of the company's.
    struct OnTrack: Sendable {
        /// Where: at the track's height there, or the node's it is.
        let at: WorldCoordinate
        /// The way the track runs there, of its two the one asked for.
        let way: WorldVector
        /// Whether the track may be cut there (or has a plain node there
        /// already, which `at` then is).
        let cuts: Bool

        var point: WorldVector { WorldVector(at.plan) }
    }

    /// Decision 1281: the track of another line a line is joined to, read
    /// once: each of its edges with points along it every 4 m.
    struct TrackSamples: Sendable {
        struct Edge: Sendable {
            let id: TrackEdgeID
            let geometry: TrackGeometry
            let coarse: [(chainage: Int64, point: WorldVector)]
            let low: WorldVector
            let high: WorldVector
            /// Its ends that are plain nodes (two edges meet there, both
            /// this line's): chainage and node.
            let plainEnds: [(chainage: Int64, at: WorldCoordinate)]
        }

        let edges: [Edge]
        /// Decision 2612: whether a line joins the outer two of its four
        /// tracks (``SharedCorridorSpec/onExpressPair``), not its only two.
        let isOuterPair: Bool

        init(_ track: Set<TrackEdgeID>, outerPair: Bool = false, in world: GameWorld) {
            isOuterPair = outerPair
            let step = Int64(4 * RealLineAcquisition.metre)
            edges = track.sorted().compactMap { id in
                guard let geometry = world.trackGeometry(of: id), let edge = world.network.edge(id), geometry.length > 0 else { return nil }
                var coarse: [(chainage: Int64, point: WorldVector)] = []
                var chainage: Int64 = 0
                while chainage < geometry.length {
                    coarse.append((chainage, WorldVector(geometry.location(at: chainage).position.plan)))
                    chainage += step
                }
                coarse.append((geometry.length, WorldVector(geometry.location(at: geometry.length).position.plan)))
                let xs = coarse.map(\.point.x), ys = coarse.map(\.point.y)
                let plainEnds = [(Int64(0), edge.from), (geometry.length, edge.to)].compactMap { chainage, node -> (chainage: Int64, at: WorldCoordinate)? in
                    guard let node = world.network.node(node), node.ends.count == 2, node.ends.allSatisfy({ track.contains($0.edge) }) else { return nil }
                    return (chainage, node.position)
                }
                return Edge(
                    id: id, geometry: geometry, coarse: coarse, low: WorldVector(x: xs.min() ?? 0, y: ys.min() ?? 0),
                    high: WorldVector(x: xs.max() ?? 0, y: ys.max() ?? 0), plainEnds: plainEnds
                )
            }
        }

        /// The tracks abreast of `point`, square to `way`, that run
        /// along it (within some 11 degrees) no further than `reach` off:
        /// each with how far to the left (negative) or right of `way` it
        /// lies, nearest first, two edges of one track counted once.
        func abreast(of point: WorldVector, way: WorldVector, reach: Double) -> [(on: OnTrack, side: Double)] {
            let fine = Int64(RealLineAcquisition.metre / 8), step = Int64(4 * RealLineAcquisition.metre)
            let normal = way.normal
            var found: [(on: OnTrack, side: Double)] = []
            for edge in edges where point.x >= edge.low.x - reach && point.x <= edge.high.x + reach && point.y >= edge.low.y - reach && point.y <= edge.high.y + reach {
                // The point of the edge nearest the line through `point`
                // square to `way`, among those within reach.
                var near: (chainage: Int64, along: Double)?
                for sample in edge.coarse {
                    let delta = sample.point - point
                    guard delta.length <= reach + Double(step) else { continue }
                    let along = abs(delta.dot(way))
                    if along < near?.along ?? .infinity { near = (sample.chainage, along) }
                }
                guard let near else { continue }
                var best: (chainage: Int64, along: Double)?
                var chainage = max(0, near.chainage - step)
                while chainage <= min(edge.geometry.length, near.chainage + step) {
                    let along = abs((WorldVector(edge.geometry.location(at: chainage).position.plan) - point).dot(way))
                    if along < best?.along ?? .infinity { best = (chainage, along) }
                    chainage += fine
                }
                guard let best, best.along <= RealLineAcquisition.metre / 2 else { continue }
                let location = edge.geometry.location(at: best.chainage)
                let along = WorldVector(x: Double(location.direction.dx), y: Double(location.direction.dy)).unit
                guard abs(along.dot(way)) >= 0.98 else { continue }
                let side = (WorldVector(location.position.plan) - point).dot(normal)
                guard abs(side) <= reach else { continue }
                var at = location.position
                var cuts = best.chainage >= GameWorld.minimumSplitPiece && edge.geometry.length - best.chainage >= GameWorld.minimumSplitPiece
                // The line bought again after it was removed: the node its
                // junction left on the track, a plain one, where it is cut
                // again.
                if let end = edge.plainEnds.first(where: { abs($0.chainage - best.chainage) < GameWorld.minimumSplitPiece }) {
                    cuts = (WorldVector(end.at.plan) - WorldVector(at.plan)).length <= 2 * RealLineAcquisition.metre
                    if cuts { at = end.at }
                }
                found.append((OnTrack(at: at, way: along.dot(way) >= 0 ? along : along.reversed, cuts: cuts), side))
            }
            found.sort { abs($0.side) < abs($1.side) }
            var tracks: [(on: OnTrack, side: Double)] = []
            for track in found where !tracks.contains(where: { abs($0.side - track.side) < 1.5 * RealLineAcquisition.metre }) {
                tracks.append(track)
            }
            return tracks
        }

        /// The two tracks abreast of `point` where the line has two and
        /// no more, both on one side of it: the nearer and the further.
        /// Decision 2612: of four, the outer two.
        func pair(abreastOf point: WorldVector, way: WorldVector) -> (near: OnTrack, far: OnTrack, side: Double, apart: Double)? {
            if isOuterPair {
                let widest = RealLineLaying.corridorOuterApart.upperBound
                let tracks = abreast(of: point, way: way, reach: RealLineLaying.corridorApart.upperBound + widest)
                guard tracks.count == 4, let near = tracks.first, let far = tracks.last, tracks.allSatisfy({ $0.side * near.side > 0 }) else { return nil }
                let apart = abs(far.side - near.side)
                return RealLineLaying.corridorOuterApart.contains(apart) ? (near.on, far.on, near.side, apart) : nil
            }
            let tracks = abreast(of: point, way: way, reach: RealLineLaying.corridorApart.upperBound + 2 * HighSpeedDemo.trackOffset)
            guard tracks.count == 2, tracks[0].side * tracks[1].side > 0 else { return nil }
            let apart = abs(tracks[1].side - tracks[0].side)
            guard apart >= 3.5 * RealLineAcquisition.metre, apart <= 12 * RealLineAcquisition.metre else { return nil }
            return (tracks[0].on, tracks[1].on, tracks[0].side, apart)
        }
    }

    /// Decision 1281: where a line bought with the line whose track it
    /// runs on the company's leaves its own track for that line's, and
    /// where it is back on its own.
    struct CorridorPlan: Sendable {
        /// The stretches it runs over, one after another (decision 2386), and
        /// the track of each one's host.
        let chain: [SharedCorridorSpec]
        let tracks: [TrackSamples]
        /// Along the line's way: its own track ends at `from`, at the
        /// junction `merge`, and starts again at `to`, from `diverge`
        /// (`nil` when it ends on the host, ``SharedCorridorSpec/Junction/lineEnd``).
        let from: Double
        let to: Double
        let merge: CorridorJunction
        let diverge: CorridorJunction?
        /// Decision 2386: the line's stops on the hosts' platforms, by their
        /// index in its timetable: those it calls at, and its last where it
        /// ends on the last host.
        let onHosts: Set<Int>
        /// Decision 2305: past `to`, where the other's track passes over the
        /// line's (``RealLineLane/Shared``), the heights the line is held
        /// under it at.
        var under: [TrackRise.Level] = []

        /// Decision 2386: the line whose platforms its stop `stop`, called
        /// `name`, stands at; `nil` at its own.
        func host(ofStop stop: Int, named name: String) -> String? {
            guard onHosts.contains(stop) else { return nil }
            return (chain.first { $0.calls.contains(name) } ?? chain.last)?.host
        }
    }

    /// Decision 2305: the levels under each of `tracks` over `path` past
    /// `start`, ``crossingLevels(of:along:rise:ground:work:)``'s clearance
    /// below it.
    static func corridorUnder(_ tracks: TrackSamples, along path: WorldPath, past start: Double) -> [TrackRise.Level] {
        let near = WorldPath.Near(path, reach: crossingReach), keep = keptClearance(between: .surface, and: .surface)
        var found: [Double: Double] = [:]
        for edge in tracks.edges {
            for sample in edge.coarse {
                guard let on = near.nearest(sample.point), on.away <= crossingReach, on.along > start, on.along < path.length else { continue }
                found[on.along] = min(found[on.along] ?? .infinity, Double(edge.geometry.location(at: sample.chainage).position.z) - keep)
            }
        }
        return found.sorted { $0.key < $1.key }.map { TrackRise.Level($0.key...$0.key, from: $0.value - TrackRise.highest, to: $0.value) }
    }

    /// Decision 1281: how near each other two lines' drawn ways count as
    /// one track (``SharedCorridor/solve(_:line:host:reach:clear:step:)``):
    /// a map draws each line's own centre line.
    static let corridorTogether = 25 * RealLineAcquisition.metre
    /// Decision 1281: how far along a junction is tried again where the
    /// other line's track may not be cut, or has more than its two tracks,
    /// and how many times.
    static let corridorStep = 60 * RealLineAcquisition.metre
    /// Decision 1281: the least a shared stretch is long: both junctions'
    /// length and as much again.
    static let corridorLeast = 4_000 * RealLineAcquisition.metre
    static let corridorTries = 36

    /// Decision 2386: the stretches of shared track `line` is laid onto, in
    /// the order it runs over them (``SharedCorridorSpec/declared(of:)``). Not one
    /// whose other line is a four-track one (decision 1307,
    /// ``QuadTrackSpec/declared(of:)``), whose lanes and tracks a guest joined
    /// onto its double track would not keep to: there the line lays a way of
    /// its own, but on the fast pair where it is said to
    /// (``SharedCorridorSpec/onExpressPair``, decision 2612). Before, only a
    /// line with one stretch had any (decision 1281).
    static func corridorSpecs(of line: String) -> [SharedCorridorSpec] {
        SharedCorridorSpec.declared(of: line).filter { $0.onExpressPair || QuadTrackSpec.declared(of: $0.host) == nil }
    }

    /// Decision 2612: whether the company's line `spec` runs on has the tracks
    /// it asks for: a fast pair has trains on it. A JR Kyoto Line bought on
    /// two tracks has none, and Haruka keeps its own beside it.
    static func hasTracks(for spec: SharedCorridorSpec, in world: GameWorld) -> Bool {
        guard spec.onExpressPair else { return true }
        return world.acquisition(of: spec.host)?.line.flatMap { world.line(id: $0) }?.routePreferences.contains { $0.lane == .express } == true
    }

    /// Decision 2612: the lines `realLine`, laid with `track`, runs on the
    /// track of, for their legs: as declared, but one whose fast pair it may
    /// run on only where it is joined to it.
    static func corridorHosts(of realLine: String, laidWith track: Set<TrackEdgeID>, in world: GameWorld) -> [SharedCorridorSpec] {
        SharedCorridorSpec.declared(of: realLine).filter { spec in
            guard spec.onExpressPair else { return true }
            guard let host = world.acquisition(of: spec.host)?.track.map(Set.init) else { return false }
            return world.network.nodes.contains { node in
                node.ends.contains { track.contains($0.edge) } && node.ends.contains { host.contains($0.edge) }
            }
        }
    }

    /// Decision 2416: whether the company's line `host` has the passing loops
    /// its trains stand aside in for those that run through on its track. A
    /// Hanwa Line bought before them has none: Haruka bought after it keeps
    /// its own two tracks beside. True for every other line.
    static func standsAside(on host: String, in world: GameWorld) -> Bool {
        guard host == "jrwest:R", let line = world.acquisition(of: host)?.line.flatMap({ world.line(id: $0) }) else { return true }
        return line.stops.allSatisfy { stop in
            guard let name = world.station(id: stop)?.name, RealBranchLine.hanwaPassingStations.contains(name) else { return true }
            return world.network.platforms(of: stop).count >= 4
        }
    }

    /// Decision 2416: whether the company's line `realLine` is a Haruka with
    /// platforms of its own at Hineno, not on the Hanwa Line's track.
    static func hasItsOwnHineno(_ realLine: String, in world: GameWorld) -> Bool {
        guard realLine == "jrwest:HRK", let track = world.acquisition(of: realLine)?.track.map(Set.init) else { return false }
        return world.network.platforms.contains { track.contains($0.edge) && world.station(id: $0.station)?.name == "日根野" }
    }

    /// Decision 2386: `specs` as they are run over one after another without
    /// leaving the shared track between: where one leaves its host past a
    /// station it calls at on that host's platforms and the next begins past
    /// the same station, with the two hosts' tracks joined there
    /// (`isJoined`), the two are one stretch (Haruka through Hineno). Every
    /// other is a stretch of its own.
    static func corridorChains(
        _ specs: [SharedCorridorSpec], isJoined: (_ host: String, _ next: String, _ station: String) -> Bool
    ) -> [[SharedCorridorSpec]] {
        specs.reduce(into: []) { chains, spec in
            if let last = chains.last?.last, case .past(let name) = last.diverge, spec.merge == last.diverge, last.calls.contains(name),
               isJoined(last.host, spec.host, name) {
                chains[chains.count - 1].append(spec)
            } else {
                chains.append([spec])
            }
        }
    }

    /// Decision 2386: whether the tracks of the company's lines `host` and
    /// `next` meet at a node near `point`, a station of both.
    func corridorHostsMeet(_ host: String, _ next: String, at point: WorldVector) -> Bool {
        guard let one = world.acquisition(of: host)?.track.map(Set.init), let other = world.acquisition(of: next)?.track.map(Set.init) else { return false }
        return world.network.nodes.contains { node in
            (WorldVector(node.position.plan) - point).length <= Self.corridorChainReach
                && node.ends.contains { one.contains($0.edge) } && node.ends.contains { other.contains($0.edge) }
        }
    }

    /// Decision 2386: how far from the station two hosts share their tracks
    /// may meet (the Kansai Airport Line leaves the Hanwa Line's some 200 m
    /// past Hineno's platforms).
    static let corridorChainReach = 1_000 * RealLineAcquisition.metre

    /// Decision 2386: every stretch of `line` laid along `path` that runs on
    /// another line's track, in the line's order, each clear of the one
    /// before (``corridorPlan(for:chain:runs:path:spans:busy:second:spread:ramp:railways:frame:traces:)``).
    /// Hosts joined to each other are run over as one; where that does not
    /// fit, each alone; and a stretch that ends past a station it calls at,
    /// where its own track cannot begin past it, ends before it, the line's
    /// platforms there its own.
    func corridorPlans(
        for line: RealBranchLine, runs: RealLineRuns, path: WorldPath, spans: [ClosedRange<Double>], busy: [ClosedRange<Double>],
        second: (a: Double, b: Double), spread: (Double) -> Double, ramp: Double, railways: RealRailways, frame: RealWorldFrame, traces: RealRailwayTraces
    ) -> [CorridorPlan] {
        guard sharesCorridors, line.isDoubleTrack else { return [] }
        let owned = Self.corridorSpecs(of: line.id).filter { spec in
            (world.blockSections || spec.sharesUnderSimpleRules) && spec.tracks == 2 && Self.standsAside(on: spec.host, in: world)
                && Self.hasTracks(for: spec, in: world)
                && RealBranchLine.keepsRight(realLine: spec.host) == line.keepsRight && world.acquisition(of: spec.host)?.track?.isEmpty == false
        }
        guard !owned.isEmpty else { return [] }
        func plan(_ chain: [SharedCorridorSpec]) -> CorridorPlan? {
            corridorPlan(
                for: line, chain: chain, runs: runs, path: path, spans: spans, busy: busy, second: second, spread: spread, ramp: ramp,
                railways: railways, frame: frame, traces: traces
            )
        }
        var plans: [CorridorPlan] = []
        func add(_ chain: [SharedCorridorSpec]) -> Bool {
            guard let found = plan(chain) ?? chain.last?.leavingBeforeItsLastCall.flatMap({ plan(chain.dropLast() + [$0]) }),
                  plans.last.map({ $0.to < found.from }) ?? true else { return false }
            plans.append(found)
            return true
        }
        let chains = Self.corridorChains(owned) { host, next, station in
            guard let point = Self.realPoint(of: station, system: line.system, railways: railways, frame: frame) else { return false }
            return corridorHostsMeet(host, next, at: point)
        }
        for chain in chains where !add(chain) && chain.count > 1 {
            for spec in chain { _ = add([spec]) }
        }
        return plans
    }

    /// Decision 1281: the stretch of `line` laid along `path` that runs
    /// on another line's track (``SharedCorridorSpec/declared(of:)``), with
    /// that line the company's: from past the station it comes onto the
    /// track after (`spans`, its stations' stretches by stop) to where
    /// their drawn ways part (or to the line's end when `diverge == .lineEnd`),
    /// each end at the first place along that the other line has just its
    /// two tracks abreast, an offset the two can be joined over and track
    /// that may be cut. `nil` for a line with no such stretch, one whose
    /// other line is not the company's, where the stretch holds something
    /// of the line's own (`busy`, and its stations), or where no junction
    /// fits: the line is then laid on a way of its own, as before the decision.
    ///
    /// Decision 2386: over one host after another (`chain`), onto the first's
    /// track and off the last's; and with stations it calls at on the way
    /// (``SharedCorridorSpec/calls``), at the hosts' platforms. A stretch that
    /// begins with the line (``SharedCorridorSpec/Junction/lineStart``) has no
    /// line on sale and is laid on a way of its own.
    private func corridorPlan(
        for line: RealBranchLine, chain: [SharedCorridorSpec], runs: RealLineRuns, path: WorldPath, spans: [ClosedRange<Double>], busy: [ClosedRange<Double>],
        second: (a: Double, b: Double), spread: (Double) -> Double, ramp: Double, railways: RealRailways, frame: RealWorldFrame, traces: RealRailwayTraces
    ) -> CorridorPlan? {
        guard let spec = chain.first, let last = chain.last,
              let own = drawnWayAndStops(of: line.id, frame: frame, railways: railways, traces: traces) else { return nil }
        let clear = Double(line.platformLength(real: world.realCarLengths)) / 2 + RealWorldDemo.platformMargin
        var solutions: [SharedCorridor.Solution] = []
        for each in chain {
            guard let other = drawnWayAndStops(of: each.host, frame: frame, railways: railways, traces: traces) else { return nil }
            let solution = SharedCorridor.solve(
                each, line: DrawnLine(path: own.way, stops: Array(zip(own.runs.stops, own.points))),
                host: DrawnLine(path: other.way, stops: Array(zip(other.runs.stops, other.points))),
                reach: each.together.map { $0 * RealLineAcquisition.metre } ?? Self.corridorTogether, clear: clear
            )
            guard solution.issues.isEmpty else { return nil }
            solutions.append(solution)
        }
        let gap = RealWorldDemo.shortestEdge
        let from: Double
        switch spec.merge {
        case .past(let name):
            guard let stop = runs.stops.firstIndex(of: name), spans.indices.contains(stop) else { return nil }
            from = spans[stop].upperBound + gap
        case .tracesMeet:
            guard let met = solutions.first?.merge else { return nil }
            let meets = path.nearest(met.point)
            guard meets.away <= 2 * Self.laneReach else { return nil }
            from = meets.along
        case .lineStart, .lineEnd, .before, .beyond: return nil
        }
        let lineEnds = last.diverge == .lineEnd
        let high: Double
        switch last.diverge {
        case .lineEnd: high = second.b - ramp - gap
        case .past(let name):
            // Past the station, as far as the two are drawn together.
            guard let stop = runs.stops.firstIndex(of: name), spans.indices.contains(stop) else { return nil }
            high = min(spans[stop].upperBound + Double(Self.corridorTries) * Self.corridorStep, second.b - ramp - gap)
        case .tracesMeet, .before, .beyond:
            guard let parting = solutions.last?.diverge else { return nil }
            let parts = path.nearest(parting.point)
            guard parts.away <= 2 * Self.laneReach else { return nil }
            high = min(parts.along, second.b - ramp - gap)
        case .lineStart: return nil
        }
        // The stops on the hosts' platforms, and what of the line's own is
        // laid at the others.
        let calls = Set(chain.flatMap(\.calls))
        let onHosts = Set(runs.stops.indices.filter { calls.contains(runs.stops[$0]) || lineEnds && $0 == runs.stops.count - 1 })
        func isClear(_ stretch: ClosedRange<Double>) -> Bool {
            !spans.enumerated().contains { !onHosts.contains($0.offset) && $0.element.overlaps(stretch) }
                && !busy.contains { range in
                    range.overlaps(stretch) && !onHosts.contains { spans[$0].lowerBound <= range.lowerBound && range.upperBound <= spans[$0].upperBound }
                }
                && onHosts.allSatisfy { stretch.lowerBound < spans[$0].lowerBound && (lineEnds || spans[$0].upperBound < stretch.upperBound) }
        }
        let samples = chain.map { TrackSamples(Set(world.acquisition(of: $0.host)?.track ?? []), outerPair: $0.onExpressPair, in: world) }
        guard let firstTracks = samples.first, let lastTracks = samples.last else { return nil }
        var cuts = CorridorCuts(in: world)
        func junction(at along: Double, onward: Bool, atNodes: Bool = false) -> CorridorJunction? {
            let first = path.point(at: along), tangent = path.tangent(at: along)
            func secondTrack(at place: Double) -> WorldVector {
                path.point(at: place) - path.tangent(at: place).normal * (HighSpeedDemo.trackOffset + spread(place))
            }
            // The second track's own way, which a ramp of its turns off the
            // first's.
            let ahead = secondTrack(at: along + RealLineAcquisition.metre) - secondTrack(at: along - RealLineAcquisition.metre)
            let found = Self.corridorJunction(
                of: onward ? spec : last, merging: onward, first: first, second: secondTrack(at: along), way: onward ? tangent : tangent.reversed,
                secondWay: onward ? ahead.unit : ahead.unit.reversed, tracks: onward ? firstTracks : lastTracks, isOnlyAtNodes: atNodes
            )
            guard let found, cuts.mayBeCut(near: found.onNear.at, far: found.onFar.at) else { return nil }
            return found
        }
        let low = max(from, second.a + ramp + gap)
        func search(_ spec: SharedCorridorSpec, onward: Bool, _ place: (Double) -> Double, within: (Double) -> Bool) -> (along: Double, junction: CorridorJunction)? {
            let step = spec.joinsByTurnouts ? Self.corridorTurnoutStep : Self.corridorStep
            let tries = spec.joinsByTurnouts ? Self.corridorTurnoutTries : Self.corridorTries
            // Decision 2305: first onto nodes the other's track has already,
            // which cuts no track a train is on or on its way over.
            // Decision 2612: nor a fast pair's, whose trains, a stop or two
            // in 20 km, are nearly always on their way over it.
            for atNodes in spec.joinsByTurnouts || spec.onExpressPair ? [true, false] : [false] {
                for tried in 0..<tries {
                    let along = place(Double(tried) * step)
                    guard within(along) else { break }
                    if let found = junction(at: along, onward: onward, atNodes: atNodes) { return (along, found) }
                }
            }
            return nil
        }
        guard let merge = search(spec, onward: true, { low + $0 }, within: { $0 < high }) else { return nil }
        if lineEnds {
            guard path.length > merge.along + Self.corridorLeast, isClear(merge.along...path.length) else { return nil }
            return CorridorPlan(chain: chain, tracks: samples, from: merge.along, to: path.length, merge: merge.junction, diverge: nil, onHosts: onHosts)
        }
        // Each of the line's tracks onto the same one of the other's at
        // both ends, and nothing of its own between them.
        guard let diverge = search(last, onward: false, { high - $0 }, within: { $0 > merge.along + Self.corridorLeast }),
              merge.junction.nearIsFirst == diverge.junction.nearIsFirst, isClear(merge.along...diverge.along) else { return nil }
        let isUnder = last.joinsByTurnouts && lanes[last.host]?.contains { $0.shared != nil } == true
        return CorridorPlan(
            chain: chain, tracks: samples, from: merge.along, to: diverge.along, merge: merge.junction, diverge: diverge.junction, onHosts: onHosts,
            under: isUnder ? Self.corridorUnder(lastTracks, along: path, past: diverge.along + Self.corridorTurnoutBeside) : []
        )
    }

    /// Decision 2386: the junction `spec` asks for: turnouts, where the two
    /// lines' tracks stand one's outside the other's, or the flying one.
    /// `merging`, where it comes onto the track.
    static func corridorJunction(
        of spec: SharedCorridorSpec, merging: Bool, first: WorldVector, second: WorldVector, way: WorldVector, secondWay: WorldVector,
        tracks: TrackSamples, isOnlyAtNodes: Bool = false
    ) -> CorridorJunction? {
        if spec.joinsByTurnouts {
            return corridorTurnouts(first: first, second: second, way: way, secondWay: secondWay, tracks: tracks, isOnlyAtNodes: isOnlyAtNodes)
        }
        if spec.onExpressPair {
            let atNodes = corridorJunction(first: first, second: second, way: way, tracks: tracks, atNodes: true)
            return atNodes ?? (isOnlyAtNodes ? nil : corridorJunction(first: first, second: second, way: way, tracks: tracks))
        }
        return corridorJunction(first: first, second: second, way: way, tracks: tracks, isBelow: merging && spec.mergesFromBelow)
    }

    /// Decision 2305: whether `spec`'s line leaves the other's track again
    /// between two stations, for platforms of its own.
    static func divergesBetweenStations(_ spec: SharedCorridorSpec) -> Bool {
        switch spec.diverge {
        case .tracesMeet, .before, .beyond: true
        case .lineStart, .lineEnd, .past: false
        }
    }

    /// Decision 2305: how far along a turnout onto the other's track is tried
    /// again and how many times, how far from that track the line's own is
    /// where it begins, and the lengths it is tried in: curves of some 700 to
    /// 2,000 m radius either way.
    static let corridorTurnoutStep = 20 * RealLineAcquisition.metre
    static let corridorTurnoutTries = 150
    static let corridorTurnoutApart = (4.6 * RealLineAcquisition.metre)...(10 * RealLineAcquisition.metre)
    static let corridorTurnoutLengths = [150, 200, 250].map { $0 * RealLineAcquisition.metre }
    /// Decision 2305: how far ahead a node of that track's own is one to end on.
    static let corridorTurnoutNodes = (140 * RealLineAcquisition.metre)...(380 * RealLineAcquisition.metre)
    /// Decision 2305: the widest curve a turnout may part from that track by.
    static let corridorTurnoutParts = 5_000 * RealLineAcquisition.metre
    /// Decision 2305: how far past a turnout the two lines' tracks may still
    /// lie nearer than ``crossingReach``: abreast, crossing nothing.
    static let corridorTurnoutBeside = 200 * RealLineAcquisition.metre

    /// Decision 2305: the junction of a line's two tracks, at `first` and
    /// `second` and running `way`, with the two of `tracks`, where one line's
    /// two stand outside the other's (``SharedCorridorSpec/joinsByTurnouts``):
    /// each comes onto the one of its own way across nothing. `nil` where they
    /// do not stand so (Nankai's track of a game saved before the decision,
    /// both on JR's right), or one may not be cut.
    /// Only onto nodes that track has already with `isOnlyAtNodes`.
    static func corridorTurnouts(
        first: WorldVector, second: WorldVector, way: WorldVector, secondWay: WorldVector, tracks: TrackSamples, isOnlyAtNodes: Bool = false
    ) -> CorridorJunction? {
        // The second track lies on the same side of the first in every line
        // (``RealWorldDemo/TrackPlan``).
        let secondSide = (second - first).dot(way.normal)
        func pair(abreastOf point: WorldVector) -> (first: (on: OnTrack, side: Double), second: (on: OnTrack, side: Double))? {
            let abreast = tracks.abreast(of: point, way: way, reach: corridorApart.upperBound).sorted { a, b in a.side < b.side }
            guard abreast.count == 2 else { return nil }
            return secondSide < 0 ? (first: abreast[1], second: abreast[0]) : (first: abreast[0], second: abreast[1])
        }
        guard let here = pair(abreastOf: first) else { return nil }
        let toFirst = here.first.side, toSecond = here.second.side - secondSide
        guard toFirst * toSecond < 0, corridorTurnoutApart.contains(abs(toFirst)), corridorTurnoutApart.contains(abs(toSecond)) else { return nil }
        // Whether a turnout's track, from `start` to `end` on the other's,
        // stays on its own side of that track, parting from it all the way
        // as a curve does: two tracks that near cross where either sways.
        func parts(from start: WorldVector, _ startWay: WorldVector, to end: OnTrack, isFirst: Bool) -> Bool {
            let reach = (end.point - start).length / 3
            let one = start + startWay * reach, other = end.point - end.way * reach
            let ownSide = isFirst ? toFirst : toSecond
            // Decision 2386: to where the two are too near their node to be
            // checked against each other.
            return (Array(stride(from: 0.05, to: 0.9, by: 0.05)) + Array(stride(from: 0.9, to: 1, by: 0.005))).allSatisfy { t in
                let u = 1 - t
                let point = start * (u * u * u) + one * (3 * u * u * t) + other * (3 * u * t * t) + end.point * (t * t * t)
                if t >= 0.9, (end.point - point).length <= Double(RailwayNetwork.junctionZone) { return true }
                guard let beside = pair(abreastOf: point) else { return false }
                let away = (end.point - point).length, side = isFirst ? beside.first.side : beside.second.side
                return side * ownSide > 0 && abs(side) >= away * away / (2 * corridorTurnoutParts)
            }
        }
        // Its own nodes ahead first, the nearest first.
        let nodes = tracks.edges.flatMap { edge in edge.plainEnds.map { WorldVector($0.at.plan) } }.filter { node in
            let ahead = node - here.first.on.point
            return corridorTurnoutNodes.contains(ahead.dot(here.first.on.way))
                && abs(ahead.dot(here.first.on.way.normal)) < abs(toFirst) + corridorTurnoutApart.upperBound
        }.sorted { ($0 - here.first.on.point).length < ($1 - here.first.on.point).length }
        let places = nodes.map { (point: $0, isNode: true) }
            + (isOnlyAtNodes ? [] : corridorTurnoutLengths).map { (point: here.first.on.point + here.first.on.way * $0, isNode: false) }
        for place in places {
            guard let there = pair(abreastOf: place.point), there.first.on.cuts, there.second.on.cuts,
                  !place.isNode || nodes.contains(there.first.on.point) && nodes.contains(there.second.on.point),
                  parts(from: first, way, to: there.first.on, isFirst: true), parts(from: second, secondWay, to: there.second.on, isFirst: false)
            else { continue }
            // Neither is the nearer: the first is called so.
            return CorridorJunction(nearIsFirst: true, height: here.first.on.at.z, over: [], onFar: there.first.on, under: [], onNear: there.second.on)
        }
        return nil
    }

    /// Decision 1281: how the track nearer the other line's passes over
    /// its two: 9 m over them (``TrackStructure/clearance`` and a
    /// metre), climbed and come down from in strides of 64 m, each
    /// following the other line's track, at 28 in 1000 over that track
    /// and no steeper than 34 in 1000 itself (under
    /// ``TrackProfile/maximumGrade``: west of Tsing Yi the Tung Chung
    /// Line climbs 25 in 1000 to the Lantau Link, and the ramp beside it
    /// gains on it by 9), in 24 strides at most; then a track's offset
    /// beyond the far one, and 80 m to turn onto it.
    static let corridorFlyover = (
        height: 9 * RealLineAcquisition.metre, stride: 64 * RealLineAcquisition.metre, strides: 24, grade: 0.028, steepest: 0.034,
        beside: HighSpeedDemo.trackOffset, turnout: 80 * RealLineAcquisition.metre
    )

    /// Decision 1281: a flying junction between a line's two tracks and
    /// another line's.
    struct CorridorJunction: Sendable {
        /// A node of a joining track and the way the track runs there.
        struct Via: Sendable {
            let at: WorldCoordinate
            let way: WorldVector
        }

        /// Whether the line's first track is the one nearer the other
        /// line's, which passes over its two.
        let nearIsFirst: Bool
        /// The height the line's own tracks come to the junction at: the
        /// other line's abreast of them.
        let height: Int64
        /// The nearer track's way on: up beside the further one, over
        /// the other line's two, down beyond them, onto its far one
        /// (`onFar`).
        let over: [Via]
        let onFar: OnTrack
        /// The further track's: on beside the climb, then across onto the
        /// near track (`onNear`).
        let under: [Via]
        let onNear: OnTrack
    }

    /// Decision 1281: the junction of a line's two tracks, at `first` and
    /// `second` and running `way` there, with the two tracks of `tracks`
    /// they run along (``corridorFlyover``, ``corridorCrossing``). `nil`
    /// where the other line has not just its two tracks abreast all the
    /// way, the tracks are not ``corridorApart``, or a place it joins at
    /// may not be cut.
    ///
    /// Decision 2386: with `isBelow`, for a line that comes up from under the
    /// other's viaduct (Haruka out of the cutting at Tennoji): its nearer
    /// track crosses under the other's two at the same clearance, then both
    /// climb to them, so nothing climbs over the viaduct first.
    ///
    /// Decision 2612: with `atNodes`, each track comes onto the other line's
    /// at a node that one has, at most ``corridorNodeReach`` further on than it
    /// would, so nothing of that line's is cut.
    static func corridorJunction(
        first: WorldVector, second: WorldVector, way: WorldVector, tracks: TrackSamples, isBelow: Bool = false, atNodes: Bool = false
    ) -> CorridorJunction? {
        guard let abreast = tracks.pair(abreastOf: first, way: way) else { return nil }
        let secondSide = (second - first).dot(way.normal)
        // Both of the line's tracks on one side of the other's.
        let fromFirst = abs(abreast.side), fromSecond = abs(abreast.side - secondSide)
        guard (abreast.side - secondSide) * abreast.side > 0 else { return nil }
        let nearIsFirst = fromFirst < fromSecond
        let apart = min(fromFirst, fromSecond), spacing = abs(secondSide)
        guard corridorApart.contains(apart) else { return nil }
        typealias Place = (lane: WorldVector, way: WorldVector, near: OnTrack, far: OnTrack, inward: WorldVector, between: Double)
        // The other line's tracks `distance` on, and the place in the
        // nearer track's lane abreast of them.
        func on(from: (lane: WorldVector, way: WorldVector), _ distance: Double) -> Place? {
            var at = from, left = distance, place: Place?
            repeat {
                let step = min(left, corridorFlyover.stride)
                guard let pair = tracks.pair(abreastOf: at.lane + at.way * step, way: at.way) else { return nil }
                let along = pair.near.way, across = pair.far.point - pair.near.point
                let inward = (across - along * across.dot(along)).unit
                place = (pair.near.point - inward * apart, along, pair.near, pair.far, inward, pair.apart)
                at = (pair.near.point - inward * apart, along)
                left -= step
            } while left > 0.5
            return place
        }
        // A ramp's nodes from `from` on, a stride apart, each with how
        // far over the other line's track there (`up`, from none to the
        // flyover's height) or down toward it: no more a stride than its
        // own grade allows, less what the other line's track rises or
        // falls by under it.
        func ramp(from: Place, up: Bool) -> [(place: Place, over: Double)]? {
            let fly = corridorFlyover
            var nodes: [(place: Place, over: Double)] = [], last = from, left = fly.height
            while left > 0 {
                guard nodes.count < fly.strides, let next = on(from: (last.lane, last.way), fly.stride) else { return nil }
                let rise = Double((up ? next.near.at.z - last.near.at.z : last.far.at.z - next.far.at.z))
                left -= min(left, max(0, min(fly.grade * fly.stride, fly.steepest * fly.stride - rise)))
                nodes.append((next, up ? fly.height - left : left))
                last = next
            }
            return nodes
        }
        func raised(_ point: WorldVector, _ z: Int64, by height: Double = 0) -> WorldCoordinate {
            WorldCoordinate(x: Int64(point.x.rounded()), y: Int64(point.y.rounded()), z: z + Int64(height))
        }
        let half = corridorCrossing.halfTangent, fly = corridorFlyover
        guard let start = on(from: (nearIsFirst ? first : second, way), 0) else { return nil }
        if isBelow {
            // A ramp's nodes from `from` on, each with how far under the
            // other line's track there, the last level with it.
            func rise(from: Place, along track: (Place) -> OnTrack) -> [(place: Place, under: Double)]? {
                var nodes: [(place: Place, under: Double)] = [], last = from, left = fly.height
                while left > 0 {
                    guard nodes.count < fly.strides, let next = on(from: (last.lane, last.way), fly.stride) else { return nil }
                    let climbs = Double(track(next).at.z - track(last).at.z)
                    left -= min(left, max(0, min(fly.grade * fly.stride, fly.steepest * fly.stride - climbs)))
                    nodes.append((next, left))
                    last = next
                }
                return nodes
            }
            guard let under = on(from: (start.lane, start.way), apart / half),
                  let beyond = on(from: (under.lane, under.way), (under.between + fly.beside) / half),
                  let farClimb = rise(from: beyond, along: \.far), let head = farClimb.last?.place,
                  let turns = on(from: (head.lane, head.way), fly.turnout), turns.far.cuts,
                  let nearClimb = rise(from: start, along: \.near), let top = nearClimb.last?.place,
                  let across = on(from: (top.lane, top.way), apart / half),
                  let joins = on(from: (across.lane, across.way), across.between / half), joins.near.cuts else { return nil }
            func crossing(_ place: Place) -> WorldVector { (place.way * corridorCrossing.cosine + place.inward * corridorCrossing.sine).unit }
            return CorridorJunction(
                nearIsFirst: nearIsFirst, height: start.near.at.z - Int64(fly.height),
                over: [
                    .init(at: raised(under.near.point, under.near.at.z, by: -fly.height), way: crossing(under)),
                    .init(at: raised(beyond.far.point + beyond.inward * fly.beside, beyond.far.at.z, by: -fly.height), way: beyond.way),
                ] + farClimb.map { .init(at: raised($0.place.far.point + $0.place.inward * fly.beside, $0.place.far.at.z, by: -$0.under), way: $0.place.way) },
                onFar: turns.far,
                under: nearClimb.map { .init(at: raised($0.place.lane - $0.place.inward * spacing, $0.place.near.at.z, by: -$0.under), way: $0.place.way) }
                    + [.init(at: raised(across.near.point - across.inward * spacing, across.near.at.z), way: crossing(across))],
                onNear: joins.near
            )
        }
        // Decision 2612: the first node of the other line's `track` from `least`
        // on past `place`, no further than ``corridorNodeReach``, and no other
        // within `turn` short of it, which the joining track would pass too
        // near: how far on.
        func node(past place: Place, _ least: Double, turn: Double, on track: (Place) -> OnTrack) -> Double? {
            let here = track(place)
            let ends = tracks.edges.flatMap { edge in edge.plainEnds.map { WorldVector($0.at.plan) } }
            let ahead = ends.map { (point: $0, along: ($0 - here.point).dot(here.way)) }
                .filter { $0.along >= least && $0.along <= least + corridorNodeReach }.sorted { $0.along < $1.along }
            for candidate in ahead {
                // The way bends on the stretch: once more from abreast of it.
                guard let near = on(from: (place.lane, place.way), candidate.along) else { continue }
                let distance = candidate.along + (candidate.point - track(near).point).dot(track(near).way)
                guard distance >= least, let there = on(from: (place.lane, place.way), distance), track(there).cuts,
                      (track(there).point - candidate.point).length < 1 else { continue }
                let isAlone = !ends.contains { other in
                    let apart = candidate.point - other, short = apart.dot(track(there).way)
                    return short > 1 && short < turn && abs(apart.dot(track(there).way.normal)) < 2 * RealLineAcquisition.metre
                }
                if isAlone { return distance }
            }
            return nil
        }
        // Decision 2612: the places a stride apart along the lane from `place`
        // as far as `distance` on, the last there; none for less than half one.
        func along(_ place: Place, _ distance: Double) -> [Place]? {
            let count = Int((distance / fly.stride).rounded())
            var places: [Place] = [], last = place
            for _ in 0..<max(0, count) {
                guard let next = on(from: (last.lane, last.way), distance / Double(count)) else { return nil }
                places.append(next)
                last = next
            }
            return places
        }
        guard let climb = ramp(from: start, up: true), let top = climb.last?.place else { return nil }
        guard let crest = on(from: (top.lane, top.way), apart / half) else { return nil }
        // Decision 2612: the further track comes across its own distance from
        // the near one, which with four tracks is not the far one's from it.
        let turn = (tracks.isOuterPair ? spacing : crest.between) / half
        var onto = crest, beside: [Place] = []
        if atNodes {
            guard let distance = node(past: top, apart / half + turn, turn: turn, on: \.near), let there = on(from: (top.lane, top.way), distance - turn),
                  let places = along(top, distance - turn - apart / half) else { return nil }
            (onto, beside) = (there, places)
        }
        guard let joins = on(from: (onto.lane, onto.way), turn), joins.near.cuts else { return nil }
        guard let beyond = on(from: (crest.lane, crest.way), (crest.between + fly.beside) / half) else { return nil }
        guard let descent = ramp(from: beyond, up: false), let foot = descent.last?.place else { return nil }
        var outside: [Place] = []
        var turns = on(from: (foot.lane, foot.way), fly.turnout)
        if atNodes {
            guard let distance = node(past: foot, fly.turnout, turn: fly.turnout, on: \.far), let places = along(foot, distance - fly.turnout) else { return nil }
            (turns, outside) = (on(from: (foot.lane, foot.way), distance), places)
        }
        guard let turns, turns.far.cuts else { return nil }
        func across(_ place: Place) -> WorldVector { (place.way * corridorCrossing.cosine + place.inward * corridorCrossing.sine).unit }
        let crossing = across(crest)
        return CorridorJunction(
            nearIsFirst: nearIsFirst, height: start.near.at.z,
            over: climb.map { .init(at: raised($0.place.lane, $0.place.near.at.z, by: $0.over), way: $0.place.way) } + [
                .init(at: raised(crest.near.point, crest.near.at.z, by: fly.height), way: crossing),
                .init(at: raised(beyond.far.point + beyond.inward * fly.beside, beyond.far.at.z, by: fly.height), way: beyond.way),
            ] + descent.map { .init(at: raised($0.place.far.point + $0.place.inward * fly.beside, $0.place.far.at.z, by: $0.over), way: $0.place.way) }
                + outside.map { .init(at: raised($0.far.point + $0.inward * fly.beside, $0.far.at.z), way: $0.way) },
            onFar: turns.far,
            under: (climb.map(\.place) + beside).map { .init(at: raised($0.lane - $0.inward * spacing, $0.near.at.z), way: $0.way) } + [
                .init(at: raised(onto.near.point - onto.inward * spacing, onto.near.at.z), way: across(onto)),
            ],
            onNear: joins.near
        )
    }

    /// Decision 1281: `preferences`, those of a line calling at `stops`,
    /// with each leg into a station that has another line's platforms
    /// too given the line's other platforms there as a list (decision
    /// 740), so its trains stop only at their own. With no list a train
    /// whose platform is taken stops at any free one of the station
    /// (decision 57), and once two lines' tracks are joined that is the
    /// other line's across the station: a Tung Chung Line train into
    /// Tsing Yi's Airport Express platform ran on up that line's track
    /// to its terminus, and a day had 83 runs late.
    ///
    /// Decision 1336: a lane's legs (decision 1304) take the platforms of
    /// their own lane's legs only, the legs of no lane those of no lane's:
    /// a fast train whose platform is taken is not listed the stopping
    /// trains' across the island. With no lanes, as every line has been,
    /// one list a station as before.
    ///
    /// Decision 2305: into the end of the line every leg names the one
    /// platform, so there is no other in the legs to list. Those of the
    /// station on `track`, the line's own, are listed then: a Nankai
    /// train into Kansai Airport whose platform was taken stood in JR's
    /// and held the Haruka up for half an hour. None for the other lines
    /// joined, which are as they were.
    static func keptToOwnPlatforms(
        _ preferences: [LineRoutePreference], stops: [StationID], on track: Set<TrackEdgeID> = [], in network: RailwayNetwork
    ) -> [LineRoutePreference] {
        struct Into: Hashable {
            let stop: Int
            let lane: RunLane?
        }
        var own: [Into: [TrackPlatform]] = [:]
        for preference in preferences {
            let into = Into(stop: preference.to, lane: preference.lane)
            for platform in [preference.platform] + preference.alternates where own[into]?.contains(platform) != true {
                own[into, default: []].append(platform)
            }
        }
        return preferences.map { preference in
            guard preference.alternates.isEmpty, stops.indices.contains(preference.to), let mine = own[Into(stop: preference.to, lane: preference.lane)],
                  network.platforms(of: stops[preference.to]).contains(where: { !mine.contains($0) }) else { return preference }
            var others = mine.filter { $0 != preference.platform }
            if others.isEmpty {
                others = network.platforms(of: stops[preference.to]).filter { $0 != preference.platform && track.contains($0.edge) }
            }
            guard !others.isEmpty else { return preference }
            return LineRoutePreference(
                from: preference.from, to: preference.to, tracks: preference.tracks, platform: preference.platform,
                alternates: Array(others.prefix(LineRoutePreference.maximumAlternates)), lane: preference.lane
            )
        }
    }

    /// Decision 1397: both ends search the same uncut network. Only the
    /// funded starting value is shared. No trial sees an earlier cut.
    ///
    /// Decision 1889: a trial only asks whether the cut is refused, which
    /// never depends on the passengers, so it is a
    /// ``GameWorld/trackPreviewCopy()``. On a ``GameWorld/pricingCopy()``
    /// every trial went through every line's trains and every waiting
    /// group after its cut.
    struct CorridorCuts {
        private let world: GameWorld
        private let pricingCopy: (GameWorld) -> GameWorld
        private lazy var funded = pricingCopy(world)
        private lazy var nodes = Set(world.network.nodes.map(\.position))

        init(in world: GameWorld, pricingCopy: @escaping (GameWorld) -> GameWorld = { $0.trackPreviewCopy() }) {
            self.world = world
            self.pricingCopy = pricingCopy
        }

        // A cubic stays inside its control points' box. Include the full
        // metre on either side, even at another height. Keep network order
        // for ties. New edges after a split have no box and are always read.
        private lazy var reach: [TrackEdgeID: PlanRect] = {
            let margin = Int64(RealLineAcquisition.metre)
            var boxes: [TrackEdgeID: PlanRect] = [:]
            for edge in world.network.edges {
                guard let a = world.network.node(edge.from)?.position, let b = world.network.node(edge.to)?.position else { continue }
                var lowX = min(a.x, b.x), highX = max(a.x, b.x)
                var lowY = min(a.y, b.y), highY = max(a.y, b.y)
                if case .cubic(let c, let d) = edge.curve {
                    lowX = min(lowX, c.x, d.x)
                    highX = max(highX, c.x, d.x)
                    lowY = min(lowY, c.y, d.y)
                    highY = max(highY, c.y, d.y)
                }
                boxes[edge.id] = PlanRect(minX: lowX - margin, minY: lowY - margin, maxX: highX + margin, maxY: highY + margin)
            }
            return boxes
        }()

        mutating func mayBeCut(near: WorldCoordinate, far: WorldCoordinate) -> Bool {
            let cutNear = !nodes.contains(near)
            guard cutNear || !nodes.contains(far) else { return true }
            guard let first = RealLineLaying.edge(under: cutNear ? near : far, in: world, reach: reach),
                  [nil, true].contains(world.trackEdgeSplitRefusal(first.edge, at: first.distance).map(RealLineLaying.isOnANamedWalk)) else { return false }
            var trial = funded
            guard (try? RealLineLaying.splitKeepingWalks(first.edge, at: first.distance, in: &trial)) != nil else { return false }
            // The near split may have supplied the node or replaced the
            // edge under the far point. Only this network can decide it.
            if !cutNear || trial.network.nodes.contains(where: { $0.position == far }) { return true }
            guard let second = RealLineLaying.edge(under: far, in: trial, reach: reach) else { return false }
            return (try? RealLineLaying.splitKeepingWalks(second.edge, at: second.distance, in: &trial)) != nil
        }
    }

    /// Decision 1281: the two pieces of `junction`, from the line's own
    /// tracks' nodes `first` (node `firstAt` of its first piece, the track
    /// running `firstWay` there toward the junction) and `second`, each
    /// ending on the other line's track. Laid as `like` is (its
    /// structure), the further track's first.
    static func corridorPieces(
        _ junction: CorridorJunction, first: (at: WorldCoordinate, way: WorldVector, node: RealLineAcquisition.NodeAt),
        second: (at: WorldCoordinate, way: WorldVector, node: RealLineAcquisition.NodeAt), like: RealLineAcquisition.Piece
    ) -> [RealLineAcquisition.Piece]? {
        let near = junction.nearIsFirst ? first : second, far = junction.nearIsFirst ? second : first
        func piece(from start: (at: WorldCoordinate, way: WorldVector, node: RealLineAcquisition.NodeAt), by via: [CorridorJunction.Via], to end: OnTrack) -> RealLineAcquisition.Piece? {
            let stations = [CorridorJunction.Via(at: start.at, way: start.way)] + via + [CorridorJunction.Via(at: end.at, way: end.way)]
            var curves: [TrackCurve] = [], distances: [Double] = [0], ground = stations.map(\.at.plan)
            for (a, b) in zip(stations, stations.dropFirst()) {
                let from = WorldVector(a.at.plan), to = WorldVector(b.at.plan), reach = (to - from).length / 3
                let curve = TrackCurve.cubic((from + a.way * reach).plan, (to - b.way * reach).plan)
                guard reach > 0, let geometry = TrackGeometry(from: a.at, to: b.at, curve: curve) else { return nil }
                curves.append(curve)
                distances.append((distances.last ?? 0) + Double(geometry.length))
                ground += NetworkBuilding.groundCover(of: geometry)
            }
            var laid = RealLineAcquisition.Piece(
                nodes: stations.map(\.at), start: start.node, end: nil, curves: curves, distances: distances,
                structure: like.structure, together: false, ground: ground
            )
            laid.crossings = [stations.count - 1]
            laid.mountain = like.mountain
            return laid
        }
        guard let outer = piece(from: far, by: junction.under, to: junction.onNear),
              let inner = piece(from: near, by: junction.over, to: junction.onFar) else { return nil }
        return [outer, inner]
    }
}
