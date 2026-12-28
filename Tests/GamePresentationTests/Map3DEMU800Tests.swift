import XCTest
@testable import GamePresentation

final class Map3DEMU800Tests: XCTestCase {
    func testFormationUsesFourEquipmentRolesAndOppositeHalf() {
        XCTAssertEqual(Map3DEMU800.sequence,[.ed,.ema,.ep,.emb,.emb,.ep,.ema,.ed])
        let p=Map3DEMU800.placements
        XCTAssertEqual(p.filter {$0.role == .ep}.map {$0.reversed},[false,true])
        for i in 1..<p.count {
            let pitch:Float=(p[i-1].role == .ed ? 21.25:20.3)/2+(p[i].role == .ed ? 21.25:20.3)/2
            XCTAssertEqual(p[i-1].x-p[i].x,pitch,accuracy:0.0001)
        }
        for far in [false,true] {
            let assembled=Map3DEMU800.formation(far:far)
            XCTAssertEqual(assembled.triangleCount,p.reduce(0){$0+Map3DEMU800.model($1.role,reversed:$1.reversed,far:far).triangleCount})
            XCTAssertEqual(assembled.minimum.z,0,accuracy:0.00001)
        }
    }
    func testActualReversePayloadIsExactlyOneHalfTurn() {
        for role in Map3DEMU800.Role.allCases {for far in [false,true] {
            let a=Map3DEMU800.model(role,far:far),b=Map3DEMU800.model(role,reversed:true,far:far)
            XCTAssertLessThanOrEqual(a.triangleCount,15000)
            XCTAssertEqual(a.vertices.count,b.vertices.count)
            for (u,v) in zip(a.vertices,b.vertices) {
                XCTAssertEqual(v.x,-u.x);XCTAssertEqual(v.y,-u.y);XCTAssertEqual(v.z,u.z)
                XCTAssertEqual(v.nx,-u.nx);XCTAssertEqual(v.ny,-u.ny);XCTAssertEqual(v.nz,u.nz)
                XCTAssertEqual(v.color,u.color);XCTAssertEqual(v.layer,u.layer)
            }
        }}
    }
    func testPantographBelongsOnlyToEPAndRetainsTwoACs() {
        for far in [false,true] {
            for role in Map3DEMU800.Role.allCases {
                let m=Map3DEMU800.model(role,far:far)
                XCTAssertEqual(m.minimum.z,0,accuracy:0.00001)
                if role == .ep {XCTAssertGreaterThan(m.maximum.z,5)}else{XCTAssertLessThan(m.maximum.z,4)}
                let top=m.vertices.filter {$0.z>3.93&&$0.z<4.0}
                XCTAssertTrue(top.contains {$0.x<0});XCTAssertTrue(top.contains {$0.x>0})
            }
        }
    }
    func testStaticRegistrationKeepsTheOperatingMappingAndLastBus() {
        let pack=Map3DModelPack.standard
        // K1-1: the static roles are the tools' pack's, not the game's.
        XCTAssertNotNil(Map3DModelPack.studies.models.first {$0.name=="emu800-ed"})
        XCTAssertNil(pack.models.first {$0.name=="emu800-ed"})
        XCTAssertEqual(pack.models.last(where: { !$0.name.hasPrefix(Map3DTrainLights.prefix) })?.name,Map3DLowFloorBus.routeModel().name)
        // Decision 432: the operating key now runs these units (Map3DEMU800IntegrationTests).
        XCTAssertEqual(Map3DTrainSet.byKey["emu800"]?.ownLengths,true)
        XCTAssertEqual(Map3DTrainSet.byKey["emu800"]?.far,"emu800Far")
        XCTAssertFalse(TrainPack.sets.contains("emu800"))
    }

    /// Decision 2337: the cab's glass is a paint of its own, on the ED alone,
    /// near and far, from ``Map3DEMU800/cabGlassFrom`` on; the saloon's is
    /// behind it. At night the saloon's windows are lit and the cab's are not.
    func testTheCabGlassIsItsOwnAndDarkAtNight() throws {
        XCTAssertEqual(Map3DEMU800.meshPalette.count, 11)
        XCTAssertEqual(Map3DEMU800.meshPalette[Map3DEMU800.glassIndex], Map3DTrainStyle.glass)
        XCTAssertEqual(Map3DEMU800.meshPalette[Map3DEMU800.cabGlassIndex], Map3DTrainStyle.glass)
        let pack = Map3DModelPack.standard, from = Map3DEMU800.cabGlassFrom
        for name in ["set-emu800-head", "set-emu800-tail", "set-emu800Far-head", "set-emu800Far-tail"] {
            XCTAssertEqual(Map3DTrainLights.cabReach(for: name), Map3DEMU800.cabReach, name)
            let nose: Float = name.hasSuffix("head") ? 1 : -1
            let index = try XCTUnwrap(pack.index(of: name), name), car = pack.models[index]
            var cab = 0, saloon = 0
            for first in stride(from: 0, to: car.vertices.count, by: 3) where car.vertices[first].layer == Map3DVertex.trainGlass {
                let xs = car.vertices[first ..< first + 3].map { $0.x * nose }
                XCTAssertTrue(xs.allSatisfy { $0 > from } || xs.allSatisfy { $0 < from }, name)
                if xs[0] > from { cab += 1 } else { saloon += 1 }
            }
            XCTAssertGreaterThan(cab, 0, name)
            XCTAssertGreaterThan(saloon, 0, name)
            let panes = pack.models[try XCTUnwrap(pack.lights[index]?.windows, name)]
            XCTAssertEqual(panes.triangleCount, saloon, name)
            XCTAssertTrue(panes.vertices.allSatisfy { $0.x * nose < from }, name)
        }
    }

    /// Decision 2337: three doorways a side on every car, two leaves each,
    /// which come out and slide apart, and stand clear of the dark plate
    /// behind them while they are shut.
    func testEveryCarOpensThreeDoubleDoorsASide() throws {
        let pack = Map3DModelPack.standard
        for role in ["head", "car", "panto", "centre", "centreBack", "pantoBack", "carBack", "tail"] {
            let name = "set-emu800-\(role)"
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name], name)
            XCTAssertEqual(doors.filter { $0.side > 0 }.count, 3, name)
            XCTAssertEqual(doors.filter { $0.side < 0 }.count, 3, name)
            let rig = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name)
            XCTAssertEqual(rig.leaves.count, 12, name)
            XCTAssertFalse(rig.slidesInside, name)
            for leaf in rig.leaves {
                XCTAssertEqual(abs(leaf.travel), 0.42 * 1.36, accuracy: 0.0001, name)
                let inner = try XCTUnwrap(rig.mesh.vertices[leaf.vertices].map { abs($0.y) }.min(), name)
                let plate = try XCTUnwrap(rig.backings[leaf.side].flatMap { rig.mesh.vertices[$0].map { abs($0.y) }.max() }, name)
                XCTAssertGreaterThan(inner, plate + 0.01, name)
            }
        }
    }

    /// The place for the train's name is over the display in the middle of
    /// the forehead: no lamp is under it.
    func testTheHeadSignLeavesTheUpperLampsFree() {
        for far in [false, true] {
            let car = Map3DEMU800.model(.ed, far: far), middle = car.maximum.z - 0.75
            let lamps = car.vertices.filter { $0.color == Map3DTrainStyle.headlamp && $0.z > 3 }
            XCTAssertFalse(lamps.isEmpty)
            XCTAssertTrue(lamps.allSatisfy { abs($0.y) > 0.55 || abs($0.z - middle) > 0.11 })
        }
    }
}
