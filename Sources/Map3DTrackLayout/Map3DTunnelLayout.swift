import GameCore

/// Decision 2461: the one rule for where a network's tunnels run and open as
/// the 3D map draws them, and how big what is drawn round them is. iOS
/// (`Map3DTunnels.swift`, `Map3DTrackCover.swift`, `Map3DSharedBuild.swift`)
/// and Android (`GameCoreC`'s `Scene3DTunnels.swift`) both read it, so the
/// camera, the bore and the portal of a tunnel are at the same place on both.
/// Worked out from the track alone; nothing of it is in a save.
public enum Map3DTunnelLayout {
    /// World units a metre.
    static let metre = Double(WorldCoordinate.unitsPerMetre)
    /// How far apart the points a track is drawn through are at most, metres.
    public static let trackStep: Double = 16

    // MARK: Sizes

    // The bore, in metres from the rails' middle (rail-structures.js
    // `BORE_R`, `BORE_FLOOR`, its spring and its arch's rise): walls
    // 3.2 m either side up to 2.8 m over the rails, one slope in to a
    // flat roof 6 m over them, the floor 1.2 m under them.
    public static let boreHalfWidth: Float = 3.2
    public static let boreSpring: Float = 2.8
    public static let boreCrown: Float = 6
    /// How far in from the walls the roof's flat reaches each way.
    public static let boreSlope: Float = 1.4
    public static let boreFloor: Float = 1.2
    /// The earth over a bore too shallow for the drawn ground to cover (a
    /// cut-and-cover tunnel's backfill), metres over its roof and past
    /// its walls; its sides fall 1 : 1 to the ground, as an embankment's.
    public static let coverThickness: Float = 0.6

    // The portal (tunnel-portals.js `PORTAL_HALF_CLEAR`, `PORTAL_WING`;
    // rail-structures.js `PORTAL_T`, `PORTAL_EMBED`, `PORTAL_DROP_MAX`):
    // a head wall 1.2 m thick reaching 2 m past the opening and 1.3 m
    // over the roof, its foot 0.8 m in the ground, wings splaying 2 m out
    // over 8 m.
    public static let portalThickness: Float = 1.2
    public static let portalShoulder: Float = 2
    public static let portalOverRoof: Float = 1.3
    public static let portalEmbed: Float = 0.8
    public static let portalDeepest: Float = 45
    public static let portalWing: Float = 8
    public static let portalSplay: Float = 2
    public static let wingThickness: Float = 0.45
    /// The band round the opening, as wide and as far proud.
    public static let portalRing: Float = 0.6
    public static let portalRingProud: Float = 0.2
    /// Decision 1096: half the width kept clear of a portal's walls round a
    /// neighbouring track's rails, metres.
    public static let trackClearance: Float = 2.05

    /// Decision 672: whether the drawn ground is cut away along the piece
    /// of bore between two samples (the rails' heights, the drawn ground
    /// over them): where the bank of earth stands over it (the ground
    /// does not cover it) and the ground at both ends is over the bore's
    /// floor, so the ground lies in the bore, which from the cab or a
    /// portal showed as a plane run through the tunnel. Cut out as a
    /// trench is (decision 375), the bank's top and sides close it.
    public static func boreCutsGround(rails: (Float, Float), grounds: (Float, Float)) -> Bool {
        let top = boreCrown + coverThickness
        let covered = rails.0 + top <= grounds.0 && rails.1 + top <= grounds.1
        return !covered && grounds.0 > rails.0 - boreFloor && grounds.1 > rails.1 - boreFloor
    }

    // MARK: Where the tunnels run

    /// What carries one stretch of an edge, by distance from its `from`
    /// node, as the 3D map draws it (``drawnStretches(_:portals:)``).
    public struct Stretch: Equatable, Sendable {
        public var kind: TrackSectionKind
        public var start: Int64
        public var end: Int64

        public init(kind: TrackSectionKind, start: Int64, end: Int64) {
            self.kind = kind
            self.start = start
            self.end = end
        }
    }

    private struct Square: Hashable {
        let column: Int
        let row: Int
    }

    /// Decision 1100: how far out a tunnel is drawn at most, past its
    /// portal, along the tunnel of a track beside it, in metres.
    public static let portalStagger: Double = 100
    /// Decision 1100: how far across another track's tunnel may run and be
    /// beside a track, in metres: ``portals(_:)``'s 11.
    public static let besideReach: Double = 11

    /// Decision 1100: each edge's stretches (``TrackEdge/sectionSpans``)
    /// as the 3D map draws them, and the nodes where a drawn tunnel meets
    /// the open; `known` are the nodes where the game's own tunnels do
    /// (``RailwaySnapshot/Node/isTunnelPortal``).
    ///
    /// The two tracks of a double line are two edges whose tunnels the
    /// game finds apart, from the ground over each, so one track's tunnel
    /// can begin tens of metres further in than its neighbour's (the
    /// Yilan Line bought: 22 of its 45 portals, 16 m to 74 m). The
    /// portals then stood apart, and between them the track still in the
    /// open had its cutting's slope rising 1 : 1 through the other
    /// track's bore, and that bore's wall stood a metre from its rails:
    /// from the cab, a hillside fallen across the line. Here the inner
    /// track's tunnel is drawn out to its neighbour's portal, over the
    /// ground (not a viaduct or bridge) and on through a node only one
    /// other edge meets, so the two open under one head wall and share
    /// one bore. Only the drawing: the game's own sections (what the
    /// track cost, the train's way) are unchanged.
    public static func drawnStretches(_ edges: [TrackAlignment], portals known: Set<TrackNodeID>) -> (edges: [[Stretch]], portals: Set<TrackNodeID>) {
        let original = edges.map { $0.edge.sectionSpans.map { Stretch(kind: $0.kind, start: $0.start, end: $0.end) } }
        // Without a tunnel there is nothing to draw out.
        guard original.contains(where: { $0.contains { $0.kind == .tunnel && $0.end > $0.start } }) else { return (original, known) }
        var portals = known
        let metre = Double(WorldCoordinate.unitsPerMetre)
        // The edges at each node: their index and whether it is their `from`.
        var meeting: [TrackNodeID: [(edge: Int, isFrom: Bool)]] = [:]
        for (index, alignment) in edges.enumerated() {
            meeting[alignment.edge.from, default: []].append((index, true))
            meeting[alignment.edge.to, default: []].append((index, false))
        }
        // Every other edge's tunnels, as level pieces in metres, by the
        // 32 m squares they reach: what runs beside an opening.
        struct Bore {
            let edge: Int
            let ax: Double, ay: Double, az: Double, bx: Double, by: Double, bz: Double
        }
        var bores: [Bore] = []
        var squares: [Square: [Int]] = [:]
        let square = 32.0
        func key(_ x: Double, _ y: Double) -> Square {
            Square(column: Int((x / square).rounded(.down)), row: Int((y / square).rounded(.down)))
        }
        for (edge, alignment) in edges.enumerated() {
            for span in original[edge] where span.kind == .tunnel && span.end > span.start {
                let line = sample(alignment.geometry, from: span.start, to: span.end)
                for (a, b) in zip(line, line.dropFirst()) {
                    let bore = Bore(edge: edge, ax: Double(a.x) / metre, ay: Double(a.y) / metre, az: Double(a.z) / metre,
                                    bx: Double(b.x) / metre, by: Double(b.y) / metre, bz: Double(b.z) / metre)
                    let reach = besideReach
                    let low = key(min(bore.ax, bore.bx) - reach, min(bore.ay, bore.by) - reach)
                    let high = key(max(bore.ax, bore.bx) + reach, max(bore.ay, bore.by) + reach)
                    for row in low.row...high.row {
                        for column in low.column...high.column { squares[Square(column: column, row: row), default: []].append(bores.count) }
                    }
                    bores.append(bore)
                }
            }
        }
        // Whether another edge's tunnel runs beside the track at `location`
        // on `edge`: within ``besideReach`` across, about as high, and
        // along it (either way).
        func besideTunnel(_ location: TrackLocation, edge: Int) -> Bool {
            let x = Double(location.position.x) / metre, y = Double(location.position.y) / metre, z = Double(location.position.z) / metre
            let dx = Double(location.direction.dx), dy = Double(location.direction.dy), length = (dx * dx + dy * dy).squareRoot()
            guard length > 0 else { return false }
            for index in squares[key(x, y)] ?? [] {
                let bore = bores[index]
                guard bore.edge != edge else { continue }
                let ux = bore.bx - bore.ax, uy = bore.by - bore.ay, squared = ux * ux + uy * uy
                guard squared > 0, abs(ux * dx + uy * dy) / (squared.squareRoot() * length) >= 0.94 else { continue }
                // Beside the piece itself, not past an end of it (past
                // the tunnel's last piece is past its portal), but for a
                // metre's slack: on the outside of a bend, a point beside
                // the joint of two pieces is past the end of both.
                let share = ((x - bore.ax) * ux + (y - bore.ay) * uy) / squared, slack = 1 / squared.squareRoot()
                guard share >= -slack, share <= 1 + slack else { continue }
                let px = bore.ax + ux * share, py = bore.ay + uy * share, pz = bore.az + (bore.bz - bore.az) * share
                // Not the track's own tunnel, met again past a node: the
                // track beside is a track's width away at least.
                let across = ((x - px) * (x - px) + (y - py) * (y - py)).squareRoot()
                if across > 2, across < besideReach, abs(z - pz) < 3 { return true }
            }
            return false
        }
        // From each opening of a tunnel to the open air (as
        // ``mouths(_:drawn:portals:)`` finds them) outwards, the
        // ground the track runs over while another track's tunnel runs
        // beside it, a step at a time.
        var painted: [Int: [(start: Int64, end: Int64)]] = [:]
        var touched = Set<TrackNodeID>()
        let step = Int64(metre), longest = Int64(portalStagger * metre)
        for (edge, alignment) in edges.enumerated() {
            let spans = original[edge]
            for (index, span) in spans.enumerated() where span.kind == .tunnel && span.end > span.start {
                let opensAtStart = index == 0 ? portals.contains(alignment.edge.from) : spans[index - 1].kind != .tunnel
                let opensAtEnd = index == spans.count - 1 ? portals.contains(alignment.edge.to) : spans[index + 1].kind != .tunnel
                for (opens, atStart) in [(opensAtStart, true), (opensAtEnd, false)] where opens {
                    var on = edge, backward = atStart, at = atStart ? span.start : span.end, walked: Int64 = 0
                    var pieces: [(edge: Int, start: Int64, end: Int64)] = []
                    var nodes: [TrackNodeID] = []
                    walk: while walked < longest {
                        let geometry = edges[on].geometry
                        if backward ? at == 0 : at == geometry.length {
                            // On through the node at the edge's end, if one
                            // other edge meets it.
                            let node = backward ? edges[on].edge.from : edges[on].edge.to
                            let others = (meeting[node] ?? []).filter { $0.edge != on }
                            guard others.count == 1, let other = others.first else { break }
                            nodes.append(node)
                            on = other.edge
                            backward = !other.isFrom
                            at = other.isFrom ? 0 : edges[other.edge].geometry.length
                            continue
                        }
                        // Over the ground only, and only while a tunnel
                        // runs beside.
                        let next = backward ? max(at - step, 0) : min(at + step, geometry.length)
                        let low = min(at, next), high = max(at, next)
                        guard original[on].allSatisfy({ $0.end <= low || $0.start >= high || $0.kind.structure == .surface }),
                              besideTunnel(geometry.location(at: next), edge: on) else { break walk }
                        pieces.append((on, low, high))
                        walked += high - low
                        at = next
                    }
                    for piece in pieces { painted[piece.edge, default: []].append((piece.start, piece.end)) }
                    touched.formUnion(nodes)
                }
            }
        }
        var stretches = original
        for (edge, pieces) in painted {
            for piece in pieces {
                var next: [Stretch] = []
                for span in stretches[edge] {
                    let low = max(span.start, piece.start), high = min(span.end, piece.end)
                    guard span.kind != .tunnel, low < high else { next.append(span); continue }
                    if span.start < low { next.append(Stretch(kind: span.kind, start: span.start, end: low)) }
                    next.append(Stretch(kind: .tunnel, start: low, end: high))
                    if high < span.end { next.append(Stretch(kind: span.kind, start: high, end: span.end)) }
                }
                stretches[edge] = next
            }
            // One stretch of each run of tunnel.
            var merged: [Stretch] = []
            for span in stretches[edge] {
                if let last = merged.last, last.kind == .tunnel, span.kind == .tunnel, last.end == span.start {
                    merged[merged.count - 1].end = span.end
                } else {
                    merged.append(span)
                }
            }
            stretches[edge] = merged
            let alignment = edges[edge]
            for piece in pieces {
                if piece.start == 0 { touched.insert(alignment.edge.from) }
                if piece.end == alignment.geometry.length { touched.insert(alignment.edge.to) }
            }
        }
        // The nodes the drawing changed: a portal where a drawn tunnel and
        // a drawn stretch in the open meet.
        for node in touched {
            let kinds = (meeting[node] ?? []).compactMap { $0.isFrom ? stretches[$0.edge].first?.kind : stretches[$0.edge].last?.kind }
            if kinds.contains(.tunnel) && kinds.contains(where: { $0 != .tunnel }) { portals.insert(node) } else { portals.remove(node) }
        }
        return (stretches, portals)
    }

    /// Whether the tunnel that is number `index` of `stretches`, `edge`'s as
    /// drawn, comes out into the open at its start and at its end: where the
    /// stretch beside it is none, or at a node of `portals`.
    public static func opens(_ stretches: [Stretch], at index: Int, of edge: TrackEdge, portals: Set<TrackNodeID>) -> (start: Bool, end: Bool) {
        (index == 0 ? portals.contains(edge.from) : stretches[index - 1].kind != .tunnel,
         index == stretches.count - 1 ? portals.contains(edge.to) : stretches[index + 1].kind != .tunnel)
    }

    /// Where a drawn tunnel opens.
    public struct Mouth: Sendable {
        /// The edge it is on, by its place in the network's list.
        public let edge: Int
        /// How far along that edge from its `from` node.
        public let distance: Int64
        /// Whether the tunnel is that edge's track after ``distance``, or before it.
        public let runsOn: Bool
        /// The track there.
        public let position: WorldCoordinate
        /// The level way into the tunnel, a metre long.
        public let into: QuadSceneVec3
    }

    /// Every end of a tunnel where the track goes on in the open, in the
    /// whole network: where an edge's sections change, and at a node
    /// that is a tunnel portal. `drawn` and `portals` are what
    /// ``drawnStretches(_:portals:)`` made of `edges`.
    public static func mouths(_ edges: [TrackAlignment], drawn: [[Stretch]], portals: Set<TrackNodeID>) -> [Mouth] {
        var mouths: [Mouth] = []
        for (number, alignment) in edges.enumerated() {
            let spans = drawn[number]
            for (index, span) in spans.enumerated() where span.kind == .tunnel && span.end > span.start {
                let opens = opens(spans, at: index, of: alignment.edge, portals: portals)
                for (isOpen, distance, sign) in [(opens.start, span.start, Float(1)), (opens.end, span.end, Float(-1))] where isOpen {
                    let location = alignment.geometry.location(at: distance)
                    let way = QuadSceneVec3(Float(location.direction.dx), 0, Float(location.direction.dy)) * sign
                    let size = way.length
                    guard size > 0, size.isFinite else { continue }
                    mouths.append(Mouth(edge: number, distance: distance, runsOn: sign > 0, position: location.position, into: way * (1 / size)))
                }
            }
        }
        return mouths
    }

    /// Where a tunnel opens in a scene: the rails' middle there and the
    /// level way into the tunnel.
    public struct PortalEnd: Sendable {
        public let point: QuadSceneVec3
        public let into: QuadSceneVec3

        public init(point: QuadSceneVec3, into: QuadSceneVec3) {
            self.point = point
            self.into = into
        }
    }

    /// A portal of tracks side by side: the middle of their opening on
    /// the rails, the way in, and the opening's half width.
    public struct Portal: Sendable {
        public let point: QuadSceneVec3
        public let into: QuadSceneVec3
        public let halfWidth: Float
    }

    /// `ends` grouped as the reference's `groupTunnelPortals`: facing the
    /// same way (within 10°), less than 12 m apart along it, 11 m across
    /// it and 2 m in height, under one wider opening. The ends are taken
    /// in a fixed order of where they stand (decision 672, review L13-7),
    /// so the same ends make the same portals whatever order the network
    /// lists its edges in.
    public static func portals(_ ends: [PortalEnd]) -> [Portal] {
        func dot(_ a: QuadSceneVec3, _ b: QuadSceneVec3) -> Float { a.x * b.x + a.y * b.y + a.z * b.z }
        let ordered = ends.sorted {
            ($0.point.x, $0.point.z, $0.into.x, $0.into.z) < ($1.point.x, $1.point.z, $1.into.x, $1.into.z)
        }
        var groups: [[PortalEnd]] = []
        for end in ordered {
            func fits(_ other: PortalEnd) -> Bool {
                let gap = other.point - end.point
                return dot(end.into, other.into) >= 0.985 && abs(dot(gap, end.into)) < 12
                    && abs(dot(gap, end.into.horizontalRight)) < 11 && abs(gap.y) < 2
            }
            if let index = groups.firstIndex(where: { $0.allSatisfy(fits) }) { groups[index].append(end) } else { groups.append([end]) }
        }
        return groups.compactMap { members in
            guard let first = members.first else { return nil }
            let sum = members.reduce(QuadSceneVec3(0, 0, 0)) { $0 + $1.into }, size = sum.length
            guard size > 0, size.isFinite else { return nil }
            let into = sum * (1 / size), sideways = into.horizontalRight
            let offsets = members.map { dot($0.point - first.point, sideways) }
            let low = offsets.min() ?? 0, high = offsets.max() ?? 0
            let front = members.map { dot($0.point - first.point, into) }.min() ?? 0
            let base = members.map(\.point.y).min() ?? first.point.y
            let middle = first.point + sideways * ((low + high) / 2) + into * front
            return Portal(point: QuadSceneVec3(middle.x, base, middle.z), into: into, halfWidth: boreHalfWidth + (high - low) / 2)
        }
    }

    // MARK: Points along a track

    /// The centre line between `start` and `end` along `geometry`, at
    /// least every ``trackStep`` metres, with its heights.
    public static func sample(_ geometry: TrackGeometry, from start: Int64, to end: Int64) -> [WorldCoordinate] {
        let step = Int64(trackStep * metre)
        var distances: [Int64] = [start]
        var next = start + step
        for distance in geometry.distances where distance > start && distance < end {
            while next < distance {
                distances.append(next)
                next += step
            }
            distances.append(distance)
            next = distance + step
        }
        while next < end {
            distances.append(next)
            next += step
        }
        distances.append(end)
        return thinned(distances.map { geometry.location(at: $0).position })
    }

    /// MAP3D-CAP: how far, in metres, the drawn track may stand from
    /// the track's own line where its points are thinned
    /// (``thinned(_:)``): under half a rail's width.
    public static let trackTolerance: Double = 0.03

    /// MAP3D-CAP: `line` without the points a straight piece no longer
    /// than ``trackStep`` passes within ``trackTolerance`` of. A bought
    /// real line's geometry has a point every 0.65 m or so; drawn at
    /// each (a bore, a bed and two rails a point), the 212 km of
    /// tunnel in a 150-train game's 12 km scene were 11.5 million
    /// triangles. A line with no points closer than ``trackStep`` is
    /// unchanged.
    public static func thinned(_ line: [WorldCoordinate]) -> [WorldCoordinate] {
        guard line.count > 2 else { return line }
        let longest = trackStep * metre, tolerance = trackTolerance * metre
        func vector(_ a: WorldCoordinate, _ b: WorldCoordinate) -> (x: Double, y: Double, z: Double) {
            (Double(b.x - a.x), Double(b.y - a.y), Double(b.z - a.z))
        }
        var kept = [line[0]]
        var anchor = 0
        for index in 1..<(line.count - 1) {
            // Whether the piece from the last point kept to the next
            // point passes this one and those left out since.
            let chord = vector(line[anchor], line[index + 1])
            let length = (chord.x * chord.x + chord.y * chord.y + chord.z * chord.z).squareRoot()
            var passes = length > 0 && length <= longest
            var between = anchor + 1
            while passes, between <= index {
                let to = vector(line[anchor], line[between])
                let along = (to.x * chord.x + to.y * chord.y + to.z * chord.z) / length
                let off = to.x * to.x + to.y * to.y + to.z * to.z - along * along
                if along < 0 || along > length || off > tolerance * tolerance { passes = false }
                between += 1
            }
            if !passes {
                kept.append(line[index])
                anchor = index
            }
        }
        kept.append(line[line.count - 1])
        return kept
    }
}
