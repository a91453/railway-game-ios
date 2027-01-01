import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1694: a depot laid on its real tracks
/// (``RealLineDepotSite/traced``) stands where the real one does: every
/// train on a real stabling track, at the height the real track stands,
/// with nothing of it floating, buried or steeper than its line. The
/// helpers here buy a depot's line on its real map and read the game's
/// track back as latitude and longitude.
@MainActor
final class RealDepotOSMAlignmentTests: XCTestCase {
    /// How far a train may stand from the real track it stands on.
    static let nearest = 15.0

    /// Every depot with a site on its real tracks is one this class
    /// buys, so none is added unchecked; and each takes the place of a
    /// depot the game has, of the same line and name.
    func testEveryDepotOnRealTracksIsChecked() throws {
        XCTAssertEqual(RealLineDepotSite.onRealTracks.map(\.english).sorted(), Self.sites.values.map(\.site.english).sorted())
        let addedOnRealTracks: Set<String> = ["燕巢總機廠"]
        for site in RealLineDepotSite.onRealTracks {
            XCTAssertNotNil(site.traced, site.english)
            XCTAssertEqual(site.sidings, site.traced?.berths.count, site.english)
            XCTAssertEqual(
                RealLineDepotSite.all.filter { $0.line == site.line && $0.chinese == site.chinese }.count,
                addedOnRealTracks.contains(site.chinese) ? 0 : 1,
                site.english
            )
            XCTAssertEqual(RealLineDepotSite.sites(of: site.line, onRealTracks: true).filter { $0.traced != nil && $0.chinese == site.chinese }.count, 1, site.english)
            XCTAssertTrue(RealLineDepotSite.sites(of: site.line).allSatisfy { $0.traced == nil }, site.english)
        }
    }

    /// Decision 1694: a depot whose real lead leaves the line toward one
    /// end only stays off in the game until an empty run can turn round
    /// at a station on its way to it (``GameSession/depotsOnRealTracks``).
    /// Decision 1700: one past the line's end, which a train runs on
    /// into, is what the line is bought with (``RealLineDepotSite/boughtOnRealTracks``);
    /// decision 1730, Hakata General's beside the line too;
    /// ``RealLineDepotSite/sites(of:onRealTracks:)`` still names the old
    /// one, which a save bought before stands on.
    func testTheGameLaysOnlyThoseATrainRunsOnInto() throws {
        XCTAssertFalse(try YilanLineSaleTests.game(at: 22.66, 120.49).depotsOnRealTracks)
        XCTAssertTrue(RealLineDepotSite.all.allSatisfy { $0.traced == nil })
        // Decision 1730: and one beside the line measured no worse under
        // either rules, named here (docs/decisions/1730.md).
        // Decision 1754: the Wenhu Line's two and Danhai's.
        // Decision 1990: Kumamoto General's at Tomiai.
        // Decision 2416: Hineno's.
        // Decision 2548: the High Speed Rail's three, Yanchao's beside
        // the line's own, having none of them to take the place of.
        XCTAssertEqual(RealLineDepotSite.boughtOnRealTracks.map(\.chinese), ["安坑機廠", "大寮機廠", "北屯機廠", "博多綜合車輛所", "內湖機廠", "木柵機廠", "淡海機廠", "熊本綜合車輛所", "日根野支所", "烏日基地", "左營機廠", "燕巢總機廠"])
        XCTAssertTrue(RealLineDepotSite.boughtOnRealTracks.allSatisfy { $0.traced != nil })
        let bought = Set(RealLineDepotSite.boughtOnRealTracks.map(\.english))
        for site in RealLineDepotSite.onRealTracks {
            let laid = RealLineDepotSite.bought(with: site.line, onRealTracks: false, blockSections: true).filter { $0.traced != nil && $0.chinese == site.chinese }
            XCTAssertEqual(laid.count, bought.contains(site.english) ? 1 : 0, site.english)
            XCTAssertEqual(RealLineDepotSite.bought(with: site.line, onRealTracks: true).filter { $0.traced != nil && $0.chinese == site.chinese }.count, 1, site.english)
            XCTAssertEqual(
                RealLineDepotSite.bought(with: site.line, onRealTracks: false).count,
                RealLineDepotSite.sites(of: site.line).count + (site.line == ThsrSaleTests.id ? 1 : 0), site.english
            )
        }
    }

    /// Decision 1858: the Wenhu Line's two and Danhai's stand several
    /// trains to a track behind one shared lead, so a world without block
    /// sections is sold their lines with their own yards; the other depots
    /// of ``RealLineDepotSite/boughtOnRealTracks`` are laid there either
    /// way, and with the laying's switch on all of them are.
    func testDepotsBehindOneSharedLeadAreLaidOnlyWithBlockSections() {
        let only = RealLineDepotSite.onRealTracksWithBlockSectionsOnly
        XCTAssertEqual(only, ["內湖機廠", "木柵機廠", "淡海機廠"])
        XCTAssertEqual(only.subtracting(RealLineDepotSite.boughtOnRealTracks.map(\.chinese)), [])
        func traced(_ site: RealLineDepotSite, onRealTracks: Bool, blockSections: Bool) -> [Bool] {
            RealLineDepotSite.bought(with: site.line, onRealTracks: onRealTracks, blockSections: blockSections)
                .filter { $0.chinese == site.chinese }.map { $0.traced != nil }
        }
        for site in RealLineDepotSite.boughtOnRealTracks {
            XCTAssertEqual(traced(site, onRealTracks: false, blockSections: true), [true], site.english)
            XCTAssertEqual(traced(site, onRealTracks: false, blockSections: false), [!only.contains(site.chinese)], site.english)
            XCTAssertEqual(traced(site, onRealTracks: true, blockSections: false), [true], site.english)
        }
        for (line, own, real) in [("trtc:BR", [22, 22], [8, 11]), ("ntdlrt:V", [9], [3])] {
            XCTAssertEqual(RealLineDepotSite.bought(with: line, onRealTracks: false, blockSections: false).map(\.sidings), own, line)
            XCTAssertEqual(RealLineDepotSite.bought(with: line, onRealTracks: false, blockSections: true).map(\.sidings), real, line)
        }
    }

    /// The table the tool writes is what the laying reads it as: every
    /// berth's way starts at the same switch, two ways share their nodes
    /// up to the switch they part at and none after, no two berths are
    /// one track, and each has a train's length of track of its own.
    func testEveryTraceIsATreeOfRealTracks() throws {
        for site in RealLineDepotSite.onRealTracks {
            let trace = try XCTUnwrap(site.traced)
            XCTAssertEqual(Set(trace.berths.map(\.way)).count, trace.berths.count, site.english)
            XCTAssertEqual(Set(trace.berths.compactMap(\.nodes.first)), [0], site.english)
            for berth in trace.berths {
                XCTAssertTrue(berth.nodes.allSatisfy(trace.nodes.indices.contains), "\(site.english) way \(berth.way)")
                XCTAssertEqual(Set(berth.nodes).count, berth.nodes.count, "\(site.english) way \(berth.way) runs over a node twice")
            }
            let length = RealBranchLine.platformLength(cars: site.sidingCars ?? RealWorldDemo.cars, of: nil, real: false)
            let need = RealLineDepotLayout.Traced.need(length) / RealLineAcquisition.metre
            for (a, first) in trace.berths.enumerated() {
                var own = Set(first.nodes)
                for (b, second) in trace.berths.enumerated() where a != b {
                    let shared = zip(first.nodes, second.nodes).prefix { $0 == $1 }.count
                    XCTAssertGreaterThan(shared, 0, "\(site.english) ways \(first.way) and \(second.way)")
                    XCTAssertTrue(
                        Set(first.nodes.dropFirst(shared)).isDisjoint(with: second.nodes.dropFirst(shared)),
                        "\(site.english) ways \(first.way) and \(second.way) meet again after they part"
                    )
                    own.subtract(second.nodes)
                }
                let firstOwn = first.nodes.firstIndex(where: own.contains) ?? first.nodes.count
                let alone = first.nodes[max(0, firstOwn - 1)...].map { (trace.nodes[$0].latitude, trace.nodes[$0].longitude) }
                let metres = zip(alone, alone.dropFirst()).reduce(0) { $0 + TaitungLineSaleTests.metres($1.0, $1.1) }
                XCTAssertGreaterThanOrEqual(metres, need, "\(site.english) way \(first.way) has \(metres) m of its own")
            }
        }
    }

    // MARK: - Lines with several depots (decision 2435)

    /// Lines bought together, the depots on their real tracks or not.
    private struct Purchase: Hashable {
        let lines: [String]
        let onRealTracks: Bool
    }

    /// What this class bought for more than one of its depots (the THSR's
    /// three, the Kyushu Shinkansen's three ...), only read from then on,
    /// and the depots of ``sites`` still to be checked on it: let go with
    /// the last of them, or with the class.
    private static var shared: [Purchase: (bought: Bought, waiting: Set<String>)] = [:]

    override class func tearDown() {
        MainActor.assumeIsolated {
            shared = [:]
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// The depot named `name` as ``bought(_:onRealTracks:file:line:)``
    /// gives it, its lines bought once for all their depots. Entries of
    /// ``sites`` with the same lines open the same game.
    private static func boughtOnce(_ name: String, onRealTracks: Bool, file: StaticString, line: UInt) throws -> Bought {
        let entry = try XCTUnwrap(sites[name], "\(name) is not one of \(sites.keys.sorted())", file: file, line: line)
        let key = Purchase(lines: entry.lines, onRealTracks: onRealTracks)
        let depots = Set(sites.filter { $0.value.lines == entry.lines }.keys)
        guard depots.count > 1 else { return try bought(entry, onRealTracks: onRealTracks, file: file, line: line) }
        let held = try shared[key] ?? (bought(entry, onRealTracks: onRealTracks, file: file, line: line), depots)
        let waiting = held.waiting.subtracting([name])
        shared[key] = waiting.isEmpty ? nil : (held.bought, waiting)
        return try held.bought.with(entry.site, file: file, line: line)
    }

    /// ``assertStandsOnItsRealTracks(_:bought:ownYards:file:line:)`` of a depot
    /// of ``sites``.
    private func check(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws {
        try Self.assertStandsOnItsRealTracks(
            name, bought: Self.boughtOnce(name, onRealTracks: true, file: file, line: line),
            ownYards: { try Self.boughtOnce(name, onRealTracks: false, file: file, line: line) }, file: file, line: line
        )
    }

    func testChaozhouStandsOnItsRealTracks() throws {
        try check("chaozhou")
    }

    func testAnkengStandsOnItsRealTracks() throws {
        try check("ankeng")
    }

    func testDaliaoStandsOnItsRealTracks() throws {
        try check("daliao")
    }

    func testBeitunStandsOnItsRealTracks() throws {
        try check("beitun")
    }

    func testHakataGeneralStandsOnItsRealTracks() throws {
        try check("hakataGeneral")
    }

    func testTorikaiStandsOnItsRealTracks() throws {
        try check("torikai")
    }

    func testKaohsiungSouthStandsOnItsRealTracks() throws {
        try check("kaohsiungSouth")
    }

    func testKaohsiungNorthStandsOnItsRealTracks() throws {
        try check("kaohsiungNorth")
    }

    func testNeihuStandsOnItsRealTracks() throws {
        try check("neihu")
    }

    func testMuzhaStandsOnItsRealTracks() throws {
        try check("muzha")
    }

    func testDanhaiStandsOnItsRealTracks() throws {
        try check("danhai")
    }

    func testTaitungStandsOnItsRealTracks() throws {
        try check("taitung")
    }

    func testHualienStandsOnItsRealTracks() throws {
        try check("hualien")
    }

    func testSanxiaStandsOnItsRealTracks() throws {
        try check("sanxia")
    }

    func testHinenoStandsOnItsRealTracks() throws {
        try check("hineno")
    }

    func testSaidaijiStandsOnItsRealTracks() throws {
        try check("saidaiji")
    }

    func testQingpuStandsOnItsRealTracks() throws {
        try check("qingpu")
    }

    func testLuzhuStandsOnItsRealTracks() throws {
        try check("luzhu")
    }

    func testTomiaiStandsOnItsRealTracks() throws {
        try check("tomiai")
    }

    func testSendaiStandsOnItsRealTracks() throws {
        try check("sendai")
    }

    func testKlrtStandsOnItsRealTracks() throws {
        try check("klrt")
    }

    func testShisizhangStandsOnItsRealTracks() throws {
        try check("shisizhang")
    }

    func testThsrWuriStandsOnItsRealTracks() throws {
        try check("thsrWuri")
    }

    func testThsrZuoyingStandsOnItsRealTracks() throws {
        try check("thsrZuoying")
    }

    func testThsrYanchaoStandsOnItsRealTracks() throws {
        try check("thsrYanchao")
    }

    func testYilanDepotStandsOnItsRealTracks() throws {
        try check("yilanDepot")
    }

    func testYilanSuaoxinStandsOnItsRealTracks() throws {
        try check("yilanSuaoxin")
    }

    /// Decision 1694's check of the depot `name`: each of its platforms'
    /// ends and middle within ``nearest`` metres of one real stabling
    /// track, a track to each platform; each as that track stands (on the
    /// ground within 3 m of it, on a bridge 4 m or more over it, in a
    /// tunnel as far under); the lead leaving the line within 50 m of the
    /// real switch; and the placement audit's rules of grade and of
    /// floating or buried platforms.
    /// `already`, checked as it was bought there instead of with every
    /// depot of its line on its real tracks; `ownYards`, the line with the
    /// game's own yards, bought here when not given.
    static func assertStandsOnItsRealTracks(_ name: String, bought already: Bought? = nil, ownYards: (() throws -> Bought)? = nil, file: StaticString = #filePath, line: UInt = #line) throws {
        let bought = try already ?? Self.bought(name, file: file, line: line)
        let world = bought.world, frame = bought.frame
        let trace = try XCTUnwrap(bought.site.traced, "\(name) has a trace", file: file, line: line)
        let units = Double(WorldCoordinate.unitsPerMetre)
        func place(_ index: Int) -> (Double, Double) { (trace.nodes[index].latitude, trace.nodes[index].longitude) }
        // The track that is a berth's alone, from the last switch on.
        func own(_ berth: RealLineDepotTrace.Berth) -> [(Double, Double)] {
            let others = Set(trace.berths.filter { $0.way != berth.way }.flatMap(\.nodes))
            let first = berth.nodes.firstIndex { !others.contains($0) } ?? 0
            return berth.nodes[max(0, first - 1)...].map(place)
        }
        let platforms = world.network.platforms(of: bought.depot)
        XCTAssertEqual(platforms.count, trace.berths.count, file: file, line: line)
        XCTAssertEqual(platforms.count, bought.site.sidings, file: file, line: line)
        var stoodOn: Set<Int64> = []
        for platform in platforms {
            let geometry = try XCTUnwrap(world.network.geometry(of: platform.edge), file: file, line: line)
            let points = [platform.start, (platform.start + platform.end) / 2, platform.end].map { geometry.location(at: $0).position }
            let at = points.map { point -> (Double, Double) in
                let geo = Self.geo(point.plan, in: frame)
                return (geo.latitude, geo.longitude)
            }
            let berth = try XCTUnwrap(
                trace.berths.min { TaitungLineSaleTests.metres(at[1], from: own($0)) < TaitungLineSaleTests.metres(at[1], from: own($1)) },
                file: file, line: line
            )
            XCTAssertTrue(stoodOn.insert(berth.way).inserted, "two platforms on way \(berth.way)", file: file, line: line)
            for point in at {
                let away = TaitungLineSaleTests.metres(point, from: own(berth))
                XCTAssertLessThanOrEqual(away, Self.nearest, "\(name) \(platform.edge) is \(away) m from way \(berth.way)", file: file, line: line)
            }
            let level = try XCTUnwrap(berth.nodes.last.map { trace.nodes[$0].level }, file: file, line: line)
            for point in points {
                let over = (Double(point.z) - Double(world.groundHeight(at: point.plan) ?? 0)) / units
                switch level {
                case .surface:
                    // On a slope the yard is level with the highest ground
                    // the laying reads round it, 16 m either side.
                    let round = [(-16.0, -16.0), (-16, 16), (16, -16), (16, 16), (0, 0)].map { dx, dy -> Double in
                        let at = PlanPoint(x: point.x + Int64(dx * units), y: point.y + Int64(dy * units))
                        return abs(Double(point.z) - Double(world.groundHeight(at: at) ?? 0)) / units
                    }
                    XCTAssertLessThanOrEqual(round.min() ?? over, 3, "\(name) way \(berth.way) is on the ground", file: file, line: line)
                case .elevated: XCTAssertGreaterThanOrEqual(over, 4, "\(name) way \(berth.way) is on a bridge", file: file, line: line)
                case .tunnel: XCTAssertLessThanOrEqual(over, -4, "\(name) way \(berth.way) is in a tunnel", file: file, line: line)
                }
            }
        }
        // The lead leaves the line near the real switch: a node there with
        // a third track off it. And the game has track along every real
        // track a train takes to a berth, from 150 m past the switch on.
        let root = try XCTUnwrap(trace.berths.first?.nodes.first.map(place), file: file, line: line)
        let turnouts = world.network.nodes.filter { $0.ends.count >= 3 }.map { node -> Double in
            let geo = Self.geo(node.position.plan, in: frame)
            return TaitungLineSaleTests.metres((geo.latitude, geo.longitude), root)
        }
        // Decision 1700: a depot past the line's end has no such switch:
        // the line itself runs on over the real lead, checked from its
        // first node on.
        let past = bought.site.beyond != nil
        if !past {
            XCTAssertLessThanOrEqual(try XCTUnwrap(turnouts.min(), file: file, line: line), 50, "\(name)'s lead leaves the line at the real switch", file: file, line: line)
        }
        let real = Set(trace.berths.flatMap(\.nodes)).sorted().filter { past || TaitungLineSaleTests.metres(place($0), root) > 150 }
            .map { WorldVector(frame.worldPosition(latitude: trace.nodes[$0].latitude, longitude: trace.nodes[$0].longitude)) }
        let low = WorldVector(x: real.map(\.x).min() ?? 0, y: real.map(\.y).min() ?? 0), high = WorldVector(x: real.map(\.x).max() ?? 0, y: real.map(\.y).max() ?? 0)
        let margin = 50 * units
        let tracks = world.network.edges.compactMap { world.network.geometry(of: $0.id)?.points.map { WorldVector($0.plan) } }.filter { points in
            points.contains { $0.x > low.x - margin && $0.x < high.x + margin && $0.y > low.y - margin && $0.y < high.y + margin }
        }
        for point in real {
            let away = tracks.flatMap { zip($0, $0.dropFirst()).map { point.distance(toSegment: $0, $1) } }.min() ?? .infinity
            let geo = Self.geo(point.plan, in: frame)
            XCTAssertLessThanOrEqual(away / units, 8, "\(name): no track at \(geo.latitude), \(geo.longitude)", file: file, line: line)
        }

        let snapshot = world.railwaySnapshot()
        let grades = Dictionary(uniqueKeysWithValues: bought.session.buyableRealLines.map { ($0.id, $0.rulingGrade) })
            .merging(bought.grades) { _, bought in bought }
        var steep = Map3DPlacementAuditTests.overGrade(world: world, snapshot: snapshot, grades: grades)
        if !steep.isEmpty, let entry = sites[name] {
            // Decision 1714: on a line of several depots, not what it has
            // with the game's own yard here too (the Kyushu Shinkansen's
            // lead at Tomiai, 100 km from Hakata's).
            let own = try ownYards?() ?? Self.bought(entry, onRealTracks: false, file: file, line: line)
            let known = Map3DPlacementAuditTests.overGrade(world: own.world, snapshot: own.world.railwaySnapshot(), grades: grades)
            steep.removeAll(where: known.contains)
        }
        XCTAssertEqual(steep, [], file: file, line: line)
        let station = try XCTUnwrap(world.station(id: bought.depot), file: file, line: line)
        let faults = Map3DPlacementAuditTests.platforms(of: station.id, at: station.point, world: world, session: bought.session, snapshot: snapshot)
        XCTAssertFalse(faults.floating || faults.buried, "\(name) floats or is buried", file: file, line: line)
    }

    /// A line bought on its real map, and its depot's site.
    struct Bought {
        let world: GameWorld
        let frame: RealWorldFrame
        let site: RealLineDepotSite
        let depot: StationID
        let session: GameSession
        /// The ruling grade of each line bought.
        let grades: [String: Double]

        /// The same purchase, kept to be looked at for its depot `site`.
        @MainActor
        func with(_ site: RealLineDepotSite, file: StaticString = #filePath, line: UInt = #line) throws -> Bought {
            let depot = try XCTUnwrap(world.stations.first { $0.isDepot && $0.name == site.chinese }, "\(site.chinese) is laid", file: file, line: line)
            return Bought(world: world, frame: frame, site: site, depot: depot.id, session: session.kept(), grades: grades)
        }
    }

    /// The depot named `name` (``sites``) on its real tracks, its line
    /// bought on the real ground with unlimited funds.
    static func bought(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> Bought {
        let entry = try XCTUnwrap(sites[name], "\(name) is not one of \(sites.keys.sorted())", file: file, line: line)
        return try bought(entry, onRealTracks: true, file: file, line: line)
    }

    /// The depot of `entry` (see ``sites``), its line bought on the real
    /// ground with unlimited funds; `onRealTracks`, with the depots laid
    /// on their real tracks.
    static func bought(
        _ entry: (site: RealLineDepotSite, game: @MainActor () throws -> GameSession, lines: [String]), onRealTracks: Bool,
        file: StaticString = #filePath, line: UInt = #line
    ) throws -> Bought {
        let site = entry.site, session = try entry.game(), ids = entry.lines
        session.depotsOnRealTracks = onRealTracks
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        let grades = Dictionary(uniqueKeysWithValues: session.buyableRealLines.filter { ids.contains($0.id) }.map { ($0.id, $0.rulingGrade) })
        if ids.count == 1 {
            let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == ids[0] }, "\(ids[0]) on sale", file: file, line: line)
            let offer = session.realLineOffer(for: real)
            XCTAssertNil(offer.problem, offer.problem ?? "", file: file, line: line)
            XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "", file: file, line: line)
        } else {
            let bundle = try XCTUnwrap(session.realLineBundles.first { $0.first.id == ids[0] }, "\(ids[0]) on sale", file: file, line: line)
            let offer = session.realLineBundleOffer(for: bundle)
            XCTAssertNil(offer.problem, offer.problem ?? "", file: file, line: line)
            XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "", file: file, line: line)
        }
        let world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world), file: file, line: line)
        let depot = try XCTUnwrap(world.stations.first { $0.isDepot && $0.name == site.chinese }, "\(site.chinese) is laid", file: file, line: line)
        return Bought(world: world, frame: frame, site: site, depot: depot.id, session: session, grades: grades)
    }

    /// Each depot on its real tracks by the name its trace has in the
    /// tool's output: its site, a new game on its map and the lines to buy.
    static let sites: [String: (site: RealLineDepotSite, game: @MainActor () throws -> GameSession, lines: [String])] = [
        "chaozhou": (RealLineDepotSite.chaozhouOnRealTracks, { try YilanLineSaleTests.game(at: 22.66, 120.49) }, [RealBranchLine.pingtungLine]),
        "ankeng": (RealLineDepotSite.ankengOnRealTracks, { try RealLineAcquisitionTests.game(round: "ntalrt:K", side: 1 << 21, heights: true) }, ["ntalrt:K"]),
        "daliao": (RealLineDepotSite.daliaoOnRealTracks, { try RealLineAcquisitionTests.game(round: "krtc:KO", side: 1 << 21, heights: true) }, ["krtc:KO"]),
        "beitun": (RealLineDepotSite.beitunOnRealTracks, { try RealLineAcquisitionTests.game(round: "tmrt:TG", side: 1 << 21, heights: true) }, ["tmrt:TG"]),
        "hakataGeneral": (RealLineDepotSite.hakataGeneralOnRealTracks, { try TimetableCheckupAllBoughtTests.fukuoka(rules: .realistic) }, ["kyushushinkansen:KS"]),
        "torikai": (RealLineDepotSite.torikaiOnRealTracks, { try TimetableCheckupAllBoughtTests.kansai(rules: .realistic) }, ["tokaidoshinkansen:TK"]),
        "kaohsiungSouth": (RealLineDepotSite.kaohsiungSouthOnRealTracks, { try RealLineAcquisitionTests.game(round: "krtc:KR", side: 1 << 21, heights: true) }, ["krtc:KR"]),
        "kaohsiungNorth": (RealLineDepotSite.kaohsiungNorthOnRealTracks, { try RealLineAcquisitionTests.game(round: "krtc:KR", side: 1 << 21, heights: true) }, ["krtc:KR"]),
        "neihu": (RealLineDepotSite.neihuOnRealTracks, { try RealLineAcquisitionTests.game(round: "trtc:BR", side: 1 << 21, heights: true) }, ["trtc:BR"]),
        "muzha": (RealLineDepotSite.muzhaOnRealTracks, { try RealLineAcquisitionTests.game(round: "trtc:BR", side: 1 << 21, heights: true) }, ["trtc:BR"]),
        "danhai": (RealLineDepotSite.danhaiOnRealTracks, { try RealLineAcquisitionTests.game(round: "ntdlrt:V", side: 1 << 21, heights: true) }, ["ntdlrt:V"]),
        // Decision 1767: on the maps the depot reports buy the two lines on.
        "taitung": (
            RealLineDepotSite.taitungOnRealTracks,
            { try RealLineAcquisitionTests.game(round: "臺東線", balance: Money(1_000_000_000_000), side: 1 << 24, heights: true) }, [RealBranchLine.taitungLine]
        ),
        "hualien": (
            RealLineDepotSite.hualienOnRealTracks,
            { try RealLineAcquisitionTests.game(round: "北迴線", balance: Money(1_000_000_000_000), side: 1 << 23, heights: true) }, [RealBranchLine.northLinkLine]
        ),
        "sanxia": (RealLineDepotSite.sanxiaOnRealTracks, { try RealLineAcquisitionTests.game(round: "sanying:LB", side: 1 << 21, heights: true) }, ["sanying:LB"]),
        "hineno": (RealLineDepotSite.hinenoOnRealTracks, { try TimetableCheckupAllBoughtTests.kansai(rules: .realistic) }, ["jrwest:R"]),
        "saidaiji": (RealLineDepotSite.saidaijiOnRealTracks, { try TimetableCheckupAllBoughtTests.kansai(rules: .realistic) }, ["hanshin:HS", "hanshin:HSN", "kintetsu:A"]),
        "qingpu": (RealLineDepotSite.qingpuOnRealTracks, { try RealLineAcquisitionTests.game(round: "tymc:A", side: 1 << 22, heights: true) }, ["tymc:A"]),
        "luzhu": (RealLineDepotSite.luzhuOnRealTracks, { try RealLineAcquisitionTests.game(round: "tymc:A", side: 1 << 22, heights: true) }, ["tymc:A"]),
        "tomiai": (RealLineDepotSite.tomiaiOnRealTracks, { try TimetableCheckupAllBoughtTests.fukuoka(rules: .realistic) }, ["kyushushinkansen:KS"]),
        "sendai": (RealLineDepotSite.sendaiOnRealTracks, { try TimetableCheckupAllBoughtTests.fukuoka(rules: .realistic) }, ["kyushushinkansen:KS"]),
        "klrt": (RealLineDepotSite.klrtOnRealTracks, { try RealLineAcquisitionTests.game(round: "krtc:C", side: 1 << 21, heights: true) }, ["krtc:C"]),
        "shisizhang": (RealLineDepotSite.shisizhangOnRealTracks, { try RealLineAcquisitionTests.game(round: "trtc:Y", side: 1 << 21, heights: true) }, ["trtc:Y"]),
        "thsrWuri": (
            RealLineDepotSite.thsrWuriOnRealTracks,
            { try RealLineAcquisitionTests.game(round: ThsrSaleTests.id, balance: Money(1_000_000_000_000), side: 1 << 25, heights: true, rules: .realistic) },
            [ThsrSaleTests.id]
        ),
        "thsrZuoying": (
            RealLineDepotSite.thsrZuoyingOnRealTracks,
            { try RealLineAcquisitionTests.game(round: ThsrSaleTests.id, balance: Money(1_000_000_000_000), side: 1 << 25, heights: true, rules: .realistic) },
            [ThsrSaleTests.id]
        ),
        "thsrYanchao": (
            RealLineDepotSite.thsrYanchaoOnRealTracks,
            { try RealLineAcquisitionTests.game(round: ThsrSaleTests.id, balance: Money(1_000_000_000_000), side: 1 << 25, heights: true, rules: .realistic) },
            [ThsrSaleTests.id]
        ),
        "yilanDepot": (
            RealLineDepotSite.yilanDepotOnRealTracks,
            { try RealLineAcquisitionTests.game(round: RealBranchLine.yilanNetwork, balance: Money(1_000_000_000_000), side: 1 << 23, heights: true) },
            [RealBranchLine.yilanLine]
        ),
        "yilanSuaoxin": (
            RealLineDepotSite.yilanSuaoxinOnRealTracks,
            { try RealLineAcquisitionTests.game(round: RealBranchLine.yilanNetwork, balance: Money(1_000_000_000_000), side: 1 << 23, heights: true) },
            [RealBranchLine.yilanLine]
        ),
    ]

    /// Where a point of `frame`'s world is: latitude, longitude.
    static func geo(_ point: PlanPoint, in frame: RealWorldFrame) -> (latitude: Double, longitude: Double) {
        let units = Double(WorldCoordinate.unitsPerMetre), perMetre = frame.mapPointsPerMetre
        let east = (Double(point.x) - frame.middleX) / units, south = (Double(point.y) - frame.middleY) / units
        let longitude = (RealWorldFrame.mercatorX(frame.anchor.longitudeDegrees) + east * perMetre) / RealWorldFrame.worldPoints * 360 - 180
        let y = RealWorldFrame.mercatorY(frame.anchor.latitudeDegrees) + south * perMetre
        let latitude = atan(sinh(Double.pi * (1 - 2 * y / RealWorldFrame.worldPoints))) * 180 / .pi
        return (latitude, longitude)
    }

    /// The game's track within `reach` metres of `bought`'s depot, for
    /// `tools/rail-depots/plot_real_depot.py`: each edge's points (latitude,
    /// longitude, metres over the sea, metres over the ground), what
    /// carries it, and the platforms and stations there.
    static func dump(_ bought: Bought, reach: Double, at: (latitude: Double, longitude: Double)? = nil) -> [String: Any] {
        let world = bought.world, frame = bought.frame
        let units = Double(WorldCoordinate.unitsPerMetre)
        let middle = frame.worldPosition(
            latitude: at?.latitude ?? (bought.site.yard.start.latitude + bought.site.yard.end.latitude) / 2,
            longitude: at?.longitude ?? (bought.site.yard.start.longitude + bought.site.yard.end.longitude) / 2
        )
        func near(_ point: PlanPoint) -> Bool {
            let (dx, dy) = (Double(point.x) - middle.x, Double(point.y) - middle.y)
            return (dx * dx + dy * dy).squareRoot() / units < reach
        }
        func row(_ point: WorldCoordinate) -> [Double] {
            let at = geo(point.plan, in: frame)
            let ground = Double(world.groundHeight(at: point.plan) ?? 0)
            return [at.latitude, at.longitude, Double(point.z) / units, (Double(point.z) - ground) / units]
        }
        var edges: [[String: Any]] = []
        for edge in world.network.edges {
            guard let geometry = world.network.geometry(of: edge.id), geometry.points.contains(where: { near($0.plan) }) else { continue }
            let platforms = world.network.platforms.filter { $0.edge == edge.id }.map { platform -> [String: Any] in
                [
                    "station": world.station(id: platform.station)?.name ?? "",
                    "depot": world.station(id: platform.station)?.isDepot ?? false,
                    "from": row(geometry.location(at: platform.start).position), "to": row(geometry.location(at: platform.end).position),
                ]
            }
            edges.append([
                "id": "\(edge.id)", "from": "\(edge.from)", "to": "\(edge.to)", "structure": edge.structure.rawValue,
                "length": Double(edge.length) / units, "points": geometry.points.map(row), "platforms": platforms,
            ])
        }
        let stations = world.stations.filter { near($0.location) }.map { station -> [String: Any] in
            let at = geo(station.location, in: frame)
            return ["name": station.name, "depot": station.isDepot, "at": [at.latitude, at.longitude]]
        }
        return ["site": bought.site.english, "edges": edges, "stations": stations]
    }
}
