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

    /// Decision 1255: the point of the company's track `among` nearest
    /// `point`, at the track's height, the way the track runs there (as
    /// its edge is drawn), and its edge; `nil` within a junction's reach
    /// of either of the edge's ends, or more than 3 m off.
    static func onTrack(nearest point: WorldVector, among edges: Set<TrackEdgeID>, in world: GameWorld) -> (at: WorldCoordinate, way: WorldVector, edge: TrackEdgeID)? {
        var best: (distance: Double, at: WorldCoordinate, way: WorldVector, edge: TrackEdgeID, chainage: Int64, length: Int64)?
        for id in edges {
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
            let platforms = platformsAtJoinedEnd(station: first, line: other, in: world)
            guard let platform = platforms.first else { throw .invalidTrackGeometry }
            let end = stations.count - 1
            var routes = [LineRoutePreference(from: end - 1, to: end, platform: platform, alternates: Array(platforms.dropFirst()))]
            // Leaving it, the way keeping left where its own two tracks
            // start: the second a few metres longer on a curve, the
            // shortest way (``GameWorld/preferredPath(from:preference:length:)``
            // without a walk) took the trains of both ways along the
            // first, head on. With the walk named, a train joins it on
            // the lead (decision 228), and the plan's way under block
            // sections keeps left too.
            if let leaving = leavingWalk(from: joins.at, off: joins.line, to: stations[1], leg: (end, end - 1), in: world) { routes.append(leaving) }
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
            routes.append(LineRoutePreference(from: i, to: j, tracks: route.tracks, platform: route.platform, alternates: route.alternates))
        }
        return routes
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
    static func continuingNode(
        at point: WorldVector, toward next: WorldVector, on track: Set<TrackEdgeID>? = nil, in world: GameWorld
    ) -> (station: StationID, node: WorldCoordinate, way: WorldVector)? {
        guard let station = world.stations
            .filter({ !$0.isDepot && (WorldVector($0.location) - point).length <= RealLineAcquisition.junctionReach })
            .min(by: { (WorldVector($0.location) - point).length < (WorldVector($1.location) - point).length })
        else { return nil }
        let centre = WorldVector(station.location)
        // Only `track`'s where given (the line run onto's): Hakata's
        // subway lines, bought before, end there too, the Nanakuma Line's
        // tunnel pointing on toward Kokura.
        let platformEdges = Set(world.network.platforms(of: station.id).map(\.edge).filter { track?.contains($0) ?? true })
        guard !platformEdges.isEmpty else { return nil }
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
            guard away < best?.away ?? .infinity, reachesPlatform(from: node.id) else { continue }
            best = (node.position, way, away)
        }
        return best.map { (station.id, $0.node, $0.way) }
    }

    /// SANYO-HAKATA-SHARED: how far from its station's point the track
    /// run out past its platforms may end, for
    /// ``continuingNode(at:toward:in:)``: past a high-speed end's deepest
    /// loops and its run-on (Hakata's ends 559 m out).
    static let continuingReach = 800 * RealLineAcquisition.metre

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
        let chosen = right.count >= left.count ? right : left
        return chosen.sorted { abs($0.side) < abs($1.side) }.prefix(LineRoutePreference.maximumAlternates + 1).map(\.platform)
    }

    /// SHALUN-ONE-ISLAND: another line whose trains stop at a platform on
    /// the track bought with line `id` (the Blue Coast Line's at the Green
    /// Mountain Line's stations), if any.
    static func lineRunning(onTrackOf id: LineID, in world: GameWorld) -> ServiceLine? {
        guard let track = world.acquisitions.first(where: { $0.line == id })?.track.map(Set.init), !track.isEmpty else { return nil }
        return world.lines.first { other in
            other.id != id && (other.routePreferences + other.patterns.flatMap(\.routePreferences)).contains { route in
                track.contains(route.platform.edge)
            }
        }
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
    static func flatCrossing(of path: WorldPath, with crossed: TrackEdgeID, in world: GameWorld) -> (along: Double, at: WorldCoordinate)? {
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
                if let found = crossing(of: path, segment: index, with: edge, in: world) { return found }
            }
        }
        return nil
    }

    /// Where segment `index` of `path` meets edge `crossed`: `nil` where
    /// it does not, `.some(nil)` where it meets it but may not cross it
    /// there, else the crossing.
    private static func crossing(
        of path: WorldPath, segment index: Int, with crossed: TrackEdgeID, in world: GameWorld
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
            // At a plain node of the track's already (bought again).
            for (end, id) in [(Int64(0), edge.from), (track.length, edge.to)] where abs(chainage - end) < GameWorld.minimumSplitPiece {
                guard let node = world.network.node(id), node.ends.count == 2,
                      (WorldVector(node.position.plan) - point).length <= RealLineAcquisition.metre else { return .some(nil) }
                return (along, node.position)
            }
            return (along, WorldCoordinate(x: Int64(point.x.rounded()), y: Int64(point.y.rounded()), z: track.height(at: chainage)))
        }
        return nil
    }

    /// GRADE-CROSSING-SHALUN: the edge of `world` that a node of a piece
    /// at `position` (``RealLineAcquisition/Piece/crossings``) stands on,
    /// and how far along it: the one passing nearest, within a metre.
    static func edge(under position: WorldCoordinate, in world: GameWorld) -> (edge: TrackEdgeID, distance: Int64)? {
        let point = WorldVector(position.plan)
        var best: (edge: TrackEdgeID, distance: Int64, away: Double)?
        for edge in world.network.edges {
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
        return piece
    }
}
