import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2179: Hakata Station, the studio's model of the whole station:
/// as it was passed and where it was surveyed, its floors on the ground
/// wherever the game began, only its own outlines not drawn again, and
/// round the lines once they are bought (`Map3DLandmarkRegistryTests` holds
/// its hashes, size and budgets, `Map3DStationLandmarksTests` its rails).
@MainActor
final class Map3DHakataStationTests: XCTestCase {
    private static let landmark = Map3DHakataStation.registration
    /// The studio's 0 (3.70 m over the sea) over the model's foot.
    private static let base: Float = 2.5

    /// Every triangle kept, on the point the studio measured it from, no
    /// more than a centimetre off: its footprint's middle is off that point
    /// and is said to be, so the model is not moved onto it.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark
        XCTAssertEqual(landmark.latitude, 33.5895973)
        XCTAssertEqual(landmark.longitude, 130.4203736)
        XCTAssertEqual(landmark.sink, Self.base)
        XCTAssertEqual(landmark.station?.railHeight, 8.6 + Self.base, "the Shinkansen's rails")
        XCTAssertEqual(landmark.station?.keepsBelow, Self.base)
        XCTAssertEqual(Set(landmark.palette).count, 15, "the studio's fifteen materials keep apart")
        // From afar the roof garden's wooden posts are left out.
        for (full, triangles, panes, colours) in [(true, 9_476, 58, Set(landmark.palette)),
                                                  (false, 3_994, 56, Set(landmark.palette).subtracting([Map3DPalette.slatGold]))] {
            let model = landmark.model(full: full), name = "\(full)"
            XCTAssertEqual(model.indices.count / 3, triangles, name)
            XCTAssertEqual(Set(model.vertices.map(\.color)), colours, name)
            let east = model.vertices.map(\.x), north = model.vertices.map(\.y), up = model.vertices.map { $0.z - Self.base }
            for (found, wanted) in [(east.min(), -95.29), (east.max(), 106.91), (north.min(), -203.78), (north.max(), 264.17),
                                    (up.min(), -2.5), (up.max(), 61)] as [(Float?, Float)] {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.011, name)
            }
            // The Shinkansen's track beds, 0.65 m under its rails at 8.60 m.
            let ballast = zip(model.vertices, up).filter { $0.0.color == Map3DPalette.ballast }.map(\.1)
            XCTAssertEqual(try XCTUnwrap(ballast.max()), 7.95, accuracy: 0.011, name)
            // Its glass is upright panes, no other: not the canopy's wave.
            let glass = stride(from: 0, to: model.indices.count, by: 3).map { model.vertices[Int(model.indices[$0])] }
                .filter { $0.layer != Map3DVertex.plain }
            XCTAssertEqual(glass.count, panes, name)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 && $0.color == Map3DPalette.paneSky }, name)
        }
    }

    /// From each of the map's beginnings every foot of it, near and far, is
    /// well in the ground, and neither a floor nor a pane of glass is.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let landmark = Self.landmark
        let models = [true, false].map { landmark.model(full: $0) }
        let feet = models.flatMap { $0.vertices.filter { $0.z < 0.01 } }
        let floors = models.flatMap { $0.vertices.filter { $0.nz > 0.99 } }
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
            print("DECISION-2179 start \(start): the ground over its feet \(deep), its floors \(floor), its glass \(panes)")
            XCTAssertGreaterThan(deep.lowerBound, 1, "in the air")
            XCTAssertLessThan(floor.upperBound, 0, "a floor in the ground")
            XCTAssertLessThan(panes.upperBound, 0, "a pane in the ground")
        }
    }

    /// Of the map's buildings only those the model stands on, the station's
    /// own outlines, are not drawn again; every neighbour is.
    func testOnTheMap() throws {
        let landmark = Self.landmark, session = try FukuokaRailwaysTests.fukuoka()
        let m = try Map3DKansaiStationsTests.measure(landmark, in: session)
        let builder = m.builder, centre = m.place.centre
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        // The station's own outlines, by a point in each: the main building
        // and the Shinkansen's side; the Hakata exit's canopy; the Chikushi
        // exit's and its two towers; the platforms' roofs, which the map
        // has as Project PLATEAU's; and three pieces on the Shinkansen's
        // viaduct (the last three).
        let own: [(east: Double, north: Double)] = [
            (-41.8, 92.3), (66.5, -2.8), (-83.3, -0.8), (101.4, 70.0), (102.5, 121.3), (99.3, 18.3),
            (46.5, 163.8), (25.8, 86.8), (3.2, 82.6), (-13.8, 91.8), (43.4, 28.1), (-11.5, 166.9), (-7.9, 179.4), (11.3, 200.1),
            (73.8, 215.6), (52.4, -215.9), (65.3, -220.0),
        ]
        var gone = 0, drawn = 0, hidden = Set<Int>(), kept = Set<Int>()
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x - centre.x) < 260, abs(middle.z - centre.z) < 340 else { continue }
            let corners = ring.map { (x: Double($0.x - centre.x), y: Double(centre.z - $0.z)) }
            for (index, spot) in landmark.keeps.enumerated()
            where Map3DOceanParkRides.contains(corners, x: Double(spot.east), y: Double(spot.north)) { kept.insert(index) }
            if !builder.keptByLandmark(outline: ring), builder.underLandmark(middle) || builder.underLandmark(outline: ring) {
                gone += 1
                for (index, spot) in own.enumerated() where Map3DOceanParkRides.contains(corners, x: spot.east, y: spot.north) {
                    hidden.insert(index)
                }
            } else {
                drawn += 1
            }
        }
        print("DECISION-2179 \(gone) not drawn, \(drawn) drawn")
        XCTAssertEqual(hidden.count, own.count, "an outline of the station's own drawn again")
        XCTAssertEqual(gone, own.count, "its own outlines, and no neighbour")
        XCTAssertGreaterThan(drawn, 100)
        XCTAssertEqual(kept.count, landmark.keeps.count, "a neighbour it keeps is not there")
    }
}
