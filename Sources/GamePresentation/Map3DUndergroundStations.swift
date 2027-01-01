import GameCore

// Decision 860: underground stations' platforms in the 3D map.
//
// Until now the scene drew no platform in a tunnel (`addPlatforms` left
// out `structure == .tunnel` since decision 359): a train followed into
// an underground station ran on through the round bore with nothing
// beside it, in Taipei, Kaohsiung, Hong Kong and Fukuoka alike. The
// see-through view (decision 672) laid them as flat bands only.
//
// Here each underground platform is laid where the see-through view lays
// it (decision 674's rule, ``lay(_:point:)``), drawn solid as a platform
// on the ground is (its slab, its lit edge, its props and screen doors,
// decision 436 and 847), and the round bore gives way, along the station,
// to a box: a flat floor, two walls with a yellow band, a dark ceiling
// with rows of lamps over the platforms, and at each end a head wall with
// the bores' openings. Down an island, the owner's old version's
// underground island module (``Map3DOldIslandModule``) every 40 m: its
// column, vending machine, benches, poster boards and hung signs. All of
// it in the base mesh, so the cab view deep in a tunnel (decision 394)
// still draws it.

/// Decision 860: the underground platforms and the station boxes round
/// them, in a scene's space, worked out once from the whole network so
/// every block of chunks agrees.
struct Map3DUndergroundStations: Sendable {
    /// An underground platform: its station and track, the centre line of
    /// that track at the rails' height, and how far across that line its
    /// middle stands (negative: to the line's left) and how wide it is.
    /// An island is laid as two halves, one from each track, as an island
    /// on the ground is (``Map3DScene/Builder/LaidPlatform``).
    struct Platform: Equatable, Sendable {
        let station: StationID
        let edge: TrackEdgeID
        let line: [Map3DPoint]
        let offset: Float
        let width: Float
        let island: Bool
    }

    /// A station's box: along `path` (its longest platform's line at the
    /// rails' height, run on past its platforms' ends), from `left` to
    /// `right` across it (metres, negative to the left), and where at its
    /// two ends tunnel tracks run on out of it (how far across).
    struct Box: Equatable, Sendable {
        let station: StationID
        let path: [Map3DPoint]
        let left: Float
        let right: Float
        /// The platforms in it (indices into ``platforms``).
        let platforms: [Int]
        /// How far across the path tracks leave its start and its end.
        var openings: (start: [Float], end: [Float]) = ([], [])
        /// Decision 1753: whether another tunnel track or station is
        /// stacked over or under it.
        var stacked = Stacking()
        /// Decision 2525: `path` seen from above, and whether it runs one
        /// way without a sharp bend (``Bounds/runsOneWay(_:)``), which
        /// ``reach(past:)`` rests on. Both follow from `path`.
        let bounds: Bounds
        let runsOneWay: Bool

        init(station: StationID, path: [Map3DPoint], left: Float, right: Float, platforms: [Int]) {
            (self.station, self.path, self.left, self.right, self.platforms) = (station, path, left, right, platforms)
            bounds = Bounds(path)
            runsOneWay = Bounds.runsOneWay(path)
        }

        /// Decision 2525: how far from ``bounds`` a point can lie, along
        /// either axis, and ``Map3DUndergroundStations/locate(_:along:beyond:)``
        /// still place it no more than `margin` past the box's ends and
        /// sides; `.infinity` (nothing left out) where the path bends too
        /// sharply to say.
        ///
        /// Why: `locate` measures from the nearest point of the path run
        /// on straight past both ends. A place within `margin` of the ends
        /// is at most `margin` plus its distance from that line away from
        /// the path. That distance is its `across`, or, where the nearest
        /// point is a corner, `across / cos φ`, φ no more than the
        /// corner's turn: 44° at most here, so with 16° over for rounding
        /// at most twice `across`. The last terms are for rounding: some
        /// 128 of a `Float`'s steps at the path's coordinates, and a metre.
        func reach(past margin: Float) -> Float {
            guard runsOneWay else { return .infinity }
            return margin + 2 * (max(abs(left), abs(right)) + margin) + bounds.rounding
        }

        static func == (a: Box, b: Box) -> Bool {
            a.station == b.station && a.path == b.path && a.left == b.left && a.right == b.right && a.platforms == b.platforms
                && a.openings.start == b.openings.start && a.openings.end == b.openings.end && a.stacked == b.stacked
        }
    }

    /// Decision 1753: whether another tunnel track or underground station
    /// runs over (`above`) or under (`below`) a bore or a box, its rails
    /// within ``Map3DScene/Builder/closeStack`` of these
    /// (``Map3DScene/Builder/isStacked(rise:)``).
    struct Stacking: Equatable, Sendable {
        var above = false
        var below = false
    }

    /// Decision 2525: a rectangle along the axes seen from above, to pass
    /// over what is nowhere near a box before ``locate(_:along:beyond:)``
    /// walks its path. Every test answers "misses" only when sure: with a
    /// number that is none, or an endless reach, nothing is passed over.
    struct Bounds: Equatable, Sendable {
        private(set) var minX = Float.infinity, minZ = Float.infinity
        private(set) var maxX = -Float.infinity, maxZ = -Float.infinity

        init(_ points: [Map3DPoint]) {
            for point in points {
                minX = min(minX, point.x); maxX = max(maxX, point.x)
                minZ = min(minZ, point.z); maxZ = max(maxZ, point.z)
            }
        }

        /// Of the whole of the straight piece from `a` to `b`, not only
        /// its two ends: one that crosses a box with both ends outside it
        /// still meets the box's.
        init(from a: Map3DPoint, to b: Map3DPoint) {
            if a.x < b.x { (minX, maxX) = (a.x, b.x) } else { (minX, maxX) = (b.x, a.x) }
            if a.z < b.z { (minZ, maxZ) = (a.z, b.z) } else { (minZ, maxZ) = (b.z, a.z) }
        }

        /// How far rounding can put a place off, metres, with room to spare.
        var rounding: Float { 1 + max(abs(minX), abs(maxX), abs(minZ), abs(maxZ)) / 65_536 }

        /// Whether `other` lies wholly more than `reach` away along an axis.
        func misses(_ other: Bounds, by reach: Float) -> Bool {
            other.maxX < minX - reach || other.minX > maxX + reach || other.maxZ < minZ - reach || other.minZ > maxZ + reach
        }

        func misses(_ point: Map3DPoint, by reach: Float) -> Bool {
            point.x < minX - reach || point.x > maxX + reach || point.z < minZ - reach || point.z > maxZ + reach
        }

        /// Whether every piece of `path` runs within 60° of the way from
        /// its first point to its last and turns 44° at most from the one
        /// before. Such a path, run on straight past both ends, has a left
        /// and a right and never doubles back.
        static func runsOneWay(_ path: [Map3DPoint]) -> Bool {
            guard let first = path.first, let last = path.last,
                  let whole = Map3DPoint(last.x - first.x, 0, last.z - first.z).normalized else { return false }
            var previous: Map3DPoint?
            for index in 1..<path.count {
                let a = path[index - 1], b = path[index]
                guard a.x != b.x || a.z != b.z else { continue }
                guard let way = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized, way.dot(whole) >= 0.5,
                      (previous ?? way).dot(way) >= 0.72 else { return false }
                previous = way
            }
            return true
        }
    }

    /// Decision 2525: a piece of tunnel track of a ``Map3DTrackCover``,
    /// picked out once for all the boxes, with its ``Bounds``.
    struct Tunnel: Sendable {
        let a: Map3DPoint
        let b: Map3DPoint
        let bounds: Bounds

        init(from a: Map3DPoint, to b: Map3DPoint) {
            (self.a, self.b) = (a, b)
            bounds = Bounds(from: a, to: b)
        }

        static func all(in cover: Map3DTrackCover) -> [Tunnel] {
            var tunnels: [Tunnel] = []
            for piece in cover.pieces where piece.isTunnel { tunnels.append(Tunnel(from: piece.a, to: piece.b)) }
            return tunnels
        }
    }

    let platforms: [Platform]
    let boxes: [Box]

    /// None.
    init() {
        platforms = []
        boxes = []
    }

    // MARK: Sizes

    /// How far the box runs on past its platforms' ends, metres: room for
    /// the head wall clear of the platform's end.
    static let endRoom: Float = 4
    /// How far past a platform's back its wall stands.
    static let wallGap: Float = 0.3
    /// The ceiling, over the rails: the bore's crown, so the head wall
    /// meets the bores' openings without a step.
    static let ceiling: Float = Map3DScene.Builder.boreCrown
    /// The floor under the rails: the bore's.
    static let floor: Float = Map3DScene.Builder.boreFloor
    /// The walls' band of the canopy's blue, metres over the platform.
    static let bandFrom: Float = 2.4
    static let bandTo: Float = 2.9
    /// A lamp in the ceiling over each platform every so many metres, so
    /// long.
    static let lampEvery: Float = 6
    static let lampLength: Float = 2.4
    /// An island at least so wide has the old version's furniture.
    static let furnishedIsland: Float = 3
    /// How far up or down a tunnel track may run and still be one of the
    /// box's (cut out of its bore, or let through its head wall).
    static let sameLevel: Float = 3

    // MARK: Laying

    /// `snapshot`'s platforms in tunnels and their stations' boxes, `point`
    /// placing the world's points in the scene, the boxes' openings where
    /// `cover`'s tunnel pieces leave them.
    init(_ snapshot: RailwaySnapshot, point: (WorldCoordinate) -> Map3DPoint, cover: Map3DTrackCover, stopping: Map3DStoppingTracks = Map3DStoppingTracks()) {
        let platforms = Self.lay(snapshot, point: point, stopping: stopping)
        var boxes = Self.boxes(platforms)
        let tunnels = boxes.isEmpty ? [] : Tunnel.all(in: cover)
        for index in boxes.indices { boxes[index].openings = Self.openings(of: boxes[index], tunnels: tunnels) }
        let laid = boxes
        for index in boxes.indices { boxes[index].stacked = Self.stacking(of: index, among: laid, tunnels: tunnels) }
        self.platforms = platforms
        self.boxes = boxes
    }

    /// Decision 674's rule (``Map3DXRay/platforms(_:in:)``): each platform
    /// in a tunnel beside its track on its left, or, where another
    /// platform of the same station runs beside within 15 m at its level
    /// and the same way, far enough for one, an island halfway between the
    /// two; or on its right where only a track too near for an island
    /// runs on its left.
    ///
    /// Decision 1060 (THSR-TAICHUNG): an island only with a platform
    /// across with no track between the two (before, the nearest far
    /// enough for one whatever lay between: at a station of two tracks
    /// 5 m apart with a loop 6 m outside each, the High Speed Rail's
    /// Taoyuan and Taipei, each track's island reached to the track two
    /// across, over the one between, and the trains ran through it);
    /// beside tracks on both sides, on the side with more room and no
    /// wider than it, or not at all where neither has room for the
    /// narrowest; at a high-speed station its edge as far from the rails
    /// as on the ground (``Map3DScene/Builder/highSpeedPlatformEdge``),
    /// and none beside a through track (`stopping`).
    static func lay(_ snapshot: RailwaySnapshot, point: (WorldCoordinate) -> Map3DPoint, stopping: Map3DStoppingTracks = Map3DStoppingTracks()) -> [Platform] {
        let buried = snapshot.platforms.filter { $0.structure == .tunnel && $0.points.count > 1 }
        let lines = buried.map { $0.points.map { point($0) + Map3DScene.Builder.lifted } }
        // Each one's others of its station beside it at its level, the
        // same way, within 15 m: which, and how far across.
        var ofStation: [StationID: [Int]] = [:]
        for index in buried.indices { ofStation[buried[index].platform.station, default: []].append(index) }
        let ways = lines.map { Map3DXRay.way(of: $0) }
        let besides: [[(index: Int, lateral: Float)]] = buried.indices.map { index in
            let line = lines[index], middle = line[line.count / 2]
            let across = Map3DMesh.acrossDirections(line)[line.count / 2]
            return (ofStation[buried[index].platform.station] ?? [])
                .filter { $0 != index && abs(lines[$0][lines[$0].count / 2].y - middle.y) <= Map3DXRay.sameLevel
                    && abs(ways[$0].dot(ways[index])) >= Map3DXRay.alongside }
                .map { (index: $0, lateral: (lines[$0][lines[$0].count / 2] - middle).dot(across)) }
                .filter { abs($0.lateral) < 15 }
        }
        let through = Set(buried.indices.filter { index in
            stopping.isThrough(station: buried[index].platform.station, edge: buried[index].platform.edge,
                               others: besides[index].map { (edge: buried[$0.index].platform.edge, lateral: $0.lateral) })
        })
        var laid: [Platform] = []
        for (index, platform) in buried.enumerated() where !through.contains(index) {
            let line = lines[index]
            let station = platform.platform.station, track = platform.platform.edge
            let edge = stopping.fast.contains(station) ? Map3DScene.Builder.highSpeedPlatformEdge : Map3DScene.Builder.platformEdge
            let beside = besides[index].filter { buried[$0.index].platform.edge != track }
            let partner = beside
                .filter { !through.contains($0.index) && abs($0.lateral) / 2 - edge >= Map3DScene.Builder.narrowestPlatform }
                .map(\.lateral)
                .min { abs($0) < abs($1) }
                .flatMap { partner in beside.contains { $0.lateral * partner > 0 && abs($0.lateral) < abs(partner) - 0.5 } ? nil : partner }
            if let partner {
                // Its half, from the edge by its track to the middle.
                let half = abs(partner) / 2 - edge, side: Float = partner >= 0 ? 1 : -1
                laid.append(Platform(station: station, edge: track, line: line, offset: side * (edge + half / 2), width: half, island: true))
            } else {
                // The room on each side, to the next track's own edge.
                func room(_ side: Float) -> Float {
                    beside.filter { $0.lateral * side > 0 }.map { abs($0.lateral) - 2 * edge }.min() ?? .infinity
                }
                let side: Float = room(-1) == .infinity ? -1 : room(1) == .infinity ? 1 : room(1) > room(-1) ? 1 : -1
                let width = min(Map3DScene.Builder.platformWidth, room(side))
                guard width >= Map3DScene.Builder.narrowestPlatform else { continue }
                laid.append(Platform(station: station, edge: track, line: line, offset: side * (edge + width / 2), width: width, island: false))
            }
        }
        return laid
    }

    /// How far across one of a box's platforms another may lie and be in
    /// that box, metres (decision 867).
    static let besideReach: Float = 40

    /// One box for each station's platforms at one level that lie beside
    /// each other: along the longest of them, across from the outermost
    /// track's bore or platform's back to the other's. Decision 867: a
    /// station's platforms off the others' ends or further than
    /// ``besideReach`` across them have a box of their own (Fukuoka's
    /// Hakata, whose Nanakuma Line platforms are 160 m from the Kuko
    /// Line's, and Nakasu-Kawabata, whose Hakozaki Line platforms lie past
    /// the Kuko Line's ends): in one box along the longest they stood
    /// outside it, in the earth.
    static func boxes(_ platforms: [Platform]) -> [Box] {
        var groups: [[Int]] = []
        for index in platforms.indices {
            let here = platforms[index], middle = here.line[here.line.count / 2], level = middle.y
            if let group = groups.firstIndex(where: { group in
                let first = platforms[group[0]]
                return first.station == here.station && abs(first.line[first.line.count / 2].y - level) <= Map3DXRay.sameLevel
                    && group.contains { member in
                        locate(middle, along: platforms[member].line, beyond: endRoom).map { abs($0.across) <= besideReach } ?? false
                    }
            }) {
                groups[group].append(index)
            } else {
                groups.append([index])
            }
        }
        return groups.compactMap { group in
            guard let longest = group.max(by: { length(platforms[$0].line) < length(platforms[$1].line) }) else { return nil }
            let spine = platforms[longest].line
            var left = Float.infinity, right = -Float.infinity, first = Float.infinity, last = -Float.infinity
            for index in group {
                let platform = platforms[index]
                for point in platform.line {
                    guard let at = locate(point, along: spine) else { continue }
                    first = min(first, at.along)
                    last = max(last, at.along)
                }
                guard let at = locate(platform.line[platform.line.count / 2], along: spine) else { continue }
                let bore = Map3DScene.Builder.boreHalfWidth
                left = min(left, at.across - bore, at.across + platform.offset - platform.width / 2 - wallGap)
                right = max(right, at.across + bore, at.across + platform.offset + platform.width / 2 + wallGap)
            }
            guard left < right, first < last else { return nil }
            let path = extend(spine, before: endRoom - first, after: last - length(spine) + endRoom)
            return Box(station: platforms[group[0]].station, path: path, left: left, right: right, platforms: group)
        }
    }

    /// How far past a box's ends the ends of a track's piece through one
    /// may lie, metres.
    static let openingReach: Float = 60

    /// How far across the box's path each tunnel track at its level leaves
    /// it at its start and at its end.
    ///
    /// Decision 2525: a piece whose ``Bounds`` miss the box's by more than
    /// ``Box/reach(past:)`` and its own length makes no opening. One does
    /// only with an end (`e`) before the box's start or past its end, by
    /// 60 m at most, and where it crosses there between the box's sides.
    /// So either one of its ends is no further across than a side, thus
    /// within the reach; or its ends lie on the two sides of the path run
    /// on straight, which it then crosses, so `e` is no further from that
    /// line than the piece is long, thus within 60 m and that length of
    /// the path.
    static func openings(of box: Box, tunnels: [Tunnel]) -> (start: [Float], end: [Float]) {
        let total = length(box.path), level = box.path[box.path.count / 2].y
        let reach = box.reach(past: openingReach), bounds = box.bounds
        var start: [Float] = [], end: [Float] = []
        for index in tunnels.indices {
            let piece = tunnels[index]
            guard abs(piece.a.y - level) <= sameLevel, abs(piece.b.y - level) <= sameLevel,
                  !bounds.misses(piece.bounds, by: reach + abs(piece.b.x - piece.a.x) + abs(piece.b.z - piece.a.z)),
                  let a = locate(piece.a, along: box.path, beyond: openingReach),
                  let b = locate(piece.b, along: box.path, beyond: openingReach), a.along != b.along else { continue }
            func crossing(_ plane: Float) -> Float? {
                guard (a.along - plane) * (b.along - plane) <= 0 else { return nil }
                let share = (plane - a.along) / (b.along - a.along)
                let across = a.across + (b.across - a.across) * share
                return across > box.left && across < box.right ? across : nil
            }
            if let across = crossing(0) { start.append(across) }
            if let across = crossing(total) { end.append(across) }
        }
        func merged(_ list: [Float]) -> [Float] {
            list.sorted().reduce(into: [Float]()) { kept, across in
                if let previous = kept.last, across - previous < 0.5 { return }
                kept.append(across)
            }
        }
        return (merged(start), merged(end))
    }

    // MARK: Stacked levels (decision 1753)

    /// Whether `point` lies over or under `box` seen from above, within
    /// `margin` metres past its sides and ends.
    static func footprint(of box: Box, contains point: Map3DPoint, margin: Float) -> Bool {
        guard !box.bounds.misses(point, by: box.reach(past: margin)) else { return false }
        guard let at = locate(point, along: box.path, beyond: margin) else { return false }
        return at.across >= box.left - margin && at.across <= box.right + margin
    }

    /// Points over `box`'s floor, at most 4 m apart along it and 3 m
    /// across, at its rails' height.
    static func floorPoints(of box: Box) -> [Map3DPoint] {
        var points: [Map3DPoint] = []
        let width = box.right - box.left, columns = max(1, Int((width / 3).rounded(.up)))
        for index in 1..<box.path.count {
            let a = box.path[index - 1], b = box.path[index]
            let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z), length = ab.length
            guard length > 0 else { continue }
            let right = Map3DPoint(-ab.z / length, 0, ab.x / length)
            let rows = max(1, Int((length / 4).rounded(.up)))
            for row in 0...rows {
                let middle = a + (b - a) * (Float(row) / Float(rows))
                for column in 0...columns {
                    points.append(middle + right * (box.left + width * Float(column) / Float(columns)))
                }
            }
        }
        return points
    }

    /// Whether another tunnel track (`tunnels`) or another box of `boxes`
    /// is stacked over or under the box `index`: a track that runs within
    /// a bore's half width of its sides or ends, or a box whose floor and
    /// this one's overlap seen from above.
    ///
    /// Decision 2525: two boxes further apart than both their reaches
    /// (``Box/reach(past:)``) are not asked point by point: each one's
    /// floor lies within its own, and so does whatever its footprint holds.
    static func stacking(of index: Int, among boxes: [Box], tunnels: [Tunnel]) -> Stacking {
        let box = boxes[index], level = box.path[box.path.count / 2].y
        let margin = Map3DScene.Builder.boreHalfWidth
        let pad = max(-box.left, box.right) + margin
        let bounds = box.bounds
        var stacking = Stacking()
        func note(_ rise: Float) {
            guard Map3DScene.Builder.isStacked(rise: rise) else { return }
            if rise > 0 { stacking.above = true } else { stacking.below = true }
        }
        for number in tunnels.indices {
            let piece = tunnels[number]
            guard Map3DScene.Builder.isStacked(rise: piece.a.y - level) || Map3DScene.Builder.isStacked(rise: piece.b.y - level),
                  !bounds.misses(piece.bounds, by: pad) else { continue }
            let steps = max(1, Int((Map3DPoint(piece.b.x - piece.a.x, 0, piece.b.z - piece.a.z).length / 2).rounded(.up)))
            for step in 0...steps {
                let point = piece.a + (piece.b - piece.a) * (Float(step) / Float(steps))
                if footprint(of: box, contains: point, margin: margin) { note(point.y - level) }
            }
        }
        let reach = box.reach(past: 0)
        var floor: [Map3DPoint]?
        for number in boxes.indices where number != index {
            let other = boxes[number]
            let rise = other.path[other.path.count / 2].y - level
            guard Map3DScene.Builder.isStacked(rise: rise), !bounds.misses(other.bounds, by: reach + other.reach(past: 0)) else { continue }
            let own = floor ?? floorPoints(of: box)
            floor = own
            if own.contains(where: { footprint(of: other, contains: $0, margin: 0) })
                || floorPoints(of: other).contains(where: { footprint(of: box, contains: $0, margin: 0) }) {
                note(rise)
            }
        }
        return stacking
    }

    /// Whether a box is stacked over or under `point` (on a tunnel's
    /// rails): `point` within `margin` of its sides or ends seen from
    /// above, its rails stacked with the box's.
    func boxesStacked(over point: Map3DPoint, margin: Float) -> Stacking {
        var stacking = Stacking()
        for box in boxes {
            let rise = box.path[box.path.count / 2].y - point.y
            guard Map3DScene.Builder.isStacked(rise: rise), Self.footprint(of: box, contains: point, margin: margin) else { continue }
            if rise > 0 { stacking.above = true } else { stacking.below = true }
        }
        return stacking
    }

    /// Whether `point` (on a tunnel's rails) is in a box at its level
    /// whose ceiling is lowered under a stacked track or station.
    func isUnderStackedBox(_ point: Map3DPoint) -> Bool {
        boxes.contains { box in
            box.stacked.above && abs(box.path[box.path.count / 2].y - point.y) <= Self.sameLevel
                && Self.footprint(of: box, contains: point, margin: 0)
        }
    }

    // MARK: Bores

    /// The pieces of `line` (a tunnel's track at the rails' height) that
    /// run outside every box: a bore along them; inside a box, none.
    func outside(_ original: [Map3DPoint]) -> [[Map3DPoint]] {
        guard !boxes.isEmpty, original.count > 1 else { return [original] }
        // Decision 2525: a box the whole line misses by more than its
        // reach neither cuts it nor adds points to it.
        let whole = Bounds(original)
        let near = boxes.filter { box in
            guard !box.bounds.misses(whole, by: box.reach(past: Self.endRoom)) else { return false }
            let level = box.path[box.path.count / 2].y
            return original.contains { abs($0.y - level) <= Self.sameLevel }
        }
        guard !near.isEmpty else { return [original] }
        func inside(_ point: Map3DPoint) -> Bool {
            near.contains { box in
                guard abs(point.y - box.path[box.path.count / 2].y) <= Self.sameLevel,
                      !box.bounds.misses(point, by: box.reach(past: 0)),
                      let at = Self.locate(point, along: box.path) else { return false }
                return at.across > box.left && at.across < box.right
            }
        }
        // Near a box, at most 2 m between points, so a straight piece
        // crossing it with both its ends outside is cut too.
        func nearBox(_ a: Map3DPoint, _ b: Map3DPoint) -> Bool {
            let piece = Bounds(from: a, to: b)
            return near.contains { !$0.bounds.misses(piece, by: max(-$0.left, $0.right) + Self.endRoom) }
        }
        var line = [original[0]]
        for index in 1..<original.count {
            let a = original[index - 1], b = original[index]
            let steps = nearBox(a, b) ? max(1, Int((Map3DPoint(b.x - a.x, 0, b.z - a.z).length / 2).rounded(.up))) : 1
            for step in 1...steps { line.append(step == steps ? b : a + (b - a) * (Float(step) / Float(steps))) }
        }
        var pieces: [[Map3DPoint]] = [], current: [Map3DPoint] = []
        var wasInside = inside(line[0])
        if !wasInside { current.append(line[0]) }
        for index in 1..<line.count {
            let a = line[index - 1], b = line[index], isInside = inside(b)
            if isInside != wasInside {
                // Where it crosses the box's side or end, to a few cm.
                var low: Float = 0, high: Float = 1
                for _ in 0..<12 {
                    let middle = (low + high) / 2
                    if inside(a + (b - a) * middle) == wasInside { low = middle } else { high = middle }
                }
                let cross = a + (b - a) * (wasInside ? high : low)
                if wasInside {
                    current = [cross]
                } else {
                    current.append(cross)
                    if current.count > 1 { pieces.append(current) }
                    current = []
                }
            }
            if !isInside { current.append(b) }
            wasInside = isInside
        }
        if current.count > 1 { pieces.append(current) }
        // Nothing inside: the line as it came, not its added points.
        if pieces.count == 1, !line.contains(where: inside) { return [original] }
        return pieces
    }

    // MARK: Geometry

    static func length(_ line: [Map3DPoint]) -> Float {
        var total: Float = 0, index = 1
        while index < line.count {
            total += level(from: line[index - 1], to: line[index])
            index += 1
        }
        return total
    }

    /// How far `b` is from `a` seen from above.
    private static func level(from a: Map3DPoint, to b: Map3DPoint) -> Float {
        let x = b.x - a.x, z = b.z - a.z
        return (x * x + z * z).squareRoot()
    }

    /// Where `point` lies by `line`, seen from above: how far along it
    /// (from its first point) and how far across it (to its right); `nil`
    /// past its ends by more than `beyond` metres.
    ///
    /// Decision 2525: the hottest loop of a scene's build in a debug one,
    /// so by index and in plain numbers rather than through `zip`,
    /// `enumerated` and ``Map3DPoint``'s operators; each sum is theirs,
    /// term by term in their order (`+ 0` is the heights' term, which
    /// turns a -0 into 0), so every bit of the answer is.
    static func locate(_ point: Map3DPoint, along line: [Map3DPoint], beyond: Float = 0) -> (along: Float, across: Float)? {
        // The last piece with a length: past it, straight on. (Decision
        // 2525: before, the last piece whatever its length, and the first:
        // with its first or last point twice, a line had every point
        // behind it, however far, at its very end.)
        var last = line.count - 2
        while last >= 0, !(level(from: line[last], to: line[last + 1]) > 0) { last -= 1 }
        guard last >= 0 else { return nil }
        var along: Float = 0, across: Float = 0, nearest = Float.infinity, found = false
        var travelled: Float = 0
        var a = line[0], index = 0
        while index <= last {
            let b = line[index + 1]
            let abX = b.x - a.x, abZ = b.z - a.z, length = (abX * abX + abZ * abZ).squareRoot()
            if length > 0 {
                let share = 1 / length, wayX = abX * share, wayZ = abZ * share
                let apX = point.x - a.x, apZ = point.z - a.z
                var t = apX * wayX + 0 + apZ * wayZ
                // Past the first and last points, straight on.
                if found, t <= 0 { t = 0 }
                if index < last, t > length { t = length }
                let awayX = point.x - (a.x + wayX * t), awayZ = point.z - (a.z + wayZ * t)
                let distance = (awayX * awayX + awayZ * awayZ).squareRoot()
                if !found || distance < nearest {
                    (along, across, nearest) = (travelled + t, apX * -wayZ + 0 + apZ * wayX, distance)
                    found = true
                }
                travelled += length
            }
            a = b
            index += 1
        }
        guard along >= -beyond, along <= travelled + beyond else { return nil }
        return (along, across)
    }

    /// `line` run on straight `before` metres past its first point and
    /// `after` past its last (cut back where either is negative), the way
    /// its first and last pieces with a length run (decision 2525: before,
    /// north where its first or last point came twice).
    static func extend(_ line: [Map3DPoint], before: Float, after: Float) -> [Map3DPoint] {
        guard line.count > 1 else { return line }
        func way(_ pieces: some Sequence<Int>) -> Map3DPoint {
            for index in pieces {
                let a = line[index], b = line[index + 1]
                if let way = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized { return way }
            }
            return Map3DPoint(0, 0, -1)
        }
        let pieces = 0..<(line.count - 1)
        var out = line
        out[0] = line[0] - way(pieces) * before
        out[out.count - 1] = line[line.count - 1] + way(pieces.reversed()) * after
        return out
    }
}

extension Map3DScene.Builder {
    /// Decision 976: the underground stations, kept while the scene is
    /// built (``LayerStates/underground``).
    struct UndergroundState {
        /// Decision 1241: planned street-level entrance exits with ground
        /// cutout geometry so terrain and streets clear the stair opening.
        struct PlannedExit: Sendable {
            let point: Map3DPoint
            let forward: Map3DPoint
            let depth: Float
            let skirtDrop: Float
            let entryDrop: Float
        }

        /// Decision 860: the underground platforms as laid, for their
        /// props and screen doors (``addPlatformProps``) only: no canopy,
        /// building, street or shop stands by them as by those above.
        var laidUnderground: [LaidPlatform] = []
        /// Decision 860: the underground platforms and their stations'
        /// boxes, from the whole network.
        var undergroundStations = Map3DUndergroundStations()
        /// Decision 1241: street exits planned before `addGround` and the
        /// corresponding `ground_cutout_xy` stairwell cuts.
        var exits: [StationID: [PlannedExit]] = [:]
        var exitCuts = Map3DTrenches()
    }

    /// Decision 860: the underground platforms, solid, and each station's
    /// box round them (``Map3DUndergroundStations``); the platforms kept
    /// (``laidUnderground``) for their props and screen doors.
    mutating func addUndergroundPlatforms() {
        let underground = state.underground.undergroundStations
        // Decision 1819: a station with storeys of its own has its own
        // platforms and walls; its crowd, doors and boards stay the game's.
        let storeyed = Map3DMinquanWestStation.placement(of: underground.platforms.map { ($0.station, $0.line) }, cover: trackCover)
        if let storeyed, contains(scenePoint: storeyed.middle) {
            mesh(at: storeyed.middle) { storeyed.addSolid(to: &$0) }
        }
        for (index, platform) in underground.platforms.enumerated() {
            guard platform.line.contains(where: { contains(scenePoint: $0) }) else { continue }
            let line = platform.line, middle = line[line.count / 2]
            let edge = world.highSpeedStations.contains(platform.station) ? Self.highSpeedPlatformEdge : Self.platformEdge
            let side: Float = platform.offset >= 0 ? 1 : -1
            // Decision 259: its waiting crowd; no one outside, over it.
            addStationLife(line: line, offset: platform.offset, width: platform.width, station: platform.station, outside: false)
            mesh(at: middle) { mesh in
                guard platform.station != storeyed?.station else { return }
                mesh.addRibbon(along: line, width: platform.width, offset: platform.offset, lift: Self.platformHeight,
                               depth: Self.platformHeight + Self.bedDrop, top: Map3DPalette.platform, side: Map3DPalette.platform,
                               topPaint: Self.paving, sidePaint: Self.concrete)
                // Decision 721: its edge line lit (always, under ground).
                let start = mesh.vertices.count
                mesh.addRibbon(along: line, width: 0.3, offset: side * (edge + 0.35), lift: Self.platformHeight + 0.01,
                               top: Map3DPalette.platformEdge)
                mesh.makeGlowing(from: start)
            }
            var laid = LaidPlatform(station: platform.station, line: line, offset: platform.offset, width: platform.width,
                                    structure: .tunnel, island: platform.island, edge: platform.edge)
            // Decision 882: which way its box's modules run along it
            // (``addUndergroundBox``), so its name boards miss them.
            if platform.island, let box = underground.boxes.first(where: { $0.platforms.contains(index) }),
               let first = Map3DUndergroundStations.locate(line[0], along: box.path),
               let last = Map3DUndergroundStations.locate(line[line.count - 1], along: box.path) {
                laid.modulesForward = last.along >= first.along
            }
            state.underground.laidUnderground.append(laid)
        }
        for box in underground.boxes where box.station != storeyed?.station && box.path.contains(where: { contains(scenePoint: $0) }) {
            addUndergroundBox(box, platforms: underground.platforms)
        }
    }

    /// Whether the scene point `point` is in this scene's region.
    func contains(scenePoint point: Map3DPoint) -> Bool {
        contains(x: originX + Double(point.x) * Self.metre, y: originY + Double(point.z) * Self.metre)
    }

    /// The face through `corners`, turned to face `facing`.
    private static func undergroundFace(_ mesh: inout Map3DMesh, _ corners: [Map3DPoint], facing: Map3DPoint, color: UInt32,
                                        paint: Map3DPaint? = nil) {
        guard corners.count >= 3, let normal = (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized
                ?? (corners.count > 3 ? (corners[2] - corners[0]).cross(corners[3] - corners[0]).normalized : nil) else { return }
        let turned = normal.dot(facing) < 0 ? Array(corners.reversed()) : corners
        if turned.count == 4 {
            mesh.addQuad(turned[0], turned[1], turned[2], turned[3], color: color, paint: paint)
        } else {
            mesh.addFacet(turned, color: color, paint: paint)
        }
    }

    /// `box`: vaulted modular dome cavern (`dome-b2`, `dome-b2-ext`, `dome-b1`,
    /// `dome-side-seal`) for straight deep island stations, or flat cavern box with
    /// `platform-wide` island modules and adjacent `hall-s`/`hall-l` concourses when
    /// terrain cover, curvature, or track layout requires it (decision 1241).
    private mutating func addUndergroundBox(_ box: Map3DUndergroundStations.Box, platforms: [Map3DUndergroundStations.Platform],
                                            includeRoof: Bool = true) {
        typealias Station = Map3DUndergroundStations
        let path = box.path
        var islands: [(across: Float, from: Float, to: Float, width: Float)] = []
        for index in box.platforms {
            let platform = platforms[index]
            guard platform.island, 2 * platform.width >= Station.furnishedIsland,
                  let first = Station.locate(platform.line[0], along: path),
                  let last = Station.locate(platform.line[platform.line.count - 1], along: path),
                  let middle = Station.locate(platform.line[platform.line.count / 2], along: path) else { continue }
            let side: Float = platform.offset >= 0 ? 1 : -1
            let turned: Float = (last.along >= first.along) ? 1 : -1
            let centre = middle.across + turned * (platform.offset + side * platform.width / 2)
            guard !islands.contains(where: { abs($0.across - centre) < 0.5 }) else { continue }
            islands.append((centre, min(first.along, last.along), max(first.along, last.along), 2 * platform.width))
        }

        let railsY = path[path.count / 2].y
        let minGround = path.map { drawnGround(x: $0.x, z: $0.z) }.min() ?? 0
        let coverDepth = minGround - railsY
        let boxWidth = box.right - box.left

        // Decision 1753: a station stacked over or under another track or
        // station is the procedural box at the stacked profile; the vault
        // stands 7 m over its rails.
        let stacked = box.stacked.above || box.stacked.below
        if !stacked, islands.count == 1, islands[0].width >= 4.0, boxWidth >= 14.5, coverDepth >= 11.2,
           let chord = Self.straightChord(of: path), chord.length >= 40 {
            addVaultedIslandBox(box, chord: chord, railsY: railsY, coverDepth: coverDepth, includeRoof: includeRoof)
            return
        }

        addProceduralBox(box, platforms: platforms, islands: islands, railsY: railsY, coverDepth: coverDepth, includeRoof: includeRoof)
    }

    private static func straightChord(of path: [Map3DPoint], tolerance: Float = 1.5)
        -> (start: Map3DPoint, end: Map3DPoint, forward: Map3DPoint, right: Map3DPoint, left: Map3DPoint, length: Float)? {
        guard let first = path.first, let last = path.last else { return nil }
        let span = Map3DPoint(last.x - first.x, 0, last.z - first.z)
        let len = span.length
        guard len > 1, let forward = span.normalized else { return nil }
        let right = Map3DPoint(-forward.z, 0, forward.x)
        let left = Map3DPoint.up.cross(forward)
        for p in path {
            let dev = abs((p - first).dot(right))
            if dev > tolerance { return nil }
        }
        return (first, last, forward, right, left, len)
    }

    private func isClearForAnnex(centerXZ: Map3DPoint, forward: Map3DPoint, left: Map3DPoint,
                                 halfX: Float, yRange: ClosedRange<Float>, zRange: ClosedRange<Float>,
                                 excluding station: StationID) -> Bool {
        func isIn(_ point: Map3DPoint) -> Bool {
            guard point.y >= zRange.lowerBound, point.y <= zRange.upperBound else { return false }
            let d = point - centerXZ
            let dx = abs(d.dot(forward)), dy = d.dot(left)
            return dx <= halfX + 4.0 && dy >= yRange.lowerBound - 4.0 && dy <= yRange.upperBound + 4.0
        }
        for other in state.underground.undergroundStations.platforms where other.station != station {
            if other.line.contains(where: isIn) { return false }
        }
        let pieces = trackCover.pieces
        for index in pieces.indices where isIn(pieces[index].a) || isIn(pieces[index].b) { return false }
        return true
    }

    /// Decision 1241: vaulted dome cavern (`dome-b2`, `dome-b2-ext`, centered `dome-b1`,
    /// linearly scaled `dome-side-seal`) with arched end head walls round the tunnel bores.
    private mutating func addVaultedIslandBox(_ box: Map3DUndergroundStations.Box,
                                              chord: (start: Map3DPoint, end: Map3DPoint, forward: Map3DPoint, right: Map3DPoint, left: Map3DPoint, length: Float),
                                              railsY: Float, coverDepth: Float, includeRoof: Bool) {
        let midAcross = (box.left + box.right) * 0.5
        let baseOriginXZ = chord.start + chord.right * midAcross
        let origin = Map3DPoint(baseOriginXZ.x, railsY - Map3DOldUndergroundStation.domeRailLocalZ, baseOriginXZ.z)
        let yScale = (box.right - box.left) / Map3DOldUndergroundStation.domeOuterWidth

        let total = chord.length
        var centralStart: Float = 0
        if total >= 60 {
            centralStart = min(max(20, (total * 0.5 - 10).rounded()), total - 40)
            if centralStart < 12 { centralStart = 0 }
        }
        let centralEnd = centralStart + 20
        let postB1End = centralEnd + 20

        func tileSpan(from a: Float, to b: Float) -> [(start: Float, end: Float)] {
            let len = b - a
            guard len > 1 else { return [] }
            let count = max(1, Int((len / Map3DOldUndergroundStation.domeBayLength).rounded()))
            let step = len / Float(count)
            return (0..<count).map { (a + Float($0) * step, a + Float($0 + 1) * step) }
        }

        var bays = tileSpan(from: 0, to: centralStart)
        let centralBayIndex = bays.count
        bays.append((centralStart, centralEnd))
        bays.append((centralEnd, postB1End))
        bays += tileSpan(from: postB1End, to: total)

        let b1CenterWorld = origin + chord.forward * (centralStart + 24.5)
        let zMinB1 = railsY - Map3DOldUndergroundStation.domeRailLocalZ + 7.52
        let zMaxB1 = railsY - Map3DOldUndergroundStation.domeRailLocalZ + Map3DOldUndergroundStation.domeB1RoofTopZ
        let b1Clear = coverDepth >= 13.0
            && isClearForAnnex(centerXZ: b1CenterWorld, forward: chord.forward, left: chord.left,
                               halfX: 12.0, yRange: (-25.0 * yScale)...(25.0 * yScale),
                               zRange: (zMinB1 - 1)...(zMaxB1 + 1), excluding: box.station)

        let middlePoint = origin + chord.forward * (total * 0.5)
        mesh(at: middlePoint) { mesh in
            Map3DOldUndergroundStation.appendDomeStation(
                bays: bays, centralBayIndex: centralBayIndex, b1Drop: 5.76, yScale: yScale,
                includeB1: b1Clear, hall: nil, includeRoof: includeRoof, far: false,
                to: &mesh, at: origin, forward: chord.forward, left: chord.left
            )

            // Seal both ends cleanly up to the vault crown around incoming tunnel bores.
            let floor = railsY - Map3DOldUndergroundStation.domeRailLocalZ
            let headWallTop = railsY - Map3DOldUndergroundStation.domeRailLocalZ + Map3DOldUndergroundStation.domeRoofBaseZ
            for (along, openings, facing) in [(Float(0), box.openings.start, chord.forward),
                                              (total, box.openings.end, chord.forward * -1)] {
                let endBase = chord.start + chord.forward * along
                Self.addHeadWall(&mesh, at: { u, y in endBase + chord.right * u + Map3DPoint(0, y, 0) },
                                 left: box.left, right: box.right, floor: floor, ceiling: headWallTop,
                                 openings: openings, facing: facing)
                let archPoints = Map3DOldUndergroundStation.domeArchProfile.map { pt in
                    origin + chord.forward * along + chord.left * (pt.y * yScale) + Map3DPoint(0, pt.z, 0)
                }
                Self.undergroundFace(&mesh, archPoints, facing: facing, color: Map3DPalette.tunnelWall, paint: Self.concrete)
            }
        }
    }

    /// Fallback procedural cavern box (for side-platform, curved, or shallow boxes),
    /// furnishing island platforms with `platform-wide` and attaching `hall-s`/`hall-l`
    /// concourses behind straight side platforms when ground cover allows.
    private mutating func addProceduralBox(_ box: Map3DUndergroundStations.Box, platforms: [Map3DUndergroundStations.Platform],
                                           islands: [(across: Float, from: Float, to: Float, width: Float)],
                                           railsY: Float, coverDepth: Float, includeRoof: Bool) {
        typealias Station = Map3DUndergroundStations
        let path = box.path, across = Map3DMesh.acrossDirections(path)
        // Decision 1753: lower ceiling under a stacked track or station,
        // higher floor over one.
        let floor = box.stacked.below ? -Self.stackedFloor : -Station.floor
        let ceiling = box.stacked.above ? Self.stackedCrown : Station.ceiling, top = Self.platformHeight
        let grounds = path.map { drawnGround(x: $0.x, z: $0.z) }
        let cover = ceiling + Self.coverThickness

        // Check whether a single side platform can dock `hall-s` / `hall-l` behind its wall.
        var hallDock: (size: Map3DOldUndergroundStation.HallSize, side: Float, origin: Map3DPoint,
                       forward: Map3DPoint, left: Map3DPoint, openStart: Float, openEnd: Float)?
        if islands.isEmpty, box.platforms.count == 1, coverDepth >= 8.2, !box.stacked.above, !box.stacked.below, let chord = Self.straightChord(of: path),
           chord.length >= 60 {
            let platform = platforms[box.platforms[0]]
            let sideSign: Float = platform.offset >= 0 ? 1 : -1
            let wallAcross = sideSign > 0 ? box.right : box.left
            let expansion = world.station(id: box.station)?.expansion
            let hallSize: Map3DOldUndergroundStation.HallSize = expansion == .concourse || expansion == .hall ? .large : .small
            let halfLen: Float = hallSize == .large ? 40 : 30
            if chord.length >= halfLen * 2 {
                let hallForward = sideSign > 0 ? chord.forward * -1 : chord.forward
                let hallLeft = Map3DPoint.up.cross(hallForward)
                let midXZ = chord.start + chord.forward * (chord.length * 0.5) + chord.right * (wallAcross + sideSign * 10.0)
                let zMin = railsY - Map3DOldUndergroundStation.domeRailLocalZ + 1.5
                let zMax = railsY - Map3DOldUndergroundStation.domeRailLocalZ + 8.6
                let groundClear = [-halfLen, 0, halfLen].flatMap { dx in [-10.0, 10.0].map { dy in midXZ + hallForward * Float(dx) + hallLeft * Float(dy) } }
                    .allSatisfy { drawnGround(x: $0.x, z: $0.z) >= zMax + 0.3 }
                if groundClear && isClearForAnnex(centerXZ: midXZ, forward: hallForward, left: hallLeft,
                                                  halfX: halfLen, yRange: (-10.0)...(10.0),
                                                  zRange: (zMin - 1)...(zMax + 1), excluding: box.station) {
                    let midAlong = chord.length * 0.5
                    let openHalf: Float = hallSize == .large ? 28.0 : 18.0
                    let openBefore: Float = hallSize == .large ? 28.0 : 18.0
                    let openAfter: Float = hallSize == .large ? 28.0 : 20.0
                    let origin = Map3DPoint(midXZ.x, railsY - Map3DOldUndergroundStation.domeRailLocalZ, midXZ.z)
                    hallDock = (hallSize, sideSign, origin, hallForward, hallLeft, midAlong - openBefore, midAlong + openAfter)
                    _ = openHalf
                }
            }
        }

        func at(_ index: Int, _ u: Float, _ y: Float) -> Map3DPoint { path[index] + across[index] * u + Map3DPoint(0, y, 0) }
        mesh(at: path[path.count / 2]) { mesh in
            for index in 1..<path.count {
                let ends = [index - 1, index]
                func strip(_ p: (Float, Float), _ q: (Float, Float), facing: Map3DPoint, color: UInt32, paint: Map3DPaint? = nil) {
                    Self.undergroundFace(&mesh, [at(ends[0], p.0, p.1), at(ends[0], q.0, q.1), at(ends[1], q.0, q.1), at(ends[1], p.0, p.1)],
                                         facing: facing, color: color, paint: paint)
                }
                let up = Map3DPoint.up, down = Map3DPoint.up * -1
                strip((box.left, floor), (box.right, floor), facing: up, color: Map3DPalette.tunnelLining)
                if includeRoof {
                    strip((box.left, ceiling), (box.right, ceiling), facing: down, color: Map3DPalette.tunnelLining)
                }
                for (wall, inward, sideSign) in [(box.left, across[index], Float(-1)), (box.right, across[index] * -1, Float(1))] {
                    if let dock = hallDock, dock.side == sideSign,
                       let a0 = Station.locate(path[ends[0]], along: path)?.along,
                       let a1 = Station.locate(path[ends[1]], along: path)?.along {
                        let s0 = min(a0, a1), s1 = max(a0, a1), len = max(s1 - s0, 1e-3)
                        func subAt(_ s: Float, _ y: Float) -> Map3DPoint {
                            let t = (s - s0) / len
                            let p0 = at(ends[0], wall, y), p1 = at(ends[1], wall, y)
                            return p0 + (p1 - p0) * t
                        }
                        func wallPiece(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, color: UInt32, paint: Map3DPaint? = nil) {
                            guard x1 - x0 > 0.01, y1 - y0 > 0.01 else { return }
                            Self.undergroundFace(&mesh, [subAt(x0, y0), subAt(x0, y1), subAt(x1, y1), subAt(x1, y0)],
                                                 facing: inward, color: color, paint: paint)
                        }
                        let c0 = max(s0, min(s1, dock.openStart)), c1 = max(s0, min(s1, dock.openEnd))
                        for (x0, x1, hasPortal) in [(s0, c0, false), (c0, c1, true), (c1, s1, false)] where x1 - x0 > 0.01 {
                            if hasPortal {
                                wallPiece(x0, x1, floor, top, color: Map3DPalette.tunnelWall, paint: Self.concrete)
                                wallPiece(x0, x1, top + 3.5, ceiling, color: Map3DPalette.tunnelWall, paint: Self.concrete)
                            } else {
                                wallPiece(x0, x1, floor, top + Station.bandFrom, color: Map3DPalette.tunnelWall, paint: Self.concrete)
                                wallPiece(x0, x1, top + Station.bandFrom, top + Station.bandTo, color: Map3DPalette.platformEdge)
                                wallPiece(x0, x1, top + Station.bandTo, ceiling, color: Map3DPalette.tunnelWall, paint: Self.concrete)
                            }
                        }
                    } else {
                        strip((wall, floor), (wall, top + Station.bandFrom), facing: inward, color: Map3DPalette.tunnelWall, paint: Self.concrete)
                        strip((wall, top + Station.bandFrom), (wall, top + Station.bandTo), facing: inward, color: Map3DPalette.platformEdge)
                        strip((wall, top + Station.bandTo), (wall, ceiling), facing: inward, color: Map3DPalette.tunnelWall, paint: Self.concrete)
                    }
                }
                // Decision 359: earth over it where the ground does not cover it.
                // Decision 1753: none under a stacked track or station.
                if !box.stacked.above, ends.contains(where: { path[$0].y + cover > grounds[$0] }) {
                    let outer = Self.coverThickness
                    strip((box.left - outer, cover), (box.right + outer, cover), facing: up, color: Map3DPalette.embankment, paint: Self.bank)
                    for (wall, outward) in [(box.left - outer, across[index] * -1), (box.right + outer, across[index])] {
                        let feet = ends.map { end in max(min(grounds[end] - path[end].y - 0.3, cover), floor - outer) }
                        let sign: Float = wall < 0 ? -1 : 1
                        Self.undergroundFace(&mesh, [at(ends[0], wall, cover), at(ends[0], wall + sign * (cover - feet[0]), feet[0]),
                                                     at(ends[1], wall + sign * (cover - feet[1]), feet[1]), at(ends[1], wall, cover)],
                                             facing: outward + up, color: Map3DPalette.embankment, paint: Self.bank)
                    }
                }
            }
            // The head walls, facing in, round the bores' openings.
            for (end, openings) in [(0, box.openings.start), (path.count - 1, box.openings.end)] {
                let inward = (end == 0 ? path[1] - path[0] : path[path.count - 2] - path[path.count - 1])
                let facing = Map3DPoint(inward.x, 0, inward.z).normalized ?? Map3DPoint(0, 0, -1)
                Self.addHeadWall(&mesh, at: { u, y in at(end, u, y) }, left: box.left, right: box.right, floor: floor, ceiling: ceiling,
                                 openings: openings, facing: facing)
            }
            // The lamps in the ceiling over each platform, always lit.
            for index in box.platforms {
                let platform = platforms[index]
                guard let line = Map3DStreetLife.Path(platform.line) else { continue }
                let count = max(1, Int((line.length / Station.lampEvery).rounded(.down)))
                for number in 0..<count {
                    let spot = line.at(line.length * (Float(number) + 0.5) / Float(count))
                    let start = mesh.vertices.count
                    mesh.addBox(base: spot.point + spot.right * platform.offset + Map3DPoint(0, ceiling - 0.12, 0), forward: spot.along,
                                length: Station.lampLength, width: 0.3, height: 0.1, top: Map3DPalette.tunnelLamp, side: Map3DPalette.tunnelLamp)
                    mesh.makeGlowing(from: start)
                }
            }
            // Island platforms inside the box fallback use `platform-wide` modular 20 m units.
            if let spine = Map3DStreetLife.Path(path) {
                for island in islands {
                    let len = island.to - island.from
                    let unit = Map3DOldUndergroundStation.platformWideLength
                    let count = max(0, Int((len / unit).rounded(.down)))
                    guard count > 0 else { continue }
                    let startOffset = island.from + (len - Float(count) * unit) * 0.5
                    for step in 0..<count {
                        let baseAlong = startOffset + Float(step) * unit
                        let midSpot = spine.at(baseAlong + unit * 0.5)
                        let origin = midSpot.point - midSpot.along * (unit * 0.5) + midSpot.right * island.across + Map3DPoint(0, top, 0)
                        let left = Map3DPoint.up.cross(midSpot.along)
                        Map3DOldUndergroundStation.appendPlatformWide(
                            unitLength: unit, width: island.width, headroom: ceiling - top,
                            to: &mesh, at: origin, forward: midSpot.along, left: left
                        )
                    }
                }
            }
            if let dock = hallDock {
                Map3DOldUndergroundStation.appendHall(dock.size, far: false, includeRoof: includeRoof,
                                                      to: &mesh, at: dock.origin, forward: dock.forward, left: dock.left)
            }
        }
    }

    /// A head wall across a box's end from `left` to `right` and `floor`
    /// to `ceiling` (`at` placing a point across the end and up), facing
    /// `facing`, with the bore's opening (``boreHalfWidth``, its sloped
    /// shoulders up to the crown) round each of `openings`.
    static func addHeadWall(_ mesh: inout Map3DMesh, at: (Float, Float) -> Map3DPoint, left: Float, right: Float, floor: Float,
                            ceiling: Float, openings: [Float], facing: Map3DPoint) {
        let hw = boreHalfWidth, spring = boreSpring, roofEdge = boreHalfWidth - boreSlope
        func quad(_ u0: Float, _ y0: Float, _ u1: Float, _ y1: Float) {
            guard u1 - u0 > 0.01, y1 - y0 > 0.01 else { return }
            undergroundFace(&mesh, [at(u0, y0), at(u1, y0), at(u1, y1), at(u0, y1)], facing: facing, color: Map3DPalette.tunnelWall,
                            paint: concrete)
        }
        var from = left
        for opening in openings.sorted() {
            quad(from, floor, max(from, opening - hw), ceiling)
            // Over the opening's sloped shoulders, up to the ceiling.
            for (outer, inner) in [(opening - hw, opening - roofEdge), (opening + hw, opening + roofEdge)] {
                undergroundFace(&mesh, [at(outer, spring), at(outer, ceiling), at(inner, ceiling)], facing: facing,
                                color: Map3DPalette.tunnelWall, paint: concrete)
            }
            from = max(from, opening + hw)
        }
        quad(from, floor, right, ceiling)
    }
}

// MARK: The old version's island module

/// Decision 860: the owner's old version has an underground
/// island platform module, `assets/models/item_0c73a21f9828496928f986a3.glb`
/// (and its plain side-platform twin `item_0832d01a…`, which is no more
/// than this box's slab, wall and ceiling): 40 m of a 6 m island under a
/// ceiling 7.34 m over it, with a square column, a vending machine beside
/// it, two double benches, two poster boards and two signs hung from the
/// ceiling. Its white model kept, its texture dropped and its parts in
/// the palette's colours (decision 767's B): each part a box where the
/// module has it, across scaled to the island's width and up to the
/// box's headroom.
enum Map3DOldIslandModule {
    /// The module's length along the island, metres.
    static let length: Float = 40
    /// Its island's width and headroom, which the parts scale from.
    static let width: Float = 6
    static let headroom: Float = 7.34

    /// A part: from `from` to `to` metres along the module, from `left` to
    /// `right` across (its island's middle at 0, to the right positive),
    /// from `bottom` to `top` over the platform, in the module's metres.
    struct Part: Equatable, Sendable {
        let from: Float, to: Float
        let left: Float, right: Float
        let bottom: Float, top: Float
        let colour: UInt32
        /// Lit always (the signs' faces).
        var glows = false
        /// What it is a part of (decision 874: which of them stand on a
        /// platform under the sky, and what each keeps clear of).
        var kind: Kind = .bench
    }

    /// A hung sign's case across the module (from its island's middle)
    /// and its top, and how much shorter its face is at each end.
    static let signNear: Float = 0.71
    static let signFar: Float = 4.8
    static let signTop: Float = 7.27
    static let signFaceInset: Float = 0.19

    /// What a part belongs to.
    enum Kind: Sendable { case bench, sign, vending, column, board }

    /// The headroom the module is drawn under in an underground station's
    /// box (decision 860), which sets its furniture's size on every kind
    /// of platform (decision 874).
    static let drawnHeadroom: Float = Map3DUndergroundStations.ceiling - Map3DScene.Builder.platformHeight

    /// The module's parts, read off the file (its heights less the
    /// platform's top, 3.66 m in it; the benches' legs under the platform
    /// left out).
    static let parts: [Part] = [
        // Two double benches, on the island's middle.
        Part(from: 1.01, to: 6.99, left: -0.87, right: 0.87, bottom: 0.24, top: 0.38, colour: Map3DPalette.timber),
        Part(from: 1.01, to: 6.99, left: -0.12, right: 0.12, bottom: 0.38, top: 1.53, colour: Map3DPalette.timber),
        Part(from: 9.01, to: 14.99, left: -0.87, right: 0.87, bottom: 0.24, top: 0.38, colour: Map3DPalette.timber),
        Part(from: 9.01, to: 14.99, left: -0.12, right: 0.12, bottom: 0.38, top: 1.53, colour: Map3DPalette.timber),
        // A sign hung from the ceiling over the island's right half and
        // its track, and its lit face.
        Part(from: 15.56, to: 16.2, left: 0.71, right: 4.8, bottom: 6.32, top: 7.27, colour: Map3DPalette.dark, kind: .sign),
        Part(from: 15.5, to: 16.26, left: 0.9, right: 4.6, bottom: 6.62, top: 6.97, colour: Map3DPalette.platformEdge, glows: true, kind: .sign),
        // The vending machine, by the column.
        Part(from: 17.55, to: 18.66, left: -0.97, right: 1.05, bottom: 0, top: 3.53, colour: Map3DPalette.trainRed, kind: .vending),
        // The square column, up to the ceiling.
        Part(from: 18.8, to: 21.2, left: -1.2, right: 1.2, bottom: 0, top: 7.34, colour: Map3DPalette.tunnelWall, kind: .column),
        // A sign hung over the left half and its track.
        Part(from: 23.58, to: 24.25, left: -4.8, right: -0.71, bottom: 6.32, top: 7.27, colour: Map3DPalette.dark, kind: .sign),
        Part(from: 23.52, to: 24.31, left: -4.6, right: -0.9, bottom: 6.62, top: 6.97, colour: Map3DPalette.platformEdge, glows: true, kind: .sign),
        // Two poster boards on the middle, their posts and panels.
        Part(from: 28.53, to: 32.85, left: -0.1, right: 0.1, bottom: 0, top: 3.61, colour: Map3DPalette.steel, kind: .board),
        Part(from: 28.73, to: 32.65, left: -0.12, right: 0.12, bottom: 0.94, top: 3.48, colour: Map3DPalette.concrete, kind: .board),
        Part(from: 33.57, to: 38.08, left: -0.1, right: 0.1, bottom: 0, top: 3.61, colour: Map3DPalette.steel, kind: .board),
        Part(from: 33.76, to: 37.89, left: -0.12, right: 0.12, bottom: 0.35, top: 3.48, colour: Map3DPalette.concrete, kind: .board),
    ]

    /// How many whole modules an island `length` long takes, and where
    /// along it the first starts (the rest shared at its two ends).
    static func modules(along length: Float) -> (count: Int, start: Float) {
        let count = max(0, Int((length / Self.length).rounded(.down)))
        return (count, (length - Float(count) * Self.length) / 2)
    }
}

extension Map3DScene.Builder {
    /// Decision 860: the old version's island modules from `from` to `to`
    /// along an island `width` wide under `headroom` (`place` giving its
    /// middle at the platform's top, the way along and to the right).
    static func addIslandModules(_ mesh: inout Map3DMesh, from: Float, to: Float, width: Float, headroom: Float,
                                 place: (Float) -> (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint)) {
        typealias Module = Map3DOldIslandModule
        let (count, start) = Module.modules(along: to - from)
        let across = width / Module.width, up = headroom / Module.headroom
        for number in 0..<count {
            let base = from + start + Float(number) * Module.length
            for part in Module.parts {
                let middle = base + (part.from + part.to) / 2
                let at = place(middle)
                let foot = at.point + at.right * ((part.left + part.right) / 2 * across) + Map3DPoint(0, part.bottom * up, 0)
                let begin = mesh.vertices.count
                mesh.addBox(base: foot, forward: at.along, length: part.to - part.from, width: (part.right - part.left) * across,
                            height: (part.top - part.bottom) * up, top: part.colour, side: part.colour)
                if part.glows { mesh.makeGlowing(from: begin) }
            }
        }
    }
}
