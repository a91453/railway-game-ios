import GameCore

// Decision 1066 (SHINKANSEN-THROUGH, BUNDLE-SHARED-TRACK #1): Mizuho and
// Sakura through trains running in one trip across the Kyushu Shinkansen
// (Kumamoto–Hakata) and the Sanyo Shinkansen (Hakata–Kokura) over the
// shared Hakata platforms and joined tracks laid by decision 1032
// (SANYO-HAKATA-SHARED).
//
// Why a service line of its own beside `kyushushinkansen:KS` and
// `sanyoshinkansen:SY`:
// - The Sanyo Shinkansen runs sixteen-car (400 m) sets that do not fit the
//   Kyushu Shinkansen's 200 m platforms south of Hakata.
// - Real Mizuho and Sakura through trains are eight-car N700 7000/8000 sets
//   (`Map3DKyushuN700`), calling at Hakata for two minutes on the shared
//   through platforms (southbound track 15, northbound track 14, with the
//   other Sanyo-side platforms 13–16 as alternates, per decision 1032 §1).
// - Keeping `kyushushinkansen:KS` and `sanyoshinkansen:SY` untouched means
//   buying the Kyushu Shinkansen alone behaves identically, and an old save
//   where the Sanyo Shinkansen laid its own platforms beside Hakata
//   (`joins == nil`) has no through service.
//
// Save version and golden schema are unchanged: the through service is an
// optional field on ``RealLineAcquisition`` (decoded as `nil` in old logs)
// and creates a regular ``ServiceLine`` recorded under ``realLineID``.

/// Decision 1066: Mizuho and Sakura through service between Kumamoto and
/// Kokura across the Kyushu and Sanyo Shinkansen.
public enum ShinkansenThroughRuns {
    /// The ``LineAcquisition/realLine`` recorded for the through service,
    /// drawing its trains as eight-car N700 7000/8000 sets
    /// (``Map3DRealTrains/japanFormation(system:id:name:)``).
    public static let realLineID = "kyushushinkansen:THROUGH"

    /// The stops on the Kyushu Shinkansen's side, in order from Kumamoto to
    /// Hakata, before Kokura on the Sanyo Shinkansen's side.
    static let kyushuStopNames = ["熊本", "久留米", "新鳥栖", "博多"]

    /// Every through train stops at Hakata for two minutes (decision 1032 §1).
    public static let hakataDwellSeconds: Int64 = 120

    /// Dwell at intermediate Kyushu stops (Kurume, Shin-Tosu) for Sakura runs.
    static let intermediateDwellSeconds: Int64 = 60

    /// Number of Mizuho runs each way per day (decision 1032 §1: 8 each way).
    public static let mizuhoEachWay = 8

    /// Number of Sakura runs each way per day (decision 1032 §1: 17–18 each
    /// way; equal both ways so overnight sets return to their starting ends).
    public static let sakuraEachWay = 17

    /// Display name of the through service line.
    static func lineName(in language: DisplayLanguage) -> String {
        switch language {
        case .english: "Sanyo–Kyushu Shinkansen (Mizuho / Sakura)"
        case .traditionalChinese: "山陽・九州新幹線（瑞穗／櫻花）"
        case .japanese: "山陽・九州新幹線（みずほ・さくら）"
        }
    }

    /// Colour of the through service line (JR West/Kyushu through sakura pink-violet).
    static let color = LineColor(rgb: 0x9B2D6D)

    /// The day's Mizuho and Sakura runs along `[熊本, 久留米, 新鳥栖, 博多, 小倉]`
    /// (indices `0...4`):
    /// - Sakura: 17 each way, calling at all 5 stops, 2 min at Hakata.
    /// - Mizuho: 8 each way, calling at Kumamoto, Hakata and Kokura (passing
    ///   Kurume and Shin-Tosu), 2 min at Hakata.
    ///
    /// Departures are staggered against the Sanyo Shinkansen's `:00/:15/:30/:45`
    /// clockface so through trains and Sanyo locals share Hakata–Kokura cleanly,
    /// and balanced so 4 sets (3 overnight at Kumamoto, 1 at Kokura) cover all
    /// 50 runs every day.
    static func makeRuns() -> [LineRun] {
        // Section running times (seconds) between stops [0:熊本, 1:久留米, 2:新鳥栖, 3:博多, 4:小倉].
        let kumamotoToKurume: Int64 = 26 * 60      // 1560 s (skips 3 local stops)
        let kurumeToShinTosu: Int64 = 5 * 60       // 300 s
        let shinTosuToHakata: Int64 = 11 * 60      // 660 s
        let kumamotoToHakataFast: Int64 = 38 * 60  // 2280 s (Mizuho nonstop)
        let hakataToKokura: Int64 = 17 * 60        // 1020 s
        let midDwell = intermediateDwellSeconds
        let hakataDwell = hakataDwellSeconds

        func sakuraNorth(departKumamoto t0: Int64) -> LineRun {
            let a1 = t0 + kumamotoToKurume, d1 = a1 + midDwell
            let a2 = d1 + kurumeToShinTosu, d2 = a2 + midDwell
            let a3 = d2 + shinTosuToHakata, d3 = a3 + hakataDwell
            let a4 = d3 + hakataToKokura
            return LineRun(from: 0, to: 4, times: [
                LineRunTime(arrival: t0, departure: t0),
                LineRunTime(arrival: a1, departure: d1),
                LineRunTime(arrival: a2, departure: d2),
                LineRunTime(arrival: a3, departure: d3),
                LineRunTime(arrival: a4, departure: a4),
            ])
        }

        func sakuraSouth(departKokura t0: Int64) -> LineRun {
            let a3 = t0 + hakataToKokura, d3 = a3 + hakataDwell
            let a2 = d3 + shinTosuToHakata, d2 = a2 + midDwell
            let a1 = d2 + kurumeToShinTosu, d1 = a1 + midDwell
            let a0 = d1 + kumamotoToKurume
            return LineRun(from: 4, to: 0, times: [
                LineRunTime(arrival: t0, departure: t0),
                LineRunTime(arrival: a3, departure: d3),
                LineRunTime(arrival: a2, departure: d2),
                LineRunTime(arrival: a1, departure: d1),
                LineRunTime(arrival: a0, departure: a0),
            ])
        }

        func mizuhoNorth(departKumamoto t0: Int64) -> LineRun {
            let a3 = t0 + kumamotoToHakataFast, d3 = a3 + hakataDwell
            let a4 = d3 + hakataToKokura
            return LineRun(from: 0, to: 4, times: [
                LineRunTime(arrival: t0, departure: t0),
                LineRunTime(arrival: a3, departure: d3),
                LineRunTime(arrival: a4, departure: a4),
            ], passes: [1, 2])
        }

        func mizuhoSouth(departKokura t0: Int64) -> LineRun {
            let a3 = t0 + hakataToKokura, d3 = a3 + hakataDwell
            let a0 = d3 + kumamotoToHakataFast
            return LineRun(from: 4, to: 0, times: [
                LineRunTime(arrival: t0, departure: t0),
                LineRunTime(arrival: a3, departure: d3),
                LineRunTime(arrival: a0, departure: a0),
            ], passes: [2, 1])
        }

        var runs: [LineRun] = []
        // Sakura: hourly 06:10..22:10 northbound (17), 06:23..22:23 southbound (17).
        for hour in 6..<(6 + sakuraEachWay) {
            runs.append(sakuraNorth(departKumamoto: Int64(hour) * 3600 + 10 * 60))
            runs.append(sakuraSouth(departKokura: Int64(hour) * 3600 + 23 * 60))
        }
        // Mizuho: every two hours 06:38..20:38 northbound (8), 07:56..21:56 southbound (8).
        // Departing Kokura at :56 clears Kokura's dedicated through track before
        // the northbound Sakura leaves Hakata at :56, avoiding Kokura platform
        // conflicts, and arrives Kumamoto at :53 (17 min turn to :10).
        for i in 0..<mizuhoEachWay {
            let northHour = 6 + i * 2
            let southHour = 7 + i * 2
            runs.append(mizuhoNorth(departKumamoto: Int64(northHour) * 3600 + 38 * 60))
            runs.append(mizuhoSouth(departKokura: Int64(southHour) * 3600 + 56 * 60))
        }
        return runs.sorted(by: runPrecedes)
    }

    /// Decision 1308: even two through trains leaving the same stop at
    /// the same second have an order by destination and timetable.
    static func runPrecedes(_ lhs: LineRun, _ rhs: LineRun) -> Bool {
        let a = (lhs.times[0].departure, lhs.from, lhs.to, lhs.days)
        let b = (rhs.times[0].departure, rhs.from, rhs.to, rhs.days)
        if a != b { return a < b }
        if lhs.times == rhs.times { return lhs.passes.lexicographicallyPrecedes(rhs.passes) }
        return lhs.times.lexicographicallyPrecedes(rhs.times) {
            ($0.arrival, $0.departure) < ($1.arrival, $1.departure)
        }
    }

    static func depotPrecedes(_ lhs: (id: StationID, dist: Double), _ rhs: (id: StationID, dist: Double)) -> Bool {
        (lhs.dist, lhs.id) < (rhs.dist, rhs.id)
    }

    /// Decision 1126 (SHINKANSEN-THROUGH-KAGOSHIMA): the Kyushu
    /// Shinkansen's end the through trains run to when its line reaches it.
    static let kagoshimaChuoName = "鹿兒島中央"

    /// Decision 1126: the Kyushu Shinkansen's Mizuho and Sakura between
    /// Kagoshima-Chuo and Hakata that run on to Kokura and back as the
    /// through service, each named by its way and its minute at Hakata on
    /// the Kyushu Shinkansen's own timetable (northbound: when it gets in;
    /// southbound: when it leaves), with how long it stands at Hakata
    /// (two minutes, longer where the Sanyo Shinkansen's own trains need
    /// the time). Twenty each way, ten of them Mizuho; the Kyushu
    /// Shinkansen keeps its other runs, the first southbound and last
    /// northbound Sakura among them, so its own sets and these seven
    /// (five from Kagoshima-Chuo, two from Kokura) each start and end the
    /// day where they stand, and no set at Kokura is one more than the
    /// runs leaving within the hour need, of the sets there and on their
    /// way in, which would send it to the depot at Kumamoto (decision 609;
    /// the two there overnight are the two runs that leave before the
    /// first comes in, decision 954)
    /// (`tools/fukuoka-map/plan_shinkansen_through.py`).
    static let kagoshimaRuns: [(northbound: Bool, hakataMinute: Int64, hakataDwell: Int64)] = [
        (true, 432, 120), (true, 466, 120), (true, 590, 120), (true, 619, 120), (true, 671, 120),
        (true, 731, 120), (true, 751, 120), (true, 802, 300), (true, 851, 120), (true, 871, 120),
        (true, 931, 120), (true, 1031, 120), (true, 1051, 120), (true, 1091, 120), (true, 1151, 120),
        (true, 1175, 120), (true, 1203, 270), (true, 1254, 120), (true, 1295, 120), (true, 1307, 120),
        (false, 424, 120), (false, 442, 240), (false, 488, 120), (false, 544, 120), (false, 664, 120),
        (false, 682, 240), (false, 724, 120), (false, 784, 120), (false, 802, 240), (false, 862, 240),
        (false, 904, 120), (false, 964, 120), (false, 982, 240), (false, 1086, 120), (false, 1102, 240),
        (false, 1164, 360), (false, 1206, 120), (false, 1254, 120), (false, 1260, 120), (false, 1306, 120),
    ]

    /// Decision 1126: sets the through service starts the day with at
    /// Kagoshima-Chuo (or the Kyushu Shinkansen's depot nearest it) and at
    /// Kokura.
    static let kagoshimaSets = 5
    static let kokuraSets = 2

    /// Decision 1126: Hakata to Kokura, as ``makeRuns()``.
    static let hakataToKokuraSeconds: Int64 = 17 * 60

    /// Decision 1126: the through runs taken from `kyushuLine`'s, along the
    /// through line's stops (the Kyushu Shinkansen's from `kagoshima` to
    /// `hakata`, indices into its stops, then Kokura), and the indices of
    /// the Kyushu Shinkansen's runs they take; a run of ``kagoshimaRuns``
    /// its timetable does not hold is left out.
    static func takenRuns(of kyushuLine: ServiceLine, kagoshima: Int, hakata: Int) -> (runs: [LineRun], taken: [Int]) {
        let span = abs(hakata - kagoshima)
        let kokura = span + 1
        func mapped(_ index: Int) -> Int { kagoshima < hakata ? index - kagoshima : kagoshima - index }
        var runs: [LineRun] = [], taken: [Int] = []
        for wanted in kagoshimaRuns {
            guard let index = kyushuLine.runs.indices.first(where: { index in
                let run = kyushuLine.runs[index]
                guard !taken.contains(index), run.way == nil, let first = run.times.first, let last = run.times.last else { return false }
                return wanted.northbound
                    ? run.from == kagoshima && run.to == hakata && last.arrival / 60 == wanted.hakataMinute
                    : run.from == hakata && run.to == kagoshima && first.departure / 60 == wanted.hakataMinute
            }) else { continue }
            let run = kyushuLine.runs[index]
            let passes = run.passes.map(mapped)
            if wanted.northbound {
                guard let last = run.times.last else { continue }
                let leave = last.arrival + wanted.hakataDwell
                let times = run.times.dropLast() + [
                    LineRunTime(arrival: last.arrival, departure: leave),
                    LineRunTime(arrival: leave + hakataToKokuraSeconds, departure: leave + hakataToKokuraSeconds),
                ]
                runs.append(LineRun(from: 0, to: kokura, times: Array(times), days: run.days, passes: passes))
            } else {
                guard let first = run.times.first else { continue }
                let arrive = first.departure - wanted.hakataDwell
                let start = arrive - hakataToKokuraSeconds
                let times = [
                    LineRunTime(arrival: start, departure: start),
                    LineRunTime(arrival: arrive, departure: first.departure),
                ] + run.times.dropFirst()
                runs.append(LineRun(from: kokura, to: 0, times: times, days: run.days, passes: passes))
            }
            taken.append(index)
        }
        return (runs.sorted(by: runPrecedes), taken.sorted())
    }

    /// Decision 1126: plans the through service between Kagoshima-Chuo and
    /// Kokura, taking the Kyushu Shinkansen's Mizuho and Sakura of
    /// ``kagoshimaRuns`` (`nil` when its line does not reach
    /// Kagoshima-Chuo, as on the maps before decision 1082, or there are
    /// not berths enough for the sets).
    static func planToKagoshima(
        kyushuRealLine: String,
        kokuraPlatforms: [(piece: Int, zone: ClosedRange<Double>)],
        kokuraUsedCount: Int,
        language: DisplayLanguage,
        in world: GameWorld
    ) -> RealLineAcquisition.ThroughService? {
        guard let kyushuLineID = world.acquisition(of: kyushuRealLine)?.line,
              let kyushuLine = world.line(id: kyushuLineID),
              let hakata = kyushuLine.stops.firstIndex(where: { world.station(id: $0)?.name == "博多" }),
              let kagoshima = kyushuLine.stops.firstIndex(where: { world.station(id: $0)?.name == kagoshimaChuoName }),
              hakata != kagoshima, let kagoshimaStation = world.station(id: kyushuLine.stops[kagoshima])
        else { return nil }
        let beforeJoin = kagoshima < hakata
            ? Array(kyushuLine.stops[kagoshima...hakata])
            : Array(kyushuLine.stops[hakata...kagoshima].reversed())
        let (runs, taken) = takenRuns(of: kyushuLine, kagoshima: kagoshima, hakata: hakata)
        // Every run taken leaves the Kyushu Shinkansen runs of its own.
        guard !runs.isEmpty, taken.count < kyushuLine.runs.count else { return nil }

        let carLength = RealBranchLine.platformLength(cars: 8, of: .highSpeed, real: world.realCarLengths)
        // Decision 1279: nor where a train on its way holds the track (its
        // path, what it has reserved, the cars behind it): a set put there
        // was refused (07:00, a Kyushu Shinkansen train on its way into
        // its depot), and the Sanyo Shinkansen was bought without them.
        let standing = Set(world.trains.flatMap { train -> [TrackEdgeID] in
            guard case .onEdge(let traversal, _)? = train.position else { return [] }
            let reserved = train.reservation.compactMap { resource -> TrackEdgeID? in
                if case .span(let span) = resource { return span.edge }
                return nil
            }
            return [traversal.edge] + train.trailEdges + train.movement.remainingEdges + reserved
        })
        func free(at station: StationID, onTrack track: Set<TrackEdgeID>?) -> [TrackPlatform] {
            world.network.platforms(of: station)
                .filter { (track?.contains($0.edge) ?? true) && !standing.contains($0.edge) && $0.end - $0.start >= carLength }
                .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }
        }
        let spareKokura = Array(kokuraPlatforms.dropFirst(kokuraUsedCount).prefix(kokuraSets))
        guard spareKokura.count == kokuraSets else { return nil }

        // The Kyushu Shinkansen's depots nearest Kagoshima-Chuo first
        // (Sendai, decision 1082), then Kagoshima-Chuo's own platforms.
        // Decision 1279: not the Hakata General Depot, which stables the
        // Sanyo Shinkansen's Hakata sets and the line's own there.
        let hakataDepots = Set(RealLineLaying.depotsStabling("博多", of: kyushuLineID, in: world))
        let depots = kyushuLine.depots.filter { !hakataDepots.contains($0) }
            .compactMap { id -> (id: StationID, dist: Double)? in
                guard let depot = world.station(id: id) else { return nil }
                return (id, (WorldVector(depot.location) - WorldVector(kagoshimaStation.location)).length)
            }
            .sorted(by: depotPrecedes)
        var berths: [(platform: TrackPlatform, depot: StationID?)] = []
        for depot in depots where berths.count < kagoshimaSets {
            berths += free(at: depot.id, onTrack: nil).prefix(kagoshimaSets - berths.count).map { ($0, depot.id) }
        }
        let kyushuTrack = Set(world.acquisition(of: kyushuRealLine)?.track ?? [])
        if berths.count < kagoshimaSets {
            berths += free(at: kyushuLine.stops[kagoshima], onTrack: kyushuTrack)
                .suffix(kagoshimaSets - berths.count).map { ($0, nil) }
        }
        guard berths.count == kagoshimaSets, let north = world.station(id: beforeJoin[1]) else { return nil }
        let northWay = WorldVector(north.location) - WorldVector(kagoshimaStation.location)

        let name = lineName(in: language)
        var starts: [RealLineAcquisition.Start] = []
        for berth in berths {
            var forward = true
            if berth.depot == nil, let geometry = world.trackGeometry(of: berth.platform.edge) {
                let direction = geometry.location(at: (berth.platform.start + berth.platform.end) / 2).direction
                forward = Double(direction.dx) * northWay.x + Double(direction.dy) * northWay.y > 0
            }
            var start = RealLineAcquisition.Start(
                name: RealWorldDemo.trainName(line: name, number: starts.count + 1, in: language),
                at: RealLineAcquisition.PieceAt(piece: 0, distance: 0),
                forward: forward
            )
            start.onPlatform = berth.platform
            starts.append(start)
        }
        // At Kokura facing toward Hakata, as ``plan(kyushuRealLine:kokuraPlatforms:kokuraUsedCount:language:in:)``:
        // on the line to Shin-Iwakuni (decision 1120) the two loops, which
        // the Sanyo Shinkansen's own trains leave to the through trains.
        for berth in spareKokura {
            starts.append(RealLineAcquisition.Start(
                name: RealWorldDemo.trainName(line: name, number: starts.count + 1, in: language),
                at: RealLineAcquisition.PieceAt(piece: berth.piece, distance: berth.zone.lowerBound),
                forward: false
            ))
        }
        return RealLineAcquisition.ThroughService(
            realLine: realLineID,
            lineName: name,
            color: color,
            beforeJoin: beforeJoin,
            ownStops: [1],
            runs: runs,
            cars: 8,
            trainType: .highSpeed,
            trains: starts,
            // The Kyushu Shinkansen's depots, nearest first, as a set with
            // nothing to run for a while at Kagoshima-Chuo goes in to the
            // one it reaches soonest (Sendai) and out again for its run.
            // Decision 1279: and last the Hakata General Depot, which a
            // set sent in from Kokura (in the way of a Sanyo Shinkansen
            // train there) reaches soonest: to Kumamoto's, 150 km off, it
            // was not back for its runs from Kokura (four a day fewer).
            depots: depots.isEmpty ? nil : depots.map(\.id) + hakataDepots.sorted(),
            takesRuns: taken
        )
    }

    /// The walk `base` (a leg's tracks) turned, a few steps before its
    /// end, onto `target`'s edge along the track it is on, or `nil` when
    /// none within a few steps does (decision 1066; decision 1120 lets the
    /// Sanyo Shinkansen's own leg into Kokura take it too).
    static func walk(to target: TrackPlatform, from base: [TrackTraversal], in world: GameWorld) -> [TrackTraversal]? {
        guard !base.isEmpty else { return nil }
        if base.last?.edge == target.edge { return base }
        let maxTrim = min(6, base.count - 1)
        for trim in 1...maxTrim {
            let prefix = Array(base.dropLast(trim))
            guard let lastStep = prefix.last else { continue }
            var queue: [[TrackTraversal]] = [[lastStep]]
            var visited: Set<TrackTraversal> = [lastStep]
            while !queue.isEmpty {
                let cur = queue.removeFirst()
                let step = cur[cur.count - 1]
                guard let edge = world.network.edge(step.edge),
                      let g1 = world.trackGeometry(of: step.edge) else { continue }
                let exitNode = step.direction == .forward ? edge.to : edge.from
                let d1 = g1.location(at: step.direction == .forward ? edge.length : 0).direction
                let v1x = step.direction == .forward ? Double(d1.dx) : -Double(d1.dx)
                let v1y = step.direction == .forward ? Double(d1.dy) : -Double(d1.dy)
                for nextEdge in world.network.edges where nextEdge.id != step.edge && (nextEdge.from == exitNode || nextEdge.to == exitNode) {
                    let nextDir: TrackEdgeDirection = nextEdge.from == exitNode ? .forward : .backward
                    guard let g2 = world.trackGeometry(of: nextEdge.id) else { continue }
                    let d2 = g2.location(at: nextDir == .forward ? 0 : nextEdge.length).direction
                    let v2x = nextDir == .forward ? Double(d2.dx) : -Double(d2.dx)
                    let v2y = nextDir == .forward ? Double(d2.dy) : -Double(d2.dy)
                    guard v1x * v2x + v1y * v2y > 0 else { continue }
                    let nextStep = TrackTraversal(edge: nextEdge.id, direction: nextDir)
                    if nextEdge.id == target.edge {
                        return Array(prefix.dropLast()) + cur + [nextStep]
                    }
                    if cur.count < 8, visited.insert(nextStep).inserted {
                        queue.append(cur + [nextStep])
                    }
                }
            }
        }
        return nil
    }

    /// Plans the through service when the Sanyo Shinkansen joins the Kyushu
    /// Shinkansen at Hakata (`joins.stop == 0`), or `nil` when the Kyushu
    /// Shinkansen's stations or overnight berths are not available.
    static func plan(
        kyushuRealLine: String,
        kokuraPlatforms: [(piece: Int, zone: ClosedRange<Double>)],
        kokuraUsedCount: Int,
        language: DisplayLanguage,
        in world: GameWorld
    ) -> RealLineAcquisition.ThroughService? {
        // Decision 1126: from Kagoshima-Chuo where the Kyushu Shinkansen
        // reaches it; from Kumamoto as decision 1066 on the maps before.
        if let toKagoshima = planToKagoshima(
            kyushuRealLine: kyushuRealLine, kokuraPlatforms: kokuraPlatforms, kokuraUsedCount: kokuraUsedCount, language: language, in: world
        ) {
            return toKagoshima
        }
        guard let kyushuLineID = world.acquisition(of: kyushuRealLine)?.line,
              let kyushuLine = world.line(id: kyushuLineID)
        else { return nil }

        // Resolve Kumamoto, Kurume, Shin-Tosu, Hakata on the Kyushu Shinkansen.
        var beforeJoin: [StationID] = []
        for name in kyushuStopNames {
            guard let station = kyushuLine.stops.first(where: { world.station(id: $0)?.name == name }) else { return nil }
            beforeJoin.append(station)
        }
        guard let kumamoto = beforeJoin.first, let nextNorth = world.station(id: beforeJoin[1]),
              let kumamotoStation = world.station(id: kumamoto) else { return nil }

        // Three overnight sets at Kumamoto: when the Kyushu Shinkansen has a
        // nearby depot with free sidings (decision 1082: Kumamoto General Depot
        // at Tomiai), stable the three through sets there so Kumamoto's four
        // through platforms stay completely clear for both lines' late-night
        // and early-morning trains. Fall back to free Kumamoto platforms when
        // no depot has room.
        let carLength = RealBranchLine.platformLength(cars: 8, of: .highSpeed, real: world.realCarLengths)
        let taken = Set(world.trains.compactMap { train -> TrackEdgeID? in
            if case .onEdge(let traversal, _)? = train.position { return traversal.edge }
            return nil
        })
        let spareKokura = kokuraPlatforms.dropFirst(kokuraUsedCount)
        guard let kokuraBerth = spareKokura.first else { return nil }

        let nearestDepot: (id: StationID, platforms: [TrackPlatform])? = kyushuLine.depots
            .compactMap { depotID -> (id: StationID, dist: Double, platforms: [TrackPlatform])? in
                guard let depotStation = world.station(id: depotID) else { return nil }
                let free = world.network.platforms(of: depotID)
                    .filter { !taken.contains($0.edge) && $0.end - $0.start >= carLength }
                    .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }
                guard free.count >= 3 else { return nil }
                let dist = (WorldVector(depotStation.location) - WorldVector(kumamotoStation.location)).length
                return (depotID, dist, free)
            }
            .min(by: { $0.dist < $1.dist })
            .map { ($0.id, $0.platforms) }

        let name = lineName(in: language)
        var starts: [RealLineAcquisition.Start] = []
        let throughDepots: [StationID]?
        if let depot = nearestDepot {
            throughDepots = [depot.id]
            // Three sets in Tomiai Depot (plus one at Kokura = 4 total,
            // matching decision 1066): keeps all sets on their regular cycle
            // without an idle spare triggering long empty pull-outs to Kokura.
            for platform in depot.platforms.prefix(3) {
                var start = RealLineAcquisition.Start(
                    name: RealWorldDemo.trainName(line: name, number: starts.count + 1, in: language),
                    at: RealLineAcquisition.PieceAt(piece: 0, distance: 0),
                    forward: true
                )
                start.onPlatform = platform
                starts.append(start)
            }
        } else {
            throughDepots = nil
            let kyushuTrack = Set(world.acquisition(of: kyushuRealLine)?.track ?? [])
            let kumamotoPlatforms = world.network.platforms(of: kumamoto)
                .filter { kyushuTrack.contains($0.edge) && !taken.contains($0.edge) && $0.end - $0.start >= carLength }
                .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }
            guard kumamotoPlatforms.count >= 3 else { return nil }
            let northWay = WorldVector(nextNorth.location) - WorldVector(kumamotoStation.location)
            for platform in kumamotoPlatforms.suffix(3) {
                guard let geometry = world.trackGeometry(of: platform.edge) else { return nil }
                let direction = geometry.location(at: (platform.start + platform.end) / 2).direction
                let along = Double(direction.dx) * northWay.x + Double(direction.dy) * northWay.y
                var start = RealLineAcquisition.Start(
                    name: RealWorldDemo.trainName(line: name, number: starts.count + 1, in: language),
                    at: RealLineAcquisition.PieceAt(piece: 0, distance: 0),
                    forward: along > 0
                )
                start.onPlatform = platform
                starts.append(start)
            }
        }
        // One set at Kokura facing south toward Hakata (`forward: false`, since
        // Sanyo pieces run from Hakata to Kokura).
        starts.append(RealLineAcquisition.Start(
            name: RealWorldDemo.trainName(line: name, number: starts.count + 1, in: language),
            at: RealLineAcquisition.PieceAt(piece: kokuraBerth.piece, distance: kokuraBerth.zone.lowerBound),
            forward: false
        ))

        return RealLineAcquisition.ThroughService(
            realLine: realLineID,
            lineName: name,
            color: color,
            beforeJoin: beforeJoin,
            ownStops: [1],
            runs: makeRuns(),
            cars: 8,
            trainType: .highSpeed,
            trains: starts,
            depots: throughDepots
        )
    }

    /// Route preferences for the through line `[熊本(0), 久留米(1), 新鳥栖(2), 博多(3), 小倉(4)]`:
    /// - Southbound into Hakata (`4 -> 3`): track 15 first, then 16, 14, 13
    ///   (decision 1032 §1: 25 of 26 southbound through trains use track 15).
    /// - Northbound into Hakata (`2 -> 3` Sakura, `0 -> 3` Mizuho): track 14
    ///   first, then 13, 15, 16 (decision 1032 §1: northbound through Sakura
    ///   and Mizuho use track 14/12, avoiding Sanyo Nozomi's primary 13).
    /// - Northbound leaving Hakata (`3 -> 4`): keep-left walk from the join
    ///   node to Kokura (`RealLineLaying.leavingWalk`), with Kokura's other
    ///   platforms as alternates.
    /// - Kyushu-side legs (`3->2`, `2->1`, `1->0`, `3->0`, `0->1`, `1->2`):
    ///   the Kyushu Shinkansen's own direction-matched platforms at each stop.
    static func routePreferences(
        of throughStops: [StationID],
        joins: RealLineAcquisition.Joining,
        kokuraPlatforms: [TrackPlatform],
        kokuraBetween: Bool = false,
        runs: [LineRun] = [],
        in world: GameWorld
    ) throws(GameError) -> [LineRoutePreference] {
        // Decision 1126: from Kagoshima-Chuo, the Kyushu Shinkansen's stops
        // to Hakata and then Kokura; decision 1066's five otherwise.
        guard throughStops.count >= 5,
              let kyushuLineID = world.acquisition(of: joins.line)?.line,
              let kyushuLine = world.line(id: kyushuLineID)
        else { throw .invalidTrackGeometry }

        let hakataIndex = throughStops.count - 2, kokuraIndex = throughStops.count - 1
        let hakata = throughStops[hakataIndex]
        let kokura = throughStops[kokuraIndex]
        let sanyoHakata = RealLineLaying.platformsAtJoinedEnd(station: hakata, line: kyushuLineID, in: world)
        guard !sanyoHakata.isEmpty else { throw .invalidTrackGeometry }

        // Sanyo-side platforms ordered west-to-east: [13, 14, 15, 16].
        func pick(_ indices: [Int]) -> (TrackPlatform, [TrackPlatform]) {
            let ordered = indices.compactMap { sanyoHakata.indices.contains($0) ? sanyoHakata[$0] : nil }
            let list = ordered.isEmpty ? sanyoHakata : ordered
            return (list[0], Array(list.dropFirst()))
        }
        let southHakata = pick([2, 3, 1, 0]) // 15, 16, 14, 13
        var northHakata = pick([1, 0, 2, 3]) // 14, 13, 15, 16
        // Decision 1279 (HAKATA-SHINKANSEN-DOUBLE-THROAT): where both of
        // the Kyushu Shinkansen's tracks run on past Hakata, northbound at
        // its own platforms (11, 12) on the track the Sanyo Shinkansen's
        // second one runs on from: out to Kokura straight ahead, never on
        // the track beside it that the Sanyo Shinkansen's trains come in
        // and go out on (13 to 16), which they waited for 20 minutes and
        // more; 14 and 13 when both are taken.
        if joins.inbound != nil {
            let kyushuOwn = (kyushuLine.routePreferences + kyushuLine.patterns.flatMap(\.routePreferences))
                .flatMap { [$0.platform] + $0.alternates }
                .filter { $0.station == hakata && !sanyoHakata.contains($0) }
            var own: [TrackPlatform] = []
            for platform in kyushuOwn where !own.contains(platform) { own.append(platform) }
            if let first = own.first {
                northHakata = (first, Array((own.dropFirst() + [northHakata.0] + northHakata.1).prefix(LineRoutePreference.maximumAlternates)))
            }
        }

        // Into Hakata northbound from the stop each run calls at before it
        // (decision 1066: Shin-Tosu for Sakura, Kumamoto for Mizuho).
        let northInto = throughStops.count == 5
            ? [2, 0]
            : Set(runs.compactMap { run -> Int? in
                let calls = run.calls
                guard run.from < run.to, let at = calls.firstIndex(of: hakataIndex), at > 0 else { return nil }
                return calls[at - 1]
            }).sorted()
        var routes: [LineRoutePreference] = [
            LineRoutePreference(from: kokuraIndex, to: hakataIndex, platform: southHakata.0, alternates: southHakata.1),
        ] + northInto.map { LineRoutePreference(from: $0, to: hakataIndex, platform: northHakata.0, alternates: northHakata.1) }

        // Leaving Hakata north to Kokura: keep left on the Sanyo Shinkansen's
        // second track out of the join lead, then branch at Kokura's throat
        // directly into the through service's dedicated 4th platform (disjoint
        // from Sanyo's tracks 11–13) so Sanyo arrivals never displace waiting
        // through sets at Kokura.
        func walkToPlatform(_ target: TrackPlatform, from base: [TrackTraversal]) -> [TrackTraversal]? {
            Self.walk(to: target, from: base, in: world)
        }

        if kokuraBetween, kokuraPlatforms.count >= 4 {
            // Decision 1120: Kokura a station between on the Sanyo
            // Shinkansen to Shin-Iwakuni (its first track's platform, its
            // second's, then the loop beside each): in from Hakata at the
            // loop beside the second track, or its main platform, never
            // across on the first track, the line's own trains taking the
            // main platform first, and back toward Hakata over the
            // crossover on that side (``RealBranchLine/othersTurnBackAt``).
            // Decision 1126: by the way to the loop, not a walk from the
            // joined line's track at Hakata, where the through trains do
            // not stand (they stand at the Sanyo Shinkansen's platforms):
            // they went to the main platform instead. The other loop next,
            // then the main platform: the Sanyo Shinkansen's own trains keep
            // to the main platforms.
            let main = kokuraPlatforms[1], loop = kokuraPlatforms[3]
            routes.append(LineRoutePreference(from: hakataIndex, to: kokuraIndex, platform: loop, alternates: [kokuraPlatforms[2], main]))
        } else if let leaving = RealLineLaying.leavingWalk(from: joins.inbound ?? joins.at, off: joins.line, to: kokura, leg: (hakataIndex, kokuraIndex), in: world) {
            let kokuraThrough = kokuraPlatforms.count >= 4
                ? (kokuraPlatforms.dropFirst(2).first(where: { $0 != leaving.platform }) ?? kokuraPlatforms[2])
                : leaving.platform
            if kokuraThrough != leaving.platform, let dedicatedWalk = walkToPlatform(kokuraThrough, from: leaving.tracks) {
                let nonPrimary = kokuraPlatforms.filter { $0 != kokuraThrough && $0 != leaving.platform }
                let alts = Array((nonPrimary.reversed() + [leaving.platform]).prefix(LineRoutePreference.maximumAlternates))
                routes.append(LineRoutePreference(from: hakataIndex, to: kokuraIndex, tracks: dedicatedWalk, platform: kokuraThrough, alternates: alts))
            } else {
                let others = kokuraPlatforms.filter { $0 != leaving.platform }
                routes.append(LineRoutePreference(
                    from: hakataIndex, to: kokuraIndex, tracks: leaving.tracks, platform: leaving.platform,
                    alternates: Array(others.reversed().prefix(LineRoutePreference.maximumAlternates))
                ))
            }
        } else if let last = kokuraPlatforms.last {
            routes.append(LineRoutePreference(
                from: hakataIndex, to: kokuraIndex, platform: last,
                alternates: Array(kokuraPlatforms.dropLast().reversed().prefix(LineRoutePreference.maximumAlternates))
            ))
        }

        // Decision 1126: the Kyushu Shinkansen's own platforms on every leg
        // south of Hakata (its route preferences, along the through line's
        // stops), the through trains running its Mizuho and Sakura; a leg
        // leaving Hakata takes no tracks of its own, the through train
        // standing at a Sanyo Shinkansen platform there.
        if throughStops.count > 5 {
            guard let kyushuHakata = kyushuLine.stops.firstIndex(of: hakata),
                  let kyushuEnd = kyushuLine.stops.firstIndex(of: throughStops[0])
            else { throw .invalidTrackGeometry }
            func mapped(_ index: Int) -> Int? {
                let along = kyushuEnd < kyushuHakata ? index - kyushuEnd : kyushuEnd - index
                return (0...hakataIndex).contains(along) ? along : nil
            }
            for pref in kyushuLine.routePreferences {
                guard let from = mapped(pref.from), let to = mapped(pref.to), to != hakataIndex else { continue }
                // Decision 1279: into Kagoshima-Chuo, below.
                guard to != 0 else { continue }
                routes.append(LineRoutePreference(
                    from: from, to: to, tracks: from == hakataIndex ? [] : pref.tracks, platform: pref.platform, alternates: pref.alternates
                ))
            }
            // Decision 1279: into Kagoshima-Chuo at the platforms the
            // Kyushu Shinkansen's own trains do not end their runs at, the
            // furthest from them first, theirs last: at its one platform
            // (a list of none), the through set came in behind the Kyushu
            // Shinkansen's train ending its run there and stood on its way
            // out to the depot, a deadlock (11:06, and 12:20 on the second
            // day, decision 1270).
            let kyushuTrack = Set(world.acquisition(of: joins.line)?.track ?? [])
            let theirs = Set(kyushuLine.routePreferences.filter { $0.to == kyushuEnd }.flatMap { [$0.platform] + $0.alternates })
            func middle(_ platform: TrackPlatform) -> WorldVector? {
                world.trackGeometry(of: platform.edge).map { WorldVector($0.location(at: (platform.start + platform.end) / 2).position.plan) }
            }
            let all = world.network.platforms(of: throughStops[0]).filter { kyushuTrack.contains($0.edge) }
            let anchors = all.filter(theirs.contains).compactMap(middle)
            func away(_ platform: TrackPlatform) -> Double {
                guard let at = middle(platform) else { return 0 }
                return anchors.map { ($0 - at).length }.min() ?? 0
            }
            let into = all.filter { !theirs.contains($0) }.sorted { away($0) > away($1) } + all.filter(theirs.contains)
            let froms = Set(runs.compactMap { run -> Int? in
                let calls = run.calls
                guard run.to == 0, calls.count >= 2 else { return nil }
                return calls[calls.count - 2]
            })
            if let first = into.first {
                for from in froms.sorted() {
                    routes.append(LineRoutePreference(from: from, to: 0, platform: first, alternates: Array(into.dropFirst().prefix(LineRoutePreference.maximumAlternates))))
                }
            }
            return routes
        }

        // Helper: find the Kyushu Shinkansen's platform preference arriving at
        // `station` while travelling northbound (towards Hakata) or southbound
        // (towards Kumamoto / Kagoshima-Chuo). Derive the stop-index direction
        // from Hakata vs Kumamoto so it works whether `kyushuLine.stops` runs
        // south-to-north or north-to-south (decision 1082).
        let northIsIncreasing = (kyushuLine.stops.firstIndex(of: hakata) ?? 0)
            > (kyushuLine.stops.firstIndex(of: throughStops[0]) ?? 0)
        func kyushuPreference(arrivingAt station: StationID, northbound: Bool) -> (TrackPlatform, [TrackPlatform])? {
            guard let targetIdx = kyushuLine.stops.firstIndex(of: station) else { return nil }
            if let match = kyushuLine.routePreferences.first(where: {
                $0.to == targetIdx && (($0.from < $0.to) == (northbound == northIsIncreasing))
            }) {
                return (match.platform, match.alternates)
            }
            return nil
        }

        // Helper: collect all platforms on the direction-matched side of a
        // 4-track Kyushu intermediate station (e.g. Kumamoto, Shin-Tosu),
        // ordered loop-first then main so through trains stop/turn on the
        // outer loop and keep the main through track free for KS expresses.
        let kyushuTrack = Set(world.acquisition(of: joins.line)?.track ?? [])
        func mid(_ p: TrackPlatform) -> WorldVector? {
            guard let g = world.trackGeometry(of: p.edge) else { return nil }
            return WorldVector(g.location(at: (p.start + p.end) / 2).position.plan)
        }
        func kyushuSidePlatforms(at station: StationID, northbound: Bool, loopFirst: Bool) -> (TrackPlatform, [TrackPlatform])? {
            guard let base = kyushuPreference(arrivingAt: station, northbound: northbound) else { return nil }
            let main = base.0
            guard let opposite = kyushuPreference(arrivingAt: station, northbound: !northbound)?.0,
                  let mainMid = mid(main), let oppMid = mid(opposite) else {
                return base
            }
            let across = oppMid - mainMid
            let all = world.network.platforms(of: station)
                .filter { kyushuTrack.contains($0.edge) }
            let sameSide = all.filter { p in
                guard p != main else { return true }
                guard let pm = mid(p) else { return false }
                return (pm - mainMid).dot(across) <= 0
            }
            let loops = sameSide.filter { $0 != main }
                .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }
            guard !loops.isEmpty else { return base }
            let ordered = loopFirst ? (loops + [main]) : ([main] + loops)
            return (ordered[0], Array(ordered.dropFirst().prefix(LineRoutePreference.maximumAlternates)))
        }

        let kyushuLegs: [(from: Int, to: Int, northbound: Bool, loopFirst: Bool)] = [
            (0, 1, true, false),  // Kumamoto -> Kurume (2 tracks)
            (1, 2, true, true),   // Kurume -> Shin-Tosu (prefer northbound loop)
            (3, 2, false, true),  // Hakata -> Shin-Tosu (prefer southbound loop)
            (2, 1, false, false), // Shin-Tosu -> Kurume (2 tracks)
        ]
        for leg in kyushuLegs {
            if let pref = kyushuSidePlatforms(at: throughStops[leg.to], northbound: leg.northbound, loopFirst: leg.loopFirst) {
                routes.append(LineRoutePreference(from: leg.from, to: leg.to, platform: pref.0, alternates: pref.1))
            }
        }
        // Arriving at Kumamoto (`1->0` Sakura, `3->0` Mizuho): when Kumamoto
        // is an intermediate 2-island 4-track station (decision 1082), only
        // its southbound platforms (tracks 11–12) are reachable from the north;
        // prefer the outer southbound loop (track 12) first with track 11 as
        // alternate so KS keeps its primary southbound through track free.
        if let pref = kyushuSidePlatforms(at: throughStops[0], northbound: false, loopFirst: true) {
            routes.append(LineRoutePreference(from: 1, to: 0, platform: pref.0, alternates: pref.1))
            routes.append(LineRoutePreference(from: 3, to: 0, platform: pref.0, alternates: pref.1))
        } else {
            let kumamotoPlatforms = world.network.platforms(of: throughStops[0])
                .filter { kyushuTrack.contains($0.edge) }
                .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }
            if let preferred = kumamotoPlatforms.last {
                let alternates = Array(kumamotoPlatforms.dropLast().reversed().prefix(LineRoutePreference.maximumAlternates))
                routes.append(LineRoutePreference(from: 1, to: 0, platform: preferred, alternates: alternates))
                routes.append(LineRoutePreference(from: 3, to: 0, platform: preferred, alternates: alternates))
            }
        }
        return routes
    }
}

// MARK: - Decision 1301: Kansai Sanyo–Tokaido Shinkansen through service (Shin-Kobe–Shin-Osaka–Kyoto)

/// Decision 1301: Nozomi / Hikari through service between Shin-Kobe and Kyoto
/// across the Sanyo Shinkansen (`sanyoshinkansen:SYK`) and Tokaido Shinkansen
/// (`tokaidoshinkansen:TK`) over Shin-Osaka's shared double-throat platforms.
public enum KansaiShinkansenThroughRuns {
    /// The ``LineAcquisition/realLine`` recorded for the Kansai Shinkansen
    /// through service, drawing 16-car N700S sets
    /// (``Map3DRealTrains/japanFormation(system:id:name:)``).
    public static let realLineID = "tokaidoshinkansen:THROUGH"

    /// Every through train stops at Shin-Osaka for two minutes.
    public static let shinOsakaDwellSeconds: Int64 = 120

    /// Running time between Shin-Kobe and Shin-Osaka (from `sanyoshinkansen.json`: 634 s + 60 s dwell-equivalent slack = 694 s; run = 634 s).
    static let shinKobeToShinOsakaSeconds: Int64 = 694

    /// Running time between Shin-Osaka and Kyoto (from `tokaidoshinkansen.json`: 734 s + 60 s = 794 s).
    static let shinOsakaToKyotoSeconds: Int64 = 794

    /// Number of through runs each way per day (hourly 06:15–23:15 eastbound, 06:20–23:20 westbound).
    public static let runsEachWay = 18

    /// Display name of the through service line.
    static func lineName(in language: DisplayLanguage) -> String {
        switch language {
        case .english: "Tokaido–Sanyo Shinkansen (Nozomi / Hikari)"
        case .traditionalChinese: "東海道・山陽新幹線（希望／光）"
        case .japanese: "東海道・山陽新幹線（のぞみ・ひかり）"
        }
    }

    /// Colour of the through service line (Shinkansen through deep royal blue).
    static let color = LineColor(rgb: 0x005BAC)

    /// Hourly Nozomi/Hikari through runs along `[新神戶(0), 新大阪(1), 京都(2)]`:
    /// 18 eastbound (06:15..23:15 from Shin-Kobe) and 18 westbound (06:20..23:20
    /// from Kyoto), each calling at Shin-Osaka for 2 minutes.
    static func makeRuns() -> [LineRun] {
        var runs: [LineRun] = []
        for hour in 6..<(6 + runsEachWay) {
            let tEast = Int64(hour) * 3_600 + 15 * 60
            let arrSOEast = tEast + shinKobeToShinOsakaSeconds
            let depSOEast = arrSOEast + shinOsakaDwellSeconds
            let arrKyoto = depSOEast + shinOsakaToKyotoSeconds
            runs.append(LineRun(from: 0, to: 2, times: [
                LineRunTime(arrival: tEast, departure: tEast),
                LineRunTime(arrival: arrSOEast, departure: depSOEast),
                LineRunTime(arrival: arrKyoto, departure: arrKyoto),
            ]))

            let tWest = Int64(hour) * 3_600 + 20 * 60
            let arrSOWest = tWest + shinOsakaToKyotoSeconds
            let depSOWest = arrSOWest + shinOsakaDwellSeconds
            let arrShinKobe = depSOWest + shinKobeToShinOsakaSeconds
            runs.append(LineRun(from: 2, to: 0, times: [
                LineRunTime(arrival: tWest, departure: tWest),
                LineRunTime(arrival: arrSOWest, departure: depSOWest),
                LineRunTime(arrival: arrShinKobe, departure: arrShinKobe),
            ]))
        }
        return runs.sorted { ($0.times[0].departure, $0.from, $0.to) < ($1.times[0].departure, $1.from, $1.to) }
    }

    /// The Sanyo Shinkansen line bought on Kansai's map, whose runs the
    /// through trains take over.
    static let sanyoRealLine = "sanyoshinkansen:SYK"

    /// Departures of the Sanyo Shinkansen runs the hourly through trains
    /// replace: from Shin-Kobe at `:15` (eastbound) and from Shin-Osaka at
    /// `:30` (westbound), 06:00 to 23:00.
    static let eastTakenDepartures = (6..<(6 + runsEachWay)).map { Int64($0) * 3_600 + 15 * 60 }
    static let westTakenDepartures = (6..<(6 + runsEachWay)).map { Int64($0) * 3_600 + 30 * 60 }

    /// Indices of the Sanyo Shinkansen (`sanyoshinkansen:SYK`) runs replaced by
    /// the hourly through trains (18 eastbound at `:15`, 18 westbound at `:30`).
    static func replacedSanyoRuns(of sanyoLine: ServiceLine, shinKobe: Int, shinOsaka: Int) -> [Int] {
        var taken: [Int] = []
        let eastTargets = Set(eastTakenDepartures)
        let westTargets = Set(westTakenDepartures)
        for (index, run) in sanyoLine.runs.enumerated() {
            guard run.way == nil, let first = run.times.first else { continue }
            if run.from == shinKobe, run.to == shinOsaka, eastTargets.contains(first.departure) {
                taken.append(index)
            } else if run.from == shinOsaka, run.to == shinKobe, westTargets.contains(first.departure) {
                taken.append(index)
            }
        }
        return taken.sorted()
    }

    /// Decision 1350: the Sanyo Shinkansen's runs that removing line `id`,
    /// the through service, gives back (what ``replacedSanyoRuns(of:shinKobe:shinOsaka:)``
    /// took when it was bought), or `nil` when `id` is not the through
    /// service or the Sanyo Shinkansen has them all.
    ///
    /// Worked out from the world alone, so a replay of the removal gives
    /// back the same: each run is one of the Sanyo Shinkansen's own the
    /// same way (the first of them, by departure), moved to the departure
    /// that was taken. Every run of the line in the map pack takes the
    /// same time each way and runs every day, so the run given back is the
    /// one bought. A departure it still has is not given again.
    static func runsGivenBack(removing id: LineID, in world: GameWorld) -> (line: LineID, runs: [LineRun])? {
        guard world.acquisitions.contains(where: { $0.line == id && $0.realLine == realLineID }),
              let sanyoID = world.acquisition(of: sanyoRealLine)?.line, sanyoID != id,
              let sanyo = world.line(id: sanyoID),
              let shinKobe = sanyo.stops.firstIndex(where: { world.station(id: $0)?.name == "新神戶" }),
              let shinOsaka = sanyo.stops.firstIndex(where: { world.station(id: $0)?.name == "新大阪" }),
              shinKobe != shinOsaka
        else { return nil }
        var given: [LineRun] = []
        for (from, to, departures) in [(shinKobe, shinOsaka, eastTakenDepartures), (shinOsaka, shinKobe, westTakenDepartures)] {
            let theWay = sanyo.runs.filter { $0.way == nil && $0.from == from && $0.to == to && !$0.times.isEmpty }
            guard let template = theWay.min(by: { $0.times[0].departure < $1.times[0].departure }) else { continue }
            let has = Set(theWay.map { $0.times[0].departure })
            for departure in departures where !has.contains(departure) {
                let shift = departure - template.times[0].departure
                given.append(LineRun(
                    from: from, to: to,
                    times: template.times.map { LineRunTime(arrival: $0.arrival + shift, departure: $0.departure + shift) },
                    days: template.days, way: nil, passes: template.passes, lane: template.lane
                ))
            }
        }
        return given.isEmpty ? nil : (sanyoID, given)
    }

    /// Plans the Shin-Kobe–Shin-Osaka–Kyoto through service when the Tokaido
    /// Shinkansen (`tokaidoshinkansen:TK`) joins `sanyoshinkansen:SYK` at
    /// Shin-Osaka (`joins.stop == 0`), placing 3 sixteen-car N700S sets (1 on a
    /// free Shin-Kobe platform or Shin-Osaka Sidings, 2 in Torikai Depot's
    /// spare sidings).
    static func plan(
        sanyoRealLine: String,
        torikaiSpareBerths: [RealLineAcquisition.PieceAt],
        language: DisplayLanguage,
        in world: GameWorld
    ) -> RealLineAcquisition.ThroughService? {
        guard let sanyoLineID = world.acquisition(of: sanyoRealLine)?.line,
              let sanyoLine = world.line(id: sanyoLineID),
              let shinKobeIdx = sanyoLine.stops.firstIndex(where: { world.station(id: $0)?.name == "新神戶" }),
              let shinOsakaIdx = sanyoLine.stops.firstIndex(where: { world.station(id: $0)?.name == "新大阪" }),
              shinKobeIdx != shinOsakaIdx,
              let shinKobeStation = world.station(id: sanyoLine.stops[shinKobeIdx]),
              let shinOsakaStation = world.station(id: sanyoLine.stops[shinOsakaIdx]),
              torikaiSpareBerths.count >= 2
        else { return nil }

        let beforeJoin = [sanyoLine.stops[shinKobeIdx], sanyoLine.stops[shinOsakaIdx]]
        let taken = replacedSanyoRuns(of: sanyoLine, shinKobe: shinKobeIdx, shinOsaka: shinOsakaIdx)
        guard taken.count < sanyoLine.runs.count else { return nil }

        let carLength = RealBranchLine.platformLength(cars: 16, of: .highSpeed, real: world.realCarLengths)
        let occupied = Set(world.trains.flatMap { train -> [TrackEdgeID] in
            guard case .onEdge(let traversal, _)? = train.position else { return [] }
            let reserved = train.reservation.compactMap { resource -> TrackEdgeID? in
                if case .span(let span) = resource { return span.edge }
                return nil
            }
            return [traversal.edge] + train.trailEdges + train.movement.remainingEdges + reserved
        })
        let sanyoTrack = Set(world.acquisition(of: sanyoRealLine)?.track ?? [])
        let freeShinKobe = world.network.platforms(of: sanyoLine.stops[shinKobeIdx])
            .filter { sanyoTrack.contains($0.edge) && !occupied.contains($0.edge) && $0.end - $0.start >= carLength }
            .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }

        let name = lineName(in: language)
        var starts: [RealLineAcquisition.Start] = []
        if let berth = freeShinKobe.last, let geometry = world.trackGeometry(of: berth.edge) {
            let direction = geometry.location(at: (berth.start + berth.end) / 2).direction
            let eastWay = WorldVector(shinOsakaStation.location) - WorldVector(shinKobeStation.location)
            let forward = Double(direction.dx) * eastWay.x + Double(direction.dy) * eastWay.y > 0
            var start = RealLineAcquisition.Start(
                name: RealWorldDemo.trainName(line: name, number: 1, in: language),
                at: RealLineAcquisition.PieceAt(piece: 0, distance: 0),
                forward: forward
            )
            start.onPlatform = berth
            starts.append(start)
        } else if torikaiSpareBerths.count >= 3 {
            starts.append(RealLineAcquisition.Start(
                name: RealWorldDemo.trainName(line: name, number: 1, in: language),
                at: torikaiSpareBerths[2],
                forward: true
            ))
        } else {
            return nil
        }

        for berth in torikaiSpareBerths.prefix(2) {
            starts.append(RealLineAcquisition.Start(
                name: RealWorldDemo.trainName(line: name, number: starts.count + 1, in: language),
                at: berth,
                forward: true
            ))
        }

        return RealLineAcquisition.ThroughService(
            realLine: realLineID,
            lineName: name,
            color: color,
            beforeJoin: beforeJoin,
            ownStops: [1],
            runs: makeRuns(),
            cars: 16,
            trainType: .highSpeed,
            trains: starts,
            depots: sanyoLine.depots.isEmpty ? nil : sanyoLine.depots,
            takesRuns: taken.isEmpty ? nil : taken
        )
    }

    /// Route preferences for `[新神戶(0), 新大阪(1), 京都(2)]`:
    /// - Eastbound into Shin-Osaka (`0 -> 1`): Tokaido-side platforms on the
    ///   double-throat NW track (`platformsAtJoinedEnd`), departing straight NE
    ///   toward Kyoto without crossing westbound trains.
    /// - Eastbound into Kyoto (`1 -> 2`): outer eastbound loop (`kyotoPlatforms[3]`)
    ///   with main eastbound (`kyotoPlatforms[1]`) as alternate so through sets
    ///   turning at Kyoto keep the through tracks clear for Maibara trains.
    /// - Westbound into Shin-Osaka (`2 -> 1`): Sanyo-side SE platforms
    ///   (`sanyoOwn`), continuing straight SW toward Shin-Kobe without crossing
    ///   eastbound trains, with Tokaido-side platforms as alternates.
    /// - Westbound into Shin-Kobe (`1 -> 0`): Sanyo's Shin-Kobe platforms.
    static func routePreferences(
        of throughStops: [StationID],
        joins: RealLineAcquisition.Joining,
        kyotoPlatforms: [TrackPlatform],
        in world: GameWorld
    ) throws(GameError) -> [LineRoutePreference] {
        guard throughStops.count == 3,
              let sanyoLineID = world.acquisition(of: joins.line)?.line,
              let sanyoLine = world.line(id: sanyoLineID)
        else { throw .invalidTrackGeometry }

        let shinKobe = throughStops[0], shinOsaka = throughStops[1]
        let tokaidoShinOsaka = RealLineLaying.platformsAtJoinedEnd(station: shinOsaka, line: sanyoLineID, in: world)
        guard let eastFirst = tokaidoShinOsaka.first else { throw .invalidTrackGeometry }

        let sanyoTrack = Set(world.acquisition(of: joins.line)?.track ?? [])
        let allShinOsaka = world.network.platforms(of: shinOsaka).filter { sanyoTrack.contains($0.edge) }
        let sanyoOwn = allShinOsaka.filter { !tokaidoShinOsaka.contains($0) }
        let westOrdered = (sanyoOwn + tokaidoShinOsaka)
        guard let westFirst = westOrdered.first else { throw .invalidTrackGeometry }

        let shinKobePlatforms = world.network.platforms(of: shinKobe)
            .filter { sanyoTrack.contains($0.edge) }
            .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }

        // Decision 1301: Sanyo (`SYK`) has only 2 stations and its westbound
        // `main` track lies on the inside of the Shin-Kobe–Shin-Osaka curve
        // (metres shorter than eastbound `second`, with 0 crossovers on both).
        // Give `0 -> 1` an explicit `keepingLeft: true` walk from the through
        // platform so both the primary platform and every alternate stay on
        // eastbound `second` (PlatformList decision 1066) instead of meeting
        // westbound Sanyo trains head-on on `main`.
        let eastWalk: [TrackTraversal] = {
            guard let sk = shinKobePlatforms.last else { return [] }
            let throughLen = RealBranchLine.platformLength(cars: 16, of: .highSpeed, real: world.realCarLengths)
            let start = TrackTraversal(edge: sk.edge, direction: .forward)
            guard let base = world.path(from: .onEdge(start, offset: sk.end), toStation: shinOsaka, length: throughLen) else { return [] }
            let full = [start] + base.traversals
            return ShinkansenThroughRuns.walk(to: eastFirst, from: full, in: world) ?? (full.last?.edge == eastFirst.edge ? full : [])
        }()

        var routes: [LineRoutePreference] = [
            LineRoutePreference(
                from: 0, to: 1, tracks: eastWalk, platform: eastFirst,
                alternates: Array(tokaidoShinOsaka.dropFirst().prefix(LineRoutePreference.maximumAlternates))
            ),
            LineRoutePreference(
                from: 2, to: 1, platform: westFirst,
                alternates: Array(westOrdered.dropFirst().prefix(LineRoutePreference.maximumAlternates))
            ),
        ]

        if kyotoPlatforms.count >= 4 {
            // Kyoto 4-track station: [main0(west), main1(east), loopRight(west), loopLeft(east)].
            // Prefer outer eastbound loop (3) then main eastbound (1), never
            // westbound loop (2), keeping main tracks free for Tokaido to Maibara.
            routes.append(LineRoutePreference(from: 1, to: 2, platform: kyotoPlatforms[3], alternates: [kyotoPlatforms[1]]))
        } else if let first = kyotoPlatforms.first {
            routes.append(LineRoutePreference(from: 1, to: 2, platform: first, alternates: Array(kyotoPlatforms.dropFirst().prefix(LineRoutePreference.maximumAlternates))))
        }

        if !shinKobePlatforms.isEmpty {
            // Reserve the dedicated 4th outer platform exclusively for through
            // sets so Sanyo's own spares on 0–2 never block westbound arrivals.
            if shinKobePlatforms.count >= 4 {
                routes.append(LineRoutePreference(from: 1, to: 0, platform: shinKobePlatforms[3], alternates: []))
            } else {
                let ordered = Array(shinKobePlatforms.reversed())
                routes.append(LineRoutePreference(from: 1, to: 0, platform: ordered[0], alternates: Array(ordered.dropFirst().prefix(LineRoutePreference.maximumAlternates))))
            }
        }

        _ = sanyoLine
        return routes
    }
}
