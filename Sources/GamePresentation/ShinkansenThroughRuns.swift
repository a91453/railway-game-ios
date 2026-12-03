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
        return runs.sorted { ($0.times[0].departure, $0.from, $0.to) < ($1.times[0].departure, $1.from, $1.to) }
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
        in world: GameWorld
    ) throws(GameError) -> [LineRoutePreference] {
        guard throughStops.count == 5,
              let kyushuLineID = world.acquisition(of: joins.line)?.line,
              let kyushuLine = world.line(id: kyushuLineID)
        else { throw .invalidTrackGeometry }

        let hakata = throughStops[3]
        let kokura = throughStops[4]
        let sanyoHakata = RealLineLaying.platformsAtJoinedEnd(station: hakata, line: kyushuLineID, in: world)
        guard !sanyoHakata.isEmpty else { throw .invalidTrackGeometry }

        // Sanyo-side platforms ordered west-to-east: [13, 14, 15, 16].
        func pick(_ indices: [Int]) -> (TrackPlatform, [TrackPlatform]) {
            let ordered = indices.compactMap { sanyoHakata.indices.contains($0) ? sanyoHakata[$0] : nil }
            let list = ordered.isEmpty ? sanyoHakata : ordered
            return (list[0], Array(list.dropFirst()))
        }
        let southHakata = pick([2, 3, 1, 0]) // 15, 16, 14, 13
        let northHakata = pick([1, 0, 2, 3]) // 14, 13, 15, 16

        var routes: [LineRoutePreference] = [
            LineRoutePreference(from: 4, to: 3, platform: southHakata.0, alternates: southHakata.1),
            LineRoutePreference(from: 2, to: 3, platform: northHakata.0, alternates: northHakata.1),
            LineRoutePreference(from: 0, to: 3, platform: northHakata.0, alternates: northHakata.1),
        ]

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
            let main = kokuraPlatforms[1], loop = kokuraPlatforms[3]
            if let leaving = RealLineLaying.leavingWalk(from: joins.at, off: joins.line, to: kokura, leg: (3, 4), in: world),
               let walk = walkToPlatform(loop, from: leaving.tracks) {
                routes.append(LineRoutePreference(from: 3, to: 4, tracks: walk, platform: loop, alternates: [main]))
            } else {
                routes.append(LineRoutePreference(from: 3, to: 4, platform: loop, alternates: [main]))
            }
        } else if let leaving = RealLineLaying.leavingWalk(from: joins.at, off: joins.line, to: kokura, leg: (3, 4), in: world) {
            let kokuraThrough = kokuraPlatforms.count >= 4
                ? (kokuraPlatforms.dropFirst(2).first(where: { $0 != leaving.platform }) ?? kokuraPlatforms[2])
                : leaving.platform
            if kokuraThrough != leaving.platform, let dedicatedWalk = walkToPlatform(kokuraThrough, from: leaving.tracks) {
                let nonPrimary = kokuraPlatforms.filter { $0 != kokuraThrough && $0 != leaving.platform }
                let alts = Array((nonPrimary.reversed() + [leaving.platform]).prefix(LineRoutePreference.maximumAlternates))
                routes.append(LineRoutePreference(from: 3, to: 4, tracks: dedicatedWalk, platform: kokuraThrough, alternates: alts))
            } else {
                let others = kokuraPlatforms.filter { $0 != leaving.platform }
                routes.append(LineRoutePreference(
                    from: 3, to: 4, tracks: leaving.tracks, platform: leaving.platform,
                    alternates: Array(others.reversed().prefix(LineRoutePreference.maximumAlternates))
                ))
            }
        } else if let last = kokuraPlatforms.last {
            routes.append(LineRoutePreference(
                from: 3, to: 4, platform: last,
                alternates: Array(kokuraPlatforms.dropLast().reversed().prefix(LineRoutePreference.maximumAlternates))
            ))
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
