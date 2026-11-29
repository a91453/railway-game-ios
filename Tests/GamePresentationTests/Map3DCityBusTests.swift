import Foundation
@testable import GamePresentation
import XCTest

/// The 3D map's city buses: the game's low-floor bus in the city's
/// paints (decision 317's later note of 2026-11-29, in place of the Meshy
/// model), lit at night; and where they run.
final class Map3DCityBusTests: XCTestCase {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The app bundles no Meshy bus any more; the art folder keeps the
    /// converted model as decision 317's record.
    func testTheAppBundlesNoMeshyBus() {
        let models = Self.root.appendingPathComponent("RailwayGameApp/Resources/Models")
        XCTAssertFalse(FileManager.default.fileExists(atPath: models.appendingPathComponent("city-bus.m3dmodel").path))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: Self.root.appendingPathComponent("docs/art/meshy-city-bus-2026-10-18/city-bus.m3dmodel").path))
    }

    /// The city bus is the low-floor bus, triangle for triangle, its
    /// stripes in the instance's colour (the low-floor bus of its own type
    /// keeps its fixed blue), lit at night, its wheels on the ground and
    /// its middle at the origin.
    func testTheCityBusIsTheLowFloorBusInTheCitysPaint() throws {
        let index = try XCTUnwrap(Map3DModelPack.standard.index(of: Map3DStreetModel.bus.modelName))
        let bus = Map3DModelPack.standard.models[index]
        let route = Map3DLowFloorBus.routeModel()
        XCTAssertEqual(bus.vertices, route.vertices)
        XCTAssertEqual(bus.length, Map3DLowFloorBus.length, accuracy: 0.2)
        XCTAssertEqual(bus.minimum.z, 0, accuracy: 0.01)
        XCTAssertEqual(bus.minimum.x + bus.maximum.x, 0, accuracy: 0.2)
        XCTAssertTrue(bus.vertices.contains(where: \.glows))
        XCTAssertTrue(bus.vertices.contains { $0.color >> 24 == 0 }, "its stripes take the instance's colour")
        XCTAssertFalse(Map3DLowFloorBus.model().vertices.contains { $0.color >> 24 == 0 }, "the low-floor type keeps its own blue")
        XCTAssertEqual(Map3DStreetModel.bus.half, Map3DLowFloorBus.length / 2)
    }

    /// A model with no height (only a floor, say) cannot be stretched to a
    /// vehicle (B6 of the #911–#944 review); the trucks', the cars' and
    /// the props' loaders ask before they do.
    func testAFlatModelCannotBeFitted() throws {
        let flat = Map3DModelFileTests.file([
            Map3DModelFileTests.Triangle(corners: [(-6, -1.25, 0), (6, -1.25, 0), (6, 1.25, 0)], colour: 0xFFF2_F3F1),
        ])
        XCTAssertFalse(Map3DCityBus.canFit(try Map3DModelFile(decoding: flat, named: "flat").model))
        let meshy = Self.root.appendingPathComponent("docs/art/meshy-city-bus-2026-10-18/city-bus.m3dmodel")
        XCTAssertTrue(Map3DCityBus.canFit(try Map3DModelFile(decoding: Data(contentsOf: meshy), named: "city-bus").model))
    }

    /// On a road buses run on, about one vehicle in twenty is a bus, in a
    /// bus's paint, and none comes within a bus's length and a car's of the
    /// next; a road they do not run on has none.
    func testBusesRunOnMainRoadsKeepingApart() throws {
        let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(2_000, 0, 0)]))
        let busIndices = Set(try Map3DStreetModel.taiwanBuses.map { try XCTUnwrap(Map3DStreetLife.models[$0]) })
        var life = Map3DStreetLife()
        life.lanes = [Map3DStreetLife.Lane(path: path, half: 6, twoWay: true, speed: 11, perHundred: 5, scooters: true, seed: (3, 4), buses: true)]
        var buses = 0, vehicles = 0
        for time in stride(from: 0.0, to: 600, by: 60) {
            let frame = life.frame(target: Map3DPoint(1_000, 0, 0), distance: 1_200, time: time, detail: .full, activity: .init())
            XCTAssertEqual(frame.buses, frame.instances.filter { busIndices.contains($0.model) }.count)
            XCTAssertLessThanOrEqual(frame.buses, Map3DStreetLife.mostBuses)
            buses += frame.buses
            vehicles += frame.vehicles
            for direction: Float in [1, -1] {
                let ahead = frame.instances.filter { $0.transform[0] * direction > 0.5 }.map { ($0.transform[12], busIndices.contains($0.model)) }
                    .sorted { $0.0 < $1.0 }
                for (a, b) in zip(ahead, ahead.dropFirst()) where a.1 || b.1 {
                    XCTAssertGreaterThan(b.0 - a.0, 8.3, "a bus's half and a car's")
                }
            }
            for bus in frame.instances where busIndices.contains(bus.model) {
                let paint = (UInt32((bus.stripe.0 * 255).rounded()), UInt32((bus.stripe.1 * 255).rounded()), UInt32((bus.stripe.2 * 255).rounded()))
                XCTAssertTrue(Map3DStreetLife.busPaints.contains { ($0 & 0xFF, $0 >> 8 & 0xFF, $0 >> 16 & 0xFF) == paint })
            }
        }
        XCTAssertGreaterThan(buses, 0)
        XCTAssertEqual(Double(buses) / Double(vehicles), Double(Map3DStreetLife.busShare), accuracy: 0.03)

        life.lanes = [Map3DStreetLife.Lane(path: path, half: 6, twoWay: true, speed: 11, perHundred: 5, scooters: true, seed: (3, 4))]
        let none = life.frame(target: Map3DPoint(1_000, 0, 0), distance: 1_200, time: 0, detail: .full, activity: .init())
        XCTAssertGreaterThan(none.vehicles, 50)
        XCTAssertEqual(none.buses, 0)
    }

    /// Buses run on the trunk, primary and secondary roads.
    /// Two buses one behind the other never overlap, even where the
    /// vehicles are only ``Map3DStreetLife/busSpacing`` apart: the longest
    /// bus, the coach, fits between their middles.
    func testTwoBusesNeverOverlap() throws {
        let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(2_000, 0, 0)]))
        let busIndices = Set(try Map3DStreetModel.taiwanBuses.map { try XCTUnwrap(Map3DStreetLife.models[$0]) })
        var pairs = 0
        // All on a lane move alike, so the gaps are a lane's draws, not
        // the time: many lanes, once each.
        for seed in Int32(0)..<300 {
            var life = Map3DStreetLife()
            life.lanes = [Map3DStreetLife.Lane(path: path, half: 6, twoWay: true, speed: 11, perHundred: 5.8, scooters: false,
                                               seed: (seed, 7), buses: true)]
            let frame = life.frame(target: Map3DPoint(1_000, 0, 0), distance: 1_200, time: 40, detail: .full, activity: .init())
            for direction: Float in [1, -1] {
                let buses = frame.instances.filter { $0.transform[0] * direction > 0.5 && busIndices.contains($0.model) }
                    .map { $0.transform[12] }.sorted()
                for (a, b) in zip(buses, buses.dropFirst()) {
                    pairs += 1
                    XCTAssertGreaterThan(b - a, Map3DCoachBus.length, "seed \(seed)")
                }
            }
        }
        XCTAssertGreaterThan(pairs, 0)
    }

    func testTheRoadsBusesRunOn() {
        XCTAssertEqual(Map3DScene.Builder.busRoutes, [.trunk, .primary, .secondary])
    }
}
