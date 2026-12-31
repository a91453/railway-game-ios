// One step of the dispatcher's way out of a deadlock (decision 910: one
// step a file, in the order of `DeadlockRescueList.swift`).

extension GameWorld {
    /// Decision 1674: after ``runTrainEmptyToDepot(in:memo:)``, with block
    /// sections or without (decision 1911). The first train, in the order they are kept, of a line
    /// with runs and depots that has no service, stands at a stop of its
    /// line in the way of a train of the deadlock `stuck`, and that its
    /// line would send into a depot but for its way there, sets off empty
    /// for a loop on that way (see
    /// ``emptyRunSettingOffForALoop(_:of:from:memo:)``): the track it
    /// leaves is free for the others. Returns the train's ID, or `nil`.
    /// Never inlined, as ``departureIgnoringFollowerClaims(in:memo:)``.
    @inline(never)
    mutating func runTrainEmptyToALoop(in stuck: [TrainID: (candidate: Train, departs: Bool)], memo: inout DispatchMemo) -> TrainID? {
        guard isTrafficControlEnabled else { return nil }
        for index in trains.indices {
            let train = trains[index]
            guard train.execution == nil, train.position != nil, train.movement.rate > 0,
                  let line = assignedLine(of: train.id, memo: &memo.directions), line.hasRuns, !line.depots.isEmpty,
                  let here = stationsStoppedAt(by: train.id).first
            else { continue }
            let own = held(train)
            guard stuck.contains(where: { $0.key != train.id && network.fouls(own, routeEnvelope(of: $0.value.candidate).resources) }),
                  emptyRunSettingOffForALoop(index, of: line, from: here, memo: &memo)
            else { continue }
            return train.id
        }
        return nil
    }
}
