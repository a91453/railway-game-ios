import GameCore

// The blueprint (decision 1887): several new lines with their stations,
// track, junctions and heights drawn as one plan, priced as a whole, and
// turned into one ordered, all-or-nothing piece of work.
//
// A plan is a draft of the presentation layer, never a second world: it
// holds only what the player drew. Everything it says about the world
// (a price, a refusal, whether a line can run) comes from running its steps
// with `GameWorld`'s own commands on a copy that is thrown away
// (``GameWorld/trackPreviewCopy()``), so there is no second price list and
// no second set of building rules. The same steps, in the same order, are
// what ``BlueprintExecutionOrder/build(in:heights:)`` runs on the real world.
//
// Nothing here has words for the player: problems are values.

// MARK: - What a plan holds

/// An item of one plan, whatever its kind: numbered from 1 in the order
/// drawn, never reused in that plan, and never a number in the game.
public struct BlueprintID: RawRepresentable, Hashable, Comparable, Codable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public static func < (lhs: BlueprintID, rhs: BlueprintID) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A track the plan refers to: one of its own segments, or one that stands.
public enum BlueprintTrack: Hashable, Codable, Sendable {
    case planned(BlueprintID)
    /// ``TrackEdgeID/edge(_:)``'s number.
    case built(Int)
}

/// A stop of a planned line: one of the plan's stations, or one that stands.
public enum BlueprintStop: Hashable, Codable, Sendable {
    case planned(BlueprintID)
    case built(StationID)
}

/// A stretch of a track, in world units from its `from` end, that a planned
/// station has a platform on. The track must be level there.
public struct BlueprintPlatform: Hashable, Codable, Sendable {
    public var track: BlueprintTrack
    public var start: Int64
    public var end: Int64

    public init(on track: BlueprintTrack, from start: Int64, to end: Int64) {
        self.track = track
        self.start = start
        self.end = end
    }
}

public struct BlueprintStation: Hashable, Codable, Sendable, Identifiable {
    public let id: BlueprintID
    public var name: String
    public var point: PlanPoint
    public var platforms: [BlueprintPlatform]
}

/// One edge of track to build, shaped as ``GameWorld`` takes it. Its ends
/// are places with a height: two ends of the plan at one place are one node,
/// and an end where a node already stands joins that node.
public struct BlueprintTrackSegment: Hashable, Codable, Sendable, Identifiable {
    /// Everything about a segment but its number.
    public struct Shape: Hashable, Codable, Sendable {
        public var from: WorldCoordinate
        public var to: WorldCoordinate
        public var curve: TrackCurve
        public var profile: TrackProfile
        public var structure: TrackStructure
        public var mountain: Bool
        /// `nil` follows the track it joins, as the network tool's does.
        public var system: TrackSystem?
        public var gauge: TrackGauge?

        public init(
            from: WorldCoordinate, to: WorldCoordinate, curve: TrackCurve = .straight, profile: TrackProfile = .uniform,
            structure: TrackStructure = .automatic, mountain: Bool = false, system: TrackSystem? = nil, gauge: TrackGauge? = nil
        ) {
            self.from = from
            self.to = to
            self.curve = curve
            self.profile = profile
            self.structure = structure
            self.mountain = mountain
            self.system = system
            self.gauge = gauge
        }
    }

    public let id: BlueprintID
    public var shape: Shape
}

/// A single track between two places, leaving each along the track there: a
/// crossover between two tracks, or a connection from a track to the end of
/// another. It turns out where it meets the middle of a track.
public struct BlueprintJunction: Hashable, Codable, Sendable, Identifiable {
    public enum End: Hashable, Codable, Sendable {
        /// `distance` world units along a track from its `from` end.
        case track(BlueprintTrack, distance: Int64)
        /// The end of a track, or a new end, at a place.
        case point(WorldCoordinate)
    }

    public let id: BlueprintID
    public var from: End
    public var to: End
    public var structure: TrackStructure
}

/// A line to open once its track is there. It has no trains yet, as a line
/// just created has none.
public struct BlueprintLine: Hashable, Codable, Sendable, Identifiable {
    public let id: BlueprintID
    public var name: String
    public var stops: [BlueprintStop]
    public var color: LineColor?
    /// Decision 2574: `true` once built on a map whose trains keep right
    /// (``BlueprintPlan/keepingRight()``); `nil` elsewhere, as a plan
    /// written before has.
    var keepsRight: Bool?
}

/// What removing an item leaves without something it refers to, or without
/// a platform: each in number order.
public struct BlueprintRemovalImpact: Hashable, Sendable {
    public var stations: [BlueprintID] = []
    public var segments: [BlueprintID] = []
    public var junctions: [BlueprintID] = []
    public var lines: [BlueprintID] = []

    public init(stations: [BlueprintID] = [], segments: [BlueprintID] = [], junctions: [BlueprintID] = [], lines: [BlueprintID] = []) {
        self.stations = stations
        self.segments = segments
        self.junctions = junctions
        self.lines = lines
    }

    public var isEmpty: Bool { stations.isEmpty && segments.isEmpty && junctions.isEmpty && lines.isEmpty }
}

/// Why an item cannot be built as drawn.
public struct BlueprintProblem: Error, Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// It refers to an item the plan does not have, or not of that kind.
        case missingItem(BlueprintID)
        /// It refers to track or a station that no longer stands.
        case missingTrack(TrackEdgeID)
        case missingStation(StationID)
        /// `GameWorld` refuses the step.
        case refused(GameError)
        /// The track and platforms do not carry a train along all its stops.
        case lineCannotRun
    }

    public let item: BlueprintID
    public let reason: Reason

    public init(item: BlueprintID, reason: Reason) {
        self.item = item
        self.reason = reason
    }
}

// MARK: - The plan

/// A plan of new stations, track, junctions and lines, with its undo and
/// redo. Items are kept in number order, so plans drawn the same way are
/// equal and build the same.
public struct BlueprintPlan: Equatable, Sendable {
    public private(set) var stations: [BlueprintStation] = []
    public private(set) var segments: [BlueprintTrackSegment] = []
    public private(set) var junctions: [BlueprintJunction] = []
    public private(set) var lines: [BlueprintLine] = []

    /// This plan with its lines keeping right (decision 2574), as a line
    /// opened on such a map does.
    func keepingRight() -> BlueprintPlan {
        var plan = self
        for index in plan.lines.indices { plan.lines[index].keepsRight = true }
        return plan
    }

    /// How many edits back undo goes.
    public static let undoLimit = 100

    private var nextNumber = 1
    private var undoStack: [Edit] = []
    private var redoStack: [Edit] = []

    public init() {}

    public var isEmpty: Bool { stations.isEmpty && segments.isEmpty && junctions.isEmpty && lines.isEmpty }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public func station(_ id: BlueprintID) -> BlueprintStation? { stations.first { $0.id == id } }
    public func segment(_ id: BlueprintID) -> BlueprintTrackSegment? { segments.first { $0.id == id } }
    public func junction(_ id: BlueprintID) -> BlueprintJunction? { junctions.first { $0.id == id } }
    public func line(_ id: BlueprintID) -> BlueprintLine? { lines.first { $0.id == id } }

    /// Whether both plans draw the same, whatever was undone on the way.
    public func drawsTheSame(as other: BlueprintPlan) -> Bool {
        stations == other.stations && segments == other.segments && junctions == other.junctions && lines == other.lines
    }

    // MARK: Editing

    @discardableResult
    public mutating func addStation(named name: String, at point: PlanPoint, platforms: [BlueprintPlatform] = []) -> BlueprintID {
        asOneEdit { plan in
            let id = plan.takeNumber()
            plan.stations.append(BlueprintStation(id: id, name: name, point: point, platforms: platforms))
            return id
        }
    }

    @discardableResult
    public mutating func addSegment(_ shape: BlueprintTrackSegment.Shape) -> BlueprintID {
        asOneEdit { plan in
            let id = plan.takeNumber()
            plan.segments.append(BlueprintTrackSegment(id: id, shape: shape))
            return id
        }
    }

    @discardableResult
    public mutating func addJunction(
        from: BlueprintJunction.End, to: BlueprintJunction.End, structure: TrackStructure = .automatic
    ) -> BlueprintID {
        asOneEdit { plan in
            let id = plan.takeNumber()
            plan.junctions.append(BlueprintJunction(id: id, from: from, to: to, structure: structure))
            return id
        }
    }

    @discardableResult
    public mutating func addLine(named name: String, stops: [BlueprintStop], color: LineColor? = nil) -> BlueprintID {
        asOneEdit { plan in
            let id = plan.takeNumber()
            plan.lines.append(BlueprintLine(id: id, name: name, stops: stops, color: color))
            return id
        }
    }

    /// Puts an item in the place of the one with its number; `false` when
    /// the plan has none.
    @discardableResult
    public mutating func update(_ station: BlueprintStation) -> Bool { replace(station, in: \.stations) }
    @discardableResult
    public mutating func update(_ segment: BlueprintTrackSegment) -> Bool { replace(segment, in: \.segments) }
    @discardableResult
    public mutating func update(_ junction: BlueprintJunction) -> Bool { replace(junction, in: \.junctions) }
    @discardableResult
    public mutating func update(_ line: BlueprintLine) -> Bool { replace(line, in: \.lines) }

    /// Removes the item alone and says what that touched. What referred to
    /// it still does, and shows in ``brokenReferences`` until it is redrawn.
    @discardableResult
    public mutating func remove(_ id: BlueprintID) -> BlueprintRemovalImpact {
        let impact = impact(ofRemoving: id)
        asOneEdit { $0.take(id) }
        return impact
    }

    /// Removes the item with every reference to it, as one edit: platforms
    /// and junctions on a segment, a station's calls, and a line left
    /// without two different calls in a row.
    @discardableResult
    public mutating func removeWithReferences(_ id: BlueprintID) -> BlueprintRemovalImpact {
        let impact = impact(ofRemoving: id)
        asOneEdit { plan in
            plan.take(id)
            for index in plan.stations.indices {
                plan.stations[index].platforms.removeAll { $0.track == .planned(id) }
            }
            plan.junctions.removeAll { $0.tracks.contains(.planned(id)) }
            for index in plan.lines.indices where plan.lines[index].stops.contains(.planned(id)) {
                var stops: [BlueprintStop] = []
                for stop in plan.lines[index].stops where stop != .planned(id) && stop != stops.last {
                    stops.append(stop)
                }
                plan.lines[index].stops = stops
            }
            plan.lines.removeAll { impact.lines.contains($0.id) && $0.stops.count < 2 }
        }
        return impact
    }

    /// Runs several edits as one: one undo takes them all back.
    public mutating func asOneEdit<Result>(_ body: (inout BlueprintPlan) -> Result) -> Result {
        var after = self
        let result = body(&after)
        after.undoStack = undoStack
        after.redoStack = redoStack
        let edit = Edit(
            stations: Edit.changes(from: stations, to: after.stations), segments: Edit.changes(from: segments, to: after.segments),
            junctions: Edit.changes(from: junctions, to: after.junctions), lines: Edit.changes(from: lines, to: after.lines)
        )
        if !edit.isEmpty {
            after.undoStack.append(edit)
            if after.undoStack.count > Self.undoLimit { after.undoStack.removeFirst() }
            after.redoStack = []
        }
        self = after
        return result
    }

    /// Takes the last edit back; `false` when there is none.
    @discardableResult
    public mutating func undo() -> Bool {
        guard let edit = undoStack.popLast() else { return false }
        apply(edit.reversed)
        redoStack.append(edit)
        return true
    }

    /// Makes the edit last undone again; `false` when there is none.
    @discardableResult
    public mutating func redo() -> Bool {
        guard let edit = redoStack.popLast() else { return false }
        apply(edit)
        undoStack.append(edit)
        return true
    }

    // MARK: What depends on what

    /// What removing item `id` would touch: for a station, the segments its
    /// platforms are on and the lines that call there; for a segment, the
    /// stations and junctions on it and the lines calling at those stations.
    public func impact(ofRemoving id: BlueprintID) -> BlueprintRemovalImpact {
        var impact = BlueprintRemovalImpact()
        if let station = station(id) {
            let tracks = Set(station.platforms.map(\.track))
            impact.segments = segments.map(\.id).filter { tracks.contains(.planned($0)) }
            impact.lines = lines.filter { $0.stops.contains(.planned(id)) }.map(\.id)
        } else if segment(id) != nil {
            impact.stations = stations.filter { $0.platforms.contains { $0.track == .planned(id) } }.map(\.id)
            impact.junctions = junctions.filter { $0.tracks.contains(.planned(id)) }.map(\.id)
            let stops = Set(impact.stations.map(BlueprintStop.planned))
            impact.lines = lines.filter { !stops.isDisjoint(with: $0.stops) }.map(\.id)
        }
        return impact
    }

    /// Every reference to an item the plan does not have, once each, in the
    /// order the items are built.
    public var brokenReferences: [BlueprintProblem] {
        let segments = Set(segments.map(\.id)), stations = Set(stations.map(\.id))
        var problems: [BlueprintProblem] = []
        func check(_ item: BlueprintID, _ id: BlueprintID, in known: Set<BlueprintID>) {
            let problem = BlueprintProblem(item: item, reason: .missingItem(id))
            if !known.contains(id), !problems.contains(problem) { problems.append(problem) }
        }
        for station in self.stations {
            for case .planned(let id) in station.platforms.map(\.track) { check(station.id, id, in: segments) }
        }
        for junction in junctions {
            for case .planned(let id) in junction.tracks { check(junction.id, id, in: segments) }
        }
        for line in lines {
            for case .planned(let id) in line.stops { check(line.id, id, in: stations) }
        }
        return problems
    }

    // MARK: Inside

    private mutating func takeNumber() -> BlueprintID {
        defer { nextNumber += 1 }
        return BlueprintID(rawValue: nextNumber)
    }

    private mutating func take(_ id: BlueprintID) {
        stations.removeAll { $0.id == id }
        segments.removeAll { $0.id == id }
        junctions.removeAll { $0.id == id }
        lines.removeAll { $0.id == id }
    }

    private mutating func replace<Item: Identifiable>(_ item: Item, in items: WritableKeyPath<BlueprintPlan, [Item]>) -> Bool
    where Item.ID == BlueprintID {
        guard let index = self[keyPath: items].firstIndex(where: { $0.id == item.id }) else { return false }
        asOneEdit { $0[keyPath: items][index] = item }
        return true
    }

    private mutating func apply(_ edit: Edit) {
        Edit.apply(edit.stations, to: &stations)
        Edit.apply(edit.segments, to: &segments)
        Edit.apply(edit.junctions, to: &junctions)
        Edit.apply(edit.lines, to: &lines)
    }
}

/// One edit as the items it changed, before and after.
private struct Edit: Equatable, Codable, Sendable {
    struct Change<Item: Equatable & Codable & Sendable>: Equatable, Codable, Sendable {
        var before: Item?
        var after: Item?
    }

    var stations: [Change<BlueprintStation>]
    var segments: [Change<BlueprintTrackSegment>]
    var junctions: [Change<BlueprintJunction>]
    var lines: [Change<BlueprintLine>]

    var isEmpty: Bool { stations.isEmpty && segments.isEmpty && junctions.isEmpty && lines.isEmpty }

    var reversed: Edit {
        Edit(stations: Self.reversed(stations), segments: Self.reversed(segments), junctions: Self.reversed(junctions), lines: Self.reversed(lines))
    }

    private static func reversed<Item>(_ changes: [Change<Item>]) -> [Change<Item>] {
        changes.map { Change(before: $0.after, after: $0.before) }
    }

    static func changes<Item: Identifiable>(from old: [Item], to new: [Item]) -> [Change<Item>] where Item.ID == BlueprintID {
        let olds = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
        let news = Dictionary(uniqueKeysWithValues: new.map { ($0.id, $0) })
        return Set(olds.keys).union(news.keys).sorted().compactMap { id in
            olds[id] == news[id] ? nil : Change(before: olds[id], after: news[id])
        }
    }

    static func apply<Item: Identifiable>(_ changes: [Change<Item>], to items: inout [Item]) where Item.ID == BlueprintID {
        guard !changes.isEmpty else { return }
        let changed = Set(changes.flatMap { [$0.before?.id, $0.after?.id].compactMap { $0 } })
        items.removeAll { changed.contains($0.id) }
        items.append(contentsOf: changes.compactMap(\.after))
        items.sort { $0.id < $1.id }
    }
}

extension BlueprintJunction {
    /// The tracks it turns out of.
    var tracks: [BlueprintTrack] {
        [from, to].compactMap { if case .track(let track, _) = $0 { track } else { nil } }
    }
}

extension BlueprintPlan: Codable {
    private enum CodingKeys: String, CodingKey {
        case stations, segments, junctions, lines, nextNumber, undo, redo
    }

    /// Decodes a plan with its undo and redo, refusing one whose items are
    /// out of number order or whose next number is already taken.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stations = try container.decode([BlueprintStation].self, forKey: .stations)
        segments = try container.decode([BlueprintTrackSegment].self, forKey: .segments)
        junctions = try container.decode([BlueprintJunction].self, forKey: .junctions)
        lines = try container.decode([BlueprintLine].self, forKey: .lines)
        nextNumber = try container.decode(Int.self, forKey: .nextNumber)
        undoStack = try container.decode([Edit].self, forKey: .undo)
        redoStack = try container.decode([Edit].self, forKey: .redo)

        let kinds = [stations.map(\.id), segments.map(\.id), junctions.map(\.id), lines.map(\.id)]
        let ids = kinds.flatMap { $0 }
        let history = (undoStack + redoStack).flatMap { edit in
            edit.stations.flatMap { [$0.before?.id, $0.after?.id] } + edit.segments.flatMap { [$0.before?.id, $0.after?.id] }
                + edit.junctions.flatMap { [$0.before?.id, $0.after?.id] } + edit.lines.flatMap { [$0.before?.id, $0.after?.id] }
        }.compactMap { $0 }
        guard kinds.allSatisfy({ zip($0, $0.dropFirst()).allSatisfy(<) }), Set(ids).count == ids.count,
              (ids + history).allSatisfy({ 1 <= $0.rawValue && $0.rawValue < nextNumber }), nextNumber < .max
        else {
            throw DecodingError.dataCorruptedError(forKey: .nextNumber, in: container, debugDescription: "A blueprint's items need numbers of their own, in order.")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(stations, forKey: .stations)
        try container.encode(segments, forKey: .segments)
        try container.encode(junctions, forKey: .junctions)
        try container.encode(lines, forKey: .lines)
        try container.encode(nextNumber, forKey: .nextNumber)
        try container.encode(undoStack, forKey: .undo)
        try container.encode(redoStack, forKey: .redo)
    }
}

// MARK: - The order of work

/// A plan as steps to build one after another: every station, then every
/// segment, the stations' platforms (each needs its track), the junctions
/// (which cut the track they turn out of) and last the lines; by number
/// within each. So every step comes after all it needs, and one plan always
/// makes one order.
public struct BlueprintExecutionOrder: Hashable, Codable, Sendable {
    public enum Phase: Int, CaseIterable, Comparable, Codable, Sendable {
        case station, track, platform, junction, line

        public static func < (lhs: Phase, rhs: Phase) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public struct StepID: Hashable, Comparable, Codable, Sendable {
        public let phase: Phase
        public let item: BlueprintID

        public init(_ phase: Phase, _ item: BlueprintID) {
            self.phase = phase
            self.item = item
        }

        public static func < (lhs: StepID, rhs: StepID) -> Bool { (lhs.phase, lhs.item) < (rhs.phase, rhs.item) }
    }

    /// What a step builds.
    public enum Work: Hashable, Codable, Sendable {
        case station(BlueprintStation)
        case track(BlueprintTrackSegment)
        case platforms(BlueprintStation)
        case junction(BlueprintJunction)
        case line(BlueprintLine)
    }

    public struct Step: Hashable, Codable, Sendable, Identifiable {
        public let id: StepID
        public let work: Work
        /// The steps of the plan it needs built first, in order. An item it
        /// refers to that the plan does not have is not among them: the dry
        /// run reports that.
        public let needs: [StepID]
    }

    public let steps: [Step]

    public init(_ plan: BlueprintPlan) {
        let segments = Set(plan.segments.map(\.id))
        let stations = Dictionary(uniqueKeysWithValues: plan.stations.map { ($0.id, $0) })
        func tracks(_ tracks: [BlueprintTrack]) -> Set<StepID> {
            Set(tracks.compactMap { if case .planned(let id) = $0, segments.contains(id) { StepID(.track, id) } else { nil } })
        }
        var steps: [Step] = []
        func add(_ phase: Phase, _ item: BlueprintID, _ work: Work, needs: Set<StepID> = []) {
            steps.append(Step(id: StepID(phase, item), work: work, needs: needs.sorted()))
        }
        for station in plan.stations { add(.station, station.id, .station(station)) }
        for segment in plan.segments { add(.track, segment.id, .track(segment)) }
        for station in plan.stations where !station.platforms.isEmpty {
            add(.platform, station.id, .platforms(station), needs: tracks(station.platforms.map(\.track)).union([StepID(.station, station.id)]))
        }
        for junction in plan.junctions {
            // At a place, it joins the track the plan ends there.
            let places = [junction.from, junction.to].compactMap { if case .point(let place) = $0 { place } else { nil } }
            let ending = plan.segments.filter { places.contains($0.shape.from) || places.contains($0.shape.to) }
            add(.junction, junction.id, .junction(junction),
                needs: tracks(junction.tracks).union(ending.map { StepID(.track, $0.id) }))
        }
        for line in plan.lines {
            var needs: Set<StepID> = []
            for case .planned(let id) in line.stops {
                guard let station = stations[id] else { continue }
                needs.insert(StepID(station.platforms.isEmpty ? .station : .platform, id))
            }
            add(.line, line.id, .line(line), needs: needs)
        }
        self.steps = steps
    }

    // MARK: Building

    /// Builds every step in `world`, or, throwing, none of them. The
    /// passengers see one command (``GameWorld/editTrackAsOne(_:)``).
    /// Returns the stations and lines built, by their number in the plan.
    ///
    /// For the player's command that builds a blueprint; the app never
    /// calls it on the session's world outside a command.
    @discardableResult
    func build(in world: inout GameWorld, heights: HeightGrid? = nil) throws(BlueprintProblem) -> BlueprintBuilder {
        var builder = BlueprintBuilder(in: world, heights: heights)
        var problem: BlueprintProblem?
        do {
            try world.editTrackAsOne { (draft: inout GameWorld) throws(GameError) in
                do throws(BlueprintProblem) {
                    for step in steps { try builder.build(step, in: &draft) }
                } catch {
                    problem = error
                    throw .invalidTrackGeometry
                }
            }
        } catch {
            throw problem ?? BlueprintProblem(item: steps.last?.id.item ?? BlueprintID(rawValue: 0), reason: .refused(error))
        }
        return builder
    }

    /// Runs every step on a copy of `world` with money enough, and says what
    /// each costs, whether the cash covers them all, and the first that
    /// cannot be built. `world` is not touched, and the same plan on the
    /// same world always gives the same answer.
    public func dryRun(in world: GameWorld, heights: HeightGrid? = nil) -> BlueprintDryRun {
        var copy = world.trackPreviewCopy()
        var builder = BlueprintBuilder(in: copy, heights: heights)
        var results: [BlueprintDryRun.StepResult] = []
        var total = Money.zero
        var platformUpkeep = world.dailyStationUpkeep()
        var problem: BlueprintProblem?
        for step in steps {
            let balance = copy.economy.balance, standing = copy.placedBuildings
            do {
                try builder.build(step, in: &copy)
            } catch {
                // What it built before it was refused is on no estimate.
                problem = error
                break
            }
            let spent = balance - copy.economy.balance
            var demolition = Money.zero
            if spent > .zero, standing.count != copy.placedBuildings.count {
                let left = Set(copy.placedBuildings.map(\.id))
                demolition = world.clearingCost(of: standing.filter { !left.contains($0.id) })
            }
            platformUpkeep = copy.dailyStationUpkeep()
            total = total + spent
            results.append(BlueprintDryRun.StepResult(
                id: step.id, cumulativeCost: total,
                cost: BlueprintCost(of: step.id.phase, spent: spent, demolition: demolition, edge: builder.lastEdge, in: copy)
            ))
        }
        return BlueprintDryRun(
            steps: results, problem: problem,
            estimate: BlueprintCostEstimate(
                items: results, economy: world.economy,
                dailyUpkeepIncrease: BlueprintUpkeep.dailyIncrease(
                    of: Array(builder.lines.values), platforms: platformUpkeep - world.dailyStationUpkeep(), in: copy
                )
            )
        )
    }
}

/// What came of a ``BlueprintExecutionOrder/dryRun(in:heights:)``.
public struct BlueprintDryRun: Equatable, Sendable {
    public struct StepResult: Equatable, Sendable, Identifiable {
        public let id: BlueprintExecutionOrder.StepID
        /// What the plan costs up to and with this step.
        public let cumulativeCost: Money
        public let cost: BlueprintCost
    }

    /// The steps that can be built, in order: all, or those before ``problem``.
    public let steps: [StepResult]
    /// The first step that cannot be built whatever the cash.
    public let problem: BlueprintProblem?
    /// What ``steps`` come to.
    public let estimate: BlueprintCostEstimate

    /// Whether every step can be built and the cash covers them all, so
    /// building the plan now stops nowhere.
    public var isReady: Bool { problem == nil && estimate.isAffordable }

    /// The first step the cash does not reach, or `nil`.
    public var firstUnaffordableStep: BlueprintExecutionOrder.StepID? {
        estimate.isAffordable ? nil : steps.first { $0.cumulativeCost > estimate.cash }?.id
    }
}

// MARK: - What it costs

/// What was spent, by what it was spent on. The parts add up to
/// ``total`` exactly.
public struct BlueprintCost: Hashable, Sendable {
    public var stations = Money.zero
    /// Track on the ground, with its fill and cuttings.
    public var surfaceTrack = Money.zero
    /// Track on viaducts and bridges over land, with their tall piers.
    public var elevatedTrack = Money.zero
    /// Track in tunnels under land.
    public var undergroundTrack = Money.zero
    /// Track over or under water, on a bridge or in a tunnel.
    public var waterTrack = Money.zero
    /// What a guideway costs past ordinary track.
    public var guideway = Money.zero
    public var junctions = Money.zero
    /// Pulling down the company's buildings in the way.
    public var demolition = Money.zero

    public init() {}

    public var total: Money {
        stations + surfaceTrack + elevatedTrack + undergroundTrack + waterTrack + guideway + junctions + demolition
    }

    public static func + (lhs: BlueprintCost, rhs: BlueprintCost) -> BlueprintCost {
        var sum = lhs
        for part in [\BlueprintCost.stations, \.surfaceTrack, \.elevatedTrack, \.undergroundTrack, \.waterTrack, \.guideway, \.junctions, \.demolition] {
            sum[keyPath: part] = sum[keyPath: part] + rhs[keyPath: part]
        }
        return sum
    }

    /// Splits what a step `spent`, as `GameWorld` charged it.
    init(of phase: BlueprintExecutionOrder.Phase, spent: Money, demolition: Money, edge: TrackEdgeID?, in world: GameWorld) {
        self.demolition = demolition
        let rest = spent - demolition
        switch phase {
        case .station: stations = rest
        case .junction: junctions = rest
        case .platform, .line: surfaceTrack = rest // Free, both of them.
        case .track:
            guard rest > .zero, let edge, let section = world.longSection(of: edge) else {
                surfaceTrack = rest
                return
            }
            split(rest, over: section, price: world.chargedCosts.track.amount)
        }
    }

    /// Each pricing length at its structure's factor, as
    /// ``TrackLongSection/cost`` has them; the tall piers' part shared by
    /// height between land and water, and the ground's track, with its
    /// earthwork, what is left.
    private mutating func split(_ spent: Money, over section: TrackLongSection, price: Int64) {
        var land: Int64 = 0, water: Int64 = 0, tunnel: Int64 = 0
        var decks: Int64 = 0, landPiers: Int64 = 0, waterPiers: Int64 = 0
        // The samples between the two ends are the pricing lengths' middles.
        for sample in section.samples.dropFirst().dropLast() {
            let cost = price * sample.kind.structure.costFactor
            let isDeck = sample.kind == .viaduct || sample.kind == .bridge
            let pier = isDeck ? max(0, sample.height - TrackSectionRules.tallPier) : 0
            if isDeck { decks += cost - price }
            if sample.isWater {
                water += cost
                waterPiers += pier
            } else if isDeck {
                land += cost
                landPiers += pier
            } else if sample.kind == .tunnel {
                tunnel += cost
            }
        }
        let piers = section.cost.viaductsAndBridges.amount - decks
        if piers > 0, landPiers + waterPiers > 0 {
            let product = piers.multipliedFullWidth(by: waterPiers)
            let overWater = (landPiers + waterPiers).dividingFullWidth(product).quotient
            water += overWater
            land += piers - overWater
        }
        elevatedTrack = Money(land)
        waterTrack = Money(water)
        undergroundTrack = Money(tunnel)
        guideway = section.cost.guideway
        surfaceTrack = spent - elevatedTrack - waterTrack - undergroundTrack - guideway
    }
}

/// What a plan comes to against the cash there is.
public struct BlueprintCostEstimate: Equatable, Sendable {
    public let items: [BlueprintDryRun.StepResult]
    public let cost: BlueprintCost
    public let cash: Money
    public let isAffordable: Bool
    /// What the cash is short of ``total``; zero when it covers it.
    public let shortfall: Money
    /// What the plan adds to a month's fixed upkeep (``BlueprintUpkeep``).
    public let monthlyUpkeepIncrease: Money

    public var total: Money { cost.total }

    init(items: [BlueprintDryRun.StepResult], economy: GameEconomy, dailyUpkeepIncrease: Money) {
        self.items = items
        cost = items.reduce(BlueprintCost()) { $0 + $1.cost }
        cash = economy.balance
        isAffordable = economy.canAfford(cost.total)
        shortfall = isAffordable ? .zero : cost.total - economy.balance
        monthlyUpkeepIncrease = Money(dailyUpkeepIncrease.amount * BlueprintUpkeep.daysPerMonth)
    }
}

/// What new lines cost a day before any train runs on them, by the rates
/// GameCore settles an hour and a day at (`Operations.swift`): each line's
/// stations' running and staff, its route's upkeep and energy, and with the
/// annual taxes the platforms' upkeep. `BlueprintPlanTests` holds it to the
/// ledger of a day GameCore settled. On top of lines there already it may
/// differ by a dollar a charge, since GameCore rounds the network's sum.
/// Trains, a fuel spell and taxes are not in it.
enum BlueprintUpkeep {
    /// A month, as a line's monthly fee is paid (``LineAcquisition/monthlyFee``).
    static let daysPerMonth: Int64 = 30
    /// Running a station an hour and staffing it a day, in whole dollars.
    static let hourlyStationDollars: Int64 = 54
    static let dailyStationStaffDollars: Int64 = 1_860

    /// What `lines` and `platforms` more of platforms' upkeep cost a day.
    /// Nothing for a company that is not managed: no upkeep is settled.
    static func dailyIncrease(of lines: [LineID], platforms: Money, in world: GameWorld) -> Money {
        guard world.accounts.mode == .management else { return .zero }
        var stations: Int64 = 0, route: Int64 = 0
        for id in lines {
            guard let line = world.line(id: id) else { continue }
            stations += Int64(Set(line.stops).count)
            // Out to its far end, half of the round trip.
            if let journey = world.lineJourney(id) {
                route += journey.legs.prefix(journey.legs.count / 2).reduce(0) { $0 + $1.path.distance }
            }
        }
        let rules = world.ruleModifiers
        // Whole dollars, as each hour and each day is settled.
        func routeCost(_ dollarsPerKm: Int64) -> Money {
            let km = 1_000 * WorldCoordinate.unitsPerMetre
            return Money((2 * dollarsPerKm * route + km) / (2 * km) * 100)
        }
        let maintenance = rules.maintenanceCost(routeCost(TrackStructureComparison.hourlyMaintenancePerKmDollars))
        let hourly = rules.otherCost(Money(hourlyStationDollars * stations * 100)) + Money((maintenance.amount + 50) / 100 * 100)
        let daily = rules.otherCost(routeCost(TrackStructureComparison.dailyEnergyPerKmDollars) + Money(dailyStationStaffDollars * stations * 100))
        return Money(hourly.amount * 24) + daily + platforms
    }
}

// MARK: - Building a step

/// Builds steps with `GameWorld`'s commands and remembers which node, edge,
/// station and line each item of the plan became.
struct BlueprintBuilder {
    private(set) var stations: [BlueprintID: StationID] = [:]
    private(set) var lines: [BlueprintID: LineID] = [:]
    /// The edge the last step built; `nil` when it built none.
    private(set) var lastEdge: TrackEdgeID?

    private let heights: HeightGrid?
    private var nodes: [WorldCoordinate: TrackNodeID]
    /// Each track as it now lies: a turnout cuts an edge into two new ones,
    /// so the parts are followed from the edge's `from` end.
    private var parts: [BlueprintTrack: [TrackEdgeID]] = [:]

    init(in world: GameWorld, heights: HeightGrid?) {
        self.heights = heights
        nodes = Dictionary(world.network.nodes.map { ($0.position, $0.id) }, uniquingKeysWith: { first, _ in first })
    }

    mutating func build(_ step: BlueprintExecutionOrder.Step, in world: inout GameWorld) throws(BlueprintProblem) {
        lastEdge = nil
        do throws(Refusal) {
            switch step.work {
            case .station(let station):
                stations[station.id] = try refusing { () throws(GameError) in try world.buildStation(named: station.name, at: station.point).id }
            case .track(let segment):
                try build(segment, in: &world)
            case .platforms(let station):
                guard let id = stations[station.id] else { throw .missing(.missingItem(station.id)) }
                for platform in station.platforms {
                    let start = try place(on: platform.track, at: platform.start, in: world)
                    try refusing { () throws(GameError) in
                        try world.addTrackPlatform(id, on: start.edge, from: start.distance, to: start.distance + platform.end - platform.start)
                    }
                }
            case .junction(let junction):
                try build(junction, in: &world)
            case .line(let line):
                try build(line, in: &world)
            }
        } catch {
            throw BlueprintProblem(item: step.id.item, reason: error.reason)
        }
    }

    /// A reason not yet tied to the item it stopped.
    private enum Refusal: Error {
        case missing(BlueprintProblem.Reason)
        case game(GameError)

        var reason: BlueprintProblem.Reason {
            switch self {
            case .missing(let reason): reason
            case .game(let error): .refused(error)
            }
        }
    }

    private func refusing<Result>(_ command: () throws(GameError) -> Result) throws(Refusal) -> Result {
        do throws(GameError) { return try command() } catch { throw .game(error) }
    }

    private mutating func build(_ segment: BlueprintTrackSegment, in world: inout GameWorld) throws(Refusal) {
        let edge = try buildEdge(segment.shape, in: &world)
        parts[.planned(segment.id)] = [edge]
        lastEdge = edge
    }

    /// As the network tool lays a crossover: it leaves each track along it.
    private mutating func build(_ junction: BlueprintJunction, in world: inout GameWorld) throws(Refusal) {
        let tracks = junction.tracks
        guard tracks.count == Set(tracks).count else { throw .game(.invalidTrackGeometry) }
        let start = try position(of: junction.from, in: world), end = try position(of: junction.to, in: world)
        guard let curve = NetworkBuilding.curve(
            from: start.plan, leaving: try direction(of: junction.from, toward: end.plan, in: world),
            to: end.plan, leaving: try direction(of: junction.to, toward: start.plan, in: world)
        ) else { throw .game(.invalidTrackGeometry) }
        var shape = BlueprintTrackSegment.Shape(from: start, to: end, curve: curve, structure: junction.structure)
        // A curved track is cut at its nearest surveyed point, so the new
        // track runs between the nodes the cuts made.
        shape.from = try cut(junction.from, in: &world) ?? start
        shape.to = try cut(junction.to, in: &world) ?? end
        _ = try buildEdge(shape, in: &world)
    }

    /// Builds an edge of `shape` between the nodes at its ends, building
    /// those not there yet, with the ground under it read in first
    /// (decision 124).
    private mutating func buildEdge(_ shape: BlueprintTrackSegment.Shape, in world: inout GameWorld) throws(Refusal) -> TrackEdgeID {
        let geometry = TrackGeometry(from: shape.from, to: shape.to, curve: shape.curve, profile: shape.profile)
        let ground = [shape.from.plan, shape.to.plan] + (geometry.map(NetworkBuilding.surveyedPoints(of:)) ?? [])
        try refusing { () throws(GameError) in try world.readGround(under: ground, from: heights) }
        let from = try node(at: shape.from, in: &world), to = try node(at: shape.to, in: &world)
        return try refusing { () throws(GameError) in
            try world.buildTrackEdge(
                from: from, to: to, curve: shape.curve, profile: shape.profile, structure: shape.structure,
                mountain: shape.mountain, system: shape.system, gauge: shape.gauge
            )
        }
    }

    private mutating func node(at position: WorldCoordinate, in world: inout GameWorld) throws(Refusal) -> TrackNodeID {
        if let node = nodes[position] { return node }
        let node = try refusing { () throws(GameError) in try world.buildTrackNode(at: position) }
        nodes[position] = node
        return node
    }

    /// The edge `track` is at `distance` along it now, and where on that.
    private mutating func place(on track: BlueprintTrack, at distance: Int64, in world: GameWorld) throws(Refusal) -> NetworkEdgePoint {
        let edges = try edges(of: track, in: world)
        var rest = distance
        for edge in edges.dropLast() {
            let length = world.network.edge(edge)?.length ?? 0
            if rest < length { return NetworkEdgePoint(edge: edge, distance: rest) }
            rest -= length
        }
        return NetworkEdgePoint(edge: edges[edges.count - 1], distance: rest)
    }

    /// The edges `track` is made of now, never none.
    private mutating func edges(of track: BlueprintTrack, in world: GameWorld) throws(Refusal) -> [TrackEdgeID] {
        if let edges = parts[track] { return edges }
        switch track {
        case .planned(let id): throw .missing(.missingItem(id))
        case .built(let number):
            let edge = TrackEdgeID.edge(number)
            guard world.network.edge(edge) != nil else { throw .missing(.missingTrack(edge)) }
            parts[track] = [edge]
            return [edge]
        }
    }

    private mutating func position(of end: BlueprintJunction.End, in world: GameWorld) throws(Refusal) -> WorldCoordinate {
        switch end {
        case .point(let position): return position
        case .track(let track, let distance):
            let place = try place(on: track, at: distance, in: world)
            guard let position = world.position(of: .track(place), height: 0) else { throw .game(.invalidTrackGeometry) }
            return position
        }
    }

    /// The way track leaves `end` toward `point`: along the track there, or
    /// `nil` where there is none to join.
    private mutating func direction(of end: BlueprintJunction.End, toward point: PlanPoint, in world: GameWorld) throws(Refusal) -> PlanVector? {
        let direction: PlanVector?
        switch end {
        case .point(let position):
            guard let node = nodes[position], !world.joiningDirections(at: node).isEmpty else { return nil }
            direction = world.joiningDirection(at: node, toward: point)
        case .track(let track, let distance):
            direction = world.joiningDirection(at: try place(on: track, at: distance, in: world), toward: point)
        }
        guard let direction else { throw .game(.invalidTrackGeometry) }
        return direction
    }

    /// Cuts the track `end` is on there, and says where the new node lies;
    /// `nil` for an end at a place.
    private mutating func cut(_ end: BlueprintJunction.End, in world: inout GameWorld) throws(Refusal) -> WorldCoordinate? {
        guard case .track(let track, let distance) = end else { return nil }
        let place = try place(on: track, at: distance, in: world)
        let id = try refusing { () throws(GameError) in try world.splitTrackEdge(place.edge, at: place.distance) }
        guard let node = world.network.node(id) else { throw .game(.unknownTrackNode(id)) }
        let halves = node.ends.compactMap { world.network.edge($0.edge) }
        guard let before = halves.first(where: { $0.to == id }), let after = halves.first(where: { $0.from == id }) else {
            throw .game(.invalidTrackGeometry)
        }
        nodes[node.position] = id
        if let index = parts[track]?.firstIndex(of: place.edge) {
            parts[track]?.replaceSubrange(index...index, with: [before.id, after.id])
        }
        return node.position
    }

    private mutating func build(_ line: BlueprintLine, in world: inout GameWorld) throws(Refusal) {
        var stops: [StationID] = []
        for stop in line.stops {
            switch stop {
            case .planned(let id):
                guard let station = stations[id] else { throw .missing(.missingItem(id)) }
                stops.append(station)
            case .built(let id):
                guard world.station(id: id) != nil else { throw .missing(.missingStation(id)) }
                stops.append(id)
            }
        }
        let id = try refusing { () throws(GameError) in
            let id = try world.createLine(named: line.name, stops: stops).id
            if let color = line.color { try world.setLineColor(id, to: color) }
            if line.keepsRight == true { try world.setLineKeepsRight(id, to: true) }
            return id
        }
        // GameCore opens a line no train could run on; a plan does not.
        guard world.lineJourney(id) != nil else { throw .missing(.lineCannotRun) }
        lines[line.id] = id
    }
}

extension GameSession {
    /// What building `plan` now would come to, on the ground this session
    /// reads. Nothing in the game changes.
    public func blueprintDryRun(_ plan: BlueprintPlan) -> BlueprintDryRun {
        BlueprintExecutionOrder(plan).dryRun(in: world, heights: heights)
    }
}
