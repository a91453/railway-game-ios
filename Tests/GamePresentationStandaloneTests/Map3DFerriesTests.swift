@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 585 PR-3 (FERRY3): the ferries and pier of decision 579 in the
/// 3D map: the models as the studies' producer made them, the boats' places on
/// the timetable, their turns, and which are drawn whole and which far.
final class Map3DFerriesTests: XCTestCase {
    static var pack: Map3DModelPack { Map3DModelPack.standard }

    // MARK: - The models

    /// The producer's triangle counts (decision 579's README: near 2,368,
    /// 6,304 and 1,284; far 1,504, 2,344 and 684), every part a closed
    /// solid, the far model lighter, the lamps lit.
    func testTheModelsAreTheStudies() {
        let counts: [(CableSolids, Int)] = [
            (Map3DFerry.solids(.tamsui, far: false), 2_368), (Map3DFerry.solids(.cijin, far: false), 6_304),
            (Map3DFerry.pierSolids(far: false), 1_284), (Map3DFerry.solids(.tamsui, far: true), 1_504),
            (Map3DFerry.solids(.cijin, far: true), 2_344), (Map3DFerry.pierSolids(far: true), 684),
        ]
        for (index, (solids, triangles)) in counts.enumerated() {
            XCTAssertEqual(solids.triangles.count, triangles, "model \(index)")
            XCTAssertEqual(solids.openSolids(), [], "model \(index)")
        }
        for boat in [Map3DFerry.Boat.tamsui, .cijin] {
            let near = Map3DFerry.model(boat), far = Map3DFerry.model(boat, far: true)
            XCTAssertLessThan(far.triangleCount, near.triangleCount)
            // Port red, starboard green and the masthead white glow at night.
            for model in [near, far] {
                let lit = Set(model.vertices.filter(\.glows).map(\.color))
                XCTAssertTrue(lit.contains(CableParts.Paint.red), model.name)
                XCTAssertTrue(lit.contains(CableParts.Paint.green), model.name)
                XCTAssertTrue(lit.contains(CableParts.Paint.white), model.name)
            }
            // As long as the real boat, give or take the bulwark's beam.
            XCTAssertEqual(near.maximum.x - near.minimum.x, boat.length, accuracy: 0.3, boat.rawValue)
            // The hull reaches below the waterline, the masthead light high.
            XCTAssertLessThan(near.minimum.z, -0.8)
            XCTAssertGreaterThan(near.maximum.z, boat == .tamsui ? 6 : 9)
        }
        XCTAssertEqual(Map3DFerry.Boat.drawn(forMetres: 715), .cijin)
        XCTAssertEqual(Map3DFerry.Boat.drawn(forMetres: 1_260), .tamsui)
    }

    /// Decision 909: Hong Kong's ferry and two piers as the studio made
    /// them (revision-3's `stats.json`): the triangles, the sizes, the
    /// window bands lit, the colours the game's own.
    func testHongKongsFerryAndPiersAreTheStudios() throws {
        let boat = Map3DFerry.model(.hongKong), boatFar = Map3DFerry.model(.hongKong, far: true)
        XCTAssertEqual(boat.triangleCount, 4_296)
        XCTAssertEqual(boatFar.triangleCount, 524)
        XCTAssertEqual(boat.maximum.x - boat.minimum.x, 34, accuracy: 0.01)
        XCTAssertEqual(boat.maximum.y - boat.minimum.y, 8.6, accuracy: 0.01)
        XCTAssertEqual(boat.minimum.z, -0.6, accuracy: 0.01)
        XCTAssertEqual(Set(boat.vertices.filter(\.glows).map(\.color)), [CableParts.Paint.warm])
        XCTAssertTrue(Map3DFerry.Boat.hongKong.isDoubleEnded)
        let finger = Map3DFerry.pier(.finger), hall = Map3DFerry.pier(.hall)
        XCTAssertEqual(finger.triangleCount, 3_262)
        XCTAssertEqual(Map3DFerry.pier(.finger, far: true).triangleCount, 354)
        XCTAssertEqual(hall.triangleCount, 2_740)
        XCTAssertEqual(Map3DFerry.pier(.hall, far: true).triangleCount, 472)
        // The finger pier's 72 m, past the millimetre encoding's reach.
        XCTAssertEqual(finger.minimum.x, 0, accuracy: 0.01)
        XCTAssertEqual(finger.maximum.x, Map3DFerry.PierKind.finger.reach, accuracy: 0.01)
        XCTAssertEqual(hall.maximum.x, Map3DFerry.PierKind.hall.reach, accuracy: 0.01)
        XCTAssertEqual(hall.maximum.y - hall.minimum.y, 70, accuracy: 0.01)
        XCTAssertTrue(finger.vertices.allSatisfy { !$0.glows })
        for model in [boat, boatFar, finger, hall] {
            XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Set(Map3DHongKongFerry.meshPalette)), model.name)
        }
        XCTAssertEqual(Map3DFerry.Boat.drawn(forMetres: 715, in: .hongKong), .hongKong)
        XCTAssertEqual(Map3DFerry.Boat.drawn(forMetres: 715, in: .taiwan), .cijin)
    }

    /// Decision 930: Hong Kong's outlying island catamaran as the studio
    /// made it (revision-2's `stats.json`): the triangles, the size, the
    /// window bands lit, the colours the game's own; a long route there
    /// draws it, between the city's hall pier and an island's floating one.
    func testHongKongsOutlyingCatamaranIsTheStudios() throws {
        let boat = Map3DFerry.model(.hongKongOutlying), far = Map3DFerry.model(.hongKongOutlying, far: true)
        XCTAssertEqual(boat.triangleCount, 2_024)
        XCTAssertEqual(far.triangleCount, 592)
        XCTAssertEqual(boat.maximum.x - boat.minimum.x, Map3DFerry.Boat.hongKongOutlying.length, accuracy: 0.01)
        XCTAssertEqual(boat.maximum.y - boat.minimum.y, Map3DFerry.Boat.hongKongOutlying.beam, accuracy: 0.01)
        XCTAssertEqual(boat.minimum.z, -0.8, accuracy: 0.01)
        XCTAssertEqual(boat.maximum.z, 11, accuracy: 0.01, "its antennas' top")
        XCTAssertEqual(Set(boat.vertices.filter(\.glows).map(\.color)), [CableParts.Paint.warm])
        XCTAssertEqual(boat.vertices.filter(\.glows).count, 460 * 3)
        XCTAssertFalse(Map3DFerry.Boat.hongKongOutlying.isDoubleEnded, "one bow: it turns round")
        for model in [boat, far] {
            XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Set(Map3DHKOutlyingFerry.meshPalette)), model.name)
        }
        // Longer than the harbour ferry and lower (the roofs).
        XCTAssertGreaterThan(Map3DFerry.Boat.hongKongOutlying.length, Map3DFerry.Boat.hongKong.length)
        XCTAssertLessThan(Map3DFerry.Boat.hongKongOutlying.height, Map3DFerry.Boat.hongKong.height)
        XCTAssertEqual(Map3DFerry.Boat.drawn(forMetres: 3_999, in: .hongKong), .hongKong)
        XCTAssertEqual(Map3DFerry.Boat.drawn(forMetres: 4_000, in: .hongKong), .hongKongOutlying)
        XCTAssertEqual(Map3DFerry.Boat.drawn(forMetres: 4_000, in: .taiwan), .liuqiu)
    }

    /// Decision 1033: Taiwan's Xiaoliuqiu fast ferry as the studio made it
    /// (revision-2's `stats.json`): the triangles, the size, the window
    /// bands lit, the colours the game's own; a Taiwan route of 4 km or
    /// more draws it, a shorter one the river and harbour boats.
    func testTaiwansLongCrossingsDrawTheXiaoliuqiuFerry() throws {
        let boat = Map3DFerry.model(.liuqiu), far = Map3DFerry.model(.liuqiu, far: true)
        XCTAssertEqual(boat.triangleCount, 1_772)
        XCTAssertEqual(far.triangleCount, 596)
        for model in [boat, far] {
            XCTAssertEqual(model.maximum.x - model.minimum.x, Map3DFerry.Boat.liuqiu.length, accuracy: 0.01, model.name)
            XCTAssertEqual(model.maximum.y - model.minimum.y, Map3DFerry.Boat.liuqiu.beam, accuracy: 0.01, model.name)
            XCTAssertEqual(model.minimum.z, -0.8, accuracy: 0.01, model.name)
            XCTAssertEqual(model.maximum.z, 9.45, accuracy: 0.01, "\(model.name): its mast's top")
            XCTAssertEqual(Set(model.vertices.filter(\.glows).map(\.color)), [CableParts.Paint.warm], model.name)
            XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Set(Map3DLiuqiuFerry.meshPalette)), model.name)
        }
        XCTAssertEqual(boat.vertices.filter(\.glows).count, 350 * 3)
        XCTAssertEqual(far.vertices.filter(\.glows).count, 50 * 3)
        XCTAssertFalse(Map3DFerry.Boat.liuqiu.isDoubleEnded, "one bow: it turns round")
        // The wheelhouse's eye inside the boat, under its roof.
        XCTAssertLessThan(Map3DFerry.Boat.liuqiu.bridgeFront, Map3DFerry.Boat.liuqiu.length / 2)
        XCTAssertLessThan(Map3DFerry.Boat.liuqiu.bridgeEye, Map3DFerry.Boat.liuqiu.height)
        XCTAssertLessThan(Map3DFerry.Boat.liuqiu.seatAcross, Map3DFerry.Boat.liuqiu.beam / 2)
        XCTAssertEqual(Map3DFerry.Boat.drawn(forMetres: 3_999, in: .taiwan), .tamsui)
        XCTAssertEqual(Map3DFerry.Boat.drawn(forMetres: 14_000, in: .taiwan), .liuqiu)
        XCTAssertEqual(Map3DFerry.Boat.drawn(forMetres: 14_000, in: .hongKong), .hongKongOutlying)
    }

    func testTheDrawnModelsAreInTheGamesPack() {
        for model in Map3DFerry.drawn {
            XCTAssertNotNil(Self.pack.index(of: model.name), model.name)
            XCTAssertNil(Map3DModelPack.studies.index(of: model.name), model.name)
            // Shaded as a whole vessel, not a car between two others.
            XCTAssertFalse(Map3DTrainOcclusion.isMiddle(model.name), model.name)
        }
        XCTAssertNotNil(Map3DFerries.Models(Self.pack))
    }

    // MARK: - The timetable

    /// Tamsui–Bali's 1,260 m: 6.3 minutes across, two at each end, 16.6
    /// minutes a sailing (GameCore's round trip rounds up to 17).
    func testOneSailingCrossesLiesTurnsAndComesBack() {
        let legs: [Int64] = [1_260]
        XCTAssertEqual(Map3DFerries.sailingMinutes(legMetres: legs), 16.6, accuracy: 1e-9)
        XCTAssertEqual(Map3DFerries.stage(atMinute: 0, legMetres: legs), .sailing(leg: 0, share: 0, outbound: true))
        guard case .sailing(0, let half, true) = Map3DFerries.stage(atMinute: 3.15, legMetres: legs) else { return XCTFail() }
        XCTAssertEqual(half, 0.5, accuracy: 1e-9)
        guard case .docked(1, let lying, true) = Map3DFerries.stage(atMinute: 7.3, legMetres: legs) else { return XCTFail() }
        XCTAssertEqual(lying, 0.5, accuracy: 1e-9)
        guard case .sailing(0, let back, false) = Map3DFerries.stage(atMinute: 8.3 + 3.15, legMetres: legs) else { return XCTFail() }
        XCTAssertEqual(back, 0.5, accuracy: 1e-9)
        guard case .docked(0, _, false) = Map3DFerries.stage(atMinute: 16, legMetres: legs) else { return XCTFail() }
        XCTAssertNil(Map3DFerries.stage(atMinute: 16.6, legMetres: legs))
        XCTAssertNil(Map3DFerries.stage(atMinute: -0.1, legMetres: legs))
        // Three piers: the middle one twice.
        let three: [Int64] = [600, 600]
        guard case .docked(1, _, true) = Map3DFerries.stage(atMinute: 3.5, legMetres: three),
              case .sailing(1, _, true) = Map3DFerries.stage(atMinute: 5, legMetres: three),
              case .docked(1, _, false) = Map3DFerries.stage(atMinute: 3 + 2 + 3 + 2 + 3 + 1, legMetres: three) else { return XCTFail() }
    }

    /// Two boats every 15 minutes from 07:00: the first sails at 07:00,
    /// one is under way at 07:05, none before seven or on a closed day.
    func testTheSailingsFollowTheHeadway() throws {
        let (world, id) = try makeFerryWorld(from: CellPosition(row: 3, column: 10), to: CellPosition(row: 6, column: 30))
        let route = try XCTUnwrap(world.ferryRoute(id: id))
        let departures = Map3DFerries.departures(of: route, onDay: 0)
        XCTAssertEqual(departures.first, 7 * 60)
        XCTAssertEqual(departures.dropFirst().first, 7 * 60 + 15)
        XCTAssertEqual(Int64(departures.count), route.dailyDepartures(onDay: 0))
        func sailings(_ minute: Double, open: Bool = true) -> [Map3DFerries.Stage] {
            Map3DFerries.sailings(of: route, atSecond: minute * 60, open: { _ in open })
        }
        XCTAssertEqual(sailings(6 * 60 + 59), [])
        XCTAssertEqual(sailings(7 * 60 + 5).count, 1)
        XCTAssertEqual(sailings(7 * 60 + 5, open: false), [])
        // A sailing from the evening before runs on past midnight.
        let late = BusService.runs([23 * 60 + 55])
        let night = FerryRoute(id: id, piers: route.piers, legMetres: route.legMetres, service: late, boats: 1)
        XCTAssertEqual(Map3DFerries.sailings(of: night, atSecond: Double(GameTime.secondsPerDay) + 120, open: { _ in true }).count, 1)
    }

    // MARK: - In the scene

    /// Each pier stands out over the water on its side of the river, the
    /// boats' berths off it, and the boat drawn fits the crossing.
    func testThePiersStandOutOverTheWater() throws {
        let (world, _) = try makeFerryWorld(from: CellPosition(row: 3, column: 10), to: CellPosition(row: 6, column: 30))
        let laid = Map3DFerries(world: world, scene: Map3DScene(world: world))
        let line = try XCTUnwrap(laid.lines.first)
        XCTAssertEqual(line.boat, .tamsui)
        XCTAssertEqual(line.piers.count, 2)
        // Row 3 looks south over rows 4 and 5, row 6 north (the plan's
        // rows run with the scene's z), each turned a step of 22.5° toward
        // the other pier, 20 columns along the river.
        XCTAssertEqual(line.piers[0].out.z, cos(Float.pi / 8), accuracy: 1e-4)
        XCTAssertGreaterThan(line.piers[0].out.x, 0)
        XCTAssertEqual(line.piers[1].out.z, -cos(Float.pi / 8), accuracy: 1e-4)
        XCTAssertLessThan(line.piers[1].out.x, 0)
        let scene = Map3DScene(world: world)
        for pier in line.piers {
            let drawn = scene.drawnWater(round: pier.origin, radius: 40)
            // At the drawn shore: water where it stands out from, land a
            // step behind (decision 585 PR-3).
            let edge = pier.origin - pier.out * Map3DFerry.pierOffshore
            XCTAssertTrue(drawn.isWater(x: edge.x, z: edge.z))
            let behind = edge - pier.out * Map3DFerries.shoreStep
            XCTAssertFalse(drawn.isWater(x: behind.x, z: behind.z))
            let gap = (pier.berth - pier.origin).length
            XCTAssertEqual(gap, Map3DFerry.pontoonReach + Map3DFerries.berthGap + Map3DFerry.Boat.tamsui.length / 2, accuracy: 0.01)
        }
        let short = try makeFerryWorld(from: CellPosition(row: 3, column: 20), to: CellPosition(row: 6, column: 22)).world
        XCTAssertEqual(Map3DFerries(world: short, scene: Map3DScene(world: short)).lines.first?.boat, .cijin)
    }

    /// A passenger boat sails bow first both ways and turns round while
    /// it lies at an end; the double-ended ferry keeps its heading and
    /// sails back the other end first.
    func testTheBoatsTurnRoundOrSailBackEndFirst() throws {
        for (to, kind) in [(CellPosition(row: 6, column: 30), Map3DFerry.Boat.tamsui), (CellPosition(row: 6, column: 12), .cijin)] {
            let (world, _) = try makeFerryWorld(from: CellPosition(row: 3, column: 10), to: to)
            let laid = Map3DFerries(world: world, scene: Map3DScene(world: world))
            let line = try XCTUnwrap(laid.lines.first)
            XCTAssertEqual(line.boat, kind)
            let way = Map3DFerries.way(line, leg: 0)
            func forward(_ stage: Map3DFerries.Stage) -> Map3DPoint { Map3DFerries.place(stage, on: line).forward }
            func near(_ a: Map3DPoint, _ b: Map3DPoint) -> Bool { (a - b).length < 1e-3 }
            XCTAssertTrue(near(forward(.sailing(leg: 0, share: 0.5, outbound: true)), way))
            XCTAssertTrue(near(forward(.docked(pier: 1, share: 0, outbound: true)), way))
            if kind == .tamsui {
                XCTAssertTrue(near(forward(.docked(pier: 1, share: 1, outbound: true)), -way))
                // Halfway round it is broadside.
                XCTAssertEqual(forward(.docked(pier: 1, share: 0.5, outbound: true)).dot(way), 0, accuracy: 1e-3)
                XCTAssertTrue(near(forward(.sailing(leg: 0, share: 0.5, outbound: false)), -way))
                XCTAssertTrue(near(forward(.docked(pier: 0, share: 1, outbound: false)), way))
            } else {
                XCTAssertTrue(near(forward(.docked(pier: 1, share: 1, outbound: true)), way))
                XCTAssertTrue(near(forward(.sailing(leg: 0, share: 0.5, outbound: false)), way))
            }
            // Out from the first berth and back to it, eased at the ends.
            XCTAssertTrue(near(Map3DFerries.place(.sailing(leg: 0, share: 0, outbound: true), on: line).point, line.piers[0].berth))
            XCTAssertTrue(near(Map3DFerries.place(.sailing(leg: 0, share: 1, outbound: true), on: line).point, line.piers[1].berth))
            XCTAssertTrue(near(Map3DFerries.place(.sailing(leg: 0, share: 1, outbound: false), on: line).point, line.piers[0].berth))
            let middle = (line.piers[0].berth + line.piers[1].berth) * 0.5
            XCTAssertTrue(near(Map3DFerries.place(.sailing(leg: 0, share: 0.5, outbound: false), on: line).point, middle))
        }
    }

    /// Close to a pier the boats and the pier are drawn whole; a kilometre
    /// off, far; farther than ``Map3DFerries/farReach``, not at all. Idle
    /// boats lie beside the first pier before the first sailing.
    func testNearFarAndNothing() throws {
        let (world, _) = try makeFerryWorld(from: CellPosition(row: 3, column: 10), to: CellPosition(row: 6, column: 30), boats: 3)
        let laid = Map3DFerries(world: world, scene: Map3DScene(world: world))
        let line = try XCTUnwrap(laid.lines.first)
        let pack = Self.pack
        let models = try XCTUnwrap(Map3DFerries.Models(pack))
        let pier = line.piers[0].origin
        let eye = pier + Map3DPoint(0, 60, -60)
        // 06:00: no sailing, three boats beside the pier.
        let dawn = laid.frame(second: 6 * 3_600, eye: eye, target: pier, pack: pack)
        XCTAssertEqual(dawn.nearBoats, 3)
        XCTAssertTrue(dawn.instances.contains { $0.model == models.pier[.pontoon]!.near })
        XCTAssertEqual(dawn.instances.filter { $0.model == models.boat[.tamsui]!.near }.count, 3)
        // 07:01: one sailing, two idle.
        let morning = laid.frame(second: 7 * 3_600 + 60, eye: eye, target: pier, pack: pack)
        XCTAssertEqual(morning.nearBoats + morning.farBoats, 3)
        let far = laid.frame(second: 6 * 3_600, eye: pier + Map3DPoint(0, 600, -1_000), target: pier, pack: pack)
        XCTAssertEqual(far.nearBoats, 0)
        XCTAssertEqual(far.farBoats, 3)
        XCTAssertTrue(far.instances.contains { $0.model == models.pier[.pontoon]!.far })
        let gone = laid.frame(second: 6 * 3_600, eye: pier + Map3DPoint(0, 600, -5_000), target: pier, pack: pack)
        XCTAssertTrue(gone.instances.isEmpty)
        // The idle boats side by side, not on one another.
        let idle = (1...3).map { Map3DFerries.idle($0, on: line).point }
        XCTAssertGreaterThan((idle[1] - idle[0]).length, Map3DFerry.Boat.tamsui.beam)
        // Worst case, every boat whole and far: within the frame's budget.
        let triangles = Map3DFerries.mostNearBoats * Map3DFerry.model(.cijin).triangleCount
            + Map3DFerries.mostFarBoats * Map3DFerry.model(.cijin, far: true).triangleCount
        XCTAssertLessThan(triangles, 180_000)
    }

    // MARK: - Helpers

    /// 64 × 16 cells with water across rows 4 and 5, and one ferry route
    /// between two piers, a boat every 15 minutes.
    private func makeFerryWorld(from a: CellPosition, to b: CellPosition, boats: Int = 2) throws -> (world: GameWorld, id: FerryRouteID) {
        var world = try makeWorld(width: 64 * Land.cellLength, height: 16 * Land.cellLength, balance: Money(10_000_000_000))
        try world.setWater((4...5).flatMap { row in (0..<64).map { CellPosition(row: row, column: $0) } })
        let route = try world.createFerryRoute(piers: [a, b], service: .every(minutes: 15), boats: boats)
        return (world, route.id)
    }
}
