import GameCore

// Decision 2350: the postcard's network as an official route map draws it,
// every stroke level, upright or at 45° (an octilinear schematic), worked
// out from plain numbers so that Android's `PostcardSchematicEngine.kt`
// gives the same picture from the same input, line for line.
//
// The steps: (A) the lines' stations and the edges between them become key
// stations (ends, junctions, interchanges, sharp corners) and the segments
// between them; (B) the key stations go on a grid of whole cells in the
// order they lie in on the map, and each segment takes a path of legs in
// the eight directions; (C) lines sharing a segment stand side by side,
// joined at the bends so every leg keeps its direction; (D) the dots, the
// ends' badges and the names, none over another.
//
// Kept the same on both platforms by using only + - * / and square roots,
// no trigonometry, no random numbers and no order taken from a hash table.
// The game's y runs south, as a picture's does, so north stays up.

/// The stations and lines a schematic is drawn from. The order of either
/// list, and the way round a line's stops are written, change nothing.
public struct PostcardSchematicInput: Hashable, Sendable {
    /// A station, `x` metres east and `y` metres south.
    public struct Station: Hashable, Sendable {
        public let id: Int
        public let name: String
        public let x: Double
        public let y: Double
        /// A depot (decision 209) is no stop: it is left out of every line.
        public let isDepot: Bool

        public init(id: Int, name: String, x: Double, y: Double, isDepot: Bool = false) {
            self.id = id
            self.name = name
            self.x = x
            self.y = y
            self.isDepot = isDepot
        }
    }

    /// A line: its badge's code and colour, and its stops' IDs in order; a
    /// ring runs on from the last stop to the first.
    public struct Line: Hashable, Sendable {
        public let id: Int
        public let code: String
        public let rgb: Int
        public let isRing: Bool
        public let stops: [Int]

        public init(id: Int, code: String, rgb: Int, isRing: Bool = false, stops: [Int]) {
            self.id = id
            self.code = code
            self.rgb = rgb
            self.isRing = isRing
            self.stops = stops
        }
    }

    public let stations: [Station]
    public let lines: [Line]

    public init(stations: [Station], lines: [Line]) {
        self.stations = stations
        self.lines = lines
    }

    /// `world`'s stations and lines, with the badges the lines have
    /// everywhere else (``LineBadge/codes(for:automaticColor:)``).
    public init(world: GameWorld) {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let codes = LineBadge.codes(for: world.lines)
        self.init(
            stations: world.stations.map {
                Station(
                    id: $0.id.rawValue, name: $0.name,
                    x: Double($0.location.x) / metre, y: Double($0.location.y) / metre, isDepot: $0.isDepot
                )
            },
            lines: world.lines.map {
                Line(
                    id: $0.id.rawValue, code: codes[$0.id] ?? "", rgb: LineBadge.ownColor(of: $0),
                    isRing: $0.isRing, stops: $0.stops.map(\.rawValue)
                )
            }
        )
    }
}

/// The schematic, in points of a map `size` large.
public struct PostcardSchematic: Hashable, Sendable {
    /// One line's stroke. Every step from a point to the next is level,
    /// upright or at 45°.
    public struct Stroke: Hashable, Sendable {
        public let line: Int
        public let rgb: Int
        public let width: Double
        public let points: [ScreenPoint]
        /// How round the corner at each point is, 0 for a square one: as
        /// many as ``points``, the first and last 0 unless ``isClosed``.
        public let cornerRadii: [Double]
        /// Whether the last point joins the first (a ring); the first point
        /// is not written again.
        public let isClosed: Bool
    }

    /// A station's mark: a dot, or, where several lines call, a white
    /// capsule from `from` to `to` across them.
    public struct Dot: Hashable, Sendable {
        public let station: Int
        public let from: ScreenPoint
        public let to: ScreenPoint
        public let lineCount: Int
        /// Whether it is drawn large, over the others: an interchange, and
        /// on a map of more than 40 stations a line's end too.
        public let isHub: Bool

        public var isInterchange: Bool { lineCount > 1 }
        public var center: ScreenPoint { ScreenPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2) }
    }

    /// The square badge at a line's end.
    public struct Badge: Hashable, Sendable {
        public let line: Int
        public let station: Int
        public let code: String
        public let rgb: Int
        /// Whether the code is written dark, on a pale colour.
        public let wantsDarkText: Bool
        public let frame: PostcardLayout.Frame
    }

    /// A station's name.
    public struct Label: Hashable, Sendable {
        public let station: Int
        public let name: String
        /// The plate before it is turned; it turns about its middle.
        public let frame: PostcardLayout.Frame
        /// 0, or 45: turned so the name climbs to the right.
        public let angle: Int
        /// The short leader from the dot to the plate, for a name that had
        /// no room beside its station.
        public let leader: [ScreenPoint]?
        /// Whether it is written bold: an end or an interchange, on a map
        /// of more than 40 stations.
        public let isHub: Bool
    }

    public let strokes: [Stroke]
    public let dots: [Dot]
    public let badges: [Badge]
    public let labels: [Label]
    /// The measures this map is drawn with.
    public let density: Density
    /// The names' type size on this map.
    public var labelSize: Double { density.labelSize }
    /// The least distance this map keeps between two stations.
    public var minimumSpacing: Double { density.minimumSpacing }
    /// The card this network asks for: ``NetworkPostcard/Shape/tall`` when
    /// its lines are more than a tenth taller than they are wide.
    public let aspectShape: NetworkPostcard.Shape
    /// The box round everything drawn.
    public let bounds: PostcardLayout.Frame
    /// What the best of the layouts tried still gets wrong; 0 on a map that
    /// keeps every rule (stations too close, segments on top of each other,
    /// a badge with no room).
    public let violations: Int

    // The strokes' and dots' measures are the postcard's own, on a map of up
    // to 40 stations; a larger one's are finer (``Density``).
    public static let sharedLineWidth = PostcardNetwork.sharedLineWidth
    public static let lineSpacing = PostcardNetwork.lineSpacing
    public static let singleLineWidth = PostcardNetwork.singleLineWidth
    public static let dotRadius = PostcardNetwork.dotRadius
    public static let dotEdge = PostcardNetwork.dotEdge
    public static let badgeSize = 7.0
    /// How close to the map's edge anything may come.
    public static let edgeInset = 6.0
    /// The longest leader.
    public static let leaderLimit = 12.0

    /// The measures, which names are tried and what goes first, by how many
    /// stations there are (decision 2610: all of them, not the type alone).
    public struct Density: Hashable, Sendable {
        public enum Names: Hashable, Sendable {
            case all, alternate, keyOnly
        }

        public let labelSize: Double
        public let minimumSpacing: Double
        public let names: Names
        /// Whether a name may be turned by 45°.
        public let slants: Bool
        public let sharedLineWidth: Double
        public let lineSpacing: Double
        public let singleLineWidth: Double
        public let hubDotRadius: Double
        public let hubDotEdge: Double
        /// A plain station's mark, within its line on a crowded map, so that
        /// a row of them does not hide it.
        public let plainDotRadius: Double
        public let plainDotEdge: Double
        public let badgeSize: Double
        /// The longest leader.
        public let leaderLimit: Double
        /// Whether the interchanges of the most lines are named first, not
        /// the ends, and stand out from the other stations with the ends.
        public let ranksHubs: Bool
        /// Whether a leader may run over a line, for a name with no other
        /// place.
        public let leadsOverLines: Bool

        public init(stations: Int) {
            switch stations {
            case ...40:
                (labelSize, minimumSpacing, names, slants, ranksHubs) = (8.5, 9.0, .all, false, false)
                (sharedLineWidth, lineSpacing, singleLineWidth) = (2.6, 3.4, 4.0)
                (hubDotRadius, hubDotEdge, plainDotRadius, plainDotEdge) = (2.6, 1.1, 2.0, 0.9)
                (badgeSize, leaderLimit, leadsOverLines) = (7.0, 12.0, false)
            case ...80:
                (labelSize, minimumSpacing, names, slants, ranksHubs) = (7.5, 7.0, .all, true, true)
                (sharedLineWidth, lineSpacing, singleLineWidth) = (2.5, 3.2, 3.8)
                (hubDotRadius, hubDotEdge, plainDotRadius, plainDotEdge) = (2.5, 1.0, 1.65, 0.75)
                (badgeSize, leaderLimit, leadsOverLines) = (6.8, 14.0, false)
            case ...150:
                (labelSize, minimumSpacing, names, slants, ranksHubs) = (7.0, 5.5, .alternate, true, true)
                (sharedLineWidth, lineSpacing, singleLineWidth) = (2.3, 2.9, 3.4)
                (hubDotRadius, hubDotEdge, plainDotRadius, plainDotEdge) = (2.3, 0.95, 1.25, 0.55)
                (badgeSize, leaderLimit, leadsOverLines) = (6.4, 16.0, false)
            default:
                (labelSize, minimumSpacing, names, slants, ranksHubs) = (6.8, 4.5, .keyOnly, true, true)
                (sharedLineWidth, lineSpacing, singleLineWidth) = (2.15, 2.65, 3.0)
                (hubDotRadius, hubDotEdge, plainDotRadius, plainDotEdge) = (2.2, 0.9, 0.95, 0.4)
                (badgeSize, leaderLimit, leadsOverLines) = (6.0, 18.0, true)
            }
        }
    }

    /// With more lines than this, one from a large interchange to a quiet end
    /// has its badge at that end alone.
    static let crowdedLines = 8

    /// The most grids tried for the names left out.
    static let tryLimit = 40

    /// The plate `name` needs, as ``PostcardNetwork/plateSize(_:)`` has it
    /// at another type size.
    static func plateSize(_ name: String, at size: Double) -> (width: Double, height: Double) {
        let em = name.unicodeScalars.reduce(0.0) { $0 + ($1.value >= 0x2E80 ? 1 : 0.6) }
        return (em * size + 2 * PostcardNetwork.platePadding.x, size + 2 * PostcardNetwork.platePadding.y)
    }

    /// How long a leader may be on the largest maps, in points, for a name
    /// with no nearer place.
    static let farLeaderLimit = 40.0

    /// Corner radius of a stroke among `lines` lines side by side.
    static func cornerRadius(lines: Int, spacing: Double = lineSpacing) -> Double {
        4.0 + Double(max(lines, 1) - 1) * spacing / 2
    }

    public init(world: GameWorld, size: ScreenSize) {
        self.init(input: PostcardSchematicInput(world: world), size: size)
    }

    public init(input: PostcardSchematicInput, size: ScreenSize) {
        let network = SchematicNetwork(input)
        let density = Density(stations: network.stations.count)
        func layout(_ fineness: Int, _ exits: Bool, _ widened: [SchematicRouter.Gap]) -> SchematicDrawing {
            let router = SchematicRouter(network, fineness: fineness, assignsExits: exits, widened: widened, density: density)
            return SchematicDrawing(network, router, density: density, size: size)
        }
        // The grids tried, in a fixed order: the first that keeps every rule
        // and names every end and interchange, else the one that misses
        // least. The two finest only while a rule is still broken.
        var drawing = layout(1, true, [])
        var fineness = 1, exits = true
        search: for finer in 1...4 {
            if finer > 2 && drawing.violations == 0 { break }
            for assigned in [true, false] {
                if drawing.isComplete { break search }
                if finer == 1 && assigned { continue }
                let next = layout(finer, assigned, [])
                if next.isBetter(than: drawing) { (drawing, fineness, exits) = (next, finer, assigned) }
            }
        }
        // Then the gaps beside each end and interchange still without a name
        // are widened one at a time, keeping each that leaves fewer without.
        var widened: [SchematicRouter.Gap] = [], tries = 0, isBetter = true
        while isBetter && drawing.violations == 0 && !drawing.unnamed.isEmpty {
            isBetter = false
            search: for station in drawing.unnamed {
                for gap in drawing.gaps(beside: station) {
                    if tries == Self.tryLimit { break search }
                    tries += 1
                    let next = layout(fineness, exits, widened + [gap])
                    if next.violations <= drawing.violations && next.unnamed.count < drawing.unnamed.count {
                        drawing = next
                        widened.append(gap)
                        isBetter = true
                        break search
                    }
                }
            }
        }
        strokes = drawing.strokes
        dots = drawing.dots
        badges = drawing.badges
        labels = drawing.labels
        self.density = density
        aspectShape = drawing.gridHeight > drawing.gridWidth * 1.1 ? .tall : .wide
        bounds = drawing.bounds
        violations = drawing.violations
    }
}

// MARK: - The eight directions

/// The eight directions, counted from east anticlockwise as they look on
/// the map: east, north-east, north… (y runs south).
enum Octilinear {
    static let dx = [1, 1, 0, -1, -1, -1, 0, 1]
    static let dy = [0, -1, -1, -1, 0, 1, 1, 1]
    /// Half the square root of 2.
    static let half = 0.7071067811865476
    static let unitX = [1, half, 0, -half, -1, -half, 0, half]
    static let unitY = [0, -half, -1, -half, 0, half, 1, half]

    /// How many eighths of a turn lie between two directions, 0 to 4.
    static func turn(_ a: Int, _ b: Int) -> Int {
        let d = (a - b + 8) % 8
        return min(d, 8 - d)
    }

    /// An angle's stand-in, 0 up to 8 the way the directions count, exact
    /// at each of them and rising between, without trigonometry.
    static func pseudoAngle(_ x: Double, _ y: Double) -> Double {
        let ax = abs(x), ay = abs(y)
        if ax + ay == 0 { return 0 }
        let quarter = 2 * ay / (ax + ay)
        if y <= 0 { return x >= 0 ? quarter : 4 - quarter }
        return x < 0 ? 4 + quarter : (quarter == 0 ? 0 : 8 - quarter)
    }
}

// MARK: - Step A: key stations and the segments between them

/// The network as key stations joined by segments.
struct SchematicNetwork {
    struct Segment {
        /// Its stations' indices, a key station at each end.
        var stations: [Int]
        /// The lines over it, by index, ascending.
        var lines: [Int]
        /// How many station distances each step counts for.
        var weights: [Double]
        var weight: Double
    }

    struct Line {
        let input: PostcardSchematicInput.Line
        /// Its stops' station indices, depots and repeats left out, the
        /// same whichever way round they were written.
        var stops: [Int]
        var isRing: Bool
    }

    /// One line's run over one segment.
    struct Run {
        let segment: Int
        let isForward: Bool
    }

    let stations: [PostcardSchematicInput.Station]
    private(set) var lines: [Line] = []
    /// How many lines call at each station.
    private(set) var callCounts: [Int]
    /// Whether each station is the end of a line that is no ring.
    private(set) var isTerminus: [Bool]
    private(set) var isKey: [Bool]
    private(set) var segments: [Segment] = []
    /// The segments at each station, ascending (only a key station's ends
    /// matter).
    private(set) var segmentsAt: [[Int]]
    /// Each line's way over the segments, from its first stop.
    private(set) var runs: [[Run]] = []
    /// The middle of the distances between neighbouring stations, in metres.
    private(set) var medianDistance = 1.0

    private var edges: [(a: Int, b: Int, lines: [Int])] = []
    private var edgeIndex: [Int: Int] = [:]
    private var neighbours: [[(station: Int, edge: Int)]]

    init(_ input: PostcardSchematicInput) {
        var kept: [PostcardSchematicInput.Station] = []
        let sorted = input.stations.filter { !$0.isDepot && $0.x.isFinite && $0.y.isFinite }.sorted {
            if $0.id != $1.id { return $0.id < $1.id }
            return $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y
        }
        for station in sorted where kept.last?.id != station.id { kept.append(station) }
        stations = kept
        callCounts = [Int](repeating: 0, count: kept.count)
        isTerminus = [Bool](repeating: false, count: kept.count)
        isKey = [Bool](repeating: false, count: kept.count)
        segmentsAt = [[Int]](repeating: [], count: kept.count)
        neighbours = [[(station: Int, edge: Int)]](repeating: [], count: kept.count)

        var indices: [Int: Int] = [:]
        for (index, station) in kept.enumerated() { indices[station.id] = index }
        readLines(input.lines, indices)
        joinEdges()
        findKeyStations()
        traceSegments()
        splitLoops()
        weighSegments()
        followLines()
    }

    private mutating func readLines(_ input: [PostcardSchematicInput.Line], _ indices: [Int: Int]) {
        for line in input.sorted(by: { $0.id < $1.id }) where lines.last?.input.id != line.id {
            var stops: [Int] = []
            for id in line.stops {
                if let index = indices[id], stops.last != index { stops.append(index) }
            }
            var isRing = line.isRing
            if isRing {
                while stops.count > 1, stops.first == stops.last { stops.removeLast() }
                isRing = stops.count > 2
            }
            if isRing {
                stops = Self.fromLeast(stops)
            } else if let first = stops.first, let last = stops.last, first > last {
                stops.reverse()
            }
            lines.append(Line(input: line, stops: stops, isRing: isRing))
        }
        // A line left with one stop goes nowhere, so it is not drawn.
        for line in lines where line.stops.count > 1 {
            for stop in Set(line.stops) { callCounts[stop] += 1 }
            if !line.isRing {
                isTerminus[line.stops[0]] = true
                isTerminus[line.stops[line.stops.count - 1]] = true
            }
        }
    }

    /// A ring's stops from the least of them, towards its lesser neighbour.
    private static func fromLeast(_ stops: [Int]) -> [Int] {
        var start = 0
        for index in 1..<stops.count where stops[index] < stops[start] { start = index }
        let count = stops.count
        let forward = stops[(start + 1) % count] <= stops[(start + count - 1) % count]
        return (0..<count).map { stops[(start + (forward ? $0 : count - $0)) % count] }
    }

    /// The steps of a line: from each stop to the next, round a ring too.
    private func steps(of line: Line) -> Int {
        line.stops.count < 2 ? 0 : (line.isRing ? line.stops.count : line.stops.count - 1)
    }

    private mutating func joinEdges() {
        for (index, line) in lines.enumerated() {
            for step in 0..<steps(of: line) {
                let from = line.stops[step], to = line.stops[(step + 1) % line.stops.count]
                let a = min(from, to), b = max(from, to)
                if let known = edgeIndex[a * stations.count + b] {
                    if edges[known].lines.last != index { edges[known].lines.append(index) }
                } else {
                    edgeIndex[a * stations.count + b] = edges.count
                    neighbours[a].append((b, edges.count))
                    neighbours[b].append((a, edges.count))
                    edges.append((a, b, [index]))
                }
            }
        }
        for index in neighbours.indices { neighbours[index].sort { $0.station < $1.station } }
        let distances = edges.map { Self.distance(stations[$0.a], stations[$0.b]) }.filter { $0 > 0 }.sorted()
        if !distances.isEmpty { medianDistance = distances[(distances.count - 1) / 2] }
    }

    private static func distance(_ a: PostcardSchematicInput.Station, _ b: PostcardSchematicInput.Station) -> Double {
        ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }

    private mutating func findKeyStations() {
        for index in stations.indices {
            let around = neighbours[index]
            if isTerminus[index] || around.count != 2 {
                isKey[index] = true
            } else if edges[around[0].edge].lines != edges[around[1].edge].lines {
                isKey[index] = true
            } else {
                isKey[index] = turnsSharply(at: index, from: around[0].station, to: around[1].station)
            }
        }
        // Where a line turns back on the way it came.
        for line in lines {
            let count = line.stops.count
            for step in 0..<steps(of: line) where line.isRing || step > 0 {
                if line.stops[(step + count - 1) % count] == line.stops[(step + 1) % count] { isKey[line.stops[step]] = true }
            }
        }
    }

    /// Whether the way through a station turns by more than 70°.
    private func turnsSharply(at station: Int, from: Int, to: Int) -> Bool {
        let at = stations[station], a = stations[from], b = stations[to]
        let inX = at.x - a.x, inY = at.y - a.y, outX = b.x - at.x, outY = b.y - at.y
        let lengths = ((inX * inX + inY * inY) * (outX * outX + outY * outY)).squareRoot()
        // The cosine of 70°.
        return lengths > 0 && inX * outX + inY * outY < 0.3420201433256687 * lengths
    }

    private mutating func traceSegments() {
        segments = []
        var used = [Bool](repeating: false, count: edges.count)
        func trace(_ isKey: [Bool], from start: Int, over first: (station: Int, edge: Int)) -> Segment {
            var chain = [start, first.station]
            var edge = first.edge
            used[edge] = true
            while !isKey[chain[chain.count - 1]] {
                let around = neighbours[chain[chain.count - 1]]
                let next = around[0].edge == edge ? around[1] : around[0]
                edge = next.edge
                used[edge] = true
                chain.append(next.station)
            }
            return Segment(stations: chain, lines: edges[edge].lines, weights: [], weight: 0)
        }
        for station in stations.indices where isKey[station] {
            for next in neighbours[station] where !used[next.edge] {
                segments.append(trace(isKey, from: station, over: next))
            }
        }
        // A ring with no key station starts at its least one.
        for station in stations.indices where !isKey[station] && !used[neighbours[station][0].edge] {
            isKey[station] = true
            segments.append(trace(isKey, from: station, over: neighbours[station][0]))
        }
    }

    /// Makes the middle station a key one of a segment that ends where it
    /// began, then of segments joining the same two stations, so that each
    /// goes its own way round.
    private mutating func splitLoops() {
        while true {
            var middles: [Int] = []
            for segment in segments where segment.stations.count > 2 && segment.stations[0] == segment.stations[segment.stations.count - 1] {
                middles.append(segment.stations[segment.stations.count / 2])
            }
            if middles.isEmpty {
                var joined: [Int: Int] = [:]
                func pair(_ segment: Segment) -> Int {
                    let a = segment.stations[0], b = segment.stations[segment.stations.count - 1]
                    return min(a, b) * stations.count + max(a, b)
                }
                for segment in segments { joined[pair(segment), default: 0] += 1 }
                for segment in segments where segment.stations.count > 2 && joined[pair(segment)]! > 1 {
                    middles.append(segment.stations[segment.stations.count / 2])
                }
            }
            if middles.isEmpty { break }
            for middle in middles { isKey[middle] = true }
            traceSegments()
        }
    }

    private mutating func weighSegments() {
        for (index, segment) in segments.enumerated() {
            segmentsAt[segment.stations[0]].append(index)
            segmentsAt[segment.stations[segment.stations.count - 1]].append(index)
        }
        for index in segments.indices {
            let chain = segments[index].stations
            var weights = [Double](repeating: 1, count: chain.count - 1)
            // The first station out of a large hub stands twice as far, clear
            // of the others round it.
            if segmentsAt[chain[0]].count >= 5 { weights[0] = 2 }
            if segmentsAt[chain[chain.count - 1]].count >= 5 { weights[weights.count - 1] = 2 }
            segments[index].weights = weights
            segments[index].weight = weights.reduce(0, +)
        }
    }

    private mutating func followLines() {
        var place: [(segment: Int, position: Int)] = [(segment: Int, position: Int)](repeating: (0, 0), count: edges.count)
        for (index, segment) in segments.enumerated() {
            for position in 0..<(segment.stations.count - 1) {
                let a = segment.stations[position], b = segment.stations[position + 1]
                place[edgeIndex[min(a, b) * stations.count + max(a, b)]!] = (index, position)
            }
        }
        for index in lines.indices {
            // A ring is followed from a key station.
            if lines[index].isRing, let start = lines[index].stops.firstIndex(where: { isKey[$0] }) {
                lines[index].stops = Array(lines[index].stops[start...] + lines[index].stops[..<start])
            }
            let line = lines[index]
            var way: [Run] = []
            for step in 0..<steps(of: line) where isKey[line.stops[step]] {
                let from = line.stops[step], to = line.stops[(step + 1) % line.stops.count]
                let at = place[edgeIndex[min(from, to) * stations.count + max(from, to)]!]
                way.append(Run(segment: at.segment, isForward: segments[at.segment].stations[at.position] == from))
            }
            runs.append(way)
        }
    }
}

// MARK: - Step B: the grid and the segments' paths

/// The key stations on a grid of whole cells and each segment's path over
/// it. `fineness` cells make the least distance between two stations.
struct SchematicRouter {
    struct Leg {
        var direction: Int
        var length: Int
    }

    struct Path {
        var legs: [Leg] = []
        var cost = Int.max
    }

    /// The gap after a row, or a column, of the key stations' order.
    struct Gap {
        let isRow: Bool
        let index: Int
    }

    let network: SchematicNetwork
    let fineness: Int
    /// Each key station's row and column in the order, before the gaps.
    private(set) var ranks: [(row: Int, column: Int)]
    private(set) var rowCount = 0
    private(set) var columnCount = 0
    /// Each station's cell; only a key station has one.
    private(set) var column: [Int]
    private(set) var row: [Int]
    /// Each segment's legs, from its first station to its last.
    private(set) var paths: [Path]
    /// Steps of the grid two segments both take.
    private(set) var overlaps = 0
    /// The sum of the paths' costs.
    private(set) var cost = 0

    private let density: PostcardSchematic.Density
    private var width = 0
    private var height = 0
    /// The direction each segment should leave its first and its last
    /// station in, or -1.
    private var exits: [(Int, Int)]

    // What is on the grid now, by cell.
    private var station: [Int] = []
    private var stationNear: [Int] = []
    private var covered: [Int] = []
    private var near: [Int] = []
    /// Diagonal steps by the cell at their upper left: `falling` runs down
    /// to the right, `rising` up to the right.
    private var falling: [Int] = []
    private var rising: [Int] = []

    init(_ network: SchematicNetwork, fineness: Int, assignsExits: Bool, widened: [Gap], density: PostcardSchematic.Density) {
        self.network = network
        self.fineness = fineness
        self.density = density
        ranks = [(row: Int, column: Int)](repeating: (0, 0), count: network.stations.count)
        column = [Int](repeating: 0, count: network.stations.count)
        row = [Int](repeating: 0, count: network.stations.count)
        paths = [Path](repeating: Path(), count: network.segments.count)
        exits = [(Int, Int)](repeating: (-1, -1), count: network.segments.count)
        placeStations(widened)
        if assignsExits { assignExits() }
        route()
    }

    // MARK: The grid

    /// Puts each key station in a row and a column in the order it lies in
    /// from the north and the west, then widens the gaps until every
    /// segment has room for its stations.
    private mutating func placeStations(_ widened: [Gap]) {
        let keys = network.stations.indices.filter { network.isKey[$0] }
        guard !keys.isEmpty else { return }
        let stations = network.stations
        var rowStarts: [Double] = [], columnStarts: [Double] = []
        let byRow = keys.sorted {
            if stations[$0].y != stations[$1].y { return stations[$0].y < stations[$1].y }
            return stations[$0].x != stations[$1].x ? stations[$0].x < stations[$1].x : $0 < $1
        }
        for key in byRow {
            if rowStarts.isEmpty || stations[key].y - rowStarts[rowStarts.count - 1] >= 150 { rowStarts.append(stations[key].y) }
            row[key] = rowStarts.count - 1
        }
        let byColumn = keys.sorted {
            if stations[$0].x != stations[$1].x { return stations[$0].x < stations[$1].x }
            return stations[$0].y != stations[$1].y ? stations[$0].y < stations[$1].y : $0 < $1
        }
        var rowsTaken: [Int] = []
        for key in byColumn {
            // Two stations never share a cell: the second starts a column.
            if columnStarts.isEmpty || stations[key].x - columnStarts[columnStarts.count - 1] >= 150 || rowsTaken.contains(row[key]) {
                columnStarts.append(stations[key].x)
                rowsTaken = []
            }
            column[key] = columnStarts.count - 1
            rowsTaken.append(row[key])
        }
        var rowGaps = gaps(rowStarts), columnGaps = gaps(columnStarts)
        for key in keys where network.segmentsAt[key].count >= 5 {
            for (index, position) in [(0, row[key]), (1, column[key])] {
                for gap in [position - 1, position] {
                    if index == 0, rowGaps.indices.contains(gap) { rowGaps[gap] = max(rowGaps[gap], 3) }
                    if index == 1, columnGaps.indices.contains(gap) { columnGaps[gap] = max(columnGaps[gap], 3) }
                }
            }
        }
        for gap in widened {
            if gap.isRow { rowGaps[gap.index] += fineness } else { columnGaps[gap.index] += fineness }
        }
        widen(&rowGaps, &columnGaps)
        for key in keys { ranks[key] = (row[key], column[key]) }
        rowCount = rowStarts.count
        columnCount = columnStarts.count

        // Room round the grid for the ways round.
        let border = 6 * fineness + 2
        var rows = [border], columns = [border]
        for gap in rowGaps { rows.append(rows[rows.count - 1] + gap) }
        for gap in columnGaps { columns.append(columns[columns.count - 1] + gap) }
        for key in keys {
            row[key] = rows[row[key]]
            column[key] = columns[column[key]]
        }
        width = columns[columns.count - 1] + border + 1
        height = rows[rows.count - 1] + border + 1
        station = [Int](repeating: -1, count: width * height)
        stationNear = [Int](repeating: 0, count: width * height)
        covered = stationNear
        near = stationNear
        falling = stationNear
        rising = stationNear
        for key in keys {
            station[row[key] * width + column[key]] = key
            stamp(&stationNear, column[key], row[key], reach: fineness, by: 1)
        }
    }

    /// The cells between neighbouring rows (or columns): their distance in
    /// the network's usual station distances, 1 to 4 of them.
    private func gaps(_ starts: [Double]) -> [Int] {
        guard starts.count > 1 else { return [] }
        return (1..<starts.count).map { index in
            let cells = (Double(fineness) * (starts[index] - starts[index - 1]) / network.medianDistance + 0.5).rounded(.down)
            return Int(min(max(cells, 1), Double(4 * fineness)))
        }
    }

    /// Widens, a cell at a time, the gap that gives the most segments still
    /// too short more length (the narrowest of those), until none is.
    private func widen(_ rowGaps: inout [Int], _ columnGaps: inout [Int]) {
        let segments = network.segments
        for _ in 0..<(400 * fineness) {
            var rowNeeds = [Int](repeating: 0, count: rowGaps.count)
            var columnNeeds = [Int](repeating: 0, count: columnGaps.count)
            var isShort = false
            for segment in segments {
                let a = segment.stations[0], b = segment.stations[segment.stations.count - 1]
                let columns = min(column[a], column[b])..<max(column[a], column[b])
                let rows = min(row[a], row[b])..<max(row[a], row[b])
                var across = 0, down = 0
                for gap in columns { across += columnGaps[gap] }
                for gap in rows { down += rowGaps[gap] }
                let length = Double(max(across, down)) + 0.41421356237309515 * Double(min(across, down))
                if length + 1e-9 >= segment.weight * Double(fineness) || (columns.isEmpty && rows.isEmpty) { continue }
                isShort = true
                // Along the way the segment really runs, so a line down an
                // island stays one.
                let from = network.stations[a], to = network.stations[b]
                if rows.isEmpty || (!columns.isEmpty && abs(to.x - from.x) >= abs(to.y - from.y)) {
                    for gap in columns { columnNeeds[gap] += 1 }
                } else {
                    for gap in rows { rowNeeds[gap] += 1 }
                }
            }
            if !isShort { break }
            var most = 0, narrowest = 0, choice = 0
            for (index, need) in columnNeeds.enumerated() where need > most || (need == most && need > 0 && columnGaps[index] < narrowest) {
                (most, narrowest, choice) = (need, columnGaps[index], index)
            }
            for (index, need) in rowNeeds.enumerated() where need > most || (need == most && need > 0 && rowGaps[index] < narrowest) {
                (most, narrowest, choice) = (need, rowGaps[index], columnGaps.count + index)
            }
            if choice < columnGaps.count { columnGaps[choice] += 1 } else { rowGaps[choice - columnGaps.count] += 1 }
        }
    }

    // MARK: The ways out of a hub

    /// Gives each segment at a key station of three to eight its own way
    /// out, keeping the order they lie in round it, with the least turning
    /// in all; of equals, the first in the directions' order.
    private mutating func assignExits() {
        for key in network.stations.indices where network.isKey[key] {
            let around = network.segmentsAt[key]
            guard (3...8).contains(around.count) else { continue }
            var wanted: [(angle: Double, segment: Int)] = []
            for segment in around {
                let other = otherEnd(of: segment, from: key)
                wanted.append((Octilinear.pseudoAngle(Double(column[other] - column[key]), Double(row[other] - row[key])), segment))
            }
            wanted.sort { $0.angle != $1.angle ? $0.angle < $1.angle : $0.segment < $1.segment }
            var best: [Int] = [], bestCost = Double.infinity
            for mask in 0..<256 where mask.nonzeroBitCount == around.count {
                let ways = (0..<8).filter { mask >> $0 & 1 == 1 }
                for shift in ways.indices {
                    let choice = wanted.indices.map { ways[($0 + shift) % ways.count] }
                    var cost = 0.0
                    for (index, way) in choice.enumerated() {
                        let turned = abs(wanted[index].angle - Double(way))
                        cost += min(turned, 8 - turned)
                    }
                    if cost < bestCost - 1e-9 || (cost < bestCost + 1e-9 && choice.lexicographicallyPrecedes(best)) {
                        best = choice
                        bestCost = cost
                    }
                }
            }
            for (index, want) in wanted.enumerated() {
                if network.segments[want.segment].stations[0] == key { exits[want.segment].0 = best[index] } else { exits[want.segment].1 = best[index] }
            }
        }
    }

    private func otherEnd(of segment: Int, from key: Int) -> Int {
        let chain = network.segments[segment].stations
        return chain[0] == key ? chain[chain.count - 1] : chain[0]
    }

    // MARK: The paths

    private mutating func route() {
        let segments = network.segments
        let order = segments.indices.sorted {
            if segments[$0].lines.count != segments[$1].lines.count { return segments[$0].lines.count > segments[$1].lines.count }
            if segments[$0].stations.count != segments[$1].stations.count { return segments[$0].stations.count > segments[$1].stations.count }
            return $0 < $1
        }
        for segment in order {
            paths[segment] = bestPath(for: segment)
            mark(segment, by: 1)
        }
        // Taken up and laid again, now that the others are there.
        for _ in 0..<4 {
            var changed = false
            for segment in order {
                mark(segment, by: -1)
                let old = price(paths[segment].legs, for: segment, limit: Int.max)
                let new = bestPath(for: segment)
                if new.cost < old {
                    paths[segment] = new
                    changed = true
                }
                mark(segment, by: 1)
            }
            if !changed { break }
        }
        for segment in order {
            mark(segment, by: -1)
            paths[segment].cost = price(paths[segment].legs, for: segment, limit: Int.max)
            mark(segment, by: 1)
            cost += paths[segment].cost
        }
        countOverlaps()
    }

    /// The cheapest of a segment's ways: straight, or one leg level or
    /// upright between two at 45° or the other way about; only when those
    /// meet something, the same with a push of 1 to 6 stations' distance
    /// out of either end or both.
    private func bestPath(for segment: Int) -> Path {
        let chain = network.segments[segment].stations
        let from = chain[0], to = chain[chain.count - 1]
        let x = column[to] - column[from], y = row[to] - row[from]
        var best = Path()
        func consider(_ legs: [Leg]) {
            guard let legs = Self.joined(legs) else { return }
            let cost = price(legs, for: segment, limit: best.cost)
            if cost < best.cost { best = Path(legs: legs, cost: cost) }
        }
        let long = max(abs(x), abs(y)), short = min(abs(x), abs(y))
        for first in 0...(long - short) { consider(Self.straightFirst(x, y, first)) }
        if short > 1 {
            for first in 1..<short { consider(Self.slantFirst(x, y, first)) }
        }
        if best.cost < Self.trouble { return best }
        for push in 1...6 {
            let length = push * fineness
            for direction in 0..<8 {
                let pushX = Octilinear.dx[direction] * length, pushY = Octilinear.dy[direction] * length
                let out = Leg(direction: direction, length: length), back = Leg(direction: (direction + 4) % 8, length: length)
                let restX = x - pushX, restY = y - pushY
                let rest = max(abs(restX), abs(restY)) - min(abs(restX), abs(restY))
                for first in rest == 0 ? [0] : [0, rest] {
                    consider([out] + Self.straightFirst(restX, restY, first))
                    consider(Self.straightFirst(restX, restY, first) + [out])
                }
                for first in long == short ? [0] : [0, long - short] {
                    consider([out] + Self.straightFirst(x, y, first) + [back])
                }
            }
        }
        if best.legs.isEmpty {
            // Nothing keeps to the gentle turns: the plain way.
            best.legs = Self.straightFirst(x, y, long - short).filter { $0.length > 0 }
        }
        return best
    }

    /// `first` cells level or upright, the whole slant, then the rest.
    private static func straightFirst(_ x: Int, _ y: Int, _ first: Int) -> [Leg] {
        let long = max(abs(x), abs(y)), short = min(abs(x), abs(y))
        let straight = abs(x) >= abs(y) ? (x > 0 ? 0 : 4) : (y < 0 ? 2 : 6)
        let slant = x > 0 ? (y < 0 ? 1 : 7) : (y < 0 ? 3 : 5)
        return [Leg(direction: straight, length: first), Leg(direction: slant, length: short), Leg(direction: straight, length: long - short - first)]
    }

    /// `first` cells of the slant, the whole straight, then the rest of it.
    private static func slantFirst(_ x: Int, _ y: Int, _ first: Int) -> [Leg] {
        let long = max(abs(x), abs(y)), short = min(abs(x), abs(y))
        let straight = abs(x) >= abs(y) ? (x > 0 ? 0 : 4) : (y < 0 ? 2 : 6)
        let slant = x > 0 ? (y < 0 ? 1 : 7) : (y < 0 ? 3 : 5)
        return [Leg(direction: slant, length: first), Leg(direction: straight, length: long - short), Leg(direction: slant, length: short - first)]
    }

    /// `legs` without the empty ones and with those in one direction made
    /// one; `nil` when any two turn by more than 90°, or none is left.
    private static func joined(_ legs: [Leg]) -> [Leg]? {
        var result: [Leg] = []
        for leg in legs where leg.length > 0 {
            if let last = result.last {
                if last.direction == leg.direction {
                    result[result.count - 1].length += leg.length
                    continue
                }
                if Octilinear.turn(last.direction, leg.direction) > 2 { return nil }
            }
            result.append(leg)
        }
        return result.isEmpty ? nil : result
    }

    /// A path dearer than this meets another or comes too near one.
    private static let trouble = 1_000
    private static let crossing = 10 * trouble

    /// What a path costs: 10 for every crossing, more on another station or
    /// along another segment, 1 for coming near; then, worth less than any
    /// of those, its bends and its length. Gives up past `limit`.
    private func price(_ legs: [Leg], for segment: Int, limit: Int) -> Int {
        let chain = network.segments[segment].stations
        let from = chain[0], to = chain[chain.count - 1]
        let endX = column[to], endY = row[to]
        var x = column[from], y = row[from]
        let startX = x, startY = y
        var cost = 0, touches = 0
        // Round its own ends a segment is always near the others there.
        let clear = 2 * fineness
        for (index, leg) in legs.enumerated() {
            cost += leg.length * (leg.direction % 2 == 0 ? 2 : 3)
            if index > 0 { cost += Octilinear.turn(legs[index - 1].direction, leg.direction) == 1 ? 25 : 60 }
            if leg.length < fineness, network.segments[segment].lines.count > 1 { cost += 30 }
            let dx = Octilinear.dx[leg.direction], dy = Octilinear.dy[leg.direction]
            for _ in 0..<leg.length {
                if dx != 0 && dy != 0 {
                    let corner = min(y, y + dy) * width + min(x, x + dx)
                    cost += (dx == dy ? rising[corner] : falling[corner]) * Self.crossing
                }
                x += dx
                y += dy
                if x == endX && y == endY { continue }
                let cell = y * width + x
                if station[cell] >= 0 { cost += 3 * Self.crossing }
                cost += covered[cell] * Self.crossing
                if max(abs(x - startX), abs(y - startY)) > clear && max(abs(x - endX), abs(y - endY)) > clear { touches += near[cell] }
                let isByStart = max(abs(x - startX), abs(y - startY)) <= fineness, isByEnd = max(abs(x - endX), abs(y - endY)) <= fineness
                let others = stationNear[cell] - (isByStart ? 1 : 0) - (isByEnd ? 1 : 0)
                if others > 0 { cost += others * 300 }
            }
            if cost >= limit { return cost }
        }
        cost += (touches + 2 * fineness) / (3 * fineness) * Self.trouble
        guard let first = legs.first, let last = legs.last else { return cost }
        let (outWay, inWay) = exits[segment]
        if outWay >= 0 { cost += Octilinear.turn(first.direction, outWay) * 90 }
        if inWay >= 0 { cost += Octilinear.turn((last.direction + 4) % 8, inWay) * 90 }
        cost += turning(at: from, leaving: first.direction, segment) + turning(at: to, leaving: (last.direction + 4) % 8, segment)
        return cost
    }

    /// What the lines' turns at a key station cost, from this segment into
    /// each other one laid that shares a line with it.
    private func turning(at key: Int, leaving direction: Int, _ segment: Int) -> Int {
        var cost = 0
        for other in network.segmentsAt[key] where other != segment && isLaid(other) {
            let legs = paths[other].legs
            let way = network.segments[other].stations[0] == key ? legs[0].direction : (legs[legs.count - 1].direction + 4) % 8
            let apart = Octilinear.turn(direction, way)
            if apart == 0 { cost += 2 * Self.crossing }
            if !network.segments[segment].lines.contains(where: network.segments[other].lines.contains) { continue }
            switch apart {
            case 4: break
            case 3: cost += 25
            case 2: cost += 100
            case 1: cost += 400
            default: break
            }
        }
        return cost
    }

    private func isLaid(_ segment: Int) -> Bool { !paths[segment].legs.isEmpty }

    /// Puts a segment's path on the grid, or takes it off.
    private mutating func mark(_ segment: Int, by change: Int) {
        let chain = network.segments[segment].stations
        var x = column[chain[0]], y = row[chain[0]]
        // Lines side by side are wider than one.
        let extra = Double(network.segments[segment].lines.count - 1) * density.lineSpacing / 2
        let reach = fineness + Int((extra * Double(fineness) / density.minimumSpacing).rounded(.down))
        let legs = paths[segment].legs
        for (index, leg) in legs.enumerated() {
            let dx = Octilinear.dx[leg.direction], dy = Octilinear.dy[leg.direction]
            for step in 0..<leg.length {
                if dx != 0 && dy != 0 {
                    let corner = min(y, y + dy) * width + min(x, x + dx)
                    if dx == dy { falling[corner] += change } else { rising[corner] += change }
                }
                x += dx
                y += dy
                if index == legs.count - 1 && step == leg.length - 1 { continue }
                covered[y * width + x] += change
                stamp(&near, x, y, reach: reach, by: change)
            }
        }
    }

    private func stamp(_ field: inout [Int], _ x: Int, _ y: Int, reach: Int, by change: Int) {
        for cellY in max(y - reach, 0)...min(y + reach, height - 1) {
            for cellX in max(x - reach, 0)...min(x + reach, width - 1) { field[cellY * width + cellX] += change }
        }
    }

    private mutating func countOverlaps() {
        // Each step by its lesser cell and its way: level, falling, upright,
        // rising.
        var taken = [Bool](repeating: false, count: width * height * 4)
        for (index, segment) in network.segments.enumerated() {
            var x = column[segment.stations[0]], y = row[segment.stations[0]]
            for leg in paths[index].legs {
                let dx = Octilinear.dx[leg.direction], dy = Octilinear.dy[leg.direction]
                for _ in 0..<leg.length {
                    let isBackward = leg.direction >= 3 && leg.direction <= 6
                    let cell = isBackward ? (y + dy) * width + x + dx : y * width + x
                    let step = cell * 4 + leg.direction % 4
                    if taken[step] { overlaps += 1 }
                    taken[step] = true
                    x += dx
                    y += dy
                }
            }
        }
    }
}

// MARK: - Steps C and D: what is drawn

/// A shape's extent across the four ways the map's edges run: along x, y,
/// x + y and x - y. Two shapes whose edges all run those ways are apart
/// exactly when one of the four tells them apart.
struct SchematicZone {
    var minX, maxX, minY, maxY, minSum, maxSum, minDifference, maxDifference: Double

    /// A plate `width` by `height` about (`x`, `y`), upright or turned to
    /// climb by 45°.
    init(x: Double, y: Double, width: Double, height: Double, isSlanted: Bool) {
        let w = width / 2, h = height / 2
        let level = isSlanted ? Octilinear.half * (w + h) : w
        let upright = isSlanted ? level : h
        let sum = isSlanted ? 2 * Octilinear.half * h : w + h
        let difference = isSlanted ? 2 * Octilinear.half * w : sum
        minX = x - level
        maxX = x + level
        minY = y - upright
        maxY = y + upright
        minSum = x + y - sum
        maxSum = x + y + sum
        minDifference = x - y - difference
        maxDifference = x - y + difference
    }

    /// A stroke from `a` to `b` with `pad` on every side.
    init(from a: ScreenPoint, to b: ScreenPoint, pad: Double) {
        let slanted = pad * 2 * Octilinear.half
        minX = min(a.x, b.x) - pad
        maxX = max(a.x, b.x) + pad
        minY = min(a.y, b.y) - pad
        maxY = max(a.y, b.y) + pad
        minSum = min(a.x + a.y, b.x + b.y) - slanted
        maxSum = max(a.x + a.y, b.x + b.y) + slanted
        minDifference = min(a.x - a.y, b.x - b.y) - slanted
        maxDifference = max(a.x - a.y, b.x - b.y) + slanted
    }

    func overlaps(_ other: SchematicZone) -> Bool {
        minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
            && minSum < other.maxSum && other.minSum < maxSum
            && minDifference < other.maxDifference && other.minDifference < maxDifference
    }
}

/// One layout, fitted to the map and drawn.
struct SchematicDrawing {
    private(set) var strokes: [PostcardSchematic.Stroke] = []
    private(set) var dots: [PostcardSchematic.Dot] = []
    private(set) var badges: [PostcardSchematic.Badge] = []
    private(set) var labels: [PostcardSchematic.Label] = []
    private(set) var bounds = PostcardLayout.Frame(x: 0, y: 0, width: 0, height: 0)
    private(set) var violations = 0
    /// Ends and interchanges left without a name.
    private(set) var unnamed: [Int] = []
    /// The lines' extent, in cells.
    private(set) var gridWidth = 0.0
    private(set) var gridHeight = 0.0

    private let network: SchematicNetwork
    private let density: PostcardSchematic.Density
    private let size: ScreenSize
    private let cost: Int
    private let ranks: [(row: Int, column: Int)]
    private let rowCount: Int
    private let columnCount: Int
    /// Each station's middle, and the direction of the line through it.
    private var places: [ScreenPoint]
    private var ways: [Int]
    /// Half the length of each station's capsule.
    private var reaches: [Double]
    /// Each segment's bends, its ends included, and its legs' directions.
    private var bends: [[ScreenPoint]] = []
    private var directions: [[Int]] = []

    private var strokeZones: [SchematicZone] = []
    private var dotZones: [SchematicZone] = []
    private var plateZones: [SchematicZone] = []

    init(_ network: SchematicNetwork, _ router: SchematicRouter, density: PostcardSchematic.Density, size: ScreenSize) {
        self.network = network
        self.density = density
        self.size = size
        cost = router.cost
        ranks = router.ranks
        rowCount = router.rowCount
        columnCount = router.columnCount
        let count = network.stations.count
        places = [ScreenPoint](repeating: ScreenPoint(x: size.width / 2, y: size.height / 2), count: count)
        ways = [Int](repeating: 0, count: count)
        reaches = [Double](repeating: 0, count: count)
        guard count > 0 else { return }
        fit(router)
        spreadStations()
        slideStations()
        drawStrokes()
        drawDots()
        placeHubNamesAndBadges()
        nameOthers()
        measureBounds()
        violations += router.overlaps + tooClose()
    }

    /// Fewer broken rules, then fewer ends and interchanges unnamed, then
    /// the plainer paths.
    func isBetter(than other: SchematicDrawing) -> Bool {
        if violations != other.violations { return violations < other.violations }
        if unnamed.count != other.unnamed.count { return unnamed.count < other.unnamed.count }
        return cost < other.cost
    }

    var isComplete: Bool { violations == 0 && unnamed.isEmpty }

    /// The gaps on the four sides of a key station.
    func gaps(beside station: Int) -> [SchematicRouter.Gap] {
        guard network.isKey[station] else { return [] }
        let (row, column) = ranks[station]
        var gaps: [SchematicRouter.Gap] = []
        if row > 0 { gaps.append(SchematicRouter.Gap(isRow: true, index: row - 1)) }
        if row < rowCount - 1 { gaps.append(SchematicRouter.Gap(isRow: true, index: row)) }
        if column > 0 { gaps.append(SchematicRouter.Gap(isRow: false, index: column - 1)) }
        if column < columnCount - 1 { gaps.append(SchematicRouter.Gap(isRow: false, index: column)) }
        return gaps
    }

    // MARK: On the map

    /// Fits the grid into the map: with room round it for names while the
    /// stations keep their distance, with less when they would not.
    private mutating func fit(_ router: SchematicRouter) {
        var minX = Int.max, maxX = Int.min, minY = Int.max, maxY = Int.min
        var corners: [[(Int, Int)]] = []
        for (index, segment) in network.segments.enumerated() {
            var x = router.column[segment.stations[0]], y = router.row[segment.stations[0]]
            var points = [(x, y)]
            for leg in router.paths[index].legs {
                x += Octilinear.dx[leg.direction] * leg.length
                y += Octilinear.dy[leg.direction] * leg.length
                points.append((x, y))
            }
            corners.append(points)
            directions.append(router.paths[index].legs.map(\.direction))
        }
        let keys = network.stations.indices.filter { network.isKey[$0] }
        for (x, y) in corners.joined() + keys.map({ (router.column[$0], router.row[$0]) }) {
            minX = min(minX, x)
            maxX = max(maxX, x)
            minY = min(minY, y)
            maxY = max(maxY, y)
        }
        gridWidth = Double(maxX - minX)
        gridHeight = Double(maxY - minY)
        func scale(_ marginX: Double, _ marginY: Double) -> Double {
            min((size.width - 2 * marginX) / max(gridWidth, 1), (size.height - 2 * marginY) / max(gridHeight, 1))
        }
        let least = density.minimumSpacing * 1.02 / Double(router.fineness)
        var cell = scale(36, 28)
        if cell < least { cell = max(cell, min(least, scale(18, 16))) }
        // A tiny network is not blown up past this, nor a crowded one folded
        // past a point of nothing.
        cell = max(min(cell, 64 / Double(router.fineness)), 0.01)
        let left = (size.width - gridWidth * cell) / 2, top = (size.height - gridHeight * cell) / 2
        func point(_ x: Int, _ y: Int) -> ScreenPoint {
            ScreenPoint(x: left + Double(x - minX) * cell, y: top + Double(y - minY) * cell)
        }
        bends = corners.map { $0.map { point($0.0, $0.1) } }
        for key in keys { places[key] = point(router.column[key], router.row[key]) }
    }

    /// The point `distance` along segment `segment`, and its leg.
    private func point(on segment: Int, at distance: Double) -> (ScreenPoint, Int) {
        let points = bends[segment]
        var left = distance
        for leg in 0..<(points.count - 1) {
            let length = Self.distance(points[leg], points[leg + 1])
            if left <= length || leg == points.count - 2 {
                let way = directions[segment][leg]
                return (ScreenPoint(x: points[leg].x + Octilinear.unitX[way] * left, y: points[leg].y + Octilinear.unitY[way] * left), way)
            }
            left -= length
        }
        return (points[0], 0)
    }

    private func length(of segment: Int) -> Double {
        var length = 0.0
        for leg in 0..<(bends[segment].count - 1) { length += Self.distance(bends[segment][leg], bends[segment][leg + 1]) }
        return length
    }

    static func distance(_ a: ScreenPoint, _ b: ScreenPoint) -> Double {
        ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }

    /// Spreads each segment's stations over its path by their weights.
    private mutating func spreadStations() {
        for (index, segment) in network.segments.enumerated() where segment.stations.count > 2 {
            let unit = length(of: index) / segment.weight
            var along = 0.0
            for position in 1..<(segment.stations.count - 1) {
                along += segment.weights[position - 1] * unit
                (places[segment.stations[position]], ways[segment.stations[position]]) = point(on: index, at: along)
            }
        }
        // A key station's line is that of the segment with the most lines.
        for key in network.stations.indices where network.isKey[key] {
            var most = 0
            for segment in network.segmentsAt[key] where network.segments[segment].lines.count > most {
                most = network.segments[segment].lines.count
                ways[key] = leaving(key, segment)
            }
        }
    }

    /// The direction a segment leaves key station `key` in.
    private func leaving(_ key: Int, _ segment: Int) -> Int {
        let legs = directions[segment]
        return network.segments[segment].stations[0] == key ? legs[0] : (legs[legs.count - 1] + 4) % 8
    }

    /// Slides a station that stands too near another, or on another
    /// segment, along its own by up to 45% of the distance to the next.
    private mutating func slideStations() {
        let least = density.minimumSpacing
        for _ in 0..<3 {
            var moved = false
            for (index, segment) in network.segments.enumerated() where segment.stations.count > 2 {
                let unit = length(of: index) / segment.weight
                var along = 0.0
                for position in 1..<(segment.stations.count - 1) {
                    along += segment.weights[position - 1] * unit
                    let station = segment.stations[position]
                    var best = trouble(at: places[station], station, index, least)
                    if best == 0 { continue }
                    for step in 1...9 {
                        for side in [1.0, -1.0] {
                            let (place, way) = point(on: index, at: along + side * Double(step) * 0.05 * unit)
                            let left = trouble(at: place, station, index, least)
                            if left < best {
                                best = left
                                places[station] = place
                                ways[station] = way
                                moved = true
                            }
                        }
                        if best == 0 { break }
                    }
                }
            }
            if !moved { break }
        }
    }

    /// How badly a station would stand at `place`: 2 for each other one too
    /// near, 1 for each segment not its own it would seem to be on.
    private func trouble(at place: ScreenPoint, _ station: Int, _ segment: Int, _ least: Double) -> Int {
        var trouble = 0
        for other in places.indices where other != station {
            let dx = places[other].x - place.x, dy = places[other].y - place.y
            if dx * dx + dy * dy < (least + 1e-6) * (least + 1e-6) { trouble += 2 }
        }
        for other in bends.indices where other != segment {
            let clear = density.hubDotRadius + density.hubDotEdge + density.sharedLineWidth / 2
                + Double(network.segments[other].lines.count - 1) * density.lineSpacing / 2
            for leg in 0..<(bends[other].count - 1) where Self.distance(place, toLeg: bends[other][leg], bends[other][leg + 1]) < clear {
                trouble += 1
                break
            }
        }
        return trouble
    }

    static func distance(_ point: ScreenPoint, toLeg a: ScreenPoint, _ b: ScreenPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = dx * dx + dy * dy
        let along = length > 0 ? min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / length, 0), 1) : 0
        return distance(point, ScreenPoint(x: a.x + along * dx, y: a.y + along * dy))
    }

    private func tooClose() -> Int {
        var pairs = 0
        for a in places.indices {
            for b in places.indices where b > a && Self.distance(places[a], places[b]) < density.minimumSpacing - 1e-6 { pairs += 1 }
        }
        return pairs
    }

    // MARK: Step C: the lines side by side

    /// Whether each segment's lines are counted off to the left of the way
    /// back over it rather than the way out: of the way that runs east, or
    /// due north; and where lines run on side by side into the next segment,
    /// of the same way through both, so that they never change sides.
    private func reversedSegments() -> [Bool] {
        let segments = network.segments
        var isReversed = [Bool](repeating: false, count: segments.count)
        var isSet = isReversed
        for start in segments.indices where !isSet[start] {
            let from = bends[start][0], to = bends[start][bends[start].count - 1]
            isReversed[start] = abs(to.x - from.x) > 1e-6 ? to.x < from.x : to.y > from.y
            isSet[start] = true
            var queue = [start], head = 0
            while head < queue.count {
                let segment = queue[head]
                head += 1
                if segments[segment].lines.count < 2 { continue }
                let chain = segments[segment].stations
                for (end, key) in [(0, chain[0]), (1, chain[chain.count - 1])] {
                    for next in network.segmentsAt[key] where !isSet[next] {
                        let shared = segments[next].lines.filter { segments[segment].lines.contains($0) }.count
                        if shared < 2 { continue }
                        // Out of one at its last station, into the next at
                        // its first: the same way through both.
                        let runsOn = (end == 1) == (segments[next].stations[0] == key)
                        isReversed[next] = runsOn ? isReversed[segment] : !isReversed[segment]
                        isSet[next] = true
                        queue.append(next)
                    }
                }
            }
        }
        return isReversed
    }

    private mutating func drawStrokes() {
        let isReversed = reversedSegments()
        let shared = network.segments.contains { $0.lines.count > 1 }
        let lineWidth = shared ? density.sharedLineWidth : density.singleLineWidth
        for (index, line) in network.lines.enumerated() {
            var drawn = Set<Int>()
            var legs: [StrokeLeg] = []
            var isWhole = true
            func finish(isClosed: Bool) {
                if let stroke = Self.stroke(line.input, legs, width: lineWidth, spacing: density.lineSpacing, isClosed: isClosed) { strokes.append(stroke) }
                legs = []
            }
            for run in network.runs[index] {
                // A line back over its own way is drawn there once.
                if !drawn.insert(run.segment).inserted {
                    finish(isClosed: false)
                    isWhole = false
                    continue
                }
                let lines = network.segments[run.segment].lines
                let rank = Double(lines.firstIndex(of: index) ?? 0) - Double(lines.count - 1) / 2
                let offset = rank * density.lineSpacing * (isReversed[run.segment] == run.isForward ? -1 : 1)
                let points = bends[run.segment], ways = directions[run.segment]
                for position in ways.indices {
                    let leg = run.isForward ? position : ways.count - 1 - position
                    legs.append(StrokeLeg(
                        from: run.isForward ? points[leg] : points[leg + 1], to: run.isForward ? points[leg + 1] : points[leg],
                        direction: run.isForward ? ways[leg] : (ways[leg] + 4) % 8, offset: offset, lines: lines.count
                    ))
                }
            }
            finish(isClosed: line.isRing && isWhole)
        }
        for stroke in strokes {
            for (a, b) in Self.sides(of: stroke) { strokeZones.append(SchematicZone(from: a, to: b, pad: stroke.width / 2)) }
        }
    }

    /// One leg of a line's stroke: the middle of its segment there, and how
    /// far to the left of it, as it runs, the line stands.
    private struct StrokeLeg {
        let from: ScreenPoint
        let to: ScreenPoint
        let direction: Int
        let offset: Double
        let lines: Int

        /// `point` moved to the line's side.
        func aside(_ point: ScreenPoint) -> ScreenPoint {
            // Left of (x, y) on a map whose y runs down is (y, -x).
            ScreenPoint(x: point.x + Octilinear.unitY[direction] * offset, y: point.y - Octilinear.unitX[direction] * offset)
        }
    }

    static func sides(of stroke: PostcardSchematic.Stroke) -> [(ScreenPoint, ScreenPoint)] {
        var sides: [(ScreenPoint, ScreenPoint)] = []
        for index in stroke.points.indices.dropFirst() { sides.append((stroke.points[index - 1], stroke.points[index])) }
        if stroke.isClosed { sides.append((stroke.points[stroke.points.count - 1], stroke.points[0])) }
        return sides
    }

    private static func stroke(_ line: PostcardSchematicInput.Line, _ legs: [StrokeLeg], width: Double, spacing: Double, isClosed: Bool) -> PostcardSchematic.Stroke? {
        guard let first = legs.first, let last = legs.last else { return nil }
        var points: [ScreenPoint] = [], counts: [Int] = []
        if !isClosed {
            points.append(first.aside(first.from))
            counts.append(0)
        }
        for index in (isClosed ? 0 : 1)..<legs.count {
            let a = legs[(index + legs.count - 1) % legs.count], b = legs[index]
            for point in joint(a, b) {
                points.append(point)
                counts.append(max(a.lines, b.lines))
            }
        }
        if !isClosed {
            points.append(last.aside(last.to))
            counts.append(0)
        }
        // Each corner takes no more than half of the shorter side by it.
        let count = points.count
        let radii = points.indices.map { index -> Double in
            if counts[index] == 0 { return 0 }
            let before = distance(points[index], points[(index + count - 1) % count]), after = distance(points[index], points[(index + 1) % count])
            return min(PostcardSchematic.cornerRadius(lines: counts[index], spacing: spacing), min(before, after) / 2)
        }
        return PostcardSchematic.Stroke(line: line.id, rgb: line.rgb, width: width, points: points, cornerRadii: radii, isClosed: isClosed)
    }

    /// The points that lead a stroke from leg `a` into leg `b`: where their
    /// sides meet; for one straight on that changes its place among the
    /// others, a short step at 45°; none where nothing changes.
    private static func joint(_ a: StrokeLeg, _ b: StrokeLeg) -> [ScreenPoint] {
        let ax = Octilinear.unitX[a.direction], ay = Octilinear.unitY[a.direction]
        let bx = Octilinear.unitX[b.direction], by = Octilinear.unitY[b.direction]
        let from = a.aside(b.from), to = b.aside(b.from)
        let turn = Octilinear.turn(a.direction, b.direction)
        if turn == 0 {
            let step = abs(b.offset - a.offset)
            if step < 1e-9 { return [] }
            return [
                ScreenPoint(x: from.x - ax * step / 2, y: from.y - ay * step / 2),
                ScreenPoint(x: to.x + ax * step / 2, y: to.y + ay * step / 2),
            ]
        }
        if turn == 4 { return distance(from, to) < 1e-9 ? [from] : [from, to] }
        let along = ((to.x - from.x) * by - (to.y - from.y) * bx) / (ax * by - ay * bx)
        return [ScreenPoint(x: from.x + ax * along, y: from.y + ay * along)]
    }

    // MARK: Step D: dots, badges and names

    private mutating func drawDots() {
        for (index, station) in network.stations.enumerated() {
            let lines = network.callCounts[index]
            var bundle = 0
            if network.isKey[index] {
                for segment in network.segmentsAt[index] { bundle = max(bundle, network.segments[segment].lines.count) }
            } else {
                bundle = lines
            }
            // Lines that only cross make a short capsule, not a plain dot.
            reaches[index] = Double(max(bundle, min(lines, 2)) - 1) * density.lineSpacing / 2
            if reaches[index] < 0 { reaches[index] = 0 }
            let place = places[index], reach = reaches[index]
            let acrossX = Octilinear.unitY[ways[index]] * reach, acrossY = -Octilinear.unitX[ways[index]] * reach
            let dot = PostcardSchematic.Dot(
                station: station.id, from: ScreenPoint(x: place.x + acrossX, y: place.y + acrossY),
                to: ScreenPoint(x: place.x - acrossX, y: place.y - acrossY), lineCount: lines,
                isHub: lines > 1 || density.ranksHubs && network.isTerminus[index]
            )
            dots.append(dot)
            dotZones.append(SchematicZone(from: dot.from, to: dot.to, pad: density.hubDotRadius + density.hubDotEdge / 2))
        }
    }

    /// How far a station's mark reaches from its middle in a direction.
    private func reach(of station: Int, _ direction: Int) -> Double {
        let across = abs(Octilinear.unitX[direction] * Octilinear.unitY[ways[station]] - Octilinear.unitY[direction] * Octilinear.unitX[ways[station]])
        return across * reaches[station] + density.hubDotRadius + density.hubDotEdge / 2
    }

    private func isInside(_ zone: SchematicZone) -> Bool {
        let inset = PostcardSchematic.edgeInset
        return zone.minX >= inset && zone.minY >= inset && zone.maxX <= size.width - inset && zone.maxY <= size.height - inset
    }

    /// The ends and interchanges in the order they are named in: the ends
    /// first on a small map, where all have room; on a large one the
    /// interchanges of the most lines, then of the most ways out.
    private func hubs() -> [Int] {
        let ends = network.stations.indices.filter { network.isTerminus[$0] }
        let hubs = ends + network.stations.indices.filter { !network.isTerminus[$0] && network.callCounts[$0] > 1 }
        guard density.ranksHubs else { return hubs }
        return hubs.sorted { a, b in
            if network.callCounts[a] != network.callCounts[b] { return network.callCounts[a] > network.callCounts[b] }
            if network.segmentsAt[a].count != network.segmentsAt[b].count { return network.segmentsAt[a].count > network.segmentsAt[b].count }
            if network.isTerminus[a] != network.isTerminus[b] { return network.isTerminus[a] }
            return a < b
        }
    }

    /// Whether line end `a` has fewer lines than `b`, or as many and lies
    /// further from the middle of the map.
    private func isQuieter(_ a: Int, than b: Int) -> Bool {
        if network.callCounts[a] != network.callCounts[b] { return network.callCounts[a] < network.callCounts[b] }
        let middle = ScreenPoint(x: size.width / 2, y: size.height / 2)
        return Self.distance(places[a], middle) > Self.distance(places[b], middle) + 1e-6
    }

    /// Names the ends and interchanges, and puts a badge at each end of
    /// every line that is no ring. A name moves others out of its way where
    /// they have somewhere else to go; a badge, which has fewer places, moves
    /// names when it has no other.
    private mutating func placeHubNamesAndBadges() {
        var named: [NamedPlace] = [], waiting: [NamedPlace] = []
        for station in hubs() where !network.stations[station].name.isEmpty {
            let name = NamedPlace(station: station, places: namePlaces(station, isAbove: true, mayLead: true), choice: 0)
            // On a large map the quiet ends' names wait for the badges,
            // which belong right at the ends; not one the lines leave no
            // place but at the end of a longer leader.
            let waits = density.ranksHubs && network.callCounts[station] < 2 && name.places.contains { !$0.isFar }
            if waits || !seat(name, among: &named, depth: 1) { waiting.append(name) }
        }
        // Among many lines a large interchange keeps its room for its name:
        // a line has its badge right by its quieter end, the further out of
        // two alike, and one at the other only where there is room; with no
        // room by the quieter, one by the other does, before one far off.
        let isCrowded = network.lines.count > PostcardSchematic.crowdedLines
        var second: [(line: Int, station: Int, way: Int)] = []
        for (index, line) in network.lines.enumerated() where !line.isRing && !network.runs[index].isEmpty {
            let runs = network.runs[index]
            let first = runs[0], last = runs[runs.count - 1]
            let start = line.stops[0], end = line.stops[line.stops.count - 1]
            var ends = [(start, leaving(start, first.segment, isForward: first.isForward))]
            if end != start { ends.append((end, leaving(end, last.segment, isForward: !last.isForward))) }
            if isCrowded, ends.count == 2 {
                if isQuieter(end, than: start) { ends.swapAt(0, 1) }
                let quiet = ends[0], other = ends[1]
                let isOpen = network.callCounts[other.0] < 3
                if drawBadge(line.input, at: quiet.0, outward: (quiet.1 + 4) % 8, &named, &waiting, keepsNames: true, isNear: true) {
                    if isOpen { second.append((index, other.0, other.1)) }
                    continue
                }
                if isOpen && drawBadge(line.input, at: other.0, outward: (other.1 + 4) % 8, &named, &waiting, keepsNames: true, isNear: true) { continue }
                ends.removeLast()
            }
            for (station, way) in ends {
                if !drawBadge(line.input, at: station, outward: (way + 4) % 8, &named, &waiting, keepsNames: isCrowded, isNear: false) { violations += 1 }
            }
        }
        // The names moved, and those with no place before, once more, all
        // clear of the badges now.
        named = named.map(clearOfPlates)
        for name in waiting where !seat(clearOfPlates(name), among: &named, depth: 1) { unnamed.append(name.station) }
        var none: [NamedPlace] = []
        for (line, station, way) in second {
            _ = drawBadge(network.lines[line].input, at: station, outward: (way + 4) % 8, &named, &none, keepsNames: true, isNear: true)
        }
        for name in named { add(name.station, name.place) }
    }

    /// `name` with only the places clear of the badges, its own kept.
    private func clearOfPlates(_ name: NamedPlace) -> NamedPlace {
        var places: [NamePlace] = [], choice = 0
        for (index, place) in name.places.enumerated() where !plateZones.contains(where: place.meets) {
            if index == name.choice { choice = places.count }
            places.append(place)
        }
        return NamedPlace(station: name.station, places: places, choice: choice)
    }

    /// Draws a line's badge past its end, or in the nearest free place round
    /// it; failing that, where the fewest names must move: none of an
    /// interchange of three lines or more, or at the end of a long leader,
    /// where it `keepsNames`, and none at all where it `isNear`, which looks
    /// no further than right by the end. Whether there was any place for it.
    private mutating func drawBadge(
        _ line: PostcardSchematicInput.Line, at station: Int, outward: Int, _ named: inout [NamedPlace], _ waiting: inout [NamedPlace],
        keepsNames: Bool, isNear: Bool
    ) -> Bool {
        let (textWidth, height) = PostcardSchematic.plateSize(line.code, at: density.badgeSize)
        let width = max(textWidth, height)
        var found: SchematicZone?, fewest = Int.max
        // Straight on up to 5 points off, then round about ever further.
        var ways = [0.0, 2, 4].map { (gap: $0, turn: 0) }
        for ring in 0...(isNear ? 1 : 6) {
            for turn in [0, 1, 7, 2, 6, 3, 5, 4] { ways.append((2 * Double(ring), turn)) }
        }
        let taken = plateZones + dotZones + strokeZones
        /// Whether to look no further.
        func consider(_ center: ScreenPoint) -> Bool {
            let zone = SchematicZone(x: center.x, y: center.y, width: width, height: height, isSlanted: false)
            if !isInside(zone) || taken.contains(where: { $0.overlaps(zone) }) { return false }
            var met = 0
            for name in named where name.place.meets(zone) {
                if isNear || keepsNames && (network.callCounts[name.station] >= 3 || name.place.isFar) { return false }
                met += 1
            }
            if met < fewest { (found, fewest) = (zone, met) }
            return met == 0
        }
        for way in ways {
            if consider(beside(station, (outward + way.turn) % 8, gap: 1 + way.gap, width: width, height: height)) { break }
        }
        if found == nil && !isNear {
            // Many lines end here: between their strokes, further out.
            search: for ring in 1...10 {
                for y in -ring...ring {
                    for x in -ring...ring where max(abs(x), abs(y)) == ring {
                        if consider(ScreenPoint(x: places[station].x + 4 * Double(x), y: places[station].y + 4 * Double(y))) { break search }
                    }
                }
            }
        }
        guard let zone = found else { return false }
        waiting += named.filter { $0.place.meets(zone) }
        named.removeAll { $0.place.meets(zone) }
        plateZones.append(zone)
        badges.append(PostcardSchematic.Badge(
            line: line.id, station: network.stations[station].id, code: line.code, rgb: line.rgb,
            wantsDarkText: LineBadge.wantsDarkMark(on: line.rgb),
            frame: PostcardLayout.Frame(x: zone.minX, y: zone.minY, width: width, height: height)
        ))
        return true
    }

    private func leaving(_ key: Int, _ segment: Int, isForward: Bool) -> Int {
        let legs = directions[segment]
        return isForward ? legs[0] : (legs[legs.count - 1] + 4) % 8
    }

    /// The middle of an upright plate that stands `gap` off a station's mark
    /// in a direction: its near side, or on a slant its near corner.
    private func beside(_ station: Int, _ direction: Int, gap: Double, width: Double, height: Double) -> ScreenPoint {
        let away = reach(of: station, direction) + gap
        return ScreenPoint(
            x: places[station].x + Octilinear.unitX[direction] * away + Double(Octilinear.dx[direction]) * width / 2,
            y: places[station].y + Octilinear.unitY[direction] * away + Double(Octilinear.dy[direction]) * height / 2
        )
    }

    /// Names the other key stations, then the rest: every other one first,
    /// so that where room is short they stay even.
    private mutating func nameOthers() {
        var order: [(station: Int, isAbove: Bool)] = []
        for station in network.stations.indices where network.isKey[station] { order.append((station, true)) }
        for turn in density.names == .all ? [0, 1] : density.names == .alternate ? [0] : [] {
            for segment in network.segments where segment.stations.count > 2 {
                for position in 1..<(segment.stations.count - 1) where position % 2 == turn { order.append((segment.stations[position], turn == 0)) }
            }
        }
        for (station, isAbove) in order where !network.stations[station].name.isEmpty {
            if network.isTerminus[station] || network.callCounts[station] > 1 { continue }
            if let place = namePlaces(station, isAbove: isAbove, mayLead: false).first { add(station, place) }
        }
    }

    /// Where a name could stand, clear of the lines, dots and badges.
    private final class NamePlace {
        let center: ScreenPoint
        let width: Double
        let height: Double
        let isSlanted: Bool
        let leader: [ScreenPoint]?
        let isFar: Bool
        let zone: SchematicZone
        let leaderZone: SchematicZone?

        init(_ center: ScreenPoint, _ width: Double, _ height: Double, isSlanted: Bool, leader: [ScreenPoint]? = nil, isFar: Bool = false) {
            self.center = center
            self.width = width
            self.height = height
            self.isSlanted = isSlanted
            self.leader = leader
            self.isFar = isFar
            zone = SchematicZone(x: center.x, y: center.y, width: width, height: height, isSlanted: isSlanted)
            leaderZone = leader.map { SchematicZone(from: $0[0], to: $0[1], pad: 0.5) }
        }

        func meets(_ other: SchematicZone) -> Bool {
            zone.overlaps(other) || (leaderZone?.overlaps(other) ?? false)
        }

        func meets(_ other: NamePlace) -> Bool {
            meets(other.zone) || (other.leaderZone.map { meets($0) } ?? false)
        }
    }

    /// A name given one of its places.
    private struct NamedPlace {
        let station: Int
        let places: [NamePlace]
        var choice: Int

        var place: NamePlace { places[choice] }
    }

    /// Gives a name the first of its places no other name is in; when there
    /// is none, the first whose names can all move elsewhere.
    private func seat(_ name: NamedPlace, among named: inout [NamedPlace], depth: Int) -> Bool {
        var name = name
        for choice in name.places.indices where !named.contains(where: { $0.place.meets(name.places[choice]) }) {
            name.choice = choice
            named.append(name)
            return true
        }
        if depth == 0 { return false }
        for choice in name.places.indices {
            name.choice = choice
            var rest: [NamedPlace] = [], moved: [NamedPlace] = []
            for other in named { if other.place.meets(name.place) { moved.append(other) } else { rest.append(other) } }
            if moved.count > 2 { continue }
            rest.append(name)
            var isSeated = true
            for other in moved {
                // Its new place keeps off the one just taken.
                let left = other.places.filter { !$0.meets(name.place) }
                if !seat(NamedPlace(station: other.station, places: left, choice: 0), among: &rest, depth: depth - 1) {
                    isSeated = false
                    break
                }
            }
            if isSeated {
                named = rest
                return true
            }
        }
        return false
    }

    private mutating func add(_ station: Int, _ place: NamePlace) {
        plateZones.append(place.zone)
        if let leaderZone = place.leaderZone { plateZones.append(leaderZone) }
        labels.append(PostcardSchematic.Label(
            station: network.stations[station].id, name: network.stations[station].name,
            frame: PostcardLayout.Frame(x: place.center.x - place.width / 2, y: place.center.y - place.height / 2, width: place.width, height: place.height),
            angle: place.isSlanted ? 45 : 0, leader: place.leader,
            isHub: density.ranksHubs && (network.isTerminus[station] || network.callCounts[station] > 1)
        ))
    }

    /// The places a station's name could have, the best first: beside it,
    /// over and under a level line by turns and to the sides of any other;
    /// then, for a name that may, at the end of a short leader.
    private func namePlaces(_ station: Int, isAbove: Bool, mayLead: Bool) -> [NamePlace] {
        let leaderLimit = density.leadsOverLines ? PostcardSchematic.farLeaderLimit : density.leaderLimit
        let (width, height) = PostcardSchematic.plateSize(network.stations[station].name, at: density.labelSize)
        // Only what is near enough to be in the way.
        let far = reaches[station] + density.hubDotRadius + 2 * leaderLimit + width
        let around = SchematicZone(from: places[station], to: places[station], pad: far)
        let lines = strokeZones.filter { $0.overlaps(around) }, plates = plateZones.filter { $0.overlaps(around) }
        let marks = dotZones.indices.filter { dotZones[$0].overlaps(around) }
        func isFree(_ zone: SchematicZone) -> Bool {
            isInside(zone) && !lines.contains { $0.overlaps(zone) } && !plates.contains { $0.overlaps(zone) }
                && !marks.contains { dotZones[$0].overlaps(zone) }
        }
        var found: [NamePlace] = []
        func consider(_ center: ScreenPoint, isSlanted: Bool) {
            if !found.isEmpty && !mayLead { return }
            let place = NamePlace(center, width, height, isSlanted: isSlanted)
            guard isFree(place.zone) else { return }
            // Never nearer another station than its own.
            let own = Self.distance(places[station], toPlate: center, width, height, isSlanted: isSlanted)
            for other in marks where other != station {
                if Self.distance(places[other], toPlate: center, width, height, isSlanted: isSlanted) < own { return }
            }
            found.append(place)
        }
        let slides = [0, 0.25, -0.25, 0.45, -0.45]
        let up = [2, 1, 3], down = [6, 7, 5]
        let ways = self.ways[station] % 4 == 0 ? (isAbove ? up + down : down + up) + [0, 4] : (isAbove ? [0, 4] : [4, 0]) + [1, 7, 3, 5, 2, 6]
        for gap in [0.6, 2.4, 4.2] {
            for direction in ways {
                let center = beside(station, direction, gap: gap, width: width, height: height)
                for slide in direction % 2 == 0 ? slides : [0] {
                    let isUpright = direction % 4 == 2
                    consider(
                        ScreenPoint(x: center.x + (isUpright ? slide * width : 0), y: center.y + (isUpright ? 0 : slide * height)),
                        isSlanted: false
                    )
                }
            }
            for direction in density.slants ? (isAbove ? [1, 5] : [5, 1]) : [] {
                let away = reach(of: station, direction) + gap + width / 2
                consider(
                    ScreenPoint(
                        x: places[station].x + Octilinear.unitX[direction] * away, y: places[station].y + Octilinear.unitY[direction] * away
                    ),
                    isSlanted: true
                )
            }
        }
        if !mayLead { return found }
        // The short leaders first, those over lines after the others.
        var leads = stride(from: 4, through: density.leaderLimit, by: 2).map { (overLines: false, length: $0) }
        if density.leadsOverLines {
            leads += leads.map { (true, $0.length) }
            for length in stride(from: density.leaderLimit + 2, through: leaderLimit, by: 2) { leads += [(false, length), (true, length)] }
        }
        for (overLines, length) in leads {
            for direction in [1, 7, 3, 5, 0, 4, 2, 6] {
                let edge = reach(of: station, direction)
                let start = ScreenPoint(
                    x: places[station].x + Octilinear.unitX[direction] * edge, y: places[station].y + Octilinear.unitY[direction] * edge
                )
                let tip = ScreenPoint(x: start.x + Octilinear.unitX[direction] * length, y: start.y + Octilinear.unitY[direction] * length)
                let line = SchematicZone(from: start, to: tip, pad: 0.5)
                if !isInside(line) || lines.contains(where: { $0.overlaps(line) }) != overLines || plates.contains(where: { $0.overlaps(line) }) { continue }
                if marks.contains(where: { $0 != station && dotZones[$0].overlaps(line) }) { continue }
                // The plate takes the leader's tip at a corner or on a side.
                for hold in [direction, (direction + 1) % 8, (direction + 7) % 8] {
                    for slide in hold % 2 == 0 ? slides : [0] {
                        let isUpright = hold % 4 == 2
                        let center = ScreenPoint(
                            x: tip.x + Double(Octilinear.dx[hold]) * width / 2 + (isUpright ? slide * width : 0),
                            y: tip.y + Double(Octilinear.dy[hold]) * height / 2 + (isUpright ? 0 : slide * height)
                        )
                        let place = NamePlace(center, width, height, isSlanted: false, leader: [start, tip], isFar: length > density.leaderLimit)
                        if isFree(place.zone) { found.append(place) }
                    }
                }
                if density.slants, direction == 1 || direction == 5 {
                    let center = ScreenPoint(x: tip.x + Octilinear.unitX[direction] * width / 2, y: tip.y + Octilinear.unitY[direction] * width / 2)
                    let place = NamePlace(center, width, height, isSlanted: true, leader: [start, tip], isFar: length > density.leaderLimit)
                    if isFree(place.zone) { found.append(place) }
                }
            }
        }
        return found
    }

    /// How far a plate about `center` is from `point`, 0 inside it.
    static func distance(_ point: ScreenPoint, toPlate center: ScreenPoint, _ width: Double, _ height: Double, isSlanted: Bool) -> Double {
        var x = point.x - center.x, y = point.y - center.y
        if isSlanted { (x, y) = ((x - y) * Octilinear.half, (x + y) * Octilinear.half) }
        x = max(abs(x) - width / 2, 0)
        y = max(abs(y) - height / 2, 0)
        return (x * x + y * y).squareRoot()
    }

    private mutating func measureBounds() {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for zone in strokeZones + dotZones + plateZones {
            minX = min(minX, zone.minX)
            minY = min(minY, zone.minY)
            maxX = max(maxX, zone.maxX)
            maxY = max(maxY, zone.maxY)
        }
        bounds = PostcardLayout.Frame(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
