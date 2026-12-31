import Foundation
@testable import GamePresentation
import XCTest

final class Map3DCoastalKitTests: XCTestCase {
    func testCatalogIs24DistinctAssetsAndFourAssemblies() {
        let parts=Map3DCoastalKit.Part.allCases
        XCTAssertEqual(parts.count,24);XCTAssertEqual(Set(parts.map(\.id)).count,24)
        XCTAssertEqual(Map3DCoastalKit.Example.allCases.count,4)
        for c in Map3DCoastalKit.Category.allCases { XCTAssertEqual(parts.filter { $0.category==c }.count,8) }
        let models=parts.map(Map3DCoastalKit.model(for:))
        for i in models.indices { for j in 0..<i { XCTAssertNotEqual(models[i].vertices,models[j].vertices) } }
    }
    func testEveryMeshIsFiniteOpaqueNondegenerateAndWithinLoaderBudget() {
        let models=Map3DCoastalKit.Part.allCases.map(Map3DCoastalKit.model(for:))+Map3DCoastalKit.Example.allCases.map(Map3DCoastalKit.model(for:))
        for m in models {
            XCTAssertGreaterThan(m.triangleCount,0,m.name);XCTAssertLessThanOrEqual(m.triangleCount,Map3DModelPack.Model.maximumTriangles,m.name)
            XCTAssertTrue(m.vertices.contains { $0.nz < -0.5 },m.name+" missing underside")
            for v in m.vertices {
                XCTAssertTrue([v.x,v.y,v.z,v.nx,v.ny,v.nz].allSatisfy(\.isFinite),m.name)
                XCTAssertEqual(v.color>>24,255,m.name)
                XCTAssertEqual(v.nx*v.nx+v.ny*v.ny+v.nz*v.nz,1,accuracy:0.0001,m.name)
            }
            for i in stride(from:0,to:m.vertices.count,by:3) {
                let t=m.vertices[i..<i+3].map { Map3DPoint($0.x,$0.y,$0.z) }
                XCTAssertGreaterThan((t[1]-t[0]).cross(t[2]-t[0]).dot((t[1]-t[0]).cross(t[2]-t[0])),1e-15,m.name)
            }
        }
    }
    func testGroundFeetAndNativeConnectorAxes() {
        for p in Map3DCoastalKit.Part.allCases {
            let m=Map3DCoastalKit.model(for:p)
            XCTAssertEqual(m.minimum.z,0,accuracy:0.001,p.id+" floats or sinks")
            for c in p.connectors { XCTAssertEqual(c.normal.dot(c.normal),1,accuracy:0.0001) }
            XCTAssertEqual(p.connectors[0].normal,Map3DPoint(0,0,-1))
            if let c=p.connectors.first(where: { $0.name=="waterline" }) {
                XCTAssertGreaterThan(c.position.z,m.minimum.z);XCTAssertLessThan(c.position.z,m.maximum.z)
                XCTAssertEqual(c.normal,Map3DPoint(0,0,1))
            }
        }
    }
    func testShelterRoofSupports() {
        let shelter=Map3DCoastalKit.model(for:.coastShelter)
        for x: Float in [-1.9,1.9] { for y: Float in [-1.4,1.4] {
            XCTAssertLessThan(ray(Map3DPoint(x,y,2.61),Map3DPoint(0,0,1),shelter),0.15,"Post must meet roof beam")
        } }
    }
    /// Decision 1172: the auction shelter and the beacon tower are the
    /// studio's (coastal-redesign-2026-12, revision-2), as its README
    /// measures them, in the palette's colours, nothing glowing; the
    /// fishing boat, the clubhouse and the sailing dinghy too, and the
    /// far versions lighter, the same size.
    func testTheShelterTowerBoatsAndClubhouseAreTheStudios() throws {
        typealias Studio=Map3DCoastalRedesign
        let shelter=Map3DCoastalKit.model(for:.auctionShelter),tower=Map3DCoastalKit.model(for:.beaconTower)
        XCTAssertEqual(shelter.name,"coastal-auctionShelter");XCTAssertEqual(tower.name,"coastal-beaconTower")
        let boat=try XCTUnwrap(Studio.fishingBoat),club=try XCTUnwrap(Studio.clubhouse),sail=try XCTUnwrap(Studio.sailboat)
        let expected: [(Map3DModelPack.Model,String?,Int,Int,Float,Float,Float)]=[
            (shelter,Studio.shelterName,1432,680,5.8,8.0,4.6),(boat,Studio.fishingBoatName,690,302,6.5,2.5,2.8),
            (tower,Studio.towerName,1192,428,3.0,3.0,9.5),(club,Studio.clubhouseName,980,344,5.4,7.2,4.2),(sail,nil,386,0,5.2,2.0,4.8)]
        for (m,farName,triangles,farTriangles,length,width,height) in expected {
            var versions=[(m,triangles)]
            if let farName { versions.append((try XCTUnwrap(Studio.far[farName]),farTriangles)) }
            for (v,count) in versions {
                XCTAssertEqual(v.triangleCount,count,v.name)
                XCTAssertEqual(v.maximum.x-v.minimum.x,length,accuracy:0.011,v.name)
                XCTAssertEqual(v.maximum.y-v.minimum.y,width,accuracy:0.011,v.name)
                XCTAssertEqual(v.minimum.z,0,accuracy:0.001,v.name);XCTAssertEqual(v.maximum.z,height,accuracy:0.011,v.name)
                XCTAssertEqual(v.minimum.y+v.maximum.y,0,accuracy:0.011,v.name)
                XCTAssertTrue(v.vertices.allSatisfy { $0.layer==Map3DVertex.plain && Studio.meshPalette.contains($0.color) },v.name)
            }
        }
        XCTAssertEqual(Studio.far.count,4)
        // The fronts at +x: the shelter's signs, the bows; a boat's bottom
        // paint up to its waterline amidships.
        XCTAssertGreaterThan(try XCTUnwrap(shelter.vertices.filter { $0.color==Map3DPalette.hallWalls[4] }.map(\.x).min()),0)
        for (m,waterline,paint) in [(boat,Studio.fishingBoatWaterline,Map3DPalette.containers[0]),(sail,Studio.sailboatWaterline,Map3DPalette.kyushuNavy)] {
            let ahead=m.vertices.filter { $0.x>m.maximum.x-0.6 }.map { abs($0.y) }.max() ?? .infinity
            let astern=m.vertices.filter { $0.x<m.minimum.x+0.6 }.map { abs($0.y) }.max() ?? 0
            XCTAssertLessThan(ahead,astern,m.name+" bow at +x")
            let bottom=m.vertices.filter { $0.color==paint && abs($0.x)<0.8 && $0.z<waterline+0.3 }
            XCTAssertEqual(try XCTUnwrap(bottom.map(\.z).max()),waterline,accuracy:0.03,m.name)
        }
        // The tower's bands and lantern: navy and white up it, glazing at
        // the top only.
        let panes=tower.vertices.filter { $0.color==Map3DPalette.glazing }
        XCTAssertGreaterThan(try XCTUnwrap(panes.map(\.z).min()),6.8)
        XCTAssertTrue(tower.vertices.contains { $0.color==Map3DPalette.kyushuNavy && $0.z<2 })
    }
    /// Decision 1172: the fishing harbour's shelter, table, nets and
    /// bollards stand on its quay and inside it, its boats and floating
    /// pier in its water, each down by its waterline.
    func testTheFishingHarbourStandsOnItsQuayAndFloatsInItsWater() throws {
        let quay=Map3DCoastalKit.quayTop
        for p in Map3DCoastalKit.placements(for:.fishingHarbor) {
            let m=Map3DCoastalKit.model(for:p.part),turned=abs(sinf(p.angle))>0.5
            let half=(turned ? m.maximum.y-m.minimum.y : m.maximum.x-m.minimum.x)/2
            if let c=p.part.connectors.first(where: { $0.name=="waterline" }) {
                XCTAssertEqual(p.position.z+c.position.z,quay,accuracy:0.0001,p.part.id)
                XCTAssertGreaterThan(p.position.x-half,1,p.part.id+" in the water")
            } else {
                XCTAssertEqual(p.position.z,quay,accuracy:0.0001,p.part.id)
                XCTAssertLessThan(p.position.x+half,1.001,p.part.id+" on the quay")
            }
        }
        let boats=Map3DCoastalKit.extras(for:.fishingHarbor)
        XCTAssertEqual(boats.count,2)
        for b in boats { XCTAssertEqual(b.position.z+Map3DCoastalRedesign.fishingBoatWaterline,quay,accuracy:0.0001) }
        let scene=Map3DCoastalKit.model(for:.fishingHarbor)
        XCTAssertEqual(scene.minimum.x,-10,accuracy:0.001);XCTAssertEqual(scene.maximum.x,10,accuracy:0.001)
        XCTAssertEqual(scene.minimum.y,-10,accuracy:0.001);XCTAssertEqual(scene.maximum.y,10,accuracy:0.001)
        XCTAssertTrue(Map3DCoastalKit.Example.allCases.filter { $0 != .fishingHarbor }.allSatisfy { Map3DCoastalKit.extras(for:$0).isEmpty })
    }
    func testTentPorchRearEdgeMeetsTheActualEndWall() throws {
        // Decision 1667: `.ridgeTent` is now the studio's `coastal-camp-ridge-tent`
        // whose entrance door and gabled cream porch awning (`schoolWalls`) extend
        // forward along +x (`x ∈ [0.69, 2.00]`, `y ∈ [-1.19, 1.19]`) from the
        // front gable wall (`x = 0.66`) and pitched blue roof (`canopy`), with two
        // front steel poles (`x ≈ 1.81, y ≈ ±1.03`) meeting the awning underside.
        let m=Map3DCoastalKit.model(for:.ridgeTent)
        let awning=m.vertices.filter { $0.color==Map3DPalette.schoolWalls && $0.x>1.0 && $0.z>1.2 }
        let edge=try XCTUnwrap(awning.map { abs($0.y) }.max())
        XCTAssertGreaterThan(edge,1.0)
        for sign: Float in [-1,1] {
            XCTAssertLessThan(ray(Map3DPoint(0.75,sign*0.40,1.45),Map3DPoint(-1,0,0),m,only:[Map3DPalette.schoolWalls,Map3DPalette.canopy]),0.2,"Porch must attach to the backed tent end, not the air beside its sloping roof")
            XCTAssertLessThan(ray(Map3DPoint(1.81,sign*1.03,1.20),Map3DPoint(0,0,1),m,only:[Map3DPalette.schoolWalls]),0.2,"Front awning pole must meet the porch awning")
        }
    }
    func testHammockRopesMeetClothAndStand() {
        let m=Map3DCoastalKit.model(for:.hammockStand)
        for sign: Float in [-1,1] {
            for y: Float in [-0.42,0.42] {
                XCTAssertLessThan(ray(Map3DPoint(sign*1.3,y,1.055),Map3DPoint(0,0,-1),m,only:[Map3DPalette.gymGreen,Map3DPalette.tileWhite]),0.05,"Rope end must touch actual cloth")
            }
            XCTAssertLessThan(ray(Map3DPoint(sign*1.65,0,1.5),Map3DPoint(0,0,-1),m,only:[Map3DPalette.counters[1]]),0.10,"Hanger must meet A-frame")
        }
    }
    func testSkiffSeatBottomCornersStayInsideTheActualHull() {
        let m=Map3DCoastalKit.model(for:.rowingSkiff)
        let corners=m.vertices.filter { abs($0.z-0.43)<0.00001 }
        XCTAssertFalse(corners.isEmpty)
        for v in corners {
            XCTAssertLessThan(ray(Map3DPoint(v.x,v.y,v.z-0.0001),Map3DPoint(0,0,-1),m),0.5,"Seat corner pierces the hull underside")
        }
    }
    func testTablesAndPontoonMatchMountingSurfaces() throws {
        for (part,name) in [(Map3DCoastalKit.Part.campTable,"tabletop"),(.fishSortingTable,"worktop"),(.floatingPontoon,"deck")] {
            let c=try XCTUnwrap(part.connectors.first { $0.name==name }),m=Map3DCoastalKit.model(for:part)
            XCTAssertEqual(ray(c.position+Map3DPoint(0,0,0.01),Map3DPoint(0,0,-1),m),0.01,accuracy:0.0001,part.id)
        }
        let boat=Map3DCoastalKit.model(for:.rowingSkiff)
        XCTAssertLessThan(ray(Map3DPoint(0,0,0.3),Map3DPoint(0,0,-1),boat),0.20,"Hull has an actual inner floor")
        XCTAssertGreaterThan(ray(Map3DPoint(0,0,0.3),Map3DPoint(0,0,1),boat),0.2,"Cockpit stays hollow")
    }
    func testAssembliesReusePlacementsAndWaterlineHeights() throws {
        let p=Map3DCoastalKit.placements(for:.fishingHarbor)
        for a in p where a.part == .motorDinghy || a.part == .floatingPontoon {
            let c=try XCTUnwrap(a.part.connectors.first { $0.name=="waterline" })
            XCTAssertEqual(a.position.z+c.position.z,0.30,accuracy:0.0001)
        }
        let yard=Map3DCoastalKit.placements(for:.boatyard)
        let trailer=try XCTUnwrap(yard.first { $0.part == .boatTrailer }),skiff=try XCTUnwrap(yard.first { $0.part == .rowingSkiff })
        XCTAssertEqual(skiff.position.z-trailer.position.z,0.62,accuracy:0.0001)
        let table=try XCTUnwrap(yard.first { $0.part == .fishSortingTable }),box=try XCTUnwrap(yard.first { $0.part == .insulatedFishCrate })
        XCTAssertEqual(box.position.z-table.position.z,0.9,accuracy:0.0001)
    }
    func testOnDemandDeterminismAndNoStandardRegistration() {
        let a=Map3DCoastalKit.model(for:.motorDinghy)
        _=Map3DCoastalKit.model(for:.domeTent)
        XCTAssertEqual(a.vertices,Map3DCoastalKit.model(for:.motorDinghy).vertices)
        let pack=Map3DModelPack(coastalKit:[.motorDinghy,.campTable])
        XCTAssertEqual(pack.models.count,2);XCTAssertEqual(pack.index(of:"coastal-campTable"),1)
        XCTAssertNil(Map3DModelPack.standard.index(of:"coastal-motorDinghy"))
    }
    private func ray(_ origin: Map3DPoint,_ direction: Map3DPoint,_ model: Map3DModelPack.Model,excluding: UInt32? = nil,only: [UInt32]? = nil) -> Float {
        var result=Float.infinity
        for i in stride(from:0,to:model.vertices.count,by:3) {
            let t=Array(model.vertices[i..<i+3])
            if let excluding,t[0].color==excluding { continue }
            if let only,!only.contains(t[0].color) { continue }
            let p=t.map { Map3DPoint($0.x,$0.y,$0.z) },e=p[1]-p[0],f=p[2]-p[0],h=direction.cross(f),det=e.dot(h)
            if abs(det)<0.0000001 { continue }
            let s=origin-p[0],u=s.dot(h)/det,q=s.cross(e),v=direction.dot(q)/det,d=f.dot(q)/det
            if u >= -0.00001 && v >= -0.00001 && u+v<=1.00001 && d>0.00001 { result=min(result,d) }
        }
        return result
    }
}
