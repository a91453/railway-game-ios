import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1898: the studio's old Kaohsiung station on the south plaza of
/// Kaohsiung Main Station, in place of decision 431's boxes: the model as it
/// was passed, where the real one stands, clear of the new station's canopy
/// (decision 2003) and towers, the roads and the buildings.
/// (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets.)
final class Map3DKaohsiungOldStationTests: XCTestCase {
    private static let landmark = Map3DKaohsiungOldStation.registration
    private static let main = Map3DTaipeiLandmark.kaohsiungMainStation
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    func testTheModelIsTheStudios() throws {
        let landmark = Self.landmark
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.id, "tw-kaohsiung-old-station")
        XCTAssertEqual(Set(landmark.palette).count, 13, "the studio's thirteen materials keep apart")
        for (full, triangles) in [(true, 3_188), (false, 1_384)] {
            let model = landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(landmark.palette), "\(full)")
            XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.z).max()), 15.96, accuracy: 0.001)
            // The windows alone are glass, all upright.
            let glass = model.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
            XCTAssertEqual(glass.count, model.vertices.filter { $0.color == Map3DPalette.tymetroHardware }.count)
            XCTAssertFalse(glass.isEmpty)
            XCTAssertTrue(glass.allSatisfy { abs($0.nz) < 0.001 })
            // Decision 2242: the cornices are floodlit, the rest plain.
            XCTAssertTrue(model.vertices.allSatisfy { [Map3DVertex.plain, Map3DVertex.curtainGlass, Map3DVertex.floodlit].contains($0.layer) })
            // Its porch to the south, the way the real one faces: the front
            // steps reach further from the crown roof than the back wall.
            let finial = try XCTUnwrap(model.vertices.max { $0.z < $1.z })
            let ys = model.vertices.map(\.y)
            XCTAssertGreaterThan(finial.y - ys.min()!, ys.max()! - finial.y)
        }
    }

    /// The new station's canopy (decision 2003: lower than the old station's
    /// ridge, so beside it, never over it) and its two towers keep clear of
    /// where it stands, close by and far off.
    func testTheNewStationKeepsClearOfIt() throws {
        let canopy = Map3DKaohsiungNewStation.registration
        for full in [true, false] {
            let beside = try keepsClear(of: canopy.model(full: full), latitude: canopy.latitude, longitude: canopy.longitude,
                                        name: "the canopy \(full)", full: full)
            XCTAssertGreaterThan(beside, 0, "the canopy runs past its north side")
            _ = try keepsClear(of: Self.main.model(full: full), latitude: Self.main.latitude, longitude: Self.main.longitude,
                               name: "the towers \(full)", full: full)
        }
    }

    /// `new`, standing at `latitude` and `longitude`, has nothing within 3 m
    /// of the old station's plan: how many of its points near it were asked.
    private func keepsClear(of new: LandmarkMesh, latitude: Double, longitude: Double, name: String, full: Bool) throws -> Int {
        let metresEast = 111_320 * cos(Self.landmark.latitude * .pi / 180)
        let east = Float((Self.landmark.longitude - longitude) * metresEast)
        let north = Float((Self.landmark.latitude - latitude) * 110_740)
        XCTAssertEqual(east, -5.1, accuracy: 0.1)
        XCTAssertEqual(north, -125.05, accuracy: 0.05)
        let old = Self.landmark.model(full: full)
        let hull = LandmarkMesh.convexHull(old.vertices.map { (x: $0.x + east, y: $0.y + north) })
        // Its plan grown by 3 m, against every triangle of the new one.
        let grown: [LandmarkMesh.P2] = hull.map { p in
            let dx: Float = p.x - east, dy: Float = p.y - north
            let share: Float = 1 + 3 / hypot(dx, dy)
            return (x: east + dx * share, y: north + dy * share)
        }
        var samples: [LandmarkMesh.P2] = []
        for at in stride(from: 0, to: new.indices.count, by: 3) {
            let (a, b, c) = (new.vertices[Int(new.indices[at])], new.vertices[Int(new.indices[at + 1])], new.vertices[Int(new.indices[at + 2])])
            guard min(a.y, b.y, c.y) < north + 25, max(a.y, b.y, c.y) > north - 25,
                  min(a.x, b.x, c.x) < east + 40, max(a.x, b.x, c.x) > east - 40 else { continue }
            for i in 0...20 {
                for j in 0...(20 - i) {
                    let u = Float(i) / 20, v = Float(j) / 20
                    let x: Float = a.x + (b.x - a.x) * u + (c.x - a.x) * v
                    let y: Float = a.y + (b.y - a.y) * u + (c.y - a.y) * v
                    samples.append((x: x, y: y))
                }
            }
        }
        XCTAssertFalse(samples.contains { LandmarkMesh.contains(grown, $0) }, "\(name) reaches into the old one's place")
        return samples.count
    }

    /// On the Taiwan map: both stations stand, 125 m apart as surveyed; the
    /// old one on the highest ground under its foot, its stone base down to
    /// the lowest; the real building it is made from is not drawn again and
    /// its neighbours are; no road runs through it; a track on the ground
    /// there takes its place, one in a tunnel does not.
    func testOnTheMap() throws {
        let landmark = Self.landmark
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude,
                                                                            longitude: landmark.longitude, half: 300)
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let mainAt = frame.worldPosition(latitude: Self.main.latitude, longitude: Self.main.longitude)
        XCTAssertEqual((at.x - mainAt.x) / Self.metre, -5.119, accuracy: 1)
        XCTAssertEqual(-(at.y - mainAt.y) / Self.metre, -125.058, accuracy: 1)
        let empty = builder
        XCTAssertNotNil(builder.addTaipeiLandmarks(frame: frame)[Self.main])
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id))

        let foot = try XCTUnwrap(landmark.model(full: true).footOutline())
        let heights = LandmarkMesh.plinthSamples(foot.ring, step: 2).map { builder.drawnGround(x: $0.x, z: -$0.y) }
        let high = try XCTUnwrap(heights.max()), low = try XCTUnwrap(heights.min())
        XCTAssertEqual(try XCTUnwrap(builder.state.landmarks.placedGround[landmark.id]), high, accuracy: 0.01)
        XCTAssertLessThan(high - low, LandmarkMesh.plinthMost)
        print("KAOHSIUNG-OLD-STATION ground \(low)-\(high) m")

        let base = Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        XCTAssertFalse(map.roads.isEmpty)
        for road in map.roads where road.bridgeLevel == 0 {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                for step in 0...20 {
                    let share = Double(step) / 20
                    let x = Double(a.x) + (Double(b.x) - Double(a.x)) * share, z = Double(a.z) + (Double(b.z) - Double(a.z)) * share
                    XCTAssertFalse(LandmarkMesh.contains(foot.ring, (x: Float(x), y: Float(-z))), "a road through it at \(x), \(z)")
                }
            }
        }

        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        var hidden = 0, kept = 0
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let ring = building.rings.first, !ring.isEmpty else { continue }
            let points = ring.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let sum = points.reduce(Map3DPoint.zero) { $0 + $1 }
            let middle = sum * (1 / Float(points.count))
            guard hypot(middle.x, middle.z) < 120 else { continue }
            if builder.underLandmark(middle) || builder.underLandmark(outline: points) { hidden += 1 } else { kept += 1 }
        }
        print("KAOHSIUNG-OLD-STATION footprints within 120 m: \(hidden) hidden, \(kept) kept")
        XCTAssertEqual(hidden, 5, "its own outline, the new station's canopy, lift and two towers, and no neighbour's")
        XCTAssertGreaterThanOrEqual(kept, 5)

        let line = stride(from: Float(-140), through: 140, by: 4).map { Map3DPoint($0, 0, 0) }
        var tunnel = empty, track = empty
        tunnel.state.track.trackLines = [(line, .tunnel)]
        track.state.track.trackLines = [(line, .surface)]
        XCTAssertTrue(tunnel.addHongKongLandmarks(frame: frame).contains(landmark.id))
        XCTAssertFalse(track.addHongKongLandmarks(frame: frame).contains(landmark.id))
    }
}
