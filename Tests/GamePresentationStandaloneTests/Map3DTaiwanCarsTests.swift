import Foundation
@testable import GamePresentation
import XCTest

/// Decision 838 / 1084: Taiwan's saloon, SUV, van and yellow taxi, from
/// the Kenney Car Kit (`tools/tw-cars/`), as palette-indexed Swift meshes.
final class Map3DTaiwanCarsTests: XCTestCase {
    /// Each is its real car's size on its wheels, painted in the
    /// instance's colour, its lamps lit at night, with glass and wheels of
    /// its own, and half the triangles of Hong Kong's taxi or fewer.
    func testTheCarsAreTheirRealSizeAndPainted() {
        let taxi = Map3DHongKongVehicles.rawMesh(.taxi)
        for model in Map3DTaiwanCars.models {
            let car = Map3DTaiwanCars.model(model), size = Map3DTaiwanCars.size(model)
            XCTAssertEqual(car.name, model.modelName)
            XCTAssertEqual(car.maximum.x - car.minimum.x, size.length, accuracy: 0.02, "\(model) length")
            XCTAssertEqual(car.maximum.y - car.minimum.y, size.width, accuracy: 0.05, "\(model) width")
            XCTAssertEqual(car.maximum.z, size.height, accuracy: 0.05, "\(model) height")
            XCTAssertEqual(car.minimum.z, 0, accuracy: 0.01, "\(model) on the ground")
            XCTAssertGreaterThan(car.triangleCount, 800, "\(model): a car, not decision 259's box")
            XCTAssertLessThan(car.triangleCount * 3, taxi.triangleCount * 2, "\(model): well under Hong Kong's taxi")
            // The body takes the instance's paint, and it is most of what
            // is seen from above.
            let paint = car.vertices.filter { $0.color >> 24 == 0 }
            XCTAssertGreaterThan(paint.count, car.vertices.count / 10, "\(model) paint")
            // Head lamps at the front and tail lamps at the back, lit.
            let lit = car.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertTrue(lit.contains { $0.color == Map3DStreetModel.headlamp && $0.x > size.length / 2 - 0.3 }, "\(model) head lamps")
            XCTAssertTrue(lit.contains { $0.color == Map3DStreetModel.tailLamp && $0.x < -size.length / 2 + 0.3 }, "\(model) tail lamps")
            // The cabin's side glass runs most of its length (the box's
            // wedge, and the kit's door pane, did not).
            let glass = car.vertices.filter { $0.color == Map3DStreetModel.glass && abs($0.y) > size.width / 2 - 0.35 }
            let reach = (glass.map(\.x).max() ?? 0) - (glass.map(\.x).min() ?? 0)
            XCTAssertGreaterThan(reach, size.length * 0.4, "\(model) side glass")
            // Four wheels standing out of the body: tyre on the ground at
            // both ends and both sides.
            let tyres = car.vertices.filter { $0.color == Map3DStreetModel.tyre && $0.z < 0.05 }
            for (front, left) in [(true, true), (true, false), (false, true), (false, false)] {
                XCTAssertTrue(tyres.contains { ($0.x > 0) == front && ($0.y > 0) == left }, "\(model) wheel \(front) \(left)")
            }
        }
        // Only the taxi has a lit sign on its roof, above the saloon's.
        let sign = Map3DTaiwanCars.model(.yellowTaxi).vertices.filter { $0.layer == Map3DVertex.glowing && $0.z > 1.5 }
        XCTAssertFalse(sign.isEmpty)
        XCTAssertTrue(sign.allSatisfy { $0.color == Map3DHongKongVehicles.roofSign })
        XCTAssertFalse(Map3DTaiwanCars.model(.car).vertices.contains { $0.z > 1.5 })
        // The SUV and the van stand taller than the saloon.
        XCTAssertGreaterThan(Map3DTaiwanCars.model(.suv).maximum.z, Map3DTaiwanCars.model(.car).maximum.z + 0.1)
        XCTAssertGreaterThan(Map3DTaiwanCars.model(.van).maximum.z, Map3DTaiwanCars.model(.suv).maximum.z + 0.1)
    }

    /// All four cars live directly in `Map3DModelPack.standard` at their
    /// expected places.
    func testTheCarsAreInTheStandardPack() throws {
        let standard = Map3DModelPack.standard
        for model in Map3DTaiwanCars.models {
            let index = try XCTUnwrap(standard.index(of: model.modelName))
            XCTAssertEqual(standard.models[index].vertices.count, Map3DTaiwanCars.model(model).vertices.count, "\(model)")
        }
        // The SUV and the taxi sit right after Santa's sleigh,
        // before the route bus (decision 840: the reindeer between them;
        // decision 846: then the pedestrian signals with no countdown).
        let sleigh = try XCTUnwrap(standard.index(of: SantaFlight.Model.name))
        XCTAssertEqual(standard.index(of: Map3DStreetModel.suv.modelName), sleigh + 1)
        XCTAssertEqual(standard.index(of: Map3DStreetModel.yellowTaxi.modelName), sleigh + 2)
        let betweenCounts: [Int] = [
            Map3DReindeerHerd.drawn.count,
            Map3DPedestrianSignal.plainDrawn.count,
            Map3DFinlandStreet.Unit.allCases.count,
            Map3DYellowTit.drawn.count,
            Map3DJapanSignal.Unit.allCases.count,
            Map3DJapanStreet.Unit.allCases.count,
            Map3DBicycle.Unit.allCases.count,
            Map3DPedestrian.drawn.count,
            Map3DCrossingGate.drawn.count,
            Map3DBikeParking.Unit.allCases.count,
            Map3DPedestrian.secondDrawn.count,
            Map3DOceanParkCableway.drawn.count,
            Map3DTurningRides.drawn.count,
            Map3DTracksideMicroAnim.drawn.count,
            Map3DWaterfowl.drawn.count,
            Map3DJapanCars.drawn.count,
            Map3DNatureTrees.drawn.count,
            Map3DBusRegistry.drawn.count,
        ]
        let between = betweenCounts.reduce(0, +)
        XCTAssertEqual(standard.models[sleigh + 3 + between].name, Map3DLowFloorBus.routeModel().name)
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

    /// Saloons, SUVs and vans 17, 13 and 7 of the traffic outside Taipei
    /// (decision 2336; 45, 40 and 15 in a hundred cars before); every car
    /// in the taxis' yellow a taxi with its sign, in Taiwan only.
    func testTaiwansCarsAreSaloonsSUVsVansAndYellowTaxis() throws {
        let yellow = try XCTUnwrap(Map3DStreetLife.carPaints.last)
        for scooters in [false, true] {
            let cars = try vehicles(.taiwan, scooters: scooters).filter { !$0.model.isScooter && !$0.model.isBus && $0.kind != .heavyTruck }
            let taxis = cars.filter { $0.model == .yellowTaxi }
            XCTAssertTrue(taxis.allSatisfy { $0.tint == yellow })
            XCTAssertFalse(cars.contains { $0.model != .yellowTaxi && $0.tint == yellow }, "a yellow car is a taxi")
            // Decision 2313: outside Taipei City, 2% of the traffic.
            XCTAssertEqual(Float(taxis.count) / Float(cars.count), 2.0 / 39, accuracy: 0.015)
            let private_ = cars.filter { $0.model != .yellowTaxi }
            let share = { (model: Map3DStreetModel) in Float(private_.filter { $0.model == model }.count) / Float(private_.count) }
            XCTAssertEqual(share(.car), 17.0 / 37, accuracy: 0.05, "scooters \(scooters)")
            XCTAssertEqual(share(.suv), 13.0 / 37, accuracy: 0.05, "scooters \(scooters)")
            XCTAssertEqual(share(.van), 7.0 / 37, accuracy: 0.04, "scooters \(scooters)")
        }
        // Decision 2313: Finland's taxis are the same saloon, never yellow.
        XCTAssertFalse(try vehicles(.hongKong, scooters: true).contains { $0.model == .yellowTaxi })
        XCTAssertFalse(try vehicles(.finland, scooters: true).contains { $0.tint == yellow })
        XCTAssertTrue(try vehicles(.finland, scooters: false).contains { $0.model == .suv })
    }
}
