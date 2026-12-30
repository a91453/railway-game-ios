import GameCore

/// Decision 1159: on a line that climbs by zigzags the locomotive stays at
/// one end of its train. GameCore turns a train back at a zigzag with its
/// head where its tail was (decision 63), and the 3D map laid every train
/// from its head with its first car first, so the locomotive jumped to the
/// other end at each zigzag. Here, which trains run with the locomotive
/// behind, pushing; ``Map3DTrains`` lays those last car first.
///
/// Only drawing: nothing is written back into the world, and nothing is
/// kept from one tick to the next (a train is where its timetable and its
/// service say, so a saved game shows the same train the same way).
///
/// The rule is the real Alishan Forest Railway's
/// (`rail-reference/regions/taiwan/source/docs/afr-push-pull-0913.md`):
/// the locomotive stands at the Chiayi end of the train on the first leg,
/// and each turn back swaps which end leads.
///
/// | leg | going up | going down |
/// | --- | --- | --- |
/// | Chiayi to Diyi Fendao | pushed | pulled |
/// | Diyi Fendao to Dier Fendao | pulled | pushed |
/// | Dier Fendao to Shenmu | pushed | pulled |
/// | Shenmu to Alishan | pulled | pushed |
enum Map3DPushPull {
    /// A line's stops as its trains' locomotives see them: each stop's
    /// place from the foot (0), and the places of its zigzags.
    struct Line: Equatable, Sendable {
        let places: [StationID: Int]
        let zigzags: [Int]

        /// Whether the locomotive leads a train on its way from the stop at
        /// place `from` to the one at `to`: on the leg after as many zigzags
        /// as lie at or below the lower of the two, pulling up the odd legs
        /// and down the even ones. `nil` for no way at all.
        func locomotiveLeads(from: Int, to: Int) -> Bool? {
            guard from != to else { return nil }
            let leg = zigzags.count(where: { $0 <= min(from, to) })
            return Map3DPushPull.locomotiveLeads(leg: leg, up: to > from)
        }
    }

    /// Whether the locomotive leads a train on leg `leg` (after as many
    /// turnbacks from the foot), going up the line or down it.
    static func locomotiveLeads(leg: Int, up: Bool) -> Bool {
        (leg % 2 == 1) == up
    }

    /// The line `acquisition` bought, if its trains keep their locomotive
    /// at one end (``RealBranchLine/Zigzags/foot``): found by its
    /// stations' names as they were bought. `nil` for any other line, and
    /// for one whose foot or a zigzag the player renamed or took off the
    /// line (its trains are drawn as before, locomotive first).
    static func line(of acquisition: LineAcquisition, in world: GameWorld) -> (line: ServiceLine, stops: Line)? {
        guard acquisition.kind == .railway, let zigzags = RealBranchLine.zigzags[acquisition.realLine], let foot = zigzags.foot,
              let id = acquisition.line, let line = world.line(id: id), line.stops.count > 1 else { return nil }
        let names = line.stops.map { world.station(id: $0)?.name }
        let fromFirst: Bool
        if names.first == foot {
            fromFirst = true
        } else if names.last == foot {
            fromFirst = false
        } else {
            return nil
        }
        var places: [StationID: Int] = [:]
        var turns: [Int] = []
        for (index, station) in line.stops.enumerated() {
            let place = fromFirst ? index : line.stops.count - 1 - index
            places[station] = place
            if let name = names[index], zigzags.stops.contains(name) { turns.append(place) }
        }
        guard turns.count == zigzags.stops.count, places.count == line.stops.count else { return nil }
        return (line, Line(places: places, zigzags: turns.sorted()))
    }

    /// Whether the locomotive leads `train`, a train of the line `stops`
    /// are, where it is now; `nil` when its timetable does not say (it has
    /// none, or never runs between two of the line's stops).
    ///
    /// A train on its way from one call to the next is as
    /// ``Line/locomotiveLeads(from:to:)`` has it. Standing at a call it is
    /// as it came in: GameCore turns it back as it leaves
    /// (``ScheduledStop/reverses``), and so does the locomotive change
    /// ends then, not before. Where the timetable goes off the line (to a
    /// depot and back), from the nearest way between two of the line's
    /// stops, each turn back between there and here swapping the ends.
    static func locomotiveLeads(_ train: Train, on stops: Line) -> Bool? {
        let timetable = train.timetable
        let count = timetable.count
        guard count > 1 else { return nil }
        // The way out of call `k` to the call after it, once round and on
        // to the first again for a train that repeats.
        func known(_ k: Int) -> Bool? {
            guard k + 1 < count || train.timetablePeriod != nil,
                  let from = stops.places[timetable[k].station], let to = stops.places[timetable[(k + 1) % count].station] else { return nil }
            return stops.locomotiveLeads(from: from, to: to)
        }
        // On the way out of call `k`: what the nearest known way says,
        // through the turns back between.
        func leaving(_ k: Int) -> Bool? {
            for away in 0..<count {
                if k - away >= 0, let leads = known(k - away) {
                    let turns = timetable[(k - away + 1)..<(k + 1)].count(where: \.reverses)
                    return leads == (turns % 2 == 0)
                }
                if away > 0, k + away < count, let leads = known(k + away) {
                    let turns = timetable[(k + 1)...(k + away)].count(where: \.reverses)
                    return leads == (turns % 2 == 0)
                }
            }
            return nil
        }
        // Standing at call `k`, not yet turned back there.
        func standing(_ k: Int) -> Bool? {
            if k > 0 { return leaving(k - 1) }
            return leaving(0).map { $0 != timetable[0].reverses }
        }
        switch train.execution {
        case .travellingToStop(let stop, let cycle)?:
            guard timetable.indices.contains(stop) else { return nil }
            if stop > 0 { return leaving(stop - 1) }
            // To its first call: from its last one, the round before, or
            // on its way into service, as it will stand there.
            return cycle > 0 && train.timetablePeriod != nil ? leaving(count - 1) : standing(0)
        case .waitingAtStop(let stop, _)?:
            guard timetable.indices.contains(stop) else { return nil }
            return standing(stop)
        case nil:
            // Its service over: as it came into its last call.
            return standing(count - 1)
        }
    }

    /// The trains of `world` drawn last car first: those of a line whose
    /// locomotives stay at one end (``line(of:in:)``) where the locomotive
    /// is behind.
    static func pushed(in world: GameWorld) -> Set<TrainID> {
        var pushed: Set<TrainID> = []
        for acquisition in world.acquisitions {
            guard let (line, stops) = line(of: acquisition, in: world) else { continue }
            for id in line.assignedTrains {
                guard let train = world.train(id: id), train.position != nil else { continue }
                if locomotiveLeads(train, on: stops) == false { pushed.insert(id) }
            }
        }
        return pushed
    }
}
