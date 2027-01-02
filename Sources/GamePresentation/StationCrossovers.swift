import GameCore

// Decision 572 (TestFlight 111.1, a save from before it: "can the track
// before and after a station get its crossovers by itself when it is
// built? I have two trains now, but a third still will not go on"). The
// platform tool lays a station's crossovers only since decision 571, and
// only when it sets platforms on both tracks itself. A station built on
// both tracks before that, and one whose single track was made double
// ("Make double track" copies its platforms onto the second track, but
// lays crossovers only at the run's ends, which may lie outside the
// platforms), has none past its platforms, so the line still counts it as
// single track. Here the station panel offers to lay them, priced first,
// and "Make double track" lays them with the second track. Nothing changes
// a player's track when a game is loaded: the panel offers, the player
// taps. The crossovers are the platform tool's, laid where it would have
// laid them; decision 2574 also offers the other way where an end has a
// crossover one way only, as every station built before it has.

/// What the station panel offers to lay between a station's two tracks
/// (decision 572): at how many of its ends, the price, and why the cash in
/// hand does not pay it.
public struct StationCrossoverOffer: Equatable, Sendable {
    public let count: Int
    /// Decision 2574: whether the ends have crossovers one way already,
    /// and these go the other way.
    public let completes: Bool
    public let cost: Money
    public let problem: String?
}

/// ``GameSession/stationCrossoverOffer(for:)`` as last worked out.
struct StationCrossoverOfferMemo {
    let station: StationID
    let commandRevision: Int
    let offer: StationCrossoverOffer?
    let command: PlayerCommand?
}

extension GameSession {
    /// The crossovers station `id` lacks between the two tracks of a
    /// double track (decision 572): for each platform with the same
    /// station's platform on the track beside it, those past its ends
    /// ``layStationCrossovers(of:station:from:ends:in:)`` would lay.
    /// Decision 2574: the other way too, at an end whose crossover goes one
    /// way only. Built in turn on `world` (a pricing or preview copy), each
    /// seeing the ones before, so the two platforms of a pair get one set
    /// between them. Returns them in order, past how many ends of the
    /// station they lie, whether each only completes what an end has, and
    /// `world` with them built; GameCore's refusals (no room, a train in
    /// the way) leave one out.
    ///
    /// The trains are taken off the track in the draft first: GameCore
    /// never cuts track a train stands on, and a line's trains run on these
    /// tracks all day. ``layLiftingTrains(_:in:)`` lays them with the trains.
    func missingStationCrossovers(of id: StationID, in world: GameWorld)
        -> (stretches: [PlayerCommand.TrackStretch], ends: Int, completes: Bool, built: GameWorld)
    {
        var draft = world
        let placed = draft.trains.filter { $0.position != nil }
        let assigned = Set(draft.lines.flatMap(\.assignedTrains))
        _ = try? draft.unassignTrains(placed.compactMap { assigned.contains($0.id) ? $0.id : nil })
        for train in placed {
            if draft.train(id: train.id)?.execution != nil { _ = try? draft.stopTrainService(train.id) }
            _ = try? draft.unplaceTrain(train.id)
        }
        var laid: [LaidStationCrossover] = []
        var ends = 0
        // A crossover cuts its edges, so the platforms are read again for
        // each, by where their middles lie.
        for point in draft.network.platforms(of: id).map({ middle(of: ($0.edge, $0.start, $0.end), in: draft) }) {
            guard let platform = draft.network.platforms(of: id).min(by: {
                Self.squaredDistance(middle(of: ($0.edge, $0.start, $0.end), in: draft), point)
                    < Self.squaredDistance(middle(of: ($1.edge, $1.start, $1.end), in: draft), point)
            }), let beside = trackBeside(platform.edge, near: point, in: draft)?.beside,
            draft.network.platforms(on: beside.edge).contains(where: { $0.station == id }) else { continue }
            let found = layStationCrossovers(of: (platform.edge, platform.start, platform.end), station: id, in: &draft)
            laid += found
            ends += Set(found.map(\.forward)).count
        }
        return (laid.map(\.stretch), ends, !laid.isEmpty && laid.allSatisfy(\.completes), draft)
    }

    /// Lays `crossovers` in `world` in turn. A train standing on or holding
    /// the track one cuts is taken off its line and the track and, once
    /// all are laid, put back where its line's trips start (or at its far
    /// end, or at a platform beside either, ``placeBeside(_:of:journeys:in:)``),
    /// as the passing loop ＋ lays does (decision 264). Returns the names
    /// of the trains moved. Throws what GameCore refused, or
    /// ``GameError/trackReserved(_:)`` for a train that cannot go back.
    func layLiftingTrains(_ crossovers: [PlayerCommand.TrackStretch], in world: inout GameWorld) throws(GameError) -> [String] {
        var lifted: [(train: TrainID, line: LineID, pattern: Int?)] = []
        for crossover in crossovers {
            while true {
                var attempt = world
                do throws(GameError) {
                    _ = try crossover.build(in: &attempt, heights: heights)
                    world = attempt
                    break
                } catch {
                    // A train on no line is the player's to move: refused.
                    guard case .trackReserved(let id) = error, lifted.count < world.trains.count,
                          let line = world.assignedLine(of: id) else { throw error }
                    let pattern = world.assignedPattern(of: id)
                    try world.unassignTrain(id)
                    if world.train(id: id)?.execution != nil { try world.stopTrainService(id) }
                    if world.train(id: id)?.position != nil { try world.unplaceTrain(id) }
                    lifted.append((id, line, pattern))
                }
            }
        }
        return try putBack(lifted, in: &world)
    }

    /// Puts each of `lifted` (taken off its line and the track) back
    /// where its line's trips start, or at its far end, or at a platform
    /// beside either (``placeBeside(_:of:journeys:in:)``), on its line
    /// again (decision 264). Returns the names of the trains moved; throws
    /// ``GameError/trackReserved(_:)`` for a train that cannot go back.
    func putBack(_ lifted: [(train: TrainID, line: LineID, pattern: Int?)], in world: inout GameWorld) throws(GameError) -> [String] {
        var moved: [String] = []
        for (train, line, pattern) in lifted {
            guard let journey = world.lineJourney(line) else { throw .trackReserved(train) }
            let back = Self.farEndJourney(of: line, in: world)
            var placed = world
            if (try? Self.placeAtStart(train, of: journey, in: &placed)) != nil {
                world = placed
            } else if let back, (try? Self.placeAtStart(train, of: back, in: &placed)) != nil {
                world = placed
            } else if let beside = Self.placeBeside(train, of: line, journeys: [journey, back].compactMap { $0 }, in: world) {
                world = beside
            } else {
                throw .trackReserved(train)
            }
            try world.assignTrain(train, to: line, pattern: pattern)
            moved.append(world.train(id: train)?.name ?? "")
        }
        return moved
    }

    /// What the station panel offers to lay between station `id`'s two
    /// tracks (decision 572), or `nil` when it has nothing to lay: no
    /// platform on both tracks, or its crossovers there already. Worked
    /// out once for each station and command.
    public func stationCrossoverOffer(for id: StationID) -> StationCrossoverOffer? {
        let draft = stationCrossoverDraft(for: id)
        guard let offer = draft.offer else { return nil }
        // L9-3: the cash in hand now, not when it was worked out: time and
        // fares change it without a command.
        return StationCrossoverOffer(count: offer.count, completes: offer.completes, cost: offer.cost, problem: shortfallText(offer.cost, doing: draft.command))
    }

    func stationCrossoverDraft(for id: StationID) -> StationCrossoverOfferMemo {
        if let memo = stationCrossoverOfferMemo, memo.station == id, memo.commandRevision == commandRevision { return memo }
        var memo = StationCrossoverOfferMemo(station: id, commandRevision: commandRevision, offer: nil, command: nil)
        if allows(UnlockableTool.doubleTrack), world.station(id: id) != nil, world.network.platforms(of: id).count >= 2 {
            let found = missingStationCrossovers(of: id, in: world.pricingCopy())
            if !found.stretches.isEmpty {
                let command = PlayerCommand.buildStationCrossovers(id, found.stretches)
                let cost = Money(GameWorld.pricingBalance.amount - found.built.economy.balance.amount)
                memo = StationCrossoverOfferMemo(
                    station: id, commandRevision: commandRevision,
                    offer: StationCrossoverOffer(count: found.ends, completes: found.completes, cost: cost, problem: nil),
                    command: command
                )
            }
        }
        stationCrossoverOfferMemo = memo
        return memo
    }

    /// The station panel's button (decision 572): what it says it lays,
    /// and for how much.
    public func stationCrossoverButtonText(_ offer: StationCrossoverOffer) -> String {
        if offer.completes {
            return language.text("Add crossovers the other way (\(offer.cost.moneyText))", "補上另一方向的渡線（\(offer.cost.moneyText)）")
        }
        return offer.count == 1
            ? language.text("Add a crossover between the two tracks (\(offer.cost.moneyText))", "在兩條軌道之間加一組渡線（\(offer.cost.moneyText)）")
            : language.text(
                "Add a crossover at each end between the two tracks (\(offer.cost.moneyText))",
                "在兩條軌道之間兩端各加一組渡線（\(offer.cost.moneyText)）"
            )
    }

    /// What the station panel says under the button (decision 572).
    public func stationCrossoverHelp(_ offer: StationCrossoverOffer) -> String {
        offer.completes ? language.text(
            "The crossovers here go one way only. With both, trains go out on one track and come back on the other.",
            "這裡的渡線只通一個方向。補上之後，列車去程和回程會分走兩側的軌道。"
        ) : language.text(
            "Without a crossover, trains cannot change between the two tracks here, so the line runs fewer trains.",
            "沒有渡線時，列車在這站不能換到另一條軌道，路線能排的列車會變少。"
        )
    }

    /// Lays the crossovers ``stationCrossoverOffer(for:)`` offers for
    /// station `id`, as one command that undo takes back.
    public func addStationCrossovers(_ id: StationID) {
        let draft = stationCrossoverDraft(for: id)
        guard let command = draft.command, let offer = draft.offer else { return }
        let done = perform(command) { outcome, before, world in
            let cost = Money(before.economy.balance.amount - world.economy.balance.amount)
            if offer.completes {
                return language.text(
                    "Added crossovers the other way for \(cost.moneyText). Trains can now go out and back on different tracks.",
                    "已補上另一方向的渡線，花費 \(cost.moneyText)。列車去程和回程可以分走兩側的軌道了。"
                ) + Self.liftedText(outcome, in: language)
            }
            return (offer.count == 1
                ? language.text(
                    "Added a crossover between the two tracks for \(cost.moneyText). Trains can now pass each other at this station.",
                    "已在兩條軌道之間加一組渡線，花費 \(cost.moneyText)。列車可以在這站交會了。"
                )
                : language.text(
                    "Added a crossover at each end between the two tracks for \(cost.moneyText). Trains can now pass each other at this station.",
                    "已在兩條軌道之間兩端各加一組渡線，花費 \(cost.moneyText)。列車可以在這站交會了。"
                )) + Self.liftedText(outcome, in: language)
        }
        if done != nil { playSound?(.track) }
    }
}
