import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// ARCHITECTURE decision 230: the trains of the native 3D map, made in code.
final class Map3DModelTests: XCTestCase {
    private var pack: Map3DModelPack { .standard }

    func testEveryStyleHasACabAndAMiddleCarOfTheRightSize() {
        // Decision 244: and the street furniture after the trains (decision
        // 445: the pedestrian signals' after it);
        // decision 259: then the people and vehicles; decision 318: then the
        // sets'; decision 400, 10i-6: then the route bus. K1-1: the static
        // studies (TEMU2000; the PP display roles, near and far, and the
        // E1000; the EMU800 study's roles, the EMU500 study's units and
        // formation, the C341 study's units, the EMU900 study's roles and
        // the 610 study's four roles at three LODs, and the Sanying study's
        // two roles at two LODs) are the tools' pack's.
        let pantoStyles = Map3DTrainStyle.all.filter { !$0.pantographCars.isEmpty }.count
        let sets = Map3DTrainSet.all.map { $0.models().count }.reduce(0, +)
        let temu1000Models = Map3DTEMU1000.Unit.allCases.count + 1
        // `.bus` shares `life-lowFloorBus-route` instead of duplicating it.
        let baseModels = Map3DTrainStyle.all.count * 2 + pantoStyles + Map3DProp.allCases.count + Map3DSceneryProp.allCases.count + Map3DPedestrianSignal.modelCount + (Map3DStreetModel.allCases.count - 1) + sets
        let temu2000Models = Map3DTEMU2000.Unit.allCases.count * 2 + 1
        let shortSets = Map3DGreenTram.Section.allCases.count + 1 + Map3DGreenCommuter.Unit.allCases.count + 1 + temu1000Models
        let longSets = Map3DThreeCarUrban.Unit.allCases.count + 1 + Map3DFiveSectionLRT.Unit.allCases.count + 1 + Map3DSevenSectionLRT.Unit.allCases.count + 1
        let rest = Map3DFourCarMetro.Unit.allCases.count + 1 + Map3DSevenCarBlue.Unit.allCases.count + 1 + Map3DDuplexSteam.Unit.allCases.count + 1 + Map3DTrainShapeRefresh.ids.count + 1
        let ppDisplayModels = Map3DPPPassenger.roles.count * 2 + 2 // E1000 near/far
        let emu500Models = Map3DEMU500.Unit.allCases.count + 1
        let taipei610Models = Map3DTaipei610.Role.allCases.count * 3 // near, far, light
        // Decision 732: Hong Kong's traffic signals.
        let hongKongSignals: Int = Map3DHongKongSignal.drawn.count
        // Decision 794: the winter event's trees and lights.
        let winterDecor: Int = Map3DWinterLights.drawn.count
        // Decision 831: Santa's sleigh's stand-in.
        let santa = 1
        // Decision 840: the Santa Claus village's reindeer.
        let herd: Int = Map3DReindeerHerd.drawn.count
        // Decision 846: the pedestrian signals with no countdown's box.
        let plainWalks: Int = Map3DPedestrianSignal.plainDrawn.count
        // Its later note: Finland's street furniture.
        let finlandStreet: Int = Map3DFinlandStreet.Unit.allCases.count
        // Decision 889: the yellow tit's four poses.
        let yellowTit: Int = Map3DYellowTit.drawn.count
        // Decision 921: Japan's traffic signals.
        let japanSignals: Int = Map3DJapanSignal.Unit.allCases.count
        // Decision 923: Japan's utility poles and pedestrian signals.
        let japanStreet: Int = Map3DJapanStreet.Unit.allCases.count
        // Decision 918: the parked bicycles.
        let bicycles: Int = Map3DBicycle.Unit.allCases.count + Map3DPedestrian.drawn.count
        // Decision 941: the level crossings' boom; decision 1912: and their
        // posts and cabinets.
        let crossingBoom: Int = Map3DCrossingGate.drawn.count
        // Decision 949: the bicycle rack and shed.
        let bikeParking: Int = Map3DBikeParking.Unit.allCases.count
        // Decision 1037: the second batch of people.
        let secondPeople: Int = Map3DPedestrian.secondDrawn.count
        // Decision 1109: Ocean Park's cable car, its cabins and towers.
        let oceanPark: Int = Map3DOceanParkCableway.drawn.count
        // Decision 1110: the registered landmarks' parts that turn.
        let turning: Int = Map3DTurningRides.drawn.count
        // Phase 4b: trackside rigid-body micro-animation parts.
        let tracksideMicroAnim: Int = Map3DTracksideMicroAnim.drawn.count
        // Decision 1202: calm-water mallard duck, mute swan and swanling.
        let waterfowl: Int = Map3DWaterfowl.drawn.count
        // Decision 1204: studio closed low-poly species trees and shrubs (near/far).
        let natureTrees: Int = Map3DNatureTrees.drawn.count
        // Registered bus models (Map3DBusRegistry) before the standard route bus.
        let routeBuses: Int = Map3DBusRegistry.drawn.count
        // Decision 449: and after them, the running cars' windows. Decision
        // 575: the cable car; decision 585, PR-3: the ferries and their pier;
        // decision 699: the aircraft and the airfields' vehicles; decision
        // 708: the coaches and the coach stop.
        let modelCounts: [Int] = [
            baseModels, shortSets, longSets, rest,
            Map3DCableCar.drawn.count, Map3DFerry.drawn.count, Map3DAircraft.drawn.count, Map3DCoaches.drawn.count,
            hongKongSignals, winterDecor, santa, herd, plainWalks, finlandStreet, yellowTit, japanSignals,
            japanStreet, bicycles, crossingBoom, bikeParking, secondPeople, oceanPark, turning,
            tracksideMicroAnim, waterfowl, natureTrees, routeBuses,
        ]
        XCTAssertEqual(pack.models.filter { !$0.name.hasPrefix(Map3DTrainLights.prefix) }.count, modelCounts.reduce(0, +))
        // One term per line, typed: as a single sum of 30 terms the type
        // checker took 213 s on it (decision 563).
        let studyModels: [Int] = [
            temu2000Models,
            ppDisplayModels,
            Map3DEMU800.Role.allCases.count * 4,
            emu500Models,
            Map3DC341.Unit.allCases.count,
            Map3DEMU900.Role.allCases.count * 6,
            taipei610Models,
            Map3DSanying.Unit.allCases.count * 2,
            Map3DC371.Unit.allCases.count,
            Map3DC381.Unit.allCases.count,
            Map3DTaichungGreen.Role.allCases.count * 2,
            Map3DKaohsiung.Unit.allCases.count * 2,
            // Decision 1132: the studio's whole Kaohsiung light rail trains, near and far.
            2 * 2,
            // R100 two liveries x2, Breezy Blue four roles x2; R200 near/far;
            // Tourism EMU500 x16; R21 G12 and two New Taipei fleets (decision
            // 1122: the studio's whole trains, near and far, 4).
            2 + 2 + 4 + 16 + 12,
            // DR3100, DR3150 and 45DR1000, near and far (decision 1099).
            Map3DTRADiesel.Unit.allCases.count * 2,
            Map3DTaoyuanAirport.Unit.allCases.count * 2, // Decision 1124: the studio's five models.
            Map3DEMU700.Role.allCases.count * 2,
            8,
            Map3DCableCar.studyModels.count,
        ]
        XCTAssertEqual(Map3DModelPack.studies.models.count, studyModels.reduce(0, +))

        for style in Map3DTrainStyle.all {
            var names = [style.name + "-cab", style.name + "-car"]
            if !style.pantographCars.isEmpty { names.append(style.name + "-panto") }
            for name in names {
                guard let index = pack.index(of: name) else { return XCTFail(name) }
                let model = pack.models[index]
                XCTAssertEqual(model.vertices.count % 3, 0)
                // Decision 410: a cab within 4,000 triangles, a middle car 2,000;
                // decision 2246: 2,700, the shared bogies and equipment 844 at most.
                XCTAssertTrue((100...(name.hasSuffix("-cab") ? 4_000 : 2_700)).contains(model.triangleCount), "\(name): \(model.triangleCount) triangles")
                XCTAssertEqual(model.length, style.length, accuracy: 0.5, name)
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01, "\(name) stands on the rail")
                // The roof and its boxes (decision 410: a high-speed car's
                // low cable shrouds; its pantograph stands higher, below).
                if !name.hasSuffix("-panto") {
                    XCTAssertTrue((style.roof...style.roof + 0.33).contains(model.maximum.z), "\(name): the roof and its boxes, \(model.maximum.z)")
                }
                // About a car's width, the proud panels and all.
                XCTAssertEqual(model.maximum.y - model.minimum.y, style.halfWidth * 2, accuracy: 0.12, name)
                XCTAssertTrue(model.vertices.allSatisfy { abs(Map3DPoint($0.nx, $0.ny, $0.nz).length - 1) < 1e-3 })
            }
        }
    }

    func testTheShellFacesOutward() throws {
        let model = pack.models[try XCTUnwrap(pack.index(of: "commuter-car"))]
        // Every triangle of the body's sides faces away from the car's middle.
        var checked = 0
        for start in stride(from: 0, to: model.vertices.count, by: 3) {
            let a = model.vertices[start]
            guard abs(a.ny) > 0.9, abs(a.y) > 1.2 else { continue }
            XCTAssertGreaterThan(a.ny * a.y, 0)
            checked += 1
        }
        XCTAssertGreaterThan(checked, 10)
    }

    func testTheCabHasANoseAndTheLineColourIsMarked() throws {
        let cab = pack.models[try XCTUnwrap(pack.index(of: "highSpeed-cab"))]
        let car = pack.models[try XCTUnwrap(pack.index(of: "highSpeed-car"))]
        let panto = pack.models[try XCTUnwrap(pack.index(of: "highSpeed-panto"))]
        // The nose drops: the front end is lower than the roof.
        let tip = cab.vertices.filter { $0.x > cab.maximum.x - 0.5 }
        XCTAssertLessThan(try XCTUnwrap(tip.map(\.z).max()), 2.5)
        XCTAssertGreaterThan(car.vertices.filter { $0.x > car.maximum.x - 0.5 }.map(\.z).max() ?? 0, 3.5)
        // Some vertices take the line's colour (alpha 0), some are glass.
        XCTAssertTrue(car.vertices.contains { $0.color >> 24 == 0 })
        XCTAssertTrue(car.vertices.contains { $0.color == Map3DTrainStyle.glass })
        // On the N700ST cab, the line-coloured stripe and navy band sweep
        // forward onto the nose, the shoulder headlamps glow low on the
        // shoulder ridge, and the windscreen stops at the cockpit canopy.
        XCTAssertTrue(cab.vertices.contains { $0.x > 4 && $0.color >> 24 == 0 })
        XCTAssertTrue(cab.vertices.contains { $0.x > 4 && $0.color == Map3DTrainStyle.navyLine })
        // (The recipe's: decision 449 lights them at a train's front.)
        let recipe = Map3DModelPack.unbaked.models[try XCTUnwrap(pack.index(of: "highSpeed-cab"))]
        let lamps = recipe.vertices.filter { $0.x > 4 && $0.glows }
        XCTAssertFalse(lamps.isEmpty)
        XCTAssertLessThan(try XCTUnwrap(lamps.map(\.z).max()), 2.3, "headlamps sit low on the shoulder ridge")
        XCTAssertFalse(cab.vertices.contains { $0.x > 6.5 && $0.color == Map3DTrainStyle.glass })
        let noseCrown = cab.vertices.filter { $0.x > 7.5 && $0.x < 9.2 && abs($0.y) < 0.25 && $0.z > 1.5 }
        XCTAssertFalse(noseCrown.isEmpty)
        XCTAssertTrue(noseCrown.allSatisfy { $0.nz > 0 }, "the dropping nose crown faces upward, not inward")
        // Pantograph fairing sits only on Car 4 and Car 9 (indices 3 and 8) of a 12-car HSR set.
        XCTAssertGreaterThan(panto.maximum.z, car.maximum.z)
        // (Decision 318: the HSR type is #900's 700T now, its pantograph
        // cars the same, Map3DTrainSetTests.)
    }

    func testTheModelsAreTheSameEveryTime() {
        let again = Map3DModelPack(styles: Map3DTrainStyle.all)
        XCTAssertEqual(pack.models.map(\.vertices), again.models.map(\.vertices))
    }

    func testEveryTypeWithAStyleHasItsModels() {
        for type in TrainTypeCatalog.builtIn {
            // Decision 318: the Chu-Kuang sets and the Blue Train have their
            // locomotives now (decision 399: and the steam train; decision
            // 531: the Alishan mountain train has its DL-38 and coaches;
            // decision 930: and the maglev, the light monorail and the
            // monorail theirs): every type has its model.
            XCTAssertNotNil(pack.models(forType: type.code), type.code)
        }
        XCTAssertNotNil(pack.models(forType: ""), "a train with no type is a commuter EMU")
    }

    func testACarsModelStandsBetweenItsEndsFacingForward() throws {
        let model = pack.models[0]
        let back = Map3DPoint(10, 2, 0), front = Map3DPoint(10, 2, -20) // facing north, 20 m
        let instance = Map3DTrains.instance(of: model, index: 0, from: back, to: front, stripe: Map3DColor.rgb(0xFF0000))
        let matrix = Map3DMatrix(columns: instance.transform)
        let nose = try XCTUnwrap(matrix.project(Map3DPoint(model.maximum.x, 0, 0)))
        XCTAssertEqual(nose.x, front.x, accuracy: 1e-3)
        XCTAssertEqual(nose.z, front.z, accuracy: 1e-3)
        XCTAssertEqual(nose.y, 2, accuracy: 1e-3, "on the rail")
        let tail = try XCTUnwrap(matrix.project(Map3DPoint(model.minimum.x, 0, 0)))
        XCTAssertEqual(tail.z, back.z, accuracy: 1e-3)
        // The model's left (+y) is the west when it faces north; its top is up.
        let left = try XCTUnwrap(matrix.project(Map3DPoint((model.minimum.x + model.maximum.x) / 2, 1, 0)))
        XCTAssertLessThan(left.x, 10)
        let roof = try XCTUnwrap(matrix.project(Map3DPoint((model.minimum.x + model.maximum.x) / 2, 0, 3)))
        XCTAssertEqual(roof.y, 5, accuracy: 1e-3)
        XCTAssertEqual(instance.stripe.0, 1)
        XCTAssertEqual(instance.floats.count, 20)
    }

    func testNearCarsAreModelsAndFarOnesBoxes() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        try world.advance(ticks: 30)
        let scene = Map3DScene(world: world)
        let motion = TrainMotion(world: world, time: 0)
        let heights = Map3DTrains.Heights(world: world)
        // Decision 227: the cars stand their own length apart.
        let cars = motion.runs.reduce(0) { $0 + TrainCars.count(length: $1.length, carPitch: $1.carPitch) }
        XCTAssertEqual(cars, 4)
        // The eye over the first car.
        let all = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil)
        let first = try XCTUnwrap(all.boxes.vertices.first?.position)
        var near = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: first + Map3DPoint(0, 100, 0))
        // Decision 941: the level crossings' booms beside them, not cars.
        let booms = [Map3DCrossingGate.Unit.boom, .taiwanBoom].flatMap { [$0.rawValue, $0.farName] }.map { pack.index(of: $0) }
        near.instances.removeAll { booms.contains($0.model) }
        XCTAssertEqual(near.instances.count, cars, "a four-car train within reach")
        XCTAssertTrue(near.boxes.isEmpty)
        // A commuter of no type four cars long is the owner's old red car
        // (Map3DRedCommuter): its cab car in front, the same car turned
        // round at the back.
        XCTAssertEqual(near.instances.first?.model, pack.index(of: "set-redCommuter-head"))
        XCTAssertEqual(near.instances.last?.model, pack.index(of: "set-redCommuter-tail"), "the last car is a cab car turned round")
        let far = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: first + Map3DPoint(0, 5_000, 0))
        XCTAssertTrue(far.instances.isEmpty)
        XCTAssertEqual(far.boxes.triangleCount, all.boxes.triangleCount)
    }

    /// After #752: the top of each cab's nose stays the roof's grey, as it
    /// was before #752 (the #764 check found the EMU3000's nose top turned
    /// white); only a diving high-speed nose sweeps its body colour over
    /// the top to the tip.
    func testTheNoseTopIsTheRoofsColourButOnAHighSpeedNose() throws {
        // The recipes' colours, before decision 439's shade.
        let pack = Map3DModelPack.unbaked
        for style in Map3DTrainStyle.all where style.nose > 0 {
            let model = pack.models[try XCTUnwrap(pack.index(of: style.name + "-cab"))]
            let top = style.floor + 0.9 * (style.roof - style.floor)
            // The shell's top over the nose (not the roof boxes above it).
            let noseTop = model.vertices.filter { $0.x > style.length / 2 - style.nose + 0.01 && $0.z > top + 0.01 && $0.z <= style.roof + 0.01 }
            XCTAssertFalse(noseTop.isEmpty, style.name)
            let body = noseTop.filter { $0.color == style.body }.count
            if style.dive > 0 {
                XCTAssertGreaterThan(body, 0, "\(style.name): the body colour sweeps over the nose")
            } else {
                // Glass where the windscreen reaches up (a flat front), the
                // roof's grey over the rest (the EMU3000's long nose).
                // (Decision 410: and the windscreen's dark frame.)
                let frame = Map3DColor.shaded(Map3DTrainStyle.glass, 0.7)
                XCTAssertTrue(noseTop.allSatisfy { [Map3DTrainStyle.roofColour, Map3DTrainStyle.glass, frame].contains($0.color) },
                              "\(style.name): the nose top is the roof's grey or the windscreen")
            }
        }
        // The EMU3000's long nose has the roof's grey on top.
        let express = pack.models[try XCTUnwrap(pack.index(of: "express-cab"))]
        let style = try XCTUnwrap(Map3DTrainStyle.all.first { $0.name == "express" })
        XCTAssertTrue(express.vertices.contains { $0.x > style.length / 2 - style.nose + 0.01 && $0.color == Map3DTrainStyle.roofColour })
    }
}
