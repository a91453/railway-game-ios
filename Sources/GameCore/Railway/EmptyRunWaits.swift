// An empty run waits for the runs coming at it (decision 1911). Without
// block sections a train holds its whole way to its next stop, and an empty
// run into a far depot calls nowhere: over single track it keeps every train
// that would come the other way at its platform until it is in. On the
// Taitung Line a train sent the 49 minutes to its depot held back four runs
// that were due out meanwhile. A real dispatcher sends the empty train after
// them.

extension GameWorld {
    /// Decision 1911: how long after its time a run still keeps an empty run
    /// waiting (``emptyRunWaits(_:of:lead:memo:)``), gone or not: 10
    /// minutes. Late, it has yet to leave; gone, it is on the single track.
    static let emptyRunWaitsForLate: Int64 = 10 * GameTime.secondsPerMinute

    /// Decision 1911: whether `leaving`, about to set off empty from a stop
    /// of `line` into a depot `lead` minutes away, waits where it stands
    /// for a run of the line, without block sections: one due out of a stop
    /// on its way before it would be through, coming at it, or either way
    /// at the last two stops of its way, where it leaves the line. Only for
    /// a far depot (``farDepotLead``) and a way with single track between two
    /// stops (``singleHops(of:memo:)``).
    ///
    /// A train in the way of another waits so too: the run it would hold
    /// back is one more in the way.
    func emptyRunWaits(_ leaving: Train, of line: ServiceLine, lead: Int64, memo: inout DirectionMemo) -> Bool {
        guard isTrafficControlEnabled, !blockSections, !line.isRing, lead >= Self.farDepotLead,
              let here = stationsStoppedAt(by: leaving.id).first, let from = line.stops.firstIndex(of: here),
              let past = stopPast(from, along: leaving.movement.edges, on: line), past != from
        else { return false }
        let single = singleHops(of: line, memo: &memo.paths)
        guard single.indices.contains(where: { single[$0] && min(from, past) <= $0 && $0 < max(from, past) }) else { return false }
        let step = past > from ? 1 : -1
        let now = clock.now.seconds
        let due = (now - Self.emptyRunWaitsForLate + 1)..<(now + lead * GameTime.secondsPerMinute)
        let today = GameTime.floorDivide(now, GameTime.secondsPerDay)
        return line.runs.contains { run in
            guard (run.from - from) * step > 0, (past - run.from) * step >= 0,
                  (run.to - run.from) * step < 0 || (past - run.from) * step <= 1, line.sends(run)
            else { return false }
            return ((today - 1)...(today + 1)).contains { day in
                day >= 0 && run.runs(onDay: day) && run.fits(onDay: day) && due.contains(run.start(onDay: day))
            }
        }
    }
}
