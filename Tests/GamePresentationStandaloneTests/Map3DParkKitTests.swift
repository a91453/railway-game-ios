import Foundation
@testable import GamePresentation
import XCTest

final class Map3DParkKitTests: XCTestCase {
    func testCatalogHasThreeCategoriesOfTwelveDistinctModels() {
        let parts=Map3DParkKit.Part.allCases
        XCTAssertEqual(parts.count,36);XCTAssertEqual(Set(parts.map(\.id)).count,36)
        for c in Map3DParkKit.Category.allCases { XCTAssertEqual(parts.filter { $0.category==c }.count,12) }
        let models=parts.map(Map3DParkKit.model(for:))
        for i in models.indices { for j in 0..<i { XCTAssertNotEqual(models[i].vertices,models[j].vertices,parts[i].id) } }
    }
    func testPartsAndAssembliesAreFiniteOpaqueWithUndersidesWithinBudget() {
        let models=Map3DParkKit.Part.allCases.map(Map3DParkKit.model(for:))+Map3DParkKit.Example.allCases.map(Map3DParkKit.model(for:))
        for m in models {
            XCTAssertGreaterThan(m.triangleCount,0,m.name);XCTAssertLessThanOrEqual(m.triangleCount,15000,m.name)
            XCTAssertTrue(m.vertices.contains { $0.nz < -0.5 },m.name)
            for v in m.vertices {
                XCTAssertTrue([v.x,v.y,v.z,v.nx,v.ny,v.nz].allSatisfy(\.isFinite),m.name)
                XCTAssertEqual(v.color>>24,255,m.name)
                XCTAssertEqual(v.nx*v.nx+v.ny*v.ny+v.nz*v.nz,1,accuracy:0.0001,m.name)
            }
        }
    }
    func testGroundPlanesAndConnectorNormals() {
        for p in Map3DParkKit.Part.allCases {
            let m=Map3DParkKit.model(for:p)
            XCTAssertEqual(m.minimum.z,0,accuracy:0.001,p.id+" floats or sinks")
            for c in p.connectors { XCTAssertEqual(c.normal.dot(c.normal),1,accuracy:0.0001) }
        }
    }
    func testBridgeDeckEndsMeetConnectorHeightAndCentreIsArched() throws {
        let p=Map3DParkKit.Part.archedFootbridge,m=Map3DParkKit.model(for:p)
        for c in p.connectors where c.name != "mount" {
            XCTAssertTrue(m.vertices.contains { abs($0.x-c.position.x)<0.0001 && abs($0.z-c.position.z)<0.0001 && $0.color==StationKitBuilder.parkWood })
        }
        XCTAssertTrue(m.vertices.contains { abs($0.x)<0.0001 && abs($0.z-0.87)<0.0001 && $0.color==StationKitBuilder.parkWood })
        let a=try XCTUnwrap(p.connectors.first { $0.name=="start" }),b=try XCTUnwrap(p.connectors.first { $0.name=="end" })
        XCTAssertEqual(b.position.x-a.position.x,5,accuracy:0.0001)
    }
    func testSuspensionMeetsSeatsDeckAndCrossbar() throws {
        let m=Map3DParkKit.model(for:.swingSet),ropes=m.vertices.filter { $0.color==StationKitBuilder.steel },seats=m.vertices.filter { $0.color==StationKitBuilder.parkWood },bar=m.vertices.filter { $0.color==StationKitBuilder.parkRed }
        let bottom=try XCTUnwrap(ropes.map(\.z).min()),top=try XCTUnwrap(ropes.map(\.z).max()),seat=try XCTUnwrap(seats.map(\.z).max())
        XCTAssertEqual(bottom,seat,accuracy:0.0001)
        XCTAssertGreaterThan(top,try XCTUnwrap(bar.map(\.z).min()))
        XCTAssertLessThan(top,try XCTUnwrap(bar.map(\.z).max()))
        let bridge=Map3DParkKit.model(for:.ropeBridge)
        let lower=bridge.vertices.filter { $0.color==StationKitBuilder.steel && $0.z<1 }
        XCTAssertGreaterThan(lower.count,0)
        XCTAssertTrue(lower.allSatisfy { abs($0.y)<=0.565 },"Lower suspension must reach the 1.1 m-wide deck edge")
        XCTAssertEqual(ropes.filter { abs($0.z-bottom)<0.0001 }.map(\.y).min()!,-1.098,accuracy:0.02)
    }
    func testOnDemandPackAndRebuildAreDeterministic() {
        let a=Map3DParkKit.model(for:.gazebo);_=Map3DParkKit.model(for:.slide)
        XCTAssertEqual(a.vertices,Map3DParkKit.model(for:.gazebo).vertices)
        let pack=Map3DModelPack(parkKit:[.gazebo,.slide]);XCTAssertEqual(pack.models.count,2);XCTAssertEqual(pack.index(of:"park-slide"),1)
    }
    /// Decision 1171: the pavilion and the slide are the studio's
    /// (park-redesign-2026-12, revision-2), as their README measures them,
    /// in the palette's colours, nothing glowing; the bench and the tree
    /// too.
    func testThePavilionSlideBenchAndTreeAreTheStudios() throws {
        let pavilion=Map3DParkKit.model(for:.gazebo),slide=Map3DParkKit.model(for:.slide)
        let bench=try XCTUnwrap(Map3DParkRedesign.bench),tree=try XCTUnwrap(Map3DParkRedesign.tree)
        XCTAssertEqual(pavilion.name,"park-gazebo");XCTAssertEqual(slide.name,"park-slide")
        let expected: [(Map3DModelPack.Model,Int,Float,Float,Float)]=[(pavilion,1988,4.8,4.8,4.6),(slide,496,2.8,1.1,1.9),(bench,132,1.8,0.7,0.85),(tree,144,3.6,3.6,5.2)]
        for (m,triangles,length,width,height) in expected {
            XCTAssertEqual(m.triangleCount,triangles,m.name)
            XCTAssertEqual(m.maximum.x-m.minimum.x,length,accuracy:0.011,m.name)
            XCTAssertEqual(m.maximum.y-m.minimum.y,width,accuracy:0.011,m.name)
            XCTAssertEqual(m.minimum.z,0,accuracy:0.001,m.name);XCTAssertEqual(m.maximum.z,height,accuracy:0.011,m.name)
            XCTAssertEqual(m.minimum.x+m.maximum.x,0,accuracy:0.011,m.name);XCTAssertEqual(m.minimum.y+m.maximum.y,0,accuracy:0.011,m.name)
            XCTAssertTrue(m.vertices.allSatisfy { $0.layer==Map3DVertex.plain && Map3DParkRedesign.meshPalette.contains($0.color) },m.name)
        }
        // The slide's top at its back, its foot at +x; the bench's back at +y.
        XCTAssertLessThan(try XCTUnwrap(slide.vertices.filter { $0.z>1.8 }.map(\.x).max()),0)
        XCTAssertGreaterThan(try XCTUnwrap(bench.vertices.filter { $0.z>0.6 }.map(\.y).min()),0)
        // The tree in the groves' greens over its trunk.
        XCTAssertEqual(Set(tree.vertices.map(\.color)),Set(Map3DLandmarkGroves.palette.prefix(5)))
    }
    /// Decision 1171: every scene has the studio's trees and benches, all
    /// on its slab and inside it.
    func testEveryScenesTreesAndBenchesStandOnItsSlab() throws {
        let sizes: [Map3DParkKit.Example:(Float,Float)]=[.playground:(22,22),.sportsGround:(38,34),.gardenWalk:(24,24),.pocketPark:(18,20)]
        for example in Map3DParkKit.Example.allCases {
            let m=Map3DParkKit.model(for:example),size=try XCTUnwrap(sizes[example])
            let trunks=m.vertices.filter { $0.color==Map3DPalette.trunk },frames=m.vertices.filter { $0.color==Map3DPalette.timberSiding }
            XCTAssertGreaterThanOrEqual(trunks.count,3*3*8,example.id);XCTAssertGreaterThanOrEqual(frames.count,2*3*8,example.id)
            XCTAssertEqual(try XCTUnwrap(trunks.map(\.z).min()),0.12,accuracy:0.001,example.id)
            XCTAssertEqual(try XCTUnwrap(frames.map(\.z).min()),0.12,accuracy:0.001,example.id)
            XCTAssertEqual(m.minimum.x,-size.0/2,accuracy:0.001,example.id);XCTAssertEqual(m.maximum.x,size.0/2,accuracy:0.001,example.id)
            XCTAssertEqual(m.minimum.y,-size.1/2,accuracy:0.001,example.id);XCTAssertEqual(m.maximum.y,size.1/2,accuracy:0.001,example.id)
        }
    }
}
