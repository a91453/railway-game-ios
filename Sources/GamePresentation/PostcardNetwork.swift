import Foundation
import GameCore

// The network as the postcard draws it (decision 215, v2): a route map's
// simplification of the map's lines (`LineMap`), worked out here so Linux
// tests can check it, drawn by the app (`PostcardCard`).
//
// - No trains, no platforms: the track thin, each line a thin stroke of its
//   colour, and where lines share track, side by side, as a metro map
//   draws them (the map's own offsets, ``LineMap/Stretch/offset``, are
//   taken as each edge's way; a double track's two edges run opposite ways
//   on some networks, so here each stretch is turned the way its line runs,
//   from the line's first stop towards its last, and the lines over it put
//   in the order of their IDs, so the strokes keep their order along both
//   tracks).
// - A station is a small dot, spanning the lines that call at it.
// - Each name on a plate (decision 205), off the lines, off the other
//   names, nearer its own dot than any other; beside a neighbour's name
//   when the stations crowd (the owner, 2026-10-14: Taipei left of Nangang,
//   Banqiao under the line); pushed further out with a thin leader only
//   when nothing nearer is free.
//
// Decision 2610: over 40 stations the strokes and dots are finer
// (``Density``), the ends and interchanges stand out from the stations
// between them, and only names with room of their own are written, the
// interchanges first: none over another, none cut by the map's edge.

/// The postcard's map of the lines, in points of a map `size` large.
public struct PostcardNetwork: Sendable {
    /// One line's stroke along one stretch of track.
    public struct Stroke: Hashable, Sendable {
        public let line: LineID
        public let color: LineColor?
        public let points: [ScreenPoint]
    }

    /// A station's dot: a capsule from `from` to `to` (a circle where they
    /// meet), ``dotRadius`` round.
    public struct Dot: Hashable, Sendable {
        public let from: ScreenPoint
        public let to: ScreenPoint
        /// How many lines call there.
        public let callCount: Int
        /// Whether it is drawn large, over the others: an end or an
        /// interchange; on a ``Density/compact`` map every station.
        public let isHub: Bool
    }

    /// A station's name on its plate, and the leader back to its dot when
    /// the name had to stand further out.
    public struct Label: Hashable, Sendable {
        public let name: String
        public let frame: PostcardLayout.Frame
        public let leader: [ScreenPoint]?
        /// Whether it is written bold on an edged plate: an end or an
        /// interchange, on a map that is not ``Density/compact``.
        public let isHub: Bool
    }

    /// The strokes', dots' and names' measures, by how many stations there
    /// are.
    public struct Density: Hashable, Sendable {
        public let sharedLineWidth: Double
        public let lineSpacing: Double
        /// A network of single lines draws them wider.
        public let singleLineWidth: Double
        /// The casing under every stroke is this much wider.
        public let casing: Double
        public let hubDotRadius: Double
        public let hubDotEdge: Double
        public let plainDotRadius: Double
        public let plainDotEdge: Double
        /// A plain dot's edge is this much ink: faint where there are many.
        public let plainDotEdgeOpacity: Double
        public let labelSize: Double
        /// Up to 40 stations: every one is named and has the same dot.
        public let isCompact: Bool
        /// The room a name that is no end's or interchange's keeps from the
        /// names before it, so that a large map has few of them, spread out.
        public let plainLabelRoom: Double

        public init(stations: Int) {
            switch stations {
            case ...40:
                (sharedLineWidth, lineSpacing, singleLineWidth, casing) = (2.6, 3.4, 4.0, 3.0)
                (hubDotRadius, hubDotEdge, plainDotRadius, plainDotEdge) = (2.6, 1.1, 2.6, 1.1)
                (labelSize, isCompact, plainLabelRoom, plainDotEdgeOpacity) = (8.5, true, 2.0, 1.0)
            case ...100:
                (sharedLineWidth, lineSpacing, singleLineWidth, casing) = (2.2, 2.8, 3.2, 2.2)
                (hubDotRadius, hubDotEdge, plainDotRadius, plainDotEdge) = (2.2, 0.95, 1.5, 0.65)
                (labelSize, isCompact, plainLabelRoom, plainDotEdgeOpacity) = (7.5, false, 1.5, 0.8)
            default:
                (sharedLineWidth, lineSpacing, singleLineWidth, casing) = (1.9, 2.3, 2.6, 1.7)
                (hubDotRadius, hubDotEdge, plainDotRadius, plainDotEdge) = (2.1, 0.9, 1.1, 0.45)
                (labelSize, isCompact, plainLabelRoom, plainDotEdgeOpacity) = (7.2, false, 10.0, 0.6)
            }
        }
    }

    /// Every edge of track, thin, under the lines.
    public let track: [[ScreenPoint]]
    public let strokes: [Stroke]
    public let dots: [Dot]
    public let labels: [Label]
    /// The strokes' width: thinner when lines share track.
    public let lineWidth: Double
    public let density: Density

    // A map of up to 40 stations' measures (``Density``).

    /// The width of a stroke when lines run side by side, and the distance
    /// between their middles.
    public static let sharedLineWidth = 2.6
    public static let lineSpacing = 3.4
    /// A network of single lines draws them wider.
    public static let singleLineWidth = 4.0
    /// The casing under every stroke (``Palette.markerFill`` in the app),
    /// this much wider.
    public static let casing = 3.0
    public static let trackWidth = 1.2
    public static let dotRadius = 2.6
    public static let dotEdge = 1.1
    /// The names' type size, and the room round them on their plates.
    public static let labelSize = 8.5
    /// A plate's corners and how much of the land it is; a hub's plate
    /// (``Label/isHub``) hides more and has a hair of an edge in ink.
    public static let plateCorner = 3.0
    public static let plateOpacity = 0.8
    public static let hubPlateCorner = 3.5
    public static let hubPlateOpacity = 0.88
    public static let hubPlateEdge = 0.5
    public static let hubPlateEdgeOpacity = 0.18
    static let platePadding = (x: 3.0, y: 2.5)
    /// How close to the map's edge a plate may come.
    static let edgeInset = 4.0

    public init(world: GameWorld, lines: LineMap, projection: some MapProjection, size: ScreenSize) {
        var geometries: [TrackEdgeID: TrackGeometry] = [:]
        func geometry(_ edge: TrackEdgeID) -> TrackGeometry? {
            if let known = geometries[edge] { return known }
            let found = world.trackGeometry(of: edge)
            geometries[edge] = found
            return found
        }
        track = world.network.edges.compactMap { edge in
            guard let shape = geometry(edge.id), shape.length > 0 else { return nil }
            return Self.simplified(shape.points(from: 0, to: shape.length).map { projection.screenPoint(of: $0) })
        }

        // Each line's stops, the way it is drawn: from the end met first
        // along the network's longer side, so lines sharing a corridor run
        // the same way.
        let chains: [LineID: [ScreenPoint]] = Dictionary(uniqueKeysWithValues: world.lines.map { line in
            var chain = line.stops.compactMap { world.station(id: $0) }.map { projection.screenPoint(of: $0.location) }
            if let first = chain.first, let last = chain.last {
                let across = abs(last.x - first.x) >= abs(last.y - first.y)
                if across ? last.x < first.x : last.y < first.y { chain.reverse() }
            }
            return (line.id, chain)
        })

        // A depot (decision 209) is no stop of a line: no dot, no name.
        let stations = world.stations.filter { !$0.isDepot }
        let density = Density(stations: stations.count)
        self.density = density

        let byEdge = Dictionary(grouping: lines.stretches, by: \.edge)
        let shared = byEdge.values.contains { stretches in
            stretches.contains { a in stretches.contains { b in a.line != b.line && a.start < b.end && b.start < a.end } }
        }
        lineWidth = shared ? density.sharedLineWidth : density.singleLineWidth
        var strokes: [Stroke] = []
        for stretch in lines.stretches {
            guard let shape = geometry(stretch.edge) else { continue }
            let end = min(stretch.end, shape.length)
            guard stretch.start < end else { continue }
            var points = Self.simplified(shape.points(from: stretch.start, to: end).map { projection.screenPoint(of: $0) })
            guard points.count > 1 else { continue }
            if let chain = chains[stretch.line], chain.count > 1,
               Self.along(chain, points[0]) > Self.along(chain, points[points.count - 1]) {
                points.reverse()
            }
            let middle = (stretch.start + end) / 2
            let over = (byEdge[stretch.edge] ?? []).filter { $0.start <= middle && middle <= $0.end }.map(\.line)
            let order = Array(Set(over)).sorted()
            let rank = Double(order.firstIndex(of: stretch.line) ?? 0)
            let offset = (rank - Double(order.count - 1) / 2) * density.lineSpacing
            strokes.append(Stroke(line: stretch.line, color: stretch.color, points: Self.offset(points, by: offset)))
        }
        self.strokes = strokes

        // The dots: across the lines that call at each station.
        var stopping: [StationID: [LineID]] = [:]
        for line in world.lines {
            for stop in Set(line.stops) { stopping[stop, default: []].append(line.id) }
        }
        let ends = Set(world.lines.filter { !$0.isRing }.flatMap { [$0.stops.first, $0.stops.last].compactMap { $0 } })
        var dots: [Dot] = []
        var places: [Place] = []
        for station in stations {
            let at = projection.screenPoint(of: station.location)
            let ids = Set(stopping[station.id] ?? [])
            let nearest = ids.compactMap { id -> (ScreenPoint, ScreenPoint)? in
                Self.nearest(to: at, on: strokes.filter { $0.line == id }.map(\.points))
            }
            let tangent = Self.nearest(to: at, on: strokes.map(\.points)).map(\.1)
                ?? Self.nearest(to: at, on: track).map(\.1) ?? ScreenPoint(x: 1, y: 0)
            let normal = ScreenPoint(x: -tangent.y, y: tangent.x)
            let across = nearest.map { ($0.0.x - at.x) * normal.x + ($0.0.y - at.y) * normal.y }
            let low = across.min() ?? 0, high = across.max() ?? 0
            let isHub = density.isCompact || ids.count > 1 || ends.contains(station.id)
            dots.append(Dot(
                from: ScreenPoint(x: at.x + normal.x * low, y: at.y + normal.y * low),
                to: ScreenPoint(x: at.x + normal.x * high, y: at.y + normal.y * high), callCount: ids.count, isHub: isHub
            ))
            let middle = ScreenPoint(x: at.x + normal.x * (low + high) / 2, y: at.y + normal.y * (low + high) / 2)
            let mark = isHub ? density.hubDotRadius + density.hubDotEdge : density.plainDotRadius + density.plainDotEdge
            places.append(Place(
                id: station.id.rawValue, name: station.name, at: middle, tangent: tangent, reach: (high - low) / 2 + mark, calls: ids.count, isHub: isHub
            ))
        }
        self.dots = dots
        if density.isCompact {
            labels = Self.place(places, avoiding: strokes.map(\.points), track: track, lineWidth: lineWidth, size: size)
        } else {
            let lines = world.lines.sorted { $0.id < $1.id }.map { (stops: $0.stops.map(\.rawValue), isRing: $0.isRing) }
            labels = Self.placeClear(
                Self.ranked(places, lines: lines), avoiding: strokes.map(\.points), track: track, lineWidth: lineWidth, density: density, size: size
            )
        }
    }

    // MARK: - Names

    /// A station to name: the middle of its dot, the way the track runs
    /// there and how far the dot reaches across it.
    struct Place {
        let id: Int
        let name: String
        let at: ScreenPoint
        let tangent: ScreenPoint
        let reach: Double
        /// How many lines call there.
        let calls: Int
        /// Whether it is an end or an interchange.
        let isHub: Bool
    }

    /// The plate a name needs at `size`: a CJK character an em wide, others
    /// about 0.6 em.
    static func plateSize(_ name: String, at size: Double = labelSize) -> (width: Double, height: Double) {
        let em = name.unicodeScalars.reduce(0.0) { $0 + ($1.value >= 0x2E80 ? 1 : 0.6) }
        return (em * size + 2 * platePadding.x, size + 2 * platePadding.y)
    }

    /// Every one of `places` named, as well as there is room for.
    static func place(
        _ places: [Place], avoiding lines: [[ScreenPoint]], track: [[ScreenPoint]], lineWidth: Double, size: ScreenSize
    ) -> [Label] {
        let obstacles = lines.map { (points: $0, pad: lineWidth / 2 + 1.5, box: Box(enclosing: $0)) }
            + track.map { (points: $0, pad: trackWidth / 2 + 1.5, box: Box(enclosing: $0)) }
        let bounds = Box(minX: edgeInset, minY: edgeInset, maxX: size.width - edgeInset, maxY: size.height - edgeInset)
        var placed: [Box] = []
        var labels: [Label] = []
        let rings = 3, slides: [Double] = [0, 0.35, -0.35, 0.7, -0.7]
        for (index, place) in places.enumerated() {
            let (width, height) = plateSize(place.name)
            let t = place.tangent, n = ScreenPoint(x: -t.y, y: t.x)
            var candidates: [(box: Box, cost: Double, leader: Bool)] = []
            for ring in 0..<rings {
                for side in [1.0, -1.0] {
                    for (slideIndex, slide) in slides.enumerated() {
                        let reach = place.reach + 4 + Double(ring) * (height + 2) + width / 2 * abs(n.x) + height / 2 * abs(n.y)
                        let shift = slide * (width * abs(t.x) + height * abs(t.y))
                        let x = place.at.x + side * n.x * reach + t.x * shift
                        let y = place.at.y + side * n.y * reach + t.y * shift
                        // A plate a little over the map's edge is slid back in.
                        let box = Box(midX: x, midY: y, width: width, height: height).slid(into: bounds)
                        candidates.append((box, 0.6 * Double(ring) + 0.1 * Double(slideIndex), ring > 0))
                    }
                }
            }
            // Beside the names of the two stations before it, on their row.
            for neighbour in placed.suffix(2) where abs(neighbour.midX - place.at.x) < 60 && abs(neighbour.midY - place.at.y) < 40 {
                for left in [true, false] {
                    let x = left ? neighbour.minX - 3 - width : neighbour.maxX + 3
                    let box = Box(minX: x, minY: neighbour.minY, maxX: x + width, maxY: neighbour.minY + height)
                    candidates.append((box.slid(into: bounds), 0.3, false))
                }
            }
            func penalty(_ box: Box) -> Double {
                var cost = 0.0
                if obstacles.contains(where: { box.expanded(by: $0.pad).intersects($0.box) && box.distance(to: $0.points) < $0.pad }) { cost += 10 }
                if places.contains(where: { box.expanded(by: 4).contains($0.at) }) { cost += 6 }
                let own = box.distance(to: place.at)
                if places.indices.contains(where: { $0 != index && box.distance(to: places[$0].at) < own - 0.5 }) { cost += 9 }
                if placed.contains(where: { $0.expanded(by: 2).intersects(box) }) { cost += 20 }
                if !bounds.contains(box) { cost += 8 }
                return cost
            }
            var best = candidates[0], bestCost = Double.infinity
            for candidate in candidates {
                let cost = penalty(candidate.box) + candidate.cost
                if cost < bestCost { best = candidate; bestCost = cost }
            }
            placed.append(best.box)
            let leader = best.leader
                ? [place.at, best.box.nearest(to: place.at)]
                : nil
            labels.append(Label(
                name: place.name,
                frame: PostcardLayout.Frame(x: best.box.minX, y: best.box.minY, width: width, height: height),
                leader: leader, isHub: false
            ))
        }
        return labels
    }

    /// The order names are tried in on a large map: the interchanges, those
    /// of the most lines first, then of the most neighbours, then those
    /// furthest from another end or interchange; the ends; then the rest by
    /// halves of each line, its middle, its quarters and so on, so that they
    /// are spread along it.
    static func ranked(_ places: [Place], lines: [(stops: [Int], isRing: Bool)]) -> [Place] {
        var neighbours: [Int: Set<Int>] = [:], halvings: [Int: Int] = [:]
        for (stops, isRing) in lines {
            for (a, b) in zip(stops, stops.dropFirst() + (isRing ? stops.prefix(1) : [])) where a != b {
                neighbours[a, default: []].insert(b)
                neighbours[b, default: []].insert(a)
            }
            for (stop, halving) in zip(stops, Self.halvings(of: stops.count)) { halvings[stop] = min(halvings[stop] ?? .max, halving) }
        }
        let hubs = places.filter(\.isHub)
        let rank = places.map { place -> (calls: Int, degree: Int, halving: Int, apart: Double) in
            guard place.isHub else { return (0, 0, halvings[place.id] ?? .max, 0) }
            let apart = hubs.reduce(Double.infinity) { least, hub in
                let dx = hub.at.x - place.at.x, dy = hub.at.y - place.at.y
                return hub.id == place.id ? least : min(least, dx * dx + dy * dy)
            }
            return (max(place.calls, 1), neighbours[place.id]?.count ?? 0, 0, apart)
        }
        return places.indices.sorted { a, b in
            if rank[a].calls != rank[b].calls { return rank[a].calls > rank[b].calls }
            if rank[a].degree != rank[b].degree { return rank[a].degree > rank[b].degree }
            if rank[a].halving != rank[b].halving { return rank[a].halving < rank[b].halving }
            if rank[a].apart != rank[b].apart { return rank[a].apart > rank[b].apart }
            return places[a].id < places[b].id
        }.map { places[$0] }
    }

    /// Which halving of a row of `count` reaches each place in it: 0 for
    /// the middle, 1 for the middles of the halves and so on.
    static func halvings(of count: Int) -> [Int] {
        var found = [Int](repeating: 0, count: count)
        var spans = [(first: 0, end: count, depth: 0)]
        while let (first, end, depth) = spans.popLast() {
            guard first < end else { continue }
            let middle = (first + end) / 2
            found[middle] = depth
            spans.append((first, middle, depth + 1))
            spans.append((middle + 1, end, depth + 1))
        }
        return found
    }

    /// The names of `places`, in their order, that have room of their own:
    /// one that would stand over another, over an end or interchange or off
    /// the map is left out, as is a second of the same name. A plain
    /// station's also keeps off every line and dot.
    static func placeClear(
        _ places: [Place], avoiding lines: [[ScreenPoint]], track: [[ScreenPoint]], lineWidth: Double, density: Density, size: ScreenSize
    ) -> [Label] {
        let obstacles = lines.map { (points: $0, pad: lineWidth / 2 + 1, box: Box(enclosing: $0)) }
            + track.map { (points: $0, pad: trackWidth / 2 + 1, box: Box(enclosing: $0)) }
        let bounds = Box(minX: edgeInset, minY: edgeInset, maxX: size.width - edgeInset, maxY: size.height - edgeInset)
        let hubs = places.filter(\.isHub)
        var placed: [Box] = [], leaders: [[ScreenPoint]] = []
        var labels: [Label] = [], names = Set<String>()
        for place in places where !place.name.isEmpty && !names.contains(place.name) {
            let (width, height) = plateSize(place.name, at: density.labelSize)
            guard width <= bounds.maxX - bounds.minX, height <= bounds.maxY - bounds.minY else { continue }
            var candidates: [(box: Box, cost: Double, leader: Bool)] = []
            // Right, left, over and under it, then on the slants; a hub's
            // further out too, at the end of a leader.
            for ring in 0..<(place.isHub ? 10 : 3) {
                let away = place.reach + 1 + Double(ring) * (place.isHub ? 6 : 1.5)
                for (index, way) in (ring == 0 ? Self.ways.prefix(8) : Self.ways[...]).enumerated() {
                    let box = Box(
                        midX: place.at.x + way.x * away + way.holdX * width / 2, midY: place.at.y + way.y * away + way.holdY * height / 2,
                        width: width, height: height
                    )
                    candidates.append((box.slid(into: bounds), 1.5 * Double(ring) + 0.1 * Double(index), place.isHub && ring > 0))
                }
            }
            // Beside the names of the two before it, on their row.
            for neighbour in placed.suffix(2) where abs(neighbour.midX - place.at.x) < 60 && abs(neighbour.midY - place.at.y) < 40 {
                for x in [neighbour.minX - 3 - width, neighbour.maxX + 3] {
                    let box = Box(minX: x, minY: neighbour.minY, maxX: x + width, maxY: neighbour.minY + height).slid(into: bounds)
                    candidates.append((box, 1, box.distance(to: place.at) > place.reach + 4))
                }
            }
            // The ends and interchanges a leader keeps off: not those whose
            // dots are one with its own.
            let others = hubs.filter { hypot($0.at.x - place.at.x, $0.at.y - place.at.y) > 2 * density.hubDotRadius }
            let room = place.isHub ? 1.5 : density.plainLabelRoom
            var best: (box: Box, leader: [ScreenPoint]?)?, bestCost = Double.infinity
            for (box, base, hasLeader) in candidates where base < bestCost {
                let leader = hasLeader ? [place.at, box.nearest(to: place.at)] : nil
                guard bounds.expanded(by: 1e-9).contains(box), !placed.contains(where: { $0.expanded(by: room).intersects(box) }),
                      !leaders.contains(where: { box.expanded(by: 0.5).distance(to: $0) == 0 }),
                      box.distance(to: place.at) >= place.reach,
                      !hubs.contains(where: { $0.id != place.id && box.distance(to: $0.at) < $0.reach })
                else { continue }
                // A leader runs over no name, no other leader, no end or interchange.
                if let leader {
                    if placed.contains(where: { $0.expanded(by: 0.5).distance(to: leader) == 0 }) { continue }
                    if leaders.contains(where: { cross($0[0], $0[1], leader[0], leader[1]) }) { continue }
                    if others.contains(where: { distance(from: $0.at, toSegment: leader[0], leader[1]) < density.hubDotRadius }) { continue }
                }
                let own = box.distance(to: place.at)
                let isOverLine = obstacles.contains { box.expanded(by: $0.pad).intersects($0.box) && box.distance(to: $0.points) < $0.pad }
                let isNearerAnother = (place.isHub ? hubs : places).contains { $0.id != place.id && box.distance(to: $0.at) < own - 0.5 }
                if !place.isHub && (isOverLine || isNearerAnother) { continue }
                let cost = base + (isOverLine ? 6 : 0) + (isNearerAnother && !hasLeader ? 9 : 0)
                if cost < bestCost { (best, bestCost) = ((box, leader), cost) }
            }
            guard let best else { continue }
            names.insert(place.name)
            placed.append(best.box)
            if let leader = best.leader { leaders.append(leader) }
            labels.append(Label(
                name: place.name, frame: PostcardLayout.Frame(x: best.box.minX, y: best.box.minY, width: width, height: height),
                leader: best.leader, isHub: place.isHub
            ))
        }
        return labels
    }

    /// The ways a name can stand from its dot, the best first, and which part
    /// of its plate is held out towards it: a side or a corner.
    private static let ways: [(x: Double, y: Double, holdX: Double, holdY: Double)] = [
        (1, 0, 1, 0), (-1, 0, -1, 0), (0, -1, 0, -1), (0, 1, 0, 1), (0.7, -0.7, 1, -1), (0.7, 0.7, 1, 1), (-0.7, -0.7, -1, -1), (-0.7, 0.7, -1, 1),
        (0.9, -0.4, 1, -0.5), (0.9, 0.4, 1, 0.5), (-0.9, -0.4, -1, -0.5), (-0.9, 0.4, -1, 0.5),
        (0.4, -0.9, 0.5, -1), (0.4, 0.9, 0.5, 1), (-0.4, -0.9, -0.5, -1), (-0.4, 0.9, -0.5, 1),
    ]

    // MARK: - Geometry

    /// An axis-aligned box on the map.
    struct Box: Hashable {
        var minX, minY, maxX, maxY: Double

        init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
            self.minX = minX
            self.minY = minY
            self.maxX = maxX
            self.maxY = maxY
        }

        init(midX: Double, midY: Double, width: Double, height: Double) {
            self.init(minX: midX - width / 2, minY: midY - height / 2, maxX: midX + width / 2, maxY: midY + height / 2)
        }

        init(enclosing points: [ScreenPoint]) {
            self.init(
                minX: points.map(\.x).min() ?? 0, minY: points.map(\.y).min() ?? 0,
                maxX: points.map(\.x).max() ?? 0, maxY: points.map(\.y).max() ?? 0
            )
        }

        var midX: Double { (minX + maxX) / 2 }
        var midY: Double { (minY + maxY) / 2 }

        func expanded(by margin: Double) -> Box {
            Box(minX: minX - margin, minY: minY - margin, maxX: maxX + margin, maxY: maxY + margin)
        }

        /// The box moved no further than it takes to be inside `bounds`.
        func slid(into bounds: Box) -> Box {
            let width = maxX - minX, height = maxY - minY
            return Box(
                midX: min(max(midX, bounds.minX + width / 2), bounds.maxX - width / 2),
                midY: min(max(midY, bounds.minY + height / 2), bounds.maxY - height / 2), width: width, height: height
            )
        }

        /// The point of the box nearest `point`.
        func nearest(to point: ScreenPoint) -> ScreenPoint {
            ScreenPoint(x: min(max(point.x, minX), maxX), y: min(max(point.y, minY), maxY))
        }

        func intersects(_ other: Box) -> Bool {
            minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
        }

        func contains(_ point: ScreenPoint) -> Bool {
            minX <= point.x && point.x <= maxX && minY <= point.y && point.y <= maxY
        }

        func contains(_ other: Box) -> Bool {
            minX <= other.minX && minY <= other.minY && other.maxX <= maxX && other.maxY <= maxY
        }

        func distance(to point: ScreenPoint) -> Double {
            hypot(max(minX - point.x, 0, point.x - maxX), max(minY - point.y, 0, point.y - maxY))
        }

        /// The least distance from the box to the polyline: 0 where it
        /// crosses the box.
        func distance(to points: [ScreenPoint]) -> Double {
            var least = Double.infinity
            for (a, b) in zip(points, points.dropFirst()) {
                least = min(least, distance(from: a, to: b))
                if least == 0 { return 0 }
            }
            if points.count == 1 { least = distance(to: points[0]) }
            return least
        }

        private func distance(from a: ScreenPoint, to b: ScreenPoint) -> Double {
            if contains(a) || contains(b) { return 0 }
            let corners = [
                ScreenPoint(x: minX, y: minY), ScreenPoint(x: maxX, y: minY),
                ScreenPoint(x: maxX, y: maxY), ScreenPoint(x: minX, y: maxY),
            ]
            for (c, d) in zip(corners, corners.dropFirst() + [corners[0]]) where PostcardNetwork.cross(a, b, c, d) {
                return 0
            }
            return min(
                distance(to: a), distance(to: b),
                corners.map { PostcardNetwork.distance(from: $0, toSegment: a, b) }.min() ?? .infinity
            )
        }
    }

    /// Whether segments `a`–`b` and `c`–`d` cross.
    static func cross(_ a: ScreenPoint, _ b: ScreenPoint, _ c: ScreenPoint, _ d: ScreenPoint) -> Bool {
        func side(_ p: ScreenPoint, _ q: ScreenPoint, _ r: ScreenPoint) -> Double {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        let d1 = side(c, d, a), d2 = side(c, d, b), d3 = side(a, b, c), d4 = side(a, b, d)
        return d1 * d2 < 0 && d3 * d4 < 0
    }

    static func distance(from p: ScreenPoint, toSegment a: ScreenPoint, _ b: ScreenPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = dx * dx + dy * dy
        let t = length > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length, 0), 1) : 0
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }

    /// The point of `polylines` nearest `point`, and the unit direction of
    /// the segment it is on.
    static func nearest(to point: ScreenPoint, on polylines: [[ScreenPoint]]) -> (ScreenPoint, ScreenPoint)? {
        var best: (ScreenPoint, ScreenPoint, Double)?
        for points in polylines {
            for (a, b) in zip(points, points.dropFirst()) {
                let dx = b.x - a.x, dy = b.y - a.y
                let length = dx * dx + dy * dy
                guard length > 0 else { continue }
                let t = min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / length, 0), 1)
                let at = ScreenPoint(x: a.x + t * dx, y: a.y + t * dy)
                let distance = hypot(point.x - at.x, point.y - at.y)
                if distance < best?.2 ?? .infinity {
                    let norm = length.squareRoot()
                    best = (at, ScreenPoint(x: dx / norm, y: dy / norm), distance)
                }
            }
        }
        return best.map { ($0.0, $0.1) }
    }

    /// How far along `chain` (a polyline) `point` lies, by its nearest
    /// point on it.
    static func along(_ chain: [ScreenPoint], _ point: ScreenPoint) -> Double {
        var travelled = 0.0, best = (distance: Double.infinity, along: 0.0)
        for (a, b) in zip(chain, chain.dropFirst()) {
            let dx = b.x - a.x, dy = b.y - a.y
            let length = (dx * dx + dy * dy).squareRoot()
            let t = length > 0 ? min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / (length * length), 0), 1) : 0
            let distance = hypot(point.x - a.x - t * dx, point.y - a.y - t * dy)
            if distance < best.distance { best = (distance, travelled + t * length) }
            travelled += length
        }
        return best.along
    }

    /// How far a simplified polyline may stray from the track, in points:
    /// a quarter of a point, finer than the picture's pixel (a third).
    static let tolerance = 0.25

    /// `points` with the points the line would pass within ``tolerance``
    /// of anyway left out (Douglas and Peucker's simplification): the
    /// track's geometry has a point every few metres, hundreds of thousands
    /// over a whole island.
    static func simplified(_ points: [ScreenPoint]) -> [ScreenPoint] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var spans = [(0, points.count - 1)]
        while let (first, last) = spans.popLast() {
            guard last > first + 1 else { continue }
            var farthest = (index: first, distance: 0.0)
            for index in (first + 1)..<last {
                let distance = Self.distance(from: points[index], toSegment: points[first], points[last])
                if distance > farthest.distance { farthest = (index, distance) }
            }
            if farthest.distance > tolerance {
                keep[farthest.index] = true
                spans.append((first, farthest.index))
                spans.append((farthest.index, last))
            }
        }
        return points.indices.filter { keep[$0] }.map { points[$0] }
    }

    /// `points` moved `distance` to their left (as they run; the screen's y
    /// grows downwards), each by the mean of its segments' normals.
    static func offset(_ points: [ScreenPoint], by distance: Double) -> [ScreenPoint] {
        guard distance != 0, points.count > 1 else { return points }
        return points.indices.map { index in
            let a = points[max(index - 1, 0)], b = points[min(index + 1, points.count - 1)]
            let dx = b.x - a.x, dy = b.y - a.y
            let length = max((dx * dx + dy * dy).squareRoot(), 1e-9)
            return ScreenPoint(x: points[index].x + dy / length * distance, y: points[index].y - dx / length * distance)
        }
    }
}
