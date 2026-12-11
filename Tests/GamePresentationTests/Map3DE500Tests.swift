import XCTest
@testable import GamePresentation

final class Map3DE500Tests: XCTestCase {
    func testActualE500DispatchAndFarKeepDedicatedGeometry() throws {
        for key in ["E500CK", "STAR"] {
            let near=try XCTUnwrap(Map3DTrainSet.named(key)), far=try XCTUnwrap(Map3DTrainSet.named(key+"Far"))
            XCTAssertEqual(near.far,key+"Far")
            XCTAssertTrue(near.ownLengths)
            XCTAssertEqual(near.build().head.vertices,Map3DE500.model().vertices)
            XCTAssertEqual(far.build().head.vertices,Map3DE500.model(far:true).vertices)
            XCTAssertEqual(Map3DTrainSet.reach(of:key),500)
            do {
                // Decision 430: the Chu-Kuang coach has a light model of its
                // own; decision 953: the Formosa Star's too.
                XCTAssertNotEqual(near.build().middle?.vertices,far.build().middle?.vertices)
                XCTAssertLessThan(try XCTUnwrap(far.build().middle).triangleCount,try XCTUnwrap(near.build().middle).triangleCount)
            }
        }
    }
    func testPackActuallySelectsNearFarAndExistingBoxFallback() throws {
        let pack=Map3DModelPack.unbaked
        for key in ["E500CK", "STAR"] {
            let near=try XCTUnwrap(pack.index(of:"set-"+key+"-head"))
            let far=try XCTUnwrap(pack.index(of:"set-"+key+"Far-head"))
            XCTAssertEqual(pack.model(near,forType:key,count:7,at:499),near)
            XCTAssertEqual(pack.model(near,forType:key,count:7,at:500),far)
            XCTAssertNil(pack.model(near,forType:key,count:7,at:900))
            let layout=try XCTUnwrap(pack.layout(forType:key,count:7))
            XCTAssertEqual(layout.count,7)
            XCTAssertEqual(layout[0].length,20.77,accuracy:0.0001)
            XCTAssertEqual(pack.models[near].vertices,Map3DE500.model().vertices)
        }
    }
    /// Decision 1137: the studio's locomotive (assets-2 #1007), the real
    /// E500's width and length, its pantograph raised.
    func testTheStudiosLocomotiveNearAndFar() {
        // Decision 1302: its third round (#1355).
        XCTAssertEqual(Map3DE500.model().triangleCount, 5_344)
        XCTAssertEqual(Map3DE500.model(far: true).triangleCount, 2_572)
        for far in [false, true] {
            let m = Map3DE500.model(far: far)
            XCTAssertEqual(m.minimum.z, 0, accuracy: 0.00001, "its wheels on the rail")
            XCTAssertEqual(m.length, 20.77, accuracy: 0.0001)
            XCTAssertEqual(m.maximum.y - m.minimum.y, 2.759, accuracy: 0.001)
            XCTAssertTrue(m.maximum.z > 5.2 && m.maximum.z < 5.5) // raised collector; not stowed height
            XCTAssertTrue(m.vertices.contains { $0.layer == Map3DVertex.trainGlass }, "its windscreens marked glass")
            XCTAssertTrue(m.vertices.contains { $0.color == Map3DPalette.e500Orange })
            XCTAssertTrue(m.vertices.contains { $0.color == Map3DPalette.e500Roof })
            for v in m.vertices {
                XCTAssertTrue(v.x.isFinite && v.y.isFinite && v.z.isFinite)
                XCTAssertEqual(v.nx*v.nx+v.ny*v.ny+v.nz*v.nz,1,accuracy:0.0001)
            }
        }
    }

    /// Only the white headlamps at the front (+X) are lit, as the recipe's were.
    func testOnlyTheFrontHeadlampsAreLit() {
        for far in [false, true] {
            let lit = Map3DE500.model(far: far).vertices.filter(\.glows)
            XCTAssertFalse(lit.isEmpty)
            XCTAssertTrue(lit.allSatisfy { $0.x > 9 && $0.color == Map3DPalette.tunnelLamp })
        }
    }
}
