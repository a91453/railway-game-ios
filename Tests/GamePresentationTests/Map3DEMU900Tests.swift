import XCTest
@testable import GamePresentation

final class Map3DEMU900Tests: XCTestCase {
    func testPublishedTenCarPitchAndAsymmetricEquipmentOrder() {
        let ps=Map3DEMU900.placements
        XCTAssertEqual(ps.count,10)
        XCTAssertEqual(ps.filter { $0.role == .epCompressor || $0.role == .epAccessible }.count,3)
        XCTAssertEqual(ps[5].role,.epAccessible)
        XCTAssertEqual(ps[4].role,.emCrew)
        XCTAssertEqual(ps.first!.x-ps.last!.x+21.58,205.56,accuracy:0.001)
        XCTAssertFalse(ps[2].reversed)
        XCTAssertTrue(ps[5].reversed)
        XCTAssertTrue(ps[7].reversed)
        for i in 1..<ps.count {
            let a:Float=ps[i-1].role == .ed ? 21.58:20.30
            let b:Float=ps[i].role == .ed ? 21.58:20.30
            XCTAssertEqual(ps[i-1].x-ps[i].x,(a+b)/2,accuracy:0.0001)
        }
    }
    func testEveryDeliveredRoleHasLegalNearFarAndExactReverse() {
        for role in Map3DEMU900.Role.allCases {for (far,light) in [(false,false),(true,false),(false,true)] {
            let m=Map3DEMU900.model(role,far:far,light:light),r=Map3DEMU900.model(role,reversed:true,far:far,light:light)
            XCTAssertLessThanOrEqual(m.triangleCount,Map3DModelPack.Model.maximumTriangles)
            XCTAssertGreaterThan(m.triangleCount,100)
            // Decision 1106: a light car under half its near car (decision 420's rule).
            if light {XCTAssertLessThan(m.triangleCount*2,Map3DEMU900.model(role).triangleCount)}
            if !far && !light {XCTAssertLessThanOrEqual(m.triangleCount,role == .ed ? 11506:5400)}
            XCTAssertEqual(role.hasPantograph,role == .epCompressor || role == .epAccessible)
            // Every car stands on the rail's top.
            XCTAssertEqual(m.minimum.z,0,accuracy:0.00001)
            XCTAssertEqual(m.vertices.count,r.vertices.count)
            for (a,b) in zip(m.vertices,r.vertices) {
                XCTAssertEqual(a.x,-b.x);XCTAssertEqual(a.y,-b.y);XCTAssertEqual(a.z,b.z)
                XCTAssertEqual(a.nx,-b.nx);XCTAssertEqual(a.ny,-b.ny);XCTAssertEqual(a.nz,b.nz)
                XCTAssertEqual(a.color,b.color);XCTAssertEqual(a.layer,b.layer)
            }
            XCTAssertFalse(m.vertices.contains {$0.color == Map3DColor.rgb(0xFFC86B)})
        }}
    }
    func testFormationUsesTheFinalUnitsWithoutScaleOrSecondRotation() {
        for (far,light) in [(false,false),(true,false),(false,true)] {
            let full=Map3DEMU900.formation(far:far,light:light)
            XCTAssertEqual(full.triangleCount,Map3DEMU900.placements.reduce(0){$0+Map3DEMU900.model($1.role,far:far,light:light).triangleCount})
            var cursor=0
            for p in Map3DEMU900.placements {
                let unit=Map3DEMU900.model(p.role,reversed:p.reversed,far:far,light:light)
                for v in unit.vertices {
                    let actual=full.vertices[cursor];cursor+=1
                    XCTAssertEqual(actual.x,v.x+p.x,accuracy:0.0001)
                    XCTAssertEqual(actual.y,v.y,accuracy:0.00001)
                    XCTAssertEqual(actual.z,v.z,accuracy:0.00001)
                    XCTAssertEqual(actual.color,v.color)
                }
            }
        }
    }

    /// Decision 2319: the cab's glass is a paint of its own, on the ED alone,
    /// near and far, from ``Map3DEMU900/cabGlassFrom`` on; the saloon's is
    /// behind it. At night the saloon's windows are lit and the cab's are not.
    func testTheCabGlassIsItsOwnAndDarkAtNight() throws {
        XCTAssertEqual(Map3DEMU900.meshPalette.count, 11)
        XCTAssertEqual(Map3DEMU900.meshPalette[Map3DEMU900.glassIndex], Map3DEMU900.glass)
        XCTAssertEqual(Map3DEMU900.meshPalette[Map3DEMU900.cabGlassIndex], Map3DEMU900.glass)
        let pack = Map3DModelPack.standard, from = Map3DEMU900.cabGlassFrom
        for name in ["set-emu900-head", "set-emu900-tail", "set-emu900Far-head", "set-emu900Far-tail"] {
            XCTAssertEqual(Map3DTrainLights.cabReach(for: name), Map3DEMU900.cabReach, name)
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

    /// Decision 2319: three doorways a side on every car, two leaves each,
    /// which come out and slide apart, and stand clear of the dark plate
    /// behind them while they are shut.
    func testEveryCarOpensThreeDoublePlugDoorsASide() throws {
        let pack = Map3DModelPack.standard
        for role in ["head", "car", "panto", "centre", "fourth", "fourthBack", "centreBack", "pantoBack", "carBack", "tail"] {
            let name = "set-emu900-\(role)"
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

    /// Full-vertex pins protect the delivered near/far/light payload during later integration.
    func testDeliveredNearFarAndLightPayloadPins() {
        let expected: [String: String] = [
            "emu900-ed": "fe46cf0d9b8dd02d",
            "emu900-ed-light": "8123f487f0e985f7",
            "emu900-emToilet": "96136c71b4fea800",
            "emu900-emToilet-light": "4fd9968c27624a2e",
            "emu900-emSIV": "96136c71b4fea800",
            "emu900-emSIV-light": "4fd9968c27624a2e",
            "emu900-emCrew": "96136c71b4fea800",
            "emu900-emCrew-light": "4fd9968c27624a2e",
            "emu900-epCompressor": "4665f83ca3d8880a",
            "emu900-epCompressor-light": "b662f51e28a9bec",
            "emu900-epAccessible": "4665f83ca3d8880a",
            "emu900-epAccessible-light": "b662f51e28a9bec",
            "emu900-ed-far": "8123f487f0e985f7",
            "emu900-emToilet-far": "4fd9968c27624a2e",
            "emu900-emSIV-far": "4fd9968c27624a2e",
            "emu900-emCrew-far": "4fd9968c27624a2e",
            "emu900-epCompressor-far": "b662f51e28a9bec",
            "emu900-epAccessible-far": "b662f51e28a9bec",
        ]
        for (far, light) in [(false,false),(true,false),(false,true)] {
            for role in Map3DEMU900.Role.allCases {
                let model=Map3DEMU900.model(role,far:far,light:light)
                var pin: UInt64 = 0xcbf29ce484222325
                for v in model.vertices {
                    for bits in [v.x.bitPattern,v.y.bitPattern,v.z.bitPattern,v.nx.bitPattern,v.ny.bitPattern,v.nz.bitPattern,v.color,v.u.bitPattern,v.v.bitPattern,v.layer.bitPattern] {
                        for shift:UInt32 in [0,8,16,24] {pin=(pin ^ UInt64((bits>>shift)&255)) &* 0x100000001b3}
                    }
                }
                XCTAssertEqual(String(pin,radix:16),expected[model.name],model.name)
            }
        }
    }
}
