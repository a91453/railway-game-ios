import Foundation
import GameCore

// The demo mode's real lines (decision 351, its sequel): on a real-world
// map, one tap lays the real TRA, High Speed Rail, metro and light rail
// lines whose stations are in view, along their real alignment, with a
// platform at each real station, a line calling at them and trains
// running it every few minutes. Every step is one of the player's own
// commands (the trace of decision 213, ``PlayerCommand/addPlatform(_:)``,
// ``PlayerCommand/Edit/createLine(name:stops:targets:)``,
// ``PlayerCommand/Edit/staffLine(_:headway:type:cars:language:)``), so
// GameCore checks each as ever and one Undo takes all of it back.
//
// The reference has no one-tap network: `Ci/`'s lines are drawn by the
// player. What it gives is the bundled lines and stations
// (`track_lines.geojson`, `track_stations.geojson`, each line's stations in
// order) and the real headways (decision 298's operations).

/// The real lines to lay in a part of a real-world map (decision 351):
/// worked out from the real railways alone, off the main actor.
public struct DemoRealLines: Sendable {
    /// A station of a line, where it stands along the line and the span of
    /// its platform.
    struct Stop: Sendable {
        let chinese: String
        let along: Double
        let platform: ClosedRange<Double>
        let inView: Bool
    }

    /// Some stations of one real line that are in view one after another,
    /// to be laid as one line of the game.
    struct Route: Sendable {
        /// The line's key (`mrt|BL`), its system and its site name.
        let lineKey: String
        let system: RealRailways.System
        let name: String
        let color: RealRailways.RGB
        /// The line's centre line, end to end.
        let path: WorldPath
        let stops: [Stop]
        /// Cars of its trains; its platforms take a car more.
        let cars: Int
        /// The type of its trains (``DemoRealLines/trainType(ofLine:system:)``).
        let type: TrainType?
    }

    let routes: [Route]

    /// Decision 421: only the first `count` routes.
    func first(_ count: Int) -> DemoRealLines {
        DemoRealLines(routes: Array(routes.prefix(max(0, count))))
    }

    static let metre = RealRailwayTraces.metre
    /// How far a station may stand from its line's centre line.
    static let stationReach = 150 * metre
    /// The least track between two platforms of a line: a node either side
    /// of each platform needs room (``RealWorldDemo/platformMargin``,
    /// ``RealWorldDemo/shortestEdge``).
    static let platformGap = 2 * RealWorldDemo.platformMargin + RealWorldDemo.shortestEdge
    /// How far the track runs on past each end platform: room for the
    /// crossover there, beyond the platform.
    static let runOn = 150 * metre
    /// Where a run stopped short (decision 401's sequel): the end of the
    /// last station's platform it reached, along the line, and its node.
    struct Joint: Sendable {
        let along: Double
        let anchor: NetworkAnchor
        /// The track it was traced on to beyond the station, as far as it
        /// went: laid after all where the next run cannot go on.
        let rest: [PlayerCommand.TrackStretch]
        let double: Bool
        /// Decision 1823: which side the second track goes on from, where
        /// it matters: past an island station, or off another line's track.
        var side: PlatformTrackSide?
        /// Decision 1823: the turnout off another line's track, before the
        /// line's own way at `along`.
        var lead: WorldVector?
    }
    /// Decision 1823: how far apart a line's two tracks stand at a station
    /// laid with an island platform between them, by `<line key>|<station>`;
    /// every other station has them side by side, 5 m apart. Only Minquan
    /// West Road, whose storeys the 3D map has: the Red Line's 12.4 m as the
    /// model's, the Orange Line's 14.6 m, under the 15 m the game takes for
    /// one island (the model's 17.4 m is not).
    static let islandSpacings: [String: Double] = [
        "mrt|R|民權西路": 12.4 * metre,
        "mrt|O_LUZHOU|民權西路": 14.6 * metre,
        "mrt|O_XINZHUANG|民權西路": 14.6 * metre,
    ]
    /// Decision 2379: how far apart a TRA line's two tracks stand at a
    /// station whose island platform the 3D map's model has between them, by
    /// `<line key>|<station>`: the second track on its real side but only 5 m
    /// off would run through the platform. Wuri's are the real 8.4 m apart.
    static let traTrackSpacings: [String: Double] = ["tra_sched|山線|烏日": 8.4 * metre]

    /// Decision 1823: the stretch of a line through an island station, laid
    /// before the lines: its platforms, and either side of them its tracks
    /// drawing together to the double track's spacing.
    struct Island: Sendable {
        /// Which of the route's stops it is.
        let stop: Int
        let station: StationID
        /// Where its stretch starts and ends along the line, the first
        /// track's nodes there, and which side of it the second track is.
        let along: ClosedRange<Double>
        let start: TrackNodeID
        let end: TrackNodeID
        let side: PlatformTrackSide
    }

    /// The line's id as ``RealBranchLine/id`` has it (`trtc:R`), by its
    /// site key (`mrt|R`).
    static func realLine(ofKey key: String) -> String {
        key.hasPrefix("mrt|") ? "trtc:" + key.dropFirst(4) : key.replacingOccurrences(of: "|", with: ":")
    }

    /// Decision 1823: the route whose track route `number` runs on through
    /// an island station both call at
    /// (``SharedCorridorSpec/xinzhuangOnLuzhou``); `nil` for one on track
    /// of its own.
    func host(of number: Int) -> Int? {
        let spec = SharedCorridorSpec.xinzhuangOnLuzhou
        func island(_ route: Route) -> String? {
            route.stops.first { Self.islandSpacings["\(route.lineKey)|\($0.chinese)"] != nil }?.chinese
        }
        guard Self.realLine(ofKey: routes[number].lineKey) == spec.line, let shared = island(routes[number]) else { return nil }
        return routes.firstIndex { Self.realLine(ofKey: $0.lineKey) == spec.host && island($0) == shared }
    }

    /// The shortest piece of a double line laid as double track where the
    /// whole of it cannot be (``GameSession/layDemoDouble(_:)``): 400 m,
    /// room for a crossover at each end.
    static let shortestDoublePiece = 400 * metre
    /// The widest view laid at once: 40 km across. Wider, the player is
    /// asked to zoom in.
    public static let widestView = 40_000 * metre

    /// Cars of each system's trains, about as many as its real trains
    /// have: the TRA's EMU sets 8, the High Speed Rail's 12, Taipei's metro
    /// 6, Kaohsiung's and Taoyuan's 3 and 4, the light rails and Taichung's
    /// 2, the Alishan Forest Railway's 4.
    static func cars(ofSystem system: String) -> Int {
        switch system {
        case "tra_sched": 8
        case "thsr_sched": 12
        case "mrt": 6
        // SHINKANSEN-SALE (decision 975): the N700's eight, as the real
        // Sakura and Mizuho sets (KYUSHU-SHINKANSEN-TRAINS, decision 977).
        case "kyushushinkansen": 8
        // Decision 1028: the Relay Kamome's six, the 885 series' (the 787's
        // run six to eight).
        case "jrkyushu": 6
        // Decision 1029: the Sanyo Shinkansen's sixteen, the N700S's and
        // the 700 series' (the Nozomi and Hikari sets).
        case "sanyoshinkansen": 16
        // Decision 1262: the Tokaido Shinkansen's sixteen (every set of
        // the line); the Midosuji Line's ten; Hankyu's Kyoto Main Line's
        // eight; JR West's Kyoto and Kobe Lines' stopping trains' seven
        // (the Osaka Loop Line's eight, ``cars(ofLine:system:)``).
        case "tokaidoshinkansen": 16
        case "osakametro": 10
        case "hankyu", "hanshin", "kintetsu": 8
        // Decision 1349: Keihan's eight (the 8000 series') and Nankai's
        // six (the 50000 series').
        case "keihan": 8
        case "nankai": 6
        case "jrwest": 7
        // Decision 1041: the Kumamoto City Tram's one, its low-floor
        // trams two sections joined, 18.4 m.
        case "kumamotocity": 1
        // Decision 1102: the Nagasaki Electric Tramway's one, its trams
        // single cars or low-floor sections joined, at most 18 m or so.
        case "nagasakitram": 1
        // Decision 1119: the Kagoshima City Tram's one, its trams single
        // cars or low-floor sections joined, at most 30 m (the 7000 type).
        case "kagoshimatram": 1
        // Decision 1272: the Kitakyushu Monorail's four, the 1000 type's
        // (decision 1259's `rollingStock`).
        case "tymc", "afr_sched", "kitakyushumonorail": 4
        // Decision 1855: JR East's ten (the Keihin-Tohoku Line's
        // E233-1000), its other lines' in ``cars(ofLine:system:)``.
        case "jreast": 10
        case "krtc", "sanying": 3
        default: 2
        }
    }

    /// Cars of the trains of the line `key` of `system`: its system's
    /// (``cars(ofSystem:)``) but on a line whose real trains have more or
    /// fewer. Decision 998: the Nishi-Kyushu Shinkansen's six, the real
    /// N700S Kamome sets', beside the Kyushu Shinkansen's eight.
    static func cars(ofLine key: String, system: String) -> Int {
        switch key {
        case "kyushushinkansen|NK": 6
        // Decision 1144: the Hohi Line's four, the ASO BOY!'s (its Kyushu
        // Odan Limited Express runs two to four).
        case "jrkyushu|HH": 4
        // Decision 1147: the Nichirin's four south of Oita (the Sonic's
        // six north of it, the system's).
        case "jrkyushu|NS": 4
        // Decision 1262: the Osaka Loop Line's eight (the 323 series).
        // Decision 1303: Hanwa and Kansai Airport 223/225 run eight cars;
        // Limited Express Haruka 281/271 runs six cars.
        case "jrwest|O", "jrwest|R", "jrwest|S": 8
        case "jrwest|HRK", "hanshin|HS": 6
        // Decision 1855: JR East's longest trains of each line
        // (`tools/tokyo-map/tokyo_wave12_spec.json`'s `rollingStock`): the
        // Yamanote's eleven, the Chuo Rapid's twelve, the Tokaido's and the
        // Yokosuka's fifteen.
        case "jreast|JY": 11
        case "jreast|JC": 12
        case "jreast|JT", "jreast|JO": 15
        default: cars(ofSystem: system)
        }
    }

    /// The type of the trains of the line `key` of `system`, as the real
    /// line's are: High Speed Rail sets on the High Speed Rail (which makes
    /// the line a high-speed one, decision 168), the forest railway's train
    /// on the Alishan Forest Railway, the people mover on the Wenhu Line,
    /// the heavy metro on Taipei's and Kaohsiung's other metro lines, the
    /// medium one on the Circular Line, the Taoyuan Airport MRT, the
    /// Sanying Line and Taichung's, the light metro on the light rails (as
    /// ``RealBranchLine/trainType`` has the lines on sale). `nil`, the
    /// game's first car, on the TRA, which has no commuter type of its
    /// own, and on a system this does not name.
    static func trainType(ofLine key: String, system: String) -> TrainType? {
        switch system {
        case "thsr_sched", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen": .highSpeed
        case "afr_sched": .alishan
        case "mrt": key == "mrt|BR" ? .apm : key == "mrt|Y" ? .b : .a
        case "krtc": key == "krtc|C" ? .c : .a
        case "tymc", "sanying", "tmrt": .b
        case "ntdlrt", "ntalrt", "kumamotocity", "nagasakitram", "kagoshimatram": .c
        // Decision 1272: the straddle monorail on the Kitakyushu Monorail.
        case "kitakyushumonorail": .monorail
        // Decision 1855: JR East's 20.0 m commuter cars.
        case "jreast": .jrEastCommuter
        default: nil
        }
    }

    /// How long the platforms of a line of `cars`-car trains of `type`
    /// are: a car more than the train, `carLength` each, and no less than
    /// the train's own cars take where a world has real car lengths
    /// (`real`, decision 227): a High Speed Rail car is 25 m, and twelve
    /// of them do not stand at thirteen standard cars' 260 m.
    static func platformLength(cars: Int, of type: TrainType?, carLength: Int64, real: Bool) -> Int64 {
        max(Int64(cars + 1) * carLength, Int64(cars) * Train.carPitch(of: type, real: real))
    }

    /// Whether a system's track is double: all but the Alishan Forest
    /// Railway's; the TRA's as the real line is where the data says
    /// (``GameSession/realDoubleTrack(along:)``).
    static func isDouble(system: String) -> Bool {
        system != "afr_sched"
    }

    /// How far apart the lines' levels are: more than the 8 m GameCore
    /// keeps between two tracks that cross (``GameError``'s crossing).
    static let levelStep = Int64(12) * WorldCoordinate.unitsPerMetre

    /// The levels a run of a line is tried at, its real tunnels and
    /// viaducts kept at each: first as the real line is, then, where it
    /// would cross another line laid, 12 m and 24 m deeper for a line
    /// mostly underground, higher for the others.
    static func levels(underground: Bool) -> [Int64] {
        let step = underground ? -levelStep : levelStep
        return [0, step, 2 * step]
    }

    /// The minutes between trains where the data has no headway: the
    /// metros' 6, the others' 15.
    static func headway(ofSystem system: String) -> Int64 {
        switch system {
        case "tra_sched", "thsr_sched", "afr_sched": 15
        default: 6
        }
    }

    /// The real lines with stations in `view` (and in `bounds`), as
    /// `frame` projects them: for each line its pieces joined end to end,
    /// its stations along them in order, each with a platform of its
    /// trains' cars and one more, `carLength` long each.
    static func plan(
        railways: RealRailways, frame: RealWorldFrame, bounds: WorldBounds, view: WorldRegion, carLength: Int64, real: Bool = false
    ) -> DemoRealLines {
        let map = WorldRegion(bounds: bounds)
        func world(_ coordinate: RealRailways.Coordinate) -> WorldVector {
            WorldVector(frame.worldPosition(latitude: coordinate.latitude, longitude: coordinate.longitude))
        }
        func inside(_ point: WorldVector, _ region: WorldRegion) -> Bool {
            point.x >= region.minX && point.x <= region.maxX && point.y >= region.minY && point.y <= region.maxY
        }
        var pieces: [String: [RealRailways.Line]] = [:]
        for line in railways.lines {
            pieces[line.lineKey, default: []].append(line)
        }
        var routes: [Route] = []
        for key in railways.stops.keys.sorted() {
            guard let lines = pieces[key], let first = lines.first, let stops = railways.stops[key] else { continue }
            let points = stops.map { (chinese: $0.chinese, point: world($0.coordinate)) }
            guard points.contains(where: { inside($0.point, view) && inside($0.point, map) }) else { continue }
            let cars = cars(ofLine: key, system: first.system.id)
            let type = trainType(ofLine: key, system: first.system.id)
            let length = Double(platformLength(cars: cars, of: type, carLength: carLength, real: real))
            for chain in Self.chains(lines.map { $0.points.map(world) }) {
                // Decision 712: an overseas line's drawing ends at its end
                // stations, so it goes straight on past them.
                let path = WorldPath(OverseasMap.map(ofSystem: first.system.id) != nil ? runningOn(chain, by: length / 2 + runOn) : chain)
                guard path.points.count > 1 else { continue }
                // Its stations on this piece, in order along it, each with
                // room for its platform and the track between.
                var found: [(chinese: String, along: Double, point: WorldVector)] = []
                for station in points {
                    let near = path.nearest(station.point)
                    if near.away <= stationReach { found.append((station.chinese, near.along, station.point)) }
                }
                found.sort { $0.along < $1.along }
                var placed: [Stop] = []
                for station in found {
                    let low = min(max(0, station.along - length / 2), path.length - length)
                    guard low >= 0 else { continue }
                    if let last = placed.last, low < last.platform.upperBound + platformGap { continue }
                    let ends = [path.point(at: low), path.point(at: low + length)]
                    let inView = ends.allSatisfy { inside($0, view) && inside($0, map) }
                    placed.append(Stop(chinese: station.chinese, along: station.along, platform: low...(low + length), inView: inView))
                }
                // Each run of stations in view one after another.
                var run: [Stop] = []
                for stop in placed + [Stop(chinese: "", along: 0, platform: 0...0, inView: false)] {
                    if stop.inView {
                        run.append(stop)
                        continue
                    }
                    if run.count >= 2 {
                        routes.append(Route(
                            lineKey: key, system: first.system, name: first.name, color: first.palette.color,
                            path: path, stops: run, cars: cars, type: type
                        ))
                    }
                    run = []
                }
            }
        }
        return DemoRealLines(routes: routes)
    }

    /// `chain` going straight on by `distance` past each end, as it leaves
    /// it (decision 712): the MTR's lines are drawn from end station to end
    /// station, with no track beyond for the end platform to stand whole on
    /// and the crossover past it (``runOn``), and the demo left every end
    /// station out and laid no line of two stations.
    static func runningOn(_ chain: [WorldVector], by distance: Double) -> [WorldVector] {
        func beyond(_ points: [WorldVector]) -> WorldVector? {
            guard let end = points.last, let before = points.last(where: { ($0 - end).length >= metre }) else { return nil }
            return end + (end - before) * (distance / (end - before).length)
        }
        return [beyond(chain.reversed())].compactMap { $0 } + chain + [beyond(chain)].compactMap { $0 }
    }

    /// The pieces of a line joined end to end where one ends within
    /// ``RealRailwayTraces/joinReach`` of where another begins or ends,
    /// in the site's order: a line in several pieces (the TRA's Western
    /// Trunk Line north, the Bannan Line, the High Speed Rail) as one.
    static func chains(_ pieces: [[WorldVector]]) -> [[WorldVector]] {
        var chains: [[WorldVector]] = []
        let reach = RealRailwayTraces.joinReach
        for piece in pieces where piece.count > 1 {
            guard var chain = chains.popLast() else {
                chains.append(piece)
                continue
            }
            let head = chain[0], tail = chain[chain.count - 1]
            if (piece[0] - tail).length <= reach {
                chain += piece.dropFirst()
            } else if (piece[piece.count - 1] - tail).length <= reach {
                chain += piece.reversed().dropFirst()
            } else if (piece[piece.count - 1] - head).length <= reach {
                chain = piece.dropLast() + chain
            } else if (piece[0] - head).length <= reach {
                chain = piece.reversed().dropLast() + chain
            } else {
                chains.append(chain)
                chain = piece
            }
            chains.append(chain)
        }
        return chains
    }

    /// How far the laying has got: stations done of all those in view.
    public struct Progress: Hashable, Sendable {
        public let done: Int
        public let total: Int
    }

    /// What one tap laid.
    public struct Outcome: Hashable, Sendable {
        public let lines: Int
        public let stations: Int
        /// The stations in view that could not be reached: GameCore refused
        /// the track or the platform there.
        public let missed: Int
        /// Whether traffic control was turned off for the trains.
        public let trafficControlOff: Bool
    }
}

extension GameSession {
    /// Whether the map can lay the real lines in view (decision 351): a
    /// demo game on a real-world map with the real railways.
    public var canLayDemoRealLines: Bool {
        news.isDemo && railways != nil && RealWorldFrame(world: world) != nil
    }

    /// Lays the real lines with stations in `view` (decision 351): the
    /// plan worked out off the main actor, then each line's track, its
    /// platforms, a line calling at them and its trains, as the player's
    /// own commands, one Undo for all of it. ``demoRealLinesProgress`` says
    /// how far it has got. `nil` when nothing is laid (not a demo, not a
    /// real-world map, a view too wide, or no real station in view); the
    /// message says why. Decision 421: at most `most` of the real lines,
    /// the first by their key (the fixed frame time test's).
    @discardableResult
    public func layDemoRealLines(in view: WorldRegion, routes most: Int = .max) async -> DemoRealLines.Outcome? {
        await layDemoRealLines(in: view, routes: most, anyWidth: false, only: nil)
    }

    /// As ``layDemoRealLines(in:routes:)``; the balance reports lay a whole
    /// map's lines of some systems at once (decision 706's `CoachReportTests`):
    /// `anyWidth` for a view of any width, `only` the routes to lay.
    /// Decision 1823: without `islands`, every station as before it.
    func layDemoRealLines(
        in view: WorldRegion, routes most: Int, anyWidth: Bool, only: (@Sendable (DemoRealLines.Route) -> Bool)?, islands wantsIslands: Bool = true
    ) async -> DemoRealLines.Outcome? {
        guard canLayDemoRealLines, demoRealLinesProgress == nil, let railways, let frame = RealWorldFrame(world: world) else { return nil }
        guard anyWidth || (view.maxX - view.minX <= DemoRealLines.widestView && view.maxY - view.minY <= DemoRealLines.widestView) else {
            message = StatusMessage(kind: .failure, text: language.text(
                "Zoom in closer: the real lines are laid for a view up to 40 km across.",
                "請再放大一點：一次只鋪畫面 40 公里以內的真實路線。"
            ))
            return nil
        }
        let bounds = world.bounds, carLength = world.platformCarLength, real = world.realCarLengths
        demoRealLinesProgress = DemoRealLines.Progress(done: 0, total: 0)
        defer { demoRealLinesProgress = nil }
        let planned = await Task.detached(priority: .userInitiated) {
            let plan = DemoRealLines.plan(railways: railways, frame: frame, bounds: bounds, view: view, carLength: carLength, real: real)
            return only.map { DemoRealLines(routes: plan.routes.filter($0)) } ?? plan
        }.value.first(most)
        let total = planned.routes.reduce(0) { $0 + $1.stops.count }
        guard total > 0 else {
            message = StatusMessage(kind: .failure, text: language.text(
                "No two stations of a real line are in view here.",
                "畫面裡沒有同一條真實路線的兩個車站。"
            ))
            return nil
        }
        demoRealLinesProgress = DemoRealLines.Progress(done: 0, total: total)

        // The track as the trace lays it with the tool's own choices; the
        // clock stopped meanwhile, so no tick splits the one Undo, and
        // running again as it was after.
        let tool = (height: networkHeight, structure: networkStructure)
        applyHeldSpeed()
        let speed = world.clock.isPaused ? nil : world.clock.speed
        if speed != nil { changeSpeed(.paused) }
        networkHeight = 0
        networkStructure = .automatic
        demoKeepsRealStructures = true
        beginEditGesture()
        defer {
            endEditGesture()
            demoKeepsRealStructures = false
            networkHeight = tool.height
            networkStructure = tool.structure
            if let speed { changeSpeed(speed) }
        }
        // As the real-line demos run (decision 228): a line's trains wait
        // one behind another where its trips start, and set off a headway
        // apart.
        let controlled = world.isTrafficControlEnabled
        if controlled { _ = try? performCommand(.edit(.setTrafficControl(false))) }
        var done = 0, lines = 0, stations = 0
        // Decision 1823: the island stations first, each at its own depth,
        // for the lines to run on from either side; over mapped ground only,
        // where the real lines are in their tunnels.
        var islands: [Int: DemoRealLines.Island] = [:]
        if wantsIslands, world.ground.isMapped {
            for number in planned.routes.indices where planned.host(of: number) == nil {
                islands[number] = layDemoIsland(of: planned.routes[number], frame: frame)
            }
        }
        // The line of a route whose track another runs on is made once that
        // one's turnout is laid: GameCore does not cut track a line runs on.
        var held: (number: Int, calling: [StationID])?
        func add(_ number: Int, calling: [StationID]) {
            if calling.count >= 2, addDemoLine(planned.routes[number], calling: calling) { lines += 1 }
        }
        func addHeld() {
            guard let host = held else { return }
            held = nil
            add(host.number, calling: host.calling)
        }
        for (number, route) in planned.routes.enumerated() {
            if let host = held, planned.host(of: number) != host.number { addHeld() }
            // Its real tunnels and viaducts.
            let carried = railways.structures?.stretches(along: route.path, frame: frame, system: route.system.id) ?? []
            var calling: [StationID] = []
            var joint: DemoRealLines.Joint?
            func endLine() {
                guard !calling.isEmpty else { return }
                if islands[number] != nil || held != nil { layDemoEndCrossovers(of: route, calling: calling) }
                if let island = islands[number], calling.contains(island.station), planned.routes.indices.contains(where: { planned.host(of: $0) == number }) {
                    held = (number, calling)
                } else {
                    addHeld()
                    add(number, calling: calling)
                }
                calling = []
            }
            // A run from the first station on. Where the track stops short,
            // it stops at the last station it reached and the next run goes
            // on from there, at another level where it must, the same line
            // calling at both; where it cannot, another run from the first
            // station it missed. Decision 1823: `onto` an island station's
            // track, where the last run ends.
            func lay(_ stops: [DemoRealLines.Stop], before: Int = 0, onto island: DemoRealLines.Island? = nil) async {
                var index = 0, met = false
                while island == nil ? index < stops.count - (joint == nil ? 1 : 0) : !met {
                    let run = Array(stops[index...])
                    let laid = await layDemoRun(run, of: route, carried: carried, after: joint, onto: island)
                    met = laid.met
                    if let stopped = joint, laid.reached == 0, !met {
                        // Not on from there: the track as far as it went, and a
                        // run of its own from the station it missed.
                        layDemoRest(of: stopped)
                        joint = nil
                        endLine()
                        if run.isEmpty { break }
                        continue
                    }
                    stations += laid.stations.count
                    calling += laid.stations
                    joint = laid.joint
                    if joint == nil, !met { endLine() }
                    if run.isEmpty { break }
                    index += max(1, laid.reached)
                    demoRealLinesProgress = DemoRealLines.Progress(done: min(done + before + index, total), total: total)
                    await Task.yield()
                }
            }
            if let island = islands[number] {
                await lay(Array(route.stops[..<island.stop]), onto: island)
                stations += 1
                calling.append(island.station)
                joint = DemoRealLines.Joint(along: island.along.upperBound, anchor: .node(island.end), rest: [], double: true, side: island.side)
                let after = Array(route.stops[(island.stop + 1)...])
                if after.isEmpty {
                    // The track runs on past it, as past any end platform.
                    _ = await layDemoRun([], of: route, carried: carried, after: joint)
                } else {
                    await lay(after, before: island.stop + 1)
                }
            } else if let host = held, planned.host(of: number) == host.number,
                      let shared = demoShared(route, with: host.calling) {
                stations += shared.calling.count
                calling = shared.calling
                let after = Array(route.stops[shared.stops...])
                if !after.isEmpty {
                    joint = layDemoTurnout(of: route, from: planned.routes[host.number], side: islands[host.number]?.side)
                    if joint == nil { endLine() }
                    await lay(after, before: shared.stops)
                }
            } else {
                await lay(route.stops)
            }
            endLine()
            done += route.stops.count
        }
        addHeld()
        let outcome = DemoRealLines.Outcome(
            lines: lines, stations: stations, missed: max(0, total - stations), trafficControlOff: controlled && !world.isTrafficControlEnabled
        )
        message = StatusMessage(kind: lines > 0 ? .success : .failure, text: Self.demoRealLinesText(outcome, in: language))
        return outcome
    }

    /// What the message says after laying.
    static func demoRealLinesText(_ outcome: DemoRealLines.Outcome, in language: DisplayLanguage) -> String {
        var text = language.text(
            "Laid \(outcome.lines) real \(outcome.lines == 1 ? "line" : "lines") with \(outcome.stations) stations; the trains are running.",
            "鋪好 \(outcome.lines) 條真實路線、\(outcome.stations) 個車站，列車已開始行駛。"
        )
        if outcome.lines == 0 {
            text = language.text("No real line could be laid here.", "這裡鋪不了真實路線。")
        }
        if outcome.missed > 0 {
            text += language.text(
                " \(outcome.missed) \(outcome.missed == 1 ? "station was" : "stations were") left out where the track could not go.",
                "有 \(outcome.missed) 個車站因為軌道鋪不過去而略過。"
            )
        }
        if outcome.trafficControlOff {
            text += language.text(
                " Traffic control is off, so each line's trains set off one after another.",
                "交通控制已關閉，讓每條路線的列車依序發車。"
            )
        }
        return text
    }

    /// Lays `run`'s track along `route` from its first platform to its
    /// last as one traced command, as far as GameCore builds it, and a
    /// platform at each station it reaches; or, `after` a station a run
    /// stopped at, from that station's platform on. Returns the stations
    /// with a platform, in order, how many stations of `run` the track
    /// reached, and, where it stopped short of the last, the end of the last
    /// station's platform it stopped at, for the next run to go on from.
    /// Decision 1823: `onto` an island station's track, which it is to end
    /// on (`met`), and with no stations the track between only.
    private func layDemoRun(
        _ run: [DemoRealLines.Stop], of route: DemoRealLines.Route, carried: [TrackRise.Carried], after joint: DemoRealLines.Joint?, onto island: DemoRealLines.Island? = nil
    ) async -> (stations: [StationID], reached: Int, joint: DemoRealLines.Joint?, met: Bool) {
        guard let first = run.first?.platform.lowerBound ?? joint?.along ?? island?.along.lowerBound,
              let last = run.last?.platform.upperBound ?? joint?.along ?? island?.along.lowerBound else { return ([], 0, nil, false) }
        let path = route.path
        // On past the end platforms, for the crossovers there.
        let lower = joint?.along ?? max(0, first - DemoRealLines.runOn)
        let upper = island?.along.lowerBound ?? min(path.length, last + DemoRealLines.runOn)
        guard upper > lower else { return ([], 0, nil, false) }
        let way = [joint?.lead].compactMap { $0 } + path.points(from: lower, to: upper)
        let start = joint?.anchor ?? NetworkAnchor.point(path.point(at: lower).plan)
        let end = island.map { NetworkAnchor.node($0.start) } ?? NetworkAnchor.point(path.point(at: upper).plan)
        let spans = run.map { (path.point(at: $0.platform.lowerBound), path.point(at: $0.platform.upperBound)) }
        // As the real line is or, where it would cross another line laid,
        // deeper or higher, as this stretch of it mostly runs: at the first
        // level the track reaches every station at, or the one it reaches
        // most at.
        func length(_ kind: RealRailStructures.Kind) -> Double {
            carried.filter { $0.kind == kind }.reduce(0) { $0 + max(0, min($1.range.upperBound, upper) - max($1.range.lowerBound, lower)) }
        }
        let heights = DemoRealLines.levels(underground: length(.tunnel) > max(length(.bridge), (upper - lower) / 2))
        // Decision 1823: and, where it is to end on an island station's
        // track, comes to it.
        var best: (plan: TracePlan, reached: Int, met: Bool, height: Int64)?
        for height in heights {
            networkHeight = height
            guard let plan = tracePlan(from: start, to: end, along: way, platforms: spans, system: route.system.id),
                  plan.buildable > 0 else { continue }
            // How many stations the track reaches: their platforms all built.
            let reached = plan.platformStretches.prefix { $0.map { $0 < plan.buildable } ?? false }.count
            let met = island != nil && reached == run.count && plan.buildable == plan.stretches.count
            if (reached, met ? 1 : 0) > best.map({ ($0.reached, $0.met ? 1 : 0) }) ?? (-1, 0) { best = (plan, reached, met, height) }
            if reached == run.count, met || island == nil { break }
            await Task.yield()
        }
        guard let best, best.reached > 0 || joint == nil || best.met || (run.isEmpty && island == nil) else { return ([], joint == nil ? 1 : 0, nil, false) }
        let plan = best.plan, reached = best.reached
        // Where the track stops short of the last station, as far as the
        // last station it reached: the next run goes on from there.
        var built = Array(plan.stretches.prefix(plan.buildable))
        var stopsShort = false
        if reached > 0, reached < run.count || (island != nil && !best.met), let index = plan.platformStretches[reached - 1] {
            built = Array(plan.stretches.prefix(index + 1))
            stopsShort = true
        }
        let double = route.system.id == Self.traSystem
            ? realDoubleTrack(along: built) ?? true
            : DemoRealLines.isDouble(system: route.system.id)
        // Decision 2379: a TRA line's on the side its real second track is on,
        // and the runs that go on from this one on the same side.
        var side = joint?.side ?? island?.side
        if side == nil, double, route.system.id == Self.traSystem {
            side = realSecondTrackSide(along: built) ?? networkDoubleSide
        }
        // The stretches at platforms with the second track further off.
        var apart: [Int: Double] = [:]
        for (stop, index) in zip(run.prefix(reached), plan.platformStretches) where double {
            if let index { apart[index] = DemoRealLines.traTrackSpacings["\(route.lineKey)|\(stop.chinese)"] }
        }
        networkHeight = best.height
        do throws(GameError) {
            // A second track on either side, a crossover at each end so a
            // train turns back onto the other track (decision 247's, which
            // the tool lays only where it joins track); where GameCore
            // refuses it on both, double where it can be and single where
            // it cannot.
            if !double {
                try performCommand(.buildTrackChain(built))
            } else if let command = demoDouble(built, on: side, apart: apart) {
                try performCommand(command)
            } else {
                try layDemoDouble(built, on: side, apart: apart)
            }
        } catch {
            return ([], joint == nil ? max(1, reached) : 0, nil, false)
        }
        await Task.yield()

        var stations: [StationID] = []
        for (stop, index) in zip(run.prefix(reached), plan.platformStretches) {
            guard let index else { continue }
            let stretch = built[index]
            let middle = route.path.point(at: (stop.platform.lowerBound + stop.platform.upperBound) / 2)
            guard let edge = demoEdge(from: stretch.from.plan, to: stretch.to.plan)
                ?? demoEdge(through: middle.plan, at: (stretch.from.z + stretch.to.z) / 2) else { continue }
            if let station = addDemoPlatform(on: edge, named: stop.chinese, of: route, apart: apart[index]) {
                stations.append(station)
            }
        }
        var next: DemoRealLines.Joint?
        if stopsShort, let stretch = built.last, let node = world.trackNode(at: stretch.to, within: DoubleTrack.joinReach) {
            next = DemoRealLines.Joint(
                along: run[reached - 1].platform.upperBound, anchor: .node(node.id),
                rest: Array(plan.stretches[built.count..<plan.buildable]), double: double, side: side
            )
        }
        return (stations, joint == nil ? max(1, reached) : reached, next, best.met)
    }

    /// The track a run stopped short at was traced on to beyond the station
    /// it stopped at, laid on from that station where the next run cannot
    /// go on from there.
    private func layDemoRest(of joint: DemoRealLines.Joint) {
        var rest = joint.rest
        guard !rest.isEmpty, case .node(let node) = joint.anchor, world.network.node(node) != nil else { return }
        rest[0] = rest[0].starting(at: node)
        if joint.double {
            try? layDemoDouble(rest, on: joint.side)
        } else {
            _ = try? performCommand(.buildTrackChain(rest))
        }
    }

    /// `built` as double track where GameCore takes a second track beside
    /// it and single where it does not (decision 401's sequel): the whole
    /// of it tried first, then each half, down to pieces of
    /// ``DemoRealLines/shortestDoublePiece``, one command each, a crossover
    /// at each end of a double piece so trains pass the single one.
    private func layDemoDouble(
        _ built: [PlayerCommand.TrackStretch], on side: PlatformTrackSide? = nil, apart: [Int: Double] = [:]
    ) throws(GameError) {
        func length(_ range: Range<Int>) -> Double {
            built[range].reduce(0) { $0 + (TrackGeometry(from: $1.from, to: $1.to, curve: $1.curve).map { Double($0.length) } ?? 0) }
        }
        var pieces = [built.indices]
        while let range = pieces.first {
            pieces.removeFirst()
            var piece = Array(built[range])
            // A piece after the first goes on from the node the one before
            // ended at.
            if range.lowerBound > 0, let node = world.trackNode(at: piece[0].from, within: DoubleTrack.joinReach) {
                piece[0] = piece[0].starting(at: node.id)
            }
            let wide = Dictionary(uniqueKeysWithValues: apart.filter { range.contains($0.key) }.map { ($0.key - range.lowerBound, $0.value) })
            if let double = demoDouble(piece, on: side, apart: wide), (try? performCommand(double)) != nil { continue }
            if range.count >= 2, length(range) >= 2 * DemoRealLines.shortestDoublePiece {
                let middle = range.lowerBound + range.count / 2
                pieces.insert(contentsOf: [range.lowerBound..<middle, middle..<range.upperBound], at: 0)
                continue
            }
            try performCommand(.buildTrackChain(piece))
        }
    }

    /// `built` with a second track beside it, on either side, and a
    /// crossover at each end; `nil` where GameCore refuses it on both.
    /// Decision 1823: `side` first, where given; decision 2379: there with
    /// the stretches in `apart` that far off, if GameCore takes it.
    private func demoDouble(_ built: [PlayerCommand.TrackStretch], on side: PlatformTrackSide? = nil, apart: [Int: Double] = [:]) -> PlayerCommand? {
        let first = side ?? networkDoubleSide
        for (side, apart) in [(first, apart), (first, [:]), (first == .left ? .right : .left, [:])].dropFirst(apart.isEmpty ? 1 : 0) {
            guard let beside = parallelChain(beside: built.map(ChainSegment.init), side: side, in: world),
                  let parallel = Self.widened(beside, side: side, to: apart),
                  let found = try? planDoubleChain(main: built, run: [], parallel: parallel, platforms: [], wantsCrossover: (true, true), in: world)
            else { continue }
            return found.command
        }
        return nil
    }

    /// Decision 2379: the second track `parallel`, on `side`, with each
    /// stretch in `apart` moved out until it is that far from the first, with
    /// the one before and the one after it (a real platform is longer than the
    /// game's), and the next ones easing out and back in: moving a curve's end
    /// and the control point there together keeps the way it runs at both
    /// ends. The chain's own ends stay where they are, joined to the track
    /// there. `nil` where one cannot be drawn.
    static func widened(_ parallel: [PlayerCommand.TrackStretch], side: PlatformTrackSide, to apart: [Int: Double]) -> [PlayerCommand.TrackStretch]? {
        var moved = Array(repeating: (x: Int64(0), y: Int64(0)), count: parallel.count + 1)
        for (index, spacing) in apart where index > 0 && index < parallel.count - 1 {
            let stretch = parallel[index], way = (WorldVector(stretch.to.plan) - WorldVector(stretch.from.plan)).unit
            let out = way.normal * ((side == .right ? 1 : -1) * (spacing - Double(DoubleTrack.spacing)))
            for node in max(1, index - 1)...min(parallel.count - 1, index + 2) {
                moved[node] = (Int64(out.x.rounded()), Int64(out.y.rounded()))
            }
        }
        var stretches = parallel
        for (index, stretch) in parallel.enumerated() where moved[index] != (0, 0) || moved[index + 1] != (0, 0) {
            func plan(_ point: PlanPoint, _ by: (x: Int64, y: Int64)) -> PlanPoint { PlanPoint(x: point.x + by.x, y: point.y + by.y) }
            func place(_ point: WorldCoordinate, _ by: (x: Int64, y: Int64)) -> WorldCoordinate { WorldCoordinate(x: point.x + by.x, y: point.y + by.y, z: point.z) }
            let a = moved[index], b = moved[index + 1], from = place(stretch.from, a), to = place(stretch.to, b)
            let curve: TrackCurve
            switch stretch.curve {
            case .straight where a == b: curve = .straight
            case .straight:
                let start = WorldVector(stretch.from.plan), third = (WorldVector(stretch.to.plan) - start) * (1.0 / 3)
                curve = .cubic(plan((start + third).plan, a), plan((start + third * 2).plan, b))
            case .cubic(let first, let second): curve = .cubic(plan(first, a), plan(second, b))
            }
            guard let geometry = TrackGeometry(from: from, to: to, curve: curve, profile: stretch.profile) else { return nil }
            stretches[index] = PlayerCommand.TrackStretch(
                start: a == (0, 0) ? stretch.start : .point(from.plan), end: b == (0, 0) ? stretch.end : .point(to.plan), from: from, to: to,
                curve: curve, profile: stretch.profile, structure: stretch.structure,
                ground: [from.plan, to.plan] + NetworkBuilding.surveyedPoints(of: geometry),
                mountain: stretch.mountain, system: stretch.system, gauge: stretch.gauge
            )
        }
        return stretches
    }

    /// The edge of the network from the node at `a` to the node at `b`
    /// (either way round).
    private func demoEdge(from a: PlanPoint, to b: PlanPoint) -> TrackEdge? {
        let network = world.network
        func near(_ node: TrackNodeID, _ point: PlanPoint) -> Bool {
            guard let position = network.node(node)?.position.plan else { return false }
            return abs(position.x - point.x) <= 1 && abs(position.y - point.y) <= 1
        }
        return network.edges.last { edge in
            (near(edge.from, a) && near(edge.to, b)) || (near(edge.from, b) && near(edge.to, a))
        }
    }

    /// The edge of the network through `point` at about `height`: the
    /// platform's, where a crossover at the end of a run has split the
    /// stretch it was laid as.
    private func demoEdge(through point: PlanPoint, at height: Int64) -> TrackEdge? {
        let metre = WorldCoordinate.unitsPerMetre
        return world.network.edges.first { edge in
            guard let found = world.nearestPoint(onEdge: edge.id, to: point),
                  let location = world.trackGeometry(of: edge.id)?.location(at: found.distance).position else { return false }
            return abs(location.x - point.x) <= metre && abs(location.y - point.y) <= metre && abs(location.z - height) <= 4 * metre
        }
    }

    /// A platform the whole of `edge`, levelled where it climbs, with one
    /// beside it on a second track (decision 285), of the station of the
    /// game named as the real one within 450 m, or a new one. Returns the
    /// station; `nil` where GameCore refuses it. Decision 2379: the second
    /// track `apart` from it, where that is further than the tool lays one.
    private func addDemoPlatform(on edge: TrackEdge, named chinese: String, of route: DemoRealLines.Route, apart: Double? = nil) -> StationID? {
        let stretch = (edge: edge.id, start: Int64(0), end: edge.length)
        guard let geometry = world.trackGeometry(of: edge.id) else { return nil }
        var levelling: PlatformLevelling?
        if platformGrade(of: stretch) != nil, case .success(let found) = platformLevelling(of: edge.id, from: 0, to: edge.length, in: world) {
            levelling = found
        }
        var middle = geometry.location(at: edge.length / 2).position.plan
        if let levelling, let level = Self.platformMiddle(levelling) { middle = level }
        let station = demoStation(named: chinese, at: middle, of: route)
        // On both tracks even at the end of a run, where the crossover
        // beyond the platform joins them (DEMO-KRTC, 2026-11-12): a train
        // back on the second track calls there and turns round on it.
        for beside in [besidePlatform(of: stretch, joined: true) ?? apart.flatMap { demoBeside(edge, apart: $0) }, nil] {
            let addition = PlayerCommand.PlatformAddition(
                edge: edge.id, start: 0, end: edge.length, station: station, levelling: levelling, beside: beside
            )
            if let outcome = try? performCommand(.addPlatform(addition)), let id = outcome.station?.id { return id }
            if beside == nil { break }
        }
        return nil
    }

    /// Decision 2379: a platform the whole of the track beside `edge` that is
    /// `apart` from it, levelled where it climbs.
    private func demoBeside(_ edge: TrackEdge, apart: Double) -> PlayerCommand.BesidePlatform? {
        guard let middle = world.trackGeometry(of: edge.id)?.location(at: edge.length / 2) else { return nil }
        for side in PlatformTrackSide.allCases {
            let place = DoubleTrack.beside(middle.position, way: middle.direction, side: side, distance: Int64(apart.rounded()))
            guard let other = demoEdge(through: place.plan, at: place.z), other.id != edge.id else { continue }
            var levelling: PlatformLevelling?
            if platformGrade(of: (other.id, 0, other.length)) != nil {
                guard case .success(let found) = platformLevelling(of: other.id, from: 0, to: other.length, in: world) else { continue }
                levelling = found
            }
            return PlayerCommand.BesidePlatform(edge: other.id, start: 0, end: other.length, levelling: levelling)
        }
        return nil
    }

    /// The name in the game of the real station `chinese` of `route`.
    private func demoStationName(_ chinese: String, of route: DemoRealLines.Route) -> String {
        railways?.stations.first { $0.id == "\(route.system.id)|\(chinese)" }?.name(in: language) ?? chinese
    }

    /// The station of the game named as the real one within 450 m of
    /// `middle`, or a new one there.
    private func demoStation(named chinese: String, at middle: PlanPoint, of route: DemoRealLines.Route) -> PlayerCommand.PlatformStation {
        let name = demoStationName(chinese, of: route)
        let reach = Double(Self.realSectionReach)
        let existing = world.stations.first { station in
            station.name == name
                && (WorldVector(station.location) - WorldVector(middle)).length <= reach
        }
        return existing.map { .existing($0.id) } ?? .new(name: name, at: middle, demand: newStationDemand(at: middle))
    }

    /// Decision 1823: lays the stretch of `route` through its island station
    /// (``DemoRealLines/islandSpacings``), level at the depth the station's
    /// storeys give it, its two tracks as far either side of the real line's
    /// centre line, so its platforms are where the real ones are. Either side
    /// of the platforms the tracks draw together over as much track as a
    /// platform track's turnout takes (``PlatformTrackLayout/reach``). `nil`,
    /// nothing laid, where the route has none or GameCore refuses it: the
    /// station is then laid as any other.
    private func layDemoIsland(of route: DemoRealLines.Route, frame: RealWorldFrame) -> DemoRealLines.Island? {
        for (index, stop) in route.stops.enumerated() {
            guard let spacing = DemoRealLines.islandSpacings["\(route.lineKey)|\(stop.chinese)"],
                  let storey = RealLineLaying.minquanWestStorey(line: DemoRealLines.realLine(ofKey: route.lineKey), at: stop.chinese, frame: frame) else { continue }
            let path = route.path, taper = max(50 * DemoRealLines.metre, 8 * spacing)
            let alongs = [stop.platform.lowerBound - taper, stop.platform.lowerBound, stop.platform.upperBound, stop.platform.upperBound + taper]
            guard alongs[0] >= 0, alongs[3] <= path.length else { return nil }
            var draft = world
            try? draft.readGround(under: storey.stations.map(\.plan), from: heights)
            guard let ground = storey.stations.compactMap({ draft.groundHeight(at: $0.plan) }).max() else { return nil }
            let height = Int64((Double(ground) + storey.over).rounded())
            // A track through the four places, `aside` to the right of the
            // centre line at each.
            func track(_ aside: [Double]) -> [PlayerCommand.TrackStretch]? {
                let nodes = zip(alongs, aside).map { (path.point(at: $0) + path.tangent(at: $0).normal * $1).coordinate(z: height) }
                let ways = alongs.map { along -> PlanVector in
                    let way = path.tangent(at: along)
                    return PlanVector(dx: Int64((way.x * 1_048_576).rounded()), dy: Int64((way.y * 1_048_576).rounded()))
                }
                var stretches: [PlayerCommand.TrackStretch] = []
                for piece in 0..<3 {
                    let from = nodes[piece], to = nodes[piece + 1]
                    guard let curve = NetworkBuilding.curve(from: from.plan, leaving: ways[piece], to: to.plan, leaving: ways[piece + 1].reversed),
                          let geometry = TrackGeometry(from: from, to: to, curve: curve) else { return nil }
                    stretches.append(PlayerCommand.TrackStretch(
                        start: .point(from.plan), end: .point(to.plan), from: from, to: to, curve: curve, profile: .uniform, structure: .tunnel,
                        ground: [from.plan, to.plan] + NetworkBuilding.surveyedPoints(of: geometry), gauge: networkGauge ?? TrackGauge.ofRealLine(route.system.id)
                    ))
                }
                return stretches
            }
            for side in [networkDoubleSide, networkDoubleSide == .left ? .right : .left] {
                let right: Double = side == .right ? 1 : -1, beside = right * Double(DoubleTrack.spacing), half = right * spacing / 2
                guard let first = track([0, -half, -half, 0]), let second = track([beside, half, half, beside]),
                      (try? performCommand(.buildDoubleTrackChain(main: first, parallel: second, platforms: [], crossovers: []))) != nil else { continue }
                guard let start = world.trackNode(at: first[0].from, within: DoubleTrack.joinReach),
                      let end = world.trackNode(at: first[2].to, within: DoubleTrack.joinReach),
                      let edge = demoEdge(from: first[1].from.plan, to: first[1].to.plan),
                      let other = demoEdge(from: second[1].from.plan, to: second[1].to.plan) else { return nil }
                let middle = path.point(at: (stop.platform.lowerBound + stop.platform.upperBound) / 2).plan
                let addition = PlayerCommand.PlatformAddition(
                    edge: edge.id, start: 0, end: edge.length, station: demoStation(named: stop.chinese, at: middle, of: route),
                    beside: PlayerCommand.BesidePlatform(edge: other.id, start: 0, end: other.length, levelling: nil)
                )
                guard let station = (try? performCommand(.addPlatform(addition)))?.station?.id else { return nil }
                return DemoRealLines.Island(stop: index, station: station, along: alongs[0]...alongs[3], start: start.id, end: end.id, side: side)
            }
            return nil
        }
        return nil
    }

    /// Decision 1823: how many of `route`'s stops are on the track it shares
    /// (``SharedCorridorSpec/xinzhuangOnLuzhou``), and those of them among
    /// `calling`, the stations the other line calls at; `nil` where the last
    /// of them is not, so its track does not come to where the two part.
    private func demoShared(_ route: DemoRealLines.Route, with calling: [StationID]) -> (stops: Int, calling: [StationID])? {
        guard case .tracesMeet(let past, _) = SharedCorridorSpec.xinzhuangOnLuzhou.diverge else { return nil }
        let stops = route.stops.firstIndex { $0.chinese == past }.map { $0 + 1 } ?? route.stops.count
        let shared = route.stops.prefix(stops).map { stop -> StationID? in
            let name = demoStationName(stop.chinese, of: route)
            return calling.first { world.station(id: $0)?.name == name }
        }
        guard let last = shared.last, last != nil else { return nil }
        return (stops, shared.compactMap { $0 })
    }

    /// Decision 1823: where `route` leaves the track of `host` it runs on
    /// (``SharedCorridorSpec/xinzhuangOnLuzhou``): a turnout off the nearer
    /// of the host's two tracks where the two drawn ways part, and before it
    /// a crossover, so its trains reach either track. Its own way begins
    /// where the two are 20 m apart. Where the host's last station in view
    /// is before that, its track ends short of there, its second track on
    /// `side`, and the route goes on from its end. `nil` where neither is.
    private func layDemoTurnout(of route: DemoRealLines.Route, from host: DemoRealLines.Route, side: PlatformTrackSide?) -> DemoRealLines.Joint? {
        func drawn(_ route: DemoRealLines.Route) -> DrawnLine {
            DrawnLine(path: route.path, stops: route.stops.map { ($0.chinese, route.path.point(at: $0.along)) })
        }
        let metre = DemoRealLines.metre
        let clear = (route.stops.first.map { $0.platform.upperBound - $0.platform.lowerBound } ?? 0) / 2 + DemoRealLines.platformGap
        guard let place = SharedCorridor.solve(.xinzhuangOnLuzhou, line: drawn(route), host: drawn(host), reach: metre, clear: clear).diverge,
              let last = host.stops.last else { return nil }
        let hostEnd = min(host.path.length, last.platform.upperBound + DemoRealLines.runOn)
        if hostEnd < place.hostAlong {
            let end = host.path.point(at: hostEnd)
            guard let node = world.network.nodes.first(where: { $0.ends.count == 1 && (WorldVector($0.position.plan) - end).length <= Double(DoubleTrack.joinReach) }) else { return nil }
            return DemoRealLines.Joint(along: route.path.nearest(end).along, anchor: .node(node.id), rest: [], double: true, side: side)
        }
        guard let along = stride(from: place.lineAlong, to: route.path.length, by: 10 * metre).first(where: {
                  host.path.nearest(route.path.point(at: $0)).away >= 20 * metre
              }) else { return nil }
        // Which side of the host's way it goes off to.
        let out = route.path.point(at: along)
        let away = out - host.path.point(at: host.path.nearest(out).along)
        let right = away.dot(host.path.tangent(at: host.path.nearest(out).along).normal) > 0
        layDemoCrossover(along: host.path, onto: right, before: place.hostAlong, back: true)
        guard let turnout = demoTrack(along: host.path, right: right, at: place.hostAlong), let at = world.position(of: .track(turnout), height: 0) else { return nil }
        return DemoRealLines.Joint(along: along, anchor: .track(turnout), rest: [], double: true, side: right ? .right : .left, lead: WorldVector(at.plan))
    }

    /// The track of a double one laid along `path` that is on its `right`
    /// (else its left) at `along` it.
    private func demoTrack(along path: WorldPath, right: Bool, at along: Double) -> NetworkEdgePoint? {
        let aside = path.tangent(at: along).normal * ((right ? 1 : -1) * 8 * DemoRealLines.metre)
        return world.trackEdgePoint(near: (path.point(at: along) + aside).plan, within: Int64(9 * DemoRealLines.metre))
    }

    /// Decision 1823: a crossover between the two tracks along `path`, onto
    /// the one on its `right` (else its left) a little `before` the place a
    /// train is to be on that one, coming along the path or, not `back`,
    /// against it; further off where GameCore refuses it. None where it
    /// refuses all.
    private func layDemoCrossover(along path: WorldPath, onto right: Bool, before place: Double, back: Bool) {
        let way: Double = back ? -1 : 1
        for step in 0..<DoubleTrack.crossoverTries {
            let near = place + way * Double(DoubleTrack.crossoverMargin + Int64(step) * DoubleTrack.crossoverStep)
            guard let onto = demoTrack(along: path, right: right, at: near).flatMap({ world.position(of: .track($0), height: 0) }),
                  let off = demoTrack(along: path, right: !right, at: near + way * Double(DoubleTrack.crossoverReach)).flatMap({ world.position(of: .track($0), height: 0) }),
                  let crossover = crossoverStretch(from: onto, to: off, in: world) else { continue }
            if (try? performCommand(.buildTrackChain([crossover]))) != nil { return }
        }
    }

    /// Decision 1823: where `route`'s way ends so near its end station that
    /// the crossover past the platforms cut into one, and the station has a
    /// platform on one track only, a crossover before it too, as many a real
    /// end station has: a train on the other track then gets to it.
    private func layDemoEndCrossovers(of route: DemoRealLines.Route, calling: [StationID]) {
        guard calling.count >= 2 else { return }
        for (id, back) in [(calling[0], false), (calling[calling.count - 1], true)] {
            let platforms = world.network.platforms(of: id)
            guard platforms.count == 1, let name = world.station(id: id)?.name,
                  let platform = route.stops.first(where: { demoStationName($0.chinese, of: route) == name })?.platform else { continue }
            // The platform's middle: a station where the drawn way ends has
            // its place at the platform's far end.
            let middle = (platform.lowerBound + platform.upperBound) / 2
            guard let right = [true, false].first(where: { demoTrack(along: route.path, right: $0, at: middle)?.edge == platforms[0].edge }),
                  demoTrack(along: route.path, right: !right, at: middle)?.edge != platforms[0].edge else { continue }
            layDemoCrossover(along: route.path, onto: right, before: back ? platform.lowerBound : platform.upperBound, back: back)
        }
    }

    /// A line of the game calling at `stations`, named after the real line,
    /// in its colour, with trains every few minutes: the real line's peak
    /// headway where the data has it. Whether the line was made.
    private func addDemoLine(_ route: DemoRealLines.Route, calling stations: [StationID]) -> Bool {
        let real = realLine(calling: stations)
        let targets = real.flatMap { realTargetHeadways(of: $0.line, inSystem: $0.system) }
        let headway = targets?.peak ?? DemoRealLines.headway(ofSystem: route.system.id)
        let ends = [stations.first, stations.last].compactMap { $0.flatMap { world.station(id: $0)?.name } }
        // Names only, each already in its language: nothing for a
        // translation table (decision 2615).
        let owner = language.base == .english
            ? route.system.name(in: language) : route.name.split(separator: "（").first.map(String.init) ?? route.name
        let name = "\(owner) \(ends.joined(separator: "–"))"
        guard let line = try? performCommand(.edit(.createLine(name: name, stops: stations, targets: targets))).line else { return false }
        linesLaidByTheDemo.insert(line.id)
        let color = route.color
        if let rgb = LineColor(rgb: Int(color.red) << 16 | Int(color.green) << 8 | Int(color.blue)) {
            _ = try? performCommand(.edit(.setLineColor(line.id, rgb)))
        }
        // Its own system's trains, where the game offers them here (not
        // in an era with types of its own): else the game's first car.
        let type = route.type.flatMap { world.offeredTrainTypes.contains($0) ? $0 : nil }
        _ = try? performCommand(.edit(.staffLine(line.id, headway: headway, type: type, cars: route.cars, language: language)))
        return true
    }
}
