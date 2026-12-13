import GameCore

/// ARCHITECTURE decision 327: removing a line sells its trains with it, and
/// a train on no line is sold where it stands, so no train is left on the
/// track holding a platform or track that is to be taken down.
extension GameWorld {
    /// Whether train `id` can be sold from the fleet list or the map
    /// (decision 327): it is on no line. One on the track, or running a
    /// timetable of its own, is stopped and taken off first.
    public func canSellTrainWhereItStands(_ id: TrainID) -> Bool {
        train(id: id) != nil && assignedLine(of: id) == nil
    }

    /// What removing line `id` sells (decision 327): its trains, and what
    /// they bring in all (``trainSaleQuote(_:)``).
    public func lineRemovalSale(_ id: LineID) -> (trains: Int, proceeds: Money) {
        let trains = line(id: id)?.assignedTrains ?? []
        return (trains.count, trains.reduce(Money.zero) { $0 + trainSaleQuote($1) })
    }

    /// The train standing on no line, running no service and with no path
    /// ahead that refused `error` (decision 327): one that never moves on
    /// by itself, so the track it holds stays held until it is sold or
    /// taken off. `nil` for any other refusal, as for a train sent along a
    /// path by hand, which passes.
    public func idleTrainInTheWay(of error: GameError) -> Train? {
        let candidate: Train?
        switch error {
        case .trackReserved(let id):
            candidate = train(id: id)
        case .trackEdgeInUse(let edge):
            candidate = trains.first { train in
                if case .onEdge(let traversal, _)? = train.position, traversal.edge == edge { return true }
                return train.trailEdges.contains(edge)
            }
        default:
            candidate = nil
        }
        guard let train = candidate, train.execution == nil, train.movement.remainingEdges.isEmpty,
              assignedLine(of: train.id) == nil else { return nil }
        return train
    }
}

/// Decision 1308: one dialog's message and action. Removing the line
/// still checks the current world in ``GameSession/removeSelectedLine()``.
public struct LineRemovalConfirmation: Sendable {
    public let line: LineID
    public let message: String
    public let canRemove: Bool
}

extension GameSession {
    /// Sells train `id` in `world` where it stands (decision 327): its own
    /// service stopped, then off the track, then sold
    /// (``GameWorld/sellTrain(_:)``). A line's train is taken off its line
    /// only when `offLine`; otherwise it is refused, as selling refuses it.
    static func sellWhereItStands(_ id: TrainID, offLine: Bool, in world: inout GameWorld) throws(GameError) {
        guard let train = world.train(id: id) else { throw .unknownTrain(id) }
        if world.assignedLine(of: id) != nil {
            guard offLine else { throw .trainInService(id) }
            try world.unassignTrain(id)
        }
        if train.execution != nil { try world.stopTrainService(id) }
        if train.position != nil { try world.unplaceTrain(id) }
        try world.sellTrain(id)
    }

    /// Removes line `id` from `world` and sells its trains (decision 327).
    /// Returns how many were sold.
    ///
    /// One edit for the passengers (decision 275): removing the line and
    /// taking each train off it, out of service, off the track and sold
    /// each looked again at every group waiting on the map
    /// (``GameWorld/abandonUnservedPassengers()``); on the author's real
    /// map of 15 lines (0.5.0, 96.1) a removal took 0.3–0.6 s on Linux,
    /// on the main actor. A removal takes services away; the one thing it
    /// gives back is runs (decision 1350: removing the Shinkansen through
    /// service restores the Sanyo Shinkansen's runs it took over,
    /// ``GameWorld/restoreLineRuns(_:adding:)``), to a line whose stops
    /// and way do not change, so it serves no trip the removal ended. The
    /// groups it leaves are still those the steps one at a time left
    /// (`PassengerCheckOnceTests`; decision 1433).
    static func removeLineSellingTrains(_ id: LineID, in world: inout GameWorld) throws(GameError) -> Int {
        try world.editTrackAsOne { (world: inout GameWorld) throws(GameError) in
            try removeLineSellingTrainsStepByStep(id, in: &world)
        }
    }

    /// ``removeLineSellingTrains(_:in:)``'s steps, each its own command
    /// for the passengers, as before 96.1's report: what the tests compare
    /// the one edit with.
    static func removeLineSellingTrainsStepByStep(_ id: LineID, in world: inout GameWorld) throws(GameError) -> Int {
        guard let line = world.line(id: id) else { throw .unknownLine(id) }
        let trains = line.assignedTrains
        // Decision 1350: the Nozomi and Hikari through service removed
        // gives the Sanyo Shinkansen back the runs it took over.
        let givenBack = KansaiShinkansenThroughRuns.runsGivenBack(removing: id, in: world)
        try world.removeLine(id)
        if let givenBack { try world.restoreLineRuns(givenBack.line, adding: givenBack.runs) }
        for train in trains {
            try sellWhereItStands(train, offLine: true, in: &world)
        }
        return trains.count
    }

    /// What the confirmation of removing line `id` says: what happens to
    /// its trains (decision 327) and, for a real line bought (review
    /// BUGHUNT_BUILD P3-5, decision 528), that it can be bought again and
    /// its track and stations stay meanwhile.
    public func lineRemovalText(_ id: LineID) -> String {
        lineRemovalConfirmation(id).message
    }

    /// Check shared track once when opening the dialog. Finding a line
    /// that runs over this one can require a path search.
    public func lineRemovalConfirmation(_ id: LineID) -> LineRemovalConfirmation {
        if let refusal = lineRemovalRefusal(id) {
            return LineRemovalConfirmation(line: id, message: refusal, canRemove: false)
        }
        return LineRemovalConfirmation(line: id, message: lineRemovalSaleText(id), canRemove: true)
    }

    private func lineRemovalSaleText(_ id: LineID) -> String {
        let sale = world.lineRemovalSale(id)
        let trains = sale.trains > 0
            ? language.text(
                "Its \(sale.trains) \(sale.trains == 1 ? "train is" : "trains are") sold with it, for \(sale.proceeds.moneyText).",
                "它的 \(sale.trains) 列車會一起賣掉，取得 \(sale.proceeds.moneyText)。"
            )
            : language.text("The line has no trains.", "這條路線沒有列車。")
        guard world.acquisitions.contains(where: { $0.line == id }) else { return trains }
        return trains + language.text(
            " This line was bought: once removed, it can be bought again. Its track and stations stay.",
            "這條線是買來的，刪掉後可以再買回來；軌道與車站會留著。"
        )
    }

    /// Why line `id` cannot be removed now, or `nil` when it can.
    /// SHALUN-ONE-ISLAND (decision 885): not a bought line whose track
    /// another line's trains run on and stop along (the Green Mountain
    /// Line's, the Blue Coast Line's): removed, its track would stay under
    /// the other line, and bought again it could not be taken up. The
    /// removal's confirmation says it (REVIEW-L29 P3-1) and offers no
    /// Remove; ``removeSelectedLine()`` refuses it all the same.
    public func lineRemovalRefusal(_ id: LineID) -> String? {
        guard let other = RealLineLaying.lineRunning(onTrackOf: id, in: world) else { return nil }
        return language.text(
            "\(other.name)'s trains run on this line's track. Remove \(other.name) first.",
            "\(other.name)的列車行駛在這條線的軌道上，請先刪除\(other.name)。"
        )
    }

    /// How many trains removing the selected line sells, and what they
    /// bring (decision 327): what its confirmation says.
    public var selectedLineRemovalSale: (trains: Int, proceeds: Money)? {
        selectedLineID.map { world.lineRemovalSale($0) }
    }
}
