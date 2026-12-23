// Where each edge of the network lies, by squares of the plan (decision
// 1896): what a new edge is checked against, and what fouls it, is found
// among the edges near it rather than by going through every edge of the
// network. Buying a real line lays thousands of edges, and tries the line
// many times over, on a network that grows with every line already bought.
//
// The grid only says which edges to ask; the answer is still each rule's own
// test on the edge (``PlanBox/meets(_:)``, ``PlanBox/mayComeClose(to:)``),
// so it is the same as asking all of them.

/// The network's edges by the squares of the plan their boxes
/// (``RailwayNetwork/planBox(of:)``) touch. Derived from the edges and where
/// their nodes stand, never saved.
struct TrackEdgeGrid: Sendable {
    /// A square's side is 2 to this many units: 16,384 units, 256 m.
    static let sideShift: Int64 = 14
    /// An edge whose box touches more squares than this is kept under
    /// ``wide`` and is near everything.
    static let mostSquares: Int64 = 64

    private struct Square: Hashable {
        let column: Int64
        let row: Int64
    }

    /// Holds the edges over too many squares: not a square of the plan, no
    /// box reaches it. Kept with the squares, so that the grid is a single
    /// reference: a network is copied whole onto the stack in many places.
    private static let wide = Square(column: .min, row: .min)

    /// The squares a box touches.
    private struct Cover {
        let columns: ClosedRange<Int64>
        let rows: ClosedRange<Int64>

        /// - Precondition: `box`'s corners are in order, as an edge's are.
        init(_ box: PlanBox, margin: Int64 = 0) {
            columns = (box.minimum.x - margin) >> sideShift...(box.maximum.x + margin) >> sideShift
            rows = (box.minimum.y - margin) >> sideShift...(box.maximum.y + margin) >> sideShift
        }

        /// How many squares there are; no box within
        /// ``WorldCoordinate/limit`` has too many to count.
        var count: Int64 {
            (columns.upperBound - columns.lowerBound + 1) * (rows.upperBound - rows.lowerBound + 1)
        }

        func forEach(_ body: (Square) -> Void) {
            for column in columns {
                for row in rows { body(Square(column: column, row: row)) }
            }
        }
    }

    private var squares: [Square: [TrackEdgeID]] = [:]

    /// Notes edge `id`, which it does not have, lying in `box`.
    mutating func insert(_ id: TrackEdgeID, in box: PlanBox) {
        let cover = Cover(box)
        guard cover.count <= Self.mostSquares else {
            squares[Self.wide, default: []].append(id)
            return
        }
        cover.forEach { squares[$0, default: []].append(id) }
    }

    /// Forgets edge `id`, which was noted lying in `box`.
    mutating func remove(_ id: TrackEdgeID, in box: PlanBox) {
        let cover = Cover(box)
        guard cover.count <= Self.mostSquares else {
            forget(id, in: Self.wide)
            return
        }
        cover.forEach { forget(id, in: $0) }
    }

    private mutating func forget(_ id: TrackEdgeID, in square: Square) {
        squares[square]?.removeAll { $0 == id }
        if squares[square]?.isEmpty == true { squares[square] = nil }
    }

    /// Every edge whose box, widened by `margin` in plan, meets `box`,
    /// edges included, and some that lie near it without; each once, in
    /// ascending order.
    func edges(near box: PlanBox, margin: Int64) -> [TrackEdgeID] {
        var found = squares[Self.wide] ?? []
        let cover = Cover(box, margin: margin)
        if cover.count <= Int64(squares.count) {
            cover.forEach { found += squares[$0] ?? [] }
        } else {
            // A box over most of the map: fewer squares hold track.
            for (square, edges) in squares where cover.columns.contains(square.column) && cover.rows.contains(square.row) {
                found += edges
            }
        }
        found.sort()
        var last: TrackEdgeID?
        found.removeAll { id in
            defer { last = id }
            return id == last
        }
        return found
    }
}

extension TrackEdgeGrid: Hashable {
    /// Two networks are the same when their nodes and edges are, which say
    /// all there is in the grid; the order edges were noted in is not part
    /// of a network.
    static func == (lhs: TrackEdgeGrid, rhs: TrackEdgeGrid) -> Bool { true }
    func hash(into hasher: inout Hasher) {}
}

extension RailwayNetwork {
    /// The edges ending at any of `nodes`, read from the nodes' own ends.
    func edges(endingAt nodes: some Sequence<TrackNodeID>) -> Set<TrackEdgeID> {
        var found: Set<TrackEdgeID> = []
        for node in nodes {
            guard let index = nodeIndex(node) else { continue }
            for end in self.nodes[index].ends { found.insert(end.edge) }
        }
        return found
    }
}
