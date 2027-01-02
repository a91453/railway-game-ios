import GameCore

// Decision 2574 (a player: "can a double track use a different track out
// and back? Turning round, the trains still run on the same one"). GameCore
// keeps trains to their side of a double track (decision 202; to the right
// for lines keeping right, decision 564), but only where a train leaving a
// station can change over to that side. Decision 571 laid one crossover at
// each end, from the track tapped, so at one of a line's two ends it went
// the wrong way for a train leaving, which then ran back on the track it
// had come by.
//
// So a station's end gets two crossovers, one each way: the one a leaving
// train takes over to the side it keeps to, and the other, which lets an
// arriving train into either platform. Where there is room for one only, it
// is the first. Each is a ``PlayerCommand/TrackStretch``, as decision 571's
// was, so commands and logs are written as before (why not an X:
// `docs/decisions/2574.md`).
//
// The arriving trains' lies nearer the station. The other way about, a
// train let over to the second platform runs, between the two, along the
// track the others leave by, against them: GameCore never grants that
// (decision 57), and two trains under simple rules stood deadlocked all day
// (1,060 minutes, measured on 3 km). Where a station has the leaving
// trains' already, close to it, the new one starts from the switch it ends
// at, with nothing between them.
//
// What an end has already is read by walking both tracks out from the
// station: the crossovers between the two, other switches, the next
// station's platform and where the track ends.

/// Which way a crossover takes a train leaving the station past whose end
/// it lies.
enum StationCrossoverWay: Hashable, Sendable {
    /// From the right-hand track over to the left one.
    case toLeft
    /// From the left-hand track over to the right one.
    case toRight

    var other: StationCrossoverWay { self == .toLeft ? .toRight : .toLeft }
}

/// A track of a double line followed out from a station, each piece and
/// switch with how far out it lies.
struct StationTrackWalk {
    struct Piece {
        let traversal: TrackTraversal
        /// How far out it begins: negative for the piece the walk starts on.
        let start: Int64
        let length: Int64
    }

    struct Switch {
        let node: TrackNodeID
        let distance: Int64
        /// The ways on that leave the track walked; empty where another
        /// track joins it from ahead.
        let branches: [TrackTraversal]
    }

    var pieces: [Piece] = []
    var switches: [Switch] = []
    /// How far out the first platform of another station begins.
    var platform: Int64?
    /// How far out the track ends, when it does.
    var end: Int64?

    /// The same walk counted from `distance` further back.
    func counted(from distance: Int64) -> StationTrackWalk {
        StationTrackWalk(
            pieces: pieces.map { Piece(traversal: $0.traversal, start: $0.start + distance, length: $0.length) },
            switches: switches.map { Switch(node: $0.node, distance: $0.distance + distance, branches: $0.branches) },
            platform: platform.map { $0 + distance }, end: end.map { $0 + distance }
        )
    }
}

/// What lies past one end of a station on both tracks of a double line.
struct StationEndTracks {
    struct Crossover {
        let way: StationCrossoverWay
        /// How far out its two switches lie, and the outer one.
        let near: Int64
        let far: Int64
        let farNode: TrackNodeID
        let edges: [TrackEdgeID]

        var middle: Int64 { (near + far) / 2 }
    }

    /// The track round about, to look for the track beside in.
    let edges: [TrackEdge]
    let track: StationTrackWalk
    let beside: StationTrackWalk
    /// The way a crossover from ``track`` over to ``beside`` takes a train.
    let toBeside: StationCrossoverWay
    /// Every crossover between the two tracks as far as they were walked.
    let crossovers: [Crossover]
    /// How far out the switches of ``track`` lie that are in none of them.
    let otherSwitches: [Int64]

    /// How far out the next station's platform begins on either track.
    var next: Int64? { [track.platform, beside.platform].compactMap { $0 }.min() }

    /// Whether something `distance` out belongs to this end: within
    /// `reach`, and nearer this station than the next.
    func isOwn(_ distance: Int64, within reach: Int64) -> Bool {
        distance <= reach && next.map { 2 * distance < $0 } ?? true
    }

    /// The crossovers this end has, within ``DoubleTrack/stationCrossoverReach``.
    var own: [Crossover] { crossovers.filter { isOwn($0.middle, within: DoubleTrack.stationCrossoverReach) } }

    /// The ways this end should have a crossover for, `leaving` the way a
    /// train leaving takes. None where another switch stands (a junction's,
    /// a passing loop's, as decision 571), and only one where a train would
    /// have no use for both: past the station one track may end, and then
    /// one crossover joins all there is.
    func wanted(leaving: StationCrossoverWay) -> Set<StationCrossoverWay> {
        let reach = DoubleTrack.stationCrossoverReach
        guard !otherSwitches.contains(where: { isOwn($0, within: reach) }) else { return [] }
        func ends(_ walk: StationTrackWalk) -> Bool { next == nil && walk.end.map { $0 <= reach } ?? false }
        return switch (ends(track), ends(beside)) {
        case (false, false): [leaving, leaving.other]
        case (true, true): own.isEmpty ? [leaving, leaving.other] : []
        // The track walked ends: over to the one beside, which runs on.
        case (true, false): [toBeside]
        case (false, true): [toBeside.other]
        }
    }

    /// Whether crossovers as far as `distance` out leave the next
    /// station room for one of its own; where there is none yet but the
    /// track ends, a station with a platform `length` long is thought of
    /// there.
    func leavesRoom(past distance: Int64, platform length: Int64) -> Bool {
        let nextHasOne = next != nil && crossovers.contains { !isOwn($0.middle, within: .max) }
        guard !nextHasOne, let limit = next ?? track.end.map({ $0 - length }) else { return true }
        return distance + 2 * DoubleTrack.crossoverMargin + DoubleTrack.crossoverReach <= limit
    }
}

/// A crossover laid past an end of a station.
struct LaidStationCrossover {
    /// The end of the platform along its edge.
    let forward: Bool
    /// Whether that end had one the other way already.
    let completes: Bool
    let stretch: PlayerCommand.TrackStretch
}

extension DoubleTrack {
    /// How far past a switch its ways on are compared, to tell the track
    /// from a crossover: half a crossover's reach.
    static let switchSample: Int64 = crossoverReach / 2
    /// The most pieces of track a crossover is made of: an X's two halves,
    /// and a few plain joints.
    static let crossoverPieces = 6
}

extension GameWorld {
    /// Whether the map's trains keep to the right on double track: in
    /// Finland (decision 564's VR lines). Taiwan, Hong Kong and Japan run
    /// on the left.
    var runsOnTheRight: Bool {
        geoAnchor.map(CountryLookup.country(at:)).map(Self.rightHandCountries.contains) ?? false
    }

    static let rightHandCountries: Set<String> = ["FI"]

    /// The edges whose box comes within `radius` of `point`.
    func edges(near point: PlanPoint, within radius: Int64) -> [TrackEdge] {
        network.edges.filter { edge in
            guard let from = network.node(edge.from)?.position.plan, let to = network.node(edge.to)?.position.plan else { return false }
            var corners = [from, to]
            if case .cubic(let c1, let c2) = edge.curve { corners += [c1, c2] }
            let xs = corners.map(\.x), ys = corners.map(\.y)
            return point.x >= xs.min()! - radius && point.x <= xs.max()! + radius && point.y >= ys.min()! - radius && point.y <= ys.max()! + radius
        }
    }

    /// Whether every line of station `id` keeps to the right, as GameCore
    /// asks it for the way there; `nil` where no line has it.
    func linesKeepRight(at id: StationID) -> Bool? {
        let serving = lines.filter { $0.stops.contains(id) || $0.depots.contains(id) }
        return serving.isEmpty ? nil : serving.allSatisfy(\.keepsRight)
    }
}

extension GameSession {
    /// The way a train leaving crosses over to the side it keeps to: by
    /// the station's own lines, else the next station's along the track,
    /// else the country's.
    func leavingWay(from id: StationID?, next: StationID?, in world: GameWorld) -> StationCrossoverWay {
        let right = id.flatMap(world.linesKeepRight(at:)) ?? next.flatMap(world.linesKeepRight(at:)) ?? world.runsOnTheRight
        return right ? .toRight : .toLeft
    }

    /// Follows the track on `edge` from `distance` along it, the `forward`
    /// way, for `limit`, past each switch along the track that keeps the
    /// one beside it at its side; stops at the first platform of a station
    /// other than `station`.
    func walkTrack(
        from edge: TrackEdgeID, at distance: Int64, forward: Bool, limit: Int64, station: StationID?, in world: GameWorld, among edges: [TrackEdge]
    ) -> StationTrackWalk {
        var walk = StationTrackWalk()
        guard let first = world.network.edge(edge) else { return walk }
        var traversal = TrackTraversal(edge: edge, direction: forward ? .forward : .backward)
        var start = forward ? -distance : distance - first.length
        var seen: Set<TrackEdgeID> = []
        while start <= limit, seen.insert(traversal.edge).inserted, let current = world.network.edge(traversal.edge) {
            walk.pieces.append(StationTrackWalk.Piece(traversal: traversal, start: start, length: current.length))
            let ahead = world.network.platforms(on: traversal.edge).filter { $0.station != station }
                .map { start + (traversal.direction == .forward ? $0.start : current.length - $0.end) }.filter { $0 >= 0 }
            if let found = ahead.min() {
                walk.platform = found
                return walk
            }
            start += current.length
            let node = current.end(of: traversal.direction)
            let ways = world.transitions(after: traversal)
            guard !ways.isEmpty, let ends = world.network.node(node)?.ends else {
                walk.end = start
                return walk
            }
            let on = ways.count == 1 ? ways[0] : mainWay(of: ways, in: world, among: edges)
            if ends.count >= 3 {
                walk.switches.append(StationTrackWalk.Switch(node: node, distance: start, branches: ways.filter { $0 != on }))
            }
            traversal = on
        }
        return walk
    }

    /// Of the `ways` on past a switch, the one the double track takes: the
    /// one with a track beside it a little way on, the farther from it
    /// where more have one (a crossover has left its track by then and not
    /// yet reached the other); the first where none has.
    private func mainWay(of ways: [TrackTraversal], in world: GameWorld, among edges: [TrackEdge]) -> TrackTraversal {
        var best: (way: TrackTraversal, squared: Int64)?
        for way in ways {
            guard let geometry = world.trackGeometry(of: way.edge) else { continue }
            let out = min(DoubleTrack.switchSample, geometry.length / 2)
            let here = geometry.location(at: way.direction == .forward ? out : geometry.length - out).position.plan
            guard let beside = trackBeside(way.edge, near: here, in: world, among: edges)?.beside,
                  let there = world.trackGeometry(of: beside.edge)?.location(at: beside.distance).position.plan else { continue }
            let dx = there.x - here.x, dy = there.y - here.y
            let squared = dx * dx + dy * dy
            if squared > best?.squared ?? -1 { best = (way, squared) }
        }
        return best?.way ?? ways[0]
    }

    /// What lies past the `forward` end of `stretch` (a platform of
    /// `station`, or where one would go) on its track and the one beside
    /// it, from `offset` past the end on; `nil` where no track runs beside
    /// it there. Walked twice ``DoubleTrack/stationCrossoverReach`` out, so
    /// that the next station is seen whose crossovers lie within it.
    func stationEndTracks(
        of stretch: (edge: TrackEdgeID, start: Int64, end: Int64), forward: Bool, from offset: Int64 = 0, station: StationID?, in world: GameWorld
    ) -> StationEndTracks? {
        let limit = 2 * DoubleTrack.stationCrossoverReach
        guard let platform = world.trackGeometry(of: stretch.edge) else { return nil }
        let near = world.edges(near: platform.location(at: forward ? stretch.end : stretch.start).position.plan, within: limit + DoubleTrack.stationThroat)
        var track = walkTrack(
            from: stretch.edge, at: forward ? stretch.end : stretch.start, forward: forward, limit: limit, station: station, in: world, among: near
        )
        // The track beside, found a little way past where the walk counts from.
        let out = offset + DoubleTrack.besideInset
        guard let piece = track.pieces.first(where: { $0.start <= out && out < $0.start + $0.length }) ?? track.pieces.first,
              let geometry = world.trackGeometry(of: piece.traversal.edge) else { return nil }
        let along = piece.traversal.direction == .forward
        let place = min(max(1, along ? out - piece.start : piece.length - (out - piece.start)), geometry.length - 1)
        let here = geometry.location(at: place)
        guard let beside = trackBeside(piece.traversal.edge, near: here.position.plan, in: world, among: near)?.beside,
              let other = world.trackGeometry(of: beside.edge) else { return nil }
        let there = other.location(at: beside.distance)
        // The ways the two edges run may differ.
        let same = Double(here.direction.dx) * Double(there.direction.dx) + Double(here.direction.dy) * Double(there.direction.dy) > 0
        let besideForward = same == along
        // Both walks count from the platform's end, which may lie before
        // the edge found beside begins.
        let found = min(out, piece.start + piece.length - 1)
        let back = min(found, besideForward ? beside.distance : other.length - beside.distance)
        var second = walkTrack(
            from: beside.edge, at: besideForward ? beside.distance - back : beside.distance + back,
            forward: besideForward, limit: limit, station: station, in: world, among: near
        ).counted(from: found - back)
        track.switches.removeAll { $0.distance <= offset }
        second.switches.removeAll { $0.distance <= offset }

        // x grows east and y south: the track beside lies to the left where
        // the cross product of the way out and the way over is negative.
        let wayX = Double(along ? here.direction.dx : -here.direction.dx), wayY = Double(along ? here.direction.dy : -here.direction.dy)
        let over = (Double(there.position.x - here.position.x), Double(there.position.y - here.position.y))
        let toBeside: StationCrossoverWay = wayX * over.1 - wayY * over.0 < 0 ? .toLeft : .toRight

        var crossovers: [StationEndTracks.Crossover] = []
        var joined: Set<TrackNodeID> = []
        for (from, to, way) in [(track, second, toBeside), (second, track, toBeside.other)] {
            let ends = Dictionary(to.switches.map { ($0.node, $0.distance) }, uniquingKeysWith: { first, _ in first })
            for place in from.switches {
                for branch in place.branches {
                    guard let (edges, node) = crossoverChain(along: branch, to: Set(ends.keys), in: world), let far = ends[node] else { continue }
                    crossovers.append(StationEndTracks.Crossover(way: way, near: place.distance, far: far, farNode: node, edges: edges))
                    joined.formUnion([place.node, node])
                }
            }
        }
        return StationEndTracks(
            edges: near, track: track, beside: second, toBeside: toBeside, crossovers: crossovers,
            otherSwitches: track.switches.filter { !joined.contains($0.node) }.map(\.distance)
        )
    }

    /// The pieces from `first` on, by plain joints and diamonds, to one of
    /// `nodes`; `nil` where another switch comes first, or none does.
    private func crossoverChain(along first: TrackTraversal, to nodes: Set<TrackNodeID>, in world: GameWorld) -> (edges: [TrackEdgeID], node: TrackNodeID)? {
        var edges: [TrackEdgeID] = []
        var way = first
        for _ in 0..<DoubleTrack.crossoverPieces {
            guard let edge = world.network.edge(way.edge) else { return nil }
            edges.append(way.edge)
            let node = edge.end(of: way.direction)
            if nodes.contains(node) { return (edges, node) }
            let ways = world.transitions(after: way)
            guard ways.count == 1 else { return nil }
            way = ways[0]
        }
        return nil
    }

    /// The crossovers the ends of `stretch` lack
    /// (``StationEndTracks/wanted(leaving:)``), built in `draft` in turn
    /// from `offset` past the end on, where there is room and GameCore
    /// takes them. Returns them in order, each with the end it is past.
    func layStationCrossovers(
        of stretch: (edge: TrackEdgeID, start: Int64, end: Int64), station: StationID?, from offset: Int64 = 0,
        ends: StationTemplateCrossovers = .both, in draft: inout GameWorld
    ) -> [LaidStationCrossover] {
        guard ends.anyEnabled, let geometry = draft.trackGeometry(of: stretch.edge) else { return [] }
        let half = (stretch.start + stretch.end) / 2, middle = geometry.location(at: half).position.plan
        /// What lies past the end in `world`: a crossover cuts the
        /// stretch's edge, so it is found again.
        func tracks(_ forward: Bool, in world: GameWorld) -> StationEndTracks? {
            var here = stretch
            if world.network.edge(stretch.edge) == nil {
                guard let place = world.trackEdgePoint(near: middle, within: 16), let length = world.network.edge(place.edge)?.length else { return nil }
                here = (place.edge, max(0, place.distance - (half - stretch.start)), min(length, place.distance + (stretch.end - half)))
            }
            return stationEndTracks(of: here, forward: forward, from: offset, station: station, in: world)
        }
        /// Lays one the given `way` in `world`, past `start` and no further
        /// than `limit`.
        func lay(
            _ way: StationCrossoverWay, _ forward: Bool, past start: Int64, upTo limit: Int64 = .max, leavingRoom: Bool, in world: inout GameWorld
        ) -> PlayerCommand.TrackStretch? {
            guard let found = tracks(forward, in: world) else { return nil }
            for place in crossoverPlaces(of: way, past: found, from: start, in: world) where place.out <= limit {
                if leavingRoom, !found.leavesRoom(past: place.out, platform: stretch.end - stretch.start) { return nil }
                guard let crossover = crossoverStretch(from: place.far, to: place.near, in: world) else { continue }
                var trial = world
                guard (try? crossover.build(in: &trial, heights: heights)) != nil else { continue }
                world = trial
                return crossover
            }
            return nil
        }
        var laid: [LaidStationCrossover] = []
        for forward in [false, true] where ends.includes(forward: forward) {
            guard let found = tracks(forward, in: draft) else { continue }
            let leaving = leavingWay(from: station, next: nextStation(past: found, except: station, in: draft), in: draft)
            let wanted = found.wanted(leaving: leaving)
            let had = Dictionary(found.own.map { ($0.way, $0) }, uniquingKeysWith: { $0.near <= $1.near ? $0 : $1 })
            var stretches: [PlayerCommand.TrackStretch] = []
            switch (wanted.contains(leaving) && had[leaving] == nil, wanted.contains(leaving.other) && had[leaving.other] == nil) {
            case (true, true):
                var trial = draft
                if let inner = lay(leaving.other, forward, past: offset, leavingRoom: false, in: &trial),
                   let far = tracks(forward, in: trial)?.own.first(where: { $0.way == leaving.other })?.far,
                   let outer = lay(leaving, forward, past: far, leavingRoom: true, in: &trial) {
                    draft = trial
                    stretches = [inner, outer]
                } else {
                    stretches = [lay(leaving, forward, past: offset, leavingRoom: false, in: &draft)].compactMap(\.self)
                }
            case (true, false):
                // Beyond the arriving trains', as where both are laid.
                stretches = [lay(leaving, forward, past: had[leaving.other]?.far ?? offset, leavingRoom: false, in: &draft)].compactMap(\.self)
            case (false, true):
                guard let outer = had[leaving] else {
                    stretches = [lay(leaving.other, forward, past: offset, leavingRoom: false, in: &draft)].compactMap(\.self)
                    break
                }
                if let inner = lay(leaving.other, forward, past: offset, upTo: outer.near - DoubleTrack.crossoverMargin, leavingRoom: false, in: &draft) {
                    stretches = [inner]
                } else if let joined = crossover(from: outer, past: found, in: draft),
                          found.leavesRoom(past: outer.far + DoubleTrack.crossoverReach, platform: stretch.end - stretch.start) {
                    var trial = draft
                    guard (try? joined.build(in: &trial, heights: heights)) != nil else { break }
                    draft = trial
                    stretches = [joined]
                }
            case (false, false):
                break
            }
            laid += stretches.map { LaidStationCrossover(forward: forward, completes: !found.own.isEmpty, stretch: $0) }
        }
        return laid
    }

    /// The crossover the other way from `first`'s outer switch on, past
    /// `tracks`: ``DoubleTrack/crossoverReach`` further out it meets the
    /// track `first` came from.
    private func crossover(from first: StationEndTracks.Crossover, past tracks: StationEndTracks, in world: GameWorld) -> PlayerCommand.TrackStretch? {
        guard let node = world.network.node(first.farNode),
              let meets = crossoverPlace(first.far + DoubleTrack.crossoverReach, beside: first.way != tracks.toBeside, past: tracks, in: world),
              let start = world.trackEdgePoint(near: meets.plan, within: 16), let from = world.position(of: .track(start), height: 0),
              let leaving = world.joiningDirection(at: start, toward: node.position.plan),
              let arriving = world.joiningDirection(at: node.id, toward: from.plan),
              let curve = NetworkBuilding.curve(from: from.plan, leaving: leaving, to: node.position.plan, leaving: arriving),
              let geometry = TrackGeometry(from: from, to: node.position, curve: curve) else { return nil }
        return PlayerCommand.TrackStretch(
            start: .track(start), end: .node(node.id), from: from, to: node.position, curve: curve, profile: .uniform,
            structure: networkStructure, ground: [from.plan, node.position.plan] + NetworkBuilding.surveyedPoints(of: geometry)
        )
    }

    /// The station whose platform comes first past `tracks`.
    private func nextStation(past tracks: StationEndTracks, except station: StationID?, in world: GameWorld) -> StationID? {
        [tracks.track, tracks.beside].filter { $0.platform != nil }.min { $0.platform! < $1.platform! }?.pieces.last
            .flatMap { world.network.platforms(on: $0.traversal.edge).first { $0.station != station }?.station }
    }

    /// The place `out` past the station along the track walked, or on the
    /// one `beside` it, where a switch can go: a margin from any joint.
    /// Decision 990: none beside track of another gauge, which no train
    /// could cross to.
    private func crossoverPlace(_ out: Int64, beside: Bool, past tracks: StationEndTracks, in world: GameWorld) -> WorldCoordinate? {
        let margin = DoubleTrack.crossoverMargin
        guard let piece = tracks.track.pieces.first(where: { $0.start <= out && out <= $0.start + $0.length }),
              let geometry = world.trackGeometry(of: piece.traversal.edge) else { return nil }
        let along = piece.traversal.direction == .forward ? out - piece.start : piece.length - (out - piece.start)
        let here = geometry.location(at: along).position
        guard beside else { return along >= margin && along <= piece.length - margin ? here : nil }
        guard let found = trackBeside(piece.traversal.edge, near: here.plan, in: world, among: tracks.edges)?.beside,
              let other = world.trackGeometry(of: found.edge), found.distance >= margin, found.distance <= other.length - margin,
              world.sharesRailGauge(piece.traversal.edge, found.edge) else { return nil }
        return other.location(at: found.distance).position
    }

    /// Where a crossover taking a leaving train the given `way` could go
    /// past `tracks`, the nearest first, beginning within
    /// ``DoubleTrack/stationThroat`` of `start`: its near end, on the track
    /// the train leaves, and its far one, ``DoubleTrack/crossoverReach``
    /// on, `out` past the station, on the other. Both between the same two
    /// switches of either track, a margin from them, from the station and
    /// from the next platform.
    private func crossoverPlaces(
        of way: StationCrossoverWay, past tracks: StationEndTracks, from start: Int64, in world: GameWorld
    ) -> [(near: WorldCoordinate, far: WorldCoordinate, out: Int64)] {
        let margin = DoubleTrack.crossoverMargin, reach = DoubleTrack.crossoverReach
        let crossesOver = way == tracks.toBeside
        var places: [(near: WorldCoordinate, far: WorldCoordinate, out: Int64)] = []
        let end = tracks.track.pieces.last.map { $0.start + $0.length } ?? 0
        let bounds = [start] + (tracks.track.switches + tracks.beside.switches).map(\.distance).filter { $0 > start }.sorted()
            + [min(end, tracks.next ?? .max)]
        for (from, to) in zip(bounds, bounds.dropFirst()) {
            var near = from + margin
            while near - start <= DoubleTrack.stationThroat, near + reach + margin <= to {
                if let first = crossoverPlace(near, beside: !crossesOver, past: tracks, in: world),
                   let last = crossoverPlace(near + reach, beside: crossesOver, past: tracks, in: world) {
                    places.append((first, last, near + reach))
                    near += reach + margin
                } else {
                    near += WorldCoordinate.unitsPerMetre
                }
            }
        }
        return places
    }
}
