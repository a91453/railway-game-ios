import GameCore

// Building the track network at any angle (Stage C1). GameCore has had the
// continuous network since Stage S3 (nodes at world coordinates, straight and
// cubic Bézier edges, heights and structures from S4, platforms from S4/S5);
// this file is what the network tool needs to lay it from taps on the map:
// which node or point a tap means, the curve that joins existing track
// smoothly, and what the stretch would cost, worked out by running the very
// commands on a copy of the world. Nothing here is a game rule: GameCore
// decides whether the track can be built, and a refused build changes
// nothing.

/// One end of the stretch of track the network tool lays: a node of the
/// track network, or a point where a new node goes.
public enum NetworkAnchor: Hashable, Sendable {
    case node(TrackNodeID)
    case point(PlanPoint)
    /// A place in the middle of an edge: building there first splits the
    /// edge (`GameWorld.splitTrackEdge(_:at:)`), so the new track leaves
    /// it as a turnout.
    case track(NetworkEdgePoint)
}

/// What a tap does with the network tool.
public enum NetworkToolMode: CaseIterable, Hashable, Sendable {
    /// Taps pick the two ends of a new stretch of track.
    case build
    /// A tap picks a place on an edge for a station, built with its
    /// platforms and tracks in the layout picked (decision 507).
    case platform
    /// A tap picks an edge to remove.
    case remove
    /// A tap picks a place on single track for a passing loop (decision
    /// 204).
    case passingLoop
    /// A tap picks the end of a track for a depot's sidings (decision
    /// 213).
    case depot
    /// Decision 574: taps put down a cable car's stations (and angle
    /// stations) in order; the rope runs straight between them.
    case cableway

    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .build: language.text("Lay", "鋪設")
        case .platform: language.text("Station", "車站")
        case .remove: language.text("Remove", "拆除")
        case .passingLoop: language.text("Loop", "待避")
        case .depot: language.text("Depot", "機廠")
        case .cableway: language.text("Cable car", "纜車")
        }
    }
}

/// A place on an edge of the track network: `distance` along it from its
/// `from` node.
public struct NetworkEdgePoint: Hashable, Sendable {
    public let edge: TrackEdgeID
    public let distance: Int64

    public init(edge: TrackEdgeID, distance: Int64) {
        self.edge = edge
        self.distance = distance
    }
}

/// The stretch of track the network tool would build between its two
/// anchors, as GameCore would build it.
public struct NetworkPreview: Hashable, Sendable {
    public let curve: TrackCurve
    public let profile: TrackProfile
    /// The centre line, for drawing; just the two ends when the network
    /// tool refuses them before asking GameCore, or they make no edge.
    public let points: [WorldCoordinate]
    /// The length in world units (horizontal chainage); the straight
    /// distance between the ends without a curve; for a traced stretch
    /// refused from its first edge, the whole way as drawn (decision 513).
    public let length: Int64
    public let startHeight: Int64
    public let endHeight: Int64
    /// Whether it joins the track already at its start, or at its end: it
    /// leaves that node the opposite way to an edge ending there, so trains
    /// pass from one to the other.
    public let joinsStart: Bool
    public let joinsEnd: Bool
    /// What GameCore charged for it on a copy of the world, or `nil` when
    /// it refused.
    public let cost: Money?
    /// Why GameCore refused it, as the player reads it; `nil` when it
    /// would be built.
    public let problem: String?
    /// ``problem`` in the one short line the map's ✕ ✓ pill says
    /// (decision 803, continued): no figures, no conditions; `nil` where
    /// there is no shorter way to say it, and the pill says it whole.
    public var problemBrief: String? = nil
    /// The company's buildings it would pull down (decision 95); the cost
    /// includes what demolishing them costs.
    public var cleared: [PlacedBuilding] = []
    /// What the cost is made of (decision 124, H3): the track's parts and
    /// what pulling down ``cleared`` costs; `nil` when GameCore refused it.
    public var costParts: NetworkCostParts? = nil
    /// The new edge over the ground, for the build card's long section
    /// (decision 124, H3); `nil` when GameCore refused it, and for an X
    /// crossover, which is level.
    public var longSection: TrackLongSection? = nil
    /// A double track's crossovers where it joins the track there
    /// (decision 204, later), each a centre line, drawn like the stretch.
    public var crossovers: [[WorldCoordinate]] = []
    /// What the double track does about joining the track there: the
    /// crossovers it adds, or why it adds none; `nil` when it joins none.
    /// A traced stretch whose track count the real line decided says so
    /// first (decision 247, later).
    public var crossoverNote: String? = nil
    /// How many edges a stretch traced along a real line has (decision
    /// 213); `nil` for one stretch.
    public var traced: Int? = nil
    /// Whether a traced stretch is double (`true`) or single (`false`)
    /// because the real line is there (decision 247, later); `nil` where
    /// the player chose or the real data says nothing.
    public var tracedDouble: Bool? = nil
    /// Where a traced stretch stops and why; `nil` when it reaches the
    /// picked end.
    public var traceNote: String? = nil
    /// The rest of a traced stretch after it stops, drawn as one that
    /// cannot be built.
    public var unbuilt: [WorldCoordinate] = []
    /// Decision 468: the track already laid that a traced stretch joins
    /// and skips, drawn as already there; and the new track's pieces
    /// between it (``points`` runs through both).
    public var existing: [[WorldCoordinate]] = []
    public var newPieces: [[WorldCoordinate]] = []
    /// Decision 468, later: the real line for sale a traced stretch runs
    /// along, which the player may buy as it is (``GameSession/tracedSaleHint``).
    public var forSale: RealBranchLine? = nil
    /// Decision 629: GameCore's refusal, for the build card to offer the
    /// height that gets round it; `nil` when it would be built.
    public var refusal: GameError? = nil
    /// Decision 826: its slow curves, tightest curve and steepest grade,
    /// for the map; `nil` until the session works them out with the
    /// preview (``GameSession/networkPreview``).
    public var marks: TrackPreviewMarks? = nil
}

/// What a stretch of track the network tool would build costs, part by
/// part (decision 124, H3), worked out by GameCore on the copy of the world
/// the preview builds it on: the parts add up to ``NetworkPreview/cost``.
public struct NetworkCostParts: Hashable, Sendable {
    public let track: TrackCostParts
    /// What pulling down the company's buildings in its way costs
    /// (decision 95).
    public let demolition: Money

    public init(track: TrackCostParts, demolition: Money) {
        self.track = track
        self.demolition = demolition
    }

    public var total: Money {
        track.total + demolition
    }
}

/// The network tool's geometry, ported from the owner's `Ci/` reference
/// build mode (`Ci/reference_snapshot/lib/app__q_c234188b7c397f91.js`):
/// points are placed freely, at any angle and off any lattice; a new stretch
/// continues the track it starts from smoothly; and a turn of more than 90°
/// from the track to the new point is refused. Presentation only: the curve
/// is a suggestion in whole world units that GameCore then checks like any
/// other command.
public enum NetworkBuilding {
    /// The closest a new node may be to the node it is joined from: 22 m,
    /// the reference's `ANCHOR_MIN_SPACING_M` ("too close to an existing
    /// node", `metro.edit.node.too_close`).
    public static let minimumSpacing: Int64 = 22 * WorldCoordinate.unitsPerMetre

    /// How far, in screen points, a tap reaches to an existing node or
    /// edge. The reference picks within 50 m (`ANCHOR_PICK_RADIUS_M`) on a
    /// city map; this map is drawn about ten times closer, so the reach is
    /// set on the screen instead.
    public static let touchRadius = 24.0

    /// The height steps the tool offers for a new node: 2 m, from 64 m below
    /// the ground to 64 m above it (GameCore's height range).
    public static let heightStep: Int64 = 2 * WorldCoordinate.unitsPerMetre
    public static let heightRange: ClosedRange<Int64> = -4_096...4_096

    /// The curve from `start` to `end`: straight, or a cubic Bézier that
    /// leaves `start` along `startTangent` and leaves `end`, back along the
    /// edge, along `endTangent`, whichever are given. `nil` when the ends
    /// are the same point, or a tangent turns more than 90° from the
    /// straight line to the other end.
    ///
    /// The reference draws a line as a centripetal Catmull-Rom spline
    /// through its points (`catmullRom`), the end points repeated, which as
    /// a Bézier puts each end's handle a third of the chord along the chord.
    /// It reshapes the whole line as it grows; a GameCore edge never changes
    /// once built, so here the end that continues existing track keeps
    /// that track's direction instead (handle a third of the chord along
    /// it), and a free end is the reference's: along the chord. Two free
    /// ends make a straight edge, as in the reference. Its turn check
    /// (`_turnAngleDeg` against `MIN_TURN_ANGLE_DEG`, an angle of 90° or
    /// more at the vertex) is the sign of a dot product, exact in integers.
    ///
    /// The handles are rounded to whole units, which turns a tangent by
    /// far less than GameCore's 1 in 16, so the curve still joins.
    public static func curve(from start: PlanPoint, leaving startTangent: PlanVector?, to end: PlanPoint, leaving endTangent: PlanVector?) -> TrackCurve? {
        let chord = PlanVector(dx: end.x - start.x, dy: end.y - start.y)
        guard chord.dx != 0 || chord.dy != 0 else { return nil }
        if let startTangent, !turnsAtMostRightAngle(startTangent, toward: chord) { return nil }
        if let endTangent, !turnsAtMostRightAngle(endTangent, toward: chord.reversed) { return nil }
        guard startTangent != nil || endTangent != nil else { return .straight }
        let third = (Double(chord.dx) * Double(chord.dx) + Double(chord.dy) * Double(chord.dy)).squareRoot() / 3
        return .cubic(
            offset(start, along: startTangent ?? chord, by: third),
            offset(end, along: endTangent ?? chord.reversed, by: third)
        )
    }

    /// Whether `direction` turns at most 90° from `chord`: their dot
    /// product is not negative.
    static func turnsAtMostRightAngle(_ direction: PlanVector, toward chord: PlanVector) -> Bool {
        direction.dx * chord.dx + direction.dy * chord.dy >= 0
    }

    /// `point` moved `distance` along `direction`, rounded to whole units.
    private static func offset(_ point: PlanPoint, along direction: PlanVector, by distance: Double) -> PlanPoint {
        let dx = Double(direction.dx), dy = Double(direction.dy)
        let scale = distance / (dx * dx + dy * dy).squareRoot()
        return PlanPoint(x: point.x + Int64((dx * scale).rounded()), y: point.y + Int64((dy * scale).rounded()))
    }
}

extension GameWorld {
    /// The node of the track network nearest `point` in plan, if one lies
    /// within `radius` world units; the lowest numbered of equally near.
    public func trackNode(near point: PlanPoint, within radius: Int64) -> TrackNode? {
        var best: (node: TrackNode, distance: Int64)?
        for node in network.nodes {
            let dx = node.position.x - point.x, dy = node.position.y - point.y
            let squared = dx * dx + dy * dy
            guard squared <= radius * radius else { continue }
            if best == nil || squared < best!.distance {
                best = (node, squared)
            }
        }
        return best?.node
    }

    /// The node nearest `position` across within `radius` world units and
    /// no more than `radius` above or below it: a node of track on another
    /// level is not it (decision 401's sequel).
    func trackNode(at position: WorldCoordinate, within radius: Int64) -> TrackNode? {
        var best: (node: TrackNode, distance: Int64)?
        for node in network.nodes where abs(node.position.z - position.z) <= radius {
            let dx = node.position.x - position.x, dy = node.position.y - position.y
            let squared = dx * dx + dy * dy
            guard squared <= radius * radius, best == nil || squared < best!.distance else { continue }
            best = (node, squared)
        }
        return best?.node
    }

    /// The place on an edge of the track network nearest `point` in plan,
    /// if an edge passes within `radius` world units of it; the lowest
    /// numbered edge of equally near ones.
    public func trackEdgePoint(near point: PlanPoint, within radius: Int64) -> NetworkEdgePoint? {
        trackEdgePoint(near: point, within: radius, among: network.edges)
    }

    /// ``trackEdgePoint(near:within:)`` looking through `edges` only
    /// (decision 2574: a station's surroundings are asked about many times).
    func trackEdgePoint(near point: PlanPoint, within radius: Int64, among edges: [TrackEdge]) -> NetworkEdgePoint? {
        let px = Double(point.x), py = Double(point.y)
        let limit = Double(radius) * Double(radius)
        var best: (point: NetworkEdgePoint, distance: Double)?
        for edge in edges {
            // An edge lies within the box of its ends and control points
            // (a Bézier curve keeps to their hull): one whose box is
            // farther than `radius` has no place near enough, so its
            // geometry is not worked out (decision 351, later: the demo's
            // crossovers looked some 270 times over a thousand edges).
            guard let from = network.node(edge.from)?.position.plan, let to = network.node(edge.to)?.position.plan else { continue }
            var (minX, maxX) = (min(from.x, to.x), max(from.x, to.x))
            var (minY, maxY) = (min(from.y, to.y), max(from.y, to.y))
            if case .cubic(let c1, let c2) = edge.curve {
                (minX, maxX) = (min(minX, c1.x, c2.x), max(maxX, c1.x, c2.x))
                (minY, maxY) = (min(minY, c1.y, c2.y), max(maxY, c1.y, c2.y))
            }
            // A unit more for the rounding of the points along it.
            let reach = radius + 1
            guard point.x >= minX - reach, point.x <= maxX + reach, point.y >= minY - reach, point.y <= maxY + reach,
                  let geometry = trackGeometry(of: edge.id) else { continue }
            for index in geometry.points.indices.dropLast() {
                let a = geometry.points[index], b = geometry.points[index + 1]
                let ax = Double(a.x), ay = Double(a.y)
                let dx = Double(b.x) - ax, dy = Double(b.y) - ay
                let span = dx * dx + dy * dy
                let t = span > 0 ? min(1, max(0, ((px - ax) * dx + (py - ay) * dy) / span)) : 0
                let ex = ax + t * dx - px, ey = ay + t * dy - py
                let squared = ex * ex + ey * ey
                guard squared <= limit, best == nil || squared < best!.distance else { continue }
                let start = geometry.distances[index], end = geometry.distances[index + 1]
                let distance = start + Int64((Double(end - start) * t).rounded())
                best = (NetworkEdgePoint(edge: edge.id, distance: distance), squared)
            }
        }
        return best?.point
    }

    /// Where a new edge must leave the node `id` to join the edges that end
    /// there, one direction per edge end (the opposite of the way it leaves),
    /// in the order of the ends. Empty for a node with no edges.
    func joiningDirections(at id: TrackNodeID) -> [PlanVector] {
        network.node(id)?.ends.map(\.direction.reversed) ?? []
    }

    /// Of the ways to join the track at node `id` (see
    /// ``joiningDirections(at:)``), the one pointing most nearly at
    /// `target`, if it turns at most 90° from it; the first of equally near.
    func joiningDirection(at id: TrackNodeID, toward target: PlanPoint) -> PlanVector? {
        guard let node = network.node(id) else { return nil }
        let chord = PlanVector(dx: target.x - node.position.x, dy: target.y - node.position.y)
        var best: (direction: PlanVector, cosine: Double)?
        for direction in joiningDirections(at: id) where NetworkBuilding.turnsAtMostRightAngle(direction, toward: chord) {
            let dx = Double(direction.dx), dy = Double(direction.dy)
            let cosine = (dx * Double(chord.dx) + dy * Double(chord.dy)) / (dx * dx + dy * dy).squareRoot()
            if best == nil || cosine > best!.cosine {
                best = (direction, cosine)
            }
        }
        return best?.direction
    }

    /// Where `anchor` lies: a new point `height` above the ground there
    /// (decision 124; the ground is 0 m in a world without ground, and taken
    /// as 0 where a world with ground has not read it).
    func position(of anchor: NetworkAnchor, height: Int64) -> WorldCoordinate? {
        switch anchor {
        case .node(let id): network.node(id)?.position
        case .point(let point): WorldCoordinate(x: point.x, y: point.y, z: (groundHeight(at: point) ?? 0) + height)
        case .track(let point):
            trackGeometry(of: point.edge).flatMap { geometry in
                (0...geometry.length).contains(point.distance) ? geometry.location(at: point.distance).position : nil
            }
        }
    }

    /// Of the two ways along the edge at `point`, the one pointing most
    /// nearly at `target` if it turns at most 90° from it: the way a turnout
    /// there leaves the track.
    func joiningDirection(at point: NetworkEdgePoint, toward target: PlanPoint) -> PlanVector? {
        guard let geometry = trackGeometry(of: point.edge), (0...geometry.length).contains(point.distance) else { return nil }
        let location = geometry.location(at: point.distance)
        let chord = PlanVector(dx: target.x - location.position.x, dy: target.y - location.position.y)
        let along = location.direction
        let forward = along.dx * chord.dx + along.dy * chord.dy >= 0
        let direction = forward ? along : along.reversed
        return NetworkBuilding.turnsAtMostRightAngle(direction, toward: chord) ? direction : nil
    }
}

extension NetworkBuilding {
    /// `point` at `other`'s height if it is within
    /// ``TrackSectionRules/level`` of it, else as it is (decision 164).
    static func levelled(_ point: WorldCoordinate, with other: WorldCoordinate) -> WorldCoordinate {
        guard point.z != other.z, abs(point.z - other.z) <= TrackSectionRules.level else { return point }
        return WorldCoordinate(x: point.x, y: point.y, z: other.z)
    }

    /// Where GameCore surveys the ground under an edge of `geometry`: the
    /// middle of each pricing length (16 m). A straight edge's points are
    /// only its ends, so a block it crosses between them would otherwise
    /// stay unread.
    static func surveyedPoints(of geometry: TrackGeometry) -> [PlanPoint] {
        let priced = ConstructionCosts.trackPricingLength
        var points: [PlanPoint] = []
        var start: Int64 = 0
        while start < geometry.length {
            let end = min(geometry.length, start + priced)
            points.append(geometry.location(at: (start + end) / 2).position.plan)
            start = end
        }
        return points
    }

    /// BUY-GROUND-BLOCKS: the points whose blocks of ground a real line's
    /// edge of `geometry` is read in under when it is bought (with its
    /// ends): ``surveyedPoints(of:)``, and a corner of the square round
    /// each, half a pricing length and a metre to a side, wherever that
    /// corner is in another block. Every point of the edge is within half
    /// a pricing length of a middle, so in that middle's square, and a
    /// square smaller than a block lies in the blocks of its corners: each
    /// block the edge passes over is read, also one whose corner it only
    /// clips between two middles. The Taiwan High Speed Rail clipped a
    /// block's corner near Yangmei for 2 m between two middles, and the
    /// world had no ground there.
    static func groundCover(of geometry: TrackGeometry) -> [PlanPoint] {
        let surveyed = surveyedPoints(of: geometry)
        let half = ConstructionCosts.trackPricingLength / 2 + WorldCoordinate.unitsPerMetre
        func block(_ point: PlanPoint) -> LandBlock {
            LandBlock(row: Int(point.y / Land.blockLength), column: Int(point.x / Land.blockLength))
        }
        var blocks = Set(surveyed.map(block))
        var corners: [PlanPoint] = []
        for point in surveyed {
            for (dx, dy) in [(-half, -half), (-half, half), (half, -half), (half, half)] {
                let corner = PlanPoint(x: point.x + dx, y: point.y + dy)
                // West or north of the world's origin is off the map.
                guard corner.x >= 0, corner.y >= 0, blocks.insert(block(corner)).inserted else { continue }
                corners.append(corner)
            }
        }
        return surveyed + corners
    }
}

extension GameWorld {
    /// Reads in the ground of the blocks under `points` that a world with
    /// ground has not read (decision 124), from the app's heights file:
    /// what the network tool does before it previews or builds track, so a
    /// block is read where track first comes to it. Nothing in a world
    /// without ground.
    ///
    /// - Throws: ``GameError/groundNotLoaded`` when a block is missing and
    ///   there is no heights file or the world is not on the Earth.
    mutating func readGround(under points: [PlanPoint], from heights: HeightGrid?) throws(GameError) {
        let missing = missingGroundBlocks(under: points)
        guard !missing.isEmpty else { return }
        guard let heights, let frame = RealWorldFrame(world: self) else { throw .groundNotLoaded }
        // Decision 943: joined to the blocks a save made on the earlier
        // heights file holds round them.
        try setGround(heights.ground(of: missing, frame: frame, joining: ground.blocks))
    }
}

extension NetworkBuilding {
    /// Why two ends and a curve make no edge: the one thing in the way, for
    /// the build card to name.
    public enum GeometryProblem: CaseIterable, Sendable {
        case sameSpot, outsideMap, heightGap, tooBent

        public func text(in language: DisplayLanguage) -> String {
            switch self {
            case .sameSpot:
                language.text(
                    "The start and end are the same spot. Drag from here to another point.",
                    "起點和終點在同一個位置。請從這裡拖到另一個點。"
                )
            case .outsideMap:
                language.text(
                    "The track would run off the map. Pick points farther from the edge.",
                    "軌道會超出地圖。請選離邊緣遠一點的位置。"
                )
            case .heightGap:
                language.text(
                    "These two points are too far apart in height for one stretch. Pick points at more similar heights.",
                    "這兩點的高度落差太大，一段軌道接不起來。請選高度比較接近的兩點。"
                )
            case .tooBent:
                language.text(
                    "The track can't bend that tightly. Drag farther out, in the direction the track already runs.",
                    "軌道在這裡彎不過去。請拖遠一點，朝軌道原本延伸的方向。"
                )
            }
        }
    }

    /// The reason ``TrackGeometry`` refuses `from`, `to` and `curve`, found
    /// by taking the conditions away one at a time, so no GameCore rule is
    /// repeated here.
    public static func geometryProblem(from: WorldCoordinate, to: WorldCoordinate, curve: TrackCurve, bounds: WorldBounds) -> GeometryProblem {
        if from.plan == to.plan { return .sameSpot }
        var handles: [PlanPoint] = []
        if case .cubic(let first, let second) = curve { handles = [first, second] }
        guard from.isWithinLimits, to.isWithinLimits, bounds.contains(from.plan), bounds.contains(to.plan),
              handles.allSatisfy(bounds.contains) else { return .outsideMap }
        let level = WorldCoordinate(x: to.x, y: to.y, z: from.z)
        return TrackGeometry(from: from, to: level, curve: curve) != nil ? .heightGap : .tooBent
    }
}
