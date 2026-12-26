import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2224: JR Nobeoka Station with the civic hall at its front, the
/// studio's model of both: as it was passed and where it was surveyed, its
/// floors on the ground wherever the game began, only its own outlines not
/// drawn again, and round the Nippo Line once that is bought
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets).
@MainActor
final class Map3DNobeokaStationTests: XCTestCase {
    private static let landmark = Map3DNobeokaStation.registration
    /// The studio's 0 (5.65 m over the sea) over the model's foot.
    private static let base: Float = 2

    /// Every triangle kept, on the point the studio measured it from, no
    /// more than a centimetre off: its footprint's middle is off that point
    /// and is said to be. Its upright panes are glass; the skylights, of
    /// the same colour, are not.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark
        XCTAssertEqual(landmark.latitude, 32.589950)
        XCTAssertEqual(landmark.longitude, 131.672350)
        let skylight = try XCTUnwrap(landmark.palette.indices.last)
        XCTAssertEqual(landmark.palette[skylight], Map3DPalette.paneSky)
        XCTAssertEqual(landmark.glass, [5], "the skylights are no windows")
        // From afar the trackside gravel is left out.
        for (full, triangles, colours) in [(true, 5_792, Set(landmark.palette)),
                                           (false, 2_396, Set(landmark.palette).subtracting([Map3DPalette.ballast]))] {
            let model = landmark.model(full: full), name = "\(full)"
            XCTAssertEqual(model.indices.count / 3, triangles, name)
            XCTAssertEqual(Set(model.vertices.map(\.color)), colours, name)
            let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map { $0.z - Self.base }
            for (found, wanted) in [(east.min(), -46.91), (east.max(), 67.57), (north.min(), -82.80), (north.max(), 106.50),
                                    (up.min(), -2), (up.max(), 11.06)] as [(Float?, Float)] {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.011, name)
            }
            let faces = stride(from: 0, to: model.indices.count, by: 3).map { model.vertices[Int(model.indices[$0])] }
            let glass = faces.filter { $0.layer != Map3DVertex.plain }
            let skylights = faces.filter { $0.layer == Map3DVertex.plain && $0.color == Map3DPalette.paneSky }
            print("DECISION-2224 \(name): \(glass.count) panes, \(skylights.count) faces of skylights")
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 && $0.color == Map3DPalette.paneSky }, name)
            XCTAssertTrue(skylights.contains { $0.nz > 0.5 }, name)
        }
    }

    /// From each of the map's beginnings every foot of it, near and far, is
    /// well in the ground, and neither a floor nor a pane of glass is.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let landmark = Self.landmark
        let models = [true, false].map { landmark.model(full: $0) }
        let feet = models.flatMap { $0.vertices.filter { $0.z < 0.01 } }
        let floors = models.flatMap { $0.vertices.filter { $0.nz > 0.99 && $0.z > 0.01 } }
        let glass = models.flatMap { $0.vertices.filter { $0.layer == Map3DVertex.curtainGlass } }
        for part in [feet, floors, glass] { XCTAssertGreaterThan(part.count, 50) }
        let starts = try FukuokaRailwaysTests.ground().layout.starts.indices
        XCTAssertGreaterThanOrEqual(starts.count, 6)
        for start in starts {
            let m = try Map3DKansaiStationsTests.measure(landmark, in: try FukuokaRailwaysTests.fukuoka(start: start))
            XCTAssertTrue(m.built)
            XCTAssertNil(m.place.rails, "nothing bought")
            XCTAssertLessThan(hypot(m.place.centre.x, m.place.centre.z), 0.05, "moved off its tracks")
            var builder = m.builder
            let place = m.place
            /// The drawn ground over `points`, lowest and highest.
            func ground(over points: [Map3DVertex]) throws -> ClosedRange<Float> {
                let over = points.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground - $0.z }
                return try XCTUnwrap(over.min())...XCTUnwrap(over.max())
            }
            let deep = try ground(over: feet), floor = try ground(over: floors), panes = try ground(over: glass)
            print("DECISION-2224 start \(start): foot \(place.ground), the ground over its feet \(deep), its floors \(floor), its glass \(panes)")
            XCTAssertGreaterThan(deep.lowerBound, 1, "in the air")
            XCTAssertLessThan(floor.upperBound, 0, "a floor in the ground")
            XCTAssertLessThan(panes.upperBound, 0, "a pane in the ground")
        }
    }

    /// Of the map's buildings only those the model stands on, the station's
    /// and the hall's own outlines, are not drawn again; every neighbour is.
    func testOnTheMap() throws {
        let landmark = Self.landmark, session = try FukuokaRailwaysTests.fukuoka()
        let m = try Map3DKansaiStationsTests.measure(landmark, in: session)
        let builder = m.builder, centre = m.place.centre
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let edges = Map3DMaibaraStationTests.edges(landmark.model(full: true), at: centre)
        var gone: [String] = [], drawn = 0, kept = Set<Int>(), neighbour = Float.infinity
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x - centre.x) < 160, abs(middle.z - centre.z) < 200 else { continue }
            let corners = ring.map { (x: Double($0.x - centre.x), y: Double(centre.z - $0.z)) }
            for (index, spot) in landmark.keeps.enumerated()
            where Map3DOceanParkRides.contains(corners, x: Double(spot.east), y: Double(spot.north)) { kept.insert(index) }
            if !builder.keptByLandmark(outline: ring), builder.underLandmark(middle) || builder.underLandmark(outline: ring) {
                gone.append(String(format: "(%.1f, %.1f) x %.0f...%.0f y %.0f...%.0f", middle.x - centre.x, centre.z - middle.z,
                                   corners.map(\.x).min()!, corners.map(\.x).max()!, corners.map(\.y).min()!, corners.map(\.y).max()!))
            } else {
                drawn += 1
                for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                    neighbour = min(neighbour, Map3DMaibaraStationTests.apart(edges, a, b))
                }
            }
        }
        let ground = try FukuokaRailwaysTests.ground()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var street = Float.infinity
        for road in map.groundRoads {
            let half = Float(road.kind.width(ramp: road.isRamp) / 2)
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let apart = Map3DMaibaraStationTests.apart(edges, Map3DPoint(Float(a.x), 0, Float(a.z)), Map3DPoint(Float(b.x), 0, Float(b.z))) - half
                street = min(street, apart)
            }
        }
        print("DECISION-2224 \(gone.count) not drawn, \(drawn) drawn, the nearest \(neighbour) m away, the nearest street's edge \(street) m\n" + gone.joined(separator: "\n"))
        XCTAssertEqual(kept.count, landmark.keeps.count, "a neighbour it keeps is not there")
        // The hall, the station building, the platforms and the bridges,
        // some of them mapped twice.
        XCTAssertEqual(gone.count, 12, "only its own outlines")
        XCTAssertGreaterThan(drawn, 200)
        XCTAssertGreaterThan(neighbour, 4, "into a neighbour")
        XCTAssertGreaterThan(street, 1, "into a street")
    }
}
