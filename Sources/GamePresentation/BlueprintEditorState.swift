import Foundation
import GameCore

// Blueprint mode (decision 1917): the map's taps draw a plan (decision
// 1887, ``BlueprintPlan``) instead of building. What the mode holds, what a
// tap puts on the plan, what the plan costs against the cash there is now,
// what stops it from being built, the plans kept by name, and the one
// command that builds all of it.
//
// A tap is read against ``BlueprintGround``, the world with the plan's
// stations and track standing on a copy, so it snaps, curves and levels by
// the network tool's own rules (``GameSession/edgePlan(from:to:in:raises:)``)
// and follows that tool's structure, height, gauge and double-track choices.
// Nothing here changes the world but ``GameSession/buildBlueprint(_:)``.

/// The blueprint's own colours, the same by day and night, so that what is
/// only drawn is never taken for track that stands: dashes in ``line`` with
/// a ``paper`` edge, and a ``paper``-on-``ink`` title.
public enum BlueprintInk {
    public static let ink = 0x1B4B8F
    public static let line = 0x1D5FD1
    public static let blocked = 0xC62828
    public static let paper = 0xFFFFFF
}

// MARK: - Tools and picks

/// What a tap on the map does in blueprint mode.
public enum BlueprintTool: String, CaseIterable, Hashable, Sendable {
    case track, station, line, erase

    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .track: language.text("Track", "軌道")
        case .station: language.text("Station", "車站")
        case .line: language.text("Line", "路線")
        case .erase: language.text("Erase", "擦除")
        }
    }

    public var systemImage: String {
        switch self {
        case .track: "point.topleft.down.to.point.bottomright.curvepath"
        case .station: "building.columns"
        case .line: "point.3.connected.trianglepath.dotted"
        case .erase: "eraser"
        }
    }

    /// What to tap next.
    public func hint(isUnderWay: Bool, in language: DisplayLanguage) -> String {
        switch (self, isUnderWay) {
        case (.track, false): language.text("Tap where the track starts.", "點軌道的起點。")
        case (.track, true): language.text("Tap where the track goes next, or its start again to stop.", "點軌道的下一點；再點一次起點就停止。")
        case (.station, _): language.text("Tap a track to put a station there.", "點軌道，在那裡設站。")
        case (.line, false): language.text("Tap the stations the line calls at, in order.", "依序點路線要停靠的車站。")
        case (.line, true): language.text("Tap the next station, then Finish Line.", "點下一站，最後按「完成路線」。")
        case (.erase, _): language.text("Tap something on the blueprint to erase it.", "點藍圖上的項目來擦除。")
        }
    }
}

/// An end of the next stretch, kept as what it is on the plan: the copy's
/// own numbers change with every edit.
public enum BlueprintPick: Hashable, Sendable {
    /// A new place, at the height the network tool builds at.
    case free(PlanPoint)
    /// Where track, planned or standing, ends.
    case end(WorldCoordinate)
    /// `distance` along a track, for a turnout there.
    case track(BlueprintTrack, distance: Int64, at: PlanPoint)

    public var place: PlanPoint {
        switch self {
        case .free(let point): point
        case .end(let position): position.plan
        case .track(_, _, let point): point
        }
    }
}

/// One item of the plan as the map draws it.
public struct BlueprintStroke: Hashable, Sendable, Identifiable {
    public let id: BlueprintID
    public let points: [PlanPoint]

    /// The place along it nearest its middle point.
    var middle: PlanPoint? { points.isEmpty ? nil : points[points.count / 2] }

    func distance(to point: PlanPoint) -> Double {
        let ends = zip(points, points.dropFirst())
        return ends.map { Self.distance(from: point, to: $0, $1) }.min() ?? .infinity
    }

    private static func distance(from point: PlanPoint, to a: PlanPoint, _ b: PlanPoint) -> Double {
        let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
        let px = Double(point.x - a.x), py = Double(point.y - a.y)
        let squared = dx * dx + dy * dy
        let t = squared > 0 ? min(1, max(0, (px * dx + py * dy) / squared)) : 0
        let x = px - t * dx, y = py - t * dy
        return (x * x + y * y).squareRoot()
    }
}

// MARK: - The ground a tap is read against

/// A world with the plan's stations and track on it, for reading a tap:
/// what cannot be built is left out. Thrown away with the next edit.
struct BlueprintGround: Sendable {
    private(set) var world: GameWorld
    private var segments: [TrackEdgeID: BlueprintID] = [:]
    private var stations: [StationID: BlueprintID] = [:]

    init(_ plan: BlueprintPlan, in world: GameWorld, heights: HeightGrid?) {
        self.world = world.trackPreviewCopy()
        var builder = BlueprintBuilder(in: world, heights: heights)
        for step in BlueprintExecutionOrder(plan).steps where step.id.phase <= .track {
            guard (try? builder.build(step, in: &self.world)) != nil else { continue }
            if let edge = builder.lastEdge { segments[edge] = step.id.item }
        }
        stations = Dictionary(uniqueKeysWithValues: builder.stations.map { ($0.value, $0.key) })
    }

    func track(of edge: TrackEdgeID) -> BlueprintTrack {
        segments[edge].map(BlueprintTrack.planned) ?? .built(edge.number)
    }

    func stop(of station: StationID) -> BlueprintStop {
        stations[station].map(BlueprintStop.planned) ?? .built(station)
    }

    /// The end or place on a track within `reach` of `point`, as the
    /// network tool snaps to it; `nil` where there is neither.
    func pick(at point: PlanPoint, reach: Int64) -> BlueprintPick? {
        if let node = world.trackNode(near: point, within: reach) { return .end(node.position) }
        guard let place = world.trackEdgePoint(near: point, within: reach), let edge = world.network.edge(place.edge),
              let at = world.trackGeometry(of: place.edge)?.location(at: place.distance).position.plan else { return nil }
        // Too near an end for a turnout: that end.
        for (node, distance) in [(edge.from, place.distance), (edge.to, edge.length - place.distance)] where distance < NetworkBuilding.minimumSpacing {
            if let node = world.network.node(node) { return .end(node.position) }
        }
        return .track(track(of: place.edge), distance: place.distance, at: at)
    }

    /// `pick` as the network tool's anchor on this world.
    func anchor(of pick: BlueprintPick) -> NetworkAnchor {
        switch pick {
        case .free(let point): return .point(point)
        case .end(let position):
            return world.network.nodes.first { $0.position == position }.map { .node($0.id) } ?? .point(position.plan)
        case .track(let track, let distance, let point):
            let edge: TrackEdgeID? = switch track {
            case .built(let number): .edge(number)
            case .planned(let id): segments.first { $0.value == id }?.key
            }
            return edge.map { .track(NetworkEdgePoint(edge: $0, distance: distance)) } ?? .point(point)
        }
    }

    /// The stretch of `length` centred on `place`, and those level beside
    /// it on a track laid as a pair with it.
    func platforms(at place: NetworkEdgePoint, length: Int64) -> (middle: PlanPoint, platforms: [BlueprintPlatform])? {
        guard let edge = world.network.edge(place.edge), let geometry = world.trackGeometry(of: place.edge) else { return nil }
        func stretch(on edge: TrackEdge, at distance: Int64) -> BlueprintPlatform {
            let length = min(length, edge.length)
            let start = min(max(0, distance - length / 2), edge.length - length)
            return BlueprintPlatform(on: track(of: edge.id), from: start, to: start + length)
        }
        let first = stretch(on: edge, at: place.distance)
        let middle = geometry.location(at: (first.start + first.end) / 2)
        var platforms = [first]
        for side in [PlatformTrackSide.left, .right] {
            let beside = DoubleTrack.beside(middle.position, way: middle.direction, side: side, distance: DoubleTrack.spacing)
            guard let found = world.trackEdgePoint(near: beside.plan, within: DoubleTrack.joinReach), found.edge != place.edge,
                  let other = world.network.edge(found.edge), other.length >= first.end - first.start,
                  let height = world.trackGeometry(of: found.edge)?.location(at: found.distance).position.z,
                  abs(height - middle.position.z) <= DoubleTrack.joinReach else { continue }
            platforms.append(stretch(on: other, at: found.distance))
            break
        }
        return (middle.position.plan, platforms)
    }
}

// MARK: - What stops it

/// One thing the player should look at before building, with where it is.
public struct BlueprintFinding: Hashable, Sendable, Identifiable {
    public enum Kind: Int, CaseIterable, Comparable, Hashable, Sendable {
        case unconnected, steep, conflict, other

        public static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }

        public var systemImage: String {
            switch self {
            case .unconnected: "link.badge.plus"
            case .steep: "arrow.up.right"
            case .conflict: "exclamationmark.triangle.fill"
            case .other: "exclamationmark.circle.fill"
            }
        }
    }

    public enum Reason: Hashable, Sendable {
        /// A problem that stops the plan (``BlueprintProblem``).
        case stops(BlueprintProblem.Reason)
        /// No track joins these two stops, one after the other, of a line.
        case noTrack(from: String, to: String)
        case noPlatform
        case noLine
        /// Steeper than ``BlueprintCheck/steepPerMille``, in whole per mille.
        case steep(Int64)
    }

    public struct ID: Hashable, Sendable {
        public let item: BlueprintID
        public let reason: Reason
    }

    public let item: BlueprintID
    /// The station's or line's name; `nil` for track.
    public let name: String?
    public let reason: Reason
    /// Where to look; `nil` when nothing of it is on the map.
    public let place: PlanPoint?

    public var id: ID { ID(item: item, reason: reason) }

    /// Whether the plan cannot be built until it is put right; the others
    /// are advice.
    public var blocks: Bool {
        switch reason {
        case .stops, .noTrack: true
        case .noPlatform, .noLine, .steep: false
        }
    }

    public var kind: Kind {
        switch reason {
        case .noTrack, .noPlatform, .noLine, .stops(.lineCannotRun): .unconnected
        case .steep, .stops(.refused(.trackTooSteep)), .stops(.refused(.turnoutTooSteep)): .steep
        case .stops(.refused(.trackConflict)), .stops(.refused(.trackTooClose)), .stops(.refused(.tracksWouldBeTooClose)),
             .stops(.refused(.trackEdgeHasPlatform)), .stops(.refused(.invalidPlatform)), .stops(.refused(.buildingOnTrack)),
             .stops(.refused(.buildingOnStation)): .conflict
        case .stops: .other
        }
    }

    /// "Track: too steep…", "Central: no line calls here."
    public func text(in language: DisplayLanguage) -> String {
        let subject = name ?? language.text("Track", "軌道")
        let said = said(in: language)
        return language.text("\(subject): \(said)", "\(subject)：\(said)")
    }

    private func said(in language: DisplayLanguage) -> String {
        switch reason {
        case .noTrack(let from, let to):
            language.text("No track joins \(from) and \(to).", "「\(from)」和「\(to)」之間沒有相連的軌道。")
        case .noPlatform: language.text("It has no platform on a track.", "沒有接上軌道的月台。")
        case .noLine: language.text("No line calls here yet.", "還沒有路線停靠。")
        case .steep(let perMille):
            language.text("A steep \(perMille)‰. Trains climb it slowly.", "坡度 \(perMille)‰，偏陡，列車爬坡會變慢。")
        case .stops(.missingItem), .stops(.missingTrack), .stops(.missingStation):
            language.text("What it joined is gone. Erase it and draw it again.", "原本相接的軌道或車站已經不在，請擦除後重畫。")
        case .stops(.lineCannotRun):
            language.text("A train can't run along all its stops.", "列車無法跑完它的每一站。")
        case .stops(.refused(let error)):
            switch error {
            case .trackConflict, .trackTooClose, .tracksWouldBeTooClose:
                language.text("Too close to another track. Move it, or build it higher or lower.", "離另一條軌道太近。請移開，或改用不同高度。")
            case .invalidPlatform, .trackEdgeHasPlatform:
                language.text(
                    "The platform needs level track that no other platform uses.", "月台要放在平坦、沒有其他月台的軌道上。"
                )
            default: error.playerMessage(in: language)
            }
        }
    }
}

/// A plan tried on a copy of the world: what it costs and what to put
/// right. Worked out off the main actor (``GameSession/blueprintCheck(_:)``).
public struct BlueprintCheck: Sendable {
    /// Track steeper than this is pointed out: 25‰, the ruling grade of
    /// Taiwan's main lines. GameCore refuses it only past
    /// ``TrackProfile/maximumGrade``.
    public static let steepPerMille: Int64 = 25
    /// How many problems are looked for: each is tried again without the
    /// items of those before it.
    static let problemLimit = 8

    /// The price of everything that can be built.
    public let estimate: BlueprintCostEstimate
    /// What stops the plan first, then advice; by kind and number in each.
    public let findings: [BlueprintFinding]
    /// The junctions' curves, which only the world gives.
    public let junctions: [BlueprintStroke]
    let ground: BlueprintGround

    public var isBlocked: Bool { findings.contains(where: \.blocks) }

    init(_ plan: BlueprintPlan, in world: GameWorld, heights: HeightGrid?) {
        var rest = plan
        var problems: [BlueprintProblem] = []
        var run = BlueprintExecutionOrder(rest).dryRun(in: world, heights: heights)
        while let problem = run.problem {
            problems.append(problem)
            guard problems.count < Self.problemLimit else { break }
            rest.removeWithReferences(problem.item)
            run = BlueprintExecutionOrder(rest).dryRun(in: world, heights: heights)
        }
        estimate = run.estimate
        ground = BlueprintGround(plan, in: world, heights: heights)
        let laid = BlueprintLaid(rest, in: world, heights: heights)
        junctions = laid.junctions
        let places = BlueprintPlaces(plan, junctions: laid.junctions, in: world)
        findings = (problems.map { places.finding(of: $0, laid: laid) } + places.advice(besides: Set(problems.map(\.item))))
            .sorted { ($0.blocks ? 0 : 1, $0.kind, $0.item) < ($1.blocks ? 0 : 1, $1.kind, $1.item) }
    }
}

/// The part of a plan that can be built, all of it on a copy.
private struct BlueprintLaid {
    var world: GameWorld
    var stations: [BlueprintID: StationID]
    var junctions: [BlueprintStroke] = []

    init(_ plan: BlueprintPlan, in world: GameWorld, heights: HeightGrid?) {
        self.world = world.trackPreviewCopy()
        var builder = BlueprintBuilder(in: world, heights: heights)
        for step in BlueprintExecutionOrder(plan).steps {
            guard (try? builder.build(step, in: &self.world)) != nil else { continue }
            // The newest edge: the cuts it makes come before it.
            if step.id.phase == .junction, let edge = self.world.network.edges.map(\.id).max(by: { $0.number < $1.number }),
               let points = self.world.trackGeometry(of: edge)?.points {
                junctions.append(BlueprintStroke(id: step.id.item, points: points.map(\.plan)))
            }
        }
        stations = builder.stations
    }

    /// Whether a train could go from `a` to `b` and back.
    func joins(_ a: StationID, _ b: StationID) -> Bool {
        var trial = world
        guard let line = try? trial.createLine(named: "-", stops: [a, b]).id else { return false }
        return trial.lineJourney(line) != nil
    }

    func station(at stop: BlueprintStop) -> StationID? {
        switch stop {
        case .planned(let id): stations[id]
        case .built(let id): id
        }
    }
}

/// Names and places of a plan's items.
private struct BlueprintPlaces {
    let plan: BlueprintPlan
    let world: GameWorld
    let strokes: [BlueprintID: BlueprintStroke]

    init(_ plan: BlueprintPlan, junctions: [BlueprintStroke], in world: GameWorld) {
        self.plan = plan
        self.world = world
        strokes = Dictionary((plan.strokes + junctions).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func name(of stop: BlueprintStop) -> String? {
        switch stop {
        case .planned(let id): plan.station(id)?.name
        case .built(let id): world.station(id: id)?.name
        }
    }

    private func place(of stop: BlueprintStop) -> PlanPoint? {
        switch stop {
        case .planned(let id): plan.station(id)?.point
        case .built(let id): world.station(id: id)?.location
        }
    }

    private func place(of end: BlueprintJunction.End) -> PlanPoint? {
        switch end {
        case .point(let position): position.plan
        case .track(.planned(let id), let distance): plan.segment(id)?.shape.geometry?.location(at: distance).position.plan
        case .track(.built(let number), let distance): world.trackGeometry(of: .edge(number))?.location(at: distance).position.plan
        }
    }

    func finding(of problem: BlueprintProblem, laid: BlueprintLaid) -> BlueprintFinding {
        let id = problem.item
        if let line = plan.line(id) {
            if problem.reason == .lineCannotRun {
                for (a, b) in zip(line.stops, line.stops.dropFirst()) {
                    guard let from = laid.station(at: a), let to = laid.station(at: b), !laid.joins(from, to),
                          let first = name(of: a), let second = name(of: b) else { continue }
                    return BlueprintFinding(item: id, name: line.name, reason: .noTrack(from: first, to: second), place: place(of: b))
                }
            }
            return BlueprintFinding(item: id, name: line.name, reason: .stops(problem.reason), place: line.stops.lazy.compactMap(place(of:)).first)
        }
        if let station = plan.station(id) {
            return BlueprintFinding(item: id, name: station.name, reason: .stops(problem.reason), place: station.point)
        }
        let place = strokes[id]?.middle ?? plan.junction(id).flatMap { place(of: $0.from) ?? place(of: $0.to) }
        return BlueprintFinding(item: id, name: nil, reason: .stops(problem.reason), place: place)
    }

    /// What can be built and yet is likely not what the player wants.
    func advice(besides stopped: Set<BlueprintID>) -> [BlueprintFinding] {
        let called = Set(plan.lines.flatMap(\.stops))
        let stations = plan.stations.compactMap { station -> BlueprintFinding? in
            guard !stopped.contains(station.id) else { return nil }
            let reason: BlueprintFinding.Reason
            if station.platforms.isEmpty { reason = .noPlatform }
            else if !called.contains(.planned(station.id)) { reason = .noLine }
            else { return nil }
            return BlueprintFinding(item: station.id, name: station.name, reason: reason, place: station.point)
        }
        let steep = plan.segments.compactMap { segment -> BlueprintFinding? in
            guard !stopped.contains(segment.id), let grade = segment.shape.geometry?.steepestGrade,
                  !grade.isNoSteeper(than: TrackGrade(rise: BlueprintCheck.steepPerMille, run: 1_000)) else { return nil }
            let perMille = (abs(grade.rise) * 1_000 + grade.run - 1) / grade.run
            return BlueprintFinding(item: segment.id, name: nil, reason: .steep(perMille), place: strokes[segment.id]?.middle)
        }
        return stations + steep
    }
}

extension BlueprintTrackSegment.Shape {
    /// `nil` when its ends and curve make no track.
    var geometry: TrackGeometry? { TrackGeometry(from: from, to: to, curve: curve, profile: profile) }
}

extension BlueprintPlan {
    /// The planned track, drawn from its own shape.
    var strokes: [BlueprintStroke] {
        segments.map { segment in
            let points = segment.shape.geometry?.points ?? [segment.shape.from, segment.shape.to]
            return BlueprintStroke(id: segment.id, points: points.map(\.plan))
        }
    }
}

// MARK: - The budget

/// A plan's price, part by part, against the cash there is now: the cash
/// moves with every tick, the price only with the plan and the network.
public struct BlueprintBudget: Equatable, Sendable {
    public enum Part: CaseIterable, Hashable, Sendable {
        case track, bridgesAndTunnels, stations, junctions, guideway, demolition

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .track: language.text("Track on the ground", "地面軌道")
            case .bridgesAndTunnels: language.text("Bridges and tunnels", "橋梁與隧道")
            case .stations: language.text("Stations", "車站")
            case .junctions: language.text("Turnouts and crossovers", "道岔與渡線")
            case .guideway: language.text("Special track", "特殊軌道")
            case .demolition: language.text("Clearing your buildings", "拆除自己的建物")
            }
        }

        /// Shown even at nothing.
        var alwaysShows: Bool { self == .track || self == .bridgesAndTunnels || self == .stations }
    }

    public struct Row: Hashable, Sendable, Identifiable {
        public let part: Part
        public let amount: Money
        public var id: Part { part }
    }

    /// They add up to ``total``.
    public let rows: [Row]
    public let total: Money
    public let cash: Money
    /// Zero when the cash covers it.
    public let shortfall: Money
    public let monthlyUpkeepIncrease: Money

    public init(_ estimate: BlueprintCostEstimate, economy: GameEconomy) {
        let cost = estimate.cost
        rows = Part.allCases.compactMap { part in
            let amount = switch part {
            case .track: cost.surfaceTrack
            case .bridgesAndTunnels: cost.elevatedTrack + cost.undergroundTrack + cost.waterTrack
            case .stations: cost.stations
            case .junctions: cost.junctions
            case .guideway: cost.guideway
            case .demolition: cost.demolition
            }
            return amount == .zero && !part.alwaysShows ? nil : Row(part: part, amount: amount)
        }
        total = cost.total
        cash = economy.balance
        shortfall = economy.canAfford(cost.total) ? .zero : BuildQuoteSummary.gap(cost.total, economy.balance)
        monthlyUpkeepIncrease = estimate.monthlyUpkeepIncrease
    }

    public var isAffordable: Bool { shortfall == .zero }

    /// "Short by NT$1,200,000", or what is left once it is built.
    public func fundsText(in language: DisplayLanguage) -> String {
        guard isAffordable else {
            let gap = shortfall.wholeText
            return language.text("Short by \(gap)", "資金缺口 \(gap)")
        }
        let left = (cash - total).wholeText
        return language.text("Cash left after building: \(left)", "完工後剩餘資金 \(left)")
    }
}

// MARK: - Kept plans

/// A plan the player kept under a name.
public struct SavedBlueprint: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var plan: BlueprintPlan

    /// "5 stations · 2 lines".
    public func summary(in language: DisplayLanguage) -> String {
        let stations = plan.stations.count, tracks = plan.segments.count + plan.junctions.count, lines = plan.lines.count
        return language.text("Stations: \(stations) · Track: \(tracks) · Lines: \(lines)", "車站 \(stations) 座 · 軌道 \(tracks) 段 · 路線 \(lines) 條")
    }
}

/// The plans kept on this device for each map, as the camera spots are
/// (``CameraSpotStore``): never in the save. What a plan joined that another
/// game on the same map does not have shows in its check.
public enum BlueprintStore {
    public static let maximumPlans = 10

    static func key(for world: GameWorld) -> String { "blueprints.v1." + CameraSpotStore.mapKey(for: world) }

    /// Those that can still be read, newest first.
    public static func plans(for world: GameWorld, in defaults: UserDefaults = .standard) -> [SavedBlueprint] {
        guard let data = defaults.data(forKey: key(for: world)) else { return [] }
        return (try? JSONDecoder().decode([SavedBlueprint].self, from: data)) ?? []
    }

    /// Keeps `saved` in the place of the plan with its number, or as a new
    /// one; `false` when ``maximumPlans`` are kept already.
    @discardableResult
    public static func keep(_ saved: SavedBlueprint, for world: GameWorld, in defaults: UserDefaults = .standard) -> Bool {
        var plans = plans(for: world, in: defaults)
        plans.removeAll { $0.id == saved.id }
        guard plans.count < maximumPlans else { return false }
        plans.insert(saved, at: 0)
        return write(plans, for: world, in: defaults)
    }

    public static func remove(_ id: UUID, for world: GameWorld, in defaults: UserDefaults = .standard) {
        write(plans(for: world, in: defaults).filter { $0.id != id }, for: world, in: defaults)
    }

    @discardableResult
    private static func write(_ plans: [SavedBlueprint], for world: GameWorld, in defaults: UserDefaults) -> Bool {
        guard let data = try? JSONEncoder().encode(plans) else { return false }
        defaults.set(data, forKey: key(for: world))
        return true
    }
}

// MARK: - The mode

/// Blueprint mode on the game screen: the plan being drawn, the tool in
/// hand and what its last check said. A value the screen keeps, never the
/// save; leaving the mode keeps the plan.
public struct BlueprintEditorState: Sendable {
    /// When a check was worked out: another edit or command makes it old.
    public struct Moment: Hashable, Sendable {
        let edits: Int
        let revision: Int
    }

    public private(set) var isOn = false
    public private(set) var plan = BlueprintPlan()
    public private(set) var tool = BlueprintTool.track
    /// Where the next stretch starts.
    public private(set) var start: BlueprintPick?
    /// The stops of the line being picked.
    public private(set) var stops: [BlueprintStop] = []
    /// The kept plan this one is, once saved or opened.
    public private(set) var saved: (id: UUID, name: String)?
    public private(set) var hasUnsavedChanges = false
    /// The plan's track, then its junctions once checked.
    public private(set) var strokes: [BlueprintStroke] = []

    /// The start was tapped, not where the last stretch ended.
    private var startIsTapped = false
    private var edits = 0
    private var latest: (moment: Moment, check: BlueprintCheck)?

    public init() {}

    /// What the tool in hand has begun and not finished.
    public var isUnderWay: Bool {
        switch tool {
        case .track: start != nil
        case .line: !stops.isEmpty
        case .station, .erase: false
        }
    }

    public var canUndo: Bool { !stops.isEmpty || startIsTapped || plan.canUndo }
    public var canRedo: Bool { stops.isEmpty && !startIsTapped && plan.canRedo }
    public var canFinishLine: Bool { stops.count >= 2 }
    /// Where the line being picked calls, for the map.
    public private(set) var stopPlaces: [PlanPoint] = []

    // MARK: In and out

    /// Opens the mode with the network tool's stretch put away, whose
    /// choices of structure and height the blueprint's track follows.
    @MainActor
    public mutating func enter(in session: GameSession) {
        session.selectTool(.network)
        session.setNetworkMode(.build)
        session.clearNetworkDraft()
        isOn = true
    }

    /// Back to building; the plan stays for the next time.
    public mutating func leave() {
        isOn = false
        latest = nil
        putDown()
    }

    public mutating func choose(_ tool: BlueprintTool) {
        guard tool != self.tool else { return }
        putDown()
        self.tool = tool
    }

    private mutating func putDown() {
        start = nil
        startIsTapped = false
        stops = []
        stopPlaces = []
    }

    /// After every change of ``plan``.
    private mutating func edited() {
        edits += 1
        strokes = plan.strokes + (latest?.check.junctions ?? []).filter { plan.junction($0.id) != nil }
        hasUnsavedChanges = !plan.isEmpty
    }

    // MARK: Checking

    @MainActor
    public func moment(in session: GameSession) -> Moment { Moment(edits: edits, revision: session.commandRevision) }

    /// The last check, while the plan and the network are still what it
    /// looked at.
    @MainActor
    public func check(in session: GameSession) -> BlueprintCheck? {
        latest.flatMap { $0.moment == moment(in: session) ? $0.check : nil }
    }

    /// Takes a check worked out for `moment`; an old one is dropped.
    @MainActor
    public mutating func take(_ check: BlueprintCheck, at moment: Moment, in session: GameSession) {
        guard isOn, moment == self.moment(in: session) else { return }
        latest = (moment, check)
        strokes = plan.strokes + check.junctions
    }

    /// The last check, old or not, so its figures stay on screen while the
    /// next is worked out.
    public var lastCheck: BlueprintCheck? { plan.isEmpty ? nil : latest?.check }

    /// The items the last check found cannot be built.
    public var blockedItems: Set<BlueprintID> { Set((lastCheck?.findings ?? []).filter(\.blocks).map(\.item)) }

    /// Whether all of it can be built now.
    @MainActor
    public func canBuild(in session: GameSession) -> Bool {
        guard isOn, !plan.isEmpty, session.tutorial == nil, let check = check(in: session), !check.isBlocked else { return false }
        return session.world.economy.canAfford(check.estimate.total)
    }

    @MainActor
    private func ground(in session: GameSession) -> BlueprintGround {
        check(in: session)?.ground ?? BlueprintGround(plan, in: session.world, heights: session.heights)
    }

    // MARK: Drawing

    /// A tap at `point`, reaching `reach` world units, with the tool in
    /// hand. What cannot be drawn is said in the session's message.
    @MainActor
    public mutating func tap(at point: PlanPoint, reach: Int64, in session: GameSession) {
        guard isOn, session.world.bounds.contains(point) else { return }
        session.message = nil
        let ground = ground(in: session)
        switch tool {
        case .track: tapTrack(at: point, reach: reach, on: ground, in: session)
        case .station: tapStation(at: point, reach: reach, on: ground, in: session)
        case .line: tapStop(at: point, reach: reach, on: ground, in: session)
        case .erase: erase(at: point, reach: reach, on: ground, in: session)
        }
    }

    @MainActor
    private mutating func tapTrack(at point: PlanPoint, reach: Int64, on ground: BlueprintGround, in session: GameSession) {
        // A junction's own end is no node of the ground's.
        let junction = plan.junctions.flatMap { [$0.from, $0.to] }.compactMap { end -> WorldCoordinate? in
            if case .point(let place) = end, GameSession.distance(place.plan, point) <= Double(reach) { place } else { nil }
        }.first
        let pick = (session.networkSnapsToTrack ? ground.pick(at: point, reach: reach) ?? junction.map(BlueprintPick.end) : nil) ?? .free(point)
        guard let start else {
            start = pick
            startIsTapped = true
            return
        }
        if pick == start || GameSession.distance(start.place, point) <= Double(reach) {
            putDown()
            return
        }
        lay(from: start, to: pick, on: ground, in: session)
    }

    /// Puts the stretch from `start` to `end` on the plan, as the network
    /// tool would lay it, and goes on from its end.
    @MainActor
    private mutating func lay(from start: BlueprintPick, to end: BlueprintPick, on ground: BlueprintGround, in session: GameSession) {
        func refuse(_ text: String) { session.message = StatusMessage(kind: .failure, text: text) }
        if case .track(let a, _, _) = start, case .track(let b, _, _) = end, a == b {
            refuse(session.language.text("Pick a different track to join.", "請接到另一條軌道。"))
            return
        }
        var world = ground.world
        try? world.readGround(under: [start.place, end.place], from: session.heights)
        let first: EdgePlan
        switch session.edgePlan(from: ground.anchor(of: start), to: ground.anchor(of: end), in: world, raises: NetworkRaises()) {
        case .success(let found): first = found
        case .failure(let problem):
            refuse(problem.text(in: session.language))
            return
        }
        // An end kept by its place stays at its height.
        func position(_ pick: BlueprintPick, _ found: WorldCoordinate) -> WorldCoordinate {
            if case .end(let place) = pick { place } else { found }
        }
        func shape(_ plan: EdgePlan, gauge: TrackGauge?) -> BlueprintTrackSegment.Shape {
            BlueprintTrackSegment.Shape(from: plan.from, to: plan.to, curve: plan.curve, profile: plan.profile,
                                        structure: session.networkStructure, system: session.networkSystem, gauge: gauge)
        }
        let to = position(end, first.to)
        let turnsOut = [start, end].contains { if case .track = $0 { true } else { false } }
        if turnsOut {
            func junctionEnd(_ pick: BlueprintPick, _ found: WorldCoordinate) -> BlueprintJunction.End {
                if case .track(let track, let distance, _) = pick { .track(track, distance: distance) } else { .point(position(pick, found)) }
            }
            plan.addJunction(from: junctionEnd(start, first.from), to: junctionEnd(end, first.to), structure: session.networkStructure)
        } else {
            var main = first, parallel: EdgePlan?
            if session.networkBuildsDouble {
                (main, parallel) = session.doublePlans(first, in: world)
                guard parallel != nil else {
                    refuse(GameSession.noParallelText(in: session.language))
                    return
                }
            }
            var laid = shape(main, gauge: session.networkGauge)
            laid.from = position(start, laid.from)
            laid.to = to
            let beside = parallel.map { shape($0, gauge: session.networkGauge) }
            plan.asOneEdit { plan in
                plan.addSegment(laid)
                if let beside { plan.addSegment(beside) }
            }
        }
        startIsTapped = false
        if case .track = end { self.start = nil } else { self.start = .end(to) }
        edited()
    }

    @MainActor
    private mutating func tapStation(at point: PlanPoint, reach: Int64, on ground: BlueprintGround, in session: GameSession) {
        let length = Int64(GameSession.defaultPlatformCars) * session.world.platformCarLength
        guard let place = ground.world.trackEdgePoint(near: point, within: reach),
              let site = ground.platforms(at: place, length: length) else {
            session.message = StatusMessage(kind: .failure, text: session.language.text(
                "Tap a track: a station needs one for its platform.", "請點在軌道上：車站的月台要有軌道。"
            ))
            return
        }
        let name = GameSession.suggestedStationName(
            for: ground.world, at: site.middle, in: session.language, railways: session.railways, placeNames: session.placeNames
        )
        plan.addStation(named: name, at: site.middle, platforms: site.platforms)
        edited()
    }

    @MainActor
    private mutating func tapStop(at point: PlanPoint, reach: Int64, on ground: BlueprintGround, in session: GameSession) {
        guard let station = ground.world.station(near: point, within: reach) else {
            session.message = StatusMessage(kind: .failure, text: session.language.text("Tap a station.", "請點車站。"))
            return
        }
        let stop = ground.stop(of: station.id)
        // The last one again takes it off.
        if stop == stops.last {
            stops.removeLast()
            stopPlaces.removeLast()
        } else {
            stops.append(stop)
            stopPlaces.append(station.location)
        }
    }

    /// Puts the line picked on the plan.
    @MainActor
    public mutating func finishLine(in session: GameSession) {
        guard canFinishLine else { return }
        let taken = Set(session.world.lines.map(\.name) + plan.lines.map(\.name))
        var number = session.world.lines.count + plan.lines.count + 1
        let word = session.language.text("Line", "路線")
        func name() -> String { "\(word) \(number)" }
        while taken.contains(name()) { number += 1 }
        plan.addLine(named: name(), stops: stops)
        putDown()
        edited()
    }

    @MainActor
    private mutating func erase(at point: PlanPoint, reach: Int64, on ground: BlueprintGround, in session: GameSession) {
        // Stations by the plan, not the ground: one refused there shows too.
        let station = plan.stations.map { (id: $0.id, distance: GameSession.distance($0.point, point)) }.min { $0.distance < $1.distance }
        let track = strokes.map { (id: $0.id, distance: $0.distance(to: point)) }.min { $0.distance < $1.distance }
        guard let id = [station, track].compactMap({ $0 }).first(where: { $0.distance <= Double(reach) })?.id else {
            session.message = StatusMessage(kind: .failure, text: session.language.text(
                "Nothing on the blueprint here.", "這裡沒有藍圖的項目。"
            ))
            return
        }
        erase(id)
    }

    /// Takes an item off the plan with what refers to it.
    public mutating func erase(_ id: BlueprintID) {
        plan.removeWithReferences(id)
        edited()
    }

    // MARK: Taking back

    /// Takes back the last pick of a line or the start tapped, or else the
    /// last edit.
    public mutating func undo() {
        if !stops.isEmpty {
            stops.removeLast()
            stopPlaces.removeLast()
        } else if startIsTapped {
            putDown()
        } else if plan.undo() {
            putDown()
            edited()
        }
    }

    public mutating func redo() {
        guard canRedo, plan.redo() else { return }
        putDown()
        edited()
    }

    /// Empties the plan, as one edit that ``undo()`` takes back.
    public mutating func clear() {
        putDown()
        guard !plan.isEmpty else { return }
        plan.asOneEdit { plan in
            for id in plan.lines.map(\.id) + plan.junctions.map(\.id) + plan.stations.map(\.id) + plan.segments.map(\.id) { plan.remove(id) }
        }
        edited()
    }

    // MARK: Kept plans

    /// The name to offer for keeping it.
    @MainActor
    public func suggestedName(among kept: [SavedBlueprint], in language: DisplayLanguage) -> String {
        if let saved { return saved.name }
        let taken = Set(kept.map(\.name))
        var number = 1
        func name() -> String { language.text("Blueprint \(number)", "藍圖 \(number)") }
        while taken.contains(name()) { number += 1 }
        return name()
    }

    /// Keeps the plan as `name`, over the one it was opened from; `false`,
    /// with why said, for an empty name or when no more are kept.
    @MainActor
    @discardableResult
    public mutating func save(as name: String, in session: GameSession, defaults: UserDefaults = .standard) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !plan.isEmpty else { return false }
        let kept = SavedBlueprint(id: saved?.id ?? UUID(), name: name, plan: plan)
        guard BlueprintStore.keep(kept, for: session.world, in: defaults) else {
            let limit = BlueprintStore.maximumPlans
            session.message = StatusMessage(kind: .failure, text: session.language.text(
                "You can keep \(limit) blueprints. Delete one first.", "最多可存 \(limit) 份藍圖，請先刪除一份。"
            ))
            return false
        }
        saved = (kept.id, name)
        hasUnsavedChanges = false
        session.message = StatusMessage(kind: .success, text: session.language.text("Saved “\(name)”.", "已儲存「\(name)」。"))
        return true
    }

    /// Puts a kept plan in the place of the one being drawn.
    public mutating func open(_ kept: SavedBlueprint) {
        putDown()
        latest = nil
        plan = kept.plan
        saved = (kept.id, kept.name)
        edited()
        hasUnsavedChanges = false
    }

    /// Deletes a kept plan; the one being drawn stays, unsaved.
    @MainActor
    public mutating func delete(_ kept: SavedBlueprint, in session: GameSession, defaults: UserDefaults = .standard) {
        BlueprintStore.remove(kept.id, for: session.world, in: defaults)
        guard saved?.id == kept.id else { return }
        saved = nil
        hasUnsavedChanges = !plan.isEmpty
    }

    // MARK: Building

    /// What the confirmation asks: how much of what, and for how much.
    @MainActor
    public func confirmation(in session: GameSession) -> String? {
        guard let check = check(in: session) else { return nil }
        let language = session.language, budget = BlueprintBudget(check.estimate, economy: session.world.economy)
        let stations = plan.stations.count, tracks = plan.segments.count + plan.junctions.count, lines = plan.lines.count
        let total = budget.total.wholeText, funds = budget.fundsText(in: language), monthly = budget.monthlyUpkeepIncrease.wholeText
        var said = [
            language.text("Stations: \(stations) · Track: \(tracks) · Lines: \(lines)", "車站 \(stations) 座 · 軌道 \(tracks) 段 · 路線 \(lines) 條"),
            language.text("Total \(total)", "合計 \(total)"), funds,
        ]
        if budget.monthlyUpkeepIncrease > .zero {
            said.append(language.text("Upkeep rises by \(monthly) a month, before trains.", "每月固定費用增加 \(monthly)（不含列車）。"))
        }
        return said.joined(separator: "\n")
    }

    /// Builds all of it, or none. Built, the plan is done with and the mode
    /// closes; a plan kept by name stays kept.
    @MainActor
    @discardableResult
    public mutating func build(in session: GameSession) -> Bool {
        guard canBuild(in: session), session.buildBlueprint(plan) else { return false }
        self = BlueprintEditorState()
        return true
    }
}

// MARK: - The session

extension GameSession {
    /// ``BlueprintCheck`` of `plan` on the world now, worked out off the
    /// main actor: it builds the plan on copies.
    public func blueprintCheck(_ plan: BlueprintPlan) async -> BlueprintCheck {
        let world = world, heights = heights
        return await Task.detached(priority: .userInitiated) { BlueprintCheck(plan, in: world, heights: heights) }.value
    }

    /// Builds the whole plan as one command (one ``undo()``), or, refused,
    /// nothing, with why.
    @discardableResult
    public func buildBlueprint(_ plan: BlueprintPlan) -> Bool {
        let built = perform(.buildBlueprint(BlueprintExecutionOrder(world.runsOnTheRight ? plan.keepingRight() : plan))) { _, before, world in
            let cost = Money(before.economy.balance.amount - world.economy.balance.amount).wholeText
            let said = language.text("Built the whole blueprint for \(cost).", "已依藍圖全部蓋好，花費 \(cost)。")
            guard !plan.lines.isEmpty else { return said }
            return said + BuildQuoteSummary.sentenceGap(in: language)
                + language.text("Add trains in the Lines panel to open its lines.", "到路線面板加上列車就能通車。")
        } != nil
        if built, let place = plan.stations.first?.point ?? plan.segments.first?.shape.from.plan { notePutUp(at: place) }
        return built
    }

    /// ``PlayerCommand/buildBlueprint(_:)`` on `world`: a new station's
    /// riders are set as ``PlayerCommand/addPlatform(_:)`` sets them.
    func apply(_ order: BlueprintExecutionOrder, to world: inout GameWorld) throws(GameError) {
        let built: BlueprintBuilder
        do throws(BlueprintProblem) { built = try order.build(in: &world, heights: heights) } catch {
            if case .refused(let refusal) = error.reason { throw refusal }
            throw .invalidTrackGeometry
        }
        guard world.accounts.mode == .management, !world.landDemand else { return }
        for id in built.stations.values.sorted() {
            guard let station = world.station(id: id) else { continue }
            try world.setStationDemand(id, to: Self.newStationDemand(at: station.location, in: world, population: population, places: places))
        }
    }
}
