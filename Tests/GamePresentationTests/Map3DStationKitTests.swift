import Foundation
@testable import GamePresentation
import XCTest

final class Map3DStationKitTests: XCTestCase {
    private let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testEveryBundledStationHasExactlyOneRecipeAndItsRealSourcePoint() throws {
        let data=try Data(contentsOf:root.appendingPathComponent("RailwayGameApp/Resources/RealRailways/track_stations.geojson"))
        let json=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        let features=try XCTUnwrap(json["features"] as? [[String:Any]])
        var expected=Set<String>()
        for f in features {
            let p=try XCTUnwrap(f["properties"] as? [String:Any]),name=try XCTUnwrap(p["name"] as? String),system=try XCTUnwrap(p["sys"] as? String)
            expected.insert(system+"|"+name)
        }
        let stations=Map3DStationKit.stations
        XCTAssertEqual(Set(stations.map { $0.system+"|"+$0.name }),expected)
        XCTAssertEqual(Set(stations.map(\.id)).count,stations.count)
        XCTAssertEqual(stations.count,544)
        for s in stations {
            XCTAssertTrue((-90...90).contains(s.latitude) && (-180...180).contains(s.longitude))
            XCTAssertFalse(s.lines.isEmpty)
            XCTAssertEqual(s.planned,s.system=="sanying")
        }
    }
    func testNamedStationsKeepDistinctLandmarkProfiles() throws {
        let stations=Map3DStationKit.stations
        for (name,profile) in [("臺北",Map3DStationKit.Profile.taipei),("臺中",.taichung),("高雄",.kaohsiung)] {
            let s=try XCTUnwrap(stations.first { $0.system=="tra_sched" && $0.name==name })
            XCTAssertEqual(s.profile,profile);XCTAssertTrue(s.isLandmark)
        }
        let hero=stations.filter { $0.system=="tra_sched" && [.taipei,.taichung,.kaohsiung].contains($0.profile) }.map(Map3DStationKit.model(for:))
        XCTAssertEqual(Set(hero.map(\.triangleCount)).count,3,"different structures, rather than renamed copies")
        XCTAssertNil(Map3DStationKit.model(id:"missing-station"))
    }
    /// Decision 1337: the house of `name`, the studio's own building and
    /// the recipe's grounds round it, in native axes (x front, y along the
    /// platforms, z up); the building's platform side on x 7.
    private func classicHouse(_ name: String,_ profile: Map3DStationKit.Profile) throws -> (v: [Map3DVertex], model: Map3DModelPack.Model, triangles: Int) {
        let station=try XCTUnwrap(Map3DStationKit.stations.first { $0.system=="tra_sched" && $0.name==name })
        XCTAssertEqual(station.profile,profile);XCTAssertTrue(station.isLandmark)
        let own=try XCTUnwrap(Map3DStudioStation(classic:profile))
        XCTAssertEqual(own.rawValue,station.id)
        var builder=StationKitBuilder();builder.house(station)
        let model=try XCTUnwrap(own.model())
        return (Map3DModelPack.Model.flat(named:name,from:builder.mesh).vertices,model,builder.mesh.triangleCount)
    }
    /// Decision 1337: Zhuifen is the studio's timber hall (ridge 7.2 m, the
    /// round window only in the cross gable over the platform side), with
    /// the recipe's name boards in the front's high band and on the cross
    /// gable, its clipped trees towards the platforms and its hedges in
    /// brick planters on the forecourt.
    func testZhuifenIsTheStudiosHallWithItsBoardsTreesAndHedges() throws {
        let (v,model,triangles)=try classicHouse("追分",.coastTimber)
        XCTAssertGreaterThan(triangles,model.triangleCount)
        // The model's +y (towards the platforms) is −x here, its platform side (y 4.45) on x 7.
        func x(_ y: Float) -> Float { 7+4.45-y }
        XCTAssertEqual(try XCTUnwrap(v.map(\.z).max()),0.25+7.2,accuracy:0.03)
        XCTAssertEqual(try XCTUnwrap(v.filter { $0.color==Map3DPalette.heritageBrick }.map(\.x).min()),7,accuracy:0.02)
        let round=v.filter { $0.color==Map3DPalette.paneSky && $0.z>5.5 }
        XCTAssertFalse(round.isEmpty);XCTAssertTrue(round.allSatisfy { $0.x<x(3) },"the round window over the platform side only")
        let ink=v.filter { $0.color==Map3DPalette.canopy }
        XCTAssertTrue(ink.contains { $0.x>x(-4.6) && $0.z>3.5 },"the front's boards")
        XCTAssertTrue(ink.contains { $0.x<x(3.16) && $0.z>5.2 },"the gable's boards")
        XCTAssertTrue(v.contains { $0.color==Map3DPalette.crown && $0.x<7-1 },"trees towards the platforms")
        XCTAssertTrue(v.contains { $0.color==Map3DPalette.brick && $0.x>x(-7.06)+0.8 },"planters before the front")
    }
    /// Decision 1337: Bao'an is the studio's low hall (ridge 6.8 m), with
    /// the recipe's palm taller than it on the forecourt, the name signs
    /// standing on the skirt roof's edge over the platform side, the name on
    /// the porch, the fence and potted flowers before the platforms.
    func testBaoanIsTheStudiosHallWithItsPalmSignsAndFence() throws {
        let (v,model,triangles)=try classicHouse("保安",.baoan)
        XCTAssertGreaterThan(triangles,model.triangleCount)
        func x(_ y: Float) -> Float { 7+4.16-y }
        let hall=v.filter { Map3DBaoanStation.meshPalette.contains($0.color) && $0.color != Map3DPalette.tileWhite }
        XCTAssertEqual(try XCTUnwrap(hall.map(\.z).max()),0.25+6.8,accuracy:0.12)
        XCTAssertTrue(v.contains { $0.x>x(-4.9) && $0.z>0.25+9 },"the palm")
        // The signs' feet on the skirt roof's edge (top z 2.74), a few centimetres into it.
        let signs=v.filter { $0.color==Map3DPalette.canopy }
        XCTAssertFalse(signs.isEmpty)
        XCTAssertTrue(signs.allSatisfy { abs($0.x-(x(4.11)-0.012))<0.001 && $0.z>0.25+2.74 && $0.z<0.25+2.74+1.15 })
        XCTAssertTrue(v.contains { $0.color==Map3DPalette.templeRoof && abs($0.x-(x(-4.63)+0.012))<0.001 },"the porch's name")
        XCTAssertTrue(v.contains { $0.color==Map3DPalette.gymGreen && $0.x<x(4.16) },"pots past the skirt roof")
    }
    /// Decision 1337: Jiji is the studio's hall in its veranda (ridge 6.6
    /// m), with the recipe's name boards stepping up the small gable over
    /// the way in, its steam engine on the forecourt.
    func testJijiIsTheStudiosHallWithItsNameGableAndEngine() throws {
        let (v,model,triangles)=try classicHouse("集集",.jiji)
        XCTAssertGreaterThan(triangles,model.triangleCount)
        func x(_ y: Float) -> Float { 7+4.36-y }
        XCTAssertEqual(try XCTUnwrap(v.map(\.z).max()),0.25+6.6,accuracy:0.03)
        XCTAssertFalse(v.contains { $0.color==Map3DPalette.gymGreen },"the archetype's green roof")
        // The boards on the gable's verge (y −8.57), the outer ones lower than the inner.
        let ink=v.filter { $0.color==StationKitBuilder.ink && abs($0.x-(x(-8.67)+0.012))<0.001 }
        XCTAssertFalse(ink.isEmpty)
        let outer=ink.filter { abs($0.y+0.75)>1.4 },inner=ink.filter { abs($0.y+0.75)<1.0 }
        XCTAssertLessThan(try XCTUnwrap(outer.map(\.z).min()),try XCTUnwrap(inner.map(\.z).min())-0.2)
        XCTAssertTrue(v.contains { $0.color==Map3DPalette.granite && $0.x>x(-8.63)+2 },"the engine's plinth")
    }
    /// Decision 705: the boards carry the station's name in strokes, not a
    /// block of colour: every character the two stations hang has strokes,
    /// each a flat quad on the board's face, inside its square, read from
    /// the side the board faces.
    func testNameBoardsCarryTheirCharactersInStrokesOnTheBoardsFace() throws {
        for character in "集集車站〇保安車站追分" { XCTAssertGreaterThan(StationKitBuilder.nameStrokes[character]?.count ?? 0,5,"\(character)") }
        for facing: Float in [1,-1] {
            var plain=StationKitBuilder();plain.nameBoards("",x:2,y:3,z:1,facing:facing,size:1,pitch:1.2,board:StationKitBuilder.white,ink:StationKitBuilder.ink)
            XCTAssertTrue(plain.mesh.isEmpty)
            var builder=StationKitBuilder();builder.nameBoards("車站",x:2,y:3,z:1,facing:facing,size:1,pitch:1.2,board:StationKitBuilder.white,ink:StationKitBuilder.ink)
            let v=Map3DModelPack.Model.flat(named:"boards",from:builder.mesh).vertices,ink=v.filter { $0.color==StationKitBuilder.ink }
            XCTAssertEqual(ink.count,(8+11)*6)
            // Native axes: x front, y left, z up. On the face, a little before it, within the two boards.
            XCTAssertTrue(ink.allSatisfy { abs($0.x-(2+facing*0.012))<0.001 && (3.05...3.95).contains($0.z) && abs($0.y+1)<1.1 })
            // Read left to right from the side it faces: 車 (only its upright reaches the cell's foot) is on the
            // reader's left, which is the model's right (−y) before a board that faces the front.
            let foot=try XCTUnwrap(ink.map(\.z).min()),left=ink.filter { $0.z==foot }.map(\.y)
            XCTAssertTrue(left.allSatisfy { ($0+1)*facing < -0.4 },"車 on the reader's left, facing \(facing)")
        }
    }
    /// Decision 705: what shows of the two stations from straight above:
    /// Jiji's red lanterns hang past its veranda's eaves, front and ends;
    /// Bao'an's row on the platform side carries the railway's mark and
    /// four characters (decision 1337: round the studio's buildings).
    func testJijiAndBaoanShowTheirLanternsAndSignsFromAbove() throws {
        func house(_ name: String) throws -> [Map3DVertex] {
            let station=try XCTUnwrap(Map3DStationKit.stations.first { $0.system=="tra_sched" && $0.name==name })
            var builder=StationKitBuilder();builder.house(station)
            return Map3DModelPack.Model.flat(named:name,from:builder.mesh).vertices
        }
        // Jiji's veranda: front at y −8.63, ends at x −10.38 and 9.33, its eaves' underside at z 2.70.
        let jiji=try house("集集"),lanterns=jiji.filter { $0.color==Map3DPalette.lantern }
        func x(_ y: Float) -> Float { 7+4.36-y }
        XCTAssertTrue(lanterns.contains { $0.x>x(-8.63) } && lanterns.contains { $0.y>9.33 } && lanterns.contains { $0.y < -10.38 })
        XCTAssertFalse(lanterns.contains { $0.x<x(0) },"none over the platform side")
        XCTAssertTrue(lanterns.allSatisfy { $0.z<0.25+2.70 && $0.z>0.25+1.9 },"hung under the eaves")
        // Bao'an's row on the platform side: the railway's mark and four characters, in the sign blue.
        let baoan=try house("保安")
        let blue: UInt32=Map3DPalette.canopy,edge: Float=7.1,strokes: Int=48*6
        XCTAssertEqual(baoan.filter { $0.color==blue && $0.x<edge }.count,strokes)
    }
    func testLightRailAndElevatedCatalogLinesUseAppropriateGameArchetypes() {
        let stations=Map3DStationKit.stations
        let light=stations.filter { $0.system=="krtc" && $0.lines.contains("C") }
        XCTAssertGreaterThan(light.count,30)
        XCTAssertTrue(light.allSatisfy { $0.profile == .lightRail })
        let elevated=stations.filter { $0.system=="mrt" && $0.lines.contains(where: { ["BR","Y"].contains($0) }) }
        XCTAssertGreaterThan(elevated.count,30)
        XCTAssertTrue(elevated.allSatisfy { $0.profile == .elevated })
    }
    func testAllModelsAreOpaqueFiniteHaveUndersidesAndStayWithinTheNativeBudget() {
        let models=Map3DStationKit.stations.map(Map3DStationKit.model(for:))+Map3DStationKit.Part.allCases.map(Map3DStationKit.model(for:))+[Map3DStationKit.exampleModel()]
        for model in models {
            XCTAssertGreaterThan(model.triangleCount,0,model.name)
            XCTAssertLessThanOrEqual(model.triangleCount,Map3DModelPack.Model.maximumTriangles,model.name)
            XCTAssertTrue(model.vertices.contains { $0.nz < -0.5 },"missing underside: "+model.name)
            XCTAssertGreaterThan(model.maximum.z-model.minimum.z,0.01,model.name)
            for v in model.vertices {
                XCTAssertTrue([v.x,v.y,v.z,v.nx,v.ny,v.nz].allSatisfy(\.isFinite),model.name)
                XCTAssertEqual(v.color>>24,255,model.name)
                XCTAssertEqual(v.nx*v.nx+v.ny*v.ny+v.nz*v.nz,1,accuracy:0.0001,model.name)
            }
        }
    }
    func testModularPartsHaveNamesMountsAndConnectorsInNativeCoordinates() {
        let parts=Map3DStationKit.Part.allCases
        XCTAssertEqual(parts.count,96);XCTAssertEqual(Set(parts.map(\.id)).count,96)
        XCTAssertEqual(parts.filter { $0.category=="building-part" }.count,32)
        XCTAssertEqual(Map3DStationKit.Part.acBracket.mount,.wall)
        for p in parts {
            XCTAssertFalse(p.name.isEmpty)
            for c in p.connectors { XCTAssertEqual(c.normal.dot(c.normal),1,accuracy:0.0001,p.id) }
        }
        let platform=Map3DStationKit.model(for:.platformStraight)
        XCTAssertEqual(platform.minimum.x,-4,accuracy:0.001)
        XCTAssertEqual(platform.maximum.x,4,accuracy:0.001)
        XCTAssertTrue(Map3DStationKit.Part.wallWindow.connectors.contains { $0.name=="next-floor" && $0.position.z==3.2 })
    }
    func testPlatformCanopyHasNoGapAboveItsSupportColumns() {
        let m=Map3DStationKit.model(for:.platformCanopy),steel=Map3DPalette.tankStand
        let roofColors=Set([Map3DPalette.canopy,Map3DColor.shaded(Map3DPalette.canopy,0.7)])
        var roof: [Map3DVertex]=[]
        for i in stride(from:0,to:m.vertices.count,by:3) {
            let t=m.vertices[i..<i+3]
            if t.allSatisfy({ roofColors.contains($0.color) }) { roof += t }
        }
        var caps=0
        for i in stride(from:0,to:m.vertices.count,by:3) {
            let t=Array(m.vertices[i..<i+3])
            guard t.allSatisfy({ $0.color==steel && $0.nz>0.9 }) else { continue }
            let p=t.reduce(Map3DPoint.zero) { $0+Map3DPoint($1.x,$1.y,$1.z)*(1/3) }
            // Start below the cap and query only the roof. A cap that embeds
            // a few millimetres in a curved roof is supported, not floating.
            XCTAssertLessThan(nearest(from:p-Map3DPoint(0,0,0.05),direction:Map3DPoint(0,0,1),in:roof)-0.05,0.04,"floating roof above \(p)")
            caps+=1
        }
        XCTAssertGreaterThan(caps,0)
    }
    func testWindowAndBalconyPanesAreBackedByWalls() {
        for part in [Map3DStationKit.Part.wallWindow,.wallTwinWindow,.wallDoor,.balcony,.arcadeBay] {
            let m=Map3DStationKit.model(for:part)
            for i in stride(from:0,to:m.vertices.count,by:3) {
                let t=Array(m.vertices[i..<i+3])
                guard t.allSatisfy({ $0.color==Map3DPalette.glazing && $0.nx>0.9 }) else { continue }
                let p=t.reduce(Map3DPoint.zero) { $0+Map3DPoint($1.x,$1.y,$1.z)*(1/3) }
                XCTAssertLessThan(nearest(from:p-Map3DPoint(0.001,0,0),direction:Map3DPoint(-1,0,0),in:m.vertices),0.12,part.id)
            }
        }
    }
    func testOnDemandPackAndRebuildingAreDeterministic() throws {
        let s=try XCTUnwrap(Map3DStationKit.stations.first { $0.profile == .taipei })
        let a=Map3DStationKit.model(for:s)
        let pack=Map3DModelPack(stationKit:[s],parts:[.wallWindow],includeStandard:false)
        XCTAssertEqual(pack.models.count,2);XCTAssertEqual(pack.index(of:s.id),0)
        _=Map3DStationKit.model(for:.waterTank)
        XCTAssertEqual(Map3DStationKit.model(for:s).vertices,a.vertices)
    }
    private func nearest(from origin: Map3DPoint,direction: Map3DPoint,in vertices: [Map3DVertex]) -> Float {
        var nearest=Float.infinity
        for i in stride(from:0,to:vertices.count,by:3) {
            let p=vertices[i..<i+3].map { Map3DPoint($0.x,$0.y,$0.z) },e=p[1]-p[0],f=p[2]-p[0],h=direction.cross(f),det=e.dot(h)
            if abs(det)<0.000001 { continue }
            let s=origin-p[0],u=s.dot(h)/det,q=s.cross(e),v=direction.dot(q)/det,d=f.dot(q)/det
            if u >= -0.00001 && v >= -0.00001 && u+v<=1.00001 && d>0.0001 { nearest=min(nearest,d) }
        }
        return nearest
    }
}
