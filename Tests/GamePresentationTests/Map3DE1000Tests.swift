import XCTest
@testable import GamePresentation

/// Decision 1131: the E1000 power car is the local studio's.
final class Map3DE1000Tests: XCTestCase {
    func testOfficialCouplerLengthRailDatumAndNativeNormals() {
        for far in [false,true] {
            let m=Map3DE1000.model(far:far)
            XCTAssertEqual(m.name, far ? "e1000-far" : "e1000")
            XCTAssertEqual(m.maximum.x-m.minimum.x,2*Map3DE1000.couplingHalfLength,accuracy:0.002)
            XCTAssertEqual(m.minimum.z,0,accuracy:0.00001)
            XCTAssertEqual(m.triangleCount,far ? 2_586:5_474) // decision 1302: revision-2
            for v in m.vertices {
                XCTAssertTrue(v.x.isFinite && v.y.isFinite && v.z.isFinite)
                XCTAssertEqual(v.nx*v.nx+v.ny*v.ny+v.nz*v.nz,1,accuracy:0.001)
            }
        }
        XCTAssertLessThan(Map3DE1000.model(far:true).triangleCount*2,Map3DE1000.model().triangleCount)
    }
    func testOneStreamlinedCabAndASeparateRearPassage() {
        for far in [false,true] {
            let m=Map3DE1000.model(far:far)
            let glass=m.vertices.filter{$0.layer==Map3DVertex.trainGlass}
            XCTAssertFalse(glass.filter{$0.x>6 && $0.z>2.6}.isEmpty, "the cab's windscreen")
            XCTAssertFalse(glass.filter{$0.x < -8.25}.isEmpty, "the rear gangway door's window")
            // The raised pantograph is over the rear; the nose is low.
            XCTAssertGreaterThan(m.vertices.filter{$0.x < -8.4 && $0.z>3}.count,0)
            XCTAssertEqual(m.vertices.filter{$0.x > 8.4 && $0.z>3}.count,0)
            XCTAssertGreaterThan(m.maximum.z,5.2, "the pantograph raised")
        }
    }
    func testTheWheelsTouchTheRailAndTheLampsAreAtTheCab() throws {
        for far in [false,true] {
            let m=Map3DE1000.model(far:far)
            for x:Float in [-6.15,-3.65,3.65,6.15] {
                XCTAssertTrue(m.vertices.contains{abs($0.x-x)<0.001 && abs($0.z)<0.001}, "a wheel at \(x)")
            }
            let lamps=m.vertices.filter{$0.color==Map3DPalette.tunnelLamp || $0.color==Map3DPalette.lantern}
            XCTAssertFalse(lamps.isEmpty)
            XCTAssertTrue(lamps.allSatisfy{$0.x>6})
            XCTAssertTrue(m.vertices.contains{$0.color==Map3DPalette.pushPullOrange})
            XCTAssertTrue(m.vertices.contains{$0.color==Map3DPalette.pushPullRed})
        }
    }
    func testNearFarKeepMainSilhouetteBoundsAndBodyIsNotAnE500Clone() {
        let a=Map3DE1000.model(),b=Map3DE1000.model(far:true)
        XCTAssertEqual(a.minimum.x,b.minimum.x,accuracy:0.001)
        XCTAssertEqual(a.maximum.x,b.maximum.x,accuracy:0.001)
        XCTAssertEqual(a.maximum.z,b.maximum.z,accuracy:0.001)
        XCTAssertNotEqual(a.vertices.count,Map3DE500.model().vertices.count)
        XCTAssertLessThan(a.length,Map3DE500.model().length)
    }
}
