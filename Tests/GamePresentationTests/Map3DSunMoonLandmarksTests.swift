import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 879: the owner's earlier Sun Moon Lake models (the Shuishe
/// pier, three boats, the Wenwu temple, a lakeside pavilion) where the
/// real ones stand on Taiwan's 3D map.
final class Map3DSunMoonLandmarksTests: XCTestCase {
    private typealias Landmark = Map3DSunMoonLandmark

    private static let tiles = Result {
        try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"),
                                    options: .alwaysMapped))
    }

    /// Each model's size as the earlier scene stood it (metres right,
    /// back, and its top): the pier 0.67 × 1 × 2.5 of its 11.8 m by
    /// 12.1 m, the temple 2.1 × 1.3 × 2 of its 17.8 m by 13.3 m by 11.2 m.
    private static let sizes: [Landmark.Model: (x: Float, y: Float, top: Float)] = [
        .pier: (7.88, 30.3, 1.16), .temple: (37.38, 26.51, 14.51), .boat: (2.91, 6.96, 2.53), .pavilion: (5, 5.03, 4.9),
    ]

    /// Every model decodes as large as the earlier scene's, in the
    /// palette's colours only; the far models are a quarter of the near
    /// ones or less, and the pavilion has none.
    func testTheModels() {
        XCTAssertEqual(Set(Self.sizes.keys), Set(Landmark.Model.allCases))
        for model in Landmark.Model.allCases {
            let near = model.mesh(full: true), far = model.mesh(full: false), size = Self.sizes[model]!
            XCTAssertEqual(far.vertices.isEmpty, !model.hasFar, "\(model)")
            for mesh in [near, far] where !mesh.vertices.isEmpty {
                let xs = mesh.vertices.map(\.x), ys = mesh.vertices.map(\.y), zs = mesh.vertices.map(\.z)
                XCTAssertEqual(xs.max()! - xs.min()!, size.x, accuracy: 0.1, "\(model) across")
                XCTAssertEqual(ys.max()! - ys.min()!, size.y, accuracy: 0.1, "\(model) along")
                XCTAssertEqual(zs.max()!, size.top, accuracy: 0.02, "\(model) top")
                XCTAssertTrue(Set(mesh.vertices.map(\.color)).isSubset(of: Set(Landmark.materialColours)), "\(model) colours")
            }
            XCTAssertLessThanOrEqual(near.indices.count / 3, 15_000, "\(model)")
            XCTAssertLessThanOrEqual(far.indices.count * 4, near.indices.count * 5 / 4, "\(model) far")
        }
        // The temple and the pavilion stand on the ground; the pier's
        // piles and the boat's hull reach under the water.
        XCTAssertEqual(Landmark.Model.temple.mesh(full: true).vertices.map(\.z).min()!, 0, accuracy: 0.01)
        XCTAssertEqual(Landmark.Model.pavilion.mesh(full: true).vertices.map(\.z).min()!, 0, accuracy: 0.01)
        XCTAssertEqual(Landmark.Model.pier.mesh(full: true).vertices.map(\.z).min()!, -1.8, accuracy: 0.01)
        XCTAssertEqual(Landmark.Model.boat.mesh(full: true).vertices.map(\.z).min()!, -0.55, accuracy: 0.01)
        XCTAssertEqual(Landmark.all.map(\.model), [
            .pier, .boat, .boat, .boat, .temple, .pavilion,
            .pier, .boat, .boat, .boat,
            .pier, .boat, .boat, .boat,
        ])
        XCTAssertEqual(Set(Landmark.all.map(\.name)).count, Landmark.all.count)
    }

    /// The encoding is read whole or not at all.
    func testABrokenMeshIsRefused() throws {
        let text = try XCTUnwrap(Landmark.encodedMeshes["boat-lod1"])
        let bytes = try Array(XCTUnwrap(Data(base64Encoded: text)))
        XCTAssertNotNil(Landmark.decoded(bytes, full: true))
        XCTAssertNil(Landmark.decoded(Array(bytes.dropLast()), full: true))
        XCTAssertNil(Landmark.decoded(bytes + [0], full: true))
    }

    /// A game at the lake, a scene `reach` metres round the point `east`
    /// metres east of the pier, with
    /// the app's base map (its water) when `water`.
    private func scene(reach: Double = 2_500, water: Bool = false, east: Double = 0) throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame) {
        let pier = Landmark.all[0]
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: pier.latitude, longitudeDegrees: pier.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: pier.latitude, longitude: pier.longitude)
        let region = WorldRegion(minX: origin.x + (east - reach) * metre, minY: origin.y - reach * metre,
                                 maxX: origin.x + (east + reach) * metre, maxY: origin.y + reach * metre)
        var builder = Map3DScene.Builder(originX: origin.x, originY: origin.y, region: region, world: world, heights: nil)
        if water {
            _ = builder.addBaseMap(Map3DBaseMap(tiles: try Self.tiles.get(), frame: frame, region: region, originX: origin.x, originY: origin.y))
        }
        return (builder, frame)
    }

    /// Where each model's origin stands in `builder`'s scene.
    private func origin(_ landmark: Landmark, _ builder: Map3DScene.Builder, _ frame: RealWorldFrame) -> Map3DPoint {
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return landmark.origin(anchor: builder.point(x: place.x, y: place.y, height: 0))
    }

    /// All landmarks stand in a scene that holds the lake, near and far;
    /// the temple and the pavilion on their stone bases, in the place of
    /// the real building under them alone.
    func testOnTheLake() throws {
        var (builder, frame) = try scene()
        let built = builder.addSunMoonLandmarks(frame: frame)
        let triangles = { (meshes: [Map3DScene.ChunkKey: Map3DMesh]) in meshes.values.reduce(0) { $0 + $1.indices.count / 3 } }
        let models = Landmark.all.map(\.model)
        let pierCount = models.filter { $0 == .pier }.count
        // Each box is 10 triangles (none underneath): the temple's and
        // the pavilion's bases (20) and each pier ramp's ten steps (100)
        // at every distance, each ramp's 14 posts (140) close by. In full
        // only in the closest detail; the far models stand in from farther
        // (the pavilion, which has none, in full) and from afar.
        let staticBoxes = 20 + pierCount * 100
        let closePosts = pierCount * 140
        let full = models.reduce(0) { $0 + $1.mesh(full: true).indices.count / 3 }
        let far = models.reduce(0) { $0 + $1.mesh(full: false).indices.count / 3 }
        XCTAssertEqual(triangles(builder.closeMeshes), full + staticBoxes + closePosts)
        XCTAssertEqual(triangles(builder.standInMeshes), far + Landmark.Model.pavilion.mesh(full: true).indices.count / 3 + staticBoxes)
        XCTAssertEqual(triangles(builder.farMeshes), far + staticBoxes)
        XCTAssertTrue(builder.nearMeshes.isEmpty)
        XCTAssertLessThanOrEqual(triangles(builder.standInMeshes), 20_000)
        // The temple's roof over flat ground: 14.5 m.
        let top = builder.closeMeshes.values.flatMap(\.vertices).map(\.y).max() ?? 0
        XCTAssertEqual(top, 14.51, accuracy: 0.02)
        // The real building at the temple's middle (its middle hall) is
        // not drawn again; the front and rear halls, 27 m and 29 m down
        // and up the hill, and the piers' shores are.
        XCTAssertEqual(built, Landmark.all.map(\.name))
        XCTAssertTrue(built.contains("ita-thao-pier"))
        XCTAssertTrue(built.contains("xuanguang-pier"))
        let temple = origin(Landmark.all[4], builder, frame), front = Landmark.all[4].front
        func replaced(_ p: Map3DPoint) -> Bool {
            builder.state.landmarks.replacedPlots.contains { $0.minX <= p.x && p.x <= $0.maxX && $0.minZ <= p.z && p.z <= $0.maxZ }
        }
        XCTAssertTrue(replaced(temple))
        XCTAssertFalse(replaced(temple + front * 27))
        XCTAssertFalse(replaced(temple - front * 29))
        XCTAssertTrue(replaced(origin(Landmark.all[5], builder, frame)))
        XCTAssertFalse(replaced(origin(Landmark.all[0], builder, frame)))
        // No cell is kept clear of the houses along the roads.
        XCTAssertTrue(builder.state.landmarks.landmarkPlots.isEmpty)

        // A scene away from the lake has none.
        var (away, awayFrame) = try scene(reach: 300, east: 5_000)
        XCTAssertTrue(away.addSunMoonLandmarks(frame: awayFrame).isEmpty)
        XCTAssertTrue(away.closeMeshes.isEmpty)
    }

    /// The boats lie in a row off each pier's head, on the lake side, 14 m
    /// apart and clear of the pier; the pavilion is west of Shuishe pier,
    /// the temple north-east of it and facing back down to the lake, and
    /// Ita Thao and Xuanguang piers point north-west into the lake.
    func testWhereTheyStand() throws {
        let (builder, frame) = try scene()
        let all = Landmark.all
        func checkPierRow(_ pierLandmark: Landmark, boats boatLandmarks: ArraySlice<Landmark>) -> Map3DPoint {
            let pier = origin(pierLandmark, builder, frame)
            let boats = boatLandmarks.map { origin($0, builder, frame) }
            let r = pierLandmark.rotation * .pi / 180
            let head = Map3DPoint(-sin(r), 0, -cos(r))
            for boat in boats {
                let along = (boat - pier).dot(head)
                XCTAssertEqual(along, 20, accuracy: 0.01, pierLandmark.name)
                // The pier's head is 15.3 m out and the boat 3.5 m long each way.
                XCTAssertGreaterThan(along - 3.5, 15.3, pierLandmark.name)
            }
            XCTAssertEqual((boats[1] - boats[0]).length, 14, accuracy: 0.01, pierLandmark.name)
            XCTAssertEqual((boats[2] - boats[1]).length, 14, accuracy: 0.01, pierLandmark.name)
            return head
        }
        let shuisheHead = checkPierRow(all[0], boats: all[1...3])
        XCTAssertGreaterThan(shuisheHead.x, 0.6)
        XCTAssertGreaterThan(shuisheHead.z, 0.6, "Shuishe head south-east")

        let itaThaoHead = checkPierRow(all[6], boats: all[7...9])
        XCTAssertLessThan(itaThaoHead.x, -0.3, "Ita Thao head west component")
        XCTAssertLessThan(itaThaoHead.z, -0.7, "Ita Thao head north component")

        let xuanguangHead = checkPierRow(all[10], boats: all[11...13])
        XCTAssertLessThan(xuanguangHead.x, -0.6, "Xuanguang head west component")
        XCTAssertLessThan(xuanguangHead.z, -0.5, "Xuanguang head north component")

        let pier = origin(all[0], builder, frame)
        let pavilion = origin(all[5], builder, frame), temple = origin(all[4], builder, frame)
        XCTAssertEqual((pavilion - pier).length, 92, accuracy: 10)
        XCTAssertLessThan(pavilion.x, pier.x)
        XCTAssertGreaterThan(temple.x, pier.x + 1_000)
        XCTAssertLessThan(temple.z, pier.z - 400, "north")
        // The temple's front (sin r, −cos r east and north) faces south-west.
        let t = all[4].rotation * .pi / 180
        XCTAssertLessThan(sin(t), -0.5)
        XCTAssertGreaterThan(cos(t), 0.3)
    }

    /// On the app's base map every pier's head and boats are over the
    /// lake, each pier's ramp shore end lands on the shore as drawn, and
    /// the temple and the pavilion stand on land.
    func testThePierIsOnTheWater() throws {
        let (builder, frame) = try scene(reach: 2_500, water: true)
        let all = Landmark.all
        XCTAssertFalse(builder.isOverWater(origin(all[4], builder, frame)), "the temple")
        XCTAssertFalse(builder.isOverWater(origin(all[5], builder, frame)), "the pavilion")

        // All three piers (Shuishe, Ita Thao, Xuanguang) slide along their
        // axis until their ramp's shore end is on land, with the pier deck
        // and all three boats cleanly over open water.
        let (plain, _) = try scene()
        for (pierIndex, boatRange) in [(0, 1...3), (6, 7...9), (10, 11...13)] {
            let pierLandmark = all[pierIndex]
            let pier = origin(pierLandmark, builder, frame), front = pierLandmark.front
            let slide = builder.shoreSlide(anchor: pier, front: front, end: Landmark.rampEnd)
            XCTAssertNotEqual(slide, 0, pierLandmark.name)
            XCTAssertLessThan(abs(slide), Landmark.shoreReach, pierLandmark.name)
            XCTAssertFalse(builder.isOverWater(pier + front * (Landmark.rampEnd + slide)), "\(pierLandmark.name) shore end")
            XCTAssertTrue(builder.isOverWater(pier + front * (Landmark.rampEnd + slide - Landmark.shoreStep)), "\(pierLandmark.name) before shore end")
            for along in [Float(-15), -7.5, 0, 7.5, 15] {
                XCTAssertTrue(builder.isOverWater(pier + front * (slide + along)), "\(pierLandmark.name) deck \(along)")
            }
            for boat in all[boatRange] {
                let centre = origin(boat, builder, frame) + front * slide
                let r = (boat.rotation + boat.turn) * .pi / 180
                let bow = Map3DPoint(-sin(r), 0, -cos(r))
                for end in [Float(-3.5), 0, 3.5] {
                    XCTAssertTrue(builder.isOverWater(centre + bow * end), "\(boat.name) at \(end)")
                }
            }
            // With no base map read, it stays where its coordinates put it.
            XCTAssertEqual(plain.shoreSlide(anchor: pier, front: front, end: Landmark.rampEnd), 0, pierLandmark.name)
        }
    }

    /// Decision 1075: with Taiwan's real terrain heights, water grid and
    /// base map, Ita Thao and Xuanguang piers and their boats stand at
    /// Sun Moon Lake's levelled surface height (~746–748.5 m), well clear
    /// of the shoreline hills.
    func testItaThaoAndXuanguangPiersLakeHeight() throws {
        let pier = Landmark.all[0]
        var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: pier.latitude, longitudeDegrees: pier.longitude)))
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 2_500.0
        let origin = frame.worldPosition(latitude: pier.latitude, longitude: pier.longitude)
        let region = WorldRegion(minX: origin.x - reach * metre, minY: origin.y - reach * metre,
                                 maxX: origin.x + reach * metre, maxY: origin.y + reach * metre)
        let heights = try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
        let waterGrid = try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json"))
        var builder = Map3DScene.Builder(originX: origin.x, originY: origin.y, region: region, world: world, heights: heights)
        builder.state.water.grid = waterGrid
        builder.levelGround(under: world.railwaySnapshot())
        _ = builder.addBaseMap(Map3DBaseMap(tiles: try Self.tiles.get(), frame: frame, region: region, originX: origin.x, originY: origin.y))

        let built = builder.addSunMoonLandmarks(frame: frame)
        for name in [
            "ita-thao-pier", "ita-thao-boat-0", "ita-thao-boat-1", "ita-thao-boat-2",
            "xuanguang-pier", "xuanguang-boat-0", "xuanguang-boat-1", "xuanguang-boat-2",
        ] {
            XCTAssertTrue(built.contains(name), name)
        }
        for (pierIndex, boatRange) in [(6, 7...9), (10, 11...13)] {
            let pierLandmark = Landmark.all[pierIndex]
            let anchor = self.origin(pierLandmark, builder, frame)
            let slide = builder.shoreSlide(anchor: anchor, front: pierLandmark.front, end: Landmark.rampEnd)
            let slid = anchor + pierLandmark.front * slide
            let deckGround: Float = [Float(-15), -7.5, 0, 7.5, 15].map { along -> Float in
                let p = slid + pierLandmark.front * along
                return builder.drawnGround(x: p.x, z: p.z)
            }.max() ?? 0
            // Sun Moon Lake full water level is 748.5 m (drawn lake grid ~746 m).
            XCTAssertGreaterThanOrEqual(deckGround, 740, "\(pierLandmark.name) lake surface height")
            XCTAssertLessThanOrEqual(deckGround, 760, "\(pierLandmark.name) lake surface height")
            for boat in Landmark.all[boatRange] {
                let boatCentre = self.origin(boat, builder, frame) + pierLandmark.front * slide
                let boatGround = builder.drawnGround(x: boatCentre.x, z: boatCentre.z)
                XCTAssertEqual(boatGround, 746, accuracy: 6, "\(boat.name) lake surface height")
            }
        }
    }

    /// A track across the temple keeps it off the map; a tunnel under it
    /// does not.
    func testClearOfTrack() throws {
        let (plain, frame) = try scene()
        let temple = origin(Landmark.all[4], plain, frame)
        let line = stride(from: Float(-60), through: 60, by: 2).map { temple + Map3DPoint($0, 0, 0) }
        var blocked = plain
        blocked.state.track.trackLines = [(line, .surface)]
        blocked.addSunMoonLandmarks(frame: frame)
        var tunnel = plain
        tunnel.state.track.trackLines = [(line, .tunnel)]
        tunnel.addSunMoonLandmarks(frame: frame)
        let triangles = { (builder: Map3DScene.Builder) in builder.closeMeshes.values.reduce(0) { $0 + $1.indices.count / 3 } }
        XCTAssertEqual(triangles(tunnel) - triangles(blocked), Landmark.Model.temple.mesh(full: true).indices.count / 3 + 10)
    }
}
