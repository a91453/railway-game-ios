import GameCore

/// Decision 2426: where people can stand on a station landmark's own
/// platform beside one of the game's.
///
/// A station landmark that has platforms of its own
/// (``Map3DStationLandmark/suppressesPlatforms``) leaves the game's slabs
/// out, and with them the waiting crowd and the edge at the train. This
/// reads the model as it stands, cut for the trains, for where its platform
/// is. The waiting crowds stand by it (decision 2438,
/// ``Map3DScene/Builder/addStationDeckLife(_:frame:suppressed:)``), and the
/// strip that closes the gap to the train ends at it (decision 2442,
/// ``Map3DPlatformGapFill``).
struct StationDeck: Equatable, Sendable {
    /// Why nobody is to stand on it.
    enum Refusal: String, Sendable {
        /// The platform is another track's, or stands by a track bed with
        /// no track (``Map3DStationDecks/farthestEdge``).
        case tooFar
        /// No stretch long and wide enough clear of what stands on it.
        case noRoom
    }

    let station: StationID
    let edge: TrackEdgeID
    /// The ``Map3DLandmarkRegistration/id`` whose platform it is.
    let landmark: String
    /// Which side of the track it is on: 1 its right, -1 its left.
    let side: Float
    /// How high it is over the rails, metres.
    let top: Float
    /// At every ``Map3DStationDecks/step`` along the platform's line from
    /// its start, how far the model's platform edge is from the track's
    /// middle, metres; `nil` where the model has no platform there.
    let modelEdge: [Float?]
    /// How far from the track's middle people's own middles may be, metres,
    /// all along ``run``; `nil` where nobody is to stand (``refusal``).
    let clear: ClosedRange<Float>?
    /// Where along the platform's line ``clear`` holds, metres; 0 to 0 with
    /// no ``clear``.
    let run: ClosedRange<Float>
    /// The colour of most of its top.
    let colour: UInt32
    /// Decision 2442: how far in from the edge its floor runs unbroken, the
    /// middle of its samples', metres (what is looked at ends 8 m from the
    /// track).
    var floor: Float = .infinity

    /// The nearest and farthest the model's edge is from the track's middle.
    var edges: ClosedRange<Float>? {
        let found = modelEdge.compactMap { $0 }
        guard let low = found.min(), let high = found.max() else { return nil }
        return low...high
    }

    var refusal: Refusal? {
        guard clear == nil else { return nil }
        return modelEdge.contains { $0.map { $0 <= Map3DStationDecks.farthestEdge } ?? false } ? .noRoom : .tooFar
    }

    /// The crowd's middle line, metres from the track's middle, and how far
    /// either side of it people stand.
    var crowd: (offset: Float, half: Float)? {
        clear.map { (side * ($0.lowerBound + $0.upperBound) / 2, min(($0.upperBound - $0.lowerBound) / 2, Map3DStationDecks.widestHalf)) }
    }
}

/// The faces of a model near the rails' height, by the square metre of
/// ground they are over.
struct Map3DDeckSurfaces: Sendable {
    struct Face: Sendable {
        let a: Map3DPoint, b: Map3DPoint, c: Map3DPoint
        let colour: UInt32

        /// How high the face is over `(x, z)`, `nil` beside it.
        func height(x: Float, z: Float) -> Float? {
            let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
            guard abs(d) > 1e-7 else { return nil }
            let u = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
            let v = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
            let w = 1 - u - v
            guard u >= -1e-4, v >= -1e-4, w >= -1e-4 else { return nil }
            return u * a.y + v * b.y + w * c.y
        }
    }

    private(set) var faces: [Face] = []
    /// What faces up, to stand on; and every face, to stand clear of.
    private(set) var floors: [Int64: [Int]] = [:]
    private(set) var solids: [Int64: [Int]] = [:]

    /// `mesh`'s faces with any of them between `heights`.
    init(_ mesh: Map3DMesh, heights: ClosedRange<Float>) {
        for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let a = mesh.vertices[Int(mesh.indices[at])], b = mesh.vertices[Int(mesh.indices[at + 1])], c = mesh.vertices[Int(mesh.indices[at + 2])]
            guard max(a.y, b.y, c.y) >= heights.lowerBound, min(a.y, b.y, c.y) <= heights.upperBound else { continue }
            let index = faces.count, up = a.ny > 0.9
            let face = Face(a: a.position, b: b.position, c: c.position, colour: a.color)
            faces.append(face)
            Self.cells(under: face) { key in
                solids[key, default: []].append(index)
                if up { floors[key, default: []].append(index) }
            }
        }
    }

    static func key(_ column: Int, _ row: Int) -> Int64 { Int64(column) << 32 | Int64(UInt32(bitPattern: Int32(row))) }

    /// The cells `face` is over, an upright one's too: row by row, from
    /// where it begins in the row to where it ends.
    private static func cells(under face: Face, _ body: (Int64) -> Void) {
        let pad: Float = 0.001
        let corners = [face.a, face.b, face.c]
        let first = Int((min(face.a.z, face.b.z, face.c.z) - pad).rounded(.down)), last = Int((max(face.a.z, face.b.z, face.c.z) + pad).rounded(.down))
        for row in first...last {
            let low = Float(row) - pad, high = Float(row + 1) + pad
            var from = Float.infinity, to = -Float.infinity
            for i in 0..<3 {
                let p = corners[i], q = corners[(i + 1) % 3], dz = q.z - p.z
                var t0: Float = 0, t1: Float = 1
                if abs(dz) < 1e-6 {
                    guard p.z >= low, p.z <= high else { continue }
                } else {
                    let one = (low - p.z) / dz, two = (high - p.z) / dz
                    t0 = max(0, min(one, two))
                    t1 = min(1, max(one, two))
                    guard t0 <= t1 else { continue }
                }
                let x0 = p.x + (q.x - p.x) * t0, x1 = p.x + (q.x - p.x) * t1
                from = min(from, x0, x1)
                to = max(to, x0, x1)
            }
            guard from <= to else { continue }
            for column in Int((from - pad).rounded(.down))...Int((to + pad).rounded(.down)) { body(key(column, row)) }
        }
    }
}

/// Decision 2426: the reading itself, and what of it is kept while a scene
/// is built (``Map3DScene/Builder/PlatformState/decks``): a model is read
/// once and each platform's deck found once.
struct Map3DStationDecks {
    /// How far apart along the platform it is looked at, metres.
    static let step: Float = 2
    /// Where across it is looked at, from the track's middle, and how far apart.
    static let across: ClosedRange<Float> = 1.6...8.0
    static let acrossStep: Float = 0.1
    /// How high over the rails a platform may be.
    static let heights: ClosedRange<Float> = 0.25...1.60
    /// How far off the height of most of it is still the same platform:
    /// not its stairs and ramps, nor a low table between the tracks.
    static let level: Float = 0.10
    /// The narrowest strip that is a platform's: not the sliver a cut
    /// leaves along its edge.
    static let narrowestStrip: Float = 0.3
    /// How high over a platform what stands in people's way is, and half a
    /// person's width, kept clear of it.
    static let body: ClosedRange<Float> = 0.10...2.00
    static let personHalf: Float = 0.30
    /// People's middles from the model's edge and from what bounds them on
    /// the other side.
    static let inset: Float = 0.6
    /// People's middles from any track's.
    static let trackClear: Float = 2.2
    /// Half the crowd's width, at least and at most.
    static let narrowestHalf: Float = 0.2
    static let widestHalf: Float = 1.0
    /// The shortest stretch people stand along.
    static let shortestRun: Float = 20
    /// An edge farther from the track than this is no platform to wait at.
    static let farthestEdge: Float = 5
    /// Tracks this far over or under are another level's.
    static let sameLevel: Float = 3

    private struct Key: Hashable {
        let platform: TrackPlatform
        let whole: Bool
    }

    private struct SurfacesKey: Hashable {
        let landmark: String
        let whole: Bool
    }

    fileprivate var standing: [(landmark: Map3DLandmarkRegistration, place: Map3DScene.Builder.StationLandmarkPlace)]?
    private var surfaces: [SurfacesKey: Map3DDeckSurfaces] = [:]
    private var found: [Key: StationDeck?] = [:]

    /// The deck beside `platform`, whose line is `line` (its rails), of the
    /// landmark of ``standing`` it goes with; `whole` reads the model before
    /// it is cut for the trains.
    fileprivate mutating func deck(for platform: RailwaySnapshot.Platform, line: [Map3DPoint], side: Float, whole: Bool) -> StationDeck? {
        let key = Key(platform: platform.platform, whole: whole)
        if let held = found[key] { return held }
        let made = made(for: platform, line: line, side: side, whole: whole)
        found[key] = .some(made)
        return made
    }

    /// Of ``standing``, the one whose platform is beside `platform`, whose
    /// middle is `middle`: of two models over it (a hall and its platforms,
    /// two railways' stations), the one whose rails are nearest its height.
    fileprivate func standing(at middle: Map3DPoint, of platform: RailwaySnapshot.Platform)
        -> (landmark: Map3DLandmarkRegistration, place: Map3DScene.Builder.StationLandmarkPlace)? {
        let over = (standing ?? []).filter { $0.landmark.station?.suppressesPlatforms.suppresses(platform.structure) == true && $0.place.plan.covers(middle) }
        func off(_ item: (landmark: Map3DLandmarkRegistration, place: Map3DScene.Builder.StationLandmarkPlace)) -> Float {
            abs(item.place.height(of: item.landmark.station?.railHeight ?? 0) - middle.y)
        }
        return over.min { off($0) < off($1) }
    }

    /// Decision 2442: the landmark `platform`, its rails `line`, goes with,
    /// and the tracks drawn near it.
    fileprivate func beside(_ platform: RailwaySnapshot.Platform, line: [Map3DPoint])
        -> (landmark: Map3DLandmarkRegistration, tracks: [(a: Map3DPoint, b: Map3DPoint)])? {
        guard let path = Map3DStreetLife.Path(line), let item = standing(at: path.at(path.length / 2).point, of: platform) else { return nil }
        return (item.landmark, item.place.room.stretches.filter { $0.half == Map3DScene.Builder.stationCarHalf }.map { ($0.a, $0.b) })
    }

    private mutating func made(for platform: RailwaySnapshot.Platform, line: [Map3DPoint], side: Float, whole: Bool) -> StationDeck? {
        guard let path = Map3DStreetLife.Path(line) else { return nil }
        let middle = path.at(path.length / 2).point
        guard let item = standing(at: middle, of: platform) else { return nil }
        let tracks = item.place.room.stretches.filter { $0.half == Map3DScene.Builder.stationCarHalf }
        let key = SurfacesKey(landmark: item.landmark.id, whole: whole)
        if surfaces[key] == nil {
            let model = item.landmark.model(full: true)
            let rails = tracks.flatMap { [$0.a.y, $0.b.y] } + [middle.y]
            surfaces[key] = Map3DDeckSurfaces(whole ? item.place.stood(model) : item.place.mesh(model),
                                              heights: rails.min()! + Self.heights.lowerBound...rails.max()! + Self.heights.upperBound + Self.body.upperBound)
        }
        guard let read = surfaces[key],
              let reading = Self.reading(along: path, side: side, surfaces: read, tracks: tracks.map { ($0.a, $0.b) }) else { return nil }
        return StationDeck(station: platform.platform.station, edge: platform.platform.edge, landmark: item.landmark.id, side: reading.side,
                           top: reading.top, modelEdge: reading.modelEdge, clear: reading.clear, run: reading.run, colour: reading.colour,
                           floor: reading.floor)
    }

    // MARK: - The reading

    struct Reading: Equatable, Sendable {
        let side: Float
        let top: Float
        let modelEdge: [Float?]
        let clear: ClosedRange<Float>?
        let run: ClosedRange<Float>
        let colour: UInt32
        let floor: Float

        /// Whether it is this track's platform for ``shortestRun`` at least.
        fileprivate var isBeside: Bool {
            Float(modelEdge.filter { $0.map { $0 <= farthestEdge } ?? false }.count) * step >= shortestRun
        }
    }

    /// The platform of `surfaces` along `path` (the rails of the game's
    /// platform): on its `side`, or on the other where there is none there.
    static func reading(along path: Map3DStreetLife.Path, side: Float, surfaces: Map3DDeckSurfaces,
                        tracks: [(a: Map3DPoint, b: Map3DPoint)]) -> Reading? {
        let near = one(along: path, side: side, surfaces: surfaces, tracks: tracks)
        if let near, near.isBeside { return near }
        let other = one(along: path, side: -side, surfaces: surfaces, tracks: tracks)
        if let other, other.isBeside { return other }
        return near ?? other
    }

    private static func one(along path: Map3DStreetLife.Path, side: Float, surfaces: Map3DDeckSurfaces,
                            tracks: [(a: Map3DPoint, b: Map3DPoint)]) -> Reading? {
        let samples = (0...Int(path.length / step)).map { path.at(Float($0) * step) }
        let columns = Int(((across.upperBound - across.lowerBound) / acrossStep).rounded()) + 1
        func lateral(_ column: Int) -> Float { across.lowerBound + Float(column) * acrossStep }
        /// The model's floors `out` metres from the middle of the track.
        func floors(_ at: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint), _ out: Float) -> [(height: Float, colour: UInt32)] {
            let p = at.point + at.right * (side * out)
            let cell = Map3DDeckSurfaces.key(Int(p.x.rounded(.down)), Int(p.z.rounded(.down)))
            return (surfaces.floors[cell] ?? []).compactMap { index in
                let face = surfaces.faces[index]
                guard let y = face.height(x: p.x, z: p.z), heights.contains(y - at.point.y) else { return nil }
                return (y - at.point.y, face.colour)
            }
        }
        let hits = samples.map { at in (0..<columns).map { floors(at, lateral($0)) } }

        // The height of most of it.
        let bin: Float = 0.02
        var counts = [Int](repeating: 0, count: Int((heights.upperBound - heights.lowerBound) / bin) + 3)
        func place(_ height: Float) -> Int { Int((height - heights.lowerBound) / bin) + 1 }
        for hit in hits.joined().joined() { counts[place(hit.height)] += 1 }
        var most = (count: 0, at: 0)
        for at in 1..<(counts.count - 1) {
            let count = counts[at - 1] + counts[at] + counts[at + 1]
            if count > most.count { most = (count, at) }
        }
        guard most.count > 0 else { return nil }
        var sum: Float = 0
        for hit in hits.joined().joined() where abs(place(hit.height) - most.at) <= 1 { sum += hit.height }
        let top = sum / Float(most.count)
        func isTop(_ height: Float) -> Bool { abs(height - top) <= level }

        // Its edge at each sample, and between what people may stand there.
        var edges: [Float?] = [], widths: [Float] = [], bounds: [ClosedRange<Float>?] = [], colours: [UInt32: Int] = [:]
        var seen = [Int](repeating: -1, count: surfaces.faces.count)
        let strip = Int((narrowestStrip / acrossStep).rounded()) + 1
        for (index, at) in samples.enumerated() {
            let floor = hits[index].map { $0.contains { isTop($0.height) } }
            for hit in hits[index].joined() where isTop(hit.height) { colours[hit.colour, default: 0] += 1 }
            // From the track in: the first strip wide enough.
            var start: Int?, end = 0, column = 0
            while column < columns {
                guard floor[column] else { column += 1; continue }
                var last = column
                while last + 1 < columns, floor[last + 1] { last += 1 }
                if last - column + 1 >= strip { start = column; end = last; break }
                column = last + 1
            }
            guard let start else { edges.append(nil); bounds.append(nil); continue }
            var edge = lateral(start)
            if start > 0 {
                var bare = lateral(start - 1)
                for _ in 0..<5 {
                    let half = (bare + edge) / 2
                    if floors(at, half).contains(where: { isTop($0.height) }) { edge = half } else { bare = half }
                }
            }
            edges.append(edge)
            widths.append(lateral(end) - edge)
            bounds.append(edge > farthestEdge ? nil : standing(at, side: side, edge: edge, end: lateral(end), top: top, sample: index,
                                                               surfaces: surfaces, seen: &seen, tracks: tracks))
        }
        guard edges.contains(where: { $0 != nil }) else { return nil }
        let (clear, run) = longest(bounds)
        let colour = colours.min { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }?.key ?? 0
        return Reading(side: side, top: top, modelEdge: edges, clear: clear, run: run, colour: colour, floor: widths.sorted()[widths.count / 2])
    }

    /// Between what distances from the track's middle people's own may be
    /// at one sample of a platform from `edge` to `end`: clear of its edge,
    /// of what stands on it and of every track, on this track's half of an
    /// island; only the room from the track to the first thing in the way,
    /// but the platform doors within ``inset`` of the edge, which people
    /// wait behind.
    private static func standing(_ at: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint), side: Float, edge: Float, end: Float, top: Float,
                                 sample: Int, surfaces: Map3DDeckSurfaces, seen: inout [Int],
                                 tracks: [(a: Map3DPoint, b: Map3DPoint)]) -> ClosedRange<Float>? {
        let right = at.right * side
        var low = max(edge + inset, trackClear), high = end
        // What stands on it within half a step along (and a little, for a bend).
        var blocks: [ClosedRange<Float>] = []
        let along = step / 2 + 0.1, floor = at.point.y + top
        let reach = end + personHalf
        let corners = [(-along, edge), (along, edge), (-along, reach), (along, reach)].map { at.point + at.along * $0.0 + right * $0.1 }
        let columns = Int(corners.map(\.x).min()!.rounded(.down))...Int(corners.map(\.x).max()!.rounded(.down))
        let rows = Int(corners.map(\.z).min()!.rounded(.down))...Int(corners.map(\.z).max()!.rounded(.down))
        for column in columns {
            for row in rows {
                for index in surfaces.solids[Map3DDeckSurfaces.key(column, row)] ?? [] where seen[index] != sample {
                    seen[index] = sample
                    let face = surfaces.faces[index]
                    // Along, up over the platform, and across.
                    let local = [face.a, face.b, face.c].map { corner in
                        let d = corner - at.point
                        return Map3DPoint(d.x * at.along.x + d.z * at.along.z, corner.y - floor, d.x * right.x + d.z * right.z)
                    }
                    if let taken = Self.taken(local, along: along) { blocks.append(taken) }
                }
            }
        }
        // Behind the doors along its edge, and in front of anything else.
        for block in blocks where block.upperBound <= edge + inset { low = max(low, block.upperBound + personHalf) }
        for block in blocks where block.upperBound > edge + inset { high = min(high, block.lowerBound - personHalf) }
        high -= inset
        // Clear of the tracks: its own on a bend, and the nearer half of an
        // island.
        let others = tracks.filter { abs(($0.a.y + $0.b.y) / 2 - at.point.y) < sameLevel || abs($0.a.y - at.point.y) < sameLevel }
            .filter { distance(at.point, $0) < high + max(high, trackClear) + 0.1 }
            .map { (line: $0, own: distance(at.point, $0) < 0.5) }
        func isClear(_ out: Float) -> Bool {
            let p = at.point + right * out
            return others.allSatisfy { distance(p, $0.line) >= ($0.own ? trackClear - 0.01 : max(trackClear, out)) }
        }
        while low <= high, !isClear(low) { low += acrossStep }
        guard low <= high else { return nil }
        var last = low
        while last < high {
            let next = min(last + acrossStep, high)
            guard isClear(next) else { break }
            last = next
        }
        return low...last
    }

    /// How far across `face` reaches where it is in a person's height and
    /// within `along` of the sample, `nil` where it is not.
    private static func taken(_ face: [Map3DPoint], along: Float) -> ClosedRange<Float>? {
        var piece = face
        for (value, bound, keepsOver) in [({ $0.y }, body.lowerBound, true), ({ $0.y }, body.upperBound, false),
                                          ({ $0.x }, -along, true), ({ $0.x }, along, false)] as [((Map3DPoint) -> Float, Float, Bool)] {
            let sides = piece.map { keepsOver ? value($0) - bound : bound - value($0) }
            if sides.allSatisfy({ $0 > 0 }) { continue }
            if sides.allSatisfy({ $0 <= 0 }) { return nil }
            var kept: [Map3DPoint] = []
            for i in piece.indices {
                let j = (i + 1) % piece.count
                if sides[i] > 0 { kept.append(piece[i]) }
                if (sides[i] > 0) != (sides[j] > 0) { kept.append(piece[i] + (piece[j] - piece[i]) * (sides[i] / (sides[i] - sides[j]))) }
            }
            piece = kept
        }
        guard let low = piece.map(\.z).min(), let high = piece.map(\.z).max() else { return nil }
        return low...high
    }

    /// The longest run of samples with room for people all along it at one
    /// distance from the track (of two as long, the wider), and that room.
    private static func longest(_ bounds: [ClosedRange<Float>?]) -> (clear: ClosedRange<Float>?, run: ClosedRange<Float>) {
        var best: (first: Int, last: Int, clear: ClosedRange<Float>)?
        for first in bounds.indices {
            guard var room = bounds[first] else { continue }
            for last in first..<bounds.count {
                guard let next = bounds[last] else { break }
                let low = max(room.lowerBound, next.lowerBound), high = min(room.upperBound, next.upperBound)
                guard high - low >= 2 * narrowestHalf else { break }
                room = low...high
                guard Float(last - first) * step >= shortestRun else { continue }
                if let best, last - first < best.last - best.first
                    || last - first == best.last - best.first && high - low <= best.clear.upperBound - best.clear.lowerBound { continue }
                best = (first, last, room)
            }
        }
        guard let best else { return (nil, 0...0) }
        return (best.clear, Float(best.first) * step...Float(best.last) * step)
    }

    /// How far `p` is from `line` across the ground.
    static func distance(_ p: Map3DPoint, _ line: (a: Map3DPoint, b: Map3DPoint)) -> Float {
        let ab = Map3DPoint(line.b.x - line.a.x, 0, line.b.z - line.a.z), ap = Map3DPoint(p.x - line.a.x, 0, p.z - line.a.z)
        return (ap - ab * min(max(ab.dot(ap) / max(ab.dot(ab), 1e-6), 0), 1)).length
    }
}

extension Map3DScene.Builder {
    /// Decision 2426: the station landmark's own platform beside `platform`
    /// (its rails `line`, the game's platform on its `side`), kept in
    /// `decks`; `nil` where no model stands for it, or the model has no
    /// platform there. `whole` reads the model before it is cut for the
    /// trains. The answer is the platform's alone, whichever block of
    /// chunks asks.
    /// Decision 2438: with `owned`, only of a model that keeps its own
    /// platforms (``Map3DStationLandmark/ownsPlatforms``); another's is not
    /// read at all.
    mutating func stationDeck(for platform: RailwaySnapshot.Platform, line: [Map3DPoint], side: Float, snapshot: RailwaySnapshot,
                              frame: RealWorldFrame, decks: inout Map3DStationDecks, whole: Bool = false, owned: Bool = false) -> StationDeck? {
        guard platform.structure != .tunnel else { return nil }
        if decks.standing == nil {
            // Those that leave the game's platforms out
            // (``stationLandmarkSuppressions(_:frame:anchors:onlySuppressing:)``),
            // but the forecourts that go with one.
            let margin = 400 * Self.metre
            decks.standing = Map3DLandmarkRegistry.landmarks.compactMap { landmark in
                guard let station = landmark.station, station.suppressesPlatforms != .none, !landmark.id.hasSuffix("-grounds") else { return nil }
                let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
                guard at.x > region.minX - margin && at.x < region.maxX + margin
                    && at.y > region.minY - margin && at.y < region.maxY + margin else { return nil }
                let place = stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
                return place.stands && (station.railHeight == nil || place.rails != nil) ? (landmark, place) : nil
            }
        }
        if owned {
            guard let path = Map3DStreetLife.Path(line),
                  decks.standing(at: path.at(path.length / 2).point, of: platform)?.landmark.station?.ownsPlatforms == true else { return nil }
        }
        return decks.deck(for: platform, line: line, side: side, whole: whole)
    }

    /// Decision 2426: every platform laid so far (``PlatformState/guides``)
    /// that a station landmark's own takes the place of, in the network's
    /// order, with its rails as laid and the model's; `nil` for one with
    /// none. `suppressed` as ``addPlatforms(_:frame:suppressed:)`` has it,
    /// asked here without.
    mutating func stationDecks(_ snapshot: RailwaySnapshot, frame: RealWorldFrame, decks: inout Map3DStationDecks, whole: Bool = false,
                               owned: Bool = false, suppressed: [StationID: Map3DStationLandmark.PlatformSuppression]? = nil)
        -> [(platform: RailwaySnapshot.Platform, line: [Map3DPoint], deck: StationDeck?)] {
        let suppressed = suppressed
            ?? stationLandmarkSuppressions(snapshot, frame: frame, anchors: stationPlatformAnchors(of: snapshot).middles, onlySuppressing: true)
        guard !suppressed.isEmpty else { return [] }
        let guides = Dictionary(grouping: state.platforms.guides, by: \.edge)
        // Decision 1352: a four-track station's islands are laid in
        // stretches of their own, not from the platform's start.
        let quad = Map3DQuadTrackGroups.index(in: world, snapshot: snapshot)
        return snapshot.platforms.compactMap { platform in
            let station = platform.platform.station, edge = platform.platform.edge
            guard platform.points.count > 1, suppressed[station]?.suppresses(platform.structure) == true,
                  let laid = guides[edge]?.filter({ $0.station == station }) else { return nil }
            func length(_ guide: Map3DScene.PlatformGuide) -> Float { Map3DStreetLife.Path(guide.line)?.length ?? 0 }
            let first = point(platform.points[0]) + Self.lifted
            guard let guide = quad?.covers(station: station, edge: edge) == true
                ? laid.max(by: { length($0) < length($1) })
                : laid.first(where: { hypotenuse($0.line[0], first) < 0.5 }) else { return nil }
            return (platform, guide.line, stationDeck(for: platform, line: guide.line, side: guide.offset >= 0 ? 1 : -1, snapshot: snapshot,
                                                      frame: frame, decks: &decks, whole: whole, owned: owned))
        }
    }

    private func hypotenuse(_ a: Map3DPoint, _ b: Map3DPoint) -> Float { Map3DPoint(a.x - b.x, 0, a.z - b.z).length }

    // MARK: - Decision 2438: the people waiting on them, decision 2442: the strips to the trains

    /// Decision 2438: the waiting crowd of each platform laid so far that a
    /// station landmark's own takes the place of, standing on the model's
    /// (``StationDeck/crowd``): one for a platform, as on the game's own, so
    /// the station's people are as many. Only on the models that keep their
    /// own platforms (``Map3DStationLandmark/ownsPlatforms``): the others'
    /// are cut away 5.5 m from the rails. They are none of
    /// ``PlatformState/laidPlatforms``. The trains' doors open on the crowd's
    /// side (``PlatformState/guides``).
    ///
    /// Decision 2442: and the strip from the edge the game's platform would
    /// have to the model's (``Map3DPlatformGapFill``), whether or not anyone
    /// has room to stand there; the doors open on its side too.
    mutating func addStationDeckLife(_ snapshot: RailwaySnapshot, frame: RealWorldFrame?,
                                     suppressed: [StationID: Map3DStationLandmark.PlatformSuppression]) {
        guard !suppressed.isEmpty, let frame = frame ?? RealWorldFrame(world: world) else { return }
        var decks = state.platforms.decks
        defer { state.platforms.decks = decks }
        let quad = Map3DQuadTrackGroups.index(in: world, snapshot: snapshot)
        for (platform, line, deck) in stationDecks(snapshot, frame: frame, decks: &decks, owned: true, suppressed: suppressed) {
            guard let deck else { continue }
            let strips = gapFillStrips(platform, line: line, deck: deck, frame: frame, decks: decks)
            let isFilled = addPlatformGapFill(strips, beside: deck, raised: platform.structure != .surface, at: point(platform.points[platform.points.count / 2]))
            let spot = deckLife(deck, line: line)
            if let spot { streetLife.spots.append(spot) }
            guard spot != nil || isFilled else { continue }
            // The model's platform is across the rails from where the
            // game's would be: its trains open their doors to the people.
            // Every stretch of a four-track station's (decision 1352).
            let isQuad = quad?.covers(station: deck.station, edge: deck.edge) == true
            for index in state.platforms.guides.indices {
                let guide = state.platforms.guides[index]
                guard guide.station == deck.station, guide.edge == deck.edge, isQuad || guide.line == line, guide.offset * deck.side < 0 else { continue }
                state.platforms.guides[index] = .init(station: guide.station, edge: guide.edge, line: guide.line, offset: -guide.offset)
            }
        }
    }

    /// Decision 2442: the strips from the edge the game's `platform` would
    /// have to `deck`, beside the rails `line`; none on a track its landmark
    /// leaves out (``Map3DStationLandmark/unfilled``).
    func gapFillStrips(_ platform: RailwaySnapshot.Platform, line: [Map3DPoint], deck: StationDeck, frame: RealWorldFrame,
                       decks: Map3DStationDecks) -> [Map3DPlatformGapFill.Strip] {
        guard let guide = state.platforms.guides.first(where: { $0.station == deck.station && $0.edge == deck.edge && $0.line == line }),
              let (landmark, tracks) = decks.beside(platform, line: line), let station = landmark.station, station.ownsPlatforms else { return [] }
        if !station.unfilled.isEmpty {
            let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), at = point(x: place.x, y: place.y, height: 0)
            let left = station.unfilled.map { at + Map3DPoint($0.x, 0, -$0.y) }
            guard !zip(line, line.dropFirst()).contains(where: { piece in left.contains { Map3DStationDecks.distance($0, piece) < 2 } }) else { return [] }
        }
        return Map3DPlatformGapFill.strips(of: deck, line: line, inner: abs(guide.offset), tracks: tracks)
    }

    /// The crowd on `deck`, beside the rails `line`; `nil` where nobody is
    /// to stand on it.
    func deckLife(_ deck: StationDeck, line: [Map3DPoint]) -> Map3DStreetLife.Spot? {
        guard let crowd = deck.crowd, let rails = Map3DStreetLife.Path(line),
              let path = Map3DStreetLife.Path(rails.stretch(deck.run).map { $0 + Map3DPoint(0, deck.top + 0.01, 0) })?.shifted(crowd.offset) else { return nil }
        return Map3DStreetLife.Spot(kind: .platform, path: path, width: crowd.half, people: 0, station: deck.station,
                                    seed: lifeSeed(path.points[0], salt: 262))
    }
}

extension Map3DStreetLife.Path {
    /// Its points from `range`'s start to its end, metres along it.
    func stretch(_ range: ClosedRange<Float>) -> [Map3DPoint] {
        [at(range.lowerBound).point] + zip(points, distances).filter { $1 > range.lowerBound && $1 < range.upperBound }.map(\.0) + [at(range.upperBound).point]
    }
}
