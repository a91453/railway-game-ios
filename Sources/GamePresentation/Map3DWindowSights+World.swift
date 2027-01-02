import GameCore

// Decision 2583: what `Map3DWindowSights.swift`'s rules read of a world.

extension Map3DWindowSights {
    // MARK: The landmarks

    /// The postcards' landmarks on `world`'s map, in the catalogue's order;
    /// none on a map of no real place.
    static func landmarks(in world: GameWorld) -> [Landmark] {
        guard let frame = RealWorldFrame(world: world) else { return [] }
        let region = WorldRegion(bounds: world.bounds), metre = Double(WorldCoordinate.unitsPerMetre)
        return RailPassportPhotoEvaluator.places.compactMap { place in
            guard !isStation(place.id), let spot = PostcardCatalogue.spot(landmarkID: place.id) else { return nil }
            let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
            guard (region.minX...region.maxX).contains(at.x), (region.minY...region.maxY).contains(at.y) else { return nil }
            return Landmark(id: place.id, title: spot.title, x: at.x / metre + Double(place.middle.x), y: at.y / metre - Double(place.middle.y),
                            height: Double(place.height), isLead: spot.vantage == .trainWindow)
        }
    }

    /// The people living and working within ``cityRadius`` metres that make
    /// a city of it: some 4,000 to the square kilometre, from which Japan's
    /// census counts a densely inhabited district.
    static let cityPeople: Int64 = 2_000
    static let cityRadius: Int64 = 400

    static func isCity(x: Double, y: Double, in world: GameWorld) -> Bool {
        let unit = WorldCoordinate.unitsPerMetre
        let people = world.land.totals(within: cityRadius * unit, of: PlanPoint(x: Int64(x * Double(unit)), y: Int64(y * Double(unit))))
        return people.residents + people.jobs >= cityPeople
    }

    // MARK: The way ahead

    /// The sights ahead of `train`. Looks up routes, so not for every
    /// picture (``Outing``).
    public static func sights(ahead train: Train, in world: GameWorld) -> [Sight] {
        let landmarks = landmarks(in: world)
        guard !landmarks.isEmpty else { return [] }
        // No farther than it can run before what is there would be told.
        let reach = min(Double(train.performance.topSpeed) / 3.6 * lead + 1_000, Self.reach)
        let way = Map3DWindowSeatOutlook.way(ahead: train, in: world, step: step, reach: reach), unit = Double(WorldCoordinate.unitsPerMetre)
        let spots = way.spots.enumerated().map { index, spot in
            Spot(along: Double(index) * step, x: spot.x / unit, y: spot.y / unit, dx: spot.dx, dy: spot.dy, inTunnel: spot.inTunnel, isTurned: spot.isTurned)
        }
        let clock = Clock(train: train, stops: way.stops, in: world)
        return sights(of: landmarks, along: spots, endsOpen: spots.count >= Int(reach / step), inCity: { isCity(x: $0.x, y: $0.y, in: world) },
                      passAt: clock.second(at:))
    }

    /// When a train will be where along its way, by its run and then its
    /// timetable, which it is taken to run as late as it is now.
    struct Clock {
        /// From one stop to the next: metres along the way and game seconds.
        struct Leg {
            let from: Double, to: Double
            let leaves: Double, arrives: Double
        }

        private(set) var legs: [Leg] = []
        /// The run under way: its curve, and how much of it is done.
        private var run: (start: Double, done: Int64, curve: RunCurve)?
        private let now: Double

        init(train: Train, stops: [Double], in world: GameWorld) {
            now = Double(world.clock.now.seconds)
            let timetable = train.timetable
            guard let execution = train.execution, timetable.indices.contains(execution.stop) else { return }
            let period = train.timetablePeriod ?? 0
            var stop = execution.stop, leaves = now, from = 0.0
            var isUnderWay = false
            if case .waitingAtStop = execution {
                leaves = max(now, Double(timetable[stop].departure.seconds + execution.cycle * period))
            } else {
                isUnderWay = true
                // Towards `stop`, from the one before it.
                stop = stop == 0 ? timetable.count - 1 : stop - 1
            }
            for to in stops {
                let next = (stop + 1) % timetable.count, round = next == 0 ? period : 0
                var arrives = leaves + Double(max(timetable[next].arrival.seconds + round - timetable[stop].departure.seconds, 1))
                if isUnderWay {
                    if let run = train.times?.run, let curve = world.runCurve(of: run, for: train.performance) {
                        let elapsed = min(max(world.clock.now.seconds - run.start.seconds, 0), run.seconds)
                        self.run = (Double(run.start.seconds), elapsed == run.seconds ? run.length : curve.distance(at: elapsed * 1_000), curve)
                        arrives = max(Double(run.end.seconds), now + 1)
                    } else {
                        arrives = max(Double(timetable[next].arrival.seconds + execution.cycle * period), now + 1)
                    }
                    isUnderWay = false
                }
                legs.append(Leg(from: from, to: to, leaves: leaves, arrives: arrives))
                leaves = arrives + Double(max(timetable[next].departure.seconds - timetable[next].arrival.seconds, 0))
                from = to
                stop = next
            }
        }

        /// The game second the train is `along` metres on; where it stands
        /// at a stop, when it comes there.
        func second(at along: Double) -> Double {
            guard let index = legs.firstIndex(where: { along <= $0.to }) ?? legs.indices.last else { return now + along / 20 }
            if index == 0, let run {
                let done = run.done + Int64(along * Double(WorldCoordinate.unitsPerMetre))
                return max(now, run.start + Double(run.curve.time(atDistance: min(done, run.curve.length))) / 1_000)
            }
            let leg = legs[index], share = leg.to > leg.from ? min((along - leg.from) / (leg.to - leg.from), 1) : 1
            return leg.leaves + (leg.arrives - leg.leaves) * share
        }
    }

    // MARK: The train now

    /// What the sights ahead of a train are looked up for: again when it
    /// comes to a stop, leaves it or is held, and every half minute.
    public struct Outing: Hashable, Sendable {
        public let train: TrainID
        let stop: Int
        let cycle: Int64
        let stands: Bool
        let ranFrom: Int64?
        let halfMinute: Int64

        /// `nil` for a train that is not on the track, and where the clock
        /// runs too fast for a sight to be read.
        public init?(train: Train, in world: GameWorld) {
            guard train.position != nil, Guide.isReadable(tenthsPerTick: world.clock.runningSpeed.tenthsPerTick) else { return nil }
            self.train = train.id
            stop = train.execution?.stop ?? 0
            cycle = train.execution?.cycle ?? 0
            stands = if case .waitingAtStop? = train.execution { true } else { false }
            ranFrom = train.times?.run?.start.seconds
            halfMinute = world.clock.now.seconds / 30
        }
    }

    public static func moment(of train: Train, in world: GameWorld) -> Moment {
        let stop = train.execution?.stop ?? 0
        let turns = train.timetable.prefix(max(stop, 0)).count(where: \.reverses)
        let inTunnel = if case .onEdge(let way, let offset)? = train.position { Map3DWindowSeatOutlook.isTunnel(way, at: offset, in: world) } else { false }
        return Moment(trip: Trip(train: train.id.rawValue, cycle: train.execution?.cycle ?? 0, turns: turns),
                      now: Double(world.clock.now.seconds), tenthsPerTick: world.clock.runningSpeed.tenthsPerTick, inTunnel: inTunnel)
    }

    // MARK: In the 3D map

    /// The middle of landmark `id` in `scene`, to look at; `nil` for one not
    /// on its map.
    public static func point(of id: String, in world: GameWorld, scene: Map3DScene) -> Map3DPoint? {
        RailPassportPhotoEvaluator.landmarks(in: world, origin: (scene.originX, scene.originY), ground: Map3DPick.ground(of: scene, world: world))
            .first { $0.id == id }?.middle
    }
}

extension Map3DWindowSights {
    /// `follow`, of `train` in `world`, looking out of `side` of the train:
    /// the window view only, where the landmark is on the other one. A seat
    /// picked stays in its car and row, across the aisle.
    public static func facing(_ side: Map3DWindowSide, _ follow: Map3DFollow, of train: Train, in world: GameWorld) -> Map3DFollow {
        guard follow.view == .window else { return follow }
        var next = follow
        next.windowSide = side == .left ? .left : .right
        if let seat = follow.windowSeat, let seats = Map3DWindowSeatConsist(train: train, in: world), seats.place(of: seat).side != side {
            next.windowSeat = .init(carIndex: seat.carIndex, bayIndex: seat.bayIndex, side: seat.side == .left ? .right : .left)
        }
        return next
    }
}
