// The pieces of the network (decision 1896): the edges joined to each other
// through their nodes, whether or not a train can pass between them there. A
// train never leaves the piece it stands on, so what is true of every edge
// of a piece is true of every way through it: a line's trains fit the track
// it runs on, and a new depot is in the way of no line of another piece,
// without driving the line's services over the map to see.

/// The network's pieces, worked out from its edges once, for the questions
/// of one command.
struct TrackPieces {
    /// By a node's place in ``RailwayNetwork/nodes``, the place of the
    /// lowest node of its piece.
    private let piece: [Int]
    private let network: RailwayNetwork

    init(of network: RailwayNetwork) {
        var parent = Array(network.nodes.indices)
        func root(_ index: Int) -> Int {
            var index = index
            while parent[index] != index {
                parent[index] = parent[parent[index]]
                index = parent[index]
            }
            return index
        }
        for index in network.edges.indices {
            guard let from = network.nodeIndex(network.edges[index].from), let to = network.nodeIndex(network.edges[index].to) else { continue }
            let a = root(from), b = root(to)
            if a != b { parent[max(a, b)] = min(a, b) }
        }
        for index in parent.indices { parent[index] = root(index) }
        piece = parent
        self.network = network
    }

    /// The piece edge `id` is in; `nil` for an edge the network does not
    /// have.
    func piece(of id: TrackEdgeID) -> Int? {
        network.ends(ofEdge: id).flatMap { network.nodeIndex($0.from) }.map { piece[$0] }
    }

    /// The pieces the platforms of station `id` are on.
    func pieces(of id: StationID) -> Set<Int> {
        Set(network.platforms(of: id).compactMap { piece(of: $0.edge) })
    }

    /// The pieces a journey of `line` can be on: each service's starts at
    /// its first call and calls at every other, so it is on a piece with a
    /// platform of each. Empty for a line no journey of which can be
    /// driven for want of one.
    func pieces(of line: ServiceLine) -> Set<Int> {
        var known: [StationID: Set<Int>] = [:]
        func pieces(at stop: Int) -> Set<Int> {
            let station = line.stops[stop]
            if let pieces = known[station] { return pieces }
            let pieces = self.pieces(of: station)
            known[station] = pieces
            return pieces
        }
        var found: Set<Int> = []
        for service in 0..<line.serviceCount {
            // A ring's lap goes round all its stops.
            let calls = line.isRing ? Array(line.stops.indices) : line.calls(ofService: service)
            guard let first = calls.first else { continue }
            var left = pieces(at: first)
            for call in calls.dropFirst() where left.count > 1 { left.formIntersection(pieces(at: call)) }
            found.formUnion(left)
        }
        return found
    }

    /// By piece, the gauges of its edges of ordinary track (decision 970);
    /// a piece of guideways only has none.
    func gauges() -> [Int: Set<TrackGauge>] {
        var gauges: [Int: Set<TrackGauge>] = [:]
        for index in network.edges.indices where !network.edges[index].system.isGuideway {
            guard let from = network.nodeIndex(network.edges[index].from) else { continue }
            gauges[piece[from], default: []].insert(network.edges[index].gauge)
        }
        return gauges
    }
}
