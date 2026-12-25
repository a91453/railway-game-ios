import XCTest
@testable import GamePresentation

/// Decision 1131: the R100 is the local studio's, one mesh in two liveries.
final class Map3DR100Tests: XCTestCase {
    func testTwoDatedLiveriesHaveCompleteLegalNearAndFarLocomotives() {
        for livery in Map3DR100.Livery.allCases {
            let near=Map3DR100.model(livery:livery),far=Map3DR100.model(livery:livery,far:true)
            XCTAssertEqual(near.name,livery.identifier)
            XCTAssertEqual(far.name,livery.identifier+"-far")
            XCTAssertEqual(near.triangleCount,5_492) // decision 1302: revision-2
            XCTAssertEqual(far.triangleCount,2_324)
            for m in [near,far] {
                XCTAssertEqual(m.minimum.x,-Map3DR100.length/2,accuracy:0.001)
                XCTAssertEqual(m.maximum.x,Map3DR100.length/2,accuracy:0.001)
                XCTAssertEqual(m.minimum.z,0,accuracy:0.001)
                XCTAssertEqual(m.maximum.z,Map3DR100.height,accuracy:0.001)
                XCTAssertEqual(m.maximum.y,Map3DR100.width/2,accuracy:0.001)
                XCTAssertEqual(m.minimum.y,-Map3DR100.width/2,accuracy:0.001)
                XCTAssertTrue(m.vertices.allSatisfy { [$0.x,$0.y,$0.z,$0.nx,$0.ny,$0.nz].allSatisfy(\.isFinite) })
            }
            XCTAssertLessThan(far.triangleCount*2,near.triangleCount)
        }
    }
    func testEveryA1AA1AWheelTouchesRailAndShortCabEndIsDistinct() {
        for far in [false,true] {
            let m=Map3DR100.model(far:far)
            for centre in Map3DR100.bogieCentres {
                for offset in Map3DR100.axleOffsets {
                    for side:Float in [-1,1] {
                        XCTAssertTrue(m.vertices.contains { abs($0.x-centre-offset)<0.001 && abs($0.z)<0.001 && side*$0.y>0.46 && side*$0.y<0.6 })
                    }
                }
            }
            // The cab's windows at the short (+X) end only.
            let glass=m.vertices.filter { $0.layer==Map3DVertex.trainGlass }
            XCTAssertTrue(glass.contains { $0.x>4.4 && $0.x<6.4 && $0.z>3 })
            XCTAssertFalse(glass.contains { $0.x < 4.4 })
        }
    }
    func testPaintChangesWithoutChangingUnderlyingWheelAndCabGeometry() {
        for far in [false,true] {
            let a=Map3DR100.model(livery:.orange,far:far),b=Map3DR100.model(livery:.breezyBlue,far:far)
            XCTAssertEqual(a.vertices.map(\.position),b.vertices.map(\.position))
            XCTAssertNotEqual(a.vertices.map(\.color),b.vertices.map(\.color))
        }
    }
    func testTheNavyRestorationHasItsOwnRoofColourAndBody() {
        XCTAssertNotEqual(Map3DR100.Livery.orange.roof,Map3DR100.Livery.breezyBlue.roof)
        for livery in Map3DR100.Livery.allCases {
            for far in [false,true] {
                let m=Map3DR100.model(livery:livery,far:far)
                XCTAssertTrue(m.vertices.contains { $0.color==livery.roof && $0.z>3.4 })
                XCTAssertTrue(m.vertices.contains { $0.color==livery.body })
                let other=livery == .orange ? Map3DR100.Livery.breezyBlue : .orange
                XCTAssertFalse(m.vertices.contains { $0.color==other.body || $0.color==other.roof })
            }
        }
    }
}
