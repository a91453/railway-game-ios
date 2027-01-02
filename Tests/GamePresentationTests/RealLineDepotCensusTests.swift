import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1445. Keep the timetable audit in the short shard. As in
/// RealLineDualGroundTests, opt in to the full maps and long simulations.
@MainActor
final class RealLineDepotCensusTests: XCTestCase {
    private typealias Map = RealLineDualGroundTests.Map

    private func report(_ message: String) {
        FileHandle.standardError.write(Data("DEPOT_CENSUS \(message)\n".utf8))
    }

    private func requireFullCensus() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEPOT_CENSUS"] == "1",
                          "Set DEPOT_CENSUS=1 for whole maps and two-day runs (decision 1445).")
    }

    // MARK: - Timetables

    /// Use the table for the trains, which may cover more stops than
    /// the track laid. Kumamoto B, for instance, has 21 / 9 / 8 sets
    /// in the standalone / after / through tables respectively.
    private static let serviceTable = [
        "fksubway:H": "fksubway:H through fksubway:K",
        "kumamotocity:B": "kumamotocity:B through kumamotocity:A",
        "nagasakitram:3": "nagasakitram:3 after nagasakitram:1",
        "kagoshimatram:2": "kagoshimatram:2 after kagoshimatram:1",
    ]

    private func timetable(_ id: String, in railways: RealRailways) throws -> RealLineRuns {
        if id.hasPrefix("tra:") { return try XCTUnwrap(railways.branchRuns[String(id.dropFirst(4))], id) }
        return try XCTUnwrap(railways.metroRuns[Self.serviceTable[id] ?? id], id)
    }

    func testTheTwoOversizedStandaloneTablesAreNeverSoldAlone() throws {
        let session = try FukuokaRailwaysTests.fukuoka()
        let railways = try XCTUnwrap(session.railways)
        let cards = session.realLineListings.map { $0.bundle.lines.map(\.id) }
        for (host, branch, expected) in [("kumamotocity:A", "kumamotocity:B", 8), ("kagoshimatram:1", "kagoshimatram:2", 13)] {
            XCTAssertEqual(cards.filter { $0.contains(branch) }, [[host, branch]])
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == branch })
            XCTAssertEqual(session.realLineBundle(of: line).lines.map(\.id), [host, branch])
            let full = try XCTUnwrap(railways.metroRuns[branch])
            let used = try timetable(branch, in: railways)
            let site = try XCTUnwrap(RealLineDepotSite.sites(of: branch).first)
            XCTAssertEqual(full.overnight.values.reduce(0, +), 21)
            XCTAssertEqual(used.overnight.values.reduce(0, +), expected)
            XCTAssertGreaterThanOrEqual(site.sidings - expected, 0, branch)
        }
    }

    /// The middle of a line without a yard uses its own platforms.
    /// Rings have no termini. End yards cannot be borrowed by another
    /// end. Check both ends before pooling the remaining mid-line rooms.
    /// Decision 2416: a yard bought on its real tracks counts those where
    /// they are more than the game's own shape has (Hineno's 19, not 18).
    /// Fewer stand their trains one behind another (the Wenhu Line's two):
    /// what those hold is counted in the worlds bought below.
    private func checkCapacity(_ id: String, runs: RealLineRuns) throws {
        let laid = RealLineDepotSite.bought(with: id, onRealTracks: false)
        let sites = RealLineDepotSite.sites(of: id).map { site in
            laid.first { $0.chinese == site.chinese && $0.sidings > site.sidings } ?? site
        }
        let ends = runs.ring ? [] : [try XCTUnwrap(runs.stops.first), try XCTUnwrap(runs.stops.last)]
        for site in sites {
            if let end = site.beyond ?? site.stablesFor { XCTAssertTrue(ends.contains(end), site.english) }
        }
        let middle = sites.filter { $0.beyond == nil }.reduce(0) { total, site in
            let reserved = site.stablesFor.flatMap { runs.overnight[$0] } ?? 0
            return total + max(0, site.sidings - reserved)
        }
        var pooled = 0
        // Decision 1643: Chaozhou also stables sets on station loops.
        // Follow the purchase order of allocation and leave both running
        // tracks free at each station using the depot overflow.
        for (stop, demand) in runs.overnight.sorted(by: { $0.key < $1.key }) {
            XCTAssertTrue(runs.stops.contains(stop), "\(id) \(stop)")
            XCTAssertGreaterThanOrEqual(demand, 0, "\(id) \(stop)")
            let platforms = runs.tracks[stop] ?? 1
            if ends.contains(stop) {
                let rooms = sites.filter { $0.beyond == stop || $0.stablesFor == stop }.reduce(0) { $0 + $1.sidings }
                XCTAssertGreaterThanOrEqual(platforms + rooms - demand, 0, "\(id) \(stop)")
            } else if middle > 0 {
                let atStation = id == RealBranchLine.pingtungLine ? max(0, pooled + demand - middle) : 0
                if atStation > 0 { XCTAssertLessThanOrEqual(atStation, platforms - 2, stop) }
                pooled += demand - atStation
            } else {
                XCTAssertGreaterThanOrEqual(platforms - demand, 0, "\(id) \(stop)")
            }
        }
        XCTAssertGreaterThanOrEqual(middle, pooled, id)
    }

    func testTimetableCapacityIncludingHeldAndOlderVariants() throws {
        var tables = try RealLineRuns.metroLines(data: BundledRealData.file("metro_runs", "json"))
        let branches = try RealLineRuns.branchLines(data: BundledRealData.file("tra_branch_runs", "json"))
        for (network, runs) in branches { tables["tra:\(network)"] = runs }
        let legacy = try RealLineRuns(data: BundledRealData.file("tra_pingxi_runs", "json"))
        try checkCapacity("tra:PINGXI", runs: legacy)
        for city in [OverseasMap.hongKong, .fukuoka, .kansai] {
            let pack = try XCTUnwrap(HongKongRailwaysTests.pack(city))
            let runs = try RealLineRuns.metroLines(data: pack.file("metro_runs", "json"))
            XCTAssertTrue(Set(tables.keys).isDisjoint(with: runs.keys))
            tables.merge(runs) { existing, _ in existing }
        }
        let root = BundledRealData.directory.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let held = try RealLineRuns.metroLines(data: Data(contentsOf: root.appendingPathComponent("tools/kansai-map/held_runs.json")))
        XCTAssertTrue(held.isEmpty, "Review any new held lines separately from the sale list")
        XCTAssertEqual(tables.count, 76)
        var sites: [RealLineDepotSite] = []
        for (key, runs) in tables {
            if key == "kyushushinkansen:KS2" || key.contains(" to ") {
                try checkCapacity(key, runs: runs)
                continue
            }
            let id = key.components(separatedBy: " after ")[0].components(separatedBy: " through ")[0]
            if key == id { sites += RealLineDepotSite.sites(of: id) }
            if key == "kumamotocity:B" || key == "kagoshimatram:2" { continue }
            try checkCapacity(id, runs: runs)
        }
        XCTAssertEqual(sites.count, 44)
        XCTAssertEqual(sites.reduce(0) { $0 + $1.sidings }, 571)
        sites += RealLineDepotSite.sites(of: KyushuShinkansenOldMapTests.south)
        let beside = sites.filter { $0.stablesFor != nil }
        XCTAssertEqual(Set(beside.map(\.chinese)), [
            "高雄捷運南機廠", "高雄捷運北機廠", "十四張機廠", "左營機廠",
            "花蓮機務段", "臺東機務分段", "新大阪引上線", "鳥飼車輛基地", "西大寺檢車區", "博多綜合車輛所", "川內留置線", "熊本綜合車輛所",
        ])
        XCTAssertEqual(Set(beside.filter(\.standsClearOfItsCrossover).map(\.chinese)), ["花蓮機務段", "臺東機務分段", "高雄捷運南機廠", "高雄捷運北機廠", "十四張機廠", "左營機廠"])
        for site in beside {
            let marks = RealLineDepotLayout.marks(at: 0, ramp: site.rampLength)
            XCTAssertEqual(marks.map { $0 / RealLineAcquisition.metre }, [-130, -30, 0, 140, 170, 270], site.english)
        }
    }

    // MARK: - What the player can buy

    private func game(_ map: Map, held: Bool = false) throws -> GameSession {
        if map == .kansai {
            return try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine, rules: .realistic, held: held)
        }
        if map == .hongKong { return try HongKongMapTests.hongKong() }
        return try RealLineDualGroundTests.game(map, flat: false, everything: true)
    }

    /// Re-read the bundles after each purchase. A reverse order reverses
    /// the cards, never the dependencies inside a card. SY requires KS
    /// even though the two operators sell separate cards (decision 1032).
    private func census(_ map: Map, reverse: Bool, held: Bool = false) throws {
        if map != .hongKong { try requireFullCensus() }
        let session = try game(map, held: held)
        let grades = Dictionary(session.buyableRealLines.map { ($0.id, $0.rulingGrade) }) { first, _ in first }
        let label = "\(map) held=\(held) reverse=\(reverse)"
        var cards = session.realLineBundles.map { $0.lines.map(\.id) }
        if reverse { cards.reverse() }
        if reverse, map == .fukuoka {
            let sy = try XCTUnwrap(cards.firstIndex(of: ["sanyoshinkansen:SY"]))
            let card = cards.remove(at: sy)
            let ks = try XCTUnwrap(cards.firstIndex(of: ["kyushushinkansen:KS"]))
            cards.insert(card, at: ks + 1)
        }
        let ids = cards.flatMap { $0 }
        let expected: (lines: Int, yards: Int, sets: Int)
        switch map {
        // 25 depots since decision 2548: the High Speed Rail's Yanchao.
        case .taiwan: expected = (26, 25, 354)
        case .hongKong: expected = (6, 2, 36)
        case .fukuoka: expected = (17, 11, 198)
        // 235 since decision 1693: the Osaka Loop Line keeps 18 sets, not 22.
        // 245 since decision 1711: JR Kyoto–Kobe takes 26 sets (24), the
        // Keihan Main Line 32 (28) and the Nankai Main Line 28 (24).
        // 244 since decision 1746: the Haruka takes 5 sets (6).
        // 247 since decision 2416: the Hanwa Line 28 (26), the Haruka 6.
        // 255 since decision 2549: JR Kyoto–Kobe's special rapids bring 8
        // sets of their own (34).
        case .kansai: expected = (16, 7, 255)
        case .rovaniemi: return XCTFail("outside this census")
        }
        XCTAssertEqual(ids.count, expected.lines, label)
        let bought = RealLineDualGroundTests.buyEverything(in: session, first: ids)
        XCTAssertEqual(bought, ids, label)
        let world = session.world
        let railways = try XCTUnwrap(session.railways)
        var occupied: [StationID: Int] = [:]
        var longest: [StationID: Int64] = [:]
        for train in world.trains {
            let at = world.stationsStoppedAt(by: train.id)
            XCTAssertEqual(at.count, 1, "\(label) \(train.name)")
            for id in at {
                occupied[id, default: 0] += 1
                longest[id] = max(longest[id] ?? 0, train.length)
            }
        }
        // How many trains a station holds. Decision 1824: a depot on its
        // real tracks stands them one behind another (decisions 1725 and
        // 1740; the Wenhu Line's two and Danhai's since decision 1754), so
        // its trains are counted against that, not against its tracks.
        func holds(_ id: StationID) -> Int {
            let platforms = world.network.platforms(of: id).count
            guard world.station(id: id)?.isDepot == true, let length = longest[id] else { return platforms }
            return world.depotStablingCapacity(id, length: length)
        }
        var yards = Set<StationID>()
        var sets = 0
        for id in bought {
            let key = try XCTUnwrap(world.acquisition(of: id)?.line, id)
            let line = try XCTUnwrap(world.line(id: key), id)
            let runs = try timetable(id, in: railways)
            let express = runs.expressOvernight.values.joined().reduce(0, +)
            XCTAssertEqual(express, id == "jrwest:A" ? 8 : 0, id)
            XCTAssertEqual(line.assignedTrains.count, runs.overnight.values.reduce(0, +) + express, id)
            sets += line.assignedTrains.count
            let sites = RealLineDepotSite.bought(with: id, onRealTracks: false)
            let names = line.depots.compactMap { world.station(id: $0)?.name }
            XCTAssertEqual(line.depots.count, sites.count, "\(label) \(id)")
            XCTAssertEqual(names.sorted(), sites.map(\.chinese).sorted(), "\(label) \(id)")
            var rows: [String] = []
            for depot in line.depots {
                let station = try XCTUnwrap(world.station(id: depot), id)
                XCTAssertTrue(station.isDepot, station.name)
                XCTAssertTrue(yards.insert(depot).inserted, "\(id) shares \(station.name)")
                let site = try XCTUnwrap(sites.first { $0.chinese == station.name }, id)
                let sidings = world.network.platforms(of: depot).count
                let assigned = occupied[depot, default: 0]
                XCTAssertEqual(sidings, site.sidings, station.name)
                XCTAssertGreaterThanOrEqual(holds(depot) - assigned, 0, station.name)
                rows.append("\(station.name)=\(assigned)/\(holds(depot))" + (holds(depot) == sidings ? "" : "(\(sidings) tracks)"))
            }
            report("\(label) \(id) \(line.assignedTrains.count) \(rows.joined(separator: " "))")
        }
        XCTAssertEqual(sets, expected.sets, label)
        XCTAssertEqual(yards.count, expected.yards, label)
        if map == .fukuoka || map == .kansai {
            let id = map == .fukuoka ? ShinkansenThroughRuns.realLineID : KansaiShinkansenThroughRuns.realLineID
            let key = try XCTUnwrap(world.acquisition(of: id)?.line, id)
            let through = try XCTUnwrap(world.line(id: key), id)
            XCTAssertEqual(through.assignedTrains.count, map == .fukuoka ? 7 : 3, id)
            let hosts = map == .fukuoka ? ["kyushushinkansen:KS"] : [KansaiShinOsakaTests.sanyo, KansaiShinOsakaTests.tokaido]
            var shared = Set<StationID>()
            for host in hosts {
                let owner = try XCTUnwrap(world.acquisition(of: host)?.line, host)
                shared.formUnion(try XCTUnwrap(world.line(id: owner)).depots)
            }
            XCTAssertEqual(Set(through.depots), shared, id)
        }
        XCTAssertEqual(yards, Set(world.stations.filter(\.isDepot).map(\.id)), label)
        for (station, count) in occupied {
            XCTAssertLessThanOrEqual(count, holds(station), "\(label) \(station)")
        }
        report("\(label) lines=\(bought.count) depots=\(yards.count) trains=\(world.trains.count)")
        if !reverse { reportStanding(session, lines: bought, grades: grades, yards: yards, label: label) }
    }

    /// Decision 1824: how each depot bought stands, for the list of those
    /// still of the game's own shape: on its real tracks (`real`), in
    /// banks beside the line (`strip`) or on a ladder (`ladder`); its
    /// shortest and longest platforms, whether they float over the ground
    /// or are cut into by it, and the track on the map steeper than its
    /// line allows. A report only: ``Map3DPlacementAuditTests`` and
    /// ``RealDepotOSMAlignmentTests`` hold the limits.
    private func reportStanding(_ session: GameSession, lines: [String], grades: [String: Double], yards: Set<StationID>, label: String) {
        let world = session.world, snapshot = world.railwaySnapshot()
        let sites = lines.flatMap { RealLineDepotSite.bought(with: $0, onRealTracks: false) }
        for station in world.stations where yards.contains(station.id) {
            guard let site = sites.first(where: { $0.chinese == station.name }) else { continue }
            let kind = site.traced != nil ? "real" : site.strip != nil ? "strip" : "ladder"
            let switched = RealLineDepotSite.onRealTracks.contains { $0.line == site.line && $0.chinese == site.chinese }
            let lengths = world.network.platforms(of: station.id).map { Double($0.end - $0.start) / RealLineAcquisition.metre }
            let faults = Map3DPlacementAuditTests.platforms(of: station.id, at: station.point, world: world, session: session, snapshot: snapshot)
            report("\(label) STANDING \(site.line) \(station.name) \(kind) switched=\(switched) sidings=\(lengths.count) "
                   + "m=\(Int(lengths.min() ?? 0))-\(Int(lengths.max() ?? 0)) floating=\(faults.floating) buried=\(faults.buried)")
        }
        for steep in Map3DPlacementAuditTests.overGrade(world: world, snapshot: snapshot, grades: grades) { report("\(label) STEEP \(steep)") }
    }

    func testTaiwanForward() throws { try census(.taiwan, reverse: false) }
    func testTaiwanReverse() throws { try census(.taiwan, reverse: true) }
    func testHongKongForward() throws { try census(.hongKong, reverse: false) }
    func testHongKongReverse() throws { try census(.hongKong, reverse: true) }
    func testKyushuForward() throws { try census(.fukuoka, reverse: false) }
    func testKyushuReverse() throws { try census(.fukuoka, reverse: true) }
    func testKansaiForward() throws { try census(.kansai, reverse: false) }
    func testKansaiReverse() throws { try census(.kansai, reverse: true) }
    func testKansaiHeldForward() throws { try census(.kansai, reverse: false, held: true) }
    func testKansaiHeldReverse() throws { try census(.kansai, reverse: true, held: true) }

    // MARK: - Shin-Osaka

    private func twoDays(sanyoFirst: Bool) throws {
        try requireFullCensus()
        let session = try KansaiRailwaysTests.kansai(rules: .realistic)
        let sy = KansaiShinOsakaTests.sanyo, tk = KansaiShinOsakaTests.tokaido
        let order = sanyoFirst ? [sy, tk] : [tk, sy]
        for id in order {
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, id)
            let offer = session.realLineOffer(for: line)
            let plan = try XCTUnwrap(offer.acquisition, offer.problem ?? id)
            XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? id)
            try measure(plan, in: session)
        }
        var world = session.world
        let local = world.stations.filter { ["新大阪", "新大阪引上線", "鳥飼車輛基地"].contains($0.name) }
        XCTAssertEqual(local.map(\.name).sorted(), ["新大阪", "新大阪引上線", "鳥飼車輛基地"].sorted())
        XCTAssertEqual(world.lines.filter(\.hasRuns).count, sanyoFirst ? 3 : 2)
        XCTAssertEqual(world.acquisition(of: KansaiShinkansenThroughRuns.realLineID) != nil, sanyoFirst)
        let nearby = Set(local.map(\.id))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let junctions = [RealLineDepotSite.shinOsakaSidings, .torikai].map { site in
            WorldVector(frame.worldPosition(latitude: site.junction.latitude, longitude: site.junction.longitude))
        }
        let points = junctions + local.map { WorldVector($0.location) }
        world.setSpeed(.normal)
        var since: [TrainID: Int64] = [:]
        var worst: Int64 = 0
        for day in 0..<2 {
            var stuck = 0, here = 0
            while world.clock.now.seconds < Int64(day + 1) * GameTime.secondsPerDay {
                try world.advance(ticks: 1)
                let now = world.clock.now.seconds
                let dead = Set(world.deadlockedTrains())
                since = since.filter { dead.contains($0.key) }
                guard !dead.isEmpty else { continue }
                stuck += 1
                var involved = false
                for id in dead {
                    let from = since[id] ?? now
                    since[id] = from
                    worst = max(worst, (now - from) / 60)
                    let train = try XCTUnwrap(world.train(id: id))
                    if let position = train.position, let head = world.location(of: position) {
                        let point = WorldVector(head.position.plan)
                        if points.contains(where: { ($0 - point).length <= 1_500 * RealLineAcquisition.metre }) {
                            involved = true
                        }
                    }
                    if !nearby.isDisjoint(with: world.stationsStoppedAt(by: id)) { involved = true }
                    if let stop = train.execution?.stop, train.timetable.indices.contains(stop),
                       nearby.contains(train.timetable[stop].station) { involved = true }
                }
                if involved { here += 1 }
            }
            report("\(order) day=\(day) deadlocked=\(stuck) local=\(here) worst=\(worst)")
            XCTAssertEqual(here, 0, "\(order) day \(day)")
            if day == 0 { XCTAssertLessThanOrEqual(stuck, sanyoFirst ? 0 : 4, "\(order)") }
            for line in world.lines where line.hasRuns {
                XCTAssertTrue(line.runDays.contains(Int64(day)), "\(order) \(line.name) day \(day)")
            }
        }
        XCTAssertLessThanOrEqual(worst, 10, "\(order)")
    }

    func testSanyoFirstTwoDays() throws { try twoDays(sanyoFirst: true) }
    func testTokaidoFirstTwoDays() throws { try twoDays(sanyoFirst: false) }

    // MARK: - The gap in decision 1360

    /// Follow the first siding back to the wye. The two arms meet at
    /// its foot. On the opposite main track the nearer crossover ends
    /// *outside* the wye. Measure from there to the turnout at the end
    /// of the second track, including its ramp. Through leads can start
    /// on the host's track instead of merging with the first track.
    /// Decision 1882: a depot bought on its real tracks (Hakata's since
    /// decision 1730) has no wye: its lead is one turnout off a main track,
    /// where the real one is, between the same two crossovers. Measure
    /// from the same crossover there.
    private func measure(_ plan: RealLineAcquisition, in session: GameSession) throws {
        let world = session.world
        let bought = RealLineDepotSite.bought(with: plan.realLine, onRealTracks: session.depotsOnRealTracks, blockSections: world.blockSections)
        let pieces = plan.pieces
        let yards = [plan.depot].compactMap { $0 } + (plan.moreDepots ?? [])
        for site in RealLineDepotSite.sites(of: plan.realLine) {
            guard let end = site.stablesFor else { continue }
            let yard = try XCTUnwrap(yards.first { $0.name == site.chinese }, site.english)
            let lead = try XCTUnwrap(yard.platforms.first).piece
            let foot = try XCTUnwrap(pieces[lead].start)
            let onRealTracks = bought.contains { $0.chinese == site.chinese && $0.traced != nil }
            let arm = onRealTracks ? foot : try XCTUnwrap(pieces[foot.piece].start, site.english)
            let other = onRealTracks ? foot : try XCTUnwrap(pieces.first { $0.end == foot }?.start, site.english)
            XCTAssertEqual(arm.piece, other.piece)
            let first = plan.stops.first?.name == end
            XCTAssertTrue(first || plan.stops.last?.name == end, end)
            guard arm.piece == 0 || arm.piece == 1 else { return XCTFail("Unexpected wye on \(site.english)") }
            let main = 1 - arm.piece
            let crossovers = pieces.dropFirst(2).compactMap { piece -> Int? in
                guard let a = piece.start, let b = piece.end else { return nil }
                if first, a.piece == main, b.piece == arm.piece, b.node < arm.node { return a.node }
                if !first, b.piece == main, a.piece == arm.piece, a.node > other.node { return b.node }
                return nil
            }
            let from = try XCTUnwrap(first ? crossovers.max() : crossovers.min(), site.english)
            let track = pieces[main]
            let join = first ? pieces[1].start : pieces[1].end
            let limit = first ? 0 : track.nodes.count - 1
            let to = main == 0 ? (join?.node ?? limit) : limit
            let step = first ? -1 : 1
            XCTAssertGreaterThan((to - from) * step, 0, site.english)
            var lengths: [Int] = [], places: [Double] = []
            var total: Int64 = 0
            for node in stride(from: from, to: to, by: step) {
                let edge = min(node, node + step)
                let geometry = try XCTUnwrap(TrackGeometry(from: track.nodes[edge], to: track.nodes[edge + 1], curve: track.curves[edge]))
                total += geometry.length
                places.append(Double(total))
                lengths.append(Int((Double(geometry.length) / RealLineAcquisition.metre).rounded()))
            }
            let metres = Int((Double(total) / RealLineAcquisition.metre).rounded())
            report("\(plan.realLine) \(site.english) to \(end) main=\(main) edges=\(lengths.count) m=\(metres) "
                   + "first=\(lengths.prefix(5)) last=\(lengths.suffix(3)) \(onRealTracks ? "real" : "wye")")
            // Decision 1360: a train of the line waiting past the crossover
            // stands clear of it. Decision 1882: as long as the line's own
            // trains, which every platform was until decision 1781 gave a
            // Taiwan Railway station its real one's length (Su'aoxin's
            // 301 m, for trains of 160 m); and at every such depot, not
            // only Hualien's.
            let train = Double(RealBranchLine.platformLength(cars: plan.cars, of: plan.trainType, real: world.realCarLengths))
            let clear = train + RealWorldDemo.platformMargin + RealWorldDemo.shortestEdge
            if site.standsClearOfItsCrossover {
                XCTAssertTrue(places.contains { $0 >= train + RealWorldDemo.platformMargin && $0 <= clear + 2 * RealLineAcquisition.metre },
                              "\(site.english): no place for a waiting train clear of its crossover, \(lengths)")
            }
            if site.line == RealBranchLine.northLinkLine {
                XCTAssertTrue(site.standsClearOfItsCrossover)
                XCTAssertGreaterThanOrEqual(lengths.count, 3, "clearance node before the ramp")
                let at = track.distances[from] + clear
                XCTAssertTrue(track.distances.contains { abs($0 - at) < 1 }, "missing clearance node at Hualien")
            }
        }
    }

    /// Decision 1882: a wye and a real turnout measured in CI too. The
    /// test below runs only with `DEPOT_CENSUS=1`, and stood red for days
    /// after decisions 1730 and 1781 with nobody told.
    func testCrossoverSpacingAtHualienAndHakata() throws {
        for (map, id) in [(Map.taiwan, RealBranchLine.northLinkLine), (.fukuoka, "kyushushinkansen:KS")] {
            let session = try game(map)
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, id)
            let offer = session.realLineOffer(for: line)
            try measure(XCTUnwrap(offer.acquisition, offer.problem ?? id), in: session)
        }
    }

    func testCrossoverSpacingIncludingTheOldKyushuMap() throws {
        try requireFullCensus()
        for map in [Map.taiwan, .fukuoka, .kansai] {
            let session = try game(map)
            for line in session.buyableRealLines where RealLineDepotSite.sites(of: line.id).contains(where: { $0.stablesFor != nil }) {
                let offer = session.realLineOffer(for: line)
                try measure(XCTUnwrap(offer.acquisition, offer.problem ?? line.id), in: session)
            }
        }
        let old = try KyushuShinkansenOldMapTests.oldFukuoka()
        let card = try XCTUnwrap(old.realLineBundles.first { $0.lines.contains { $0.id == KyushuShinkansenOldMapTests.south } })
        let offer = old.realLineBundleOffer(for: card)
        let plans = try XCTUnwrap(offer.acquisitions, offer.problem ?? card.id)
        try measure(XCTUnwrap(plans.first { $0.realLine == KyushuShinkansenOldMapTests.south }), in: old)
    }
}
