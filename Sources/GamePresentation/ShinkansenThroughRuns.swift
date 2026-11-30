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
        // Mizuho: every two hours 06:38..20:38 northbound (8), 08:04..22:04 southbound (8).
        // Leaving Kumamoto at 06:10, 06:38, 07:10 clears all three overnight sets
        // before the morning peak; southbound trains wait at Kokura's spare track
        // and arrive Kumamoto at :01 (9 min turn to :10), keeping Kumamoto's
        // platforms free for KS's :00/:15/:30/:45 peaks.
        for i in 0..<mizuhoEachWay {
            let northHour = 6 + i * 2
            let southHour = 8 + i * 2
            runs.append(mizuhoNorth(departKumamoto: Int64(northHour) * 3600 + 38 * 60))
            runs.append(mizuhoSouth(departKokura: Int64(southHour) * 3600 + 4 * 60))
        }
        return runs.sorted { ($0.times[0].departure, $0.from, $0.to) < ($1.times[0].departure, $1.from, $1.to) }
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

        // Three overnight sets at Kumamoto's free platforms (KS stables its
        // own sets in the Kumamoto depot, leaving all four platforms empty at
        // midnight), plus one at Kokura's spare platform track.
        let carLength = RealBranchLine.platformLength(cars: 8, of: .highSpeed, real: world.realCarLengths)
        let taken = Set(world.trains.compactMap { train -> TrackEdgeID? in
            if case .onEdge(let traversal, _)? = train.position { return traversal.edge }
            return nil
        })
        let kyushuTrack = Set(world.acquisition(of: kyushuRealLine)?.track ?? [])
        let kumamotoPlatforms = world.network.platforms(of: kumamoto)
            .filter { kyushuTrack.contains($0.edge) && !taken.contains($0.edge) && $0.end - $0.start >= carLength }
            .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }
        let spareKokura = kokuraPlatforms.dropFirst(kokuraUsedCount)
        guard kumamotoPlatforms.count >= 3, let kokuraBerth = spareKokura.first else { return nil }

        let name = lineName(in: language)
        var starts: [RealLineAcquisition.Start] = []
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
            trains: starts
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

        // Leaving Hakata north to Kokura: use `leavingWalk` so trains keep left
        // on the Sanyo Shinkansen's second track out of the join lead.
        if let leaving = RealLineLaying.leavingWalk(from: joins.at, off: joins.line, to: kokura, leg: (3, 4), in: world) {
            let others = kokuraPlatforms.filter { $0 != leaving.platform }
            routes.append(LineRoutePreference(
                from: 3, to: 4, tracks: leaving.tracks, platform: leaving.platform,
                alternates: Array(others.prefix(LineRoutePreference.maximumAlternates))
            ))
        } else if let first = kokuraPlatforms.first {
            routes.append(LineRoutePreference(
                from: 3, to: 4, platform: first,
                alternates: Array(kokuraPlatforms.dropFirst().prefix(LineRoutePreference.maximumAlternates))
            ))
        }

        // Helper: find the Kyushu Shinkansen's platform preference arriving at
        // `station` while travelling northbound (towards Hakata) or southbound
        // (towards Kumamoto).
        func kyushuPreference(arrivingAt station: StationID, northbound: Bool) -> (TrackPlatform, [TrackPlatform])? {
            guard let targetIdx = kyushuLine.stops.firstIndex(of: station) else { return nil }
            // In `kyushuLine.stops`, index 0 is Kumamoto and last is Hakata,
            // so northbound has `from < to` and southbound has `from > to`.
            if let match = kyushuLine.routePreferences.first(where: {
                $0.to == targetIdx && (($0.from < $0.to) == northbound)
            }) {
                return (match.platform, match.alternates)
            }
            return nil
        }

        let kyushuLegs: [(from: Int, to: Int, northbound: Bool)] = [
            (0, 1, true),  // Kumamoto -> Kurume
            (1, 2, true),  // Kurume -> Shin-Tosu
            (3, 2, false), // Hakata -> Shin-Tosu
            (2, 1, false), // Shin-Tosu -> Kurume
        ]
        for leg in kyushuLegs {
            if let pref = kyushuPreference(arrivingAt: throughStops[leg.to], northbound: leg.northbound) {
                routes.append(LineRoutePreference(from: leg.from, to: leg.to, platform: pref.0, alternates: pref.1))
            }
        }
        // Arriving at Kumamoto (`1->0` Sakura, `3->0` Mizuho): prefer the outer
        // two platforms first so KS keeps its primary platforms free.
        let kyushuTrack = Set(world.acquisition(of: joins.line)?.track ?? [])
        let kumamotoPlatforms = world.network.platforms(of: throughStops[0])
            .filter { kyushuTrack.contains($0.edge) }
            .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }
        if let preferred = kumamotoPlatforms.last {
            let alternates = Array(kumamotoPlatforms.dropLast().reversed().prefix(LineRoutePreference.maximumAlternates))
            routes.append(LineRoutePreference(from: 1, to: 0, platform: preferred, alternates: alternates))
            routes.append(LineRoutePreference(from: 3, to: 0, platform: preferred, alternates: alternates))
        } else if let pref = kyushuPreference(arrivingAt: throughStops[0], northbound: false) {
            routes.append(LineRoutePreference(from: 1, to: 0, platform: pref.0, alternates: pref.1))
            routes.append(LineRoutePreference(from: 3, to: 0, platform: pref.0, alternates: pref.1))
        }
        return routes
    }
}
