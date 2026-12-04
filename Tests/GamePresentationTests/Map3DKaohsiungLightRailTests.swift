import Foundation
@testable import GamePresentation
import XCTest

/// Decision 496: #1506's drawn Citadis 305 modules (decision 1132: the CAF
/// Urbos 3 is the studio's, ``Map3DKaohsiungLRTTests``).
final class Map3DKaohsiungLightRailTests: XCTestCase {
    func testFiveUnequalModulesAndOnlyThreeBogieModules() {
        for far in [false,true] {
            for unit in Map3DKaohsiungCitadis.Unit.allCases {
                let m=Map3DKaohsiungCitadis.model(unit,far:far)
                XCTAssertEqual(m.minimum.z, [.sc1,.sc2].contains(unit) ? 0.20:0,accuracy:0.001,m.name)
            }
        }
        XCTAssertNotEqual(Map3DKaohsiungCitadis.length(.m1),Map3DKaohsiungCitadis.length(.np))
        XCTAssertEqual(2*Map3DKaohsiungCitadis.length(.m1)+2*Map3DKaohsiungCitadis.length(.sc1)+Map3DKaohsiungCitadis.length(.np)+4*Map3DKaohsiungCitadis.joint,33.4,accuracy:0.00001)
    }

    func testItsNearAndFarUnitsAreLegal() {
        let pairs = Map3DKaohsiungCitadis.Unit.allCases.map { (Map3DKaohsiungCitadis.model($0),Map3DKaohsiungCitadis.model($0,far:true)) }
        for (near,far) in pairs {
            XCTAssertLessThanOrEqual(near.triangleCount,Map3DModelPack.Model.maximumTriangles,near.name)
            XCTAssertLessThan(far.triangleCount*2,near.triangleCount,near.name)
            XCTAssertEqual(near.minimum.x,far.minimum.x,accuracy:0.025,near.name)
            XCTAssertEqual(near.maximum.x,far.maximum.x,accuracy:0.025,near.name)
            XCTAssertEqual(near.minimum.z,far.minimum.z,accuracy:0.001,near.name)
            XCTAssertEqual(near.maximum.z,far.maximum.z,accuracy:0.025,near.name)
            for m in [near,far] {
                XCTAssertTrue(m.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && abs(Map3DPoint($0.nx,$0.ny,$0.nz).length-1)<0.001 },m.name)
            }
        }
    }

    func testRoofEquipmentBelongsToDifferentModuleRoles() {
        // Actual output above the roof, not a recipe constant: the taller
        // Citadis Ecopack covers are on suspended SCs, and the central
        // module carries the compact E-collect.
        let citCab=Map3DKaohsiungCitadis.model(.m1),citSC=Map3DKaohsiungCitadis.model(.sc1)
        XCTAssertGreaterThan(citSC.maximum.z,citCab.maximum.z+0.10)
        let central=Map3DKaohsiungCitadis.model(.np)
        XCTAssertTrue(central.vertices.contains { $0.x>0.9 && $0.z>3.45 },"separate compact E-collect missing")
    }
}
