import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2450: the Alishan Forest Railway's new train, Evi, beside the
/// classic DL-38 train: its cars, its lamps pulled and pushed, its windows at
/// night, its doors, where it runs and how a player picks it.
@MainActor
final class Map3DAlishanEviTests: XCTestCase {
    private typealias Evi = Map3DAlishanEvi
    private typealias Lights = Map3DTrainLights
    private var pack: Map3DModelPack { .standard }

    private func car(_ role: String, far: Bool = false) throws -> Map3DModelPack.Model {
        let name = "set-\(Evi.key)\(far ? "Far" : "")-\(role)"
        return try XCTUnwrap(Map3DTrainSet.byKey[Evi.key + (far ? "Far" : "")]?.models().first { $0.name == name }, name)
    }

    // MARK: The cars

    func testTheSixMeshesKeepEveryTriangleAndTheirSizes() throws {
        let units: [(Evi.Unit, near: Int, far: Int, length: Float, width: Float, height: Float)] = [
            (.head, 6_934, 2_674, 10.4, 2.16, 3.18), (.middle, 3_446, 1_058, 13, 2.24, 3.13), (.tail, 4_856, 1_470, 13, 2.24, 3.13),
        ]
        for (unit, near, far, length, width, height) in units {
            for (distant, triangles) in [(false, near), (true, far)] {
                let model = try XCTUnwrap(Evi.model(unit, far: distant))
                XCTAssertEqual(model.triangleCount, triangles, model.name)
                XCTAssertEqual(model.length, length, accuracy: 0.002, model.name)
                XCTAssertEqual(model.length, unit.pitch, accuracy: 0.002, model.name)
                XCTAssertEqual(model.minimum.x, -length / 2, accuracy: 0.002, model.name)
                XCTAssertEqual(model.maximum.y - model.minimum.y, width, accuracy: 0.002, model.name)
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.005, model.name)
                XCTAssertEqual(model.maximum.z, height, accuracy: 0.002, model.name)
                XCTAssertEqual(unit.height, height)
                XCTAssertTrue(Set(model.vertices.map(\.color)).isSubset(of: Set(Evi.meshPalette)), model.name)
            }
        }
    }

    /// The locomotive, coaches and the driving trailer, each its own length,
    /// at every length a line may run: six make 75.4 m.
    func testAnyNumberOfCarsKeepsItsTwoEnds() throws {
        for key in [Evi.key, Evi.key + "Far"] {
            for count in 2...8 {
                let laid = try XCTUnwrap(pack.layout(forType: key, count: count), "\(key) \(count)")
                XCTAssertEqual(laid.map { pack.models[$0.model].name },
                               ["set-\(key)-head"] + Array(repeating: "set-\(key)-car", count: count - 2) + ["set-\(key)-tail"])
                XCTAssertEqual(laid.reduce(0) { $0 + $1.length }, 10.4 + 13 * Float(count - 1), accuracy: 0.01, "\(key) \(count)")
            }
        }
        let shown = try XCTUnwrap(Map3DShowcase.layout(keys: [Evi.key], pack: pack).first)
        XCTAssertEqual(shown.cars.count, 6)
        XCTAssertEqual(shown.length, 75.4, accuracy: 0.05)
    }

    /// A look of its own, the classic train as it was, no train type.
    func testItIsALookBesideTheClassicOne() throws {
        XCTAssertNotNil(Map3DTrainSet.byKey["ALISHAN"])
        XCTAssertNil(TrainType(rawValue: Evi.key), "no train type of its own")
        XCTAssertEqual(SavedGame.currentVersion, 131)
        let entry = try XCTUnwrap(Map3DShowcase.entry(Evi.key))
        XCTAssertEqual(entry.gauge, 0.762, accuracy: 0.0001)
        for (language, name) in [(DisplayLanguage.english, "Alishan Evi (Senli)"), (.traditionalChinese, "森里號（Evi）"), (.japanese, "森里号（Evi）")] {
            XCTAssertEqual(entry.name(in: language), name)
            XCTAssertEqual(RealLineStock.name(ofSet: Evi.key, in: language), name)
            XCTAssertEqual(TrainAppearanceOverrideRegistry.option(id: "tw.mountain.evi762")?.displayName(in: language), name)
        }
        XCTAssertNotNil(GarageTrainStories.curated[Evi.key])
        XCTAssertEqual(GarageDiorama.recommended(forKey: Evi.key), .alishanForest)
        XCTAssertEqual(TractionPowerNeutralSectionAdvisor.supply(forModelKey: Evi.key), .nonElectrified)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Evi.key), .standard)
    }

    // MARK: Lamps and windows

    /// The lamps are at the two free ends alone, white and red of their own.
    func testEachFreeEndHasItsOwnWhiteAndRedLamps() throws {
        for far in [false, true] {
            let head = Lights.car(try car("head", far: far)).front, tail = Lights.car(try car("tail", far: far)).back
            for (end, lamps, way) in [("locomotive", head, Float(1)), ("driving trailer", tail, -1)] {
                XCTAssertFalse(lamps.head.isEmpty, end)
                XCTAssertFalse(lamps.tail.isEmpty, end)
                XCTAssertTrue(lamps.head.allSatisfy { !Lights.isRed($0.color) && $0.x * way > 4.8 }, end)
                XCTAssertTrue(lamps.tail.allSatisfy { Lights.isRed($0.color) && $0.x * way > 4.8 }, end)
                // Its own red lenses, not the white ones turned red.
                XCTAssertNotEqual(Set(lamps.head.map { ($0.z * 100).rounded() }), Set(lamps.tail.map { ($0.z * 100).rounded() }), end)
            }
            // The coaches show none.
            let coach = try car("car", far: far)
            XCTAssertFalse(coach.vertices.contains { Lights.lensColours.contains($0.color) || $0.glows })
        }
    }

    /// At night the coaches' windows light and nothing else: not the
    /// locomotive's or the driving cab's glass, nor the forest railway's black.
    func testOnlyTheSaloonWindowsLightAtNight() throws {
        XCTAssertFalse(Lights.isGlass(Map3DPalette.eviCharcoal))
        XCTAssertFalse(Map3DTrainMaterial.isGlassColour(Map3DPalette.eviCharcoal))
        for (index, colour) in Evi.meshPalette.enumerated() {
            XCTAssertEqual(Lights.isGlass(colour), index == 11 || index == 12, "paint \(index)")
        }
        for far in [false, true] {
            XCTAssertNil(Lights.windowModel(of: try car("head", far: far)), "the locomotive")
            // The side area the studio measured, both sides: 6.89 and 6.18 m² each.
            for (role, side) in [("car", Float(6.88)), ("tail", 6.18)] {
                let model = try car(role, far: far)
                let panes = try XCTUnwrap(Lights.windowModel(of: model), role)
                var area: Float = 0
                for start in stride(from: 0, to: panes.vertices.count, by: 3) {
                    let at = panes.vertices[start ..< start + 3].map { Map3DPoint($0.x, $0.y, $0.z) }
                    area += (at[1] - at[0]).cross(at[2] - at[0]).length / 2
                }
                XCTAssertEqual(area, side * 2, accuracy: side * 0.05, "\(role) far \(far)")
                if role == "tail" {
                    XCTAssertGreaterThan(try XCTUnwrap(panes.vertices.map(\.x).min()), -6.5 + Lights.cabReach, "the cab stays dark")
                }
                XCTAssertFalse(Map3DTrainMaterial.marked(model).vertices.contains { $0.color == Map3DPalette.eviCharcoal && $0.isTrainMaterial }, role)
            }
        }
    }

    // MARK: Doors

    /// One leaf a side on the coaches and the driving trailer, out 18 mm and
    /// 720 mm along; none on the locomotive.
    func testTheCoachDoorsSlide() throws {
        XCTAssertNil(Map3DTrainDoors.definitions["set-\(Evi.key)-head"])
        for role in ["car", "tail"] {
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions["set-\(Evi.key)-\(role)"], role)
            XCTAssertEqual(doors.map(\.side).sorted(), [-1, 1], role)
            let index = try XCTUnwrap(pack.index(of: "set-\(Evi.key)-\(role)"))
            let rig = try XCTUnwrap(pack.doorRigs[index], role)
            XCTAssertEqual(rig.leaves.count, 2, role)
            // Both slide toward the middle of the car.
            for leaf in rig.leaves { XCTAssertEqual(leaf.travel, 0.72, accuracy: 0.0001, role) }
        }
    }

    // MARK: Pulled and pushed

    /// A straight line of the forest railway's track with a six-car train.
    private func world() throws -> (GameWorld, TrainID) {
        var world = try makeWorld(width: 128_000, height: 65_536, balance: 100_000_000)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 32_768))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 118_784, y: 32_768))
        let edge = try world.buildTrackEdge(from: a, to: b, mountain: true, gauge: .forest)
        let alpha = try world.buildStation(named: "A", at: PlanPoint(x: 8_192, y: 33_280)).id
        try world.addTrackPlatform(alpha, on: edge, from: 0, to: 8_192)
        let beta = try world.buildStation(named: "B", at: PlanPoint(x: 110_592, y: 33_280)).id
        try world.addTrackPlatform(beta, on: edge, from: 106_000, to: 114_688)
        let line = try world.createLine(named: "Line", stops: [alpha, beta]).id
        let train = try world.purchaseTrain(named: "Train 1").id
        try world.setTrainType(train, to: .alishan)
        try world.setTrainCars(train, to: 6)
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 64_000))
        try world.assignTrain(train, to: line)
        return (world, train)
    }

    /// Whichever end leads, its lamps are white and the other end's red:
    /// pulled, then pushed out of a zigzag, then pulled again.
    func testTheLeadingEndIsWhitePulledAndPushed() throws {
        let (world, train) = try world()
        let scene = Map3DScene(world: world), heights = Map3DTrains.Heights(world: world).wearing([train: Evi.key])
        func frame(pushed: Bool) throws -> Map3DTrains.Frame {
            let motion = TrainMotion(world: world, time: 0).pushing(pushed ? [train] : [])
            let boxes = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil)
            let first = try XCTUnwrap(boxes.boxes.vertices.first?.position)
            return Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: first + Map3DPoint(0, 100, 0))
        }
        let pulledNames = ["set-\(Evi.key)-head"] + Array(repeating: "set-\(Evi.key)-car", count: 4) + ["set-\(Evi.key)-tail"]
        for pushed in [false, true, false] {
            let drawn = try frame(pushed: pushed)
            let names = drawn.instances.map { pack.models[$0.model].name }
            XCTAssertEqual(names, pushed ? pulledNames.reversed() : pulledNames)
            XCTAssertEqual(drawn.ends.map(\.instance), [0, 5])
            XCTAssertEqual(drawn.ends.map(\.isTail), [false, true])
            // The locomotive's lamps are its front's, the driving trailer's its back's.
            XCTAssertEqual(drawn.ends.map(\.atFront), pushed ? [false, true] : [true, false])
            for end in drawn.ends {
                let model = try car(names[end.instance].hasSuffix("-head") ? "head" : "tail")
                let lamps = Lights.car(model).lamps(atFront: end.atFront)
                let lit = end.isTail ? lamps.tail : lamps.head
                XCTAssertFalse(lit.isEmpty)
                XCTAssertTrue(lit.allSatisfy { Lights.isRed($0.color) == end.isTail }, "pushed \(pushed): \(model.name)")
                // On the end that faces out, not the one coupled on.
                let out: Float = model.name.hasSuffix("-head") ? 1 : -1
                XCTAssertTrue(lit.allSatisfy { $0.x * out > 4.8 }, "pushed \(pushed): \(model.name)")
            }
        }
    }

    // MARK: Where it runs

    /// The real line before anyone buys it: on the main line the DL-38 and
    /// Evi take turns by the train's number, both on any day; the short
    /// lines on the mountain keep the DL-38.
    func testTheMainLineShowsBothTrains() throws {
        let operations = try XCTUnwrap(Map3DRealTrainsTests.railways?.operations)
        let traffic = RealTrainTraffic(operations: operations) { _ in true }
        let lines = traffic.lines.filter { $0.system == "afr" }
        XCTAssertGreaterThan(lines.count, 1)
        for line in lines {
            let formation = Map3DRealTrains.formation(system: "afr", line: line.line)
            var keys: Set<String> = []
            for weekday in 1...7 {
                var today: Set<String> = []
                for minute in stride(from: 0, to: 24 * 60, by: 5) {
                    let day = RealServiceDay(weekday: weekday), before = RealServiceDay(weekday: weekday - 1)
                    for place in traffic.places(of: line, at: Double(minute * 60), on: day, dayBefore: before) {
                        let drawn = Map3DRealTrains.formation(of: formation, system: "afr", place: place.key)
                        XCTAssertEqual(drawn.key, line.line.id == "AFR_MAIN" && Map3DTrainSet.number(ofRealTrain: place.key) % 2 != 0 ? Evi.key : "ALISHAN")
                        XCTAssertEqual(drawn.cars, 6)
                        today.insert(drawn.key)
                    }
                }
                if line.line.id == "AFR_MAIN" { XCTAssertEqual(today, ["ALISHAN", Evi.key], "weekday \(weekday)") }
                keys.formUnion(today)
            }
            if line.line.id != "AFR_MAIN" { XCTAssertEqual(keys, ["ALISHAN"], line.line.id) }
        }
    }

    /// The line once bought: both trains until the player picks one, then
    /// every train that one (the odd-numbered too), and back; the game is as
    /// it was.
    func testTheBoughtLinesPlayerPicksEitherTrain() throws {
        let opened = try AlishanSaleTests.game()
        let sale = try XCTUnwrap(opened.buyableRealLines.first { $0.id == AlishanSaleTests.id })
        XCTAssertTrue(opened.acquireRealLine(opened.realLineOffer(for: sale)), opened.message?.text ?? "")
        var world = opened.world
        try world.advance(ticks: 8 * 60)
        let session = GameSession(world: world, language: .traditionalChinese)
        session.setTrainAppearanceAccess(.freeStarter(.taiwan), region: .taiwan)
        let line = try XCTUnwrap(world.acquisition(of: AlishanSaleTests.id)?.line)
        let trains = try XCTUnwrap(world.line(id: line)?.assignedTrains)
        XCTAssertTrue(trains.contains { $0.rawValue % 2 != 0 } && trains.contains { $0.rawValue % 2 == 0 })
        let runs = TrainMotion(world: world, time: 0).runs.filter { trains.contains($0.train) }
        XCTAssertTrue(runs.contains { $0.train.rawValue % 2 != 0 }, "an odd-numbered train out")

        /// What each train of the line is drawn as now.
        func drawn() -> Set<String> {
            let heights = Map3DTrains.Heights(world: world).wearing(session.trainAppearanceSetKeys)
            return Set(runs.map { Map3DTrains.modelKey(of: $0, heights: heights, locked: []) })
        }
        for train in trains {
            XCTAssertEqual(RealLineStock.setKeys(in: world)[train], train.rawValue % 2 != 0 ? Evi.key : "ALISHAN")
        }
        XCTAssertTrue(session.offersTrainAppearance(on: line))
        let menu = try XCTUnwrap(session.trainAppearanceMenu(for: line))
        XCTAssertEqual(menu.regionGroups.flatMap(\.entries).map(\.id), ["tw.mountain.narrow762", "tw.mountain.evi762"], "the two and no other")
        XCTAssertTrue(menu.compatibleOptions.allSatisfy(\.isSelectable), "bought with the line, no unlock")

        for (id, key) in [("tw.mountain.narrow762", "ALISHAN"), ("tw.mountain.evi762", Evi.key), ("tw.mountain.narrow762", "ALISHAN")] {
            XCTAssertEqual(session.chooseTrainAppearance(id, on: line), .allowedSameRegion)
            XCTAssertEqual(session.trainAppearanceSetKeys, Dictionary(uniqueKeysWithValues: trains.map { ($0, key) }))
            XCTAssertEqual(drawn(), [key], id)
            XCTAssertEqual(session.trainAppearancePortraitKey(for: line), key)
        }
        // Another line's look stays off it.
        XCTAssertEqual(session.chooseTrainAppearance("tw.commuter.emu800", on: line), .lockedIncompatibleLineOrTrainType)
        session.restoreDefaultTrainAppearance(on: line)
        XCTAssertEqual(session.trainAppearanceSetKeys, [:])
        XCTAssertEqual(session.world, world, "no command: the game is as it was")
    }

    /// Any other real line bought keeps its own trains: nothing to pick.
    func testNoOtherBoughtLineOffersAChoice() throws {
        let track = TestLine(tiles: 7, row: 1)
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 10_000_000, speed: .normal)
        try track.build(in: &world)
        let alpha = try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        let beta = try track.buildStation(named: "Beta", beside: 3, at: 0, in: &world)
        let line = try world.createLine(named: "Neiwan", stops: [alpha, beta]).id
        let train = try world.purchaseTrain(named: "T1").id
        try world.assignTrain(train, to: line)
        world.acquisitions.append(LineAcquisition(realLine: "tra:NEIWAN", line: line, day: 0, value: .zero))
        let session = GameSession(world: world, language: .traditionalChinese)
        session.setTrainAppearanceAccess(.allRegionsUnlocked(), region: .taiwan)
        XCTAssertFalse(session.offersTrainAppearance(on: line))
        XCTAssertEqual(session.trainAppearanceMenu(for: line)?.availableOptions, [])
    }
}
