import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1643. One purchase across the two TRA traces at Kaohsiung.
@MainActor
final class PingtungLineSaleTests: XCTestCase {
    static let id = RealBranchLine.pingtungLine
    static let stops = [
        "新左營", "左營(舊城)", "內惟", "美術館", "鼓山", "三塊厝", "高雄", "民族", "科工館", "正義",
        "鳳山", "後庄", "九曲堂", "六塊厝", "屏東", "歸來", "麟洛", "西勢", "竹田", "潮州", "崁頂",
        "南州", "鎮安", "林邊", "佳冬", "東海", "枋寮",
    ]
    static let tracks = [5, 2, 2, 4, 2, 2, 4, 2, 2, 2, 4, 2, 4, 2, 4, 2, 2, 4, 2, 6, 1, 4, 2, 2, 2, 1, 3]

    // MARK: - Each purchase made once (decision 2435)

    /// The whole-Taiwan games the tests buy in.
    private enum Game: Hashable {
        /// ``TimetableCheckupAllBoughtTests/wholeTaiwan(rules:)``.
        case plain
        /// With its water, everything open and unlimited funds
        /// (``RealLineDualGroundTests/game(_:flat:rules:start:everything:)``).
        case water
    }

    private struct Purchases: Hashable {
        let game: Game
        let order: [String]
    }

    private typealias Bought = (session: GameSession, laidBy: [TrackPlatform: String])

    /// The games of no line and of one, which several orders go on from;
    /// only copied once made.
    private static var shared: [Purchases: Bought] = [:]
    /// The line alone in a game round it (``TimetableCheckupWorlds``).
    private static var alone: GameWorld?

    /// The line's two days (``testTwoDaysWithoutADeadlock()``), run a
    /// minute at a time on a thread of its own: some minutes of one core
    /// in a debug build, which pass while the other tests buy their lines.
    private final class TwoDays: @unchecked Sendable {
        private let state = NSCondition()
        private var result: Result<(worst: Int64, deadlock: String?), any Error>?, unwanted = false

        init(_ world: GameWorld) {
            let thread = Thread { [self] in
                let made = Result { try PingtungLineSaleTests.twoDays(of: world, isCancelled: { state.withLock { unwanted } }) }
                state.withLock {
                    result = made
                    state.broadcast()
                }
            }
            thread.stackSize = 16 << 20
            thread.start()
        }

        /// What came of it, waited for; without `wanted` it stops at the
        /// next minute.
        func end(wanted: Bool) throws -> (worst: Int64, deadlock: String?) {
            try state.withLock {
                unwanted = !wanted
                while true {
                    if let result { return try result.get() }
                    state.wait()
                }
            }
        }
    }

    /// Begun once, with the first game opened, and taken by its test.
    private static var twoDaysRun: TwoDays?, twoDaysBegun = false

    override class func tearDown() {
        MainActor.assumeIsolated {
            _ = try? twoDaysRun?.end(wanted: false)
            twoDaysRun = nil
            twoDaysBegun = false
            shared = [:]
            alone = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// `order` bought in `game`, and which purchase laid each platform
    /// (``SharedStationLayoutTests/buy(_:on:file:line:)``): from a copy of
    /// the game that has its first line.
    private static func bought(_ order: [String], in game: Game) throws -> Bought {
        let key = Purchases(game: game, order: order)
        if let made = shared[key] { return made }
        guard let last = order.last else {
            if !twoDaysBegun {
                twoDaysRun = TwoDays(try lineAlone())
                twoDaysBegun = true
            }
            let opened = switch game {
            case .plain: try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            case .water: try RealLineDualGroundTests.game(.taiwan, flat: false, rules: .realistic, everything: true)
            }
            shared[key] = (opened.kept(), [:])
            return (opened, [:])
        }
        let before = try bought(Array(order.dropLast()), in: game), session = before.session.copy()
        let laidBy = try SharedStationLayoutTests.buy([last], on: session).merging(before.laidBy) { _, first in first }
        if order.count == 1 { shared[key] = (session.kept(), laidBy) }
        return (session, laidBy)
    }

    private static func lineAlone() throws -> GameWorld {
        if let alone { return alone }
        let world = try TimetableCheckupWorlds.taiwan(id, rules: .realistic)
        alone = world
        return world
    }

    func testTimetableAndTrackProfile() throws {
        let data = try BundledRealData.railways()
        let runs = try XCTUnwrap(data.branchRuns[RealBranchLine.pingtungNetwork])
        XCTAssertEqual(runs.stops, Self.stops)
        XCTAssertEqual(runs.tracks, Dictionary(uniqueKeysWithValues: zip(Self.stops, Self.tracks)))
        XCTAssertEqual(runs.runs.filter { !$0.positioning }.count, 232)
        XCTAssertEqual(runs.runs.filter(\.positioning).count, 41)
        let schedule = try XCTUnwrap(data.operations?.schedule(forSystem: "tra-pingtung"))
        XCTAssertEqual(schedule.date, "20261019")
        XCTAssertEqual(schedule.trains.count, 216)
        XCTAssertEqual(TrackGauge.ofRealLine(Self.id), .cape)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: Self.id), "emu800")
        for (model, key, cars) in [("自強(3000障)", "emu3000", 12), ("110K", "emu3000", 12), ("110M", "emu3000", 12),
                                   ("自強(PP障12)", "pushPull", 14), ("自強(普,障)", "puyuma", 8), ("莒光", "E200CK", 9)] {
            let formation = try XCTUnwrap(Map3DRealTrains.traFormation(model: model))
            XCTAssertEqual(formation.key, key)
            XCTAssertEqual(formation.cars, cars)
        }
        let profile = try XCTUnwrap(RealLineTrackProfile.declared(for: [Self.id]))
        let legs = try XCTUnwrap(profile.legs(stops: runs.stops))
        XCTAssertEqual(RealLineTrackProfile.doubleRuns(of: legs), [0...19, 21...23])
        XCTAssertEqual(profile.cuts(stops: runs.stops).map(\.name), ["潮州", "南州", "林邊"])
        XCTAssertEqual(profile.passingStops(stops: runs.stops, tracks: runs.tracks).map { runs.stops[$0] },
                       ["潮州", "南州", "林邊", "佳冬", "枋寮"])
    }

    func testBundledWeekReproducesTheEntireMonday() throws {
        let loaded = RealRailways.load(overseas: []) { name, ext in
            if name == "tra-pingtung-schedule" { throw RealRailways.ResourceError.missing(name) }
            return try BundledRealData.file(name, ext)
        }
        let actual = try XCTUnwrap(loaded.railways?.operations?.schedule(forSystem: "tra-pingtung"))
        let expected = try RealDailySchedule(data: BundledRealData.file("tra-pingtung-schedule", "json"))
        XCTAssertTrue(actual == expected, "every train, consist, position, time and pass must match")
    }

    func testShortPlatforms() throws {
        let local = try XCTUnwrap(TraCarriageDoorPlatformRegistry.formation(.emu800Commuter))
        for (name, metres) in [("崁頂", 148), ("東海", 121)] {
            let platform = StationTrackSDOGuide.platform(forEffectiveLengthM: metres)
            let stop = StationTrackSDOGuide.stop(local, platform: platform, lengthM: metres, language: .english)
            XCTAssertTrue(stop.usesSelectiveDoors, name)
            XCTAssertEqual(stop.closedCars, [1, 8], name)
        }
    }

    func testChaozhouDepot() throws {
        let sites = RealLineDepotSite.sites(of: Self.id)
        XCTAssertEqual(sites.count, 1)
        let site = try XCTUnwrap(sites.first)
        XCTAssertNil(site.beyond)
        XCTAssertEqual(site.name(in: .english), "Chaozhou Depot")
        XCTAssertEqual(site.name(in: .traditionalChinese), "潮州基地")
        XCTAssertEqual(site.name(in: .japanese), "潮州基地")
        XCTAssertEqual(site.sidings, 12)
        XCTAssertEqual(site.sidingCars, 12)
        // OpenStreetMap (ODbL), surface track 530255710 between the two viaducts.
        let main = [(22.565679, 120.537627), (22.569069, 120.538041), (22.573519, 120.538480)]
        let junction = (site.junction.latitude, site.junction.longitude)
        XCTAssertLessThan(TaitungLineSaleTests.metres(junction, from: main), 12)
        XCTAssertGreaterThan(TaitungLineSaleTests.metres(junction, (22.549979, 120.536062)), 1_000)
        for end in [site.yard.start, site.yard.end] {
            XCTAssertGreaterThan(end.longitude, junction.1)
            XCTAssertGreaterThanOrEqual(TaitungLineSaleTests.metres((end.latitude, end.longitude), from: main), 110)
        }
    }

    func testPurchase() throws {
        let session = try YilanLineSaleTests.game(at: 22.66, 120.49)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id })
        XCTAssertEqual(real.name(in: .english), "Pingtung Line")
        XCTAssertEqual(real.name(in: .traditionalChinese), "屏東線")
        XCTAssertEqual(real.name(in: .japanese), "屏東線")
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        let offer = session.realLineOffer(for: real)
        let plan = try XCTUnwrap(offer.acquisition, offer.problem ?? "")
        XCTAssertEqual(plan.stops.map(\.name), Self.stops)
        XCTAssertEqual(plan.cars, 8)
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")
        let world = session.world
        let line = try XCTUnwrap(world.acquisition(of: Self.id)?.line.flatMap { world.line(id: $0) })
        XCTAssertEqual(line.assignedTrains.count, 23)
        // Passenger runs and scheduled transfers survive purchase. The
        // depot takes care of the other movements in the weekly table.
        XCTAssertEqual(line.runs.count, 232 + 23)
        let depot = try XCTUnwrap(line.depots.first)
        XCTAssertEqual(world.network.platforms(of: depot).count, 12)
        XCTAssertEqual(world.trains.filter { world.stationsStoppedAt(by: $0.id) == [depot] }.count, 12)
        XCTAssertEqual(line.stops.count, Self.stops.count)
        for station in line.stops {
            let name = try XCTUnwrap(world.station(id: station)?.name)
            let i = try XCTUnwrap(Self.stops.firstIndex(of: name), name)
            XCTAssertEqual(world.network.platforms(of: station).count, Self.tracks[i], name)
            let kinds = Set(try RealUndergroundTests.platformKinds(of: name, in: world))
            if i == 0 {
                XCTAssertTrue(kinds.isDisjoint(with: [.tunnel, .viaduct]), "\(name) returns to surface: \(kinds)")
            }
            if (1...10).contains(i) { XCTAssertEqual(kinds, [.tunnel], name) }
            if (14...19).contains(i) { XCTAssertEqual(kinds, [.viaduct], name) }
        }
    }

    func testFangliaoInBothOrders() throws {
        let south = RealBranchLine.southLinkLine
        for order in [[south, Self.id], [Self.id, south]] {
            let grades = Dictionary(uniqueKeysWithValues: try Self.bought([], in: .plain).session.buyableRealLines.map { ($0.id, $0.rulingGrade) })
            let (session, laidBy) = try Self.bought(order, in: .plain)
            let world = session.world
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            let stations = world.stations.filter { $0.name == "枋寮" }
            XCTAssertEqual(stations.count, 1)
            let station = try XCTUnwrap(stations.first)
            let gap = try XCTUnwrap(SharedStationLayoutTests.between(south, Self.id, at: station.id, in: laid))
            print(order, gap)
            XCTAssertTrue((4...20).contains(gap.distance))
            XCTAssertLessThanOrEqual(gap.height, 0.5)
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: world), [])
            XCTAssertEqual(SharedStationLayoutTests.uneven(laid, in: world), [])
            let snapshot = world.railwaySnapshot()
            XCTAssertEqual(Map3DPlacementAuditTests.overGrade(world: world, snapshot: snapshot, grades: grades), [])
            for place in world.stations where place.name == "枋寮" || place.isDepot {
                let faults = Map3DPlacementAuditTests.platforms(of: place.id, at: place.point, world: world, session: session, snapshot: snapshot)
                XCTAssertFalse(faults.floating || faults.buried, place.name)
            }
        }
    }

    /// Decision 1688: on real terrain with Taiwan water loaded, buying the
    /// South-Link Line first pins Fangliao near ground level; the Pingtung
    /// Line's south run-on must stop dry north of the creek south of Fangliao
    /// so Pingtung still lays cleanly in either buy order (with or without
    /// Kaohsiung Metro Red Line already laid).
    func testFangliaoInBothOrdersWithRealGroundAndWater() throws {
        let south = RealBranchLine.southLinkLine
        for order in [[south, Self.id], [Self.id, south], [south, "krtc:KR", Self.id]] {
            let grades = Dictionary(uniqueKeysWithValues: try Self.bought([], in: .water).session.buyableRealLines.map { ($0.id, $0.rulingGrade) })
            let (session, laidBy) = try Self.bought(order, in: .water)
            XCTAssertNotNil(session.water)
            let world = session.world
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            let stations = world.stations.filter { $0.name == "枋寮" }
            XCTAssertEqual(stations.count, 1)
            let station = try XCTUnwrap(stations.first)
            let gap = try XCTUnwrap(SharedStationLayoutTests.between(south, Self.id, at: station.id, in: laid))
            XCTAssertTrue((4...20).contains(gap.distance), "\(order) gap=\(gap)")
            XCTAssertLessThanOrEqual(gap.height, 0.5, "\(order) gap=\(gap)")
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: world), [])
            XCTAssertEqual(SharedStationLayoutTests.uneven(laid, in: world), [])
            let snapshot = world.railwaySnapshot()
            XCTAssertEqual(Map3DPlacementAuditTests.overGrade(world: world, snapshot: snapshot, grades: grades), [])
            for place in world.stations where place.name == "枋寮" || place.isDepot {
                let faults = Map3DPlacementAuditTests.platforms(of: place.id, at: place.point, world: world, session: session, snapshot: snapshot)
                XCTAssertFalse(faults.floating || faults.buried, "\(order) \(place.name)")
            }
        }
    }

    func testKaohsiungAndZuoyingInBothOrders() throws {
        let hsr = RealBranchLine.taiwanHighSpeedRail
        for order in [[Self.id, "krtc:C", "krtc:KR", "krtc:KO", hsr], [hsr, "krtc:KO", "krtc:KR", "krtc:C", RealBranchLine.southLinkLine, Self.id]] {
            let grades = Dictionary(uniqueKeysWithValues: try Self.bought([], in: .plain).session.buyableRealLines.map { ($0.id, $0.rulingGrade) })
            let session = try Self.bought(order, in: .plain).session
            let world = session.world
            let snapshot = world.railwaySnapshot()
            for id in [Self.id, "krtc:KR"] {
                let grade = try XCTUnwrap(grades[id])
                let track = Set(try XCTUnwrap(world.acquisition(of: id)?.track))
                XCTAssertFalse(track.isEmpty)
                for edge in snapshot.edges where track.contains(edge.edge.id) {
                    let slope = edge.steepestGrade
                    XCTAssertLessThanOrEqual(abs(Double(slope.rise)), (grade + 0.0001) * Double(slope.run), "\(id) \(edge.edge.id)")
                }
            }
            let own = try XCTUnwrap(world.acquisition(of: Self.id)?.line.flatMap { world.line(id: $0) })
            XCTAssertEqual(own.stops.compactMap { world.station(id: $0)?.name }.sorted(), Self.stops.sorted())
            for place in world.stations where ["鼓山", "科工館", "高雄", "高雄車站", "新左營", "左營", "左營機廠"].contains(place.name) {
                let faults = Map3DPlacementAuditTests.platforms(of: place.id, at: place.point, world: world, session: session, snapshot: snapshot)
                XCTAssertFalse(faults.floating || faults.buried, place.name)
            }
        }
    }

    func testHighSpeedRailAfterBothMetroCrossingsOnFlatGround() throws {
        let session = try RealLineDualGroundTests.game(.taiwan, flat: true)
        _ = try SharedStationLayoutTests.buy([Self.id, "krtc:KR", "trtc:Y", RealBranchLine.taiwanHighSpeedRail], on: session)
    }

    /// Decision 1674: crossing at a loop is for single lines. This line is
    /// double but for its southern end, so its trains wait at the end of the
    /// double track as before.
    func testTheLineDoesNotCountAsASingleLine() throws {
        let world = try Self.lineAlone()
        let line = try XCTUnwrap(world.lines.first(where: \.hasRuns))
        let train = try XCTUnwrap(line.assignedTrains.first.flatMap { world.train(id: $0) })
        var memo = GameWorld.PathMemo()
        XCTAssertFalse(world.isSingleLine(line, length: train.length, memo: &memo))
    }

    /// Two days of `world`, every minute looked at for trains in a
    /// deadlock: the longest one, and what stood where once one has lasted
    /// ten minutes, where it stops.
    nonisolated private static func twoDays(of start: GameWorld, isCancelled: () -> Bool) throws -> (worst: Int64, deadlock: String?) {
        var world = start
        world.setSpeed(.normal)
        var since: [TrainID: Int64] = [:]
        var worst: Int64 = 0
        while world.clock.now.seconds < 2 * GameTime.secondsPerDay {
            if isCancelled() { throw CancellationError() }
            try world.advance(ticks: 1)
            let now = world.clock.now.seconds
            let stuck = Set(world.deadlockedTrains())
            since = since.filter { stuck.contains($0.key) }
            for train in stuck {
                let start = since[train] ?? now
                since[train] = start
                worst = max(worst, now - start)
                if worst >= 600 {
                    let details = stuck.sorted().map { tid -> String in
                        let t = world.train(id: tid)
                        let at = world.stationsStoppedAt(by: tid).compactMap { world.station(id: $0)?.name }
                        let nearest: String
                        if let pos = t?.position, case .onEdge(let traversal, let offset) = pos,
                           let coord = world.network.geometry(of: traversal.edge)?.location(at: offset).position {
                            let s = world.stations.min {
                                hypot(Double($0.location.x - coord.x), Double($0.location.y - coord.y))
                                    < hypot(Double($1.location.x - coord.x), Double($1.location.y - coord.y))
                            }
                            nearest = s?.name ?? "?"
                        } else {
                            nearest = "\(String(describing: t?.position))"
                        }
                        let tt = t?.timetable.compactMap { world.station(id: $0.station)?.name } ?? []
                        return "\(tid.rawValue)(\(t?.name ?? "?") at=\(at) near=\(nearest) tt=\(tt.first ?? "-")->\(tt.last ?? "-"))"
                    }.joined(separator: "; ")
                    var occ: [String: Int] = [:]
                    for tr in world.trains {
                        for st in world.stationsStoppedAt(by: tr.id) {
                            occ[world.station(id: st)?.name ?? "?", default: 0] += 1
                        }
                    }
                    return (worst, "Deadlock at \(now) since \(start): \(details) | occ=\(occ)")
                }
            }
        }
        return (worst, nil)
    }

    func testTwoDaysWithoutADeadlock() throws {
        let run = try Self.twoDaysRun ?? TwoDays(Self.lineAlone())
        Self.twoDaysRun = nil
        Self.twoDaysBegun = true
        let (worst, deadlock) = try run.end(wanted: true)
        if let deadlock {
            XCTFail(deadlock)
            return
        }
        print("Pingtung 48h longest deadlock: \(worst) seconds")
        XCTAssertLessThan(worst, 600)
    }
}
