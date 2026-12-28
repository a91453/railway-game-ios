import Foundation
import GameCore
import XCTest
@testable import GamePresentation

/// Tests inspect generated geometry and runtime dispatch, not just recipe inputs.
final class Map3DEMU3000Tests: XCTestCase {
    private var pack: Map3DModelPack { .standard }

    func testAnActualWorldEMUUsesTheNewMeshesAtTheirOwnScale() throws {
        var world=try makeWorld(width:128_000,height:65_536,balance:100_000_000)
        let a=try world.buildTrackNode(at:WorldCoordinate(x:4_096,y:32_768))
        let b=try world.buildTrackNode(at:WorldCoordinate(x:118_784,y:32_768))
        try world.buildTrackEdge(from:a,to:b)
        let train=try world.purchaseTrain(named:"EMU miniature",as:.emu3000).id
        try world.setTrainCars(train,to:12)
        try world.placeTrain(train,at:.onEdge(TrackTraversal(edge:.edge(1),direction:.forward),offset:64_000))
        let scene=Map3DScene(world:world),motion=TrainMotion(world:world,time:0),heights=Map3DTrains.Heights(world:world)
        let boxes=Map3DTrains.frame(motion,progress:1,heights:heights,in:scene,models:nil,eye:nil)
        let first=try XCTUnwrap(boxes.boxes.vertices.first?.position)
        let near=Map3DTrains.frame(motion,progress:1,heights:heights,in:scene,models:pack,eye:first+Map3DPoint(0,100,0))
        XCTAssertEqual(near.instances.count,12);XCTAssertTrue(near.boxes.isEmpty)
        XCTAssertEqual(near.instances.map {pack.models[$0.model].name},["head","car","panto","car","et","em6","ep7","car","car","ep10","car","tail"].map {"set-emu3000-"+$0})
        for instance in near.instances {
            let t=instance.transform
            XCTAssertEqual(sqrt(t[0]*t[0]+t[1]*t[1]+t[2]*t[2]),1,accuracy:0.001,"native metre scale, no generic 20m stretch")
        }
        let far=Map3DTrains.frame(motion,progress:1,heights:heights,in:scene,models:pack,eye:first+Map3DPoint(0,700,0))
        XCTAssertEqual(far.instances.count,12)
        XCTAssertTrue(far.instances.allSatisfy {pack.models[$0.model].name.hasPrefix("set-emu3000Far-")})
    }
    func testRealTwelveCarRolesReachTheRuntimeAndFarLOD() throws {
        let cars=try XCTUnwrap(pack.layout(forType:"EMU3000",count:12))
        // The recipes' lamps as drawn (decision 449 lights them at a train's ends).
        let recipes=Map3DModelPack.unbaked
        let names=["head","car","panto","car","et","em6","ep7","car","car","ep10","car","tail"]
        XCTAssertEqual(cars.map {pack.models[$0.model].name},names.map {"set-emu3000-"+$0})
        XCTAssertEqual(cars.reduce(Float(0)) {$0+$1.length+$1.gap},245.7,accuracy:0.001)
        for (i,car) in cars.enumerated() {
            let m=pack.models[car.model]
            XCTAssertEqual(car.gap,0)
            XCTAssertEqual(m.minimum.z,0,accuracy:0.00001)
            XCTAssertEqual(pack.model(car.model,forType:"EMU3000",count:12,at:499),car.model)
            let farIndex=try XCTUnwrap(pack.model(car.model,forType:"EMU3000",count:12,at:500))
            let far=pack.models[farIndex]
            XCTAssertEqual(far.name,"set-emu3000Far-"+names[i])
            XCTAssertLessThan(far.triangleCount,m.triangleCount*2/3)
            XCTAssertEqual(far.length,m.length,accuracy:0.00001)
            XCTAssertEqual(m.maximum.z>4.3,[2,6,9].contains(i),"actual raised collectors only on cars3/7/10")
            if i>0 && i<11 {XCTAssertFalse(recipes.models[car.model].vertices.contains(where:\.glows),"no cab lamps on intermediate units")}
            XCTAssertNil(pack.model(car.model,forType:"EMU3000",count:12,at:900))
        }
        let head=recipes.models[cars[0].model],tail=recipes.models[cars[11].model]
        XCTAssertFalse(head.vertices.filter(\.glows).isEmpty)
        XCTAssertTrue(head.vertices.filter(\.glows).allSatisfy {$0.x>0})
        XCTAssertTrue(tail.vertices.filter(\.glows).allSatisfy {$0.x<0})
        XCTAssertFalse(pack.isTurned(forType:"EMU3000",carIndex:11,count:12),"tail already rotated")
    }
    func testExistingGameCarCountsAndLocksStillWork() throws {
        for count in 1...16 {
            let cars=try XCTUnwrap(pack.layout(forType:"EMU3000",count:count))
            XCTAssertEqual(cars.count,count)
            for i in 0..<count {XCTAssertNotNil(pack.modelIndex(forType:"EMU3000",carIndex:i,count:count))}
        }
        var locked=pack;locked.locked.insert("emu3000")
        XCTAssertEqual(locked.models[try XCTUnwrap(locked.modelIndex(forType:"EMU3000",carIndex:0,count:12))].name,"express-cab")
        XCTAssertNil(locked.layout(forType:"EMU3000",count:12))
        for code in ["HSR","n700s","E200CK","puyuma","taroko","emu800"] {XCTAssertNotNil(pack.models(forType:code),code)}
    }
    /// Decision 1140: the studio's ED, EM and EP, near and far, at the
    /// real train's width; the EP's pantograph raised. Decision 2286: all
    /// three made again (decision 1305's: 5,368, 3,578 and 3,720 near).
    func testTheStudiosCarsNearAndFar() {
        let triangles: [String: (Int, Int)] = ["ed": (7_378, 3_214), "em": (3_656, 1_396), "ep": (3_664, 1_440)]
        for far in [false, true] { for unit in Map3DEMU3000.Unit.allCases {
            let m = Map3DEMU3000.model(unit, far: far), counts = triangles[unit.studioCar.file]!
            XCTAssertEqual(m.triangleCount, far ? counts.1 : counts.0, "\(unit) far=\(far)")
            XCTAssertEqual(m.minimum.z, 0, accuracy: 0.0001, "\(unit): its wheels on the rail")
            XCTAssertEqual(m.length, unit.pitch, accuracy: 0.01, "\(unit): its coupler pitch")
            XCTAssertEqual(m.maximum.y - m.minimum.y, 2.946, accuracy: 0.002, "\(unit): the real car's width")
            XCTAssertEqual(m.maximum.z, unit.hasPantograph ? 4.788 : 3.772, accuracy: 0.002, "\(unit)")
            XCTAssertTrue(m.vertices.contains { $0.layer == Map3DVertex.trainGlass }, "\(unit): its windows marked glass")
            XCTAssertTrue(m.vertices.contains { $0.color == Map3DEMU3000.maskColor }, "\(unit): the black trim")
            for v in m.vertices {
                XCTAssertTrue(v.x.isFinite && v.y.isFinite && v.z.isFinite)
                XCTAssertEqual(v.nx*v.nx+v.ny*v.ny+v.nz*v.nz, 1, accuracy: 0.0001)
            }
        }}
    }
    /// The tail is the ED turned, the EP10 the EP turned (its pantograph
    /// at the back end), the ET and the EM6 the EM.
    func testTheTurnedCarsAndTheirPantographs() {
        for far in [false, true] {
            let ed = Map3DEMU3000.model(.ed, far: far), tail = Map3DEMU3000.model(.tail, far: far)
            XCTAssertEqual(tail.vertices.map { Map3DPoint(-$0.x, -$0.y, $0.z) }, ed.vertices.map(\.position))
            for unit in [Map3DEMU3000.Unit.ep3, .ep7, .ep10] {
                let top = Map3DEMU3000.model(unit, far: far).vertices.filter { $0.z > 4.3 }
                XCTAssertFalse(top.isEmpty, "\(unit)")
                XCTAssertTrue(top.allSatisfy { unit == .ep10 ? $0.x < 0 : $0.x > 0 }, "\(unit): its pantograph's end")
            }
            for unit in [Map3DEMU3000.Unit.et, .em6] {
                XCTAssertEqual(Map3DEMU3000.model(unit, far: far).vertices.map(\.position),
                               Map3DEMU3000.model(.em, far: far).vertices.map(\.position))
            }
        }
    }
    /// Only the head's white lamps at its front and the tail's red lamps
    /// at its back are lit.
    func testOnlyTheEndsAreLit() {
        for far in [false, true] {
            let head = Map3DEMU3000.model(.ed, far: far).vertices.filter(\.glows)
            XCTAssertFalse(head.isEmpty)
            XCTAssertTrue(head.allSatisfy { $0.x > 0 && $0.color == Map3DEMU3000.lampColor })
            let tail = Map3DEMU3000.model(.tail, far: far).vertices.filter(\.glows)
            XCTAssertFalse(tail.isEmpty)
            XCTAssertTrue(tail.allSatisfy { $0.x < 0 && $0.color == Map3DPalette.lantern })
            for unit in [Map3DEMU3000.Unit.em, .ep3, .ep10] {
                XCTAssertFalse(Map3DEMU3000.model(unit, far: far).vertices.contains(where: \.glows), "\(unit)")
            }
        }
    }

    /// Decision 2286: the black crown over the windscreen is a round dome
    /// as high as the roof (decision 1305's stood 0.28 m lower), and the
    /// roof is the steel grey of the real train's, its coolers white; near
    /// and far, the tail as the head.
    func testTheRoundCrownAndTheGreyRoof() throws {
        for far in [false, true] { for unit in [Map3DEMU3000.Unit.ed, .tail] {
            let m = Map3DEMU3000.model(unit, far: far), x: Float = unit == .ed ? 7.3 : -7.3
            // The car cut across at `x`: each triangle's segment.
            var cut: [[Map3DPoint]] = []
            for first in stride(from: 0, to: m.vertices.count, by: 3) {
                let corners = (0..<3).map { m.vertices[first + $0].position }
                let points = (0..<3).compactMap { i -> Map3DPoint? in
                    let a = corners[i], b = corners[(i + 1) % 3]
                    guard (a.x < x) != (b.x < x) else { return nil }
                    let share = (x - a.x) / (b.x - a.x)
                    return Map3DPoint(x, a.y + (b.y - a.y) * share, a.z + (b.z - a.z) * share)
                }
                if points.count == 2 { cut.append(points) }
            }
            let top = try XCTUnwrap(cut.joined().map(\.z).max())
            XCTAssertEqual(top, 3.768, accuracy: 0.01, "\(unit) far=\(far): the crown's height")
            func halfWidth(_ below: Float) -> Float {
                let z = top - below
                return cut.filter { ($0[0].z < z) != ($0[1].z < z) }.map {
                    abs($0[0].y + ($0[1].y - $0[0].y) * (z - $0[0].z) / ($0[1].z - $0[0].z))
                }.max() ?? 0
            }
            XCTAssertLessThan(halfWidth(0.02), 0.48, "\(unit) far=\(far): a round crown, no flat top")
            XCTAssertLessThan(halfWidth(0.1), 0.89, "\(unit) far=\(far): a round crown, no flat top")
        }
        for unit in [Map3DEMU3000.Unit.ed, .em, .ep3] {
            var area: [UInt32: Float] = [:]
            let m = Map3DEMU3000.model(unit, far: far)
            for first in stride(from: 0, to: m.vertices.count, by: 3) {
                let a = m.vertices[first], b = m.vertices[first + 1], c = m.vertices[first + 2]
                let up = ((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / 2
                if min(a.z, b.z, c.z) > 3.5, up > 0 { area[a.color, default: 0] += up }
            }
            XCTAssertGreaterThan(area[Map3DEMU3000.steelColor] ?? 0, 2 * (area[Map3DEMU3000.bodyColor] ?? 0), "\(unit) far=\(far): the roof's grey")
        }}
    }

    /// Decision 1305: the second round's palette slot 2 is the red band
    /// at the roof's shoulder, on every car near and far, the Puyuma's
    /// band red; the game's paint turns it teal (and not the Christmas
    /// ornaments' red), and the face slate.
    func testTheRedShoulderBandAndItsPaint() throws {
        XCTAssertEqual(Map3DEMU3000.meshPalette[2], Map3DTEMU2000.band)
        XCTAssertEqual(Map3DEMU3000.accentColor, Map3DTEMU2000.band)
        XCTAssertNil(TrainPaint.shade(of: Map3DWinterDecor.Material.ornamentRed.colour, in: Map3DEMU3000.accentColor))
        let game = try XCTUnwrap(TrainPaintFamily.named(set: "emu3000")?.paint("game"))
        XCTAssertEqual(game.swaps, [TrainPaint.Swap(from: Map3DPalette.emu3000Black, to: Map3DPalette.tunnelLining),
                                    TrainPaint.Swap(from: Map3DTEMU2000.band, to: Map3DPalette.taiwanGameTeal)])
        for far in [false, true] { for unit in [Map3DEMU3000.Unit.ed, .em, .ep3] {
            let m = Map3DEMU3000.model(unit, far: far)
            XCTAssertTrue(m.vertices.contains { $0.color == Map3DTEMU2000.band }, "\(unit) far=\(far): the red band")
            XCTAssertFalse(m.vertices.contains { $0.color == Map3DPalette.emu3000Shoulder }, "\(unit) far=\(far): no grey shoulder")
        }}
    }

    /// Decisions 1305 and 2286: the night of the studio's night view (its
    /// `night-lights.json`), face for face. The head's white lamps (64
    /// near, 40 far) at its front, the tail's red ones (32, 20) at its
    /// back; every saloon and door window lit; the cab cars' own glass
    /// (its windscreen, teardrop side windows, cab doors' glass and the
    /// lamp recesses' floors: 552 near, 286 far, all beyond 6.2 m of the
    /// middle) and the gangways dark.
    func testTheNightLightsAsTheStudioDrewThem() throws {
        let lamps: [Bool: (head: Int, tail: Int)] = [false: (64, 32), true: (40, 20)]
        let windows: [String: (Int, Int)] = ["ed": (320, 48), "em": (404, 60), "ep": (376, 56)]
        let cabGlass: [Bool: Int] = [false: 552, true: 286]
        XCTAssertEqual(Map3DEMU3000.cabGlassIndex, 8)
        XCTAssertEqual(Map3DEMU3000.meshPalette[8], Map3DTrainStyle.glass)
        // The cab's glass reaches back past the usual reach (2.8 m from the end).
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-emu3000Far-tail"), 4.475, accuracy: 0.0001)
        // A train without a reach of its own keeps the usual one (the EMU800 has its own since decision 2337).
        XCTAssertEqual(Map3DTrainLights.cabReach(for: "set-emu500-head"), Map3DTrainLights.cabReach)
        for far in [false, true] {
            let models = Dictionary(uniqueKeysWithValues: Map3DEMU3000.gameModels(far: far).map { ($0.name, $0) })
            func model(_ unit: Map3DEMU3000.Unit) throws -> Map3DModelPack.Model {
                try XCTUnwrap(models[Map3DEMU3000.gameName(unit, far: far)])
            }
            let head = try model(.ed), tail = try model(.tail)
            XCTAssertEqual(Map3DTrainLights.car(head).front.head.count / 3, lamps[far]!.head, "far=\(far): the head's white lamps")
            XCTAssertEqual(Map3DTrainLights.car(tail).back.tail.count / 3, lamps[far]!.tail, "far=\(far): the tail's red lamps")
            for unit in Map3DEMU3000.Unit.allCases {
                let m = try model(unit), expected = windows[unit.studioCar.file]!
                let panes = try XCTUnwrap(Map3DTrainLights.windowModel(of: m), "\(unit) far=\(far)").vertices
                XCTAssertEqual(panes.count / 3, far ? expected.1 : expected.0, "\(unit) far=\(far): its lit windows")
                guard unit.isCab else { continue }
                // Its cab's glass: the ED's +x end, the tail's -x end.
                let way: Float = unit == .ed ? 1 : -1
                var cab = 0
                for start in stride(from: 0, to: m.vertices.count, by: 3) where m.vertices[start].color == Map3DEMU3000.glassColor {
                    let x = (m.vertices[start].x + m.vertices[start + 1].x + m.vertices[start + 2].x) / 3
                    if x * way > Map3DEMU3000.cabGlassFrom { cab += 1 }
                }
                XCTAssertEqual(cab, cabGlass[far]!, "\(unit) far=\(far): the cab's glass")
                XCTAssertTrue(panes.allSatisfy { $0.x * way < Map3DEMU3000.cabGlassFrom }, "\(unit) far=\(far): the cab's glass dark")
                // The gangway end (the other) has no glass lit near it either.
                XCTAssertTrue(panes.allSatisfy { -$0.x * way < m.maximum.x - 1 }, "\(unit) far=\(far): the gangway dark")
            }
        }
    }
}
