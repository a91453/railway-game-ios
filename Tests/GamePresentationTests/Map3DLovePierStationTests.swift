import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1902: the Kaohsiung Circular Light Rail's Love Pier (C11), the
/// studio's elevated station: as surveyed, as scenery before the line is
/// bought, and over the game's own viaduct once it is.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
@MainActor
final class Map3DLovePierStationTests: XCTestCase {
    private static let landmark = Map3DLovePierStation.registration

    func testTheModelIsTheStudios() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, "taiwan")
        for (full, triangles) in [(true, 3_788), (false, 1_768)] {
            let model = landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            // 16.90 m over the ground, its footings 0.25 m into it.
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()), 16.90 + landmark.sink, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).min()), 0, accuracy: 0.001)
            let glass = model.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
            XCTAssertFalse(glass.isEmpty)
            XCTAssertTrue(glass.allSatisfy { abs($0.nz) < 0.7 })
        }
        // Its rails, 6.15 m over the ground, from its footings' foot.
        XCTAssertEqual(landmark.station?.railHeight ?? 0, 6.15 + landmark.sink, accuracy: 0.001)
    }

    /// The line bought: the station stands on its viaduct, its own rails on
    /// the drawn ones, not moved off the real tracks, its own platforms
    /// kept and nothing left where the trams run, and the game draws no building of its own there.
    func testItStandsOnTheBoughtLine() throws {
        let landmark = Self.landmark
        let session = try RealLineAcquisitionTests.game(round: "krtc:C", side: 1 << 21, heights: true)
        let (_, before) = try Map3DStationLandmarksTests.built(round: landmark, world: session.world, heights: session.heights)
        XCTAssertTrue(before.contains(landmark.id), "before the line is bought")

        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "krtc:C" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let world = session.world, snapshot = world.railwaySnapshot()
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let real = builder.point(x: at.x, y: at.y, height: 0)
        let shift = hypot(place.centre.x - real.x, place.centre.z - real.z)
        let left = [true, false].map { place.room.intrusion(of: place.mesh(landmark.model(full: $0))) }
        XCTAssertTrue(built.contains(landmark.id))
        let rails = try XCTUnwrap(place.rails, "the drawn viaduct's rails under it")
        // The game's viaduct is higher than the real one: the station's
        // rails go up with it, 10 to 12 m over its foot.
        XCTAssertEqual(rails.drawn, 11.4, accuracy: 0.5)
        XCTAssertEqual(shift, 0, "on the real tracks, between the game's two")
        XCTAssertLessThan(place.share, 0.04)
        for cut in left { XCTAssertLessThan(cut, 0.01) }
        // What is cut is its platforms' edge along the trams; both
        // platforms, their roofs and the posts between them stay.
        let axis = 73.4 * Float.pi / 180
        for full in [true, false] {
            let whole = place.stood(landmark.model(full: full)), cut = place.mesh(landmark.model(full: full))
            for side: Float in [1, -1] {
                func area(_ mesh: Map3DMesh, _ colour: UInt32) -> Float {
                    var area: Float = 0
                    for at in stride(from: 0, to: mesh.indices.count, by: 3) {
                        let (a, b, c) = (mesh.vertices[Int(mesh.indices[at])], mesh.vertices[Int(mesh.indices[at + 1])], mesh.vertices[Int(mesh.indices[at + 2])])
                        let across = -((a.x + b.x + c.x) / 3 - real.x) * cos(axis) - ((a.z + b.z + c.z) / 3 - real.z) * sin(axis)
                        guard a.color == colour, across * side > 0 else { continue }
                        area += (Map3DPoint(b.x - a.x, b.y - a.y, b.z - a.z).cross(Map3DPoint(c.x - a.x, c.y - a.y, c.z - a.z))).length / 2
                    }
                    return area
                }
                for (name, colour, share) in [("platform", Map3DPalette.platform, Float(0.6)), ("roof", Map3DPalette.tymetroLilac, 0.99),
                                              ("posts", Map3DPalette.tankWhite, 0.9)] {
                    XCTAssertGreaterThan(area(cut, colour), area(whole, colour) * share, "\(name) \(side) \(full)")
                }
            }
        }

        let stop = try XCTUnwrap(world.stations.first { $0.name == "真愛碼頭" }?.id)
        let covered = probe.stationLandmarkSuppressions(snapshot, frame: frame, anchors: builder.stationPlatformAnchors(of: snapshot).middles)
        XCTAssertEqual(covered[stop], .elevated)
    }
}
