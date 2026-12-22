import GameCore

// TERMINAL-DOUBLE-THROAT (decision 1835): how a real terminal's tracks
// come together, as data. Every end of a line bought was laid with all its
// platform tracks on one ladder off the first main track, the second main
// track leaving the first past it, so both ways shared one track into the
// station. The ends whose real throat has two tracks are listed by region
// (``RealLineTerminalThroatsTaiwan`` and its fellows), one entry an end;
// an end with no entry is laid as it always was.
//
// An entry names every platform track and the main track it belongs to.
// There is no default: a train stopped on the wrong main track's side
// holds the throat against the trains the other way, which is what stood
// both Shinkansen still at Hakata (decision 1279).
//
// Rules and geometry only: the purchase (``RealLineLaying``) lays them.
// The scissors crossover's length is the four-track engine's
// (``QuadGeometry/scissorsLength(spacing:radius:)``) and its shape the
// track tool's (``ScissorsPlan``): four halves and a diamond, each half
// joined to its own diagonal's other half alone.

/// The throat of one end of a real line.
struct RealLineTerminalThroat: Hashable, Sendable {
    /// One of the line's two main tracks, as the purchase lays them.
    enum Main: Hashable, Sendable {
        /// The one the line is measured along.
        case first
        /// The one beside it on the left going up the line
        /// (``HighSpeedDemo/trackOffset``).
        case second
    }

    /// The track past the platforms.
    enum Tail: Hashable, Sendable {
        /// None: every track ends at its platform.
        case none
        /// One track, which all the station's tracks come together onto.
        case single
    }

    enum Form: Hashable, Sendable {
        /// Both main tracks run in from the line to the platforms, over a
        /// scissors crossover short of them.
        case scissors(tail: Tail)
        /// Both main tracks run on past the station, for the line that
        /// joins them there (Hakata, Shin-Osaka), the loops on the second
        /// track's side leaving that one there and a crossover between the
        /// two; on the line's side all its tracks are on one ladder, as an
        /// end with no entry's.
        case bothTracksRunOnPast
        /// The real line reaches it on one track: its platform tracks are
        /// laid as listed, on one ladder. Where the double track ends
        /// short of it is the line's ``RealLineTrackProfile``'s to say, a
        /// place between two stations too (``TrackSegmentSpec/End``).
        case single
    }

    /// A track with a platform.
    struct PlatformTrack: Hashable, Sendable {
        /// Its real number.
        let name: String
        /// How far it stands from the first main track, metres: positive
        /// on the right going up the line.
        let offset: Double
        /// How deep in the ladder it leaves its main track, 1 the nearest
        /// the platforms (``RealLineLayout/reach(level:)``); 0 the first
        /// main track itself.
        let level: Int
        /// The main track it belongs to: is, or leaves.
        let main: Main

        init(_ name: String, offset: Double, level: Int, main: Main) {
            self.name = name
            self.offset = offset
            self.level = level
            self.main = main
        }
    }

    /// The line, as it is sold (``RealBranchLine/id``).
    let line: String
    /// The end, by its name in the timetable.
    let stop: String
    let form: Form
    /// Every track with a platform, the first main track's first, then
    /// from the platforms out.
    let tracks: [PlatformTrack]

    /// The second main track's offset, metres.
    static let secondOffset = -HighSpeedDemo.trackOffset / RealLineAcquisition.metre
}

// MARK: - The tables

extension RealLineTerminalThroat {
    /// Every end listed, region by region.
    static let declared = RealLineTerminalThroatsTaiwan.throats + RealLineTerminalThroatsKyushu.throats + RealLineTerminalThroatsKansai.throats
        + RealLineTerminalThroatsHongKong.throats + RealLineTerminalThroatsLapland.throats

    /// The track profiles the regions give beside their throats
    /// (``RealLineTrackProfile/declared``).
    static let profiles = RealLineTerminalThroatsTaiwan.profiles + RealLineTerminalThroatsKyushu.profiles + RealLineTerminalThroatsKansai.profiles
        + RealLineTerminalThroatsHongKong.profiles + RealLineTerminalThroatsLapland.profiles

    /// The throats of the ends of `line` laid along `stops`, by the stop's
    /// index, among `throats`: none at a first stop on another line's
    /// track (`joined`), nor on a ring.
    static func ends(of line: RealBranchLine, stops: [String], joined: Bool, among throats: [RealLineTerminalThroat]) -> [Int: RealLineTerminalThroat] {
        guard !line.isRing, stops.count > 1, let first = stops.first, let last = stops.last else { return [:] }
        var ends: [Int: RealLineTerminalThroat] = [:]
        for throat in throats where throat.line == line.id {
            if throat.stop == first {
                if !joined { ends[0] = throat }
            } else if throat.stop == last, !(joined && throat.form == .bothTracksRunOnPast) {
                ends[stops.count - 1] = throat
            }
        }
        return ends
    }
}

// MARK: - What an entry says

extension RealLineTerminalThroat {
    /// What is wrong with an entry.
    enum Issue: Hashable, Sendable {
        /// Not one track of the first main track's own, at 0.
        case firstMain
        /// A double throat without one track of the second main track's
        /// own beside the first, or a single one with a track of it.
        case secondMain
        /// A track that belongs to a main track with the other main track
        /// between them: its trains would cross that one on the flat.
        case wrongSide(String)
        /// Two tracks nearer than GameCore lets two tracks lie.
        case tooClose(String, String)
        /// A track on one side no deeper in the ladder than the one
        /// inside it: the two would cross.
        case notDeeper(String)
        /// Two tracks of one name.
        case duplicate(String)
        /// The line comes to it on another number of main tracks.
        case approach(Int)
    }

    /// The least two tracks' middles may stand apart, metres.
    static let leastSpacing = 4.0

    /// What is wrong with it; empty for an entry that can be laid. With
    /// `approach`, the main tracks the line comes to it on
    /// (``RealBranchLine/tracksAtEnds(stops:)``).
    func issues(approach: Int? = nil) -> [Issue] {
        var issues: [Issue] = []
        if tracks.filter({ $0.offset == 0 }) != tracks.filter({ $0.level == 0 }) || tracks.filter({ $0.offset == 0 && $0.main == .first }).count != 1
            || tracks.first?.offset != 0 {
            issues.append(.firstMain)
        }
        let isDouble = form != .single
        let seconds = tracks.filter { $0.offset == Self.secondOffset && $0.main == .second }
        if isDouble ? seconds.count != 1 : tracks.contains(where: { $0.main == .second }) { issues.append(.secondMain) }
        for track in tracks where isDouble && (track.main == .second) != (track.offset < 0) { issues.append(.wrongSide(track.name)) }
        let across = tracks.sorted { $0.offset < $1.offset }
        for (left, right) in zip(across, across.dropFirst()) {
            if right.offset - left.offset < Self.leastSpacing { issues.append(.tooClose(left.name, right.name)) }
        }
        for side in [across.filter { $0.offset > 0 }, across.filter { $0.offset < 0 }.reversed()] {
            for (inner, outer) in zip(side, side.dropFirst()) where outer.level <= inner.level { issues.append(.notDeeper(outer.name)) }
        }
        for (index, track) in tracks.enumerated() where tracks[..<index].contains(where: { $0.name == track.name }) { issues.append(.duplicate(track.name)) }
        if let approach, isDouble != (approach >= 2) { issues.append(.approach(approach)) }
        return issues
    }

    /// Its tracks beside the first, as an end's ladder names them
    /// (``RealBranchLine/realLoops(system:network:name:end:)``).
    var sides: [(Double, Int, Bool)] {
        tracks.filter { $0.offset != 0 }.map { ($0.offset * RealLineAcquisition.metre, $0.level, false) }
    }

    /// The second main track's level, and the other tracks beside the two,
    /// each at its offset from the main track it belongs to and whether
    /// that is the second; `nil` for an end reached on one track.
    var attached: (second: Int, loops: [(Double, Int, Bool)])? {
        guard form != .single, let second = tracks.first(where: { $0.offset == Self.secondOffset }) else { return nil }
        return (second.level, tracks.filter { $0.offset != 0 && $0 != second }.map { track in
            let offset = track.offset * RealLineAcquisition.metre
            return (track.main == .second ? offset + HighSpeedDemo.trackOffset : offset, track.level, track.main == .second)
        })
    }

    /// The track past the platforms of an end both main tracks run into;
    /// `nil` for any other form.
    var scissorsTail: Tail? {
        if case .scissors(let tail) = form { return tail }
        return nil
    }
}

// MARK: - The scissors throat's plan

extension RealLineTerminalThroat {
    /// Where along the line's way the parts of a scissors throat lie.
    struct Plan: Hashable, Sendable {
        /// Whether it is the line's first stop's.
        let atStart: Bool
        let tail: Tail
        /// The middle of its platforms.
        let middle: Double
        /// The stretch its station's tracks stand along, from the last
        /// turnout on one side to the last on the other.
        let station: ClosedRange<Double>
        /// Its crossover, from the first track's place to the second's.
        let scissors: ClosedRange<Double>
        /// Where the second main track comes onto the first past the
        /// station, and over how long; `nil` where it ends at its platform.
        let join: (at: Double, ramp: Double)?

        static func == (a: Plan, b: Plan) -> Bool {
            a.atStart == b.atStart && a.tail == b.tail && a.middle == b.middle && a.station == b.station && a.scissors == b.scissors && a.join?.at == b.join?.at
                && a.join?.ramp == b.join?.ramp
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(atStart)
            hasher.combine(station)
            hasher.combine(scissors)
        }

        /// The station and its crossover, which stand level.
        var level: ClosedRange<Double> {
            min(station.lowerBound, scissors.lowerBound)...max(station.upperBound, scissors.upperBound)
        }

        /// Its throat: from its platforms out over the crossover, the way
        /// its trains come and go. Not the side past the platforms, whose
        /// nodes keep a train standing at one clear of the others' tracks
        /// as they come together there.
        var throat: ClosedRange<Double> { min(middle, scissors.lowerBound)...max(middle, scissors.upperBound) }

        /// The distances the first track has a node at for it.
        var forced: [Double] { [station.lowerBound, station.upperBound, scissors.lowerBound, scissors.upperBound] + (join.map { [$0.at] } ?? []) }

        /// The first track's track a loop of the second track's comes onto
        /// at the side `join` is on (``WorldPath/offset(from:to:by:ramp:from:open:endBase:startBase:)``).
        var startBase: Double? { join != nil && atStart ? 0 : nil }
        var endBase: Double? { join != nil && !atStart ? 0 : nil }
    }

    /// How long the crossover is: the four-track engine's, for the main
    /// tracks' spacing.
    static let scissorsLength = QuadGeometry.scissorsLength(spacing: HighSpeedDemo.trackOffset, radius: QuadGeometry.crossoverRadius)

    /// The throat laid round a station `at` along a way `length` long, its
    /// platforms `half` either side of it, its loops as `layout` has them,
    /// `gap` between the last loop's turnout and the crossover; `nil` for
    /// a form with no crossover.
    func plan(at: Double, half: Double, length: Double, layout: RealLineLayout, atStart: Bool, gap: Double) -> Plan? {
        guard let tail = scissorsTail, let attached else { return nil }
        let platform = half + RealWorldDemo.platformMargin
        let deepest = attached.loops.map(\.1).max()
        let inward = deepest.map(layout.reach(level:)) ?? platform
        let outward = tail == .none ? .infinity : layout.reach(level: max(deepest ?? 0, attached.second))
        let near = at + (atStart ? inward : -inward), clear = near + (deepest == nil ? 0 : atStart ? gap : -gap)
        let far = clear + (atStart ? Self.scissorsLength : -Self.scissorsLength)
        let station = atStart ? max(0, at - outward)...near : near...min(length, at + outward)
        let reach = layout.reach(level: attached.second)
        return Plan(
            atStart: atStart, tail: tail, middle: at, station: station, scissors: min(clear, far)...max(clear, far),
            join: tail == .none ? nil : (atStart ? at - reach : at + reach, layout.ramp(level: attached.second))
        )
    }

    /// The deepest level of its ladder.
    var deepest: Int { tracks.map(\.level).max() ?? 0 }

    /// The two diagonals of a scissors crossover between the nodes `low`
    /// and `high` of two tracks side by side, each a piece of two halves
    /// that crosses the other at the diamond between them. `first` and
    /// `second` are each track's node there and its way up the line.
    static func diagonals(
        first: (low: Corner, high: Corner), second: (low: Corner, high: Corner), distances: (Double, Double), structure: TrackStructure
    ) -> [RealLineAcquisition.Piece] {
        let handle = (distances.1 - distances.0) / 3
        // A cubic from `from` to `to`, cut in two at its middle.
        func halves(_ from: Corner, _ to: Corner) -> (out: WorldVector, middle: WorldVector, before: WorldVector, after: WorldVector, back: WorldVector) {
            let a = WorldVector(from.position.plan), d = WorldVector(to.position.plan)
            let b = a + from.way * handle, c = d - to.way * handle
            let ab = (a + b) * 0.5, bc = (b + c) * 0.5, cd = (c + d) * 0.5
            let before = (ab + bc) * 0.5, after = (bc + cd) * 0.5
            return (ab, (before + after) * 0.5, before, after, cd)
        }
        let one = halves(first.low, second.high), other = halves(second.low, first.high)
        let heights = [first.low, first.high, second.low, second.high].map(\.position.z)
        let middle = ((one.middle + other.middle) * 0.5).coordinate(z: heights.reduce(0, +) / Int64(heights.count))
        let at = WorldVector(middle.plan), half = (distances.0 + distances.1) / 2
        return [(first.low, one, second.high), (second.low, other, first.high)].enumerated().map { index, diagonal in
            let (from, cut, to) = diagonal, moved = at - cut.middle
            let nodes = [from.position, middle, to.position]
            let curves: [TrackCurve] = [.cubic(cut.out.plan, (cut.before + moved).plan), .cubic((cut.after + moved).plan, cut.back.plan)]
            let ground = curves.indices.flatMap { half -> [PlanPoint] in
                let surveyed = TrackGeometry(from: nodes[half], to: nodes[half + 1], curve: curves[half]).map(NetworkBuilding.groundCover(of:)) ?? []
                return [nodes[half].plan, nodes[half + 1].plan] + surveyed
            }
            var piece = RealLineAcquisition.Piece(
                nodes: nodes, start: from.at, end: to.at, curves: curves, distances: [distances.0, half, distances.1], structure: structure,
                together: true, ground: ground
            )
            // The second diagonal's middle is the first's: the diamond.
            if index == 1 { piece.crossings = [1] }
            return piece
        }
    }

    /// A crossover's corner: a node of a track, where it stands and the way
    /// the track runs there, up the line.
    struct Corner {
        let at: RealLineAcquisition.NodeAt
        let position: WorldCoordinate
        let way: WorldVector
    }
}

// MARK: - Nothing but turnouts in the throat

extension RealLineTerminalThroat {
    /// How far a track may move when a node of it is taken out.
    static let pruningTolerance = 0.25 * RealLineAcquisition.metre

    /// `pieces` without the nodes of the two main tracks (the pieces
    /// `mains`) inside one of `stretches`, ends left out, that only join
    /// one edge to the next: a node a turnout of the other track or a cut
    /// of the plan put there. Under traffic control each is a block's
    /// boundary a train may be held at, across the ways of the others. One
    /// stays where the track would move by more than ``pruningTolerance``,
    /// where two edges are carried differently, or where a piece names its
    /// own nodes otherwise.
    static func pruned(_ pieces: [RealLineAcquisition.Piece], mains: [Int], in stretches: [ClosedRange<Double>]) -> [RealLineAcquisition.Piece] {
        var pieces = pieces
        for main in mains where pieces.indices.contains(main) {
            let piece = pieces[main]
            guard piece.folds == nil, piece.gaps == nil, piece.crossings == nil, piece.curves.count > 1 else { continue }
            let named = Set(pieces.flatMap { [$0.start, $0.end].compactMap(\.self) }.filter { $0.piece == main }.map(\.node))
            var kept = [0], curves: [TrackCurve] = [], structures: [TrackStructure] = []
            for edge in piece.curves.indices {
                let node = kept[kept.count - 1], next = edge + 1, distance = piece.distances[edge]
                let droppable = edge > 0 && !named.contains(edge)
                    && stretches.contains { $0.lowerBound + 1 < distance && distance < $0.upperBound - 1 }
                if droppable, let before = curves.last, structures[structures.count - 1] == piece.structure(ofEdge: edge),
                   let merged = merged(from: piece.nodes[node], before, piece.nodes[edge], piece.curves[edge], to: piece.nodes[next]) {
                    curves[curves.count - 1] = merged
                } else {
                    if edge > 0 { kept.append(edge) }
                    curves.append(piece.curves[edge])
                    structures.append(piece.structure(ofEdge: edge))
                }
            }
            kept.append(piece.nodes.count - 1)
            guard kept.count < piece.nodes.count else { continue }
            var shorter = RealLineAcquisition.Piece(
                nodes: kept.map { piece.nodes[$0] }, start: piece.start, end: piece.end, curves: curves, distances: kept.map { piece.distances[$0] },
                structure: piece.structure, together: piece.together, ground: piece.ground, startsOnTrack: piece.startsOnTrack
            )
            if piece.structures != nil { shorter.structures = structures }
            shorter.mountain = piece.mountain
            pieces[main] = shorter
            let place = Dictionary(uniqueKeysWithValues: kept.enumerated().map { ($0.element, $0.offset) })
            func moved(_ at: RealLineAcquisition.NodeAt?) -> RealLineAcquisition.NodeAt? {
                guard let at, at.piece == main, let node = place[at.node] else { return at }
                return RealLineAcquisition.NodeAt(piece: main, node: node)
            }
            for index in pieces.indices {
                let start = moved(pieces[index].start), end = moved(pieces[index].end)
                if start != pieces[index].start || end != pieces[index].end { pieces[index] = pieces[index].with(start: start, end: end) }
            }
        }
        return pieces
    }

    /// One edge in place of two that meet at `middle`, or `nil` where it
    /// strays from them or is longer than the plan's edges are.
    private static func merged(from: WorldCoordinate, _ first: TrackCurve, _ middle: WorldCoordinate, _ second: TrackCurve, to: WorldCoordinate) -> TrackCurve? {
        guard case .cubic(let c1, _) = first, case .cubic(_, let c2) = second,
              let one = TrackGeometry(from: from, to: middle, curve: first), let other = TrackGeometry(from: middle, to: to, curve: second),
              Double(one.length + other.length) <= RealWorldDemo.longestEdge else { return nil }
        let a = WorldVector(from.plan), d = WorldVector(to.plan), handle = Double(one.length + other.length) / 3
        let curve = TrackCurve.cubic((a + (WorldVector(c1) - a).unit * handle).plan, (d - (d - WorldVector(c2)).unit * handle).plan)
        guard let whole = TrackGeometry(from: from, to: to, curve: curve) else { return nil }
        let path = WorldPath(whole.points.map { WorldVector($0.plan) })
        let strays = (one.points + other.points).contains { path.nearest(WorldVector($0.plan)).away > pruningTolerance }
        // The heights too: the one edge runs evenly from end to end.
        let share = Double(one.length) / Double(one.length + other.length)
        let level = Double(from.z) + Double(to.z - from.z) * share
        return strays || abs(level - Double(middle.z)) > pruningTolerance ? nil : curve
    }
}
