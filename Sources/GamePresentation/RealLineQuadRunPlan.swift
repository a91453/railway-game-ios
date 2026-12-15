import GameCore

/// Decision 1376. A persistent key supplied by the timetable, scoped to one line.
/// A revision which must coexist with a running train gets a new key.
struct QuadRunPlanID: RawRepresentable, Hashable, Codable, Sendable {
    let rawValue: String
}

struct QuadRunFormation: Equatable, Codable, Sendable {
    let cars: Int
    /// Required berth length in world units, including clearances.
    let length: Int64
}

struct QuadRunFace: Equatable, Codable, Sendable {
    enum Access: String, Codable, Sendable { case open, morningOnly, closed }

    let platform: TrackPlatform
    let direction: TrackEdgeDirection
    /// Direction along the corridor, independent of how the edge was built.
    let up: Bool
    let side: String
    let maxCars: Int
    let access: Access

    var traversal: TrackTraversal { TrackTraversal(edge: platform.edge, direction: direction) }

    func fits(_ formation: QuadRunFormation) -> Bool {
        formation.cars > 0 && formation.cars <= maxCars && formation.length > 0
            && platform.start >= 0 && platform.end > platform.start && formation.length <= platform.length
    }
}

/// Supplied for this movement. A morning authority is specific to a face
/// and run. Occupancy excludes the requesting train's own reservations.
struct QuadRunConditions: Equatable, Codable, Sendable {
    var closed: Set<TrackPlatform> = []
    var morningEnabled: Set<TrackPlatform> = []
    var occupied: Set<TrackPlatform> = []
    var blockedEdges: Set<Int> = []

    func isOpen(_ face: QuadRunFace) -> Bool {
        guard !closed.contains(face.platform) else { return false }
        switch face.access {
        case .open: return true
        case .morningOnly: return morningEnabled.contains(face.platform)
        case .closed: return false
        }
    }
}

struct QuadRunPlan: Equatable, Codable, Sendable {
    static let maximumAlternates = LineRoutePreference.maximumAlternates

    struct Leg: Equatable, Codable, Sendable {
        let primary: QuadRunFace
        let alternates: [QuadRunFace]
        /// One complete walk per authorised departure/arrival pair. An
        /// alternate at an intermediate call also needs a way out.
        let paths: [LineRoutePreference]

        var faces: [QuadRunFace] { [primary] + alternates }

        func path(from start: TrackTraversal, to face: QuadRunFace) -> LineRoutePreference? {
            paths.first { $0.tracks.first == start && $0.platform == face.platform }
        }
    }

    let id: QuadRunPlanID
    let calls: [Int]
    let lane: RunLane?
    let formation: QuadRunFormation
    let origin: QuadRunFace
    let legs: [Leg]

    fileprivate func departures(at index: Int) -> [QuadRunFace] {
        index == 0 ? [origin] : legs[index - 1].faces
    }

    /// Also enforced when decoding, before any leg is indexed. Physical
    /// connectivity is checked against the current world separately.
    fileprivate func validate() throws {
        guard !id.rawValue.isEmpty, !legs.isEmpty, calls.count == legs.count + 1,
              calls.allSatisfy({ $0 >= 0 }), origin.access != .closed, origin.fits(formation),
              !origin.side.isEmpty else { throw QuadRunPlanError.invalidPlan(id) }
        for (index, leg) in legs.enumerated() {
            let starts = departures(at: index)
            let faces = leg.faces
            let invalid = QuadRunPlanError.invalidLeg(id, index)
            guard calls[index] != calls[index + 1], leg.alternates.count <= Self.maximumAlternates,
                  Set(faces.map(\.traversal)).count == faces.count,
                  Set(faces.map(\.platform)).count == faces.count,
                  !leg.primary.side.isEmpty, faces.allSatisfy({
                      $0.platform.station == leg.primary.platform.station && $0.up == origin.up
                          && $0.side == leg.primary.side && $0.access != .closed && $0.fits(formation)
                  }) else { throw invalid }

            var targets: [TrackTraversal: Set<TrackPlatform>] = [:]
            for path in leg.paths {
                guard path.from == calls[index], path.to == calls[index + 1], path.lane == lane,
                      path.alternates.isEmpty, path.tracks.count >= 2,
                      path.tracks.allSatisfy({ $0.edge >= .edge(1) }),
                      let start = path.tracks.first, starts.contains(where: { $0.traversal == start }),
                      faces.contains(where: { $0.platform == path.platform && $0.traversal == path.tracks.last }),
                      targets[start, default: []].insert(path.platform).inserted
                else { throw invalid }
            }
            guard targets.count == starts.count, Set(leg.paths.map(\.platform)).count == faces.count,
                  let main = starts.first, leg.path(from: main.traversal, to: leg.primary) != nil else { throw invalid }
        }
    }

    /// Called only after structural validation. Recheck the local topology
    /// at departure without scanning the entire timetable at every stop.
    fileprivate func connected(_ index: Int, on line: ServiceLine, in world: GameWorld) -> Bool {
        guard line.stops.indices.contains(calls[index]), line.stops.indices.contains(calls[index + 1]) else { return false }
        let starts = world.trackPlatforms(of: line.stops[calls[index]])
        let ends = world.trackPlatforms(of: line.stops[calls[index + 1]])
        guard departures(at: index).allSatisfy({ starts.contains($0.platform) }),
              legs[index].faces.allSatisfy({ ends.contains($0.platform) }) else { return false }
        return legs[index].paths.allSatisfy { path in
            zip(path.tracks, path.tracks.dropFirst()).allSatisfy { world.transitions(after: $0).contains($1) }
        }
    }
}

enum QuadRunPlanError: Error, Equatable, Codable, Sendable {
    case invalidPlan(QuadRunPlanID)
    case invalidLeg(QuadRunPlanID, Int)
    case conflict(existingRun: String, proposedRun: String, existing: QuadRunPlan, proposed: QuadRunPlan)
    case inUse(QuadRunPlanID)
    case invalidExecution(TrainID)
    case missingLine(LineID)
}

/// A train keeps the service day of its dispatch, including after midnight.
/// A nil route here means standing at the next departure, still under plan.
struct QuadActiveRunExecution: Equatable, Codable, Sendable {
    let train: TrainID
    let runID: String
    let planID: QuadRunPlanID
    let serviceDay: Int64
    let formation: QuadRunFormation
    fileprivate(set) var currentLegIndex: Int
    fileprivate(set) var departure: TrackPlatform
    fileprivate(set) var route: LineRoutePreference?
}

struct QuadResolvedLeg: Equatable, Codable, Sendable {
    let departure: QuadRunFace
    let arrival: QuadRunFace
    let route: LineRoutePreference
}

enum QuadRoutePlanResolver {
    enum Problem: Equatable, Codable, Sendable {
        case missingPlan(QuadRunPlanID)
        case wrongRun, wrongDeparture, invalidPath, wrongFormation, noExecution, alreadyDispatched
        case closed(TrackPlatform)
        case occupied(TrackPlatform)
        case blocked(Int)
    }

    enum Decision: Equatable, Codable, Sendable {
        case legacy(LineRoutePreference?)
        case selected(QuadResolvedLeg)
        case wait(Problem)
        case refused(Problem)
    }

    /// Decision 1304's lookup is internal to GameCore. Only an unassigned
    /// run may reach this branch, including the automatic (nil) outcome.
    static func legacy(from: Int, to: Int, lane: RunLane?, preferences: [LineRoutePreference]) -> Decision {
        let matching = preferences.filter { $0.from == from && $0.to == to }
        return .legacy(matching.first { $0.lane == lane } ?? matching.first { $0.lane == nil })
    }

    fileprivate static func resolve(
        _ execution: QuadActiveRunExecution, plan: QuadRunPlan, at start: TrackTraversal,
        on line: ServiceLine, in world: GameWorld, conditions: QuadRunConditions
    ) -> Decision {
        let index = execution.currentLegIndex
        guard plan.legs.indices.contains(index), execution.planID == plan.id,
              plan.connected(index, on: line, in: world),
              index + 1 == plan.legs.count || plan.connected(index + 1, on: line, in: world)
        else { return .refused(.invalidPath) }
        guard let departure = plan.departures(at: index).first(where: { $0.platform == execution.departure }),
              departure.traversal == start else { return .refused(.wrongDeparture) }
        guard conditions.isOpen(departure) else { return .refused(.closed(departure.platform)) }
        guard execution.formation.cars == plan.formation.cars, departure.fits(execution.formation)
        else { return .refused(.wrongFormation) }
        if conditions.occupied.contains(departure.platform) { return .wait(.occupied(departure.platform)) }

        let leg = plan.legs[index]
        var refusal: Problem?
        var wait: Problem?
        for face in leg.faces {
            guard let path = leg.path(from: start, to: face),
                  execution.route == nil || execution.route == path else { continue }
            guard conditions.isOpen(face) else {
                refusal = refusal ?? .closed(face.platform)
                continue
            }
            guard face.fits(execution.formation) else {
                refusal = refusal ?? .wrongFormation
                continue
            }
            if conditions.occupied.contains(face.platform) {
                wait = wait ?? .occupied(face.platform)
                continue
            }
            if let number = path.tracks.lazy.map({ track in
                switch track.edge { case .edge(let number): return number }
            }).first(where: conditions.blockedEdges.contains) {
                wait = wait ?? .blocked(number)
                continue
            }
            return .selected(QuadResolvedLeg(departure: departure, arrival: face, route: path))
        }
        if let wait { return .wait(wait) }
        return .refused(refusal ?? .invalidPath)
    }
}

/// One line's value snapshot for the planner. No mutation of GameWorld.
struct QuadRunPlanCatalog: Equatable, Codable, Sendable {
    private struct Entry: Equatable, Codable, Sendable {
        let runID: String
        let plan: QuadRunPlan
    }

    let lineID: LineID
    private var entries: [Entry] = []
    private(set) var active: [QuadActiveRunExecution] = []
    var count: Int { entries.count }

    init(lineID: LineID) { self.lineID = lineID }

    func plan(_ id: QuadRunPlanID) -> QuadRunPlan? {
        entries.first { $0.plan.id == id }?.plan
    }

    mutating func register(_ plan: QuadRunPlan, for runID: String, in world: GameWorld, replacing: Bool = false) throws {
        guard let line = world.line(id: lineID) else { throw QuadRunPlanError.missingLine(lineID) }
        guard !runID.isEmpty else { throw QuadRunPlanError.invalidPlan(plan.id) }
        let index = entries.firstIndex { $0.plan.id == plan.id }
        if let index {
            let old = entries[index]
            if old.plan == plan { return }
            guard replacing else {
                throw QuadRunPlanError.conflict(existingRun: old.runID, proposedRun: runID, existing: old.plan, proposed: plan)
            }
            guard !active.contains(where: { $0.planID == plan.id }) else { throw QuadRunPlanError.inUse(plan.id) }
        }
        try plan.validate()
        for index in plan.legs.indices where !plan.connected(index, on: line, in: world) {
            throw QuadRunPlanError.invalidLeg(plan.id, index)
        }
        let entry = Entry(runID: runID, plan: plan)
        if let index { entries[index] = entry } else { entries.append(entry) }
    }

    mutating func dispatch(
        train: TrainID, runID: String, serviceDay: Int64, planID: QuadRunPlanID?, run: LineRun,
        formation: QuadRunFormation, at start: TrackTraversal, in world: GameWorld, conditions: QuadRunConditions
    ) -> QuadRoutePlanResolver.Decision {
        guard !active.contains(where: { $0.train == train || ($0.runID == runID && $0.serviceDay == serviceDay) })
        else { return .refused(.alreadyDispatched) }
        guard let line = world.line(id: lineID), line.stops.indices.contains(run.from), line.stops.indices.contains(run.to)
        else { return .refused(.wrongRun) }
        let calls = run.calls(stopCount: line.stops.count)
        guard calls.count >= 2 else { return .refused(.wrongRun) }
        guard let planID else {
            return QuadRoutePlanResolver.legacy(from: calls[0], to: calls[1], lane: run.lane, preferences: line.routePreferences)
        }
        guard let plan = plan(planID) else { return .refused(.missingPlan(planID)) }
        guard !runID.isEmpty, train.rawValue > 0, serviceDay >= 0, run.way == nil,
              plan.calls == calls, plan.lane == run.lane, run.times.count == calls.count else { return .refused(.wrongRun) }
        var execution = QuadActiveRunExecution(
            train: train, runID: runID, planID: planID, serviceDay: serviceDay, formation: formation,
            currentLegIndex: 0, departure: plan.origin.platform, route: nil
        )
        let result = QuadRoutePlanResolver.resolve(execution, plan: plan, at: start, on: line, in: world, conditions: conditions)
        if case .selected(let leg) = result {
            execution.route = leg.route
            active.append(execution)
        }
        return result
    }

    /// A repeated query on a train already under way can only confirm
    /// its locked walk or stop it. No mid-leg change of destination.
    mutating func depart(
        train: TrainID, at start: TrackTraversal, in world: GameWorld, conditions: QuadRunConditions
    ) -> QuadRoutePlanResolver.Decision {
        guard let i = active.firstIndex(where: { $0.train == train }) else { return .refused(.noExecution) }
        let execution = active[i]
        guard let plan = plan(execution.planID) else { return .refused(.missingPlan(execution.planID)) }
        guard let line = world.line(id: lineID) else { return .refused(.wrongRun) }
        let result = QuadRoutePlanResolver.resolve(execution, plan: plan, at: start, on: line, in: world, conditions: conditions)
        if case .selected(let leg) = result { active[i].route = leg.route }
        return result
    }

    mutating func arrive(train: TrainID, at platform: TrackPlatform) throws {
        guard let i = active.firstIndex(where: { $0.train == train }), let plan = plan(active[i].planID),
              active[i].route?.platform == platform else { throw QuadRunPlanError.invalidExecution(train) }
        if active[i].currentLegIndex + 1 == plan.legs.count {
            active.remove(at: i)
        } else {
            active[i].currentLegIndex += 1
            active[i].departure = platform
            active[i].route = nil
        }
    }

    mutating func cancel(train: TrainID) {
        active.removeAll { $0.train == train }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lineID = try c.decode(LineID.self, forKey: .lineID)
        entries = try c.decode([Entry].self, forKey: .entries)
        var ids: Set<QuadRunPlanID> = []
        for entry in entries {
            guard !entry.runID.isEmpty, ids.insert(entry.plan.id).inserted else {
                throw QuadRunPlanError.invalidPlan(entry.plan.id)
            }
            try entry.plan.validate()
        }
        for run in try c.decode([QuadActiveRunExecution].self, forKey: .active) {
            let index = run.currentLegIndex
            guard run.train.rawValue > 0, !run.runID.isEmpty, run.serviceDay >= 0,
                  !active.contains(where: { $0.train == run.train || ($0.runID == run.runID && $0.serviceDay == run.serviceDay) }),
                  let plan = plan(run.planID), plan.legs.indices.contains(index),
                  let start = plan.departures(at: index).first(where: { $0.platform == run.departure }),
                  run.formation.cars == plan.formation.cars, start.fits(run.formation),
                  run.route != nil || index > 0 else { throw QuadRunPlanError.invalidExecution(run.train) }
            if let route = run.route {
                let leg = plan.legs[index]
                guard leg.paths.contains(route), route.tracks.first == start.traversal,
                      leg.faces.contains(where: { $0.platform == route.platform && $0.fits(run.formation) })
                else { throw QuadRunPlanError.invalidExecution(run.train) }
            }
            active.append(run)
        }
    }
}

enum QuadPassengerFaceResolver {
    enum Call: String, Codable, Sendable { case boarding, alighting }
    enum Problem: Error, Equatable, Codable, Sendable {
        case wrongPlatform, closed(TrackPlatform), differentStation
    }

    struct Connection: Equatable, Codable, Sendable {
        enum Kind: String, Codable, Sendable { case opposite, crossIsland, changeLevel }
        let from: TrackPlatform
        let to: TrackPlatform
        let kind: Kind
    }

    static func resolve(
        _ call: Call, on leg: QuadResolvedLeg, actual: TrackPlatform, conditions: QuadRunConditions
    ) throws(Problem) -> QuadRunFace {
        let face = call == .boarding ? leg.departure : leg.arrival
        guard actual == face.platform else { throw .wrongPlatform }
        guard conditions.isOpen(face) else { throw .closed(actual) }
        return face
    }

    /// Evidence is directional and applies only to this exact pair of
    /// platforms. Never infer a short transfer from track numbers.
    static func transferSeconds(
        from arrival: QuadRunFace, to departure: QuadRunFace, evidence: Connection?,
        conditions: QuadRunConditions, minimum: Int = 0
    ) throws(Problem) -> Int {
        let from = arrival.platform, to = departure.platform
        guard from.station == to.station else { throw .differentStation }
        guard conditions.isOpen(arrival) else { throw .closed(from) }
        guard conditions.isOpen(departure) else { throw .closed(to) }
        guard let evidence, evidence.from == from, evidence.to == to, from != to else { return max(180, minimum) }
        switch evidence.kind {
        case .opposite: return max(60, minimum)
        case .crossIsland: return max(180, minimum)
        case .changeLevel: return max(240, minimum)
        }
    }
}
