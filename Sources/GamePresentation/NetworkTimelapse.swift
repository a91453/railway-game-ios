import Foundation
import GameCore

// The network's timelapse (decision 1886): how the player's network grew,
// from the first line to a whole country's, as frames a film of about ten
// seconds plays. Worked out here, so Linux tests can check it; the app only
// draws it.
//
// - ``TimelapseCapturePolicy``: when a frame is taken (every ten game days,
//   and at once on a milestone) and how many are kept.
// - ``TimelapseFrame``: what one frame holds.
// - ``NetworkTimelapse``: the record, read from the world only. Encoded, a
//   line's shape is written once and a frame says only what changed.
// - ``TimelapsePlayback``: the film: what to draw at a progress of 0 to 1.
// - ``TimelapseSidecarStore``: the record's own file beside the save. It is
//   no part of `SavedGame`, and one that cannot be read is an empty record.

// MARK: - When a frame is taken

/// Why a frame was taken at once, or what happened by it.
public enum TimelapseMilestone: Hashable, Sendable {
    /// A line of the player's own sent out its first train.
    case opened(LineID)
    /// A real line was bought.
    case bought(LineID)
    /// This many passengers carried in all, a power of ten from
    /// ``leastRiders``.
    case riders(Int64)

    public static let leastRiders: Int64 = 10_000

    /// The largest count of riders worth a milestone that `total` has
    /// reached, or `nil` below the first.
    static func riders(reachedBy total: Int64) -> Int64? {
        guard total >= leastRiders else { return nil }
        var step = leastRiders
        while step <= total / 10 { step *= 10 }
        return step
    }
}

/// When a frame is taken, and how many are kept.
public struct TimelapseCapturePolicy: Hashable, Sendable {
    /// The game days from one frame to the next when nothing special
    /// happens: at least 1.
    public let interval: Int64
    /// The most frames kept: at least 2.
    public let maximumFrames: Int

    public static let standard = TimelapseCapturePolicy()

    public init(interval: Int64 = 10, maximumFrames: Int = 120) {
        self.interval = max(1, interval)
        self.maximumFrames = max(2, maximumFrames)
    }

    /// `frames`, oldest first, with as many left out as are beyond
    /// ``maximumFrames``: each time the one whose neighbours stand closest
    /// together, so those kept stay evenly spread however long the game is.
    /// The first and the last are always kept, and a milestone's while
    /// there is any other to leave out; what a milestone's frame left out
    /// marked passes to the next frame.
    func thinned(_ frames: [TimelapseFrame]) -> [TimelapseFrame] {
        var frames = frames
        while frames.count > maximumFrames {
            let inner = 1..<(frames.count - 1)
            let plain = inner.filter { frames[$0].milestones.isEmpty }
            let candidates = plain.isEmpty ? Array(inner) : plain
            guard let index = candidates.min(by: {
                frames[$0 + 1].day - frames[$0 - 1].day < frames[$1 + 1].day - frames[$1 - 1].day
            }) else { break }
            let dropped = frames.remove(at: index)
            if !dropped.milestones.isEmpty {
                frames[index].milestones = dropped.milestones + frames[index].milestones
            }
        }
        return frames
    }
}

// MARK: - A frame

/// A line as a frame draws it.
public struct TimelapseLine: Hashable, Sendable {
    public let id: LineID
    /// The colour the player chose, or `nil` for the app's own pick
    /// (``ServiceLine/color``).
    public let color: LineColor?
    /// Where it runs, simplified (``TimelapseGeometry``): one polyline, or
    /// one more for each branch. In world units, on whole metres.
    public let paths: [[PlanPoint]]

    public init(id: LineID, color: LineColor?, paths: [[PlanPoint]]) {
        self.id = id
        self.color = color
        self.paths = paths.map(TimelapseGeometry.snapped).filter { $0.count > 1 }
    }
}

/// The network on one game day.
public struct TimelapseFrame: Hashable, Sendable {
    /// The game day it was taken on.
    public let day: Int64
    /// The company's stations, as the postcard counts them.
    public let stations: Int
    /// The passengers of the day before.
    public let dailyRiders: Int64
    /// The passengers of every day before this one, as far back as the
    /// accounts went when the record began.
    public let totalRiders: Int64
    /// The lines running by then, by ascending ID.
    public let lines: [TimelapseLine]
    public fileprivate(set) var milestones: [TimelapseMilestone]

    public init(
        day: Int64, stations: Int, dailyRiders: Int64, totalRiders: Int64, lines: [TimelapseLine], milestones: [TimelapseMilestone] = []
    ) {
        self.day = day
        self.stations = stations
        self.dailyRiders = dailyRiders
        self.totalRiders = totalRiders
        self.lines = lines
        self.milestones = milestones
    }

    public var date: GameDate { GameDate(day: day) }
}

// MARK: - The record

/// The frames taken of one game, oldest first.
public struct NetworkTimelapse: Hashable, Sendable {
    public private(set) var frames: [TimelapseFrame]

    public init() {
        frames = []
    }

    /// `frames` in the order of their days; of two of one day the later.
    init(frames: [TimelapseFrame]) {
        self.frames = frames.reduce(into: []) { kept, frame in
            while let last = kept.last, last.day >= frame.day { kept.removeLast() }
            kept.append(frame)
        }
    }

    /// The most riders a count holds, far beyond any game's: what keeps a
    /// sum and the numbers played between two frames in range.
    static let mostRiders: Int64 = 1 << 50

    /// Takes a frame of `world` if one is due, and returns whether it did.
    /// To be asked once a game day or oftener: nothing is worked out until
    /// a frame is due. Reads `world` only.
    ///
    /// Due are the first frame, one ``TimelapseCapturePolicy/interval``
    /// after the last, and one at once when a line opens, a real line is
    /// bought or the riders reach a milestone. A second frame of one day
    /// takes the first one's place. When `world` is earlier than the record
    /// (an older save was read back), the frames after its day are dropped.
    ///
    /// `lines` is the map of this same `world`'s lines if the caller has
    /// it; worked out here when `nil`, which on a large network is too
    /// slow for the main actor.
    @discardableResult
    public mutating func capture(
        _ world: GameWorld, lines: LineMap? = nil, policy: TimelapseCapturePolicy = .standard
    ) -> Bool {
        let today = GameDate.floorDivide(world.clock.now.seconds, GameTime.secondsPerDay)
        while let last = frames.last, last.day > today { frames.removeLast() }
        // At midnight itself the day's last hour is not in the accounts yet.
        if world.accounts.mode == .management, let settled = world.accounts.openedAt, settled.seconds < today * GameTime.secondsPerDay {
            return false
        }

        // Today's frame, if there is one, is taken again as if for the first
        // time, so what was built and taken back today leaves nothing in it.
        let taken = frames.last.flatMap { $0.day == today ? $0 : nil }
        let last = frames.dropLast(taken == nil ? 0 : 1).last ?? taken
        let total = Self.totalRiders(of: world, on: today, after: last)
        let known = Set(last?.lines.map(\.id) ?? [])
        let bought = Set(world.acquisitions.compactMap(\.line))
        let running = world.lines.filter { known.contains($0.id) || bought.contains($0.id) || $0.hasRun }
        var milestones: [TimelapseMilestone] = []
        if let last {
            milestones = running.filter { !known.contains($0.id) }.map { bought.contains($0.id) ? .bought($0.id) : .opened($0.id) }
            if let reached = TimelapseMilestone.riders(reachedBy: total), reached > last.totalRiders { milestones.append(.riders(reached)) }
            if let taken {
                // Marks from before today, handed on by a frame left out.
                milestones = taken.milestones.filter { mark in
                    switch mark {
                    case .opened(let line), .bought(let line): known.contains(line) && world.line(id: line) != nil
                    case .riders(let count): count <= last.totalRiders
                    }
                } + milestones
                guard milestones != taken.milestones || running.map(\.id) != taken.lines.map(\.id) else { return false }
                frames.removeLast()
            } else {
                guard !milestones.isEmpty || today - last.day >= policy.interval else { return false }
            }
        }

        let shapes = TimelapseGeometry.paths(of: lines ?? LineMap(world: world), in: world)
        let before = Dictionary(uniqueKeysWithValues: (last?.lines ?? []).map { ($0.id, $0.paths) })
        frames.append(TimelapseFrame(
            day: today, stations: world.stations.count,
            dailyRiders: Self.riders(of: world, from: today - 1, until: today), totalRiders: total,
            lines: running.map { line in
                // A line that cannot be driven just now keeps its shape.
                TimelapseLine(id: line.id, color: line.color, paths: shapes[line.id] ?? before[line.id] ?? [])
            },
            milestones: milestones
        ))
        frames = policy.thinned(frames)
        return true
    }

    /// The riders of the days `from` up to but not including `until`.
    private static func riders(of world: GameWorld, from: Int64, until: Int64) -> Int64 {
        // The latest days last: only those asked for are looked at.
        world.accounts.days.reversed().lazy.drop { $0.day >= until }.prefix { $0.day >= from }
            .reduce(0) { min($0 + min($1.fareTrips, mostRiders), mostRiders) }
    }

    /// Every rider before `today`: the last frame's and those of the days
    /// since; for the first frame, those of every day the accounts keep.
    private static func totalRiders(of world: GameWorld, on today: Int64, after last: TimelapseFrame?) -> Int64 {
        min((last?.totalRiders ?? 0) + riders(of: world, from: last?.day ?? .min, until: today), mostRiders)
    }
}

extension ServiceLine {
    /// Whether the line has ever sent a train out.
    fileprivate var hasRun: Bool {
        lastDispatch != nil || outerLastDispatch != nil || endLastDispatch != nil
            || patterns.contains { $0.lastDispatch != nil } || runDays.contains { $0 != nil }
    }
}

// MARK: - Codable

/// A frame alone, whole: each line with its shape. A record is written
/// smaller, below.
extension TimelapseFrame: Codable {
    private enum CodingKeys: String, CodingKey {
        case day, stations, dailyRiders, totalRiders, lines, milestones
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        day = try container.decode(Int64.self, forKey: .day)
        stations = try container.decode(Int.self, forKey: .stations)
        dailyRiders = try container.decode(Int64.self, forKey: .dailyRiders)
        totalRiders = try container.decode(Int64.self, forKey: .totalRiders)
        lines = try container.decode([TimelapseLine].self, forKey: .lines)
        milestones = try container.decode([TimelapseMilestone].self, forKey: .milestones)
        try validate(decoder)
    }

    /// Refuses numbers no frame has, which playing would trip over.
    fileprivate func validate(_ decoder: any Decoder) throws {
        let counts = 0...NetworkTimelapse.mostRiders
        guard counts.contains(day), counts.contains(Int64(stations)), counts.contains(dailyRiders), counts.contains(totalRiders),
              zip(lines, lines.dropFirst()).allSatisfy({ $0.id < $1.id })
        else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "A timelapse frame is out of range."))
        }
    }
}

extension TimelapseLine: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, color, paths
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(LineID.self, forKey: .id)
        color = try container.decodeIfPresent(LineColor.self, forKey: .color)
        paths = try container.decode(PackedPaths.self, forKey: .paths).paths
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(color, forKey: .color)
        try container.encode(PackedPaths(paths: paths), forKey: .paths)
    }
}

/// `"o3"`, `"b4"`, `"r100000"`: line 3 opened, line 4 bought, 100,000
/// riders.
extension TimelapseMilestone: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let kind = text.first, let number = Int64(text.dropFirst()), number >= 0 else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a timelapse milestone.")
        }
        switch kind {
        case "o": self = .opened(LineID(rawValue: Int(number)))
        case "b": self = .bought(LineID(rawValue: Int(number)))
        case "r": self = .riders(number)
        default: throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a timelapse milestone.")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .opened(let line): try container.encode("o\(line.rawValue)")
        case .bought(let line): try container.encode("b\(line.rawValue)")
        case .riders(let count): try container.encode("r\(count)")
        }
    }
}

/// Polylines as plain numbers: each its first point and then the steps from
/// point to point, x and y in turn, in metres.
private struct PackedPaths: Codable, Hashable {
    let paths: [[PlanPoint]]

    init(paths: [[PlanPoint]]) {
        self.paths = paths
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        paths = try container.decode([[Int64]].self).map { numbers in
            guard numbers.count >= 4, numbers.count.isMultiple(of: 2) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "A timelapse path needs two points or more.")
            }
            let most = WorldCoordinate.limit / WorldCoordinate.unitsPerMetre
            var x: Int64 = 0, y: Int64 = 0
            return try stride(from: 0, to: numbers.count, by: 2).map { index in
                let (nextX, overX) = x.addingReportingOverflow(numbers[index])
                let (nextY, overY) = y.addingReportingOverflow(numbers[index + 1])
                guard !overX, !overY, (-most...most).contains(nextX), (-most...most).contains(nextY) else {
                    throw DecodingError.dataCorruptedError(in: container, debugDescription: "A timelapse path leaves the world.")
                }
                (x, y) = (nextX, nextY)
                return PlanPoint(x: x * WorldCoordinate.unitsPerMetre, y: y * WorldCoordinate.unitsPerMetre)
            }
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(paths.map { path in
            var x: Int64 = 0, y: Int64 = 0
            return path.flatMap { point in
                let next = (x: point.x / WorldCoordinate.unitsPerMetre, y: point.y / WorldCoordinate.unitsPerMetre)
                defer { (x, y) = next }
                return [next.x - x, next.y - y]
            }
        })
    }
}

/// The record as it is written: every shape once, and of each frame only
/// the lines that are new, moved or recoloured since the one before, and
/// the ones gone.
extension NetworkTimelapse: Codable {
    static let version = 1

    enum CodingKeys: String, CodingKey {
        case version, shapes, frames
    }

    private struct PackedLine: Codable {
        /// The line, its colour, and where its shape is in `shapes`.
        let i: Int
        let c: LineColor?
        let p: Int
    }

    private struct PackedFrame: Codable {
        /// The day, the stations, the day's riders and all riders.
        let d: Int64
        let s: Int
        let r: Int64
        let t: Int64
        /// The milestones, the lines changed and the lines gone.
        let m: [TimelapseMilestone]?
        let l: [PackedLine]?
        let x: [Int]?
    }

    public func encode(to encoder: any Encoder) throws {
        var shapes: [PackedPaths] = []
        var places: [PackedPaths: Int] = [:]
        var before: [LineID: TimelapseLine] = [:]
        let packed = frames.map { frame in
            var changed: [PackedLine] = []
            for line in frame.lines where before[line.id] != line {
                let shape = PackedPaths(paths: line.paths)
                let place = places[shape] ?? shapes.count
                if place == shapes.count {
                    places[shape] = place
                    shapes.append(shape)
                }
                changed.append(PackedLine(i: line.id.rawValue, c: line.color, p: place))
            }
            let now = Dictionary(uniqueKeysWithValues: frame.lines.map { ($0.id, $0) })
            let gone = before.keys.filter { now[$0] == nil }.sorted().map(\.rawValue)
            before = now
            return PackedFrame(
                d: frame.day, s: frame.stations, r: frame.dailyRiders, t: frame.totalRiders,
                m: frame.milestones.isEmpty ? nil : frame.milestones, l: changed.isEmpty ? nil : changed, x: gone.isEmpty ? nil : gone
            )
        }
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.version, forKey: .version)
        try container.encode(shapes, forKey: .shapes)
        try container.encode(packed, forKey: .frames)
    }

    /// Reads a record; one of a later version, or that does not hold
    /// together, is refused rather than trusted.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(Int.self, forKey: .version) <= Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: container, debugDescription: "A later version of the timelapse.")
        }
        let shapes = try container.decode([PackedPaths].self, forKey: .shapes)
        var lines: [LineID: TimelapseLine] = [:]
        var frames: [TimelapseFrame] = []
        for packed in try container.decode([PackedFrame].self, forKey: .frames) {
            for id in packed.x ?? [] { lines[LineID(rawValue: id)] = nil }
            for line in packed.l ?? [] {
                guard shapes.indices.contains(line.p) else {
                    throw DecodingError.dataCorruptedError(forKey: .frames, in: container, debugDescription: "A timelapse line has no shape.")
                }
                let id = LineID(rawValue: line.i)
                lines[id] = TimelapseLine(id: id, color: line.c, packed: shapes[line.p].paths)
            }
            let frame = TimelapseFrame(
                day: packed.d, stations: packed.s, dailyRiders: packed.r, totalRiders: packed.t,
                lines: lines.values.sorted { $0.id < $1.id }, milestones: packed.m ?? []
            )
            try frame.validate(decoder)
            guard frames.last.map({ $0.day < frame.day }) ?? true else {
                throw DecodingError.dataCorruptedError(forKey: .frames, in: container, debugDescription: "The timelapse is out of order.")
            }
            frames.append(frame)
        }
        self.frames = frames
    }
}

extension TimelapseLine {
    /// With paths already on whole metres, so every frame shares the one
    /// copy read.
    fileprivate init(id: LineID, color: LineColor?, packed paths: [[PlanPoint]]) {
        self.id = id
        self.color = color
        self.paths = paths
    }
}

// MARK: - Shapes

/// The lines' shapes, simplified for a picture of the whole network.
enum TimelapseGeometry {
    /// How far a simplified path may stray: a thousandth of the line's own
    /// longer side, about a pixel when the line fills the picture, and
    /// never under 4 m. By the line's size, not the network's, so building
    /// one line never changes another's shape.
    static let detail = 1_024.0
    static let leastTolerance = 4.0 * Double(WorldCoordinate.unitsPerMetre)
    /// How far apart the two tracks of one line may lie and still be drawn
    /// as one, round a wide station too: 40 m.
    static let trackSpread = 40.0 * Double(WorldCoordinate.unitsPerMetre)

    static func tolerance(of paths: [[PlanPoint]]) -> Double {
        let points = paths.joined()
        guard let west = points.map(\.x).min(), let east = points.map(\.x).max(),
              let north = points.map(\.y).min(), let south = points.map(\.y).max()
        else { return leastTolerance }
        return max(Double(max(east - west, south - north)) / detail, leastTolerance)
    }

    /// `path` on whole metres, without points that repeat the one before.
    static func snapped(_ path: [PlanPoint]) -> [PlanPoint] {
        func metre(_ value: Int64) -> Int64 {
            GameDate.floorDivide(value + WorldCoordinate.unitsPerMetre / 2, WorldCoordinate.unitsPerMetre) * WorldCoordinate.unitsPerMetre
        }
        return path.reduce(into: []) { result, point in
            let point = PlanPoint(x: metre(point.x), y: metre(point.y))
            if result.last != point { result.append(point) }
        }
    }

    /// `path` without the points it passes within `tolerance` of anyway
    /// (``PolylineDetail``).
    static func simplified(_ path: [PlanPoint], tolerance: Double) -> [PlanPoint] {
        let significance = PolylineDetail(path.map { WorldCoordinate(x: $0.x, y: $0.y) }).significance
        return zip(path, significance).filter { $0.1 > tolerance }.map(\.0)
    }

    /// Every line of `lines` with track to draw, by ID: its stretches of
    /// track joined end to end, the longest first, and of each further one
    /// only what lies away from those before it. So a double track is one
    /// path, a passing loop none of its own, and a branch is a path from
    /// where it leaves.
    static func paths(of lines: LineMap, in world: GameWorld) -> [LineID: [[PlanPoint]]] {
        // Stretches come by edge, then line, then start; one line's that go
        // on along an edge are one piece.
        var runs: [LineID: [(edge: TrackEdgeID, start: Int64, end: Int64)]] = [:]
        for stretch in lines.stretches {
            var own = runs[stretch.line] ?? []
            if let last = own.last, last.edge == stretch.edge, last.end == stretch.start {
                own[own.count - 1].end = stretch.end
            } else {
                own.append((stretch.edge, stretch.start, stretch.end))
            }
            runs[stretch.line] = own
        }
        var geometries: [TrackEdgeID: (shape: TrackGeometry, detail: PolylineDetail)] = [:]
        return runs.compactMapValues { runs in
            let pieces = runs.compactMap { run -> [PlanPoint]? in
                if geometries[run.edge] == nil, let shape = world.trackGeometry(of: run.edge) {
                    geometries[run.edge] = (shape, PolylineDetail(shape.points))
                }
                guard let (shape, detail) = geometries[run.edge], run.start < min(run.end, shape.length) else { return nil }
                let points = shape.points(from: run.start, to: min(run.end, shape.length), detail: detail, tolerance: leastTolerance)
                return points.count > 1 ? points.map(\.plan) : nil
            }
            let chains = joined(pieces)
            let tolerance = tolerance(of: chains)
            let near = 2 * tolerance + trackSpread
            var kept: [[PlanPoint]] = []
            // The longest first; of two as long, the one met first.
            let order = chains.map(length).enumerated().sorted { ($1.element, $0.offset) < ($0.element, $1.offset) }
            for (index, _) in order {
                let chain = simplified(chains[index], tolerance: tolerance)
                kept += kept.isEmpty ? [chain] : parts(of: chain, beyond: near, from: kept).filter { length($0) > near }
            }
            return kept.isEmpty ? nil : kept
        }
    }

    static func length(_ path: [PlanPoint]) -> Double {
        zip(path, path.dropFirst()).reduce(0) { $0 + hypot(Double($1.1.x - $1.0.x), Double($1.1.y - $1.0.y)) }
    }

    /// `pieces` joined where their ends meet, each used once: from an end
    /// nothing else meets, on along the straightest piece at each switch,
    /// never turning back.
    static func joined(_ pieces: [[PlanPoint]]) -> [[PlanPoint]] {
        var ends: [PlanPoint: [Int]] = [:]
        for (index, piece) in pieces.enumerated() {
            ends[piece[0], default: []].append(index)
            ends[piece[piece.count - 1], default: []].append(index)
        }
        var used = [Bool](repeating: false, count: pieces.count)
        var chains: [[PlanPoint]] = []
        func walk(from start: [PlanPoint]) {
            var chain = start
            while true {
                let from = chain[chain.count - 2], at = chain[chain.count - 1]
                let ahead = unit(from, at)
                var best: (index: Int, piece: [PlanPoint], straightness: Double)?
                for index in ends[at] ?? [] where !used[index] {
                    let piece = pieces[index][0] == at ? pieces[index] : pieces[index].reversed()
                    let on = unit(piece[0], piece[1])
                    let straightness = ahead.x * on.x + ahead.y * on.y
                    if straightness > max(0, best?.straightness ?? 0) { best = (index, piece, straightness) }
                }
                guard let best else { break }
                used[best.index] = true
                chain += best.piece.dropFirst()
            }
            chains.append(chain)
        }
        for (index, piece) in pieces.enumerated() where !used[index] {
            let startsFree = ends[piece[0]]?.count == 1, endsFree = ends[piece[piece.count - 1]]?.count == 1
            guard startsFree || endsFree else { continue }
            used[index] = true
            walk(from: startsFree ? piece : piece.reversed())
        }
        // Rings, and what is left between switches.
        for (index, piece) in pieces.enumerated() where !used[index] {
            used[index] = true
            walk(from: piece)
        }
        return chains
    }

    private static func unit(_ a: PlanPoint, _ b: PlanPoint) -> (x: Double, y: Double) {
        let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
        let length = max(hypot(dx, dy), 1)
        return (dx / length, dy / length)
    }

    /// The parts of `path` farther than `distance` from every one of
    /// `others`, looked at every half `distance` along it.
    static func parts(of path: [PlanPoint], beyond distance: Double, from others: [[PlanPoint]]) -> [[PlanPoint]] {
        let segments = others.flatMap { zip($0, $0.dropFirst()) }
        func isBeyond(_ x: Double, _ y: Double) -> Bool {
            !segments.contains { a, b in
                let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
                let px = x - Double(a.x), py = y - Double(a.y)
                let squared = dx * dx + dy * dy
                let t = squared > 0 ? min(max((px * dx + py * dy) / squared, 0), 1) : 0
                let ex = px - t * dx, ey = py - t * dy
                return ex * ex + ey * ey <= distance * distance
            }
        }
        var parts: [[PlanPoint]] = []
        var open: [PlanPoint] = []
        for (a, b) in zip(path, path.dropFirst()) {
            let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
            let steps = max(1, Int((2 * hypot(dx, dy) / distance).rounded(.up)))
            func point(_ step: Double) -> (x: Double, y: Double) {
                (Double(a.x) + dx * step / Double(steps), Double(a.y) + dy * step / Double(steps))
            }
            func whole(_ step: Int) -> PlanPoint {
                let at = point(Double(step))
                return step == steps ? b : PlanPoint(x: Int64(at.x.rounded()), y: Int64(at.y.rounded()))
            }
            for step in 0..<steps {
                let middle = point(Double(step) + 0.5)
                if isBeyond(middle.x, middle.y) {
                    if open.isEmpty { open = [whole(step)] }
                } else if !open.isEmpty {
                    if step > 0 { open.append(whole(step)) }
                    parts.append(open)
                    open = []
                }
            }
            if !open.isEmpty { open.append(b) }
        }
        if !open.isEmpty { parts.append(open) }
        return parts
    }

    /// What of `line` was not there in `earlier`, the same line before: all
    /// of it when `earlier` is `nil`.
    static func built(_ line: TimelapseLine, since earlier: TimelapseLine?) -> TimelapseLine? {
        guard let earlier else { return line.paths.isEmpty ? nil : line }
        guard line.paths != earlier.paths else { return nil }
        // Each may stray by its own tolerance, and either may be drawn
        // along the other track.
        let near = tolerance(of: line.paths) + tolerance(of: earlier.paths) + trackSpread
        let paths = line.paths.flatMap { parts(of: $0, beyond: near, from: earlier.paths) }
        return paths.isEmpty ? nil : TimelapseLine(id: line.id, color: line.color, paths: paths)
    }
}

// MARK: - Playing it

/// The film of a record: the first network held a moment, then frame after
/// frame, a milestone's slower than the rest, and the last held at the end.
/// ``duration`` is about ten seconds, less for a record of a few frames.
public struct TimelapsePlayback: Sendable {
    /// What to draw and say at one moment.
    public struct Moment: Hashable, Sendable {
        /// The frame drawn whole.
        public let frame: TimelapseFrame
        /// What the next frame adds: new lines whole, and of the others the
        /// parts newly built. Empty at the end.
        public let arriving: [TimelapseLine]
        /// The next frame's milestones, the ones being played.
        public let milestones: [TimelapseMilestone]
        /// How far ``arriving`` has faded in, 0 to 1.
        public let reveal: Double
        /// How bright ``arriving`` is lit: 0 as it comes and once it is
        /// there, 1 half way.
        public let glow: Double
        /// The figures, running from this frame's to the next one's.
        public let day: Int64
        public let stations: Int
        public let dailyRiders: Int64
        public let totalRiders: Int64

        public var date: GameDate { GameDate(day: day) }
    }

    /// How long the film is, unless it has few frames.
    public static let standardDuration = 10.0
    /// How long the first network and the last are held, in seconds.
    static let openingHold = 0.5
    static let closingHold = 1.5
    /// How much longer a step to a milestone's frame takes than another.
    static let milestoneWeight = 3.0
    /// The longest an ordinary step takes, in seconds.
    static let longestStep = 0.6

    public let frames: [TimelapseFrame]
    /// The film's length, in seconds.
    public let duration: Double
    /// What each step adds: step `i` runs from frame `i` to the next.
    private let built: [[TimelapseLine]]
    /// When each frame is reached, in seconds.
    private let times: [Double]

    /// `nil` for a record without frames.
    public init?(_ timelapse: NetworkTimelapse) {
        frames = timelapse.frames
        guard !frames.isEmpty else { return nil }
        let steps = zip(frames, frames.dropFirst())
        built = steps.map { from, to in
            let earlier = Dictionary(uniqueKeysWithValues: from.lines.map { ($0.id, $0) })
            return to.lines.compactMap { TimelapseGeometry.built($0, since: earlier[$0.id]) }
        }
        let weights = steps.map { $1.milestones.isEmpty ? 1 : Self.milestoneWeight }
        let holds = Self.openingHold + Self.closingHold
        let step = min((Self.standardDuration - holds) / max(weights.reduce(0, +), 1), Self.longestStep)
        var times = [Self.openingHold]
        for weight in weights { times.append(times[times.count - 1] + weight * step) }
        self.times = times
        duration = times[times.count - 1] + Self.closingHold
    }

    /// The film's progress, 0 to 1, `seconds` after it began.
    public func progress(after seconds: Double) -> Double {
        Self.clamped(seconds / duration)
    }

    /// The moment at `progress`, 0 the start and 1 the end; beyond either,
    /// that end.
    public func moment(at progress: Double) -> Moment {
        let time = Self.clamped(progress) * duration
        // The last frame reached.
        var low = 0, high = times.count
        while low < high {
            let middle = (low + high) / 2
            if times[middle] <= time { low = middle + 1 } else { high = middle }
        }
        let index = max(low - 1, 0)
        let frame = frames[index]
        guard index + 1 < frames.count else {
            return Moment(
                frame: frame, arriving: [], milestones: [], reveal: 1, glow: 0,
                day: frame.day, stations: frame.stations, dailyRiders: frame.dailyRiders, totalRiders: frame.totalRiders
            )
        }
        let next = frames[index + 1]
        let part = Self.clamped((time - times[index]) / (times[index + 1] - times[index]))
        // Gently off and gently in.
        let eased = part * part * (3 - 2 * part)
        func between(_ a: Int64, _ b: Int64) -> Int64 { a + Int64((Double(b - a) * eased).rounded()) }
        return Moment(
            frame: frame, arriving: built[index], milestones: next.milestones, reveal: eased, glow: 4 * part * (1 - part),
            day: between(frame.day, next.day), stations: Int(between(Int64(frame.stations), Int64(next.stations))),
            dailyRiders: between(frame.dailyRiders, next.dailyRiders), totalRiders: between(frame.totalRiders, next.totalRiders)
        )
    }

    private static func clamped(_ value: Double) -> Double {
        value.isNaN ? 0 : min(max(value, 0), 1)
    }
}

// MARK: - Its file

/// The record's own file, beside the save it belongs to. A convenience, as
/// the news log is: reading never fails, and failing to write one never
/// fails the save.
public enum TimelapseSidecarStore {
    /// What the file's name ends with: `autosave.json`'s is
    /// `autosave.timelapse`. Not `.json`, which every build would list as a
    /// save (``SaveLibrary/entries()``).
    public static let suffix = ".timelapse"

    /// The file of the save at `save`.
    public static func file(ofSave save: URL) -> URL {
        save.deletingLastPathComponent().appendingPathComponent(save.deletingPathExtension().lastPathComponent + suffix)
    }

    public static func data(of timelapse: NetworkTimelapse) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(timelapse)
    }

    /// The record in `data`, or an empty one when it cannot be read.
    public static func timelapse(from data: Data) -> NetworkTimelapse {
        (try? JSONDecoder().decode(NetworkTimelapse.self, from: data)) ?? NetworkTimelapse()
    }

    /// The record in `file`, or an empty one when there is none or it
    /// cannot be read.
    public static func read(_ file: URL) -> NetworkTimelapse {
        (try? Data(contentsOf: file)).map(timelapse) ?? NetworkTimelapse()
    }

    /// Writes `timelapse` to `file`, whole or not at all, and returns
    /// whether it did. A file of a later version, which a newer build on
    /// another device wrote, is left as it is.
    @discardableResult
    public static func write(_ timelapse: NetworkTimelapse, to file: URL) -> Bool {
        if let there = try? Data(contentsOf: file), let version = (try? JSONDecoder().decode(Header.self, from: there))?.version,
           version > NetworkTimelapse.version {
            return false
        }
        guard let data = try? data(of: timelapse) else { return false }
        return (try? data.write(to: file, options: .atomic)) != nil
    }

    private struct Header: Decodable {
        let version: Int
    }
}
