import GameCore

/// Decision 1364. A timetable and a table of *laid* station tracks and
/// approved connections. No automatic search, including on the first leg.
/// Station order here is the source order, independent of ServiceLine.stops.
struct RealLineQuadRoutes {
    struct Station {
        let code: String
        let id: StationID
        let localDown: String
        let localUp: String
    }

    struct Point: Hashable {
        let code: String
        let trackKey: String
    }

    struct Face {
        let id: String
        let platform: TrackPlatform
        let daytimeEnabled: Bool
        let maxCars: Int
    }

    /// The entry node fixes the direction even for an edge laid backwards.
    /// A through track need not have a face.
    struct Rail {
        let track: QuadTrackLaying.Track
        let edge: TrackEdgeID
        let entry: TrackNodeID
        var face: Face?
    }

    struct Link: Hashable {
        let from: Point
        let to: Point
    }

    /// Approved edges between two consecutive station edges, in train
    /// order. A change of main tracks needs an explicit turnout movement.
    struct Connection {
        let edges: [TrackEdgeID]
        var crossover: TrackEdgeID? = nil
    }

    struct Call {
        var point: Point
        var faceID: String?  // nil means pass, even at an open face
        var time: LineRunTime
        var alternates: [Point] = []
    }

    struct Candidate {
        let id: String
        let down: Bool
        let lane: RunLane?
        let cars: Int
        var calls: [Call]
        var days: Int = LineRun.everyDay
    }

    struct Key: Hashable {
        let from: Int
        let to: Int
        let lane: RunLane?

        init(_ route: LineRoutePreference) {
            from = route.from
            to = route.to
            lane = route.lane
        }
    }

    enum Problem: Error, Equatable {
        case stationOrder
        case invalidRun(String)
        case wrongTrack(String, Point)
        case unavailableFace(String, Point)
        case invalidAlternates(String, Point)
        case tooManyAlternates(String, Point, Int)
        case missingConnection(String, Link)
        case illegalTransition(TrackTraversal, TrackEdgeID)
        case conflictingLanes(String, String, [Int])
        case conflict(String, String, LineRoutePreference, LineRoutePreference)
        case wrongKeys
        case emptyWalk(Key)
        case wrongStart(Key)
        case wrongEnd(Key)
        case wrongWalk(Key)
    }

    struct Plan {
        let runs: [LineRun]
        let preferences: [LineRoutePreference]

        /// Audit round-tripped preferences. Core can join a walk partway
        /// through, or search automatically for a platform-only route.
        /// Neither is evidence that this train started on its assigned rail.
        func check(_ routes: [LineRoutePreference], in world: GameWorld) throws {
            let expected = Dictionary(uniqueKeysWithValues: preferences.map { (Key($0), $0) })
            var seen: Set<Key> = []
            for route in routes {
                let key = Key(route)
                guard let original = expected[key], seen.insert(key).inserted else { throw Problem.wrongKeys }
                guard let first = route.tracks.first else { throw Problem.emptyWalk(key) }
                guard first == original.tracks.first else { throw Problem.wrongStart(key) }
                let available = world.network.platforms(of: original.platform.station)
                guard route.tracks.last?.edge == route.platform.edge, route.platform == original.platform,
                      route.alternates == original.alternates, available.contains(route.platform),
                      route.alternates.allSatisfy({ available.contains($0) }) else { throw Problem.wrongEnd(key) }
                for (a, b) in zip(route.tracks, route.tracks.dropFirst()) where !world.transitions(after: a).contains(b) {
                    throw Problem.illegalTransition(a, b.edge)
                }
                guard route.tracks == original.tracks else { throw Problem.wrongWalk(key) }
            }
            guard seen.count == expected.count else { throw Problem.wrongKeys }
        }
    }

    let stations: [Station]
    var rails: [Point: Rail]
    var connections: [Link: Connection]

    /// Resolve the station edge and each intervening piece by topology.
    /// An omitted connection never authorizes a search for a shorter way.
    private func segment(_ link: Link, for train: Candidate, in world: GameWorld) throws -> [TrackTraversal] {
        guard let a = rails[link.from], let b = rails[link.to],
              a.track.up == train.down, b.track.up == train.down,
              let edge = world.trackEdge(a.edge), edge.from == a.entry || edge.to == a.entry,
              let connection = connections[link] else { throw Problem.missingConnection(train.id, link) }
        if a.track.lane != b.track.lane {
            guard train.lane != nil, let turnout = connection.crossover, connection.edges.contains(turnout) else {
                throw Problem.missingConnection(train.id, link)
            }
        } else if connection.crossover != nil {
            throw Problem.missingConnection(train.id, link)
        }
        var current = TrackTraversal(edge: a.edge, direction: edge.from == a.entry ? .forward : .backward)
        var walk = [current]
        for id in connection.edges + [b.edge] {
            guard let next = world.transitions(after: current).first(where: { $0.edge == id }) else {
                throw Problem.illegalTransition(current, id)
            }
            walk.append(next)
            current = next
        }
        guard let end = world.trackEdge(b.edge), (current.direction == .forward ? end.from : end.to) == b.entry else {
            throw Problem.wrongTrack(train.id, link.to)
        }
        return walk
    }

    private func platform(_ point: Point, at station: Station, for train: Candidate, in world: GameWorld) throws -> TrackPlatform {
        guard point.code == station.code, let rail = rails[point], rail.track.up == train.down,
              let face = rail.face, face.daytimeEnabled, face.maxCars >= train.cars,
              face.platform.station == station.id, face.platform.edge == rail.edge,
              world.network.platforms(of: station.id).contains(face.platform),
              face.platform.length / Train.carPitch(of: nil, real: world.realCarLengths) >= Int64(train.cars) else {
            throw Problem.unavailableFace(train.id, point)
        }
        return face.platform
    }

    /// Prove both approaches again when changing face. The resulting
    /// alternative is a capacity option, never a way to encode a second
    /// train-specific primary route under one key.
    private func alternatives(at i: Int, station: Station, for train: Candidate, in world: GameWorld) throws -> [TrackPlatform] {
        let call = train.calls[i]
        guard call.alternates.count <= LineRoutePreference.maximumAlternates else {
            throw Problem.tooManyAlternates(train.id, call.point, call.alternates.count)
        }
        var platforms: [TrackPlatform] = []
        for other in call.alternates {
            guard other != call.point, rails[other]?.track == rails[call.point]?.track else {
                throw Problem.invalidAlternates(train.id, call.point)
            }
            let face = try platform(other, at: station, for: train, in: world)
            guard !platforms.contains(face), face != rails[call.point]?.face?.platform else {
                throw Problem.invalidAlternates(train.id, call.point)
            }
            _ = try segment(Link(from: train.calls[i - 1].point, to: other), for: train, in: world)
            if i + 1 < train.calls.count {
                _ = try segment(Link(from: other, to: train.calls[i + 1].point), for: train, in: world)
            }
            platforms.append(face)
        }
        return platforms
    }

    func compile(_ trains: [Candidate], for line: ServiceLine, in world: GameWorld, nominal: Bool = true) throws -> Plan {
        let ids = stations.map(\.id)
        guard stations.count >= 2, Set(ids).count == ids.count, Set(stations.map(\.code)).count == stations.count,
              !line.isRing, line.patterns.isEmpty, line.stops == ids || line.stops == Array(ids.reversed()) else {
            throw Problem.stationOrder
        }
        let source = Dictionary(uniqueKeysWithValues: stations.enumerated().map { ($0.element.code, $0.offset) })
        let indices = Dictionary(uniqueKeysWithValues: line.stops.enumerated().map { ($0.element, $0.offset) })
        var runs: [LineRun] = [], routes: [LineRoutePreference] = []
        var owners: [Key: (id: String, route: LineRoutePreference)] = [:]
        var orders: [[Int]: (id: String, lane: RunLane?)] = [:]
        func record(_ route: LineRoutePreference, train: String) throws {
            let key = Key(route)
            if let previous = owners[key] {
                guard previous.route == route else { throw Problem.conflict(previous.id, train, previous.route, route) }
                return
            }
            owners[key] = (train, route)
            routes.append(route)
        }

        // Only actual stops produce LineRunTime values. Passing a closed
        // face still consumes its station edge in the walk.
        func resolve(_ train: Candidate) throws -> LineRun {
            let calls = train.calls
            guard calls.count >= 2, calls.first?.faceID != nil, calls.last?.faceID != nil,
                  (Train.minimumCars...Train.maximumCars).contains(train.cars),
                  (1...LineRun.everyDay).contains(train.days) else { throw Problem.invalidRun(train.id) }
            var stops: [Int] = [], passes: [Int] = [], times: [LineRunTime] = []
            var walk: [TrackTraversal] = []
            for (i, call) in calls.enumerated() {
                let point = call.point
                guard let position = source[point.code], let index = indices[stations[position].id],
                      call.time.arrival >= 0, call.time.departure >= call.time.arrival, call.time.departure < LineRun.latestSecond,
                      i == 0 || (source[calls[i - 1].point.code] == position + (train.down ? -1 : 1)
                        && calls[i - 1].time.departure <= call.time.arrival) else { throw Problem.invalidRun(train.id) }
                guard let rail = rails[point], rail.track.up == train.down,
                      i != 0 || rail.track.lane == (train.lane ?? .local),
                      train.lane != nil || rail.track.lane == .local else { throw Problem.wrongTrack(train.id, point) }
                if i > 0 {
                    let link = Link(from: calls[i - 1].point, to: point)
                    let piece = try segment(link, for: train, in: world)
                    if let last = walk.last {
                        guard last == piece.first else { throw Problem.wrongTrack(train.id, link.from) }
                        walk += piece.dropFirst()
                    } else {
                        walk = piece
                    }
                }
                guard let faceID = call.faceID else {
                    guard call.alternates.isEmpty, call.time.arrival == call.time.departure else { throw Problem.invalidRun(train.id) }
                    passes.append(index)
                    continue
                }
                let face = try platform(point, at: stations[position], for: train, in: world)
                guard rail.face?.id == faceID else { throw Problem.unavailableFace(train.id, point) }
                if let previous = stops.last {
                    let other = try alternatives(at: i, station: stations[position], for: train, in: world)
                    guard let last = walk.last, last.edge == face.edge else { throw Problem.wrongTrack(train.id, point) }
                    try record(LineRoutePreference(from: previous, to: index, tracks: walk, platform: face, alternates: other, lane: train.lane), train: train.id)
                    walk = [last]
                } else if !call.alternates.isEmpty {
                    throw Problem.invalidAlternates(train.id, point)
                }
                stops.append(index)
                times.append(call.time)
            }
            return LineRun(from: stops[0], to: stops[stops.count - 1], times: times, days: train.days, passes: passes, lane: train.lane)
        }

        for train in trains {
            let run = try resolve(train)
            let order = run.calls
            if let previous = orders[order], previous.lane != run.lane {
                throw Problem.conflictingLanes(previous.id, train.id, order)
            }
            orders[order] = (train.id, run.lane)
            runs.append(run)
        }
        if nominal {
            // These legs are for the line's common plan only. A direct
            // nil leg exists only when requested by a real unlaned run.
            for down in [true, false] {
                let calls = try (down ? stations : Array(stations.reversed())).map { station -> Call in
                    let point = Point(code: station.code, trackKey: down ? station.localDown : station.localUp)
                    guard let face = rails[point]?.face else { throw Problem.unavailableFace("nominal", point) }
                    return Call(point: point, faceID: face.id, time: LineRunTime(arrival: 0, departure: 0))
                }
                _ = try resolve(Candidate(id: "nominal", down: down, lane: nil, cars: 1, calls: calls))
            }
        }
        return Plan(runs: runs, preferences: routes)
    }
}
