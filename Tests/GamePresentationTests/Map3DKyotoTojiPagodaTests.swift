import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1647: Tō-ji's five-storied pagoda (``Map3DKyotoTojiPagoda``) on
/// the Kansai map. `Map3DLandmarkRegistryTests`, `Map3DLandmarkGroundTests`
/// and `Map3DKansaiModelsTests` check it with the rest; this file checks its
/// own registration, silhouette, palette and footprint suppression.
final class Map3DKyotoTojiPagodaTests: XCTestCase {
    private static let pagoda = Map3DKyotoTojiPagoda.registration

    func testItsRegistration() throws {
        let pagoda = try XCTUnwrap(Map3DLandmarkRegistry.registration("kansai-kyoto-toji-pagoda"))
        XCTAssertEqual(pagoda.map, "kansai")
        XCTAssertEqual(pagoda.latitude, 34.9798715, accuracy: 1e-7)
        XCTAssertEqual(pagoda.longitude, 135.7487227, accuracy: 1e-7)
        XCTAssertEqual(pagoda.sink, 0.50, accuracy: 0.001)
        XCTAssertEqual(pagoda.baseHeight, 0)
        XCTAssertNil(pagoda.deck)
        XCTAssertNil(pagoda.station)
        XCTAssertNil(pagoda.plinth)
        XCTAssertFalse(pagoda.takesDefaultPlinth, "its 0.50 m underground skirt stands it without a generated plinth")
        XCTAssertEqual(pagoda.size.x, 20.40, accuracy: 0.001)
        XCTAssertEqual(pagoda.size.y, 20.40, accuracy: 0.001)
        XCTAssertEqual(pagoda.size.z, 55.50, accuracy: 0.001)
        XCTAssertEqual(pagoda.palette, [
            Map3DPalette.slateRoofTile,
            Map3DPalette.portal,
            Map3DPalette.timberSiding,
            Map3DPalette.trackInsulator,
            Map3DPalette.tymetroDark,
            Map3DPalette.concrete,
            Map3DPalette.mtrCharcoal,
            Map3DPalette.patinaGreen,
        ])
        XCTAssertTrue(pagoda.glass.isEmpty)
        XCTAssertTrue(pagoda.bandedGlass.isEmpty)
        XCTAssertTrue(pagoda.replaces.isEmpty)
    }

    func testItsModelsAndSilhouette() throws {
        let near = Self.pagoda.model(full: true)
        let far = Self.pagoda.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 5_172)
        XCTAssertEqual(far.indices.count / 3, 2_108)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count, "the far model under half the near one")

        let expectedColours = Set(Self.pagoda.palette)
        XCTAssertEqual(expectedColours.count, 8)
        XCTAssertFalse(expectedColours.contains(Map3DPalette.heritageBrick), "no vermilion paint")
        XCTAssertFalse(expectedColours.contains(Map3DPalette.tileWhite), "no white plaster walls")

        for model in [near, far] {
            let name = model.full ? "near" : "far"
            let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
            XCTAssertEqual(try XCTUnwrap(zs.min()), 0, accuracy: 0.001, name)
            XCTAssertEqual(try XCTUnwrap(zs.max()), 55.50, accuracy: 0.001, name)
            XCTAssertEqual(try XCTUnwrap(xs.max()) - xs.min()!, 20.40, accuracy: 0.01, name)
            XCTAssertEqual(try XCTUnwrap(ys.max()) - ys.min()!, 20.40, accuracy: 0.01, name)
            XCTAssertEqual(xs.max()! + xs.min()!, 0, accuracy: 0.01, "\(name): centred east")
            XCTAssertEqual(ys.max()! + ys.min()!, 0, accuracy: 0.01, "\(name): centred north")
            XCTAssertEqual(Set(model.vertices.map(\.color)), expectedColours, name)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == Map3DVertex.plain }, "\(name): no emissive or glass layer")

            let finialTop = model.vertices.filter { $0.color == Map3DPalette.patinaGreen }.map(\.z)
            XCTAssertEqual(try XCTUnwrap(finialTop.max()), 55.50, accuracy: 0.01, "\(name): patina-green finial reaches 55.50 m")

            let plinth = model.vertices.filter { $0.color == Map3DPalette.concrete }.map(\.z)
            XCTAssertEqual(try XCTUnwrap(plinth.min()), 0, accuracy: 0.01, "\(name): stone plinth skirt reaches 0")
            XCTAssertEqual(try XCTUnwrap(plinth.max()), 2.02, accuracy: 0.02, "\(name): concrete stays on the base")
        }
    }

    func testItStandsOnKansaiMapAndSuppressesItsFootprint() throws {
        let pagoda = Self.pagoda
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(
            map: pagoda.map, latitude: pagoda.latitude, longitude: pagoda.longitude, half: 300)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(pagoda.id))

        let place = frame.worldPosition(latitude: pagoda.latitude, longitude: pagoda.longitude)
        let anchor = builder.point(x: place.x, y: place.y, height: 0)
        let ground = try XCTUnwrap(builder.state.landmarks.placedGround[pagoda.id])
        XCTAssertEqual(ground, builder.drawnGround(x: anchor.x, z: anchor.z) - 0.50, accuracy: 0.01)

        let pagodaVertices = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x - anchor.x, $0.z - anchor.z) < 16 }
        XCTAssertEqual(try XCTUnwrap(pagodaVertices.map(\.y).max()) - ground, 55.50, accuracy: 0.05)

        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai))
        let tiles = try FootprintTiles(data: Data(contentsOf: HongKongBuildingsTests.taiwan, options: .alwaysMapped),
                                       cities: pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) })
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 200.0 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        let rings: [[(east: Float, north: Float)]] = Map3DFootprints(tiles: tiles, frame: frame, region: region).buildings.compactMap { building in
            guard let ring = building.rings.first, ring.count >= 3 else { return nil }
            return ring.map { let p = builder.point(x: $0.x, y: $0.y, height: 0); return (p.x - anchor.x, -(p.z - anchor.z)) }
        }
        func middle(_ ring: [(east: Float, north: Float)]) -> (east: Float, north: Float) {
            (ring.reduce(0) { $0 + $1.east } / Float(ring.count), ring.reduce(0) { $0 + $1.north } / Float(ring.count))
        }
        func under(_ ring: [(east: Float, north: Float)]) -> Bool {
            let m = middle(ring)
            return builder.underLandmark(Map3DPoint(anchor.x + m.east, 0, anchor.z - m.north))
                || builder.underLandmark(outline: ring.map { Map3DPoint(anchor.x + $0.east, 0, anchor.z - $0.north) })
        }

        let suppressed = rings.filter(under)
        let drawn = rings.filter { !under($0) }
        XCTAssertEqual(suppressed.count, 1, "only OSM way/187657226 is suppressed")
        let suppressedMid = middle(try XCTUnwrap(suppressed.first))
        XCTAssertLessThan(hypot(suppressedMid.east, suppressedMid.north), 2.0, "suppressed footprint sits at the pagoda's centre")
        XCTAssertFalse(drawn.isEmpty, "precinct and neighbouring buildings stay drawn")

        let plan = Map3DOsakaAbenoHarukasTests.plan(pagoda.model(full: false), east: 0, north: 0)
        for ring in drawn {
            let depth = Map3DOsakaAbenoHarukasTests.depth(ring, into: plan)
            XCTAssertEqual(depth, 0, "neighbour at \(middle(ring)) overlaps pagoda by \(depth) m")
        }
    }
}
