import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1093: the TRA Yilan Line (Badu–Su'ao, 27 stations) on sale on
/// Taiwan's real-world map, with its three stabling yards (Badu/Qidu side,
/// Yilan, Su'aoxin), four-track overtaking stations, 8-car EMU formation,
/// real timetable, independent interchange with Pingxi (Sandiaoling) and
/// Shenao (Ruifang), and dedicated Ruifang station building (`Map3DRuifangStation`)
/// rendered properly both before and after acquisition.
@MainActor
final class YilanLineSaleTests: XCTestCase {
    static let id = RealBranchLine.yilanLine
    static let stops = [
        "八堵", "暖暖", "四腳亭", "瑞芳", "猴硐", "三貂嶺", "牡丹", "雙溪", "貢寮",
        "福隆", "石城", "大里", "大溪", "龜山", "外澳", "頭城", "頂埔", "礁溪",
        "四城", "宜蘭", "二結", "中里", "羅東", "冬山", "新馬", "蘇澳新", "蘇澳",
    ]

    /// A new Taiwan game centred on Yilan Line (Toucheng / Fulong area),
    /// tile by tile, with the requested rules.
    static func game(at latitude: Double = 24.8590, _ longitude: Double = 121.8223, rules: NewGameRules = .realistic) throws -> GameSession {
        let data = RealWorldData.load(pack: HongKongRailwaysTests.pack, file: RealWorldDataLoadTests.file)
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
        var options = NewGameOptions()
        options.rules = rules
        let world = GameLauncher.newWorld(at: anchor, options: options, data: GameLauncher.NewWorldData(
            population: data.population, places: data.places, water: data.water, coverage: data.coverage, heights: data.heights
        ))
        XCTAssertNotNil(world.mapExpansion, "bought tile by tile")
        let session = GameSession(world: world, language: .traditionalChinese)
        session.population = data.population
        session.places = data.places
        session.water = data.water
        session.heights = data.heights
        session.coverage = data.coverage
        session.railways = data.railways
        return session
    }

    func testTheRunsAreTheRealDay() throws {
        let railways = try BundledRealData.railways()
        let runs = try XCTUnwrap(railways.branchRuns[RealBranchLine.yilanNetwork])
        XCTAssertEqual(runs.stops, Self.stops)
        XCTAssertEqual(runs.runs.filter { !$0.positioning }.count, 181)
        XCTAssertEqual(runs.overnight, ["八堵": 10, "宜蘭": 7, "蘇澳": 3, "蘇澳新": 5])
        XCTAssertEqual(
            RealLineDepotSite.sites(of: Self.id).map(\.chinese),
            ["七堵調車場（八堵側）", "宜蘭機務分段", "蘇澳新調車場"]
        )
        XCTAssertEqual(TrackGauge.ofRealLine(Self.id), .cape)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: Self.id), "emu800")
    }

    /// Yilan Line is sold by itself (interchange-only with Pingxi at
    /// Sandiaoling and Shenao at Ruifang), lays all 27 stations and 3
    /// depots cleanly, assigns 8-car EMU trains, and hides ambient Yilan
    /// trains once bought.
    func testYilanLineBuysCleanlyOnRealMap() throws {
        let session = try Self.game()
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.map(\.id) == [Self.id] }, "sold by itself")
        let real = try XCTUnwrap(listing.bundle.lines.first)
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        let offer = session.realLineOffer(for: real)
        XCTAssertNil(offer.problem, offer.problem ?? "")
        let acquisition = try XCTUnwrap(offer.acquisition)
        XCTAssertEqual(acquisition.stops.map(\.name), Self.stops)
        XCTAssertEqual(acquisition.cars, 8)
        XCTAssertEqual(acquisition.trains.count, 25)
        let depots = ([acquisition.depot] + (acquisition.moreDepots ?? [])).compactMap { $0?.name }
        XCTAssertEqual(Set(depots), ["七堵調車場（八堵側）", "宜蘭機務分段", "蘇澳新調車場"])
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")
        XCTAssertNotNil(session.world.acquisition(of: Self.id))
        let boughtLine = try XCTUnwrap(session.world.acquisition(of: Self.id)?.line.flatMap { session.world.line(id: $0) })
        XCTAssertEqual(boughtLine.stops.count, 27)
        XCTAssertEqual(boughtLine.assignedTrains.count, 25)
        for trainID in boughtLine.assignedTrains {
            let train = try XCTUnwrap(session.world.train(id: trainID))
            XCTAssertEqual(train.cars, 8)
        }
        // Check Ruifang is a 4-track station on Yilan Line alone.
        let ruifang = try XCTUnwrap(session.world.stations.first { $0.name == "瑞芳" })
        let ruifangPlatforms = session.world.network.platforms(of: ruifang.id)
        XCTAssertEqual(ruifangPlatforms.count, 4)
    }

    /// Decision 945 (continued) & 1093: Ruifang's dedicated studio station
    /// building (`Map3DRuifangStation`, `station-tra_sched-ed6aa4c3`) is
    /// matched and emitted in the 3D scene both BEFORE Yilan Line is bought
    /// (when Shenao Line is bought) and AFTER Yilan Line is bought (alone,
    /// Shenao -> Yilan, and Yilan -> Shenao), and platforms at shared
    /// stations (Ruifang with Shenao, Sandiaoling with Pingxi) sit side by
    /// side at one level with zero stacking.
    func testRuifangStudioStationBeforeAndAfterYilanAcquisition() throws {
        let scenarios: [(label: String, buy: [String])] = [
            ("before Yilan (Shenao only)", ["tra:SHENAO"]),
            ("after Yilan alone", [Self.id]),
            ("Shenao then Yilan", ["tra:SHENAO", Self.id]),
            ("Yilan then Shenao", [Self.id, "tra:SHENAO"]),
        ]
        for scenario in scenarios {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            let laidBy = try SharedStationLayoutTests.buy(scenario.buy, on: session)
            let laid = SharedStationLayoutTests.platforms(of: session.world, laidBy: laidBy)
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: session.world), [], "\(scenario.label): no stacked platforms")
            XCTAssertEqual(SharedStationLayoutTests.uneven(laid, in: session.world), [], "\(scenario.label): shared station at one level")

            let ruifangStations = session.world.stations.filter { $0.name == "瑞芳" }
            XCTAssertEqual(ruifangStations.count, 1, "\(scenario.label): single shared Ruifang station")
            let ruifang = try XCTUnwrap(ruifangStations.first)
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
            let platforms = session.world.network.platforms(of: ruifang.id)
            XCTAssertFalse(platforms.isEmpty, "\(scenario.label): Ruifang has platforms")
            let snapshot = session.world.railwaySnapshot()
            let snapPlatforms = snapshot.platforms.filter { $0.platform.station == ruifang.id }
            XCTAssertFalse(snapPlatforms.isEmpty, "\(scenario.label): snapshot has Ruifang platforms")
            // Check every platform at Ruifang is surface (not buried or stacked) and matches Map3DStudioStation.ruifang.
            XCTAssertTrue(snapPlatforms.allSatisfy { $0.structure == .surface }, "\(scenario.label): Ruifang platforms on surface")
            let longest = try XCTUnwrap(snapPlatforms.max { $0.points.count < $1.points.count })
            let mid = longest.points[longest.points.count / 2]
            let matched = Map3DStationKit.recipe(
                for: ruifang.id,
                at: (x: Double(mid.x), y: Double(mid.y)),
                layout: .surface(platforms: snapPlatforms.count, longest: 144),
                frame: frame
            )
            XCTAssertEqual(matched.id, Map3DStudioStation.ruifang.rawValue, "\(scenario.label): matches dedicated Ruifang building")

            // Build the actual 3D scene focused on Ruifang and verify the
            // dedicated Ruifang station building (`Map3DStudioStation.ruifang`,
            // 1720 near / 806 far triangles) is placed without being skipped.
            let focus = (x: Double(mid.x), y: Double(mid.y))
            let scene = Map3DScene(
                world: session.world,
                snapshot: snapshot,
                focus: focus,
                heights: session.heights,
                railways: session.railways,
                water: session.water
            )
            XCTAssertFalse(scene.chunks.isEmpty, "\(scenario.label): 3D scene built around Ruifang")
            let nearTriangles = scene.chunks.reduce(0) { $0 + $1.mesh.triangleCount }
            let farTriangles = scene.chunks.reduce(0) { $0 + $1.far.triangleCount }
            XCTAssertGreaterThanOrEqual(nearTriangles, 1720, "\(scenario.label): near mesh contains Ruifang building")
            XCTAssertGreaterThanOrEqual(farTriangles, 806, "\(scenario.label): far mesh contains Ruifang far building")
        }
    }

    /// Decision 1093: Pingxi Line and Yilan Line meet at Sandiaoling on
    /// separate tracks and platforms; buying them in either order keeps
    /// Sandiaoling one station at one level with zero stacked platforms.
    func testPingxiAndYilanShareSandiaolingInEitherOrder() throws {
        for order in [["tra:PINGXI", Self.id], [Self.id, "tra:PINGXI"]] {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let laid = SharedStationLayoutTests.platforms(of: session.world, laidBy: laidBy)
            XCTAssertEqual(session.world.stations.filter { $0.name == "三貂嶺" }.count, 1, "\(order): single Sandiaoling")
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: session.world), [], "\(order): no stacked platforms")
            XCTAssertEqual(SharedStationLayoutTests.uneven(laid, in: session.world), [], "\(order): Sandiaoling at one level")
        }
    }

    /// `YILAN_WHERE=1`: diagnostic probe printing piece-by-piece laying if
    /// GameCore ever refuses the Yilan Line. Set `YILAN_SHENAO_FIRST=1` to
    /// diagnose buying Yilan Line after Shenao Line (`besideThrough: true`).
    func testWhere() throws {
        guard ProcessInfo.processInfo.environment["YILAN_WHERE"] != nil else { throw XCTSkip("YILAN_WHERE=1") }
        if ProcessInfo.processInfo.environment["YILAN_ALL_TAIWAN"] != nil {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            var refused: Set<String> = []
            while let bundle = session.realLineBundles.first(where: { !refused.contains($0.lines[0].id) }) {
                let ids = bundle.lines.map(\.id).joined(separator: "+")
                let t0 = Date()
                let offer = session.realLineBundleOffer(for: bundle)
                let ok = session.acquireRealLines(offer)
                let dt = String(format: "%.1f", Date().timeIntervalSince(t0))
                if ok {
                    FileHandle.standardError.write(Data("ALL_TAIWAN bought \(ids) in \(dt) s\n".utf8))
                } else {
                    refused.insert(bundle.lines[0].id)
                    FileHandle.standardError.write(Data("ALL_TAIWAN REFUSED \(ids) in \(dt) s: \(offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")\n".utf8))
                }
            }
            return
        }
        let shenaoFirst = ProcessInfo.processInfo.environment["YILAN_SHENAO_FIRST"] != nil
        let session = shenaoFirst ? try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic) : try Self.game()
        if shenaoFirst {
            _ = try SharedStationLayoutTests.buy(["tra:SHENAO"], on: session)
        }
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id })
        let laying = session.realLineLaying
        let m = Double(WorldCoordinate.unitsPerMetre)
        func show(_ c: WorldCoordinate, in world: GameWorld) -> String {
            let ground = Double(world.groundHeight(at: c.plan) ?? 0)
            let geo = RealWorldFrame(world: world).map { $0.coordinate(worldX: Double(c.x), worldY: Double(c.y)) }
            return String(format: "(%.0f, %.0f, z %.1f, over %.1f)", Double(c.x) / m, Double(c.y) / m, Double(c.z) / m, (Double(c.z) - ground) / m)
                + (geo.map { String(format: " %.6f,%.6f", $0.latitude, $0.longitude) } ?? "")
        }
        let depot = ProcessInfo.processInfo.environment["YILAN_DEPOT"] != "0"
        let start = Date()
        let tried = laying.offer(for: real, raising: .viaducts, depot: depot, clearingTrack: false, besideThrough: shenaoFirst)
        FileHandle.standardError.write(Data("YILAN try depot \(depot) besideThrough \(shenaoFirst): problem \(tried.offer.problem ?? "none") crosses \(tried.crossesTrack) in \(Date().timeIntervalSince(start)) s\n".utf8))
        guard let acquisition = tried.laid else { return }
        FileHandle.standardError.write(Data("YILAN pieces \(acquisition.pieces.count), tiles \(acquisition.tiles?.count ?? 0)\n".utf8))
        var world = session.world.pricingCopy()
        world.setUnlimitedFunds(true)
        for tile in acquisition.tiles ?? [] { try world.buyMapTile(tile, passingMilestone: true) }
        GameSession.readLand(roundStationsOf: &world, population: session.population, places: session.places, water: session.water, coverage: session.coverage)
        var nodes: [[TrackNodeID]] = []
        layingLoop: for (number, piece) in acquisition.pieces.enumerated() {
            try world.readGround(under: piece.ground, from: session.heights)
            var ids: [TrackNodeID] = []
            for (index, position) in piece.nodes.enumerated() {
                if index == 0, let start = piece.start {
                    ids.append(nodes[start.piece][start.node])
                } else if index == piece.nodes.count - 1, let end = piece.end {
                    ids.append(nodes[end.piece][end.node])
                } else {
                    do {
                        ids.append(try world.buildTrackNode(at: position))
                    } catch {
                        FileHandle.standardError.write(Data("YILAN piece \(number) node \(index) \(show(position, in: world)) error \(error)\n".utf8))
                        break layingLoop
                    }
                }
            }
            for (index, curve) in piece.curves.enumerated() {
                do {
                    _ = try world.buildTrackEdge(from: ids[index], to: ids[index + 1], curve: curve, structure: piece.structure(ofEdge: index),
                                                 gauge: TrackGauge.ofRealLine(acquisition.realLine))
                } catch {
                    FileHandle.standardError.write(Data("YILAN piece \(number) of \(acquisition.pieces.count) edge \(index) of \(piece.curves.count) together \(piece.together) structure \(piece.structure(ofEdge: index)) error \(error)\n".utf8))
                    FileHandle.standardError.write(Data("YILAN   from \(show(piece.nodes[index], in: world)) to \(show(piece.nodes[index + 1], in: world))\n".utf8))
                    break layingLoop
                }
            }
            nodes.append(ids)
        }
    }

    /// `YILAN_SALE_REPORT=1`: prints price breakdown, tile count, depots;
    /// with `YILAN_TIMETABLE=realistic` or `simple`, runs a timetable checkup
    /// on the unpeopled checkup world (`TimetableCheckupWorlds.taiwan`),
    /// logging progress. Set `YILAN_UNTIL_HOUR=<H>` to cap duration.
    func testReport() throws {
        guard ProcessInfo.processInfo.environment["YILAN_SALE_REPORT"] != nil else { throw XCTSkip("YILAN_SALE_REPORT=1") }
        let mode = ProcessInfo.processInfo.environment["YILAN_TIMETABLE"]
        let rules: NewGameRules = mode == "simple" ? .simple : .realistic
        if let mode {
            let day = Int64(ProcessInfo.processInfo.environment["YILAN_DAY"] ?? "0") ?? 0
            let untilHour = Int64(ProcessInfo.processInfo.environment["YILAN_UNTIL_HOUR"] ?? "0") ?? 0
            let t0 = Date()
            var world = try TimetableCheckupWorlds.taiwan(Self.id, rules: rules)
            FileHandle.standardError.write(Data("YILAN bought checkup world (\(mode)) in \(String(format: "%.1f", Date().timeIntervalSince(t0))) s: edges \(world.network.edges.count), trains \(world.trains.count)\n".utf8))
            world.setSpeed(.normal)
            if untilHour > 0 {
                let budget = TimetableCheckup.Budget(notSent: 999, late: 999, lateOutOfDepot: 999, peakGapMinutes: 999)
                try TimetableCheckupWorlds.check("tra:宜蘭線 \(mode)", world, day: day, until: day * 86_400 + untilHour * 3_600, budget: budget)
            } else {
                let budget = TimetableCheckup.Budget(notSent: 999, late: 999, lateOutOfDepot: 999, peakGapMinutes: 999)
                try TimetableCheckupWorlds.check("tra:宜蘭線 \(mode)", world, day: day, budget: budget)
            }
            return
        }
        let session = try Self.game(rules: rules)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id })
        let started = Date()
        let offer = session.realLineOffer(for: real)
        FileHandle.standardError.write(Data("YILAN offer in \(String(format: "%.2f", Date().timeIntervalSince(started))) s: problem \(offer.problem ?? "none")\n".utf8))
        let price = try XCTUnwrap(offer.price)
        let acquisition = try XCTUnwrap(offer.acquisition)
        FileHandle.standardError.write(Data("YILAN price: land \(price.land.moneyText), building \(price.building.moneyText), trains \(price.trains.moneyText), riders \(price.riders.moneyText), total \(price.total.moneyText); tiles \(acquisition.tiles?.count ?? 0), trains \(acquisition.trains.count), depots \(([acquisition.depot] + (acquisition.moreDepots ?? [])).compactMap { $0?.name })\n".utf8))
    }
}
