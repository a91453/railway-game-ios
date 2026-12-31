import GameCore

// Decision 1052: a viaduct's pier keeps off the roads.
//
// A pier stood every span along its viaduct wherever that fell (decision
// 407), and nothing asked what lay under it: where a road crosses under the
// line, or the line runs over a road, piers stood in the lanes with the
// traffic driving through them (the road audit of 2026-11-29: 25 in a
// lane in its 21 scenes, the Wenhu Line's along Muzha Road and Xinguang
// Road, the Danhai light rail's, the South Island Line's).
//
// Now each pier (a pair's one pier under their middle) is asked of the
// roads on the ground before it stands
// (``Map3DScene/Builder/addPiers(_:of:)``):
//
// 1. clear of every carriageway: as it was;
// 2. in one: moved along its own line, the nearest place either way within
//    ``Map3DPierRoads/slide`` of a span where its foot is clear (a real
//    viaduct's spans are set out round the roads under it the same way);
// 3. nowhere clear that near (the line runs along over the road, or
//    crosses it too slantwise): beside the road, within
//    ``Map3DViaduct/asideReach`` of the line's middle, under a cap widened
//    to reach the girders (a hammerhead); or, the road wider than that,
//    a portal, a leg each side of the road at
//    the nearest clear place across the line, within
//    ``Map3DPierRoads/portalReach``, and a beam across between them at the
//    girders' own height, which they frame into (a real portal's integral
//    crosshead), so the road keeps the clearance the girders give it;
// 4. no room for that either: as it was.
//
// A pavement is not a carriageway: piers stand on pavements as real ones
// do. Each pier that was in a road is registered with the crossings
// (``Map3DCrossings/Kind/pierOnRoad``), the track having given way or
// neither. Presentation only: the track, GameCore, the saves and the
// golden scenarios are untouched.

/// Decision 1052: the carriageways of the roads on the ground near a
/// scene's piers, found by where they are.
struct Map3DPierRoads: Sendable {
    typealias Point = Map3DBaseMap.Point

    /// A stretch of a road's middle line and half its carriageway, metres.
    struct Lane: Sendable {
        let a: Point
        let b: Point
        let half: Double
    }

    private(set) var lanes: [Lane] = []
    private(set) var cells: [Map3DScene.ChunkKey: [Int]] = [:]

    var isEmpty: Bool { lanes.isEmpty }

    static let cell: Double = 32
    /// How far a carriageway's stretch is looked for round a point,
    /// metres: past the largest foot's reach (decision 1417: a wall pier
    /// under tracks ``Map3DViaducts/sharedPierSpread`` apart, 8.6 m; a
    /// foot within 6 m finds the roads it did).
    static let pad: Double = 9
    /// How far a pier's foot keeps off a carriageway's edge, metres.
    static let clear: Double = 0.1
    /// How far along its line a pier may be moved off a road, as a share
    /// of its span: two neighbours moved towards each other still stand
    /// 0.4 of a span apart, and the longest span is 1.3.
    static let slide: Float = 0.3
    /// How far along the line each next place tried lies, metres.
    static let slideStep: Float = 1
    /// How far out from the line's middle a portal's leg may stand,
    /// metres: a beam of twice that carries a trunk road and its
    /// pavements under it.
    static let portalReach: Float = 16
    /// A portal leg's half width, metres.
    static let leg: Float = 0.8
    /// A wall pier's cap where it has none of its own and stands to one
    /// side, metres deep.
    static let beam: Float = 1.6
    /// How far under the girders' bottom a portal's beam reaches, metres:
    /// enough that the two do not lie in one plane.
    static let beamDrop: Float = 0.05
    /// The shortest a portal's legs stand under its beam, metres.
    static let shortestLeg: Float = 1

    static func key(_ x: Double, _ z: Double) -> Map3DScene.ChunkKey {
        Map3DScene.ChunkKey(column: Int((x / cell).rounded(.down)), row: Int((z / cell).rounded(.down)))
    }

    mutating func add(_ a: Point, _ b: Point, half: Double) {
        let pad = half + Self.pad
        let low = Self.key(min(a.x, b.x) - pad, min(a.z, b.z) - pad), high = Self.key(max(a.x, b.x) + pad, max(a.z, b.z) + pad)
        for row in low.row...high.row {
            for column in low.column...high.column { cells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(lanes.count) }
        }
        lanes.append(Lane(a: a, b: b, half: half))
    }

    /// How far into a carriageway a foot at scene point `p` reaches,
    /// metres: a box `halfAlong` by `halfAcross` each way from its middle,
    /// its length along level unit `forward`; the deepest of the roads it
    /// is in, `nil` when it keeps ``clear`` of them all.
    func depth(of p: Map3DPoint, forward: Map3DPoint, halfAlong: Float, halfAcross: Float) -> Double? {
        let at = Point(x: Double(p.x), z: Double(p.z))
        var deepest: Double?
        for index in cells[Self.key(at.x, at.z)] ?? [] {
            let lane = lanes[index]
            let on = Map3DRoadBridges.nearest(at, lane.a, lane.b)
            // The foot's reach towards the road: its box's, seen along
            // the way from the road's middle line to it.
            var reach = Double(max(halfAlong, halfAcross))
            if on.distance > 1e-6 {
                let nx = (at.x - on.point.x) / on.distance, nz = (at.z - on.point.z) / on.distance
                reach = abs(nx * Double(forward.x) + nz * Double(forward.z)) * Double(halfAlong)
                    + abs(-nx * Double(forward.z) + nz * Double(forward.x)) * Double(halfAcross)
            }
            let into = lane.half + reach + Self.clear - on.distance
            if into > 0, into > (deepest ?? 0) { deepest = into }
        }
        return deepest
    }
}

extension Map3DViaduct.Pier {
    /// Decision 1052: half its foot along the line and across it, metres,
    /// under tracks `spread` apart. Decision 1417: under `tracks` of them,
    /// three or four, a column's and a round column's wider by
    /// ``widening(spread:tracks:)``. Decision 2392: tall piers (> 12 m column)
    /// scale their foot to match ``Map3DViaduct/tallPierScale(columnHeight:)``.
    func foot(spread: Float, tracks: Int = 2, columnHeight: Float = 0) -> (along: Float, across: Float) {
        let tallScale = Map3DViaduct.tallPierScale(columnHeight: columnHeight)
        switch self {
        case let .wall(along, across, _): return (along * tallScale / 2, (across + spread) / 2)
        case let .column(along, across, _):
            let colScale = 1 + (tallScale - 1) * 0.7
            return (along * colScale / 2, (across * colScale + Self.widening(spread: spread, tracks: tracks)) / 2)
        case let .round(radius, _):
            let scaled = radius * tallScale
            return (scaled, scaled + Self.widening(spread: spread, tracks: tracks) / 2)
        }
    }

    /// Decision 1417: how much wider than a pair's a column stands under
    /// `tracks` tracks, three or four, whose outermost two are `spread`
    /// apart, metres: what that is past the furthest a pair lies apart
    /// (``Map3DViaduct/neighbourReach``), so its head or cap reaches no
    /// further past it than a pair's does. Nothing under one track or a
    /// pair, however far apart.
    static func widening(spread: Float, tracks: Int) -> Float {
        tracks > 2 ? max(spread - Map3DViaduct.neighbourReach, 0) : 0
    }
}

extension Map3DViaducts {
    /// Decision 1052: the point `distance` metres further along `line`
    /// than where it passes nearest `p` (back when negative), seen from
    /// above, and the way the line runs there; `nil` past its ends.
    static func point(along line: [Map3DPoint], from p: Map3DPoint, by distance: Float) -> (point: Map3DPoint, forward: Map3DPoint)? {
        guard line.count > 1 else { return nil }
        var travelled: [Float] = [0]
        var nearest: (gap: Float, at: Float)?
        for index in 1..<line.count {
            let a = line[index - 1], b = line[index]
            let step = Map3DPoint(b.x - a.x, 0, b.z - a.z), length = step.length
            travelled.append(travelled[index - 1] + length)
            guard length > 0 else { continue }
            let share = min(max(Map3DPoint(p.x - a.x, 0, p.z - a.z).dot(step) / (length * length), 0), 1)
            let gap = Map3DPoint(a.x + step.x * share - p.x, 0, a.z + step.z * share - p.z).length
            if gap < (nearest?.gap ?? .infinity) { nearest = (gap, travelled[index - 1] + share * length) }
        }
        guard let nearest else { return nil }
        let wanted = nearest.at + distance
        guard wanted >= 0, wanted <= travelled[travelled.count - 1] else { return nil }
        var index = 1
        while index < line.count - 1, travelled[index] < wanted { index += 1 }
        let a = line[index - 1], b = line[index], span = travelled[index] - travelled[index - 1]
        guard span > 0 else { return nil }
        return (a + (b - a) * ((wanted - travelled[index - 1]) / span), b - a)
    }
}

extension Map3DScene.Builder {
    /// Decision 1052: the carriageways of the roads on the ground (the
    /// base map's, or the seeded streets) within reach of `piers`.
    func pierRoads(near piers: [Map3DViaducts.Pier]) -> Map3DPierRoads {
        var roads = Map3DPierRoads()
        let lines = state.baseMap.roadLines, kinds = state.baseMap.roadKinds, decks = state.baseMap.roadDecks
        guard !piers.isEmpty, !lines.isEmpty, kinds.count == lines.count, decks.count == lines.count else { return roads }
        var box = (minX: Float.infinity, minZ: Float.infinity, maxX: -Float.infinity, maxZ: -Float.infinity)
        for pier in piers { box = (min(box.minX, pier.top.x), min(box.minZ, pier.top.z), max(box.maxX, pier.top.x), max(box.maxZ, pier.top.z)) }
        // A pier moved along its line and a portal's leg out from it.
        let reach = Map3DViaduct.truss.span * Map3DPierRoads.slide + Map3DPierRoads.portalReach + 16
        for (number, line) in lines.enumerated() where !decks[number] {
            let half = Double(kinds[number].kind.width(ramp: kinds[number].ramp)) / 2
            for (a, b) in zip(line.points, line.points.dropFirst()) {
                guard max(a.x, b.x) >= box.minX - reach, min(a.x, b.x) <= box.maxX + reach,
                      max(a.z, b.z) >= box.minZ - reach, min(a.z, b.z) <= box.maxZ + reach else { continue }
                roads.add(Map3DBaseMap.Point(x: Double(a.x), z: Double(a.z)), Map3DBaseMap.Point(x: Double(b.x), z: Double(b.z)), half: half)
            }
        }
        return roads
    }

    /// Decision 1052: where the two legs of a portal over the roads under
    /// `top` stand: the nearest place each way across the line (level unit
    /// `across`) clear of every carriageway and of the track on the
    /// ground, as far out from `top`, metres; `nil` when either side has
    /// none within ``Map3DPierRoads/portalReach``.
    /// Decision 2407: clear of a lower line's deck too, `offTrack`.
    func portalLegs(under top: Map3DPoint, forward: Map3DPoint, across: Map3DPoint, roads: Map3DPierRoads, offTrack: Bool) -> (left: Float, right: Float)? {
        func clear(_ p: Map3DPoint) -> Bool {
            guard roads.depth(of: p, forward: forward, halfAlong: Map3DPierRoads.leg, halfAcross: Map3DPierRoads.leg) == nil else { return false }
            // Not on the track on the ground beside the viaduct.
            for index in trackCover.cells[Map3DTrackCover.key(x: p.x, z: p.z)] ?? [] {
                let piece = trackCover.pieces[index]
                guard !piece.isTunnel, !piece.isViaduct else { continue }
                let on = Map3DRoadBridges.nearest(Map3DBaseMap.Point(x: Double(p.x), z: Double(p.z)),
                                                  Map3DBaseMap.Point(x: Double(piece.a.x), z: Double(piece.a.z)),
                                                  Map3DBaseMap.Point(x: Double(piece.b.x), z: Double(piece.b.z)))
                if on.distance < Double(Self.bedBottom / 2 + Map3DPierRoads.leg) { return false }
            }
            // Decision 2407: nor through a lower line's deck.
            return !offTrack || !trackCover.standsOnTrack(p, forward: forward, halfAlong: Map3DPierRoads.leg, halfAcross: Map3DPierRoads.leg)
        }
        var found: [Float] = []
        for sign in [Float(-1), 1] {
            var out = Map3DPierRoads.leg
            while out <= Map3DPierRoads.portalReach, !clear(top + across * (sign * out)) { out += 0.5 }
            guard out <= Map3DPierRoads.portalReach else { return nil }
            found.append(out)
        }
        return (found[0], found[1])
    }
}
