import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1203 (JP-KEI-CARS-1203): Japan's studio-modelled kei wagon and kei
/// truck (`jp-kei-cars-2026-12/revision-2/`), replacing the reverted decision
/// 1181 prototype.
final class Map3DJapanCarsTests: XCTestCase {
    /// Both kei vehicles match Japan's kei dimensions, stand on four wheels at
    /// z = 0, tint their bodies in the instance colour, light only head and tail
    /// lamps at night, and carry yellow kei plates at both ends.
    func testKeiVehiclesMatchRegulationsAndPalette() {
        let expectedTriangles: [Map3DStreetModel: Int] = [
            .keiWagon: 910,
            .keiTruck: 872,
        ]
        for model in Map3DJapanCars.models {
            let car = Map3DJapanCars.model(model)
            let size = Map3DJapanCars.size(model)
            XCTAssertEqual(car.name, model.modelName)
            XCTAssertEqual(car.triangleCount, expectedTriangles[model], "\(model) triangle count")
            XCTAssertEqual(car.maximum.x - car.minimum.x, size.length, accuracy: 0.02, "\(model) length")
            XCTAssertEqual(car.maximum.y - car.minimum.y, size.width, accuracy: 0.02, "\(model) width")
            XCTAssertEqual(car.maximum.z, size.height, accuracy: 0.02, "\(model) height")
            XCTAssertEqual(car.minimum.z, 0, accuracy: 0.01, "\(model) wheels on ground")
            XCTAssertEqual(car.minimum.x + car.maximum.x, 0, accuracy: 0.02, "\(model) centred along x")
            XCTAssertEqual(car.minimum.y + car.maximum.y, 0, accuracy: 0.02, "\(model) symmetric about y = 0")

            // Body takes instance tint (alpha 0) and forms a visible share of the shell.
            let paint = car.vertices.filter { $0.color >> 24 == 0 }
            XCTAssertGreaterThan(paint.count, car.vertices.count / 10, "\(model) tinted body")

            // Only headlamps (+x) and tail lamps (-x) glow at night.
            let lit = car.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(lit.isEmpty, "\(model) has night lamps")
            let allowedLampColours: Set<UInt32> = [Map3DPalette.tunnelLamp, Map3DPalette.containers[0]]
            XCTAssertTrue(lit.allSatisfy { allowedLampColours.contains($0.color) }, "\(model) only head/tail lamps glow")
            XCTAssertTrue(lit.contains { $0.color == Map3DPalette.tunnelLamp && $0.x > size.length / 2 - 0.35 }, "\(model) front headlamps")
            XCTAssertTrue(lit.contains { $0.color == Map3DPalette.containers[0] && $0.x < -size.length / 2 + 0.35 }, "\(model) rear tail lamps")

            // Blank yellow kei plates at front and rear, unlit.
            let plates = car.vertices.filter { $0.color == Map3DPalette.taipeiTempleRidgeGold }
            XCTAssertTrue(plates.contains { $0.x > size.length / 2 - 0.35 }, "\(model) front yellow plate")
            XCTAssertTrue(plates.contains { $0.x < -size.length / 2 + 0.35 }, "\(model) rear yellow plate")
            XCTAssertTrue(plates.allSatisfy { $0.layer != Map3DVertex.glowing }, "\(model) yellow plates do not glow")

            // Four wheels touching z = 0 in all four quadrants.
            let tyres = car.vertices.filter { $0.color == Map3DPalette.mtrCharcoal && $0.z < 0.05 }
            for (front, left) in [(true, true), (true, false), (false, true), (false, false)] {
                XCTAssertTrue(tyres.contains { ($0.x > 0) == front && ($0.y > 0) == left }, "\(model) wheel \(front) \(left)")
            }

            // Narrower and shorter than Taiwan's regular saloon.
            let sedan = Map3DTaiwanCars.model(.car)
            XCTAssertLessThan(car.maximum.x - car.minimum.x, sedan.maximum.x - sedan.minimum.x - 1.0, "\(model) shorter than sedan")
            XCTAssertLessThan(car.maximum.y - car.minimum.y, sedan.maximum.y - sedan.minimum.y - 0.2, "\(model) narrower than sedan")
            XCTAssertGreaterThan(car.maximum.z, sedan.maximum.z + 0.2, "\(model) taller than sedan")
        }
    }

    /// Both kei vehicles live in `Map3DModelPack.standard` with exact vertex counts.
    func testKeiVehiclesAreInStandardPack() throws {
        let pack = Map3DModelPack.standard
        for model in Map3DJapanCars.models {
            let index = try XCTUnwrap(pack.index(of: model.modelName), "\(model) missing from standard pack")
            XCTAssertEqual(pack.models[index].vertices.count, Map3DJapanCars.model(model).vertices.count, "\(model)")
            XCTAssertEqual(Map3DStreetLife.models[model], index, "\(model) indexed by Map3DStreetLife")
        }
    }

    private func vehicles(_ region: Map3DStreetRegion, scooters: Bool) throws -> [Map3DStreetLife.Vehicle] {
        var all: [Map3DStreetLife.Vehicle] = []
        let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(2_000, 0, 0)]))
        for seed in Int32(0)..<20 {
            let lane = Map3DStreetLife.Lane(path: path, half: 5, twoWay: true, speed: 11, perHundred: 6, scooters: scooters, seed: (seed &* 997, 3))
            for index in 0..<200 {
                all.append(Map3DStreetLife.vehicle(index, of: 200, lane: lane, direction: 1, spacing: 20, buses: false, besides: true,
                                                   region: region))
            }
        }
        return all
    }

    /// On the Kansai map's streets, 15 of the 94 vehicles that are neither
    /// scooters nor buses are kei wagons and 10 kei trucks (decision 2336;
    /// white/silver), with no Taiwan yellow taxis; other regions never
    /// spawn Japanese kei cars.
    func testJapaneseRoadMixAndRegionIsolation() throws {
        let white = Map3DStreetLife.carPaints[0]
        let silver = Map3DStreetLife.carPaints[2]
        let yellow = try XCTUnwrap(Map3DStreetLife.carPaints.last)

        for scooters in [false, true] {
            let sample = try vehicles(.japan, scooters: scooters)
            let cars = sample.filter { !$0.model.isScooter && !$0.model.isBus }
            let wagons = cars.filter { $0.model == .keiWagon }
            let trucks = cars.filter { $0.model == .keiTruck }
            XCTAssertEqual(Float(wagons.count) / Float(cars.count), 0.15 / 0.94, accuracy: 0.02, "keiWagon share (scooters \(scooters))")
            XCTAssertEqual(Float(trucks.count) / Float(cars.count), 0.10 / 0.94, accuracy: 0.02, "keiTruck share (scooters \(scooters))")
            XCTAssertFalse(cars.contains { $0.tint == yellow }, "no Taiwan yellow taxis in Japan")
            XCTAssertTrue(trucks.allSatisfy { $0.tint == white || $0.tint == silver }, "kei trucks in white or silver only")
            let whiteShare = Float(trucks.filter { $0.tint == white }.count) / Float(trucks.count)
            XCTAssertEqual(whiteShare, 0.80, accuracy: 0.06, "kei trucks mostly white")
        }

        for region in [Map3DStreetRegion.taiwan, .hongKong, .finland] {
            let sample = try vehicles(region, scooters: true)
            XCTAssertFalse(sample.contains { $0.model == .keiWagon || $0.model == .keiTruck }, "\(region) must not spawn Japanese kei cars")
        }
    }
}
