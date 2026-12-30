import GameCore

/// Decision 2424: the real tracks on their viaducts held level through the
/// station landmarks they run into, and led up or down to them either side.
///
/// A real line not bought is drawn a height over the ground
/// (``Map3DScene/Builder/realTracks(_:systems:frame:clearOf:platforms:bought:boxes:)``),
/// so on a slope its track climbs as the ground does: 2.8 m from one end of
/// Tanzi's 288 m to the other. A station's model is built level, on level
/// rails (``Map3DStationLandmark/railHeight``), so the trains' room cut its
/// deck away at one end and its roofs at the other. Here the track that
/// carries such a station is level through the whole of it, at the height it
/// already had by its middle, and eases back to its own height beyond.
///
/// One rule for every map and every station of the registry: which track is
/// the station's is told by the rules that stand the model on its rails
/// (``Map3DTrainRoom/railHeight(near:within:below:)``,
/// ``Map3DScene/Builder/stationRailsShare``,
/// ``Map3DStationLandmark/maxRailAboveGround``), and only track on a viaduct
/// is moved: a storey above or below, another railway's crossing over and a
/// station on the ground stay as they are.
///
/// It is worked out from the map alone (its ground as drawn before the
/// player builds, the real tracks and the registry), never from the region being built or the
/// player's track, so blocks of chunks built apart (decision 358) agree.
struct Map3DStationLevels {
    /// A station landmark on rails, in metres on the map.
    struct Site: Sendable {
        let id: String
        /// Its origin, which its rails are looked for from.
        let x: Double
        let y: Double
        /// The middle of its footprint, and half that east–west and
        /// north–south.
        let middleX: Double
        let middleY: Double
        let halfX: Double
        let halfY: Double
        /// ``Map3DStationLandmark/railHeight``,
        /// ``Map3DLandmarkRegistration/sink`` and ``Map3DLandmarkRegistration/baseHeight``.
        let rail: Double
        let sink: Double
        let base: Double
        /// ``Map3DStationLandmark/maxRailAboveGround``.
        let ceiling: Double?
    }

    /// A real track as the rule reads it, in metres on the map: its points,
    /// how high each is over the ground (a high-speed station's own height,
    /// decision 2254, already in it) and what tells it is in a tunnel.
    struct Line: Sendable {
        let system: String
        let isTunnel: Bool
        let points: [(x: Double, y: Double)]
        let heights: [Double]
        /// Which points of the tracks are one: the same key where two meet.
        let nodes: [Node]
        /// How far along the track each point is.
        let along: [Double]

        init(system: String, isTunnel: Bool, points: [(x: Double, y: Double)], heights: [Double], nodes: [Node]) {
            self.system = system
            self.isTunnel = isTunnel
            self.points = points
            self.heights = heights
            self.nodes = nodes
            var along = [0.0]
            for (a, b) in zip(points, points.dropFirst()) {
                along.append(along[along.count - 1] + ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot())
            }
            self.along = along
        }
    }

    struct Node: Hashable, Sendable {
        let latitude: Double
        let longitude: Double
    }

    /// How a site holds one track: level over `zones` (metres along it), and
    /// how far from the level each of `sources` (a place along it) is.
    struct Hold: Sendable {
        var zones: [ClosedRange<Double>] = []
        var sources: [(along: Double, away: Double)] = []

        /// How far from the level, along the tracks, the place `along` is.
        func away(at along: Double) -> Double {
            if zones.contains(where: { $0.contains(along) }) { return 0 }
            return sources.reduce(.infinity) { min($0, $1.away + abs(along - $1.along)) }
        }
    }

    /// A site's level: how high its track is over the map's datum, metres
    /// (the rails are ``Map3DScene/railLift`` over it), how high over the
    /// ground that track is by its middle, half how long it is level, how
    /// long the way back to the track's own height is, and the tracks it
    /// holds, by number.
    struct Level: Sendable {
        let id: String
        let height: Double
        let over: Double
        let half: Double
        let ramp: Double
        let holds: [Int: Hold]
    }

    let levels: [Level]

    /// How far past its footprint a station's track is still level, metres:
    /// a piece of drawn track (every other sample, 16 m) that starts under
    /// the station ends level too, and the model may stand a few metres
    /// along from its registered place.
    static let margin = 24.0
    /// How long the way back to the track's own height is, metres: a
    /// railway's and a metro's, and a high-speed line's.
    static let ramp = 480.0
    static let highSpeedRamp = 640.0
    /// The least the way back is cut to where a tunnel is nearer.
    static let shortestRamp = 80.0
    /// How far the station's track is kept over the highest ground under it,
    /// metres: a viaduct with a street's room under its deck.
    static let clearance = 6.5
    /// How low over the drawn ground the way back may bring a track.
    static let leastClearance = 5.0
    /// How far apart in height over the ground two tracks may be and be one
    /// storey: the drawn stack's (``Map3DRealTrains/stackRise``).
    static let storey = 3.0
    /// How finely a track is read, metres.
    static let spacing = 8.0

    /// ``Map3DScene/Builder/stationRailsShare``, and
    /// ``Map3DTrainRoom/railHeight(near:within:below:)``'s 4 m between storeys.
    static let railsShare = 0.5
    static let storeysApart = 4.0

    /// The levels `sites` ask of `lines`, over the ground `ground` gives
    /// (metres at a place in metres).
    init(sites: [Site], lines: [(number: Int, line: Line)], ground: (_ x: Double, _ y: Double) -> Double) {
        levels = sites.compactMap { Self.level(of: $0, lines: lines, ground: ground) }
    }

    /// Where a level is held on a track, and the track's height over the
    /// ground there.
    private struct Sample {
        let along: Double
        let x: Double
        let y: Double
        let over: Double
        let wayX: Double
        let wayY: Double
    }

    private static func samples(of line: Line, near site: Site, reach: Double) -> [Sample] {
        var samples: [Sample] = []
        for index in line.points.indices.dropFirst() {
            let a = line.points[index - 1], b = line.points[index], length = line.along[index] - line.along[index - 1]
            guard length > 0, max(a.x, b.x) >= site.middleX - reach, min(a.x, b.x) <= site.middleX + reach,
                  max(a.y, b.y) >= site.middleY - reach, min(a.y, b.y) <= site.middleY + reach else { continue }
            let steps = max(1, Int((length / spacing).rounded(.up)))
            for step in 0...steps {
                let share = Double(step) / Double(steps)
                samples.append(Sample(along: line.along[index - 1] + length * share, x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share,
                                      over: line.heights[index - 1] + (line.heights[index] - line.heights[index - 1]) * share,
                                      wayX: (b.x - a.x) / length, wayY: (b.y - a.y) / length))
            }
        }
        return samples
    }

    private static func level(of site: Site, lines: [(number: Int, line: Line)], ground: (Double, Double) -> Double) -> Level? {
        let reach = max(site.halfX, site.halfY)
        // The station's own ground, as ``stationLandmarkPlace`` finds it.
        let corners = [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { ground(site.middleX + $0.0 * site.halfX, site.middleY + $0.1 * site.halfY) }
        let foot = max(site.sink > 0 ? ground(site.x, site.y) : corners.min() ?? 0, site.base) - site.sink
        // The rails nearest its origin, of the highest storey under its
        // ceiling (``Map3DTrainRoom/railHeight(near:within:below:)``).
        let lift = Double(Map3DScene.railLift)
        var read: [(number: Int, line: Line, samples: [Sample])] = []
        var found: [(distance: Double, height: Double, read: Int, sample: Sample)] = []
        for (number, line) in lines where !line.isTunnel {
            let samples = samples(of: line, near: site, reach: reach + margin)
            guard !samples.isEmpty else { continue }
            read.append((number, line, samples))
            for sample in samples where sample.over > 0 {
                let away = ((sample.x - site.x) * (sample.x - site.x) + (sample.y - site.y) * (sample.y - site.y)).squareRoot()
                guard away <= reach else { continue }
                let height = ground(sample.x, sample.y) + sample.over
                if let ceiling = site.ceiling, height + lift > foot + ceiling { continue }
                found.append((away, height, read.count - 1, sample))
            }
        }
        guard var own = found.min(by: { $0.distance < $1.distance }), let highest = found.map(\.height).max() else { return nil }
        if highest - own.height >= storeysApart {
            own = found.filter { $0.height >= highest - storeysApart }.min { $0.distance < $1.distance } ?? own
        }
        // On a viaduct, and the storey the model was built round.
        guard own.sample.over > Double(Map3DRealTrains.viaductHeight), own.height + lift - foot >= site.rail * railsShare else { return nil }
        let system = read[own.read].line.system

        // The track of its storey and railway that runs through it, level.
        var holds: [Int: Hold] = [:]
        var height = own.height
        for (number, line, samples) in read where line.system == system {
            var hold = Hold(), run: ClosedRange<Double>?
            for sample in samples {
                let isIn = abs(sample.x - site.middleX) <= site.halfX + margin && abs(sample.y - site.middleY) <= site.halfY + margin
                    && abs(sample.over - own.sample.over) < storey
                    && abs(sample.wayX * own.sample.wayX + sample.wayY * own.sample.wayY) >= Double(Map3DRealTrains.laneAlong)
                if isIn, let held = run, sample.along - held.upperBound <= spacing + 0.001 {
                    run = held.lowerBound...max(held.upperBound, sample.along)
                } else {
                    if let held = run { hold.zones.append(held) }
                    run = isIn ? sample.along...sample.along : nil
                }
                if isIn { height = max(height, ground(sample.x, sample.y) + min(sample.over, clearance)) }
            }
            if let held = run { hold.zones.append(held) }
            guard !hold.zones.isEmpty else { continue }
            hold.sources = hold.zones.flatMap { [($0.lowerBound, 0.0), ($0.upperBound, 0.0)] }
            holds[number] = hold
        }
        guard !holds.isEmpty else { return nil }
        let wanted = Map3DViaduct(system: system) == .highSpeed ? highSpeedRamp : ramp
        let mouth = reachOut(&holds, over: lines.filter { $0.line.system == system }, within: wanted)
        let half = holds.values.flatMap(\.zones).reduce(0) { max($0, $1.upperBound - $1.lowerBound) } / 2
        return Level(id: site.id, height: height, over: own.sample.over, half: half, ramp: max(shortestRamp, min(wanted, mouth)), holds: holds)
    }

    /// Follows the tracks out from the level where they meet
    /// (``Line/nodes``), nearest first, as far as `limit`: every place two
    /// meet becomes a source of both. Returns how far the nearest tunnel is.
    private static func reachOut(_ holds: inout [Int: Hold], over lines: [(number: Int, line: Line)], within limit: Double) -> Double {
        var meeting: [Node: [(line: Int, point: Int)]] = [:]
        for (at, entry) in lines.enumerated() {
            for (point, node) in entry.line.nodes.enumerated() { meeting[node, default: []].append((at, point)) }
        }
        var away: [Node: Double] = [:], open: [(node: Node, away: Double)] = []
        func reach(_ node: Node, _ distance: Double) {
            guard distance <= limit, distance < away[node] ?? .infinity else { return }
            away[node] = distance
            open.append((node, distance))
        }
        for entry in lines {
            guard let hold = holds[entry.number] else { continue }
            for (point, node) in entry.line.nodes.enumerated() where (meeting[node]?.count ?? 0) > 1 { reach(node, hold.away(at: entry.line.along[point])) }
        }
        var mouth = Double.infinity
        while let next = open.indices.min(by: { open[$0].away < open[$1].away }) {
            let (node, distance) = open.remove(at: next)
            guard away[node] == distance else { continue }
            for (at, point) in meeting[node] ?? [] {
                let (number, line) = lines[at]
                guard !line.isTunnel else {
                    mouth = min(mouth, distance)
                    continue
                }
                let from = line.along[point]
                holds[number, default: Hold()].sources.append((from, distance))
                for (other, met) in line.nodes.enumerated() where other != point && (meeting[met]?.count ?? 0) > 1 {
                    reach(met, distance + abs(line.along[other] - from))
                }
            }
        }
        return mouth
    }

    /// Whether any level holds track `number`.
    func holds(_ number: Int) -> Bool { levels.contains { $0.holds[number] != nil } }

    /// How much of the level the track has `run` of the way back, whose
    /// level part is `half` a way back to each side of its middle: all of it
    /// at 0, none from 1 on. On an even slope the track then leaves the level
    /// without a kink, climbs along one cubic and meets its own height at the
    /// slope's own grade, with the least climb between that such a curve has:
    /// 1.7 times the slope for a 215 m station's 480 m.
    static func share(_ run: Double, half: Double) -> Double {
        guard run > 0 else { return 1 }
        guard run < 1 else { return 0 }
        return 1 - run * run * (2 + 3 * half - (1 + 2 * half) * run) / (run + half)
    }

    /// The height over the drawn ground, `ground`, of track `number` at
    /// `along`, which is `over` it by itself: the stations' level through
    /// them, eased back beyond, never under ``leastClearance`` for one that
    /// was not. Where two stations' ways back meet, from the one level to the
    /// other. A track that comes down to the ground on the way back comes
    /// down there as it did.
    func raised(_ over: Double, track number: Int, at along: Double, ground: Double) -> Double {
        var whole = 1.0, parts: [(share: Double, height: Double)] = []
        for level in levels {
            guard let hold = level.holds[number] else { continue }
            let away = hold.away(at: along)
            if away == 0 { return level.height - ground }
            let share = Self.share(away / level.ramp, half: level.half / level.ramp) * min(1, max(0, over / (level.over - Self.storey)))
            guard share > 0 else { continue }
            parts.append((share, level.height))
            whole *= 1 - share
        }
        guard !parts.isEmpty else { return over }
        // Each part's odds against the track's own height.
        var sum = whole, moved = 0.0
        for (index, part) in parts.enumerated() {
            var weight = part.share
            for (other, held) in parts.enumerated() where other != index { weight *= 1 - held.share }
            sum += weight
            moved += weight * (part.height - ground - over)
        }
        guard sum > 0 else { return over }
        return max(over + moved / sum, min(over, Self.leastClearance))
    }
}

extension Map3DStationLevels.Site {
    /// `landmark` on `frame`'s map; `nil` for one not built round rails on
    /// a viaduct (its rails under ``Map3DRealTrains/viaductHeight``: a
    /// station on the ground or an embankment).
    init?(_ landmark: Map3DLandmarkRegistration, frame: RealWorldFrame) {
        guard let station = landmark.station, let rail = station.railHeight, rail > Map3DRealTrains.viaductHeight else { return nil }
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), metre = Map3DScene.Builder.metre
        id = landmark.id
        x = place.x / metre
        y = place.y / metre
        middleX = x + Double(station.middle.x)
        middleY = y - Double(station.middle.y)
        halfX = Double(landmark.size.x) / 2
        halfY = Double(landmark.size.y) / 2
        self.rail = Double(rail)
        sink = Double(landmark.sink)
        base = Double(landmark.baseHeight)
        ceiling = station.maxRailAboveGround.map(Double.init)
    }
}

extension Map3DScene.Builder {
    /// Decision 2424: the levels the registry's stations ask of `tracks`
    /// round the region: those whose level or way back a window of a track
    /// laid for it (``Map3DRealTrains/window``) may reach. `boxes` are the
    /// tracks' on the map, when known (decision 876).
    func stationLevels(of tracks: RealRailTracks, frame: RealWorldFrame, boxes: [Map3DSharedBuild.Box]? = nil,
                       landmarks: [Map3DLandmarkRegistration]) -> Map3DStationLevels {
        let out = Map3DRealTrains.margin + Map3DRealTrains.window * 1_000, metre = Self.metre
        let sites = landmarks.compactMap { landmark in Map3DStationLevels.Site(landmark, frame: frame) }.filter { site in
            let reach = out + max(site.halfX, site.halfY) + Map3DStationLevels.highSpeedRamp
            return site.x >= region.minX / metre - reach && site.x <= region.maxX / metre + reach
                && site.y >= region.minY / metre - reach && site.y <= region.maxY / metre + reach
        }
        guard !sites.isEmpty else { return Map3DStationLevels(sites: [], lines: [], ground: { _, _ in 0 }) }
        func onMap(_ track: RealRailTracks.Track) -> [(x: Double, y: Double)] {
            track.points.map { point in
                let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                return (at.x, at.y)
            }
        }
        // The tracks with a piece near one of them: most are another town's.
        let lines = tracks.tracks.enumerated().compactMap { number, track -> (number: Int, line: Map3DStationLevels.Line)? in
            let box = boxes?[number] ?? Map3DSharedBuild.Box(onMap(track))
            guard sites.contains(where: { site in
                let reach = max(site.halfX, site.halfY) + Map3DStationLevels.margin + Map3DStationLevels.highSpeedRamp
                return box.meets(minX: (site.middleX - reach) * metre, minY: (site.middleY - reach) * metre,
                                 maxX: (site.middleX + reach) * metre, maxY: (site.middleY + reach) * metre)
            }) else { return nil }
            let points = onMap(track)
            // Decision 2254: a high-speed station's track at its own height.
            let stations = track.kind == .tunnel ? [] : HighSpeedStationHeights.placed(in: frame, system: track.system)
            let heights = stations.isEmpty ? track.heights : zip(points, track.heights).map { at, height in
                height <= 0 ? height : HighSpeedStationHeights.raised(height, near: stations.map {
                    ((WorldVector(x: at.x, y: at.y) - $0.place).length / metre, $0.track)
                })
            }
            return (number, Map3DStationLevels.Line(system: track.system, isTunnel: track.kind == .tunnel, points: points.map { ($0.x / metre, $0.y / metre) },
                                                    heights: heights, nodes: track.points.map { Map3DStationLevels.Node(latitude: $0.latitude, longitude: $0.longitude) }))
        }
        var corners: [Map3DScene.ChunkKey: Double] = [:]
        return Map3DStationLevels(sites: sites, lines: lines) { x, y in mapGround(x: x * metre, y: y * metre, corners: &corners) }
    }

    /// Decision 2424: the drawn ground's height at world point (`x`, `y`),
    /// metres, as ``drawnGround(x:z:)`` is with none of the player's track
    /// and no site levelled near: levelled as decision 737 levels it, and
    /// the same whatever the region and whatever the player lays. `corners`
    /// keeps the grid's corners read.
    private func mapGround(x: Double, y: Double, corners: inout [Map3DScene.ChunkKey: Double]) -> Double {
        let cell = Double(Land.cellLength)
        let column = Int((x / cell).rounded(.down)), row = Int((y / cell).rounded(.down))
        let fx = x / cell - Double(column), fy = y / cell - Double(row)
        func corner(_ row: Int, _ column: Int) -> Double {
            let key = Map3DScene.ChunkKey(column: column, row: row)
            if let known = corners[key] { return known }
            let found = Double(mapCorner(row: row, column: column))
            corners[key] = found
            return found
        }
        let a = corner(row, column), b = corner(row + 1, column), c = corner(row + 1, column + 1), d = corner(row, column + 1)
        return fy >= fx ? a + fx * (c - b) + fy * (b - a) : a + fx * (d - a) + fy * (c - d)
    }

    private func mapCorner(row: Int, column: Int) -> Float {
        guard let levelling, !Map3DLevelledGround.holds(row: row, column: column, held: [], terraced: [], lastRow: levelling.lastRow,
                                                        lastColumn: levelling.lastColumn, wet: levelling.isWet) else {
            return steadyCorner(row: row, column: column)
        }
        return Map3DLevelledGround.levelled(row: row, column: column, fixed: Map3DFixedLevels(), raw: levelling.rawCorner, wet: levelling.isWet)
    }
}
