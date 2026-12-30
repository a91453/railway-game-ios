/// The track under, behind and ahead of a train, as it is to go along it:
/// points of its centre line, and the tunnels, bridges and turnouts on it.
/// Decision 2451: moved here from GamePresentation's `TrainTrackReach`
/// (decisions 538, 686, 1180 and 1243), so that the C interface reads the
/// same track for a run driven by hand. For renderers and for
/// ``DrivenRunTrack`` only: nothing is written back into the world, and no
/// rule of the world reads it.
public enum TrainWay {
    /// Train `train`'s centre line from its head back along its body and
    /// then `beyond` world units further along the track it came by, head first, as
    /// ``GameWorld/bodyPath(of:)`` walks it: the same points over its body.
    /// Shorter where the track ends; empty for a train not placed.
    public static func back(of train: Train, in world: GameWorld, beyond: Int64) -> [WorldCoordinate] {
        guard let position = train.position, let head = world.location(of: position) else { return [] }
        var points = [head.position]
        backSegments(of: train, in: world, beyond: beyond) { geometry, traversal, start, end, _ in
            walk(geometry, traversal.direction, from: start, to: end, into: &points)
        }
        return points
    }

    /// Decision 2451: the tunnels over the track of ``back(of:in:beyond:)``,
    /// in metres from the head, so none is above 0: a car still in one is
    /// not drawn. ``tunnelRanges(of:in:ahead:)`` is of the head alone.
    public static func tunnelRangesBehind(of train: Train, in world: GameWorld, beyond: Int64) -> [ClosedRange<Double>] {
        var ranges: [ClosedRange<Double>] = []
        backSegments(of: train, in: world, beyond: beyond) { _, traversal, start, end, walked in
            guard let edge = world.network.edge(traversal.edge) else { return }
            appendSectionRanges(edge: edge, direction: traversal.direction, from: end, to: start, walked: -(walked + start - end),
                                scale: 1 / Double(WorldCoordinate.unitsPerMetre), matching: { $0 == .tunnel }, into: &ranges)
        }
        return merged(ranges)
    }

    /// Each stretch of ``back(of:in:beyond:)``: along `traversal` back from
    /// offset `start` to `end`, `walked` from the head.
    private static func backSegments(
        of train: Train,
        in world: GameWorld,
        beyond: Int64,
        visit: (_ geometry: TrackGeometry, _ traversal: TrackTraversal, _ start: Int64, _ end: Int64, _ walked: Int64) -> Void
    ) {
        guard case .onEdge(var traversal, var start)? = train.position else { return }
        let reach = train.length + beyond
        var remaining = reach
        var trail = train.trailEdges.makeIterator()
        while remaining > 0, let geometry = world.trackGeometry(of: traversal.edge) {
            let end = max(0, start - remaining)
            visit(geometry, traversal, start, end, reach - remaining)
            remaining -= start - end
            guard remaining > 0, let edge = world.network.edge(traversal.edge),
                  let node = world.network.node(edge.start(of: traversal.direction)) else { break }
            // Its trail first; past it, the lowest numbered edge a train
            // could have come by (GameCore's `networkTrailBehind`).
            guard let id = trail.next() ?? node.ends.first(where: { $0.exits.contains(traversal.edge) })?.edge,
                  let behindEdge = world.network.edge(id), let leaving = behindEdge.traversal(leaving: node.id) else { break }
            traversal = leaving.reversed
            start = behindEdge.length
        }
    }

    /// The track ahead of train `train`'s head, `ahead` world units long,
    /// head first: along the edge it is on, then the way it is to go
    /// (``GameWorld/pathAhead(of:)``), then the lowest numbered way on.
    /// Shorter where the track ends; empty for a train not placed.
    public static func front(of train: Train, in world: GameWorld, ahead: Int64) -> [WorldCoordinate] {
        guard let position = train.position, let head = world.location(of: position) else { return [] }
        var points = [head.position]
        frontSegments(of: train, in: world, ahead: ahead) { traversal, start, end, _ in
            guard let geometry = world.trackGeometry(of: traversal.edge) else { return }
            walk(geometry, traversal.direction, from: start, to: end, into: &points)
        }
        return points
    }

    /// Decision 1180: bridge intervals along `train`'s upcoming manual-drive
    /// track (and under its nose at take-over), in metres relative to the head
    /// at take-over.
    public static func bridgeRanges(of train: Train, in world: GameWorld, ahead: Int64) -> [ClosedRange<Double>] {
        sectionRanges(of: train, in: world, ahead: ahead) { $0 == .bridge }
    }

    /// Decision 1243 (PR-A2): tunnel intervals along `train`'s upcoming manual-drive
    /// track, in metres relative to the head at take-over.
    public static func tunnelRanges(of train: Train, in world: GameWorld, ahead: Int64) -> [ClosedRange<Double>] {
        sectionRanges(of: train, in: world, ahead: ahead) { $0 == .tunnel }
    }

    /// Decision 1243 (PR-A2): ground/surface intervals (outside tunnels/bridges/viaducts)
    /// along `train`'s upcoming manual-drive track, in metres from take-over.
    public static func surfaceRanges(of train: Train, in world: GameWorld, ahead: Int64) -> [ClosedRange<Double>] {
        sectionRanges(of: train, in: world, ahead: ahead) {
            $0 == .surface || $0 == .embankment || $0 == .cutting
        }
    }

    /// Decision 1243 (PR-A2): turnout/switch node distances along `train`'s upcoming
    /// manual-drive track, in metres relative to the head at take-over.
    public static func turnoutDistances(of train: Train, in world: GameWorld, ahead: Int64) -> [Double] {
        guard case .onEdge(var traversal, var start)? = train.position else { return [] }
        let scale = 1.0 / Double(WorldCoordinate.unitsPerMetre)
        var remaining = ahead
        var walked: Int64 = 0
        var path = world.pathAhead(of: train.id).makeIterator()
        var turnouts: [Double] = []
        while remaining > 0, let geometry = world.trackGeometry(of: traversal.edge) {
            let end = min(geometry.length, start + remaining)
            let span = end - start
            walked += span
            remaining -= span
            guard remaining > 0, let edge = world.network.edge(traversal.edge) else { break }
            let nodeID = edge.end(of: traversal.direction)
            if let node = world.network.node(nodeID),
               node.ends.count >= 3 || node.ends.contains(where: { $0.exits.count >= 2 }) {
                turnouts.append(Double(walked) * scale)
            }
            let ways = world.transitions(after: traversal)
            guard let next = path.next().flatMap({ planned in ways.first { $0 == planned } }) ?? ways.first else { break }
            traversal = next
            start = 0
        }
        return turnouts
    }

    private static func sectionRanges(
        of train: Train,
        in world: GameWorld,
        ahead: Int64,
        matching predicate: (TrackSectionKind) -> Bool
    ) -> [ClosedRange<Double>] {
        guard case .onEdge(let initialTraversal, let initialStart)? = train.position else { return [] }
        var raw: [ClosedRange<Double>] = []
        let scale = 1.0 / Double(WorldCoordinate.unitsPerMetre)
        if let firstEdge = world.network.edge(initialTraversal.edge) {
            let backLimit = max(0, initialStart - train.length)
            appendSectionRanges(edge: firstEdge, direction: initialTraversal.direction,
                                from: backLimit, to: initialStart, walked: -(initialStart - backLimit),
                                scale: scale, matching: predicate, into: &raw)
        }
        frontSegments(of: train, in: world, ahead: ahead) { traversal, start, end, walked in
            guard let edge = world.network.edge(traversal.edge) else { return }
            appendSectionRanges(edge: edge, direction: traversal.direction, from: start, to: end, walked: walked,
                                scale: scale, matching: predicate, into: &raw)
        }
        return merged(raw)
    }

    /// `ranges` in order, those under half a metre apart as one.
    private static func merged(_ ranges: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<Double>] = []
        for range in sorted {
            if let last = merged.last, range.lowerBound <= last.upperBound + 0.5 {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    private static func frontSegments(
        of train: Train,
        in world: GameWorld,
        ahead: Int64,
        visit: (_ traversal: TrackTraversal, _ start: Int64, _ end: Int64, _ walked: Int64) -> Void
    ) {
        guard let position = train.position, case .onEdge(var traversal, var start) = position else { return }
        var remaining = ahead
        var walked: Int64 = 0
        var path = world.pathAhead(of: train.id).makeIterator()
        while remaining > 0, let geometry = world.trackGeometry(of: traversal.edge) {
            let end = min(geometry.length, start + remaining)
            visit(traversal, start, end, walked)
            let span = end - start
            walked += span
            remaining -= span
            guard remaining > 0 else { break }
            let ways = world.transitions(after: traversal)
            guard let next = path.next().flatMap({ planned in ways.first { $0 == planned } }) ?? ways.first else { break }
            traversal = next
            start = 0
        }
    }

    private static func appendSectionRanges(
        edge: TrackEdge,
        direction: TrackEdgeDirection,
        from start: Int64,
        to end: Int64,
        walked: Int64,
        scale: Double,
        matching predicate: (TrackSectionKind) -> Bool,
        into ranges: inout [ClosedRange<Double>]
    ) {
        for span in edge.sectionSpans where predicate(span.kind) {
            let (lo, hi) = direction == .forward ? (span.start, span.end) : (edge.length - span.end, edge.length - span.start)
            let clippedLo = max(lo, start)
            let clippedHi = min(hi, end)
            guard clippedLo < clippedHi else { continue }
            let m0 = Double(walked + (clippedLo - start)) * scale
            let m1 = Double(walked + (clippedHi - start)) * scale
            ranges.append(m0...m1)
        }
    }

    /// Along `geometry` travelled `direction`, from offset `from` to
    /// offset `to` (either way): every sampled point strictly between,
    /// then the point at `to`, appended to `points`.
    private static func walk(_ geometry: TrackGeometry, _ direction: TrackEdgeDirection, from: Int64, to: Int64,
                             into points: inout [WorldCoordinate]) {
        let (a, b) = direction == .forward ? (from, to) : (geometry.length - from, geometry.length - to)
        let distances = geometry.distances
        let between = distances.indices.filter { a < b ? (distances[$0] > a && distances[$0] < b) : (distances[$0] < a && distances[$0] > b) }
        for index in a < b ? between : between.reversed() {
            points.append(geometry.points[index])
        }
        points.append(geometry.location(at: b).position)
    }
}
