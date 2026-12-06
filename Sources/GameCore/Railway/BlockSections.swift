// Block sections (ARCHITECTURE decision 212). Under traffic control a
// service whose route another train holds may follow the trains ahead
// (Stage U2, decision 56), but on a high-speed leg of 30 to 180 km few
// could: a train following another led nobody, only a service's default
// path could be followed, a following train waited for all its route ahead
// and kept every other train from it, and it took more of its route almost
// every second (docs/research/BLOCK_SECTIONS_2026-10-13.md).
//
// With the world's ``GameWorld/blockSections`` on:
//
// 1. every edge is cut into blocks of ``blockLength`` from its `from` node,
//    its ends bounding blocks too, and a following train's authority ends
//    at a block's boundary (still ``followingGap`` short of the track the
//    trains ahead hold), so it takes its route a block at a time; no
//    boundary lies where a train standing there would foul another track
//    (decision 287);
// 2. a train following others leads a train behind it as well;
// 3. a following train holds only what it has taken: the track of its
//    route it has not taken yet keeps no other train from it (decision 56,
//    point 6, does not apply);
// 4. a service may follow the trains ahead on its scheduled path (decision
//    59) or its line's preferred path (decision 61), not only on its
//    default one.
//
// The boundaries are worked out from topology and integer chainage only,
// never saved. Missing key is off: GameCore's new world, old saves, the
// demos, the challenges and the tutorial take and follow as before.

extension GameWorld {
    /// The length of a block section (decision 212): 96,000 units, 1.5 km,
    /// the length of the track circuits a Shinkansen's digital ATC works on.
    public static let blockLength: Int64 = 96_000

    /// Turns block sections on or off (decision 212). A train already
    /// following another keeps what it holds; from then on it takes more by
    /// the new rule.
    public mutating func setBlockSections(_ enabled: Bool) {
        guard enabled != blockSections else { return }
        blockSections = enabled
    }

    /// How far a following train's authority may reach along its route
    /// (see ``AuthorityEnvelopes``) when the track as far as `free` is
    /// clear: ``followingGap`` short of it and, with block sections, back
    /// to the boundary of a block at or before that.
    func followingAuthority(_ envelopes: AuthorityEnvelopes, free: Int64) -> Int64 {
        let authority = free - Self.followingGap
        return blockSections ? blockBoundary(envelopes, atOrBefore: authority) : authority
    }

    /// How far clear a following train's track must be for its authority
    /// to reach beyond `held` (see ``followingAuthority(_:free:)``): one
    /// past ``followingGap`` beyond it, or, with block sections,
    /// ``followingGap`` beyond the next block's boundary; `nil` when only
    /// its whole route will do.
    func reachToExtend(_ envelopes: AuthorityEnvelopes, beyond held: Int64) -> Int64? {
        guard blockSections else {
            let (reach, overflow) = held.addingReportingOverflow(Self.followingGap + 1)
            return overflow ? nil : reach
        }
        guard let boundary = blockBoundary(envelopes, after: held) else { return nil }
        let (reach, overflow) = boundary.addingReportingOverflow(Self.followingGap)
        return overflow ? nil : reach
    }

    /// Whether `chainage` along edge `edge`, measured from its `from` node,
    /// bounds a block: an end of the edge, or a whole number of
    /// ``blockLength`` from its `from` node. Never at a junction, nor within
    /// ``RailwayNetwork/junctionZone`` of one (a node where more than two
    /// edges end): a train waits for more of its route on plain track, and
    /// takes its way through a station's turnouts at once, as decision 32
    /// takes a whole route, so it never stands among them holding half a
    /// way another train needs to cross. Nor where a train standing there
    /// would foul another track (decision 287, see ``isClear(_:of:)``).
    private func isBlockBoundary(_ chainage: Int64, ofEdge id: TrackEdgeID, from: TrackNodeID, to: TrackNodeID, length: Int64) -> Bool {
        if isJunction(from), chainage < RailwayNetwork.junctionZone { return false }
        if isJunction(to), length - chainage < RailwayNetwork.junctionZone { return false }
        guard chainage == 0 || chainage == length || chainage % Self.blockLength == 0 else { return false }
        return isClear(chainage, ofEdge: id, length: length)
    }

    /// Decision 287: whether a train whose head stands at `chainage` along
    /// `edge` is clear of every other track: no span of the edge there
    /// (each that reaches the point, as a train standing on a span's end
    /// holds both) fouls a span of another edge (Stage F2b,
    /// ``RailwayNetwork/foulingSpans``). Where a turnout's branch leaves
    /// the line gently, the two tracks stay closer than
    /// ``RailwayNetwork/trackSpacing`` well beyond ``RailwayNetwork/junctionZone``:
    /// the high-speed demo's up track joins the down track over a ramp of
    /// 100 m, and a node 50 m out (laid for Zuoying's depot lead, decision
    /// 281) ended a block. A train waiting there for a berth at Zuoying
    /// fouled the up track, the one way out for the sets on those berths,
    /// so each waited for the other. As a home signal stands short of the
    /// fouling point, a block ends only where the train is clear.
    private func isClear(_ chainage: Int64, ofEdge id: TrackEdgeID, length: Int64) -> Bool {
        let spans = network.spans(of: id, length: length)
        // The first span ending at or after the point, then each that
        // starts by it.
        var low = 0, high = spans.count
        while low < high {
            let middle = (low + high) / 2
            if spans[middle].end < chainage { low = middle + 1 } else { high = middle }
        }
        while low < spans.count, spans[low].start <= chainage {
            if network.foulingSpans[spans[low]]?.isEmpty == false { return false }
            low += 1
        }
        return true
    }

    /// Whether more than two edges end at node `node`.
    private func isJunction(_ node: TrackNodeID) -> Bool {
        (network.node(node)?.ends.count ?? 0) > 2
    }

    /// The farthest block boundary along the route of `envelopes`, measured
    /// from the head as its distances are, at or before `distance`; 0 when
    /// there is none beyond the head.
    func blockBoundary(_ envelopes: AuthorityEnvelopes, atOrBefore distance: Int64) -> Int64 {
        guard distance > 0, !envelopes.stretches.isEmpty else { return 0 }
        let last = envelopes.ends.firstIndex { distance <= $0 } ?? envelopes.stretches.count - 1
        let distance = min(distance, envelopes.length)
        for index in stride(from: last, through: 0, by: -1) {
            let start = index == 0 ? 0 : envelopes.ends[index - 1]
            let limit = index == last ? distance - start : envelopes.ends[index] - start
            if let along = lastBoundary(on: envelopes.stretches[index], upTo: limit) { return start + along }
        }
        return 0
    }

    /// The nearest block boundary along the route of `envelopes` beyond
    /// `distance`, or `nil` when there is none before its end.
    func blockBoundary(_ envelopes: AuthorityEnvelopes, after distance: Int64) -> Int64? {
        let distance = max(distance, 0)
        guard let first = envelopes.ends.firstIndex(where: { distance < $0 }) else { return nil }
        for index in first..<envelopes.stretches.count {
            let start = index == 0 ? 0 : envelopes.ends[index - 1]
            let stretch = envelopes.stretches[index]
            if let along = firstBoundary(on: stretch, after: distance - start) {
                return start + along
            }
        }
        return nil
    }

    /// Decision 1199 (TICK-PERF): the largest valid block boundary on
    /// `stretch` up to `limit` from `stretch.from`, scanned in descending
    /// order with zero array allocations (exact equivalent of
    /// `boundaries(on:upTo:).last`).
    private func lastBoundary(on stretch: TrackStretch, upTo limit: Int64) -> Int64? {
        let id = stretch.traversal.edge
        guard let edge = network.ends(ofEdge: id) else { return nil }
        let forward = stretch.traversal.direction == .forward
        let low = stretch.from
        let high = limit >= stretch.to - low ? stretch.to : low + limit
        guard low <= high else { return nil }
        let length = edge.length
        let maxP = stretch.to == length ? high : min(high, stretch.to - 1)
        let minP = low == 0 ? 0 : low + 1
        guard minP <= maxP else { return nil }

        func check(_ p: Int64) -> Bool {
            isBlockBoundary(forward ? p : length - p, ofEdge: id, from: edge.from, to: edge.to, length: length)
        }

        if maxP == length, check(length) { return length - low }
        let step = Self.blockLength
        if forward {
            var p = (min(maxP, length - 1) / step) * step
            while p >= max(minP, step) {
                if check(p) { return p - low }
                p -= step
            }
        } else {
            // Candidates are `length - k * step` for `0 < k * step < length`,
            // descending in `p` means ascending in `k`.
            let minGap = max(Int64(1), length - maxP)
            var block = ((minGap + step - 1) / step) * step
            let maxBlock = min(length - 1, length - minP)
            while block <= maxBlock {
                let p = length - block
                if check(p) { return p - low }
                block += step
            }
        }
        if minP == 0, check(0) { return 0 - low }
        return nil
    }

    /// Decision 1199 (TICK-PERF): the smallest valid block boundary on
    /// `stretch` strictly past `after` from `stretch.from`, scanned in
    /// ascending order with zero array allocations (exact equivalent of
    /// `boundaries(on: stretch, upTo: stretch.to - stretch.from).first(where: { $0 > after })`).
    private func firstBoundary(on stretch: TrackStretch, after threshold: Int64) -> Int64? {
        let id = stretch.traversal.edge
        guard let edge = network.ends(ofEdge: id) else { return nil }
        let forward = stretch.traversal.direction == .forward
        let low = stretch.from
        let high = stretch.to
        guard low <= high else { return nil }
        let length = edge.length
        let maxP = stretch.to == length ? high : stretch.to - 1
        let baseMinP = low == 0 ? 0 : low + 1
        if threshold >= maxP - low { return nil }
        let minP = threshold >= 0 ? max(baseMinP, low + threshold + 1) : baseMinP
        guard minP <= maxP else { return nil }

        func check(_ p: Int64) -> Bool {
            isBlockBoundary(forward ? p : length - p, ofEdge: id, from: edge.from, to: edge.to, length: length)
        }

        if minP == 0, check(0) { return 0 - low }
        let step = Self.blockLength
        if forward {
            let startP = max(minP, step)
            var p = ((startP + step - 1) / step) * step
            let endP = min(maxP, length - 1)
            while p <= endP {
                if check(p) { return p - low }
                p += step
            }
        } else {
            // Candidates are `length - k * step` for `0 < k * step < length`,
            // ascending in `p` means descending in `k`.
            let maxBlock = min(length - 1, length - minP)
            let minBlock = max(Int64(1), length - maxP)
            var block = (maxBlock / step) * step
            while block >= minBlock && block > 0 {
                let p = length - block
                if check(p) { return p - low }
                block -= step
            }
        }
        if maxP == length, check(length) { return length - low }
        return nil
    }
}
