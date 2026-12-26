import Foundation
import GameCore

// The real-world demo on the ground (ARCHITECTURE decision 132, the
// author's request of 2026-10-10: "rebuild the real-world Pingxi demo as it
// is with the new terrain, longer, and with more trains; it is a demo, to
// test on later"). Since decision 124's second step a new real-world game
// measures its track from the ground; the demo was left flat at 0 m. Now it
// reads the ground under its lines as the network tool does, lays its track
// at heights worked out from it (``TrackRise``), level at the stations,
// and lets the automatic structure make it embankment, cutting, viaduct,
// bridge or tunnel. It also reaches further along the real lines: the
// Yilan Line from Qidu through Badu to Mudan, the Western Trunk Line from
// Badu to Keelung, the Pingxi Line from Sandiaoling to Jingtong and the
// Shenao Line from Ruifang to Badouzi, with six trains on four lines.
//
// The Pingxi challenge (decision 90) keeps the flat demo it was measured
// on (``RealWorldDemo/makeFlat(in:railways:land:water:steep:)``).

extension RealWorldDemo {
    /// The demo's game, built on `railways` over the ground of `heights`
    /// (decision 132; without them, the flat demo,
    /// ``makeFlat(in:railways:land:water:steep:)``), with `land` the map's
    /// people (``LandImport``; without it,
    /// the towns of a new game), `water` its water (``WaterGrid``, decision
    /// 105) and `steep` its steep slopes (decision 115).
    ///
    /// Built like ``DemoWorld``: a new game at ``anchor`` and ordinary
    /// `GameWorld` commands that charge their usual costs. The game starts
    /// with what they cost on top of a new game's money, so what is left is
    /// a new game's: the track's price depends on the ground under it, so
    /// the layout is planned over the ground first and priced edge by edge
    /// (``GameWorld/trackEdgePrice(from:to:curve:profile:structure:mountain:)``).
    public static func make(
        in language: DisplayLanguage, railways: RealRailways, land: [LandCell]? = nil, water: [CellPosition] = [],
        steep: [CellPosition] = [], heights: HeightGrid? = nil
    ) -> GameWorld {
        // Without the heights the lines would cross each other at 0 m where
        // on the ground one passes over the other: the flat demo instead.
        guard let heights else {
            var flat = makeFlat(in: language, railways: railways, land: land, water: water, steep: steep)
            openSightsAndTransfers(in: &flat)
            return flat
        }
        let routes = GroundRoutes(railways: railways)
        func world(balance: Money, ground: [GroundBlock]) throws(GameError) -> GameWorld {
            var world = GameWorld.newGame(anchor: anchor, balance: balance, land: land, water: water, steep: steep)
            // Its stations keep the ridership it gives them, as the flat
            // demo's (Phase 6b): most of its riders come for the sights.
            world.setLandDemand(false)
            // Its demand is as it was measured, as the flat demo's
            // (decision 137).
            world.setDistanceDemand(false)
            world.setOutsideConnections(false)
            // Decision 169: nor do its dwells lengthen in a crowd.
            world.setDoorCrowding(false)
            world.setRollingStockEconomics(false)
            world.setFlexDispatch(false)
            // Decision 202: its routes are as they were measured.
            world.setKeepLeft(false)
            // Decision 207: its timetables are as they were measured.
            world.setRealisticOperation(false)
            // Decision 212: its traffic control takes whole legs as measured.
            world.setBlockSections(false)
            world.setCurveSpeedLimits(false)
            world.setRealCarLengths(false)
            // Decision 319: its demand keeps the hours it was measured by.
            world.setTidalDemand(false)
            // Decision 525: tourists come to its sights, and people change
            // from the real railways.
            openSightsAndTransfers(in: &world)
            // Decision 183: nor does the city ask it for anything.
            world.setCityRequests(seed: nil)
            try world.mapGround()
            if !ground.isEmpty { try world.setGround(ground) }
            return world
        }
        do throws(GameError) {
            var planned = try world(balance: GameWorld.startingBalance, ground: [])
            try planned.setGround(heights.ground(of: planned.missingGroundBlocks(under: routes.groundPoints), frame: routes.frame))
            let layout = GroundLayout(routes: routes, over: planned)
            let cost = try layout.cost(in: planned)
            var game = try world(balance: GameWorld.startingBalance + cost, ground: planned.ground.sortedBlocks)
            try layout.build(in: &game, language: language)
            return game
        } catch {
            preconditionFailure("The real-world demo no longer builds: \(error)")
        }
    }

    /// Opens the demo's tourism and real transfers (decision 525): the
    /// sights on its map (Jiufen, the Sky Lanterns of Pingxi, Houtong's
    /// cats among them) and the people who change at its stations from
    /// the real railways. The demo has no targets, so nothing measured
    /// moves; the Pingxi challenge, built on ``makeFlat(in:railways:land:water:steep:)``,
    /// keeps its one sight and no transfers.
    static func openSightsAndTransfers(in world: inout GameWorld) {
        world.setTourism(RealWorldFrame(world: world).map { AttractionCatalog.attractions(in: $0, bounds: world.bounds) })
        world.setRealTransfers(true)
    }

    // MARK: - The lines

    /// The ground layout's numbers: how far the main track runs on past its
    /// terminals, and where the Western Trunk Line leaves it west of Badu.
    static let runOn = 300.0 * metre
    static let baduJunction = 250.0 * metre
    /// Beside another track (a branch leaving the main track, the Shenao
    /// Line beside the Yilan Line, a passing loop) no edge is longer than
    /// this, and the Pingxi Line and the main track are beside each other
    /// this far past Sandiaoling's junction (decision 943: on the terrain
    /// model's smoother ground the heights ask for fewer nodes, and the
    /// longer edges they left swayed into each other there).
    static let besideLongestEdge = 100.0 * metre
    static let partingReach = 330.0 * metre
    /// The steepest grade the demo lays: the `Railway/` site's 25 in 1,000
    /// for the TRA's lines (`rail-3d/physical/level-profiles.json`'s
    /// `basis`), well under the game's 40 (``TrackProfile/maximumGrade``).
    static let rulingGrade = 0.025
    /// How far a passing loop stands off the main track: a metre more than
    /// on the flat demo, so the two keep the game's 4 m apart on a curve,
    /// each fitted within a metre of its line.
    static let groundLoopOffset = 6.0 * metre
    /// When the demo's lines run at a headway: TRA's day, 05:00 to
    /// midnight. A line with runs keeps to its runs' times.
    static let serviceHours = ServiceWindow.hours(open: 300, close: 1_440)
    /// How far above or below the ground a station may be laid.
    static let stationReach = 8.0 * metre

    /// Where everything goes in plan: the real lines' centre lines and
    /// stations, worked out before the ground is read.
    struct GroundRoutes {
        let frame: RealWorldFrame
        /// The main track: the Western Trunk Line from past Qidu to Badu,
        /// then the Yilan Line on to past Mudan.
        let main: WorldPath
        /// The Western Trunk Line from its junction west of Badu to Keelung.
        let trunk: WorldPath
        /// The Pingxi Line from the south end of Sandiaoling's loop.
        let pingxi: WorldPath
        /// The Shenao Line from the west end of Ruifang's loop.
        let shenao: WorldPath
        let mainStops: [Stop]
        let trunkStops: [Stop]
        let pingxiStops: [Stop]
        let shenaoStops: [Stop]
        /// The stations on the main track with a passing loop.
        let mainLoops: Set<String>
        let trunkLoops: Set<String>
        let pingxiLoops: Set<String>
        /// Where on the main track the Western Trunk Line leaves it.
        let trunkJunction: Double
        /// The Pingxi Line's real trains (decision 133), when the app has
        /// them.
        let pingxiRuns: RealLineRuns?
        /// Where the real lines are on bridges and in tunnels (decision
        /// 279), when the app has them.
        let structures: RealRailStructures?

        init(railways: RealRailways) {
            let frame = RealWorldFrame(anchor: RealWorldDemo.anchor, bounds: GameWorld.newGameBounds)
            func line(_ prefix: String) -> WorldPath {
                guard let line = railways.lines.first(where: { $0.name.hasPrefix(prefix) }) else {
                    preconditionFailure("The real railways have no \(prefix)")
                }
                return WorldPath(line.points.map { WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)) })
            }
            func stop(_ name: String) -> Stop {
                guard let station = railways.stations.first(where: { $0.id == "tra_sched|\(name)" }) else {
                    preconditionFailure("The real railways have no \(name)")
                }
                return Stop(station: station, point: WorldVector(frame.worldPosition(latitude: station.coordinate.latitude, longitude: station.coordinate.longitude)))
            }
            self.frame = frame
            pingxiRuns = railways.pingxiRuns
            structures = railways.structures
            // The site's Western Trunk Line runs from Keelung through Badu
            // to Qidu and south, its Yilan Line from Su'ao to Badu, its
            // Pingxi Line from Sandiaoling and its Shenao Line from Ruifang.
            let trunkLine = line("縱貫線北段"), yilan = line("宜蘭線"), pingxiLine = line("平溪線"), shenaoLine = line("深澳線")
            let qidu = stop("七堵"), badu = stop("八堵"), mudan = stop("牡丹")
            mainStops = [qidu, badu] + ["暖暖", "四腳亭", "瑞芳", "猴硐", "三貂嶺"].map(stop) + [mudan]
            trunkStops = [badu] + ["三坑", "基隆"].map(stop)
            pingxiStops = ["大華", "十分", "望古", "嶺腳", "平溪", "菁桐"].map(stop)
            shenaoStops = ["海科館", "八斗子"].map(stop)
            mainLoops = ["七堵", "四腳亭", "瑞芳", "猴硐", "三貂嶺", "牡丹"]
            trunkLoops = ["三坑"]
            pingxiLoops = ["十分"]

            // West of Badu the two lines are one; east of it the Yilan Line
            // runs some 25 m south of the trunk line before it turns away.
            // The main track leaves the trunk line 250 m west of Badu for
            // the Yilan Line's end at Badu, and the trunk line goes on from
            // there on its own track.
            let trunkBadu = trunkLine.project(badu.point)
            let parting = trunkLine.point(at: trunkBadu + baduJunction)
            let west = trunkLine.points(from: trunkBadu + baduJunction, to: trunkLine.project(qidu.point) + runOn).reversed()
            let east = yilan.points(from: yilan.project(mudan.point) - runOn, to: yilan.length).reversed()
            main = WorldPath(Array(west) + east).smoothed()
            trunkJunction = main.project(parting)
            trunk = WorldPath([main.point(at: trunkJunction)] + trunkLine.points(from: 0, to: trunkBadu + 150 * metre).reversed()).smoothed()

            // The Pingxi Line shares the Yilan Line's alignment south of
            // Sandiaoling and parts from it some 400 m on: it leaves the
            // main track at the south end of Sandiaoling's loop and joins
            // its own line 30 m off.
            let pingxiJunction = main.project(mainStops[6].point) + loopReach
            let parted = pingxiLine.project(main.point(at: pingxiJunction)) + 230 * metre
            pingxi = WorldPath([main.point(at: pingxiJunction)] + pingxiLine.points(from: parted, to: pingxiLine.length).dropFirst()).smoothed()

            // The Shenao Line leaves at the west end of Ruifang's loop,
            // heading west beside the Yilan Line before it turns north, as
            // on the flat demo.
            let shenaoJunction = main.project(mainStops[4].point) - loopReach
            let beside = shenaoLine.project(main.point(at: shenaoJunction))
            shenao = WorldPath([main.point(at: shenaoJunction)] + shenaoLine.points(from: beside + 120 * metre, to: shenaoLine.length).dropFirst()).smoothed()
        }

        /// Where along `path` the real line is on a bridge or in a tunnel
        /// (decision 279): none without the app's structures.
        func carried(along path: WorldPath) -> [TrackRise.Carried] {
            structures?.stretches(along: path, frame: frame, system: "tra_sched") ?? []
        }

        /// The points whose ground the demo reads: every 32 m along its
        /// lines, and 16 m round each, so curves a few metres off them and
        /// the passing loops stand on ground read.
        var groundPoints: [PlanPoint] {
            let step = 32 * metre, reach = 16 * metre
            return [main, trunk, pingxi, shenao].flatMap { path in
                (0...Int(path.length / step)).flatMap { index -> [PlanPoint] in
                    let point = path.point(at: Double(index) * step)
                    return [(-reach, -reach), (-reach, reach), (reach, -reach), (reach, reach)].map { dx, dy in
                        WorldVector(x: point.x + dx, y: point.y + dy).plan
                    }
                }
            }
        }
    }

    /// The tracks to build, in order, with their heights over the ground
    /// of a world that has read it.
    struct GroundLayout {
        /// A track and how it joins those built before it: at its start or
        /// end, the node of track `host` at a distance along that track.
        struct Piece {
            let plan: TrackPlan
            let start: (host: Int, at: Double)?
            let end: (host: Int, at: Double)?
        }

        /// A platform: the station, the piece it is on and where.
        struct Platform {
            let stop: Stop
            let piece: Int
            let zone: ClosedRange<Double>
        }

        /// A line, the stations it calls at, and where its trains start:
        /// each at a platform of its first call, facing the way it leaves;
        /// `platforms`, the piece whose platform it takes at a station with
        /// platforms on more than one track.
        struct Service {
            let names: (String, String)
            let stops: [String]
            let starts: [(piece: Int, zone: ClosedRange<Double>, forward: Bool)]
            var platforms: [String: Int] = [:]
            /// The runs of a real timetable it sends its trains out on
            /// (decision 133), or none for a headway.
            var runs: [LineRun] = []
        }

        let pieces: [Piece]
        let platforms: [Platform]
        let services: [Service]

        init(routes: GroundRoutes, over world: GameWorld) {
            let mapped = world.ground.isMapped
            func ground(_ point: WorldVector) -> Double {
                guard let height = world.groundHeight(at: point.plan) else {
                    preconditionFailure("The demo's ground is not read at \(point.plan)")
                }
                return Double(height)
            }
            func water(_ point: WorldVector) -> Bool {
                guard mapped else { return false }
                let plan = point.plan
                return world.terrain.isWater(row: Int(plan.y / Land.cellLength), column: Int(plan.x / Land.cellLength))
            }
            // A station is level, within a few metres of the ground where it
            // first stands; where it stands again (Badu, on two lines), at
            // the height it was laid at.
            var levels: [String: Double] = [:]
            func level(_ stop: Stop, on path: WorldPath, over range: ClosedRange<Double>) -> TrackRise.Level {
                if let level = levels[stop.station.id] { return TrackRise.Level(range, at: level) }
                let height = ground(path.point(at: path.project(stop.point)))
                return TrackRise.Level(range, from: height - stationReach, to: height + stationReach)
            }
            let structure: TrackStructure = .automatic
            var pieces: [Piece] = []
            var platforms: [Platform] = []
            var loopStarts: [String: (piece: Int, zone: ClosedRange<Double>)] = [:]
            var secondLoopStarts: [String: (piece: Int, zone: ClosedRange<Double>)] = [:]
            var starts: [String: [Int: ClosedRange<Double>]] = [:]

            /// Lays `path` with its stations `stops` and their loops
            /// (`loops`), joined at its start to `host` at `at` with its
            /// height there; `junctions` are the further distances where
            /// other tracks leave it, and `spans` the stretches level at a
            /// station other than its platform's or its loop's.
            func lay(
                _ path: WorldPath, stops: [Stop], loops: Set<String>, secondLoops: Set<String> = [], junctions: [Double] = [],
                from host: (host: Int, at: Double)? = nil, looseUntil: Double = 0, close: [ClosedRange<Double>] = [],
                spans: [String: ClosedRange<Double>] = [:]
            ) -> Int {
                let zones = stops.map { platformZone(on: path, at: $0.point) }
                var forced = [0, path.length] + junctions
                var flat: [TrackRise.Level] = []
                var stations: [(Stop, ClosedRange<Double>)] = []
                var loopEnds: [(Stop, Double, Double)] = []
                for (stop, zone) in zip(stops, zones) {
                    let span: ClosedRange<Double>
                    if loops.contains(stop.station.name(in: .traditionalChinese)) {
                        let at = path.project(stop.point)
                        loopEnds.append((stop, at - loopReach, at + loopReach))
                        span = (at - loopReach)...(at + loopReach)
                    } else {
                        span = spans[stop.station.id] ?? (zone.lowerBound - platformMargin)...(zone.upperBound + platformMargin)
                    }
                    forced += [span.lowerBound, span.upperBound]
                    flat.append(level(stop, on: path, over: span))
                    stations.append((stop, span))
                }
                var startNode: (point: PlanPoint, direction: WorldVector)?
                if let host {
                    let hostPlan = pieces[host.host].plan
                    guard let node = hostPlan.node(at: host.at), let index = hostPlan.distances.firstIndex(where: { abs($0 - host.at) < 1 }) else {
                        preconditionFailure("A junction is not a node")
                    }
                    // Leaves the host along it, whichever way the path goes.
                    let ahead = path.point(at: min(path.length, 50 * metre)) - WorldVector(node.point)
                    startNode = (node.point, ahead.dot(node.direction) >= 0 ? node.direction : node.direction.reversed)
                    flat.append(TrackRise.Level(0...0, at: Double(hostPlan.heights[index])))
                }
                let carried = routes.carried(along: path)
                guard let rise = TrackRise(path: path, ground: ground, water: water, levels: flat, carried: carried) else {
                    preconditionFailure("No grade reaches along a demo track \(Int(path.length / metre)) m long")
                }
                // Decision 950: the real line's short bridges, as a bought
                // line's are laid.
                let shortBridges = RealLineAcquisition.shortBridges(carried, length: path.length, forced: forced, keepOut: zones, rise: rise)
                forced += shortBridges.flatMap { [$0.lowerBound, $0.upperBound] }
                for (stop, span) in stations where levels[stop.station.id] == nil {
                    levels[stop.station.id] = Double(rise.node(at: span.lowerBound))
                }
                // Closely through the loops, so the two tracks keep apart.
                let loopSpans = loopEnds.map { $0.1...$0.2 }
                var plan = TrackPlan(
                    path, forced: forced, avoiding: zones, looseUntil: looseUntil, close: close + loopSpans, start: startNode, rise: rise,
                    structure: structure, closeLongestEdge: besideLongestEdge
                )
                plan.shortBridges = shortBridges
                pieces.append(Piece(plan: plan, start: host, end: nil))
                let index = pieces.count - 1
                for (stop, zone) in zip(stops, zones) {
                    platforms.append(Platform(stop: stop, piece: index, zone: zone))
                    starts[stop.station.id, default: [:]][index] = zone
                }
                // Each loop leaves the track at one node and joins it again
                // at the next, standing off it, level, in the middle.
                // A station in `secondLoops` has a loop on the other side too.
                let sides = loopEnds.map { ($0.0, $0.1, $0.2, groundLoopOffset) }
                    + loopEnds.filter { secondLoops.contains($0.0.station.name(in: .traditionalChinese)) }.map { ($0.0, $0.1, $0.2, -groundLoopOffset) }
                for (stop, a, b, offset) in sides {
                    let loop = path.offset(from: a, to: b, by: offset, ramp: loopRamp)
                    guard let loopRise = TrackRise(path: loop, ground: ground, water: water, levels: [TrackRise.Level(0...loop.length, at: Double(rise.node(at: a)))]) else {
                        preconditionFailure("No grade reaches along a demo loop")
                    }
                    guard let start = plan.node(at: a), let end = plan.node(at: b) else { preconditionFailure("A loop's ends are not nodes") }
                    let zone = middlePlatform(of: loop)
                    pieces.append(Piece(
                        plan: TrackPlan(
                            loop, forced: [0, loop.length], avoiding: [zone], close: [0...loop.length], start: start, end: end, rise: loopRise,
                            structure: structure
                        ),
                        start: (index, a), end: (index, b)
                    ))
                    platforms.append(Platform(stop: stop, piece: pieces.count - 1, zone: zone))
                    if offset > 0 {
                        loopStarts[stop.station.id] = (pieces.count - 1, zone)
                    } else {
                        secondLoopStarts[stop.station.id] = (pieces.count - 1, zone)
                    }
                }
                return index
            }

            let main = routes.main
            let badu = routes.mainStops[1]
            let mainZone = platformZone(on: main, at: badu.point)
            let sandiaoling = main.project(routes.mainStops[6].point) + loopReach
            let ruifang = main.project(routes.mainStops[4].point) - loopReach
            // Badu is level from the trunk line's junction to the end of its
            // platforms, so the two lines run through it side by side.
            let mainIndex = lay(
                // Decision 133: with the real Pingxi trains, Ruifang has a
                // second loop, where they wait between runs, so the main track
                // and the first loop stay the Yilan Line's.
                main, stops: routes.mainStops, loops: routes.mainLoops, secondLoops: routes.pingxiRuns == nil ? [] : ["瑞芳"],
                junctions: [routes.trunkJunction, sandiaoling, ruifang],
                close: [(ruifang - besideReach)...ruifang, sandiaoling...(sandiaoling + partingReach)], spans: [badu.station.id: routes.trunkJunction...(mainZone.upperBound + platformMargin)]
            )
            let trunkZone = platformZone(on: routes.trunk, at: badu.point)
            let trunk = lay(
                routes.trunk, stops: routes.trunkStops, loops: routes.trunkLoops, from: (mainIndex, routes.trunkJunction), looseUntil: 120 * metre,
                spans: [badu.station.id: 0...(trunkZone.upperBound + platformMargin)]
            )
            let pingxi = lay(
                routes.pingxi, stops: routes.pingxiStops, loops: routes.pingxiLoops, from: (mainIndex, sandiaoling), looseUntil: 260 * metre,
                close: [0...partingReach]
            )
            let shenao = lay(
                routes.shenao, stops: routes.shenaoStops, loops: [], from: (mainIndex, ruifang), looseUntil: 300 * metre, close: [0...besideReach]
            )

            let ids = (main: routes.mainStops.map(\.station.id), trunk: routes.trunkStops.map(\.station.id))
            func loop(_ id: String) -> (piece: Int, zone: ClosedRange<Double>, forward: Bool) {
                guard let start = loopStarts[id] else { preconditionFailure("\(id) has no loop") }
                return (start.piece, start.zone, true)
            }
            func on(_ piece: Int, _ id: String, forward: Bool) -> (piece: Int, zone: ClosedRange<Double>, forward: Bool) {
                guard let zone = starts[id]?[piece] else { preconditionFailure("\(id) has no platform there") }
                return (piece, zone, forward)
            }
            let (qidu, ruifangID, mudan) = (ids.main[0], ids.main[4], ids.main[7])
            var mudanLoop = loop(mudan)
            mudanLoop.forward = false
            var lines: [Service]
            // With the real Pingxi trains waiting at Ruifang, two Yilan Line
            // trains meeting there leave them no track: one runs then.
            let yilanStarts = routes.pingxiRuns == nil ? [on(mainIndex, mudan, forward: false), mudanLoop] : [on(mainIndex, mudan, forward: false)]
            let yilan = Service(names: ("Yilan Line", "宜蘭線"), stops: ids.main.reversed(), starts: yilanStarts)
            if let real = routes.pingxiRuns {
                // Decision 133: TRA's own trains, Badouzi and Ruifang to
                // Jingtong, one line through Ruifang, each trainset where
                // it stands at midnight, on a passing loop where there is
                // one so the main track stays free.
                let everyStop = routes.mainStops + routes.pingxiStops + routes.shenaoStops
                func id(_ name: String) -> String {
                    guard let stop = everyStop.first(where: { $0.station.name(in: .traditionalChinese) == name }) else {
                        preconditionFailure("The demo has no station \(name)")
                    }
                    return stop.station.id
                }
                let overnight = real.overnight.sorted { $0.key < $1.key }.flatMap { name, count in
                    Array(repeating: (secondLoopStarts[id(name)] ?? loopStarts[id(name)]).map { (piece: $0.piece, zone: $0.zone, forward: true) }
                        ?? on(starts[id(name)]?.keys.contains(pingxi) == true ? pingxi : shenao, id(name), forward: true), count: count)
                }
                let runs = real.runs.map { run in
                    LineRun(
                        from: real.stops.firstIndex(of: run.calls[0].station)!, to: real.stops.firstIndex(of: run.calls[run.calls.count - 1].station)!,
                        times: run.calls.map { LineRunTime(arrival: $0.arrival, departure: $0.departure) },
                        days: run.days.reduce(0) { $0 | 1 << $1 }
                    )
                }
                var pingxiLine = Service(names: ("Pingxi Line", "平溪線"), stops: real.stops.map(id), starts: overnight, runs: runs)
                if let second = secondLoopStarts[ruifangID] { pingxiLine.platforms = [ruifangID: second.piece] }
                lines = [pingxiLine, yilan]
            } else {
                lines = [
                    Service(
                        names: ("Pingxi Line", "平溪線"), stops: Array(ids.main[4...6]) + routes.pingxiStops.map(\.station.id),
                        starts: [on(mainIndex, ruifangID, forward: true), loop(ruifangID)]
                    ),
                    yilan,
                    Service(
                        names: ("Shenao Line", "深澳線"), stops: routes.shenaoStops.reversed().map(\.station.id) + [ruifangID],
                        starts: [on(shenao, routes.shenaoStops[1].station.id, forward: false)]
                    ),
                ]
            }
            lines += [
                // At Badu the trunk line's trains take their own track's
                // platform, which goes on to Keelung.
                Service(
                    names: ("Western Trunk Line", "縱貫線"), stops: [qidu] + ids.trunk, starts: [on(mainIndex, qidu, forward: true)],
                    platforms: [ids.trunk[0]: trunk]
                ),
            ]
            services = lines
            self.pieces = pieces
            self.platforms = platforms
        }

        /// What building it costs in `world`: each edge as the ground there
        /// prices it, a station each and the trains with their cars.
        func cost(in world: GameWorld) throws(GameError) -> Money {
            let costs = world.economy.costs
            var total = Int64(Set(platforms.map(\.stop.station.id)).count) * costs.station.amount
            total += Int64(services.map(\.starts.count).reduce(0, +)) * (costs.train.amount + Int64(cars - 1) * costs.car.amount)
            for piece in pieces {
                let plan = piece.plan
                let structures = plan.edgeStructures(in: world)
                for (index, curve) in plan.curves.enumerated() {
                    func at(_ index: Int) -> WorldCoordinate {
                        WorldCoordinate(x: plan.nodes[index].point.x, y: plan.nodes[index].point.y, z: plan.heights[index])
                    }
                    total += try world.trackEdgePrice(from: at(index), to: at(index + 1), curve: curve, structure: structures?[index] ?? plan.structure).amount
                }
            }
            return Money(total)
        }

        func build(in world: inout GameWorld, language: DisplayLanguage) throws(GameError) {
            var tracks: [Track] = []
            for piece in pieces {
                func node(_ end: (host: Int, at: Double)?) -> TrackNodeID? {
                    guard let end else { return nil }
                    guard let node = tracks[end.host].node(at: end.at) else { preconditionFailure("A junction is not built") }
                    return node
                }
                tracks.append(try piece.plan.build(in: &world, start: node(piece.start), end: node(piece.end), together: piece.end != nil))
            }

            // The stations, each at its first platform.
            var ids: [String: StationID] = [:]
            for platform in platforms {
                let track = tracks[platform.piece]
                let id: StationID
                if let built = ids[platform.stop.station.id] {
                    id = built
                } else {
                    let middle = track.plan.path.point(at: (platform.zone.lowerBound + platform.zone.upperBound) / 2)
                    id = try world.buildStation(named: platform.stop.station.name(in: language), at: middle.plan).id
                    ids[platform.stop.station.id] = id
                }
                let (edge, offset) = track.edge(at: platform.zone.lowerBound, in: world)
                try world.addTrackPlatform(id, on: edge, from: offset, to: offset + platformLength)
            }
            func id(_ station: String) -> StationID {
                guard let id = ids[station] else { preconditionFailure("\(station) was not built") }
                return id
            }
            // Every station has ridership: the game's numbers, not real ones.
            var seen: Set<String> = []
            for platform in platforms where seen.insert(platform.stop.station.id).inserted {
                if let (kind, trips) = ridershipByName[platform.stop.station.name(in: .traditionalChinese)] {
                    try world.setStationDemand(id(platform.stop.station.id), to: StationDemand(kind: kind, dailyTrips: trips))
                }
            }

            for service in services {
                let name = language.text(service.names.0, service.names.1)
                let line = try world.createLine(named: name, stops: service.stops.map(id)).id
                // Each leg into a station that names its platform's track.
                var preferences: [LineRoutePreference] = []
                for (to, station) in service.stops.enumerated() {
                    guard let piece = service.platforms[station],
                          let platform = world.trackPlatforms(of: id(station)).first(where: { tracks[piece].edges.contains($0.edge) })
                    else { continue }
                    for from in [to - 1, to + 1] where service.stops.indices.contains(from) {
                        preferences.append(LineRoutePreference(from: from, to: to, platform: platform))
                    }
                }
                if !preferences.isEmpty { try world.setLineRoutePreferences(line, to: preferences) }
                if !service.runs.isEmpty { try world.setLineRuns(line, to: service.runs) }
                let count = service.starts.count
                // TRA's day, 05:00 to midnight: the trains rest at night.
                try world.setLineServiceWindow(line, to: serviceHours)
                try world.setLineTrainsInService(line, to: TrainsInService(peak: count, offPeak: count, low: count))
                for (number, start) in service.starts.enumerated() {
                    let train = try world.purchaseTrain(named: trainName(line: name, number: number + 1, in: language)).id
                    try world.setTrainCars(train, to: cars)
                    let track = tracks[start.piece]
                    let (edge, at) = track.edge(at: start.zone.lowerBound, in: world)
                    let length = world.network.edge(edge)?.length ?? 0
                    let offset = start.forward ? at + platformLength : length - at
                    try world.placeTrain(
                        train, at: .onEdge(TrackTraversal(edge: edge, direction: start.forward ? .forward : .backward), offset: offset)
                    )
                    try world.setTrainContinuation(train, along: [], stoppingAt: offset)
                    try world.setTrainMovementRate(train, to: 512)
                    try world.assignTrain(train, to: line)
                }
            }
        }
    }
}

// MARK: - The track's heights

/// Decision 2254: how high the tracks of Taiwan High Speed Rail's stations on
/// viaducts really stand, metres over the ground at the station. The line's
/// viaduct is ``TrackRise/carriedHeight`` (10 m) up between them, where the
/// ground asks for no more, and the site's track 8 m, so a high station's hall
/// had no room for its lower floors and its roof stood too low over the trains.
///
/// The underground stations (Nangang, Taipei, Banqiao, Taoyuan) and Zuoying, on
/// the ground, are not here: their tracks stand where they did.
enum HighSpeedStationHeights {
    struct Station: Hashable, Sendable {
        let name: String
        let latitude: Double
        let longitude: Double
        /// The track's level over the ground at the station, metres: the
        /// rails are drawn ``Map3DScene``'s 0.85 m over it.
        let track: Double
    }

    static let system = "thsr_sched"

    /// From north to south, as `thsr_track.json` places them. Where each
    /// height is from: `docs/decisions/2254.md`.
    static let stations = [
        Station(name: "新竹", latitude: 24.808441, longitude: 121.04026, track: 9.95),
        Station(name: "苗栗", latitude: 24.605448, longitude: 120.825272, track: 11.55),
        Station(name: "台中", latitude: 24.112484, longitude: 120.615967, track: 17.55),
        Station(name: "彰化", latitude: 23.874327, longitude: 120.574608, track: 12.15),
        Station(name: "雲林", latitude: 23.736231, longitude: 120.416512, track: 11.15),
        Station(name: "嘉義", latitude: 23.459507, longitude: 120.323257, track: 12.15),
        Station(name: "台南", latitude: 22.925077, longitude: 120.286201, track: 11.65),
    ]

    /// How far either way of its middle a station's tracks are level, metres:
    /// a 12-car train's platform (some 410 m) with room to spare, as the site
    /// places some stations 100 m along from their platforms' middle.
    static let level = 320.0
    /// How far beyond the level the line the company has not bought climbs to
    /// it, metres: at most 1.2 % for the highest (Taichung, 9.55 m over the
    /// site's track), with vertical curves of some 25 km, as a high-speed line's.
    static let climb = 1_200.0
    /// How far from a station's middle a line may pass and still be its own,
    /// metres.
    static let reach = 60.0

    /// How much of a station's height the line has `distance` metres from its
    /// middle: all of it along the platforms, none past ``climb``, eased at
    /// both ends.
    static func share(at distance: Double) -> Double {
        let run = min(1, max(0, (abs(distance) - level) / climb))
        return 1 - run * run * (3 - 2 * run)
    }

    /// The height, metres over the ground, of the line's track `height` up
    /// where the stations `distances` away stand `track` up: never lower.
    static func raised(_ height: Double, near stations: [(distance: Double, track: Double)]) -> Double {
        stations.reduce(height) { max($0, height + (($1.track - height) * share(at: $1.distance))) }
    }

    /// The stations' middles on `frame`'s map; none for another system.
    static func placed(in frame: RealWorldFrame, system: String) -> [(place: WorldVector, track: Double)] {
        guard system == Self.system else { return [] }
        return stations.map { (WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)), $0.track) }
    }

    /// The stands of `path`, `system`'s line on `frame`'s map: the stations
    /// it passes within ``reach`` of (and `beside`, world units, more).
    static func stands(along path: WorldPath, frame: RealWorldFrame, system: String, beside: Double = 0) -> [TrackRise.Carried.Stand] {
        placed(in: frame, system: system).compactMap { station in
            let nearest = path.nearest(station.place)
            guard nearest.away <= reach * RealWorldDemo.metre + beside else { return nil }
            let half = level * RealWorldDemo.metre
            return TrackRise.Carried.Stand(range: nearest.along - half...nearest.along + half, at: nearest.along, height: station.track * RealWorldDemo.metre)
        }
    }
}

/// The height of track along a path (decision 132): as near the ground as
/// it can be, smoothed over 160 m either way, but never steeper than
/// ``RealWorldDemo/rulingGrade``, level along each of its `levels` within
/// the heights it allows, at least 5 m over water (a bridge) or, where no
/// grade reaches that, at least 12 m under it (a tunnel), and at most 56 m
/// over the ground (the game's viaducts stand up to 64 m). Where the ground
/// rises or falls faster than that, the track goes into a cutting or a
/// tunnel, or out on an embankment, a viaduct or a bridge: the automatic
/// structure decides.
///
/// Worked out every 8 m and at the ends of each level stretch, as the
/// closest such line to the smoothed ground: the heights each sample's
/// constraints leave reachable from the others at the ruling grade (a
/// pass each way), then from the start the nearest of them to the smoothed
/// ground.
struct TrackRise {
    /// A stretch of the path that is level, somewhere from `low` to `high`.
    struct Level: Hashable {
        let range: ClosedRange<Double>
        let low: Double
        let high: Double
        /// Decision 678: a station down in its line's real tunnel may
        /// stand further down than it asks (``TrackRise/slack``), never
        /// further up, out of the tunnel.
        var staysUnder = false
        /// Decision 1272: a level the stations' slack does not widen
        /// either way (a guideway's clearance over a track it crosses).
        var firm = false

        /// Level at exactly `height`.
        init(_ range: ClosedRange<Double>, at height: Double) {
            self.init(range, from: height, to: height)
        }

        init(_ range: ClosedRange<Double>, from low: Double, to high: Double) {
            self.range = range
            self.low = low
            self.high = high
        }
    }

    static let spacing = 8.0 * RealWorldDemo.metre
    static let smoothing = 160.0 * RealWorldDemo.metre
    /// HIGH-SPEED-PROFILE (decision 1045): how far either way a
    /// high-speed line's track is smoothed (``smoothing``'s three times):
    /// a Shinkansen's or the High Speed Rail's long, even grades, not the
    /// ground's every rise. Under ``Map3DRealTrains/windowContext``, so a
    /// window's track meets the next one's.
    static let highSpeedSmoothing = 480.0 * RealWorldDemo.metre
    /// Decision 1045: how far either way the ground's envelopes reach
    /// (``envelope(_:at:within:by:)``, then ``average(_:at:within:)`` as
    /// far again): a viaduct over the highest of the ground within it, a
    /// tunnel under the lowest, so a deck does not follow each 64 m cell
    /// of the ground.
    static let highSpeedEnvelope = 192.0 * RealWorldDemo.metre
    /// Decision 1045: how far either way each pass evens a high-speed
    /// line's heights (``solve``), and how many passes: some 400 m of
    /// vertical curve where the grade changes, as a Shinkansen's long
    /// ones, rather than a kink at a node.
    static let highSpeedEvening = 240.0 * RealWorldDemo.metre
    static let eveningPasses = 6
    static let waterClearance = 5.0 * RealWorldDemo.metre
    static let underWater = 12.0 * RealWorldDemo.metre
    static let highest = 56.0 * RealWorldDemo.metre
    /// How much further from the ground than they ask the stations may
    /// stand, tried in turn.
    static let slack = [0.0, 4, 8, 12].map { $0 * RealWorldDemo.metre }
    /// How far a node may stand from the ground: the game's 64 m, less a
    /// margin.
    static let nodeReach = 60.0 * RealWorldDemo.metre
    /// SHINKANSEN-SALE (decision 975): how far an edge may rise from end
    /// to end: GameCore's 2^13 units, 128 m (``TrackGeometry``'s limit of
    /// a sloping edge). A longer climb is cut, in a deep tunnel too.
    static let greatestEdgeRise = Int64(1) << 13
    /// How far under the ground a node may stand where
    /// ``greatestEdgeRise`` asks for one in a deep tunnel: the game's
    /// 1,024 m (decision 513), less a margin.
    static let deepNodeReach = 1_000.0 * RealWorldDemo.metre
    /// How far an edge's straight grade may stray from the line, unless
    /// the track asks otherwise (``fits(from:to:within:)``).
    static let fit = 1.0 * RealWorldDemo.metre

    let distances: [Double]
    let heights: [Double]
    let ground: [Double]
    /// Each level stretch and the height it is laid at.
    let levels: [(range: ClosedRange<Double>, height: Double)]

    /// A stretch of the path the real line carries on a bridge or a
    /// viaduct, or in a tunnel (decision 279,
    /// ``RealRailStructures/stretches(along:frame:)``).
    struct Carried: Hashable {
        let range: ClosedRange<Double>
        let kind: RealRailStructures.Kind
        /// How long the real structure is, in world units: more than
        /// `range` where the path ends on it or in it (decision 513).
        let length: Double
        /// Decision 2162: the height its track is laid at, level from end to
        /// end, in world units over the map's datum, where a landmark carries
        /// it (``Map3DLandmarkRailDeck``); `nil` for every other structure.
        let rail: Double?
        /// Decision 2254: the high-speed stations it carries whose tracks
        /// stand at the real one's height.
        let stands: [Stand]

        /// Decision 2254: a station on the structure
        /// (``HighSpeedStationHeights``): `range` of the path held level,
        /// `height` world units over the ground `at` its middle.
        struct Stand: Hashable {
            let range: ClosedRange<Double>
            let at: Double
            let height: Double
        }

        init(range: ClosedRange<Double>, kind: RealRailStructures.Kind, length: Double? = nil, rail: Double? = nil, stands: [Stand] = []) {
            self.range = range
            self.kind = kind
            self.rail = rail
            self.stands = stands
            self.length = max(length ?? 0, range.upperBound - range.lowerBound)
        }

        /// Whether it bounds the track: at least ``shortestCarried`` long,
        /// the real structure, not only the part along the path.
        var isLong: Bool { length >= TrackRise.shortestCarried }
    }

    /// Decision 279: how the real line's structures bound the track. On a
    /// bridge or viaduct at least ``carriedHeight`` over the ground (the
    /// game's viaducts are over 8 m, ``TrackSectionRules/highestFill``), in
    /// a tunnel at least ``carriedDepth`` under it (its tunnels are under
    /// 11 m, ``TrackSectionRules/deepestCutting``), each but its last
    /// ``carriedInset`` at either end, where it meets the ground; and
    /// elsewhere within ``surfaceBand`` of the ground, on it, on an
    /// embankment or in a cutting, but beyond ``carriedApproach`` of a
    /// structure, where the track climbs or falls to it. A structure
    /// shorter than ``shortestCarried`` (a culvert, a stream's bridge, a
    /// short tunnel under a spur) bounds nothing, and nor does the ground
    /// within ``carriedInset`` of it: what the game's ground and water make
    /// of it there stands.
    ///
    /// The bounds are kept in pieces at most ``boundPiece`` long. Where no
    /// line within the grade keeps to them all (the ground the game reads
    /// is coarser than the real line's: a bridge over a narrow valley
    /// stands on the valley's sides), the pieces whose bounds clash are let
    /// go, one clash at a time, before the water's are put in tunnels: of a
    /// clash between a structure and the ground beside it, the ground's
    /// first (a low bridge's approach climbs off the ground to it).
    static let carriedHeight = 10.0 * RealWorldDemo.metre
    static let carriedDepth = 13.0 * RealWorldDemo.metre
    static let carriedInset = 64.0 * RealWorldDemo.metre
    static let carriedApproach = 64.0 * RealWorldDemo.metre
    static let shortestCarried = 160.0 * RealWorldDemo.metre
    static let surfaceBand = (low: -10.5 * RealWorldDemo.metre, high: 7.5 * RealWorldDemo.metre)
    static let boundPiece = 256.0 * RealWorldDemo.metre

    /// A piece of the bounds of the real line's structures (decision 279):
    /// over `indices`, the samples at least `low` and at most `high` from
    /// the ground.
    struct Bound: Hashable {
        let indices: ClosedRange<Int>
        let low: Double
        let high: Double
        /// Decision 2162: the height it holds the track at instead, over the
        /// map's datum (``Carried/rail``).
        var rail: Double?
        /// Decision 2254: how high it holds the track at least at each of
        /// `indices` instead, over the map's datum: the vertical curve down
        /// from a high-speed station's level (``shoulders(of:along:on:at:over:)``).
        var shoulder: [Double]?

        /// Whether it keeps the track within ``surfaceBand`` of the
        /// ground, not on or in a structure.
        var isOnGround: Bool {
            low == TrackRise.surfaceBand.low && high == TrackRise.surfaceBand.high
        }
    }

    /// `nil` where no line within the grade keeps to `levels` (a traced
    /// stretch's ends on track, decision 213); the demo's always have one.
    ///
    /// With `carried`, the real line's structures (decision 279), the track
    /// keeps to them as ``carriedHeight`` says, as far as a line within the
    /// grade can.
    ///
    /// With `sunk` (decision 678), a run of water wholly over one of the
    /// real line's long tunnels is passed under from the first, not
    /// bridged until no grade reaches the bridge: the real line is under
    /// that river.
    ///
    /// With `smooth` (decision 1045), smoothed further, with the
    /// structures' bounds from the ground's envelopes (a high-speed
    /// line's). With `taut`, planned above the sea rather than above the
    /// ground: the stations where the target puts them and the taut line
    /// within the bounds between them (``taut(_:at:low:high:)``), its
    /// bends rounded. A stretch drawn a window at a time
    /// (``Map3DRealTrains``) is not taut, as each window's would be pulled
    /// between its own ends. The stretches `held` (a depot's turnouts)
    /// stay, taut, where the target puts them, as the stations do.
    ///
    /// TRACK-GRADE-CAP (decision 1045, later): along each stretch of
    /// `gentler`, the grade times its share, at most 1: where an edge laid
    /// along the path is shorter than the path between its nodes (a second
    /// track on the inside of a bend, a cubic across a drawing's corners),
    /// so that the edge itself climbs no steeper than `grade`.
    init?(
        path: WorldPath, ground: (WorldVector) -> Double, water: (WorldVector) -> Bool, levels: [Level], grade: Double = RealWorldDemo.rulingGrade,
        carried: [Carried] = [], slack: [Double] = TrackRise.slack, sunk: Bool = false, smooth: Bool = false, taut: Bool = false,
        held: [ClosedRange<Double>] = [], gentler: [(range: ClosedRange<Double>, share: Double)] = []
    ) {
        let distances = Self.samples(along: path, levels: levels)
        let points = distances.map { path.point(at: $0) }
        self.init(Asked(
            distances: distances, ground: points.map(ground), wet: points.map(water), levels: levels, grade: grade, carried: carried, slack: slack,
            sunk: sunk, smooth: smooth, taut: taut, held: held, gentler: gentler.map { Asked.Gentler(range: $0.range, share: $0.share) }
        ))
    }

    /// Decision 1919: all that the heights are worked out from, the ground
    /// and the water already read at each sample: the same of these is the
    /// same track, so a line tried many ways works it out once
    /// (``RealLineLayingWork/rise(_:)``).
    struct Asked: Hashable {
        /// A stretch of the path the track climbs less along.
        struct Gentler: Hashable {
            let range: ClosedRange<Double>
            let share: Double
        }

        /// ``TrackRise/samples(along:levels:)``, and the ground's height
        /// and whether there is water at each.
        let distances: [Double]
        let ground: [Double]
        let wet: [Bool]
        let levels: [Level]
        let grade: Double
        let carried: [Carried]
        let slack: [Double]
        let sunk: Bool
        let smooth: Bool
        let taut: Bool
        let held: [ClosedRange<Double>]
        let gentler: [Gentler]
    }

    /// Where along `path` the heights are worked out: every ``spacing`` and
    /// at its end, and at each end of `levels`.
    static func samples(along path: WorldPath, levels: [Level]) -> [Double] {
        let count = max(1, Int((path.length / Self.spacing).rounded(.up)))
        let grid = (0...count).map { min(Double($0) * Self.spacing, path.length) }
        let ends = Set(levels.flatMap { [$0.range.lowerBound, $0.range.upperBound] }.filter { (0...path.length).contains($0) })
        // Decision 513: of two samples less than half a unit apart, a
        // level's end, so that a level at the path's end has a sample.
        var distances: [Double] = []
        for distance in (grid + Array(ends)).sorted() {
            if let last = distances.last, distance - last <= 0.5 {
                if ends.contains(distance) { distances[distances.count - 1] = distance }
            } else {
                distances.append(distance)
            }
        }
        return distances
    }

    /// ``init(path:ground:water:levels:grade:carried:slack:sunk:smooth:taut:held:gentler:)``,
    /// the ground read.
    init?(_ asked: Asked) {
        let distances = asked.distances, ground = asked.ground, wet = asked.wet, levels = asked.levels
        let grade = asked.grade, sunk = asked.sunk, smooth = asked.smooth, taut = asked.taut
        self.distances = distances
        self.ground = ground
        // The samples each level holds: they stand in order.
        let within = levels.map { Self.indices(of: distances, in: $0.range) }
        let held = distances.map { distance in asked.held.contains { $0.contains(distance) } }

        // What each sample would rather be, and what it may be.
        // HIGH-SPEED-PROFILE (decision 1045): a high-speed line's smoothed
        // further, and its structures' bounds kept from the ground's
        // smoothed envelopes, not from each sample's ground.
        // Taut, the target only sets the stations' heights and the ends',
        // so it keeps them as near the ground as before.
        let target = Self.average(ground, at: distances, within: smooth && !taut ? Self.highSpeedSmoothing : Self.smoothing)
        let floorEnvelope = smooth ? Self.average(Self.envelope(ground, at: distances, within: Self.highSpeedEnvelope, by: max), at: distances, within: Self.highSpeedEnvelope) : ground
        let ceilingEnvelope = smooth ? Self.average(Self.envelope(ground, at: distances, within: Self.highSpeedEnvelope, by: min), at: distances, within: Self.highSpeedEnvelope) : ground
        // Decision 2254: a high-speed station's stretch held level at the
        // real one's height over the ground at its middle, after every
        // landmark's deck; within what the station's own level leaves it
        // (its ground is read at its node, not at a sample). Not where the
        // viaduct is as high already, over ground that rises beside it.
        var shoulders: [Bound] = []
        let carried = asked.carried + asked.carried.flatMap { stretch in stretch.stands.map { (stretch, $0) } }.compactMap { stretch, stand -> Carried? in
            guard let highest = Self.indices(of: distances, in: stand.range).map({ floorEnvelope[$0] }).max(),
                  let middle = distances.indices.min(by: { abs(distances[$0] - stand.at) < abs(distances[$1] - stand.at) }) else { return nil }
            let rail = levels.filter { $0.range.overlaps(stand.range) }.reduce(ground[middle] + stand.height) { min(max($0, $1.low), $1.high) }
            guard rail > highest + Self.carriedHeight else { return nil }
            shoulders += Self.shoulders(of: rail, along: stand.range, on: stretch, at: distances, over: floorEnvelope)
            return Carried(range: stand.range, kind: .bridge, rail: rail)
        }
        // How far each sample may rise or fall from the one before: none
        // within a level stretch.
        var steps = [0.0] + zip(distances, distances.dropFirst()).map { a, b in grade * (b - a) }
        for index in distances.indices.dropFirst() where !asked.gentler.isEmpty {
            let a = distances[index - 1], b = distances[index]
            var share = 1.0
            for stretch in asked.gentler where stretch.range.upperBound > a && stretch.range.lowerBound < b { share = min(share, stretch.share) }
            steps[index] = grade * share * (b - a)
        }
        for held in within {
            for index in held.dropFirst() { steps[index] = 0 }
        }
        // The runs of water, each a bridge until no grade reaches one.
        var runs: [ClosedRange<Int>] = []
        for index in distances.indices where wet[index] {
            if let last = runs.last, last.upperBound >= index - 2 {
                runs[runs.count - 1] = last.lowerBound...index
            } else {
                runs.append(index...index)
            }
        }
        // Decision 678: the water over a real tunnel.
        let under = Set(runs.indices.filter { number in
            sunk && carried.contains { stretch in
                stretch.kind == .tunnel && stretch.isLong
                    && stretch.range.lowerBound <= distances[runs[number].lowerBound] && distances[runs[number].upperBound] <= stretch.range.upperBound
            }
        })
        // Such water takes none of the tunnel's bounds from its banks.
        var boundedWet = wet
        for number in under {
            for index in runs[number] { boundedWet[index] = false }
        }
        let bounds = Self.bounds(distances: distances, carried: carried, wet: boundedWet, levels: levels.map(\.range)) + shoulders
        // Where no grade reaches the water's either way, the stations may
        // stand further from the ground, a few metres at a time.
        for slack in asked.slack {
            var low = [Double](repeating: -.infinity, count: distances.count)
            var high = ground.map { $0 + Self.highest }
            for (level, held) in zip(levels, within) {
                let widen = level.low < level.high && !level.firm ? slack : 0
                for index in held {
                    low[index] = max(low[index], level.low - widen)
                    high[index] = min(high[index], level.high + (level.staysUnder ? 0 : widen))
                }
            }
            var kept = bounds
            var tunnels = under
            while true {
                var low = low, high = high
                for bound in kept {
                    if let rail = bound.rail {
                        for index in bound.indices {
                            low[index] = max(low[index], rail)
                            high[index] = min(high[index], rail)
                        }
                        continue
                    }
                    if let shoulder = bound.shoulder {
                        for (index, height) in zip(bound.indices, shoulder) { low[index] = max(low[index], height) }
                        continue
                    }
                    // Decision 1045: on or in a structure, from the
                    // envelopes (a viaduct over the ground's highest
                    // nearby, a tunnel under its lowest); beside them, from
                    // the ground itself.
                    let (floor, ceiling) = bound.isOnGround ? (ground, ground) : (floorEnvelope, ceilingEnvelope)
                    for index in bound.indices {
                        low[index] = max(low[index], floor[index] + bound.low)
                        high[index] = min(high[index], ceiling[index] + bound.high)
                    }
                }
                for (number, run) in runs.enumerated() {
                    for index in max(0, run.lowerBound - 1)...min(distances.count - 1, run.upperBound + 1) {
                        if tunnels.contains(number) {
                            high[index] = min(high[index], ground[index] - Self.underWater)
                        } else {
                            low[index] = max(low[index], ground[index] + Self.waterClearance)
                        }
                    }
                }
                let stuck: Stuck
                switch Self.solve(target: target, low: low, high: high, steps: steps, smoothing: smooth || taut ? (distances, Self.highSpeedEvening, taut) : nil,
                                    held: held) {
                case .success(let heights):
                    self.heights = heights
                    self.levels = zip(levels, within).map { level, held in (level.range, held.first.map { heights[$0] } ?? level.low) }
                    return
                case .failure(let failure):
                    stuck = failure
                }
                // Decision 279: the real line's bounds that clash there let
                // go first, the ground's before a structure's: where a
                // bridge or a tunnel clashes with the ground beside it, the
                // track leaves the ground to keep to the real structure.
                let clash = Self.clash(at: stuck.index, low: low, high: high, steps: steps)
                let clashing = kept.indices.filter { kept[$0].indices.contains(clash.low) || kept[$0].indices.contains(clash.high) }
                let onGround = clashing.filter { kept[$0].isOnGround }
                if !clashing.isEmpty {
                    // Decision 678: of a tunnel under a station and a
                    // viaduct beyond it, the viaduct's (it comes down
                    // sooner; the tunnel stays a tunnel).
                    let overGround = sunk ? clashing.filter { kept[$0].high == .infinity } : []
                    // Decision 2236: of a landmark's deck and what is beside it,
                    // the other's: a viaduct comes down to the bridge.
                    let besideDeck = clashing.filter { kept[$0].rail == nil }
                    let first = !onGround.isEmpty ? onGround
                        : besideDeck.count < clashing.count && !besideDeck.isEmpty ? besideDeck
                        : overGround.isEmpty || overGround.count == clashing.count ? clashing : overGround
                    for index in first.reversed() {
                        kept.remove(at: index)
                    }
                    continue
                }
                // Under the water nearest where no grade reaches.
                let nearest = runs.indices.filter { !tunnels.contains($0) }.min { a, b in
                    min(abs(runs[a].lowerBound - stuck.index), abs(runs[a].upperBound - stuck.index))
                        < min(abs(runs[b].lowerBound - stuck.index), abs(runs[b].upperBound - stuck.index))
                }
                guard let nearest else { break }
                tunnels.insert(nearest)
            }
        }
        return nil
    }

    /// The samples of `distances`, which stand in order, within `range`.
    private static func indices(of distances: [Double], in range: ClosedRange<Double>) -> Range<Int> {
        func first(_ isPast: (Double) -> Bool) -> Int {
            var low = 0, high = distances.count
            while low < high {
                let middle = low + (high - low) / 2
                if isPast(distances[middle]) { high = middle } else { low = middle + 1 }
            }
            return low
        }
        let start = first { $0 >= range.lowerBound }
        return start..<max(start, first { $0 > range.upperBound })
    }

    /// Decision 2254: how sharp the vertical curve between a high-speed
    /// station's level and its approaches is at most, its radius: 25 km.
    static let standRadius = 25_000.0 * RealWorldDemo.metre

    /// Decision 2254: the vertical curves down either side of a high-speed
    /// station `rail` high along `range`, on its viaduct `stretch`, as far
    /// as they are over what the viaduct keeps to anyway (`floor`, the
    /// ground's highest nearby, and ``carriedHeight``): pulled taut over
    /// them the line leaves the station with no corner at its end.
    private static func shoulders(of rail: Double, along range: ClosedRange<Double>, on stretch: Carried, at distances: [Double],
                                  over floor: [Double]) -> [Bound] {
        func height(_ index: Int) -> Double? {
            let past = max(range.lowerBound - distances[index], distances[index] - range.upperBound)
            let height = rail - past * past / (2 * standRadius)
            let isOn = stretch.range.lowerBound + carriedInset <= distances[index] && distances[index] <= stretch.range.upperBound - carriedInset
            return isOn && height > floor[index] + carriedHeight ? height : nil
        }
        let held = indices(of: distances, in: range)
        var before: [Double] = [], after: [Double] = []
        while held.lowerBound - before.count > 0, let next = height(held.lowerBound - before.count - 1) { before.append(next) }
        while held.upperBound + after.count < distances.count, let next = height(held.upperBound + after.count) { after.append(next) }
        return [(held.lowerBound - before.count, Array(before.reversed())), (held.upperBound, after)].compactMap { start, heights in
            heights.isEmpty ? nil : Bound(indices: start...start + heights.count - 1, low: -.infinity, high: .infinity, shoulder: heights)
        }
    }

    /// The bounds of `carried`, the real line's structures, in pieces
    /// (``carriedHeight``); none on the ground within ``carriedInset`` of
    /// the samples over water, `wet`, which go over it or under it, nor
    /// along the level stretches, `levels`, which the stations bound.
    private static func bounds(distances: [Double], carried: [Carried], wet: [Bool], levels: [ClosedRange<Double>]) -> [Bound] {
        guard !carried.isEmpty else { return [] }
        var nearWater = [Bool](repeating: false, count: distances.count)
        var lastWet = -Double.infinity
        for index in distances.indices {
            if wet[index] { lastWet = distances[index] }
            nearWater[index] = distances[index] - lastWet <= carriedInset
        }
        lastWet = .infinity
        for index in distances.indices.reversed() {
            if wet[index] { lastWet = distances[index] }
            nearWater[index] = nearWater[index] || lastWet - distances[index] <= carriedInset
        }
        let long = carried.filter(\.isLong)
        // What bounds each sample: low and high from the ground, or none.
        let each = zip(distances, nearWater).map { distance, nearWater -> (low: Double, high: Double, rail: Double?)? in
            // Decision 2162: on a landmark's deck, from end to end, and to the
            // next sample past each, so a node at an end is as high as it.
            if let rail = carried.first(where: { stretch in
                stretch.rail != nil && (stretch.range.lowerBound - spacing...stretch.range.upperBound + spacing).contains(distance)
            })?.rail { return (-.infinity, .infinity, rail) }
            // Inside it, past its inset at each end: none of a long
            // structure's part along the path shorter than both insets.
            if let stretch = long.first(where: { $0.range.lowerBound + carriedInset <= distance && distance <= $0.range.upperBound - carriedInset }) {
                switch stretch.kind {
                case .bridge: return (carriedHeight, .infinity, nil)
                case .tunnel: return (-.infinity, -carriedDepth, nil)
                }
            }
            let near = carried.contains { stretch in
                let reach = stretch.isLong ? carriedApproach : carriedInset
                return (stretch.range.lowerBound - reach...stretch.range.upperBound + reach).contains(distance)
            }
            return near || nearWater || levels.contains(where: { $0.contains(distance) }) ? nil : (surfaceBand.low, surfaceBand.high, nil)
        }
        var bounds: [Bound] = []
        var start = 0
        for index in distances.indices {
            let last = index == distances.count - 1
            let ends = last || each[index + 1]?.low != each[start]?.low || each[index + 1]?.high != each[start]?.high || each[index + 1]?.rail != each[start]?.rail
                || distances[index + 1] - distances[start] > boundPiece
            guard ends else { continue }
            if let bound = each[start] {
                bounds.append(Bound(indices: start...index, low: bound.low, high: bound.high, rail: bound.rail))
            }
            start = index + 1
        }
        return bounds
    }

    /// The two samples whose bounds clash where no grade reaches at
    /// `index`: the one whose lowest height the grade carries highest
    /// there, and the one whose highest it carries lowest.
    private static func clash(at index: Int, low: [Double], high: [Double], steps: [Double]) -> (low: Int, high: Int) {
        var reach = [0.0]
        for step in steps.dropFirst() {
            reach.append(reach[reach.count - 1] + step)
        }
        // What `low.indices.max { low[$0] - far($0) < low[$1] - far($1) }`
        // and `high.indices.min { high[$0] + far($0) < … }` find (the first
        // of equals, as they do), written out over the buffers: a line
        // whose bounds clash in many places asks this once a bound let go,
        // and the closures were slow in unoptimized builds (the tests).
        guard !low.isEmpty, !high.isEmpty else { return (index, index) }
        return reach.withUnsafeBufferPointer { reach in
            low.withUnsafeBufferPointer { low in
                high.withUnsafeBufferPointer { high in
                    let here = reach[index]
                    var lowest = 0, lowestValue = low[0] - abs(here - reach[0])
                    var other = 1
                    while other < low.count {
                        let value = low[other] - abs(here - reach[other])
                        if lowestValue < value { lowest = other; lowestValue = value }
                        other += 1
                    }
                    var highest = 0, highestValue = high[0] + abs(here - reach[0])
                    other = 1
                    while other < high.count {
                        let value = high[other] + abs(here - reach[other])
                        if value < highestValue { highest = other; highestValue = value }
                        other += 1
                    }
                    return (lowest, highest)
                }
            }
        }
    }

    /// Where no grade reaches.
    struct Stuck: Error {
        let index: Int
    }

    /// What the grade leaves each sample from the bounds either way.
    private static func propagate(_ low: inout [Double], _ high: inout [Double], steps: [Double]) {
        let count = low.count
        guard count > 1 else { return }
        low.withUnsafeMutableBufferPointer { low in
            high.withUnsafeMutableBufferPointer { high in
                steps.withUnsafeBufferPointer { steps in
                    for index in 1..<count {
                        low[index] = max(low[index], low[index - 1] - steps[index])
                        high[index] = min(high[index], high[index - 1] + steps[index])
                    }
                    for index in (0..<(count - 1)).reversed() {
                        low[index] = max(low[index], low[index + 1] - steps[index + 1])
                        high[index] = min(high[index], high[index + 1] + steps[index + 1])
                    }
                }
            }
        }
    }

    /// The heights nearest `target` within `low` and `high` that change by
    /// at most `steps` from one sample to the next.
    ///
    /// Decision 1045: with `smoothing`, the samples' distances and a reach,
    /// those heights then evened ``eveningPasses`` times, each the mean of
    /// its neighbours within the reach, kept to what the bounds and the
    /// grade leave it, and chosen from the start again: where the bounds
    /// leave room, a long, even grade; where one holds the track, the
    /// track along it.
    private static func solve(
        target: [Double], low: [Double], high: [Double], steps: [Double], smoothing: (distances: [Double], reach: Double, taut: Bool)? = nil,
        held: [Bool] = []
    ) -> Result<[Double], Stuck> {
        var low = low, high = high
        propagate(&low, &high, steps: steps)
        if let index = low.indices.first(where: { low[$0] > high[$0] + 1e-6 }) { return .failure(Stuck(index: index)) }
        func nearest(_ target: [Double]) -> [Double] {
            var heights: [Double] = []
            for index in low.indices {
                var lowest = low[index], highest = high[index]
                if let last = heights.last {
                    lowest = max(lowest, last - steps[index])
                    highest = min(highest, last + steps[index])
                }
                heights.append(min(max(target[index], lowest), max(lowest, highest)))
            }
            return heights
        }
        var heights = nearest(target)
        if let smoothing {
            // Decision 1045 (later): planned above the sea, not above the
            // ground: the taut line within the bounds, its bends then
            // rounded.
            // The level stretches (the stations) stay where the target
            // puts them, near the ground as before; the line is pulled
            // taut between them; the evening below keeps them there too.
            // So do the stretches `held` (a depot's turnouts, whose lead
            // gets down to the yard from the track's height there) and the
            // two ends (where a depot past the end leaves, Hashimoto's).
            if smoothing.taut {
                for index in [0, heights.count - 1] {
                    low[index] = heights[index]
                    high[index] = heights[index]
                }
                for index in steps.indices.dropFirst() where steps[index] == 0 {
                    for at in [index - 1, index] {
                        low[at] = heights[at]
                        high[at] = heights[at]
                    }
                }
                for index in held.indices where held[index] {
                    low[index] = heights[index]
                    high[index] = heights[index]
                }
                propagate(&low, &high, steps: steps)
                heights = nearest(taut(heights, at: smoothing.distances, low: low, high: high))
            }
            for _ in 0..<eveningPasses {
                let evened = average(heights, at: smoothing.distances, within: smoothing.reach)
                heights = nearest(low.indices.map { min(max(evened[$0], low[$0]), high[$0]) })
            }
        }
        return .success(heights)
    }

    /// Decision 1045 (later, the owner's sketch of 2026-11-28): the
    /// shortest line from the first sample's height in `heights` to the
    /// last's that keeps within `low` and `high` at every sample, the
    /// string pulled taut between them: straight until a bound holds it,
    /// bending only there. Of all the lines within the bounds it climbs
    /// least steeply and bends least, so a high-speed line runs straight
    /// through a tunnel and over a valley as the real ones do, rather than
    /// rising and falling with the hills above it.
    static func taut(_ heights: [Double], at distances: [Double], low: [Double], high: [Double]) -> [Double] {
        let count = distances.count
        guard count > 2 else { return heights }
        var low = low, high = high
        low[0] = heights[0]; high[0] = heights[0]
        low[count - 1] = heights[count - 1]; high[count - 1] = heights[count - 1]
        var result = heights
        var apex = 0
        var apexHeight = heights[0]
        while apex < count - 1 {
            // The steepest the line from the apex may fall to and the
            // least steep it may rise to, over the samples so far.
            var floorSlope = -Double.infinity, floorIndex = apex + 1
            var ceilingSlope = Double.infinity, ceilingIndex = apex + 1
            var next: (index: Int, height: Double)?
            var index = apex + 1
            while index < count {
                let run = distances[index] - distances[apex]
                let lowSlope = (low[index] - apexHeight) / run
                let highSlope = (high[index] - apexHeight) / run
                if lowSlope > ceilingSlope {
                    // Held down by a ceiling before: it bends there.
                    next = (ceilingIndex, high[ceilingIndex])
                    break
                }
                if highSlope < floorSlope {
                    next = (floorIndex, low[floorIndex])
                    break
                }
                if lowSlope >= floorSlope { floorSlope = lowSlope; floorIndex = index }
                if highSlope <= ceilingSlope { ceilingSlope = highSlope; ceilingIndex = index }
                index += 1
            }
            let (end, endHeight) = next ?? (count - 1, heights[count - 1])
            let slope = (endHeight - apexHeight) / (distances[end] - distances[apex])
            for between in (apex + 1)...end {
                result[between] = apexHeight + slope * (distances[between] - distances[apex])
            }
            apex = end
            apexHeight = endHeight
        }
        return result
    }

    /// The mean of `values` within `reach` either way of each sample.
    /// Summed sample by sample, as the track's heights always were.
    static func average(_ values: [Double], at distances: [Double], within reach: Double) -> [Double] {
        var low = 0, high = 0
        return distances.indices.map { index in
            while distances[low] < distances[index] - reach { low += 1 }
            while high + 1 < distances.count, distances[high + 1] <= distances[index] + reach { high += 1 }
            return values[low...high].reduce(0, +) / Double(high - low + 1)
        }
    }

    /// Decision 1045: the highest (`by: max`) or lowest (`by: min`) of
    /// `values` within `reach` either way of each sample. Averaged as far
    /// again (``average(_:at:within:)``), the highest stays at or over each
    /// sample's own value and the lowest at or under it: every sample the
    /// mean takes reaches back to it.
    static func envelope(_ values: [Double], at distances: [Double], within reach: Double, by pick: (Double, Double) -> Double) -> [Double] {
        // A queue of the samples that may still be picked, best first.
        var queue: [Int] = [], head = 0, next = 0
        return distances.indices.map { index in
            while next < distances.count, distances[next] <= distances[index] + reach {
                while queue.count > head, pick(values[queue[queue.count - 1]], values[next]) == values[next] { queue.removeLast() }
                queue.append(next)
                next += 1
            }
            while distances[queue[head]] < distances[index] - reach { head += 1 }
            return values[queue[head]]
        }
    }

    /// The track's height `distance` along the path, in world units.
    func height(at distance: Double) -> Double {
        if let level = levels.first(where: { $0.range.contains(distance) }) { return level.height }
        return interpolate(heights, at: distance)
    }

    /// A node's height `distance` along the path: whole units.
    func node(at distance: Double) -> Int64 {
        Int64(height(at: distance).rounded())
    }

    /// Whether a node may stand `distance` along the path: near enough the
    /// ground.
    func allowsNode(at distance: Double) -> Bool {
        abs(height(at: distance) - interpolate(ground, at: distance)) <= Self.nodeReach
    }

    /// SHINKANSEN-SALE (decision 975): whether a node may stand `distance`
    /// along the path deep under the ground (``deepNodeReach``), where
    /// ``allowsNode(at:)`` takes none.
    func allowsDeepNode(at distance: Double) -> Bool {
        let over = height(at: distance) - interpolate(ground, at: distance)
        return over <= Self.nodeReach && over >= -Self.deepNodeReach
    }

    /// Whether a straight grade from `a` to `b` keeps within `limit` of
    /// the line.
    func fits(from a: Double, to b: Double, within limit: Double = fit) -> Bool {
        let start = height(at: a), end = height(at: b)
        var index = sample(at: a)
        while index < distances.count, distances[index] < b {
            let distance = distances[index]
            if distance > a, abs(start + (end - start) * (distance - a) / (b - a) - height(at: distance)) > limit { return false }
            index += 1
        }
        return true
    }

    /// The last sample at or before `distance`.
    private func sample(at distance: Double) -> Int {
        var lower = 0, upper = distances.count - 1
        while lower < upper {
            let middle = (lower + upper + 1) / 2
            if distances[middle] <= distance { lower = middle } else { upper = middle - 1 }
        }
        return lower
    }

    private func interpolate(_ values: [Double], at distance: Double) -> Double {
        let index = min(sample(at: distance), distances.count - 2)
        guard index >= 0 else { return values[0] }
        let a = distances[index], b = distances[index + 1]
        let t = b > a ? min(1, max(0, (distance - a) / (b - a))) : 0
        return values[index] + (values[index + 1] - values[index]) * t
    }
}
