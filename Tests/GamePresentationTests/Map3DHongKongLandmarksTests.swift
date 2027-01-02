import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 791: Hong Kong's landmark towers, the local studio's models of
/// the Lands Department's surveyed shapes, on Hong Kong's 3D map.
final class Map3DHongKongLandmarksTests: XCTestCase {
    /// Each surveyed model's size (metres east, north, up), from
    /// `base/landmarks.json` in the studio's brief.
    private static let surveyed: [Map3DHongKongLandmark: (x: Float, y: Float, z: Float)] = [
        .internationalCommerceCentre: (90.4, 89.2, 463.2),
        .cheungKongCenter: (66.5, 66.2, 284.9),
        .hsbcMainBuilding: (80.3, 72.8, 185.1),
        .conventionCentre: (201.3, 349.0, 67.9),
    ]

    /// Every model decodes, near and far, as tall and wide as the surveyed
    /// building (half a metre either way), standing on its foot; the far
    /// model has at most half the near one's triangles and no colour it
    /// lacks; each stays within one model's budget, and all of them within
    /// one map's. (Fukuoka's, registered landmarks since decision 895, are
    /// checked by `Map3DLandmarkRegistryTests`.)
    func testTheModels() {
        XCTAssertEqual(Set(Self.surveyed.keys), Set(Map3DHongKongLandmark.allCases))
        for landmark in Map3DHongKongLandmark.allCases {
            let near = landmark.model(full: true), far = landmark.model(full: false)
            let size = Self.surveyed[landmark]!
            for model in [near, far] {
                XCTAssertFalse(model.vertices.isEmpty, "\(landmark)")
                let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
                XCTAssertEqual(xs.max()! - xs.min()!, size.x, accuracy: 0.5, "\(landmark) east")
                XCTAssertEqual(ys.max()! - ys.min()!, size.y, accuracy: 0.5, "\(landmark) north")
                XCTAssertEqual(zs.max()!, size.z, accuracy: 0.5, "\(landmark) height")
                XCTAssertEqual(zs.min()!, 0, accuracy: 0.01, "\(landmark) foot")
                XCTAssertEqual(abs(xs.max()! + xs.min()!) / 2, 0, accuracy: 0.5, "\(landmark) centred east")
                XCTAssertEqual(abs(ys.max()! + ys.min()!) / 2, 0, accuracy: 0.5, "\(landmark) centred north")
            }
            XCTAssertLessThanOrEqual(near.indices.count / 3, 15_000, "\(landmark)")
            XCTAssertLessThanOrEqual(far.indices.count * 2, near.indices.count + 3, "\(landmark) far")
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), "\(landmark) far colours")
            XCTAssertTrue(Set(near.vertices.map(\.color)).isSubset(of: Set(Map3DHongKongLandmark.materialColours)), "\(landmark) colours")
        }
        let total = Map3DHongKongLandmark.allCases.reduce(0) { $0 + $1.model(full: true).indices.count / 3 }
        XCTAssertLessThanOrEqual(total, 60_000)
    }

    /// The encoding is read whole or not at all.
    func testABrokenMeshIsRefused() throws {
        let text = try XCTUnwrap(Map3DHongKongLandmark.encodedMeshes["cheung-kong-center"])
        let bytes = try Array(XCTUnwrap(Data(base64Encoded: text)))
        XCTAssertNotNil(Map3DHongKongLandmark.decoded(bytes, full: true))
        XCTAssertNil(Map3DHongKongLandmark.decoded(Array(bytes.dropLast()), full: true))
        XCTAssertNil(Map3DHongKongLandmark.decoded(bytes + [0], full: true))
    }

    /// On Hong Kong's map the landmarks within the scene stand where they
    /// are, near and far; a footprint at a landmark's middle is not drawn
    /// again, one a street away is; a track over one keeps it off the map,
    /// a tunnel does not.
    func testOnHongKongsMap() throws {
        let world = GameWorld.newOverseasGame(try HongKongBaseMapTests.ground())
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let ifc = Map3DHKTwoIFC.registration
        let place = frame.worldPosition(latitude: ifc.latitude, longitude: ifc.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 1_500 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        func builder() -> Map3DScene.Builder {
            Map3DScene.Builder(originX: place.x, originY: place.y, region: region, world: world, heights: nil)
        }
        var central = builder()
        let names = central.addHongKongLandmarks(frame: frame)
        let built = Set(names.compactMap(Map3DHongKongLandmark.init(rawValue:)))
        // Decision 925 / 895 / 1816 / 2220 / 2231 / 2253 / 2390 / 2404 / 2414 / 2420 / 2492 / 2497 / 2519 / 2533 / 2545 / 2579: the
        // Observation Wheel, Court of Final Appeal, Peninsula Hotel, Space Museum, Tsim
        // Sha Tsui Clock Tower, Cultural Centre, Two IFC, The Center, Bank
        // of China Tower, Central Plaza, Kom Tong Hall, the Flagstaff House, Western Market, City Hall, the Kowloon Mosque, the Museum of Medical Sciences, the
        // French Mission, The Helena May, the Old Wan Chai Post Office and the former Marine Police Headquarters (registered) stand within the Central /
        // Victoria Harbour scene too.
        let registered = names.compactMap(Map3DLandmarkRegistry.registration)
        XCTAssertEqual(Set(registered.map(\.id)),
                       ["hk-observation-wheel", "hk-court-of-final-appeal", "hk-peninsula-hotel", "hk-space-museum",
                        "hk-landmark-tst-clock-tower", "hk-landmark-cultural-centre",
                        "hk-landmark-two-ifc", "hk-landmark-the-center", "hk-landmark-bank-of-china-tower",
                        "hk-landmark-central-plaza", "hk-landmark-kom-tong-hall", "hk-landmark-flagstaff-house", "hk-landmark-western-market",
                        "hk-landmark-hong-kong-city-hall", "hk-landmark-kowloon-mosque", "hk-landmark-medical-museum",
                        "hk-landmark-former-french-mission", "hk-landmark-helena-may", "hk-landmark-old-wanchai-post-office",
                        "hk-landmark-old-kowloon-police-hq"],
                       "\(names)")
        XCTAssertEqual(built.count + registered.count, names.count, "\(names)")
        XCTAssertTrue(built.isSuperset(of: [.cheungKongCenter, .hsbcMainBuilding, .conventionCentre]), "\(built)")
        let triangles = { (meshes: [Map3DScene.ChunkKey: Map3DMesh]) in meshes.values.reduce(0) { $0 + $1.indices.count / 3 } }
        XCTAssertEqual(triangles(central.nearMeshes), built.reduce(0) { $0 + $1.model(full: true).indices.count / 3 }
            + registered.reduce(0) { $0 + $1.model(full: true).indices.count / 3 })
        XCTAssertEqual(triangles(central.farMeshes), built.reduce(0) { $0 + $1.model(full: false).indices.count / 3 }
            + registered.reduce(0) { $0 + $1.model(full: false).indices.count / 3 })
        let middle = central.point(x: place.x, y: place.y, height: 0)
        XCTAssertTrue(central.underLandmark(middle))
        XCTAssertFalse(central.underLandmark(middle + Map3DPoint(0, 0, 120)))
        // Decision 2253: the highest here, its model's top over its foot in
        // the ground (at 0 in this scene, which has no heights).
        let top = central.nearMeshes.values.flatMap(\.vertices).map(\.y).max() ?? 0
        XCTAssertEqual(top, ifc.size.z - ifc.sink, accuracy: 0.05)

        let line = stride(from: Float(-60), through: 60, by: 2).map { middle + Map3DPoint($0, 0, 0) }
        var blocked = builder()
        blocked.state.track.trackLines = [(line, .surface)]
        XCTAssertFalse(blocked.addHongKongLandmarks(frame: frame).contains(ifc.id))
        var tunnel = builder()
        tunnel.state.track.trackLines = [(line, .tunnel)]
        XCTAssertTrue(tunnel.addHongKongLandmarks(frame: frame).contains(ifc.id))
    }

    /// OLD-PORT-AUDIT: a landmark keeps the surveyed buildings off the
    /// ground its model stands on, not off the rectangle round it. Hakata
    /// station is an L: a corner of its rectangle is open ground, where
    /// the buildings beside it are drawn again.
    func testOnlyTheGroundTheModelCovers() throws {
        let world = GameWorld.newOverseasGame(try FukuokaRailwaysTests.ground())
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let hakata = Map3DHakataStation.registration
        let place = frame.worldPosition(latitude: hakata.latitude, longitude: hakata.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 400 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        var builder = Map3DScene.Builder(originX: place.x, originY: place.y, region: region, world: world, heights: nil)
        XCTAssertEqual(builder.addHongKongLandmarks(frame: frame), [hakata.id])
        XCTAssertTrue(builder.state.landmarks.landmarkPlots.isEmpty)
        let plan = try XCTUnwrap(builder.state.landmarks.landmarkPlans.first)
        XCTAssertEqual(builder.state.landmarks.landmarkPlans.count, 1)
        // Less than two thirds of its rectangle is under the model.
        XCTAssertLessThan(plan.covered.filter { $0 }.count * 3, plan.covered.count * 2)
        let maxX = plan.minX + Float(plan.columns) * LandmarkPlan.cell, maxZ = plan.minZ + Float(plan.rows) * LandmarkPlan.cell
        let inset: Float = 20
        let corners = [Map3DPoint(plan.minX + inset, 0, plan.minZ + inset), Map3DPoint(maxX - inset, 0, plan.minZ + inset),
                       Map3DPoint(plan.minX + inset, 0, maxZ - inset), Map3DPoint(maxX - inset, 0, maxZ - inset)]
        let open = try XCTUnwrap(corners.first { !builder.underLandmark($0) }, "a corner of the rectangle is open")
        let middle = builder.point(x: place.x, y: place.y, height: 0)
        // A building standing in the model though its middle is clear of
        // it is not drawn; one that only touches it is.
        XCTAssertTrue(builder.underLandmark(outline: [middle, middle, open, open]))
        XCTAssertFalse(builder.underLandmark(outline: [middle, open, open, open]))
        XCTAssertFalse(builder.underLandmark(outline: []))
        // Beyond the rectangle nothing is.
        XCTAssertFalse(plan.covers(Map3DPoint(plan.minX - 3 * LandmarkPlan.cell, 0, plan.minZ)))
        XCTAssertFalse(plan.covers(Map3DPoint(maxX + 3 * LandmarkPlan.cell, 0, maxZ)))
    }

    /// Decision 1179: Queen Victoria's statue in Victoria Park stands at
    /// Hong Kong's official surveyed 4.94 m (2.49 m bronze on its 2.45 m
    /// granite pedestal) at OSM node 3049050101, and the data sources name
    /// it AI-generated (Meshy).
    func testQueenVictoriaStatueStandsInVictoriaParkAtOfficialHeight() throws {
        let statue = Map3DHKQueenVictoriaStatue.registration
        XCTAssertEqual(statue.map, "hongkong")
        XCTAssertEqual(statue.size.z, 4.94, accuracy: 0.01)
        let world = GameWorld.newOverseasGame(try HongKongBaseMapTests.ground())
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = frame.worldPosition(latitude: statue.latitude, longitude: statue.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 300 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        var builder = Map3DScene.Builder(originX: place.x, originY: place.y, region: region, world: world, heights: nil)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(statue.id))
        for full in [true, false] {
            let model = statue.model(full: full)
            let heights = model.vertices.map(\.z)
            XCTAssertEqual((heights.max() ?? 0) - (heights.min() ?? 0), 4.94, accuracy: 0.02)
        }
        for language in [DisplayLanguage.english, .traditionalChinese] {
            let meshy = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "meshy" })
            XCTAssertTrue(meshy.detail.contains(language.text(
                "The statue of Queen Victoria in Victoria Park, Hong Kong: AI-generated (Meshy) from a description",
                "香港維多利亞公園的維多利亞女王像：AI 生成（Meshy），依文字描述生成")))
        }
    }

    /// Decision 1198: Penny's Bay's three waterfront resort hotels (Victorian,
    /// expedition courtyard, modern Art Deco) stand at their Lands Department
    /// GLTF0 anchors on Hong Kong's `drawnGround` with matching plinths, zero
    /// trademark strings, and CSDI 3D Visualisation Map attribution.
    func testPennysBayWaterfrontResortHotelsStandOnTheirPlinthsAndAreCredited() throws {
        let expected: [(registration: Map3DLandmarkRegistration, nearTris: Int, farTris: Int, plinth: UInt32)] = [
            (Map3DHKResortHotelVictorian.registration, 5_312, 2_346, Map3DPalette.limestoneWarm),
            (Map3DHKResortHotelLodge.registration, 5_447, 2_394, Map3DPalette.limestoneWarm),
            (Map3DHKResortHotelArtDeco.registration, 2_218, 1_077, Map3DPalette.concrete),
        ]
        for entry in expected {
            let hotel = entry.registration
            XCTAssertEqual(hotel.map, "hongkong")
            XCTAssertEqual(hotel.glass, [2], hotel.id)
            XCTAssertEqual(hotel.plinth, entry.plinth, hotel.id)
            let near = hotel.model(full: true), far = hotel.model(full: false)
            XCTAssertEqual(near.indices.count / 3, entry.nearTris, hotel.id)
            XCTAssertEqual(far.indices.count / 3, entry.farTris, hotel.id)
            let stood = try Map3DLandmarkPlinthTests.built(hotel)
            XCTAssertGreaterThan(stood.high - stood.low, 0.5, "\(hotel.id): coastal slope > 0.5 m requires plinth")
            XCTAssertEqual(stood.foot, stood.high, accuracy: 0.05, "\(hotel.id): foot on highest drawnGround")
            XCTAssertLessThanOrEqual(stood.lowest, stood.low - LandmarkMesh.plinthTuck + 0.05, "\(hotel.id): plinth tucked below lowest ground")
            XCTAssertTrue(stood.colours.contains(entry.plinth), "\(hotel.id): plinth colour present")
        }
        let zhBuildings = try XCTUnwrap(DataSourceCredits.sections(in: .traditionalChinese).flatMap(\.credits).first { $0.id == "hongKongBuildings" })
        XCTAssertTrue(zhBuildings.notice.contains("香港特別行政區政府地政總署 3D 視覺化地圖（無貼圖單棟模型）"))
        XCTAssertTrue(zhBuildings.links.contains { $0.url == "https://portal.csdi.gov.hk/csdi-webpage/doc/TNC" })
        let enBuildings = try XCTUnwrap(DataSourceCredits.sections(in: .english).flatMap(\.credits).first { $0.id == "hongKongBuildings" })
        XCTAssertTrue(enBuildings.notice.contains("3D Visualisation Map (non-textured individualised models)"))
        XCTAssertTrue(enBuildings.notice.contains("Penny’s Bay waterfront resort hotels"))
        XCTAssertTrue(enBuildings.links.contains { $0.url == "https://portal.csdi.gov.hk/csdi-webpage/doc/TNC" })
    }
}
