import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1806 (`REAL-DEPOT-THSR-ZUOYING-NE-AND-XINZUOYING-SURFACE`):
/// 1. Part A: THSR Zuoying Depot real NE OSM location (`landuse=railway` way 118104839,
///    21 tracks >= 4.0 m spacing, <= 15.0 m OSM alignment), endpoint `stablesFor` unlock
///    with multi-depot distribution (Zuoying 21 + Yanchao 6 + Zuoying station 3 overflow = 30),
///    and default `thsrZuoying` relocated off the legacy SW TRA crossing onto the real NE site.
/// 2. Part B (G1–G8): TRA Xinzuoying (`新左營`) back to surface (`over = 0`) on its real 5
///    tracks (2 island platforms / 4 platform tracks + 1 centre through track), zero collision
///    with THSR Zuoying mainline and depot, KRT Red Line vertical clearance >= 10 m, grade
///    compliance into the real southern tunnel portal, head-end separation, and old-save
///    preservation.
@MainActor
final class XinzuoyingSurfaceGeometryTests: XCTestCase {
    private nonisolated static let pingtung = RealBranchLine.pingtungLine
    private nonisolated static let thsr = RealBranchLine.taiwanHighSpeedRail
    private nonisolated static let krtRed = "krtc:KR"

    // MARK: - Each game bought side by side (decision 2541)

    /// What the tests here buy, each on a game of its own.
    private enum Plan: CaseIterable {
        case pingtungAlone, defaultMode, realTracksReversed, zuoyingDepot

        var order: [String] {
            switch self {
            case .pingtungAlone: [pingtung]
            case .defaultMode: [thsr, krtRed, pingtung]
            case .realTracksReversed: [pingtung, krtRed, thsr]
            case .zuoyingDepot: [thsr]
            }
        }

        /// Whether the depots are laid on their real tracks; `nil` as the
        /// game has it.
        var onRealTracks: Bool? {
            switch self {
            case .pingtungAlone: nil
            case .defaultMode: false
            case .realTracksReversed, .zuoyingDepot: true
            }
        }
    }

    /// A game and what was bought in it, line by line.
    private struct Game {
        struct Purchase {
            let line: RealBranchLine, problem: String?, isBought: Bool, message: String
            var id: String { line.id }
        }

        let session: GameSession
        var purchases: [Purchase] = []

        /// As `SharedStationLayoutTests.buy(_:on:)` has each purchase.
        @MainActor
        func check(_ order: [String], file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(purchases.map(\.id), order, file: file, line: line)
            for purchase in purchases {
                XCTAssertNil(purchase.problem, "\(order): \(purchase.id)", file: file, line: line)
                XCTAssertTrue(purchase.isBought, "\(order): \(purchase.id): \(purchase.message)", file: file, line: line)
            }
        }
    }

    /// The class's games: a line's offer is laid out on ``TestBuildPool``'s
    /// threads and bought here, and the next of its game begun.
    @MainActor
    private final class Games {
        private let pool = TestBuildPool<Plan, RealLineOffer>()
        private var blank: GameSession?
        private var begun: [Plan: Result<Game, any Error>] = [:]
        private var underWay: Set<Plan> = [], left = Set(Plan.allCases)

        /// The whole of Taiwan with nothing bought, a game of the caller's own.
        func wholeTaiwan() throws -> GameSession {
            if let blank { return blank.copy().kept() }
            let opened = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
            _ = opened.realRailwayTraces
            blank = opened
            return opened.copy().kept()
        }

        /// Has the first line of `plan` laid out, unless it was.
        func begin(_ plan: Plan, ahead: Bool = false) {
            guard begun[plan] == nil else { return }
            begun[plan] = Result {
                let session: GameSession
                if plan == .zuoyingDepot {
                    // As `RealDepotOSMAlignmentTests.bought(_:onRealTracks:)`.
                    session = try XCTUnwrap(RealDepotOSMAlignmentTests.sites["thsrZuoying"]).game()
                    session.perform { (world: inout GameWorld) throws(GameError) -> String in
                        world.setUnlimitedFunds(true)
                        return ""
                    }
                } else {
                    session = try wholeTaiwan()
                }
                if let onRealTracks = plan.onRealTracks { session.depotsOnRealTracks = onRealTracks }
                let game = Game(session: session.kept())
                try layOutNext(of: plan, in: game, ahead: ahead)
                return game
            }
        }

        /// The game of `plan` with all its lines bought, given away. From the
        /// second asked for on, those not asked for yet are bought meanwhile:
        /// a test run by itself has only its own.
        func bought(_ plan: Plan) throws -> Game {
            begin(plan)
            if left.count < Plan.allCases.count { for other in left { begin(other, ahead: true) } }
            left.remove(plan)
            while underWay.contains(plan) {
                pool.wait(forAnyOf: underWay)
                for made in underWay where pool.isMade(made) { buy(made, for: plan) }
            }
            return try XCTUnwrap(begun.removeValue(forKey: plan)).get()
        }

        private func layOutNext(of plan: Plan, in game: Game, ahead: Bool) throws {
            let id = plan.order[game.purchases.count], laying = game.session.realLineLaying
            let real = try XCTUnwrap(game.session.buyableRealLines.first { $0.id == id }, "\(plan.order): \(id) on sale")
            pool.start(plan, ahead: ahead) { _ in laying.offer(for: real) }
            underWay.insert(plan)
        }

        private func buy(_ plan: Plan, for wanted: Plan) {
            underWay.remove(plan)
            begun[plan] = begun[plan].map { begun in
                Result {
                    var game = try begun.get()
                    let offer = try pool.take(plan), isBought = game.session.acquireRealLine(offer)
                    game.purchases.append(.init(
                        line: offer.line, problem: offer.problem, isBought: isBought, message: game.session.kept().message?.text ?? ""
                    ))
                    if game.purchases.count < plan.order.count { try layOutNext(of: plan, in: game, ahead: plan != wanted) }
                    return game
                }
            }
        }

        /// Ends every thread and lets go of every game: for `tearDown()`.
        func end() {
            pool.end()
            (blank, begun, underWay, left) = (nil, [:], [], [])
        }
    }

    private static var games: Games?

    private static func shared() -> Games {
        let shared = games ?? Games()
        games = shared
        return shared
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            games?.end()
            games = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    // MARK: - Part A: THSR Zuoying Real NE OSM Depot & Multi-Depot Endpoint Stabling

    func testThsrZuoyingRealTracksAlignWithinFifteenMetresAndDistributeThirtySets() throws {
        let bought = try boughtDepot()
        XCTAssertEqual(Array(bought.grades.keys), [Self.thsr])
        let world = bought.world
        let trace = try XCTUnwrap(bought.site.traced)
        let platforms = world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, 21)
        XCTAssertNil(bought.site.beyond)
        XCTAssertEqual(bought.site.stablesFor, "左營")
        XCTAssertTrue(bought.site.throatTurnout)
        XCTAssertEqual(trace.root, 4920208447)

        // All 21 berths lie inside OSM landuse=railway way 118104839 (22.6914..22.7039 N, 120.3122..120.3237 E),
        // align within <= 15.0 m of their real OSM tracks, and maintain spacing >= RailwayNetwork.trackSpacing (4.0 m).
        let units = Double(WorldCoordinate.unitsPerMetre)
        func place(_ index: Int) -> (Double, Double) { (trace.nodes[index].latitude, trace.nodes[index].longitude) }
        func own(_ berth: RealLineDepotTrace.Berth) -> [(Double, Double)] {
            let others = Set(trace.berths.filter { $0.way != berth.way }.flatMap(\.nodes))
            let first = berth.nodes.firstIndex { !others.contains($0) } ?? 0
            return berth.nodes[max(0, first - 1)...].map(place)
        }
        var centres: [WorldVector] = []
        var matchedWays: Set<Int64> = []
        for platform in platforms {
            let geometry = try XCTUnwrap(world.network.geometry(of: platform.edge))
            let pts = [platform.start, (platform.start + platform.end) / 2, platform.end].map { geometry.location(at: $0).position }
            let geos = pts.map { RealDepotOSMAlignmentTests.geo($0.plan, in: bought.frame) }
            centres.append(WorldVector(pts[1].plan))
            XCTAssertTrue((22.6914...22.7039).contains(geos[1].latitude), "THSR Zuoying berth latitude \(geos[1].latitude) outside way 118104839")
            XCTAssertTrue((120.3122...120.3237).contains(geos[1].longitude), "THSR Zuoying berth longitude \(geos[1].longitude) outside way 118104839")
            let berth = try XCTUnwrap(trace.berths.min {
                TaitungLineSaleTests.metres((geos[1].latitude, geos[1].longitude), from: own($0))
                    < TaitungLineSaleTests.metres((geos[1].latitude, geos[1].longitude), from: own($1))
            })
            XCTAssertTrue(matchedWays.insert(berth.way).inserted, "duplicate berth match on way \(berth.way)")
            for g in geos {
                let away = TaitungLineSaleTests.metres((g.latitude, g.longitude), from: own(berth))
                XCTAssertLessThanOrEqual(away, RealDepotOSMAlignmentTests.nearest, "THSR Zuoying berth \(away) m from way \(berth.way)")
            }
        }
        let minSpacing = Double(RailwayNetwork.trackSpacing)
        for i in 0..<centres.count {
            for j in (i + 1)..<centres.count {
                let away = (centres[i] - centres[j]).length
                XCTAssertGreaterThanOrEqual(
                    away, minSpacing,
                    "THSR Zuoying sidings \(i) and \(j) are \(away / units) m apart (< \(minSpacing / units) m)"
                )
            }
        }

        let lineID = try XCTUnwrap(world.acquisition(of: Self.thsr)?.line)
        try assertHighSpeedRailStandsInItsFourDepots(XCTUnwrap(world.line(id: lineID)), in: world, "onRealTracks=true")
    }

    /// Endpoint stablesFor unlock + multi-depot + station platform overflow:
    /// Nangang (`beyond`) = 10; Zuoying (`stablesFor`) = 21 + Yanchao (`stablesFor`) = 6 + Zuoying station overflow = 3 => 40 sets total.
    private func assertHighSpeedRailStandsInItsFourDepots(_ line: ServiceLine, in world: GameWorld, _ tag: String) throws {
        let depots = try line.depots.map { try XCTUnwrap(world.station(id: $0), tag) }
        XCTAssertEqual(depots.map(\.name).sorted(), ["南港留置線", "烏日基地", "左營機廠", "燕巢總機廠"].sorted(), tag)
        let tracks = Dictionary(uniqueKeysWithValues: depots.map { ($0.name, world.network.platforms(of: $0.id).count) })
        XCTAssertEqual(tracks, ["南港留置線": 10, "烏日基地": 10, "左營機廠": 21, "燕巢總機廠": 6], tag)
        XCTAssertEqual(line.assignedTrains.count, 40, tag)
        var occupied: [String: Int] = [:]
        for trainID in line.assignedTrains {
            let stops = world.stationsStoppedAt(by: trainID)
            XCTAssertEqual(stops.count, 1, tag)
            if let stationID = stops.first, let name = world.station(id: stationID)?.name {
                occupied[name, default: 0] += 1
            }
        }
        XCTAssertEqual(occupied, ["南港留置線": 10, "左營機廠": 21, "燕巢總機廠": 6, "左營": 3], tag)
    }

    /// `RealDepotOSMAlignmentTests.bought("thsrZuoying")`, its offer laid
    /// out beside the other tests' (decision 2541).
    private func boughtDepot() throws -> RealDepotOSMAlignmentTests.Bought {
        let entry = try XCTUnwrap(RealDepotOSMAlignmentTests.sites["thsrZuoying"]), site = entry.site
        XCTAssertEqual(entry.lines, Plan.zuoyingDepot.order)
        let game = try Self.shared().bought(.zuoyingDepot), session = game.session, world = session.world
        game.check(entry.lines)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let depot = try XCTUnwrap(world.stations.first { $0.isDepot && $0.name == site.chinese }, "\(site.chinese) is laid")
        let grades = Dictionary(uniqueKeysWithValues: game.purchases.map { ($0.id, $0.line.rulingGrade) })
        return .init(world: world, frame: frame, site: site, depot: depot.id, session: session, grades: grades)
    }

    // MARK: - Part B: TRA Xinzuoying Surface Geometry (G1–G8)

    /// G1, G5, G6: Surface storey (`nil`, not underground), 5 tracks (2 islands / 4 platform faces +
    /// 1 centre through track), and ruling-grade compliance into the southern underground tunnel portal.
    func testG1G5G6XinzuoyingSurfaceStoreyFiveTracksAndPortalGrade() throws {
        let games = Self.shared()
        games.begin(.pingtungAlone)
        var session = try games.wholeTaiwan()
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.pingtung })
        let railways = try XCTUnwrap(session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let traces = RealRailwayTraces(railways: railways, frame: frame, bounds: session.world.bounds)

        // G1: No underground storey workaround for Xinzuoying.
        let storey = session.realLineLaying.storey(of: real, at: "新左營", railways: railways, frame: frame, traces: traces)
        XCTAssertTrue(storey == nil || (storey?.level == RealTrackLevel.ground && storey?.over == 0), "Xinzuoying must be at surface, got \(String(describing: storey))")

        let game = try games.bought(.pingtungAlone)
        game.check([Self.pingtung])
        session = game.session
        let world = session.world
        let units = Double(WorldCoordinate.unitsPerMetre)

        // G1: Xinzuoying platforms stand on the surface (not tunnel, not viaduct), while Zuoying(Old City) stays tunnel.
        let xinzuoyingKinds = Set(try RealUndergroundTests.platformKinds(of: "新左營", in: world))
        XCTAssertTrue(xinzuoyingKinds.isDisjoint(with: [.tunnel, .viaduct]), "Xinzuoying kinds: \(xinzuoyingKinds)")
        XCTAssertEqual(Set(try RealUndergroundTests.platformKinds(of: "左營(舊城)", in: world)), [.tunnel])

        let xinzuoying = try XCTUnwrap(world.stations.first { !$0.isDepot && $0.name == "新左營" })
        let platforms = world.network.platforms(of: xinzuoying.id)

        // G5: Real 5 tracks (4 platform faces on 2 islands + 1 centre through track).
        XCTAssertEqual(platforms.count, 5, "Xinzuoying must have 5 tracks")
        for platform in platforms {
            let geometry = try XCTUnwrap(world.network.geometry(of: platform.edge))
            let mid = geometry.location(at: (platform.start + platform.end) / 2).position
            let ground = Double(world.groundHeight(at: mid.plan) ?? 0)
            let over = (Double(mid.z) - ground) / units
            XCTAssertEqual(over, 0, accuracy: 3.5, "Xinzuoying platform should stand near surface ground, got over=\(over) m")
        }

        // Verify 3D platform geometry: 2 islands (4 island halves) + 0 platform on the centre through track, 0 floating/buried.
        let snapshot = world.railwaySnapshot()
        let faults = Map3DPlacementAuditTests.platforms(of: xinzuoying.id, at: xinzuoying.point, world: world, session: session, snapshot: snapshot)
        XCTAssertFalse(faults.floating || faults.buried, "Xinzuoying surface platforms must not float or be buried")

        let sceneFrame = Map3DScene.frame(world: world, focus: (x: Double(xinzuoying.location.x), y: Double(xinzuoying.location.y)))
        var builder = Map3DScene.Builder(originX: sceneFrame.originX, originY: sceneFrame.originY, region: sceneFrame.region, world: world)
        _ = builder.addTrack(snapshot)
        // Decision 2235: the map draws the studio's platforms there; these
        // are the game's own, as without its model.
        builder.addPlatforms(snapshot, suppressed: [:])
        let laid = builder.state.platforms.laidPlatforms.filter { $0.station == xinzuoying.id }
        XCTAssertEqual(laid.filter(\.island).count, 4, "Xinzuoying must draw 2 island platforms (4 halves)")
        XCTAssertEqual(laid.filter { !$0.island }.count, 0, "centre through track must draw no extra side platform")

        // G6: Every Pingtung Line edge from Xinzuoying down to Zuoying(Old City) through the tunnel portal
        // stays within the line's ruling grade, and transitions underground past the portal.
        let pingtungTrack = Set(try XCTUnwrap(world.acquisition(of: Self.pingtung)?.track))
        let xinzuoyingCentre = WorldVector(xinzuoying.location)
        let portal = WorldVector(frame.worldPosition(latitude: 22.679569, longitude: 120.298913))
        var sawPortalApproach = false
        for edge in snapshot.edges where pingtungTrack.contains(edge.edge.id) {
            let slope = edge.steepestGrade
            XCTAssertLessThanOrEqual(
                abs(Double(slope.rise)),
                (real.rulingGrade + 0.0001) * Double(slope.run),
                "Xinzuoying–portal edge \(edge.edge.id) exceeds ruling grade \(real.rulingGrade)"
            )
            if world.network.geometry(of: edge.edge.id)?.points.contains(where: { (WorldVector($0.plan) - portal).length < 250 * units }) == true {
                sawPortalApproach = true
            }
        }
        XCTAssertTrue(sawPortalApproach, "Pingtung Line must pass through the southern tunnel portal near (22.679569, 120.298913)")
        XCTAssertGreaterThan((portal - xinzuoyingCentre).length / units, 900, "tunnel portal is ~1.2 km south of Xinzuoying station centre")
    }

    /// G2, G3, G4, G7 in default mode (`[THSR, KRT Red, Pingtung]`):
    /// Decision 2548: bought by default with the 21-track depot and Yanchao's, as with the switch on.
    func testG2G3G4G7DefaultModeThreeRailCoexistenceAndNortheastDepot() throws {
        try assertThreeRailCoexistence(.defaultMode, order: [Self.thsr, Self.krtRed, Self.pingtung], onRealTracks: false)
    }

    /// G2, G3, G4, G7 in `depotsOnRealTracks` mode with reverse buy order (`[Pingtung, KRT Red, THSR]`):
    /// Verifies surface Xinzuoying laid first still clears real 21-track NE THSR Zuoying Depot and KRT Red Line.
    func testG2G3G4G7RealTracksReverseOrderThreeRailCoexistence() throws {
        try assertThreeRailCoexistence(.realTracksReversed, order: [Self.pingtung, Self.krtRed, Self.thsr], onRealTracks: true)
    }

    /// G8: Legacy save compatibility — an existing save whose Xinzuoying tracks were previously built
    /// underground (`-23 m`) reloads with its underground coordinates and tunnel section intact,
    /// triggering no re-laying and requiring no save version bump.
    func testG8OldSavePreservesUndergroundXinzuoyingWithoutRelaying() throws {
        var world = GameWorld.newWholeTaiwanGame(eventSeed: 1806)
        world.setUnlimitedFunds(true)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let units = Double(WorldCoordinate.unitsPerMetre)

        let north = frame.worldPosition(latitude: 22.6892, longitude: 120.3090)
        let south = frame.worldPosition(latitude: 22.6859, longitude: 120.3057)
        let legacyZ = Int64((-23.0 * units).rounded())
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: Int64(north.x.rounded()), y: Int64(north.y.rounded()), z: legacyZ))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: Int64(south.x.rounded()), y: Int64(south.y.rounded()), z: legacyZ))
        let edge = try world.buildTrackEdge(from: n1, to: n2, structure: .automatic, gauge: .cape)
        let mid = PlanPoint(x: Int64(((north.x + south.x) / 2).rounded()), y: Int64(((north.y + south.y) / 2).rounded()))
        let station = try world.buildStation(named: "新左營", at: mid)
        try world.addTrackPlatform(station.id, on: edge, from: 60 * WorldCoordinate.unitsPerMetre, to: 220 * WorldCoordinate.unitsPerMetre)

        let beforeKinds = try RealUndergroundTests.platformKinds(of: "新左營", in: world)
        XCTAssertEqual(Set(beforeKinds), [.tunnel])

        let encoded = try JSONEncoder().encode(SavedGame(world: world))
        let decoded = try JSONDecoder().decode(SavedGame.self, from: encoded)
        let session = GameSession(world: decoded.world, language: .traditionalChinese)

        let reloaded = session.world
        XCTAssertEqual(reloaded.network.nodes.count, world.network.nodes.count)
        XCTAssertEqual(reloaded.network.edges.count, world.network.edges.count)
        for node in reloaded.network.nodes {
            XCTAssertEqual(node.position.z, legacyZ, "legacy underground Xinzuoying node height must stay untouched on reload")
        }
        let afterKinds = try RealUndergroundTests.platformKinds(of: "新左營", in: reloaded)
        XCTAssertEqual(Set(afterKinds), [.tunnel], "legacy underground Xinzuoying save must stay tunnel without re-laying")
    }

    // MARK: - Three-Rail Coexistence Core Helper

    private func assertThreeRailCoexistence(_ plan: Plan, order: [String], onRealTracks: Bool) throws {
        let units = Double(WorldCoordinate.unitsPerMetre)
        let minVerticalClearance = (Double(TrackStructure.clearance) + RealLineLaying.crossingMargin) / units // 10.0 m

        let game = try Self.shared().bought(plan)
        game.check(order)
        XCTAssertEqual(game.session.depotsOnRealTracks, onRealTracks)
        let world = game.session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let tag = "onRealTracks=\(onRealTracks) order=\(order)"

        // G7: Head-end separation — TRA 新左營 stays completely separate from THSR/KRT 左營.
        let xinzuoying = try XCTUnwrap(world.stations.first { !$0.isDepot && $0.name == "新左營" }, tag)
        let zuoyingStations = world.stations.filter { !$0.isDepot && $0.name == "左營" }
        XCTAssertFalse(zuoyingStations.isEmpty, "\(tag): expected THSR/KRT 左營 station")
        let pingtungLine = try XCTUnwrap(world.acquisition(of: Self.pingtung)?.line.flatMap { world.line(id: $0) }, tag)
        XCTAssertEqual(pingtungLine.stops.last, xinzuoying.id, "\(tag): Pingtung head-end must be 新左營")
        XCTAssertFalse(zuoyingStations.map(\.id).contains(xinzuoying.id), "\(tag): 新左營 must not merge with 左營")

        // Verify Zuoying Depot sits strictly NE of Zuoying Station in both modes.
        let zuoyingDepot = try XCTUnwrap(world.stations.first { $0.isDepot && $0.name == "左營機廠" }, tag)
        let depotPlatforms = world.network.platforms(of: zuoyingDepot.id)
        XCTAssertEqual(depotPlatforms.count, 21, tag)
        for platform in depotPlatforms {
            let geometry = try XCTUnwrap(world.network.geometry(of: platform.edge))
            let mid = geometry.location(at: (platform.start + platform.end) / 2).position
            let geo = RealDepotOSMAlignmentTests.geo(mid.plan, in: frame)
            XCTAssertGreaterThan(geo.latitude, 22.690, "\(tag): Zuoying depot siding must lie NE of station, got \(geo)")
            XCTAssertGreaterThan(geo.longitude, 120.312, "\(tag): Zuoying depot siding must lie east of station, got \(geo)")
        }
        // Decision 2548: with the switch off as with it on, the line's three real depots, each once.
        let thsrLineID = try XCTUnwrap(world.acquisition(of: Self.thsr)?.line, tag)
        try assertHighSpeedRailStandsInItsFourDepots(XCTUnwrap(world.line(id: thsrLineID), tag), in: world, tag)

        let centre = WorldVector(xinzuoying.location)
        let traLocal = try Self.boundedPolylines(of: Self.pingtung, within: 3_000 * units, of: centre, in: world)
        let thsrLocal = try Self.boundedPolylines(of: Self.thsr, within: 3_000 * units, of: centre, in: world)
        let krtLocal = try Self.boundedPolylines(of: Self.krtRed, within: 600 * units, of: WorldVector(frame.worldPosition(latitude: 22.6885, longitude: 120.3085)), in: world)

        // G2: Minimum horizontal clearance between TRA and THSR tracks within +/- 1.5 km of Xinzuoying >= 8.0 m.
        let radius = 1_500.0 * units
        let nearTra = traLocal.filter { $0.points.contains { (WorldVector($0.plan) - centre).length <= radius } }
        let nearThsr = thsrLocal.filter { $0.points.contains { (WorldVector($0.plan) - centre).length <= radius } }
        var minHorizontal = Double.infinity
        for a in nearTra {
            for b in nearThsr {
                if a.boxDistance(to: b) >= minHorizontal { continue }
                let d = Self.minPlanarDistance(a.points, b.points)
                if d < minHorizontal { minHorizontal = d }
            }
        }
        XCTAssertGreaterThanOrEqual(
            minHorizontal / units, 8.0,
            "\(tag): TRA–THSR horizontal clearance within +/- 1.5 km is \(minHorizontal / units) m (< 8.0 m)"
        )

        // G3: Zero horizontal intersections between any TRA edge and any THSR Zuoying Depot yard/lead edge.
        let depotEdges = Self.zuoyingDepotEdges(of: Self.thsr, depot: zuoyingDepot.id, in: world, frame: frame)
        XCTAssertFalse(depotEdges.isEmpty, tag)
        let depotPolylines = thsrLocal.filter { depotEdges.contains($0.id) }
        // Decision 2548: and the depot's own tracks keep 12 m or more from every TRA track (188 m measured).
        let depotToTRA = traLocal.flatMap { a in depotPolylines.map { Self.minPlanarDistance(a.points, $0.points) } }.min() ?? .infinity
        XCTAssertGreaterThanOrEqual(depotToTRA / units, 12.0, "\(tag): TRA–Zuoying Depot horizontal clearance")
        var intersections = 0
        for a in traLocal {
            for b in depotPolylines where a.boxesOverlap(b) {
                intersections += Self.planarIntersections(a.points, b.points)
            }
        }
        XCTAssertEqual(intersections, 0, "\(tag): TRA track must have 0 planar intersections with THSR Zuoying Depot")

        // G4: Vertical clearance between TRA surface track and KRT Red Line at northern crossing >= 10.0 m.
        let krtCrossing = WorldVector(frame.worldPosition(latitude: 22.6885, longitude: 120.3085))
        let traCross = traLocal.filter { $0.points.contains { (WorldVector($0.plan) - krtCrossing).length < 400 * units } }
        var checkedCrossing = false
        var minVerticalAtCrossing = Double.infinity
        for a in traCross {
            for b in krtLocal where a.boxesOverlap(b) {
                if let dz = Self.verticalSeparationAtPlanarCrossing(a.points, b.points) {
                    checkedCrossing = true
                    minVerticalAtCrossing = min(minVerticalAtCrossing, dz / units)
                }
            }
        }
        XCTAssertTrue(checkedCrossing, "\(tag): expected planar crossing between TRA and KRT Red Line near (22.6885, 120.3085)")
        XCTAssertGreaterThanOrEqual(
            minVerticalAtCrossing, minVerticalClearance,
            "\(tag): TRA–KRT Red vertical clearance \(minVerticalAtCrossing) m < \(minVerticalClearance) m"
        )
    }

    // MARK: - Geometry Helpers (with AABB Pruning)

    private struct BoundedPolyline {
        let id: TrackEdgeID
        let points: [WorldCoordinate]
        let minX: Double
        let maxX: Double
        let minY: Double
        let maxY: Double

        func boxesOverlap(_ other: BoundedPolyline) -> Bool {
            minX <= other.maxX && maxX >= other.minX && minY <= other.maxY && maxY >= other.minY
        }

        func boxDistance(to other: BoundedPolyline) -> Double {
            let dx = max(0, max(minX - other.maxX, other.minX - maxX))
            let dy = max(0, max(minY - other.maxY, other.minY - maxY))
            return hypot(dx, dy)
        }
    }

    private static func boundedPolylines(of realLineID: String, within radius: Double, of centre: WorldVector, in world: GameWorld) throws -> [BoundedPolyline] {
        let track = Set(try XCTUnwrap(world.acquisition(of: realLineID)?.track))
        var result: [BoundedPolyline] = []
        for edge in world.network.edges where track.contains(edge.id) {
            guard let pts = world.network.geometry(of: edge.id)?.points, pts.count >= 2 else { continue }
            var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
            for p in pts {
                let x = Double(p.x), y = Double(p.y)
                if x < minX { minX = x }; if x > maxX { maxX = x }
                if y < minY { minY = y }; if y > maxY { maxY = y }
            }
            let dx = max(0, max(minX - centre.x, centre.x - maxX))
            let dy = max(0, max(minY - centre.y, centre.y - maxY))
            guard hypot(dx, dy) <= radius else { continue }
            result.append(BoundedPolyline(id: edge.id, points: pts, minX: minX, maxX: maxX, minY: minY, maxY: maxY))
        }
        return result
    }

    private static func zuoyingDepotEdges(of realLineID: String, depot: StationID, in world: GameWorld, frame: RealWorldFrame) -> Set<TrackEdgeID> {
        let depotPlatforms = Set(world.network.platforms(of: depot).map(\.edge))
        let zuoyingStation = world.stations.first { !$0.isDepot && $0.name == "左營" }
        let thsrTrack = Set(world.acquisition(of: realLineID)?.track ?? [])
        var visited: Set<TrackEdgeID> = depotPlatforms
        var frontier: [TrackNodeID] = depotPlatforms.compactMap { world.network.edge($0) }.flatMap { [$0.from, $0.to] }
        var seenNodes = Set<TrackNodeID>()
        var mainlineNodes = Set<TrackNodeID>()
        if let stationID = zuoyingStation?.id {
            for p in world.network.platforms(of: stationID) {
                if let e = world.network.edge(p.edge) { mainlineNodes.insert(e.from); mainlineNodes.insert(e.to) }
            }
        }
        while let nodeID = frontier.popLast() {
            guard seenNodes.insert(nodeID).inserted, !mainlineNodes.contains(nodeID),
                  let node = world.network.node(nodeID) else { continue }
            let geo = RealDepotOSMAlignmentTests.geo(node.position.plan, in: frame)
            guard geo.latitude >= 22.6910 && geo.latitude <= 22.7050 && geo.longitude >= 120.3125 else { continue }
            for end in node.ends where thsrTrack.contains(end.edge) {
                if visited.insert(end.edge).inserted, let edge = world.network.edge(end.edge) {
                    frontier.append(edge.from == nodeID ? edge.to : edge.from)
                }
            }
        }
        return visited
    }

    private static func minPlanarDistance(_ a: [WorldCoordinate], _ b: [WorldCoordinate]) -> Double {
        var best = Double.infinity
        for (p1, p2) in zip(a, a.dropFirst()) {
            let a1 = WorldVector(p1.plan), a2 = WorldVector(p2.plan)
            for (q1, q2) in zip(b, b.dropFirst()) {
                let b1 = WorldVector(q1.plan), b2 = WorldVector(q2.plan)
                let d = segmentDistance(a1, a2, b1, b2)
                if d < best { best = d }
            }
        }
        return best
    }

    private static func planarIntersections(_ a: [WorldCoordinate], _ b: [WorldCoordinate]) -> Int {
        var count = 0
        for (p1, p2) in zip(a, a.dropFirst()) {
            let a1 = WorldVector(p1.plan), a2 = WorldVector(p2.plan)
            for (q1, q2) in zip(b, b.dropFirst()) {
                let b1 = WorldVector(q1.plan), b2 = WorldVector(q2.plan)
                if segmentIntersection(a1, a2, b1, b2) != nil { count += 1 }
            }
        }
        return count
    }

    private static func verticalSeparationAtPlanarCrossing(_ a: [WorldCoordinate], _ b: [WorldCoordinate]) -> Double? {
        var best: Double?
        for (p1, p2) in zip(a, a.dropFirst()) {
            let a1 = WorldVector(p1.plan), a2 = WorldVector(p2.plan)
            for (q1, q2) in zip(b, b.dropFirst()) {
                let b1 = WorldVector(q1.plan), b2 = WorldVector(q2.plan)
                if let (t, u) = segmentIntersection(a1, a2, b1, b2) {
                    let za = Double(p1.z) + t * Double(p2.z - p1.z)
                    let zb = Double(q1.z) + u * Double(q2.z - q1.z)
                    let dz = abs(za - zb)
                    best = best.map { min($0, dz) } ?? dz
                }
            }
        }
        return best
    }

    private static func segmentIntersection(_ a: WorldVector, _ b: WorldVector, _ c: WorldVector, _ d: WorldVector) -> (Double, Double)? {
        let r = b - a, s = d - c
        let denom = r.x * s.y - r.y * s.x
        guard abs(denom) > 1e-6 else { return nil }
        let ca = c - a
        let t = (ca.x * s.y - ca.y * s.x) / denom
        let u = (ca.x * r.y - ca.y * r.x) / denom
        guard t >= 0 && t <= 1 && u >= 0 && u <= 1 else { return nil }
        return (t, u)
    }

    private static func segmentDistance(_ a: WorldVector, _ b: WorldVector, _ c: WorldVector, _ d: WorldVector) -> Double {
        if segmentIntersection(a, b, c, d) != nil { return 0 }
        return min(
            min(a.distance(toSegment: c, d), b.distance(toSegment: c, d)),
            min(c.distance(toSegment: a, b), d.distance(toSegment: a, b))
        )
    }
}
