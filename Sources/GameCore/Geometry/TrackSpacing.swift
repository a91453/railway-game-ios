// The spacing between tracks side by side (Stage F2, ARCHITECTURE decision
// 52). Two edges at one level keep their centre lines at least
// RailwayNetwork.trackSpacing apart in plan; where one passes over the other
// with TrackStructure.clearance between them they may lie over each other,
// as at a grade-separated crossing (Stage S4). Closer than that is allowed
// only between points that are near each other along the track too, within
// RailwayNetwork.partingReach: there the two are one junction's tracks
// parting (a turnout, a ladder of turnouts, a crossing), not two tracks laid
// too close.
//
// Everything here is exact integer arithmetic on checkpoints along each
// edge, the other edge's sampled centre line and the lengths of the edges
// between them, worked out when an edge is built or a save is loaded, never
// while trains move.

/// A pair of edges, the lower numbered first: two edges closer than the
/// track spacing that were built before the spacing rule (see
/// ``RailwayNetwork/spacingExemptions``).
public struct TrackEdgePair: Hashable, Comparable, Sendable {
    public let first: TrackEdgeID
    public let second: TrackEdgeID

    /// The pair of `a` and `b`, in either order.
    ///
    /// - Precondition: `a != b`.
    public init(_ a: TrackEdgeID, _ b: TrackEdgeID) {
        precondition(a != b, "a pair of edges needs two different edges")
        (first, second) = a < b ? (a, b) : (b, a)
    }

    /// Whether `edge` is one of the two.
    public func contains(_ edge: TrackEdgeID) -> Bool {
        first == edge || second == edge
    }

    public static func < (lhs: TrackEdgePair, rhs: TrackEdgePair) -> Bool {
        (lhs.first, lhs.second) < (rhs.first, rhs.second)
    }
}

enum TrackSpacing {
    /// How far apart the checkpoints along an edge are: 64 units (1 m),
    /// the spacing a curve is sampled for (``TrackGeometry/sampleSpacing``).
    /// Not the most its samples are apart: a curve has at most 1,024 pieces,
    /// so those of one whose control polygon is over 65,536 units (1 km) are
    /// longer. Checkpoints lie by distance along the edge and are looked at
    /// against whole pieces, so no rule needs the two to agree.
    static let checkpointStep: Int64 = 64

    /// Whether edges `a` and `b` keep the spacing: no checkpoint of either
    /// is close to a piece of the other (see ``closePieces(to:underground:of:)``) at a
    /// point more than ``RailwayNetwork/partingReach`` from it along the
    /// track. `distance` gives the length of the shortest way along the
    /// track between two nodes, or `nil` when it is longer than the reach.
    static func isSpaced(_ a: ClearanceShape, _ b: ClearanceShape, distance: (TrackNodeID, TrackNodeID) -> Int64?) -> Bool {
        let w = RailwayNetwork.trackSpacing
        guard a.minimum.x - w < b.maximum.x, b.minimum.x - w < a.maximum.x, a.minimum.y - w < b.maximum.y, b.minimum.y - w < a.maximum.y else {
            return true
        }
        if a.lowest - b.highest >= TrackStructure.clearance || b.lowest - a.highest >= TrackStructure.clearance {
            return true
        }
        let ends = Ends(a, b, distance: distance)
        return keepsAway(a, from: b, ends: ends) && keepsAway(b, from: a, ends: ends.swapped)
    }

    /// ``isSpaced(_:_:distance:)`` for two edges whose checkpoints and
    /// pieces were worked out beforehand: the same answer, for checking
    /// every pair of a network.
    static func isSpaced(_ a: Prepared, _ b: Prepared, distance: (TrackNodeID, TrackNodeID) -> Int64?) -> Bool {
        guard PlanBox(a.shape).mayComeClose(to: PlanBox(b.shape)) else { return true }
        let ends = Ends(a.shape, b.shape, distance: distance)
        return keepsAway(a, from: b, ends: ends) && keepsAway(b, from: a, ends: ends.swapped)
    }

    /// An edge's checkpoints where they lie, in runs, and its pieces in
    /// runs (see ``TrackClearance/Run``), worked out once to check the edge
    /// against many others: what ``keepsAway(_:from:ends:)`` works out
    /// again for every pair.
    struct Prepared {
        let shape: ClearanceShape
        /// Each checkpoint (see ``checkpoints(along:)``) and where it lies.
        let checkpoints: [(at: Int64, position: WorldCoordinate)]
        /// Whether each checkpoint is in a tunnel (decision 1709).
        let checkpointsUnderground: [Bool]
        /// The checkpoints, by index, in runs of ``TrackClearance/runLength``
        /// with the box that holds them.
        let checkpointRuns: [TrackClearance.Run]
        /// Every piece of the sampled centre line, in runs.
        let pieceRuns: [TrackClearance.Run]

        init(_ shape: ClearanceShape) {
            self.shape = shape
            let checkpoints = TrackSpacing.checkpoints(along: shape.geometry.length).map { (at: $0, position: shape.geometry.location(at: $0).position) }
            self.checkpoints = checkpoints
            checkpointsUnderground = shape.underground.isEmpty ? [] : checkpoints.map { shape.isUnderground(at: $0.at) }
            let length = TrackClearance.runLength
            let indices = Array(checkpoints.indices)
            checkpointRuns = stride(from: 0, to: checkpoints.count, by: length).map { start in
                let run = indices[start..<min(start + length, checkpoints.count)]
                var (low, high) = (checkpoints[start].position.plan, checkpoints[start].position.plan)
                for c in run {
                    let point = checkpoints[c].position.plan
                    low = PlanPoint(x: min(low.x, point.x), y: min(low.y, point.y))
                    high = PlanPoint(x: max(high.x, point.x), y: max(high.y, point.y))
                }
                return TrackClearance.Run(pieces: run, minimum: low, maximum: high)
            }
            let points = shape.geometry.points.map(\.plan)
            pieceRuns = TrackClearance.runs(of: points, pieces: Array(points.indices.dropLast()))
        }
    }

    /// ``keepsAway(_:from:ends:)`` for prepared edges: the same answer.
    private static func keepsAway(_ a: Prepared, from b: Prepared, ends: Ends) -> Bool {
        closePoints(of: a, to: b) { s, t in
            ends.isWithin(RailwayNetwork.partingReach, s, of: a.shape.geometry.length, t, of: b.shape.geometry.length)
        }
    }

    /// Goes through the checkpoints of `a` close to a piece of `b`, and the
    /// chainage along `b` of each such piece's point nearest them, as
    /// ``closePieces(to:underground:of:)`` finds them, until `body` returns `false`;
    /// whether it never did. The same pairs as ``Pieces/init(_:near:)`` and
    /// ``closePieces(to:underground:of:)`` find, in another order: only the pieces of
    /// `b` that come within the spacing of `a`'s box are tried, as
    /// ``Pieces/init(_:near:)`` files them; and only in runs whose boxes
    /// come within the spacing of a run of checkpoints (a point less than
    /// the spacing from a piece is less than it from the piece's box in x
    /// and in y).
    static func closePoints(of a: Prepared, to b: Prepared, _ body: (Int64, Int64) -> Bool) -> Bool {
        let w = RailwayNetwork.trackSpacing
        let deep = !a.checkpointsUnderground.isEmpty && !b.shape.underground.isEmpty
        for checkpointRun in a.checkpointRuns {
            for pieceRun in b.pieceRuns
            where pieceRun.minimum.x - w < checkpointRun.maximum.x && checkpointRun.minimum.x < pieceRun.maximum.x + w
                && pieceRun.minimum.y - w < checkpointRun.maximum.y && checkpointRun.minimum.y < pieceRun.maximum.y + w {
                for c in checkpointRun.pieces {
                    let (s, position) = a.checkpoints[c]
                    for i in pieceRun.pieces where Pieces.piece(i, of: b.shape, isNear: a.shape) {
                        guard let t = closePoint(to: position, underground: deep && a.checkpointsUnderground[c], piece: i, of: b.shape) else { continue }
                        if !body(s, t) { return false }
                    }
                }
            }
        }
        return true
    }

    /// The checkpoints along an edge `length` long: every
    /// ``checkpointStep`` from its `from` node, and its `to` node.
    static func checkpoints(along length: Int64) -> [Int64] {
        var checkpoints: [Int64] = []
        var at: Int64 = 0
        while at < length {
            checkpoints.append(at)
            at += checkpointStep
        }
        return checkpoints + [length]
    }

    /// The shortest ways along the track between the ends of two edges:
    /// `from` and `to` of the first by `from` and `to` of the second, `nil`
    /// where longer than the reach.
    struct Ends {
        let ways: [[Int64?]]

        init(_ a: ClearanceShape, _ b: ClearanceShape, distance: (TrackNodeID, TrackNodeID) -> Int64?) {
            ways = [a.from, a.to].map { x in [b.from, b.to].map { y in x == y ? 0 : distance(x, y) } }
        }

        private init(ways: [[Int64?]]) {
            self.ways = ways
        }

        /// The same ways seen from the second edge.
        var swapped: Ends {
            Ends(ways: [[ways[0][0], ways[1][0]], [ways[0][1], ways[1][1]]])
        }

        /// Whether the point `s` along the first edge (`length` long) is
        /// within `limit` along the track of the point `t` along the second
        /// (`otherLength` long): out through an end of the first, along the
        /// shortest way to an end of the second, and along it to `t`.
        /// `limit` is at most the reach the ways were found within.
        func isWithin(_ limit: Int64, _ s: Int64, of length: Int64, _ t: Int64, of otherLength: Int64) -> Bool {
            for (i, out) in [s, length - s].enumerated() {
                for (j, back) in [t, otherLength - t].enumerated() {
                    if let between = ways[i][j], out + between + back <= limit { return true }
                }
            }
            return false
        }
    }

    /// Whether no checkpoint of `a` is close to a piece of `b` at a point
    /// beyond the reach along the track.
    private static func keepsAway(_ a: ClearanceShape, from b: ClearanceShape, ends: Ends) -> Bool {
        let pieces = Pieces(b, near: a)
        guard !pieces.indices.isEmpty else { return true }
        let length = a.geometry.length
        let otherLength = b.geometry.length
        for s in checkpoints(along: length) {
            for t in closePieces(to: a.geometry.location(at: s).position, underground: a.isUnderground(at: s), of: pieces)
            where !ends.isWithin(RailwayNetwork.partingReach, s, of: length, t, of: otherLength) {
                return false
            }
        }
        return true
    }

    /// The pieces of an edge's sampled centre line that come within the
    /// track spacing of another edge's box, filed by the cells of
    /// ``cellSize`` their boxes widened by the spacing touch: every piece
    /// less than the spacing from a point is filed under the point's cell,
    /// so a point is only tried against the pieces there. Only a way to find
    /// them faster; which pieces are close does not depend on it.
    struct Pieces {
        static let cellSize: Int64 = 1_024

        let shape: ClearanceShape
        let indices: [Int]
        private let cells: [Cell: [Int]]

        struct Cell: Hashable {
            let x: Int64
            let y: Int64

            init(_ x: Int64, _ y: Int64) {
                self.x = x
                self.y = y
            }

            /// The cell `point` lies in.
            init(of point: PlanPoint) {
                self.init(Self.cell(point.x), Self.cell(point.y))
            }

            /// `⌊v ÷ cellSize⌋`.
            static func cell(_ v: Int64) -> Int64 {
                v >= 0 ? v / Pieces.cellSize : -((-v + Pieces.cellSize - 1) / Pieces.cellSize)
            }
        }

        init(_ shape: ClearanceShape, near other: ClearanceShape) {
            self.shape = shape
            let w = RailwayNetwork.trackSpacing
            let points = shape.geometry.points
            indices = points.indices.dropLast().filter { Self.piece($0, of: shape, isNear: other) }
            var cells: [Cell: [Int]] = [:]
            for i in indices {
                for cell in Self.cells(near: points[i].plan, points[i + 1].plan, within: w) {
                    cells[cell, default: []].append(i)
                }
            }
            self.cells = cells
        }

        /// Whether piece `i` of `shape` comes within the spacing of `other`'s
        /// box: the pieces ``init(_:near:)`` files.
        static func piece(_ i: Int, of shape: ClearanceShape, isNear other: ClearanceShape) -> Bool {
            let w = RailwayNetwork.trackSpacing
            let (p, q) = (shape.geometry.points[i].plan, shape.geometry.points[i + 1].plan)
            return min(p.x, q.x) - w < other.maximum.x && other.minimum.x - w < max(p.x, q.x)
                && min(p.y, q.y) - w < other.maximum.y && other.minimum.y - w < max(p.y, q.y)
        }

        /// The cells a point less than `w` from the piece from `p` to `q`
        /// can lie in: column by column, the rows the piece runs through
        /// within `w` of the column, widened by `w`. As many as the piece
        /// is long, where the cells of its box widened by `w` grow with
        /// the square of its length (a straight edge is one piece: 2^25
        /// units on the slant would be a billion cells).
        ///
        /// A point less than `w` from the piece is less than `w` from some
        /// point of it in x and in y; that point lies within `w` of the
        /// point's column, so between the lowest and highest the piece runs
        /// there (rounded outwards), and the point's row is within `w` of
        /// those. Exact integer arithmetic: coordinates within
        /// ``WorldCoordinate/limit`` keep the products below 2^61.
        static func cells(near p: PlanPoint, _ q: PlanPoint, within w: Int64) -> [Cell] {
            let (left, right) = p.x <= q.x ? (p, q) : (q, p)
            let run = right.x - left.x, rise = right.y - left.y
            /// The piece's height at `x`, rounded down or up.
            func y(at x: Int64, roundingUp: Bool) -> Int64 {
                let n = (x - left.x) * rise
                let down = n >= 0 ? n / run : -((-n + run - 1) / run)
                return left.y + (roundingUp && down * run != n ? down + 1 : down)
            }
            var found: [Cell] = []
            for column in Cell.cell(left.x - w)...Cell.cell(right.x + w) {
                let low = max(left.x, column * cellSize - w)
                let high = min(right.x, (column + 1) * cellSize + w)
                guard low <= high else { continue }
                let (bottom, top) = run == 0
                    ? (min(left.y, right.y), max(left.y, right.y))
                    : (min(y(at: low, roundingUp: false), y(at: high, roundingUp: false)),
                       max(y(at: low, roundingUp: true), y(at: high, roundingUp: true)))
                for row in Cell.cell(bottom - w)...Cell.cell(top + w) {
                    found.append(Cell(column, row))
                }
            }
            return found
        }

        /// The pieces that may be less than the spacing from `point`, in
        /// order along the edge.
        func near(_ point: PlanPoint) -> [Int] {
            cells[Cell(of: point)] ?? []
        }
    }

    /// Where `point` is close to the edge whose `pieces` these are: for each
    /// piece less than ``RailwayNetwork/trackSpacing`` from it in plan where
    /// the edge is less than the clearance above or below it
    /// (``TrackStructure/overheadClearance``, or
    /// ``TrackStructure/compactClearance`` where the point is `underground`
    /// and the edge is in a tunnel there, decision 1709),
    /// the chainage along the edge of the point of the piece nearest it.
    ///
    /// The nearest point is an end of the piece, or, when the point lies
    /// beside the piece, its foot on the piece; that foot's chainage is
    /// interpolated along the piece and rounded, halves up. The squared
    /// distance beside a piece is compared as `cross² < w² · |piece|²` in
    /// 128 bits (``WideInteger``), so nothing overflows.
    static func closePieces(to point: WorldCoordinate, underground: Bool, of pieces: Pieces) -> [Int64] {
        pieces.near(point.plan).compactMap { closePoint(to: point, underground: underground, piece: $0, of: pieces.shape) }
    }

    /// The chainage along `shape`'s edge of the point of its piece `i`
    /// nearest `point`, if that is less than ``RailwayNetwork/trackSpacing``
    /// from it in plan where the edge is less than the clearance above or
    /// below it: one piece of ``closePieces(to:underground:of:)``.
    static func closePoint(to point: WorldCoordinate, underground: Bool, piece i: Int, of shape: ClearanceShape) -> Int64? {
        let geometry = shape.geometry
        let w = RailwayNetwork.trackSpacing
        let p = point.plan
        let (r, s) = (geometry.points[i].plan, geometry.points[i + 1].plan)
        guard min(r.x, s.x) - w < p.x, p.x < max(r.x, s.x) + w, min(r.y, s.y) - w < p.y, p.y < max(r.y, s.y) + w else { return nil }
        let way = s.vector(from: r)
        let offset = p.vector(from: r)
        let along = offset.dot(way)
        let squared = way.dot(way)
        let chainage: Int64
        if along <= 0 {
            guard offset.dot(offset) < w * w else { return nil }
            chainage = geometry.distances[i]
        } else if along >= squared {
            let beyond = p.vector(from: s)
            guard beyond.dot(beyond) < w * w else { return nil }
            chainage = geometry.distances[i + 1]
        } else {
            let cross = way.cross(offset).magnitude
            guard WideInteger.product(cross, cross) < WideInteger.product(w * w, squared) else { return nil }
            chainage = geometry.distances[i] + FixedPoint.roundedProduct(along, times: geometry.distances[i + 1] - geometry.distances[i], over: squared)
        }
        let apart = abs(point.z - geometry.height(at: chainage))
        guard apart < TrackStructure.overheadClearance else { return nil }
        // Decision 1709: two tunnels may lie 6 m over each other.
        if apart >= TrackStructure.compactClearance, underground, shape.isUnderground(at: chainage) { return nil }
        return chainage
    }
}

extension RailwayNetwork {
    /// The length of the shortest way along the track from node `start` to
    /// every node at most `reach` from it, by edges in either direction
    /// whatever they join (Dijkstra's algorithm on exact integer lengths).
    func trackDistances(from start: TrackNodeID, within reach: Int64) -> [TrackNodeID: Int64] {
        var settled: [TrackNodeID: Int64] = [:]
        var frontier: [TrackNodeID: Int64] = [start: 0]
        while let (node, distance) = frontier.min(by: { ($0.value, $0.key) < ($1.value, $1.key) }) {
            frontier[node] = nil
            settled[node] = distance
            for end in self.node(node)?.ends ?? [] {
                guard let edge = edge(end.edge) else { continue }
                let other = edge.from == node ? edge.to : edge.from
                let next = distance + edge.length
                guard settled[other] == nil, next <= reach, next < frontier[other] ?? Int64.max else { continue }
                frontier[other] = next
            }
        }
        return settled
    }

    /// The lowest numbered edge that an edge from `from` to `to` shaped by
    /// `curve` into `geometry` would come closer to than the track spacing
    /// beyond the reach along the track (see
    /// ``TrackSpacing/isSpaced(_:_:distance:)``), or `nil`. Pairs that
    /// ``spacingExemptions`` lists do not help a new edge. The ways along
    /// the track are this network's, without the new edge: a way through it
    /// is never shorter than one leaving the point along it.
    func firstTooClose(
        from: TrackNodeID, to: TrackNodeID, curve: TrackCurve, geometry: TrackGeometry,
        structure: TrackStructure = .surface, sections: [TrackSection] = []
    ) -> TrackEdgeID? {
        let shape = ClearanceShape(
            from: from, to: to, curve: curve, geometry: geometry,
            underground: ClearanceShape.underground(structure: structure, sections: sections, length: geometry.length))
        let box = PlanBox(shape)
        var reach: [TrackNodeID: [TrackNodeID: Int64]] = [:]
        for id in edgeGrid.edges(near: box, margin: Self.trackSpacing) {
            guard let edge = edge(id), let near = planBox(of: edge), near.mayComeClose(to: box), let other = clearanceShape(of: id) else { continue }
            let spaced = TrackSpacing.isSpaced(shape, other) { a, b in
                if reach[a] == nil { reach[a] = trackDistances(from: a, within: Self.partingReach) }
                return reach[a]?[b]
            }
            if !spaced { return edge.id }
        }
        return nil
    }

    /// The lowest numbered edge other than `id` and those in `besides`
    /// that edge `id` of this network comes closer to than the track
    /// spacing beyond the reach, along this network's ways (with `id` in
    /// it), or `nil`: for the parts of a split edge, which only together
    /// part from the track the edge parted from.
    func firstTooClose(existing id: TrackEdgeID, besides: Set<TrackEdgeID>) -> TrackEdgeID? {
        var memo = SpacingMemo()
        return firstTooClose(existing: id, besides: besides, memo: &memo)
    }

    /// ``firstTooClose(existing:besides:)``, with what it works out kept in
    /// `memo` for the next edge asked of this same network (decision 1896):
    /// the edges of a batch lie one after another beside the same track.
    func firstTooClose(existing id: TrackEdgeID, besides: Set<TrackEdgeID>, memo: inout SpacingMemo) -> TrackEdgeID? {
        guard let edge = edge(id), let box = planBox(of: edge) else { return nil }
        for near in edgeGrid.edges(near: box, margin: Self.trackSpacing) where near != id && !besides.contains(near) {
            guard let edge = self.edge(near), let nearBox = planBox(of: edge), nearBox.mayComeClose(to: box), memo.mayTouch(id, near, in: self),
                  let shape = memo.prepared(id, in: self), let other = memo.prepared(near, in: self) else { continue }
            let spaced = TrackSpacing.isSpaced(shape, other) { memo.distance($0, $1, in: self) }
            if !spaced { return near }
        }
        return nil
    }

    /// Every pair of edges closer than the track spacing beyond the reach,
    /// in order: what the ``GameWorld`` decoder compares with
    /// ``spacingExemptions``. `geometries` are the edges' geometries in ID
    /// order, worked out once by the caller. Only pairs whose boxes may
    /// come close are sampled.
    func tooClosePairs(geometries: [TrackGeometry]) -> [TrackEdgePair] {
        let shapes = zip(edges, geometries).map { edge, geometry in
            (edge.id, ClearanceShape(edge, geometry: geometry))
        }
        // Every pair that may come close is among the pairs in reach, in
        // the same order as every pair; the rest keep the spacing
        // (``TrackSpacing/isSpaced(_:_:distance:)`` asks that first). Each
        // edge's checkpoints and pieces are worked out once.
        let boxes = shapes.map { PlanBox($0.1) }
        var prepared: [TrackSpacing.Prepared?] = Array(repeating: nil, count: shapes.count)
        func edge(_ i: Int) -> TrackSpacing.Prepared {
            if let edge = prepared[i] { return edge }
            let edge = TrackSpacing.Prepared(shapes[i].1)
            prepared[i] = edge
            return edge
        }
        var reach: [TrackNodeID: [TrackNodeID: Int64]] = [:]
        var pairs: [TrackEdgePair] = []
        for (i, j) in PlanBox.pairsInReach(boxes, margin: Self.trackSpacing) where boxes[i].mayComeClose(to: boxes[j]) {
            let spaced = TrackSpacing.isSpaced(edge(i), edge(j)) { a, b in
                if reach[a] == nil { reach[a] = trackDistances(from: a, within: Self.partingReach) }
                return reach[a]?[b]
            }
            if !spaced { pairs.append(TrackEdgePair(shapes[i].0, shapes[j].0)) }
        }
        return pairs
    }

    /// The first pair of edges, in order, that removing edge `id` would
    /// leave closer than the track spacing beyond the reach, and that
    /// ``spacingExemptions`` does not list; `nil` when there is none (or no
    /// such edge).
    ///
    /// Removing an edge only makes ways along the track longer, and only
    /// ways through it, which run within the reach of its ends: so only
    /// pairs of edges ending within the reach of them are checked, along
    /// the network without it.
    func firstPairLeftTooClose(removing id: TrackEdgeID) -> TrackEdgePair? {
        guard let removed = edge(id) else { return nil }
        let near = Set(trackDistances(from: removed.from, within: Self.partingReach).keys)
            .union(trackDistances(from: removed.to, within: Self.partingReach).keys)
        var after = self
        after.removeEdge(id, updatingFouling: false)
        let candidates = after.edges(endingAt: near).sorted().compactMap { after.edge($0) }
        let boxes = candidates.map { after.planBox(of: $0) }
        var shapes: [TrackEdgeID: ClearanceShape] = [:]
        func shape(_ edge: TrackEdge) -> ClearanceShape? {
            if shapes[edge.id] == nil { shapes[edge.id] = after.clearanceShape(of: edge.id) }
            return shapes[edge.id]
        }
        var reach: [TrackNodeID: [TrackNodeID: Int64]] = [:]
        for i in candidates.indices {
            for j in candidates.indices where j > i {
                let pair = TrackEdgePair(candidates[i].id, candidates[j].id)
                guard !spacingExemptions.contains(pair), let a = boxes[i], let b = boxes[j], a.mayComeClose(to: b),
                      let first = shape(candidates[i]), let second = shape(candidates[j])
                else { continue }
                let spaced = TrackSpacing.isSpaced(first, second) { a, b in
                    if reach[a] == nil { reach[a] = after.trackDistances(from: a, within: Self.partingReach) }
                    return reach[a]?[b]
                }
                if !spaced { return pair }
            }
        }
        return nil
    }

    /// Drops the spacing exemptions whose edges keep the spacing now: a new
    /// edge may join them within the reach. Building only makes ways along
    /// the track shorter, so no pair becomes too close.
    mutating func dropSpacedExemptions() {
        guard !spacingExemptions.isEmpty else { return }
        var reach: [TrackNodeID: [TrackNodeID: Int64]] = [:]
        let kept = spacingExemptions.filter { pair in
            guard let a = clearanceShape(of: pair.first), let b = clearanceShape(of: pair.second) else { return false }
            return !TrackSpacing.isSpaced(a, b) { x, y in
                if reach[x] == nil { reach[x] = trackDistances(from: x, within: Self.partingReach) }
                return reach[x]?[y]
            }
        }
        exemptFromSpacing(kept)
    }

    /// The box in plan an edge's centre line stays within, from its end
    /// nodes and control points (a curve lies within the hull of its
    /// control points), and the lowest and highest it runs (its ends):
    /// the same box ``ClearanceShape`` has, without sampling the curve.
    func planBox(of edge: TrackEdge) -> PlanBox? {
        guard let from = node(edge.from), let to = node(edge.to) else { return nil }
        var minX = min(from.position.x, to.position.x)
        var maxX = max(from.position.x, to.position.x)
        var minY = min(from.position.y, to.position.y)
        var maxY = max(from.position.y, to.position.y)
        if case .cubic(let c1, let c2) = edge.curve {
            minX = min(minX, min(c1.x, c2.x))
            maxX = max(maxX, max(c1.x, c2.x))
            minY = min(minY, min(c1.y, c2.y))
            maxY = max(maxY, max(c1.y, c2.y))
        }
        return PlanBox(
            minimum: PlanPoint(x: minX, y: minY),
            maximum: PlanPoint(x: maxX, y: maxY),
            lowest: min(from.position.z, to.position.z), highest: max(from.position.z, to.position.z)
        )
    }
}

/// What the spacing rules work out of a network's edges, each once, for the
/// questions asked of that one network (decision 1896): their shapes, their
/// checkpoints and pieces, and the ways along the track from their ends.
struct SpacingMemo {
    private var shapes: [TrackEdgeID: ClearanceShape] = [:]
    private var prepared: [TrackEdgeID: TrackSpacing.Prepared] = [:]
    private var reach: [TrackNodeID: [TrackNodeID: Int64]] = [:]

    private mutating func shape(_ id: TrackEdgeID, in network: RailwayNetwork) -> ClearanceShape? {
        if let known = shapes[id] { return known }
        let shape = network.clearanceShape(of: id)
        shapes[id] = shape
        return shape
    }

    /// Whether some piece of either edge comes within the spacing of the
    /// other's box; where none does, no point of one is close to the other
    /// (``TrackSpacing/closePoints(of:to:_:)`` tries no other piece), and
    /// their checkpoints need not be worked out.
    mutating func mayTouch(_ a: TrackEdgeID, _ b: TrackEdgeID, in network: RailwayNetwork) -> Bool {
        guard let a = shape(a, in: network), let b = shape(b, in: network) else { return false }
        func comesNear(_ shape: ClearanceShape, _ other: ClearanceShape) -> Bool {
            shape.geometry.points.indices.dropLast().contains { TrackSpacing.Pieces.piece($0, of: shape, isNear: other) }
        }
        return comesNear(a, b) || comesNear(b, a)
    }

    mutating func prepared(_ id: TrackEdgeID, in network: RailwayNetwork) -> TrackSpacing.Prepared? {
        if let known = prepared[id] { return known }
        guard let shape = shape(id, in: network) else { return nil }
        let edge = TrackSpacing.Prepared(shape)
        prepared[id] = edge
        return edge
    }

    /// The length of the shortest way along the track from node `a` to node
    /// `b`, or `nil` when it is longer than ``RailwayNetwork/partingReach``.
    mutating func distance(_ a: TrackNodeID, _ b: TrackNodeID, in network: RailwayNetwork) -> Int64? {
        if reach[a] == nil { reach[a] = network.trackDistances(from: a, within: RailwayNetwork.partingReach) }
        return reach[a]?[b]
    }
}

/// An edge's box in plan and the heights it runs between, to pass over
/// pairs of edges that can have no points close before sampling them.
struct PlanBox {
    let minimum: PlanPoint
    let maximum: PlanPoint
    let lowest: Int64
    let highest: Int64

    init(minimum: PlanPoint, maximum: PlanPoint, lowest: Int64, highest: Int64) {
        self.minimum = minimum
        self.maximum = maximum
        self.lowest = lowest
        self.highest = highest
    }

    init(_ shape: ClearanceShape) {
        self.init(minimum: shape.minimum, maximum: shape.maximum, lowest: shape.lowest, highest: shape.highest)
    }

    /// Every pair of `boxes` (by index, the lower first) whose boxes, each
    /// widened by `margin` in plan, meet, edges included, in order: by the
    /// first, then the second. Found by sweeping across x: the boxes in
    /// order of their left sides, each tried only against those whose left
    /// sides lie between its own and its right side widened.
    static func pairsInReach(_ boxes: [PlanBox], margin: Int64) -> [(Int, Int)] {
        let order = boxes.indices.sorted { (boxes[$0].minimum.x, $0) < (boxes[$1].minimum.x, $1) }
        var pairs: [(Int, Int)] = []
        for (k, i) in order.enumerated() {
            let box = boxes[i]
            for j in order[(k + 1)...] {
                let other = boxes[j]
                guard other.minimum.x <= box.maximum.x + 2 * margin else { break }
                guard box.minimum.y <= other.maximum.y + 2 * margin, other.minimum.y <= box.maximum.y + 2 * margin else { continue }
                pairs.append(i < j ? (i, j) : (j, i))
            }
        }
        return pairs.sorted { $0 < $1 }
    }

    /// Whether the two boxes meet in plan, edges included: the test
    /// ``TrackClearance/isClear(_:_:)`` makes first.
    func meets(_ other: PlanBox) -> Bool {
        minimum.x <= other.maximum.x && other.minimum.x <= maximum.x && minimum.y <= other.maximum.y && other.minimum.y <= maximum.y
    }

    /// Whether some point of the one edge can be less than the track
    /// spacing in plan and less than the clearance in height from some
    /// point of the other: the test ``TrackSpacing`` makes first.
    func mayComeClose(to other: PlanBox) -> Bool {
        let w = RailwayNetwork.trackSpacing
        return minimum.x - w < other.maximum.x && other.minimum.x - w < maximum.x
            && minimum.y - w < other.maximum.y && other.minimum.y - w < maximum.y
            && lowest - other.highest < TrackStructure.clearance && other.lowest - highest < TrackStructure.clearance
    }
}
