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
    /// Decision 1140: the studio's ED, EM and EP (assets-2 #1015), near
    /// and far, at the real train's width; the EP's pantograph raised.
    func testTheStudiosCarsNearAndFar() {
        let triangles: [String: (Int, Int)] = ["ed": (5_276, 2_598), "em": (3_202, 1_252), "ep": (3_344, 1_460)]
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
}
