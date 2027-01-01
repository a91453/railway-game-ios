import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 556: the Taoyuan Airport MRT on sale, bought with its two real
/// depots beside the line, Luzhu between Shanbi and Kengkou and Qingpu
/// between Hengshan and Linghang, the trains its timetable leaves overnight
/// at stations between its ends standing in them, and a crossover either
/// side of each station between its ends that a run starts or ends at
/// (its expresses turn at Airport Terminal 2, its shuttles at Terminal 1
/// and Huanbei).
@MainActor
final class TaoyuanAirportLineTests: XCTestCase {
    static let id = "tymc:A"

    // MARK: - Shared read-only bought session, Taiwan opening data, parallel pre-build, and teardown (decision 2547)

    private struct BoughtTaoyuan {
        let line: RealBranchLine
        let offer: RealLineOffer
        let acquired: Bool
        let message: String?
        let session: GameSession
    }

    private struct TaiwanOpeningData: Sendable {
        let population: PopulationGrid?
        let places: PlaceGrid?
        let water: WaterGrid?
        let heights: HeightGrid?
        let coverage: CoverageGrid?
        let railways: RealRailways
    }

    private struct PreparedOpening: Sendable {
        let world: GameWorld
        let data: TaiwanOpeningData
    }

    private static var testsRun = 0
    private static var cachedRailways: RealRailways?
    private static var cachedHeights: HeightGrid?
    private static var realisticBought: BoughtTaoyuan?
    private static var startedTaoyuanOpening = false
    private static let openingPool = TestBuildPool<String, PreparedOpening>()

    override func setUp() async throws {
        Self.testsRun += 1
        // Pre-build the Taoyuan opening world on a worker thread only when
        // running multiple tests in this class (never on a cold single-test run).
        if Self.testsRun == 2, !Self.startedTaoyuanOpening {
            Self.startedTaoyuanOpening = true
            let anchor = try Self.cityAnchor("Taoyuan")
            let baseHeights = try Self.heights()
            let railways = try Self.railways()
            Self.openingPool.start("Taoyuan", ahead: true) { isCancelled in
                try Self.prepareOpening(anchor: anchor, baseHeights: baseHeights, railways: railways, isCancelled: isCancelled)
            }
        }
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            openingPool.end()
            startedTaoyuanOpening = false
            realisticBought = nil
            cachedHeights = nil
            cachedRailways = nil
            testsRun = 0
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func railways() throws -> RealRailways {
        if let cachedRailways { return cachedRailways }
        let loaded = try BundledRealData.railways()
        cachedRailways = loaded
        return loaded
    }

    private static func heights() throws -> HeightGrid {
        if let cachedHeights { return cachedHeights }
        let loaded = try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
        cachedHeights = loaded
        return loaded
    }

    /// Equivalent to `RealLineAcquisitionTests.game(round: Self.id, side: 1 << 22, heights: true, rules:)`
    /// reusing the class's cached railways and `taiwan_heights.dat`.
    private static func taoyuanGame(rules: NewGameRules) throws -> GameSession {
        let railways = try railways()
        let runs = try XCTUnwrap(railways.metroRuns[Self.id], Self.id)
        let stations = try runs.stops.map { try BundledRealData.station($0, in: "tymc") }
        let latitude = stations.map(\.coordinate.latitude).reduce(0, +) / Double(stations.count)
        let longitude = stations.map(\.coordinate.longitude).reduce(0, +) / Double(stations.count)
        let anchor = try XCTUnwrap(GeoAnchor(latitude: Int64((latitude * 10_000_000).rounded()), longitude: Int64((longitude * 10_000_000).rounded())))
        var world = GameWorld.newGame(anchor: anchor, bounds: try WorldBounds(width: 1 << 22, height: 1 << 22), balance: Money(100_000_000_000), rules: rules)
        try world.mapGround()
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = railways
        session.heights = try heights()
        return session.kept()
    }

    /// Realistic-rules Taoyuan Airport MRT purchase shared read-only across the
    /// four tests that inspect it without mutating `session` afterwards.
    private static func boughtRealistic() throws -> BoughtTaoyuan {
        if let realisticBought { return realisticBought }
        let session = try taoyuanGame(rules: .realistic)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id }, "on sale")
        let offer = session.realLineOffer(for: line)
        let acquired = session.acquireRealLine(offer)
        let message = session.message?.text
        let kept = session.kept()
        let result = BoughtTaoyuan(line: line, offer: offer, acquired: acquired, message: message, session: kept)
        realisticBought = result
        return result
    }

    /// Loads only the six Taiwan grids that ``opening(_:)`` passes into
    /// ``GameLauncher/newWorld(at:options:data:demo:)`` and `GameSession`,
    /// decoding the independent files in parallel and reusing cached heights
    /// and railways instead of loading all overseas map packs and bus libraries.
    nonisolated private static func loadTaiwanOpeningData(baseHeights: HeightGrid, railways: RealRailways) -> TaiwanOpeningData {
        final class Box: @unchecked Sendable {
            var population: PopulationGrid?
            var places: PlaceGrid?
            var water: WaterGrid?
            var coverage: CoverageGrid?
            var streetLevels: StreetLevelGrid?
        }
        let box = Box(), group = DispatchGroup()
        func run(_ work: @escaping @Sendable () -> Void) {
            group.enter()
            let thread = Thread {
                work()
                group.leave()
            }
            thread.stackSize = 8 << 20
            thread.start()
        }
        run {
            box.population = try? PopulationGrid(data: RealWorldDataLoadTests.file("taiwan_population", "json"))
        }
        run {
            var places = try? PlaceGrid(data: RealWorldDataLoadTests.file("taiwan_places", "json"))
            places?.noBuild = try? RealNoBuildLand(data: RealWorldDataLoadTests.file("taiwan_no_build", "json"))
            places?.noBuild?.registryHouses = try? RegistryHouses(data: RealWorldDataLoadTests.file("taiwan_registry_houses", "dat"))
            box.places = places
        }
        run {
            box.water = try? WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json"))
        }
        run {
            var coverage = try? CoverageGrid(data: RealWorldDataLoadTests.file("taiwan_coverage", "dat"))
            coverage?.landPrice = try? LandPriceGrid(data: RealWorldDataLoadTests.file("taiwan_land_price", "dat"))
            box.coverage = coverage
            box.streetLevels = (try? RealWorldDataLoadTests.file("taiwan_road_levels", "dat")).flatMap { try? StreetLevelGrid(data: $0) }
        }
        group.wait()
        var heights = baseHeights
        heights.streetLevels = box.streetLevels
        return TaiwanOpeningData(
            population: box.population,
            places: box.places,
            water: box.water,
            heights: heights,
            coverage: box.coverage,
            railways: railways
        )
    }

    private static func cityAnchor(_ name: String) throws -> GeoAnchor {
        let city = try XCTUnwrap(AcquisitionReportTests.cities.first { $0.name == name })
        return try XCTUnwrap(GeoAnchor(latitudeDegrees: city.latitude, longitudeDegrees: city.longitude))
    }

    nonisolated private static func prepareOpening(
        anchor: GeoAnchor, baseHeights: HeightGrid, railways: RealRailways, isCancelled: () -> Bool
    ) throws -> PreparedOpening {
        if isCancelled() { throw CancellationError() }
        let data = loadTaiwanOpeningData(baseHeights: baseHeights, railways: railways)
        if isCancelled() { throw CancellationError() }
        let world = GameLauncher.newWorld(at: anchor, options: NewGameOptions(), data: GameLauncher.NewWorldData(
            population: data.population, places: data.places, water: data.water, coverage: data.coverage, heights: data.heights
        ))
        return PreparedOpening(world: world, data: data)
    }

    private static func session(from prepared: PreparedOpening) -> GameSession {
        let session = GameSession(world: prepared.world, language: .english)
        session.population = prepared.data.population
        session.places = prepared.data.places
        session.water = prepared.data.water
        session.heights = prepared.data.heights
        session.coverage = prepared.data.coverage
        session.railways = prepared.data.railways
        return session.kept()
    }

    func testTheLineIsBoughtWithItsTwoRealDepots() throws {
        let result = try Self.boughtRealistic()
        let line = result.line
        XCTAssertEqual(line.cars, 4)
        let offer = result.offer
        let acquisition = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
        let depots = [acquisition.depot].compactMap(\.self) + (acquisition.moreDepots ?? [])
        XCTAssertEqual(depots.map(\.name), ["蘆竹機廠", "青埔機廠"])
        XCTAssertEqual(depots.map(\.platforms.count), [RealLineDepotSite.luzhu.sidings, RealLineDepotSite.qingpu.sidings])
        let runs = try XCTUnwrap(result.session.railways?.metroRuns[Self.id])
        XCTAssertEqual(acquisition.trains.count, runs.overnight.values.reduce(0, +))
        XCTAssertEqual(acquisition.trainType, .b)
        XCTAssertTrue(result.acquired, result.message ?? "")

        let world = result.session.world
        let bought = try XCTUnwrap(world.lines.first)
        let stations = world.stations.filter(\.isDepot)
        XCTAssertEqual(Set(stations.map(\.name)), ["蘆竹機廠", "青埔機廠"])
        XCTAssertEqual(Set(bought.depots), Set(stations.map(\.id)))
        // Overnight: those the real timetable leaves between the ends
        // stand in the depots, those at the ends at their platforms.
        let between = runs.overnight.filter { $0.key != runs.stops.first && $0.key != runs.stops.last }.values.reduce(0, +)
        let inDepots = world.trains.count { train in stations.contains { world.stationsStoppedAt(by: train.id).contains($0.id) } }
        XCTAssertEqual(inDepots, between)
    }

    /// Decision 605: its express runs pass the stations the real expresses
    /// do not stop at, and Chang Gung Memorial Hospital (A8), where every
    /// real overtake is, has a passing loop outside each track: four
    /// platforms, a train standing in either loop able to go on to the
    /// next station its way and none of the other stations between the
    /// ends laid otherwise than before.
    func testExpressesPassAndOvertakeAtChangGung() throws {
        let result = try Self.boughtRealistic()
        XCTAssertTrue(result.acquired, result.message ?? "")
        let world = result.session.world
        let bought = try XCTUnwrap(world.lines.first)
        func named(_ stop: Int) -> String { world.station(id: bought.stops[stop])?.name ?? "?" }
        let expresses = bought.runs.filter { !$0.passes.isEmpty }
        XCTAssertGreaterThan(expresses.count, 100)
        // TYMC-EXPRESS-B: those leaving from Chang Gung or Huanbei call at
        // the station after it too (`RealLineRuns.Run.lineRun`).
        let stopping = Set(expresses.filter { ["台北車站", "機場第二航廈站"].contains(named($0.from)) }.flatMap { run in bought.calls(of: run).map(named) })
        XCTAssertTrue(stopping.isSuperset(of: ["台北車站", "新北產業園區站", "長庚醫院站", "機場第一航廈站", "機場第二航廈站"]), "\(stopping)")
        XCTAssertEqual(stopping.subtracting(["高鐵桃園站", "環北站"]).count, 5, "a few on to Taoyuan HSR and Huanbei: \(stopping)")

        let changGung = try XCTUnwrap(bought.stops.firstIndex { world.station(id: $0)?.name == "長庚醫院站" })
        let platforms = world.network.platforms(of: bought.stops[changGung])
        XCTAssertEqual(platforms.count, 4)
        for stop in bought.stops.indices.dropFirst().dropLast() where stop != changGung {
            XCTAssertLessThanOrEqual(world.network.platforms(of: bought.stops[stop]).count, 3, named(stop))
        }
        // Each platform at Chang Gung leads on to a neighbour: the two
        // loops each to the station their track runs to.
        let length = try XCTUnwrap(world.trains.first).length
        var reached: [TrackEdgeID: Set<Int>] = [:]
        for berth in world.berths(of: bought.stops[changGung], length: length) {
            for next in [changGung - 1, changGung + 1] {
                var memo = GameWorld.PathMemo()
                if world.path(from: .onEdge(berth.traversal, offset: berth.offset), toStation: bought.stops[next], length: length, memo: &memo) != nil {
                    reached[berth.traversal.edge, default: []].insert(next)
                }
            }
        }
        XCTAssertEqual(Set(platforms.map(\.edge)), Set(reached.keys), "every platform leads on")
    }

    /// Decision 605 (TYMC-EXPRESS-B): every run leaving from a station
    /// between the ends (the expresses from Huanbei and Chang Gung among
    /// them) has a route the line names for its first leg, to the next
    /// station, so under traffic control a train whose own way out is
    /// held leaves by it (decisions 323, 570). Passing that station, the
    /// four expresses a day from Huanbei were never sent and the train
    /// that brought one there stood at its platform for good.
    func testARunLeavingBetweenTheEndsHasANamedFirstLeg() throws {
        let session = try Self.taoyuanGame(rules: .simple)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id }, "on sale")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        _ = session.kept()
        let world = session.world
        let bought = try XCTUnwrap(world.lines.first)
        func named(_ stop: Int) -> String { world.station(id: bought.stops[stop])?.name ?? "?" }
        let ends = [0, bought.stops.count - 1]
        var between = 0, expresses = 0
        var unnamed: Set<String> = []
        for run in bought.runs where !ends.contains(run.from) {
            between += 1
            if !run.passes.isEmpty { expresses += 1 }
            let calls = bought.calls(of: run)
            if !bought.routePreferences.contains(where: { $0.from == calls[0] && $0.to == calls[1] }) {
                unnamed.insert("\(named(calls[0]))→\(named(calls[1]))")
            }
        }
        XCTAssertGreaterThan(between, 0)
        XCTAssertGreaterThanOrEqual(expresses, 7, "the expresses from Huanbei and Chang Gung")
        XCTAssertEqual(unnamed, [])
    }

    /// Decision 605 (TYMC-EXPRESS-B): under a new game's rules (simple,
    /// traffic control on) the first morning's runs go out as they did
    /// before the expresses passed stations; printed: those that do not,
    /// and the trains standing half an hour at a station between the ends.
    /// With the expresses from Huanbei passing the next station, none of
    /// them were sent, none south of the airport after 07:20 (37 by noon),
    /// and 114 of the second day's 333 runs were lost.
    /// `TYMC_MORNING=1`, in release; `TYMC_MORNING_UNTIL=<minutes>` plays on.
    func testTheFirstMorningUnderANewGamesRules() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["TYMC_MORNING"] != nil else { throw XCTSkip("Set TYMC_MORNING=1 (release, a few minutes).") }
        let session = try RealLineAcquisitionTests.game(round: Self.id, side: 1 << 22, heights: true, rules: .simple)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id }, "on sale")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        var world = session.world
        XCTAssertTrue(world.isTrafficControlEnabled)
        world.setSpeed(.fast)
        let until = Int64(environment["TYMC_MORNING_UNTIL"] ?? "") ?? 12 * 60
        let day = world.clock.now.seconds / GameTime.secondsPerDay
        var standing: [TrainID: (station: StationID, since: Int64)] = [:]
        var longest: [String] = []
        func clock(_ seconds: Int64) -> String { String(format: "%02d:%02d", seconds % 86_400 / 3_600, seconds % 3_600 / 60) }
        var dumped = false
        while world.clock.now.seconds < day * GameTime.secondsPerDay + until * 60 {
            try world.advance(ticks: 1)
            let now = world.clock.now.seconds
            // With TYMC_STUCK_MIN=n, the trains of the first deadlock of n
            // or more (each one with TYMC_STUCK_ALL): where each stands,
            // where it is bound and its timetable.
            if let least = Int(environment["TYMC_STUCK_MIN"] ?? ""), !dumped || environment["TYMC_STUCK_ALL"] != nil {
                var memo = GameWorld.DirectionMemo()
                let stuck = world.deadlock(memo: &memo)
                if stuck.count >= least {
                    dumped = true
                    func name(_ id: StationID) -> String { world.station(id: id)?.name ?? "?" }
                    var text = "TYMC_STUCK \(clock(now)) \(stuck.count)\n"
                    for id in stuck.keys.sorted() {
                        guard let request = stuck[id], let train = world.train(id: id) else { continue }
                        let to: String = if case .travellingToStop(let s, _)? = request.candidate.execution { name(request.candidate.timetable[s].station) } else { "-" }
                        let edge: String = if case .onEdge(let t, _)? = train.position { "\(t.edge)" } else { "-" }
                        let platform = world.network.platforms.first { "\($0.edge)" == edge }.map { name($0.station) } ?? "line"
                        text += "  \(train.name) on \(edge) (\(platform)) exec \(String(describing: train.execution).prefix(40)) to \(to) via \(request.candidate.movement.edges.map { "\($0)" }.joined(separator: ",").suffix(160)) timetable \(train.timetable.map { "\(name($0.station))@\(clock($0.departure.seconds))" }.joined(separator: " ").prefix(200))\n"
                    }
                    print(text)
                }
            }
            for train in world.trains {
                guard let line = world.lines.first(where: { $0.trains.contains(train.id) }),
                      let at = world.stationsStoppedAt(by: train.id).first,
                      at != line.stops.first, at != line.stops.last, !line.depots.contains(at) else {
                    standing[train.id] = nil
                    continue
                }
                if standing[train.id]?.station != at { standing[train.id] = (at, now) }
                if let since = standing[train.id]?.since, now - since >= 30 * 60, now - since < 40 * 60 {
                    longest.append("\(train.name) at \(world.station(id: at)?.name ?? "?") since \(clock(since))")
                }
            }
        }
        let bought = try XCTUnwrap(world.lines.first)
        var missed: [Int] = []
        var names: [String] = []
        for played in day...(world.clock.now.seconds / GameTime.secondsPerDay) {
            let notSent = RunsNotSent.on(played, of: bought, at: world.clock.now)
            missed += notSent
            names += notSent.map { index in
                let run = bought.runs[index]
                let leaves = run.start(onDay: played) % GameTime.secondsPerDay
                return "\(played - day)d \(world.station(id: bought.stops[run.from])?.name ?? "?")→\(world.station(id: bought.stops[run.to])?.name ?? "?") \(clock(leaves))"
            }
        }
        print("TYMC_MORNING until \(until / 1_440)d \(clock(until * 60)): deadlocked now \(world.deadlockedTrains().count); \(missed.count) runs not sent \(names.prefix(12)); standing 30 min: \(Array(Set(longest)).sorted().prefix(12))")
        // Without the expresses passing (as on main) five of the morning's
        // runs went unsent, among them the first from Chang Gung.
        XCTAssertLessThanOrEqual(missed.count, 5, "runs not sent: \(names.prefix(12))")
    }

    /// Decision 564: its trains keep right, so its turn-back crossovers lie
    /// the other way round from a line keeping left. A train turned back at
    /// a station a run starts or ends at, on either of its tracks, reaches
    /// the platform its line names at the next station each way. Laid as
    /// for a line keeping left, a train run empty from the depot to Sanchong
    /// for its first run out had no way back onto its own track and met the
    /// first train in from Taishan head on at 06:04.
    func testATrainTurnedBackReachesItsOwnTrack() throws {
        let result = try Self.boughtRealistic()
        XCTAssertTrue(result.line.keepsRight)
        XCTAssertTrue(result.acquired, result.message ?? "")
        let world = result.session.world
        let bought = try XCTUnwrap(world.lines.first)
        let length = try XCTUnwrap(world.trains.first).length
        let last = bought.stops.count - 1
        let turning = Set(bought.runs.flatMap { [$0.from, $0.to] }).filter { $0 > 0 && $0 < last }
        XCTAssertFalse(turning.isEmpty)
        var checked = 0
        for stop in turning.sorted() {
            let here = bought.stops[stop]
            for preference in bought.routePreferences where preference.from == stop {
                let there = bought.stops[preference.to]
                let into = Set(world.berths(of: there, length: length).filter { $0.traversal.edge == preference.platform.edge })
                for berth in world.berths(of: here, length: length) {
                    var memo = GameWorld.PathMemo()
                    // Only a berth facing the next station: a train turned
                    // back there faces it.
                    guard world.path(from: .onEdge(berth.traversal, offset: berth.offset), toStation: there, length: length, memo: &memo) != nil else { continue }
                    XCTAssertNotNil(
                        world.path(from: .onEdge(berth.traversal, offset: berth.offset), toStation: there, length: length, eligible: into, memo: &memo),
                        "\(world.station(id: here)?.name ?? "?") \(berth.traversal) to \(world.station(id: there)?.name ?? "?")'s \(preference.platform.edge)"
                    )
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThan(checked, 0)
    }

    /// Decision 652: a train in from Airport Terminal 2 (A13) on the
    /// Taipei-bound track reaches Airport Terminal 1's (A12) other
    /// platform, the one the line names for the trains from Kengkou, over
    /// the crossover the other way beyond its turn-back one, so a shuttle
    /// from Huanbei that ends there stands clear of the Taipei-bound
    /// track. Laid with only the turn-back crossovers (decision 647), no
    /// way led there.
    func testATrainInFromTerminal2ReachesTerminal1sOtherPlatform() throws {
        let result = try Self.boughtRealistic()
        XCTAssertTrue(result.acquired, result.message ?? "")
        let world = result.session.world
        let bought = try XCTUnwrap(world.lines.first)
        let length = try XCTUnwrap(world.trains.first).length
        let names = bought.stops.map { world.station(id: $0)?.name }
        let t1 = try XCTUnwrap(names.firstIndex(of: "機場第一航廈站")), t2 = try XCTUnwrap(names.firstIndex(of: "機場第二航廈站"))
        // The line runs from its terminal: Terminal 2 before Terminal 1.
        XCTAssertEqual(t2 + 1, t1)
        let fromKengkou = try XCTUnwrap(bought.routePreferences.first { $0.from == t1 + 1 && $0.to == t1 }).platform
        let fromTerminal2 = try XCTUnwrap(bought.routePreferences.first { $0.from == t2 && $0.to == t1 }).platform
        XCTAssertNotEqual(fromKengkou.edge, fromTerminal2.edge)
        let towardsTaipei = try XCTUnwrap(bought.routePreferences.first { $0.from == t2 - 1 && $0.to == t2 }).platform
        let into = Set(world.berths(of: bought.stops[t1], length: length).filter { $0.traversal.edge == fromKengkou.edge })
        XCTAssertFalse(into.isEmpty)
        var checked = 0
        for berth in world.berths(of: bought.stops[t2], length: length) where berth.traversal.edge == towardsTaipei.edge {
            var memo = GameWorld.PathMemo()
            guard world.path(from: .onEdge(berth.traversal, offset: berth.offset), toStation: bought.stops[t1], length: length, memo: &memo) != nil else { continue }
            XCTAssertNotNil(
                world.path(from: .onEdge(berth.traversal, offset: berth.offset), toStation: bought.stops[t1], length: length, eligible: into, memo: &memo),
                "\(berth.traversal) to \(fromKengkou.edge)"
            )
            checked += 1
        }
        XCTAssertGreaterThan(checked, 0)
    }

    /// The real Taoyuan opening, its water read in: the line is offered.
    func testItIsOfferedOnTheTaoyuanOpening() throws {
        let session: GameSession
        if Self.startedTaoyuanOpening {
            session = Self.session(from: try Self.openingPool.take("Taoyuan"))
        } else {
            session = try Self.opening("Taoyuan")
        }
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id }, "on sale")
        let offer = session.realLineOffer(for: line)
        if offer.problem != nil, ProcessInfo.processInfo.environment["TYMC_DIAG"] != nil {
            let laid = session.realLineLaying.offer(for: line, raising: .viaducts)
            if let problem = laid.offer.problem, let acquisition = laid.laid {
                for depot in [acquisition.depot].compactMap(\.self) + (acquisition.moreDepots ?? []) {
                    print("TYMC_DIAG depot \(depot.name) pieces \(depot.platforms.map(\.piece))")
                }
                var probe = session.world.pricingCopy()
                let before = probe.network.edges.count
                do { _ = try session.buildStepByStep(acquisition, in: &probe, recording: false) } catch {
                    var built = probe.network.edges.count - before
                    for (index, piece) in acquisition.pieces.enumerated() {
                        if built < piece.curves.count {
                            let a = piece.nodes[built], b = piece.nodes[min(built + 1, piece.nodes.count - 1)]
                            print("TYMC_DIAG \(problem) \(error): piece \(index) of \(acquisition.pieces.count), edge \(built) of \(piece.curves.count), from \(a) to \(b), distances \(piece.distances[built])")
                            if case .trackConflict(let other) = error {
                                let mine = session.world.network.edge(other) == nil
                                let ends = probe.network.edge(other).flatMap { e in [e.from, e.to].compactMap { probe.network.node($0)?.position } }
                                print("TYMC_DIAG conflicting edge \(other): new with the line \(mine), ends \(ends ?? []), edges before \(before)")
                            }
                            break
                        }
                        built -= piece.curves.count
                    }
                }
            }
        }
        XCTAssertNil(offer.problem)
    }

    /// A new game on the real opening `name`, with the land, water and
    /// heights it reads, as ``WenhuLineTests`` opens Taipei.
    static func opening(_ name: String) throws -> GameSession {
        let anchor = try cityAnchor(name)
        let prepared = try prepareOpening(anchor: anchor, baseHeights: try heights(), railways: try railways(), isCancelled: { false })
        return session(from: prepared)
    }

    /// Where each train of a deadlock stands and what it is doing, the
    /// first time one forms, played minute by minute (`TYMC_DIAG=1`;
    /// `DEPOT_RETURN_SIMPLE` and `DEPOT_RETURN_CONTROLLED` as the depot
    /// report reads them). Only when asked. Decision 556 (continued):
    /// `TYMC_DIAG_SAVE=<file>` saves the world at minute
    /// `TYMC_DIAG_SAVE_AT` (360) and `TYMC_DIAG_LOAD=<file>` with
    /// `TYMC_DIAG_FROM=<minute>` plays on from it, in seconds rather than
    /// minutes; `TYMC_DIAG_UNTIL=<minute>` stops; `TYMC_DIAG_TRACK=2,11`
    /// prints those trains every minute with who holds their way;
    /// `TYMC_DIAG_SUMMARY=1` prints every 15 minutes how many trains the
    /// deadlock search finds and which have stood 20 minutes or more;
    /// `TYMC_DIAG_OUT=<file>` writes it all there;
    /// `TYMC_DIAG_BERTHS=<station>,<station>` prints who stands on each of
    /// their platforms and the deadlock's trains every minute, and with
    /// `TYMC_DIAG_PROBE=1` each berth of each one's call, open or which
    /// train keeps it (TYMCLIST8). A train the search
    /// finds for a minute is not one that stands: under the realistic
    /// rules it flags one now and then that is on its way again the next.
    func testWhereADeadlockForms() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["TYMC_DIAG"] != nil else { throw XCTSkip("Set TYMC_DIAG=1.") }
        var world: GameWorld
        var start = 0
        if let load = environment["TYMC_DIAG_LOAD"] {
            world = try JSONDecoder().decode(GameWorld.self, from: Data(contentsOf: URL(fileURLWithPath: load)))
            start = Int(environment["TYMC_DIAG_FROM"] ?? "") ?? 0
        } else {
            world = try DepotReturnReportTests.bought(Self.id, side: 1 << 22)
            if environment["DEPOT_RETURN_SIMPLE"] != nil, environment["DEPOT_RETURN_CONTROLLED"] == nil { try world.setTrafficControl(false) }
        }
        let hours = Int(environment["TYMC_DIAG_HOURS"] ?? "") ?? 30
        var seen: Set<TrainID> = []
        var still: [TrainID: (place: String, since: Int)] = [:]
        func name(_ id: StationID?) -> String { id.flatMap { world.station(id: $0)?.name } ?? "?" }
        func clock(_ t: GameTime) -> String { String(format: "%02d:%02d", t.seconds % 86_400 / 3_600, t.seconds % 3_600 / 60) }
        let until = Int(environment["TYMC_DIAG_UNTIL"] ?? "") ?? hours * 60
        var out = ""
        defer {
            if let path = environment["TYMC_DIAG_OUT"] { try? Data(out.utf8).write(to: URL(fileURLWithPath: path)) }
        }
        if environment["TYMC_DIAG_PREFS"] != nil {
            for line in world.lines {
                for p in line.routePreferences {
                    out += "PREF \(line.name) \(name(line.stops[p.from]))->\(name(line.stops[p.to])) edge \(p.platform.edge)\n"
                }
            }
            for platform in world.network.platforms { out += "PLATFORM \(name(platform.station)) edge \(platform.edge)\n" }
            if let track = environment["TYMC_DIAG_TRACK"] {
                let names = Set(track.split(separator: ",").map { "桃園機場捷運列車 \($0)" })
                for train in world.trains where names.contains(train.name) {
                    out += "TIMETABLE \(train.name) " + train.timetable.map { "\(name($0.station))\($0.reverses ? "R" : "")@\(clock($0.departure))" }.joined(separator: " ") + "\n"
                }
            }
        }
        for minute in start..<until {
            if let save = environment["TYMC_DIAG_SAVE"], minute == Int(environment["TYMC_DIAG_SAVE_AT"] ?? "") ?? 360 {
                try JSONEncoder().encode(world).write(to: URL(fileURLWithPath: save))
            }
            try world.advance(ticks: 1)
            if let track = environment["TYMC_DIAG_TRACK"] {
                let names = Set(track.split(separator: ",").map { "桃園機場捷運列車 \($0)" })
                for train in world.trains where names.contains(train.name) {
                    var memo = GameWorld.DirectionMemo()
                    let holder = world.holder(of: world.envelopeCover(of: train), except: train.id, holders: world.trackHolders(memo: &memo))
                    out += "TRACK \(clock(world.clock.now)) \(train.name) \(String(describing: train.position)) rate \(train.movement.rate) following \(world.isFollowing(train)) exec \(String(describing: train.execution).prefix(70)) envelope held by \(holder.flatMap { world.train(id: $0)?.name } ?? "-") reservation \(train.reservation.count)\n"
                    if environment["TYMC_DIAG_WHY"] != nil {
                        var why = GameWorld.DirectionMemo()
                        let request = world.departureRequest(of: train, memo: &why)
                        var verdict = "no request"
                        if let request {
                            switch world.reserving(request, following: true, memo: &why) {
                            case .granted: verdict = "granted"
                            case .held(let by): verdict = "held by \(world.train(id: by)?.name ?? "?")"
                            }
                        }
                        let stops = world.stationsStoppedAt(by: train.id).map(name)
                        let next: String = switch train.execution {
                        case .waitingAtStop(let stop, _)?: stop + 1 < train.timetable.count ? name(train.timetable[stop + 1].station) : "end"
                        case .travellingToStop(let stop, _)?: name(train.timetable[stop].station)
                        default: "-"
                        }
                        out += "  WHY at \(stops) next \(next) holder \(world.trainHoldingRoute(of: train.id).flatMap { world.train(id: $0)?.name } ?? "-") request edges \(request?.movement.edges.map { "\($0)" }.joined(separator: ",") ?? "-") \(verdict) route \(train.movement.edges.map { "\($0)" }.joined(separator: ",")) timetable \(train.timetable.map { "\(name($0.station))\($0.reverses ? "R" : "")@\(clock($0.departure))" }.joined(separator: " "))\n"
                    }
                }
            }
            if environment["TYMC_DIAG_BERTHS"] != nil {
                // Decision 556 (TYMCLIST7): who stands on each platform of
                // the stations named, and the deadlock with what each waits
                // for.
                let wanted = Set((environment["TYMC_DIAG_BERTHS"] ?? "").split(separator: ",").map(String.init))
                for platform in world.network.platforms where wanted.contains(where: { name(platform.station).hasPrefix($0) }) {
                    let on = world.trains.filter { train in
                        guard case .onEdge(let t, _)? = train.position else { return false }
                        return t.edge == platform.edge
                    }.map(\.name)
                    out += "BERTH \(clock(world.clock.now)) \(name(platform.station)) edge \(platform.edge) \(on)\n"
                }
                var memo = GameWorld.DirectionMemo()
                let stuck = world.deadlock(memo: &memo)
                for id in stuck.keys.sorted() {
                    guard let request = stuck[id], let train = world.train(id: id) else { continue }
                    let to: String = if case .travellingToStop(let s, _)? = request.candidate.execution { name(request.candidate.timetable[s].station) } else { "-" }
                    out += "STUCK \(clock(world.clock.now)) \(train.name) exec \(String(describing: train.execution).prefix(40)) departs \(request.departs) to \(to) last \(request.candidate.movement.edges.last.map { "\($0)" } ?? "-")\n"
                    if case .travellingToStop(let s, _)? = request.candidate.execution {
                        let station = request.candidate.timetable[s].station
                        let blocked = world.blockedTrack(except: id, holders: world.trackHolders(memo: &memo))
                        let free = request.candidate.position.flatMap { world.path(from: $0, toStation: station, length: request.candidate.length, avoiding: blocked) }
                        let counter = world.counterflowRoute(of: request.candidate, to: station, avoiding: blocked)
                        let alternative = world.alternativeRoute(of: request.candidate, to: station, avoiding: blocked, memo: &memo)
                        out += "  ROUTES own \(world.routeLength(of: request.candidate)) free \(free.map { "\($0.distance)->\($0.traversals.last.map { "\($0.edge)" } ?? "-")" } ?? "nil") counter \(counter.map { "\($0.distance)" } ?? "nil") alt \(alternative.map { "\($0.distance)" } ?? "nil") placement \(String(describing: request.candidate.position))\n"
                        if environment["TYMC_DIAG_PROBE"] != nil, let position = request.candidate.position {
                            // TYMCLIST8: each berth of the call, with no
                            // train in the way, and else who keeps it.
                            let holders = world.trackHolders(memo: &memo)
                            for berth in world.berths(of: station, length: request.candidate.length) {
                                let open = world.path(from: position, toStation: station, length: request.candidate.length, avoiding: Set<TrackResource>(), only: berth)
                                var by: [String] = []
                                if open != nil, world.path(from: position, toStation: station, length: request.candidate.length, avoiding: blocked, only: berth) == nil {
                                    for other in world.trains where other.id != id {
                                        let one = world.blockedTrack(except: id, among: [other.id], holders: holders)
                                        if world.path(from: position, toStation: station, length: request.candidate.length, avoiding: one, only: berth) == nil {
                                            by.append(other.name.replacingOccurrences(of: "桃園機場捷運列車 ", with: ""))
                                        }
                                    }
                                }
                                out += "    BERTH \(berth.traversal.edge) \(berth.traversal.direction) open \(open.map { "\($0.distance)" } ?? "nil") kept by \(by)\n"
                            }
                        }
                    }
                }
            }
            if let idle = environment["TYMC_DIAG_IDLE"] {
                // TYMCLIST9: why trains without a service stay where they
                // stand: a spare, a depot candidate, its empty run, room,
                // its route.
                let names = Set(idle.split(separator: ",").map { "桃園機場捷運列車 \($0)" })
                var dispatch = GameWorld.DispatchMemo()
                for train in world.trains where names.contains(train.name) {
                    guard let line = world.lines.first(where: { world.assignedLine(of: train.id) == $0.id }),
                          let index = world.trains.firstIndex(where: { $0.id == train.id }) else { continue }
                    let candidate = world.runDepotEntryCandidates(of: line, memo: &dispatch).contains(index)
                    var text = "IDLE \(clock(world.clock.now)) \(train.name) at \(world.stationsStoppedAt(by: train.id).map(name)) exec \(train.execution == nil ? "nil" : "service") spare \(world.isSpare(train, memo: &dispatch)) candidate \(candidate)"
                    for depot in line.depots {
                        let trip = world.emptyRun(of: line, for: train, to: [depot])
                        let room = world.depotHasRoom(depot, for: train)
                        var route = "-"
                        if let trip, let leaving = world.firstDeparture(of: train, on: trip, calling: line.stops) {
                            switch world.reservingDeparture(leaving, memo: &dispatch.directions) {
                            case .granted: route = "granted"
                            case .held(let by): route = "held by \(world.train(id: by)?.name ?? "?")"
                            }
                        }
                        text += " | depot \(name(depot)) trip \(trip != nil) room \(room) route \(route)"
                    }
                    if let place = train.placement, environment["TYMC_DIAG_IDLE_BERTHS"] != nil {
                        let blocked = world.blockedTrack(except: train.id, holders: world.trackHolders(memo: &dispatch.directions))
                        for station in world.stationsStoppedAt(by: train.id) {
                            for berth in world.berths(of: station, length: train.length) {
                                for (label, start) in [("ahead", place), ("turned", world.turnedRound(place))] {
                                    let open = world.path(from: start.position, toStation: station, length: train.length, avoiding: Set<TrackResource>(), only: berth)
                                    let free = world.path(from: start.position, toStation: station, length: train.length, avoiding: blocked, only: berth)
                                    text += "\n    BERTH \(berth.traversal.edge) \(label) open \(open.map { "\($0.distance)" } ?? "nil") free \(free.map { "\($0.distance)" } ?? "nil")"
                                }
                            }
                        }
                    }
                    out += text + "\n"
                }
            }
            if environment["TYMC_DIAG_SUMMARY"] != nil {
                for train in world.trains {
                    let place = String(describing: train.position)
                    if still[train.id]?.place != place { still[train.id] = (place, minute) }
                }
                if minute % 15 == 0 {
                    let flagged = world.deadlockedTrains()
                    let standing = world.trains.filter { $0.execution != nil && minute - (still[$0.id]?.since ?? minute) >= 20 }
                    out += "SUMMARY \(clock(world.clock.now)) flagged \(flagged.count) standing20 \(standing.map { "\($0.name.replacingOccurrences(of: "桃園機場捷運列車 ", with: ""))@\(world.stationsStoppedAt(by: $0.id).map(name))" })\n"
                    try? Data(out.utf8).write(to: URL(fileURLWithPath: environment["TYMC_DIAG_OUT"] ?? "/dev/null"))
                }
                continue
            }
            var stuck = world.deadlockedTrains().filter { !seen.contains($0) }
            for train in world.trains {
                let place = String(describing: train.position)
                if still[train.id]?.place != place { still[train.id] = (place, minute) }
                if case .travellingToStop? = train.execution, let since = still[train.id]?.since, minute - since == 20 { stuck.append(train.id) }
            }
            if let at = Int(environment["TYMC_DIAG_AT"] ?? ""), minute == at { stuck = world.trains.map(\.id) }
            guard !stuck.isEmpty else { continue }
            seen.formUnion(stuck)
            var lines = ["TYMC_DIAG minute \(minute) (\(clock(world.clock.now))): \(stuck.count) newly deadlocked or still for 20 minutes"]
            for id in stuck {
                guard let train = world.train(id: id) else { continue }
                var near = "?"
                if case .onEdge(let traversal, _) = train.position, let edge = world.network.edge(traversal.edge),
                   let node = world.network.node(edge.from) {
                    let point = node.position.plan
                    func away(_ station: Station) -> Double { (WorldVector(station.location) - WorldVector(point)).length }
                    near = world.stations.min { away($0) < away($1) }.map { "\($0.name) \(Int(away($0)) / 64) m" } ?? "?"
                }
                let plan = train.timetable.map { "\(name($0.station)) \(clock($0.departure))" }.joined(separator: " > ")
                var edgeText = "?"
                if case .onEdge(let traversal, let offset) = train.position { edgeText = "edge \(traversal.edge) \(traversal.direction) @\(offset)" }
                var routable = "-"
                if let position = train.position, let execution = train.execution {
                    let stop: Int? = switch execution { case .travellingToStop(let s, _): s; case .waitingAtStop(let s, _): s + 1 < train.timetable.count ? s + 1 : nil }
                    if let stop { routable = world.path(from: position, toStation: train.timetable[stop].station) == nil ? "NO ROUTE" : "route" }
                }
                var memo = GameWorld.DirectionMemo()
                var waits = "-"
                if let wait = world.waitingRoute(of: train, memo: &memo) {
                    if case .held(let by) = world.reservingDeparture(wait.candidate, memo: &memo) {
                        waits = "held by \(world.train(id: by)?.name ?? "?") (departs \(wait.departs))"
                    } else { waits = "waiting, granted?" }
                } else if let request = world.departureRequest(of: train, memo: &memo) {
                    waits = "request \(String(describing: world.reserving(request, memo: &memo)).prefix(60))"
                } else { waits = "no request, traffic wait \(String(describing: world.currentTrafficWait(train, plan: world.trafficPlan(memo: &memo), memo: &memo)).prefix(160))" }
                lines.append("  WAITS \(waits)")
                lines.append("  \(train.name): near \(near), \(edgeText), \(routable), exec \(String(describing: train.execution).prefix(120)), held \(String(describing: world.heldDeparture(of: id))), path \(train.movement.hasRemainingPath) to \(train.movement.edges.last.map { "\($0)" } ?? "-") end \(String(describing: train.movement.end)) following \(world.isFollowing(train)) reserved \(train.reservation.count), deadheading \(train.isDeadheading), at \(world.stationsStoppedAt(by: id).map(name)); plan \(plan.prefix(300))")
            }
            if environment["TYMC_DIAG_OUT"] != nil { out += lines.joined(separator: "\n") + "\n" } else {
                FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
            }
        }
    }
}
