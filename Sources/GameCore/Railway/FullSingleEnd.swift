// The full end of a single track (decision 1911). Where a double line ends
// in some kilometres of single track, the trains that go to its end come
// back the way they went. A train that sets off for an end whose platforms
// are all taken, with no loop left to wait at on the way, ends up on the
// single track in front of it, and then none of them can leave: on the
// Pingtung Line under the realistic rules a fourth train set off for
// Fangliao's three tracks about 18:45 each evening and stood outside for an
// hour. The trains on the way each held only their next 14 km (decision
// 1125), so nothing told the one leaving that the end was full.
//
// So such a train waits where it stands, before the single track, until the
// trains at the end and those on their way there leave it a track, there or
// at a loop between. The line's shape alone says which lines: a single line
// through and through crosses its trains at its loops instead (decision
// 1674).
//
// Nothing is saved: it is asked of the trains as they stand each time.

extension GameWorld {
    /// Decision 1911: with block sections, the train that keeps `candidate`,
    /// a service of a line with runs about to set off, from the single track
    /// at the end of its line: one at a platform of that end, when they are
    /// all taken and there is nowhere left to wait on the way; `nil` when it
    /// may go.
    ///
    /// Counted in tracks: the trains standing at the end or bound for it,
    /// those of the line on their way beyond `candidate`'s stop, and
    /// `candidate` must be no more than the end's tracks and one fewer than
    /// the tracks of each stop between, from its next call on (one track of
    /// each is for the trains coming back).
    ///
    /// Only once the single track is within ``setOffReach`` along
    /// `stretches`, its way to its next call: a train farther off sets off,
    /// as the end has time to clear. An express from New Zuoying, 50 km
    /// away, waited for Fangliao's tracks until its run was dropped.
    ///
    /// Only for a train that goes on toward the end over single track all
    /// the way from its next call; not for an empty run, a ring, or a single
    /// line (``isSingleLine(_:length:memo:)``).
    func trainFillingTheEnd(of candidate: Train, along stretches: [TrackStretch], memo: inout DirectionMemo) -> TrainID? {
        guard blockSections, case .travellingToStop(let stop, _)? = candidate.execution, candidate.timetable.indices.contains(stop),
              !candidate.isDeadheading, let line = assignedLine(of: candidate.id, memo: &memo), line.hasRuns, !line.isRing, line.stops.count > 2,
              let hereID = stationsStoppedAt(by: candidate.id).first, let here = line.stops.firstIndex(of: hereID),
              let call = line.stops.firstIndex(of: candidate.timetable[stop].station), call != here,
              let last = candidate.timetable.last.flatMap({ line.stops.firstIndex(of: $0.station) })
        else { return nil }
        let step = call > here ? 1 : -1
        let end = step > 0 ? line.stops.count - 1 : 0
        guard (last - here) * step > 0 else { return nil }
        // Where the single track that reaches the end begins.
        let single = singleHops(of: line, memo: &memo.paths)
        var begins = end
        while begins != here, single[min(begins, begins - step)] { begins -= step }
        guard begins != end, (call - begins) * step >= 0, !isSingleLine(line, length: candidate.length, memo: &memo.paths) else { return nil }
        guard let near = distanceToSingleTrack(along: stretches, memo: &memo.paths), near <= Self.setOffReach else { return nil }

        func tracks(at place: Int) -> Set<TrackEdgeID> { Set(berths(of: line.stops[place], length: candidate.length).map(\.traversal.edge)) }
        let platforms = tracks(at: end)
        guard !platforms.isEmpty else { return nil }
        let waiting = stride(from: call, to: end, by: step).reduce(0) { $0 + max(0, tracks(at: $1).count - 1) }

        var standing: TrainID?, coming: TrainID?
        var ahead = 0
        for other in trains where other.id != candidate.id && other.position != nil {
            if other.execution != nil, let berth = other.movement.edges.last, platforms.contains(berth) {
                coming = coming ?? other.id
                ahead += 1
            } else if bodyStretches(of: other).contains(where: { platforms.contains($0.traversal.edge) }) {
                standing = standing ?? other.id
                ahead += 1
            } else if goesOn(other, beyond: here, by: step, of: line, memo: &memo) {
                ahead += 1
            }
        }
        guard let first = standing ?? coming, ahead + 1 > platforms.count + waiting else { return nil }
        return first
    }

    /// How far along `stretches` the first single track longer than
    /// ``singleHopTrack`` begins; `nil` without any.
    private func distanceToSingleTrack(along stretches: [TrackStretch], memo: inout PathMemo) -> Int64? {
        let singles = singleTrack(memo: &memo)
        var way: Int64 = 0, piece: Int64 = 0
        for stretch in stretches {
            way += stretch.to - stretch.from
            piece = singles.contains(stretch.traversal.edge) ? piece + stretch.to - stretch.from : 0
            if piece > Self.singleHopTrack { return way - piece }
        }
        return nil
    }

    /// Whether `train`, of `line`, runs along it by `step` (1 or -1 stop at
    /// a time), its next call beyond the stop at `here`, and does not stand
    /// aside before it (decision 2565).
    private func goesOn(_ train: Train, beyond here: Int, by step: Int, of line: ServiceLine, memo: inout DirectionMemo) -> Bool {
        let call: Int
        let isWaiting: Bool
        switch train.execution {
        case .travellingToStop(let stop, _)?:
            // Decision 2565: not one that stands aside at a loop (decision
            // 1674) no nearer the end, whatever it calls at next: it comes
            // after the train that asks. Counted, an express aside at Linbian
            // kept the train at Jiadong out of Fangliao's last free track,
            // and it was that train's track the express waited for.
            if train.movement.edges.isEmpty, let aside = stationsStoppedAt(by: train.id).lazy.compactMap({ line.stops.firstIndex(of: $0) }).first,
               (aside - here) * step <= 0 { return false }
            (call, isWaiting) = (stop, false)
        case .waitingAtStop(let stop, _)?: (call, isWaiting) = (stop, true)
        case nil: return false
        }
        func place(_ stop: Int) -> Int? {
            train.timetable.indices.contains(stop) ? line.stops.firstIndex(of: train.timetable[stop].station) : nil
        }
        guard let at = place(call), (at - here) * step > 0, assignedLine(of: train.id, memo: &memo)?.id == line.id else { return false }
        if isWaiting { return place(train.timetable.count - 1).map { ($0 - at) * step > 0 } ?? false }
        if let next = place(call + 1) { return (next - at) * step > 0 }
        return place(call - 1).map { (at - $0) * step > 0 } ?? false
    }
}
