// One step of the dispatcher's way out of a deadlock (decision 910: one
// step a file, in the order of `DeadlockRescueList.swift`).

extension GameWorld {
    /// Decision 1363: in deadlock `stuck`, the first service following others
    /// (`!request.departs`) stopped short of its call's station whose route can
    /// be diverted to another free berth of the same station (respecting planned
    /// directions and ``detourAllowance``), where standing there frees another
    /// train of `stuck`. Unlike ``berthChange(memo:)`` (decisions 278, 810,
    /// 1111), which runs only for idle or spare holders, this fires only when a
    /// deadlock has already formed and a waiting train holds the approaching
    /// train's default berth while another platform at the station stands empty.
    @inline(never)
    mutating func followingServiceChangingBerth(in stuck: [TrainID: (candidate: Train, departs: Bool)], memo: inout DispatchMemo) -> TrainID? {
        let holders = trackHolders(memo: &memo.directions)
        for id in stuck.keys.sorted() {
            guard let request = stuck[id], !request.departs,
                  let index = trains.firstIndex(where: { $0.id == id })
            else { continue }
            let train = trains[index]
            guard case .travellingToStop(let stop, let cycle)? = train.execution,
                  train.movement.rate > 0,
                  let position = train.position,
                  let start = train.placement
            else { continue }
            let station = train.timetable[stop].station
            var taken: Set<TrackEdgeID> = []
            for other in trains where other.id != id {
                guard case .travellingToStop(let call, _)? = other.execution,
                      other.timetable[call].station == station
                else { continue }
                if let last = other.movement.edges.last {
                    taken.insert(last)
                } else if case .onEdge(let traversal, _)? = other.position {
                    taken.insert(traversal.edge)
                }
            }
            let currentBerth = train.movement.edges.last
            let blocked = blockedTrack(except: id, holders: holders)
            let forbidden = opposingServiceTraversals(for: train, memo: &memo.directions)
            let left = routeLength(of: train)
            let (limit, overflow) = left.addingReportingOverflow(Self.detourAllowance)
            var best: (train: Train, distance: Int64)?
            for berth in berths(of: station, length: train.length)
            where !taken.contains(berth.traversal.edge) && berth.traversal.edge != currentBerth {
                guard let free = path(from: position, toStation: station, length: train.length, avoiding: blocked, only: berth),
                      let way = path(from: position, toStation: station, length: train.length, avoiding: blocked,
                                     forbidden: forbidden.subtracting(terminusTraversals(along: free, to: station)), only: berth),
                      way.distance > 0, overflow || way.distance <= limit, way.distance < best?.distance ?? .max,
                      goesOn(train, along: way, stop: stop, paths: &memo.directions.paths),
                      case .granted(let granted) = reserving(rerouted(train, along: way, stop: stop, cycle: cycle),
                                                              following: true, memo: &memo.directions)
                else { continue }
                let step = travelling(granted, distance: 1, memo: &memo.directions)
                guard step.position != granted.position || step.cursor != granted.movement.cursor else { continue }
                let there = placement(start, after: way)
                var standing = train
                standing.position = there.position
                standing.trailEdges = there.trailEdges
                standing.movement.edges = []
                standing.movement.cursor = 0
                standing.movement.end = way.end
                standing.reservation = []
                let aside = replacing(standing)
                var asideMemo = DirectionMemo()
                let asideHolders = aside.trackHolders(memo: &asideMemo)
                var freed = false
                for (otherID, otherReq) in stuck where otherID != id {
                    if otherReq.departs {
                        if case .granted = aside.reservingDeparture(otherReq.candidate, memo: &asideMemo) { freed = true }
                    } else if aside.holder(of: aside.envelopeCover(of: otherReq.candidate, memo: &asideMemo), except: otherID,
                                           holders: asideHolders) == nil {
                        freed = true
                    }
                    if freed { break }
                }
                guard freed else { continue }
                best = (granted, way.distance)
            }
            if let best {
                trains[index] = best.train
                return id
            }
        }
        return nil
    }
}
