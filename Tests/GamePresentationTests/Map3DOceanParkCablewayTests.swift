import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1109: Ocean Park's five landmarks stand on Hong Kong's map, and
/// its cable car's towers, rope and cabins between its two stations.
final class Map3DOceanParkCablewayTests: XCTestCase {
    typealias Cableway = Map3DOceanParkCableway

    /// The towers the studio's 20 m one makes: as tall as asked, the rope
    /// ``Map3DOceanParkCableway/ropeUnderTop`` under the top, the head the
    /// same size at every height.
    func testTheTowersComeInEveryHeight() throws {
        for height in Cableway.towerHeights {
            for far in [false, true] {
                let model = try XCTUnwrap(Cableway.towerModel(height: height, far: far), "\(height) \(far)")
                let zs = model.vertices.map(\.z)
                XCTAssertEqual(zs.max()!, height, accuracy: 0.02, "\(height) far \(far)")
                XCTAssertEqual(zs.min()!, 0, accuracy: 0.02)
                XCTAssertEqual(model.triangleCount, far ? 276 : 588)
            }
        }
        for roof in Cableway.roofs.indices {
            let cabin = try XCTUnwrap(Cableway.cabinModel(roof))
            XCTAssertEqual(cabin.triangleCount, 280)
            // Hung from its clamp at its origin.
            XCTAssertEqual(cabin.vertices.map(\.z).max()!, 0, accuracy: 0.02)
            XCTAssertTrue(cabin.vertices.contains { $0.color == Cableway.roofs[roof].colour })
        }
    }

    /// On ground that rises in a ridge between the stations, the towers
    /// rise with it and the rope keeps its clearance; the loop is closed,
    /// in short pieces, and the cabins ride it.
    func testTheRopeClearsTheGround() throws {
        let lower = Map3DPoint(0, 8, 0), upper = Map3DPoint(-400, 208, -1400)
        func ground(_ x: Float, _ z: Float) -> Float {
            // Up the line from 0 to 200 m, with a 30 m ridge half way.
            let share = min(max(-z / 1400, 0), 1)
            return 200 * share + 30 * max(0, 1 - abs(share - 0.5) * 10)
        }
        let laid = try XCTUnwrap(Cableway.laid(lower: lower, upper: upper, ground: ground))
        XCTAssertEqual(laid.towers.count, Cableway.towerMetres.count)
        XCTAssertTrue(laid.towers.allSatisfy { Cableway.towerHeights.contains($0.height) })
        XCTAssertGreaterThan(laid.towers.map(\.height).max()!, Cableway.towerHeights.first!, "a tower raised for the ridge")
        for (i, point) in laid.loop.enumerated() {
            let next = laid.loop[(i + 1) % laid.loop.count]
            XCTAssertLessThanOrEqual((next - point).length, Cableway.ropePiece + 2, "piece \(i)")
            let fromStation = min(Map3DPoint(point.x - lower.x, 0, point.z - lower.z).length,
                                  Map3DPoint(point.x - upper.x, 0, point.z - upper.z).length)
            guard fromStation > Cableway.stationReach + 5 else { continue }
            XCTAssertGreaterThanOrEqual(point.y - ground(point.x, point.z), Cableway.clearance - 0.5, "point \(i)")
        }
        // Up and down the hill and round the two wheels, a little more
        // where the rope rises over the ridge and sags.
        XCTAssertEqual(laid.length, 2 * (upper - lower).length + 2 * Float.pi * Cableway.wheelRadius, accuracy: 40)
        // Each cabin's clamp on the rope, its arm away from the middle.
        let start = laid.point(at: 0)
        XCTAssertEqual(start.point.x, laid.loop[0].x, accuracy: 0.001)
        XCTAssertEqual(laid.point(at: laid.length - 0.001).point.x, laid.loop[0].x, accuracy: 0.5)
    }

    /// On Hong Kong's map: the five landmarks (the stations two) stand,
    /// and the cable car between the stations; seen from above its middle,
    /// its towers, rope and at most ``Map3DOceanParkCableway/mostCabins``
    /// cabins, which move with the clock and not with Reduce Motion's.
    func testItStandsOnHongKongsMap() throws {
        let ground = try HongKongBaseMapTests.ground()
        let heights = try XCTUnwrap(ground.heights)
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let lower = Map3DOceanParkCableStationLower.registration, upper = Map3DOceanParkCableStationUpper.registration
        let a = frame.worldPosition(latitude: lower.latitude, longitude: lower.longitude)
        let b = frame.worldPosition(latitude: upper.latitude, longitude: upper.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 1_100 * metre
        let middle = ((a.x + b.x) / 2, (a.y + b.y) / 2)
        let region = WorldRegion(minX: middle.0 - reach, minY: middle.1 - reach, maxX: middle.0 + reach, maxY: middle.1 + reach)
        var builder = Map3DScene.Builder(originX: middle.0, originY: middle.1, region: region, world: world, heights: heights)
        let built = builder.addHongKongLandmarks(frame: frame)
        let ids = [Map3DOceanParkTower.registration, Map3DOceanParkAquarium.registration, Map3DOceanParkCoaster.registration,
                   Map3DOceanParkWheel.registration, lower, upper].map(\.id)
        XCTAssertTrue(Set(ids).isSubset(of: built), "\(Set(ids).subtracting(built))")
        // The wheel's ring and its 20 cabins turn where its stand is
        // (decision 1110).
        let wheel = Map3DOceanParkWheel.registration
        XCTAssertEqual(wheel.turning.count, 1 + Map3DOceanParkWheelRotor.cabins.count)
        XCTAssertTrue(builder.state.turning.placements.contains { $0.landmark == wheel.id })
        let laid = builder.addOceanParkCableway(frame: frame)
        XCTAssertFalse(laid.isEmpty)
        XCTAssertEqual(laid.towers.count, Cableway.towerMetres.count)
        // The rope at each station on its wheel, over its foot.
        let ends = [lower, upper].map { station -> Map3DPoint in
            let place = frame.worldPosition(latitude: station.latitude, longitude: station.longitude)
            return builder.point(x: place.x, y: place.y, height: 0)
        }
        for (end, station) in zip(ends, [lower, upper]) {
            let ground = try XCTUnwrap(builder.state.landmarks.placedGround[station.id])
            let nearest = laid.loop.min { ($0 - end).length < ($1 - end).length }!
            XCTAssertEqual(nearest.y, ground + Cableway.stationRope, accuracy: 0.5, station.id)
        }
        // The Summit some 200 m over the Waterfront.
        XCTAssertGreaterThan(laid.loop.map(\.y).max()! - laid.loop.map(\.y).min()!, 120)
        let pack = Map3DModelPack.standard
        let eye = Map3DPoint((ends[0].x + ends[1].x) / 2, 300, (ends[0].z + ends[1].z) / 2)
        var still = Map3DTrains.Frame(), later = Map3DTrains.Frame()
        laid.add(to: &still, pack: pack, eye: eye, second: 0)
        laid.add(to: &later, pack: pack, eye: eye, second: 4)
        let cabins = Set(Cableway.roofs.indices.compactMap { pack.index(of: Cableway.cabinName($0)) })
        let towers = Set(Cableway.towerHeights.flatMap { h in [false, true].compactMap { pack.index(of: Cableway.towerName(height: h, far: $0)) } })
        let rope = try XCTUnwrap(pack.index(of: "cablecar-rope"))
        let count = { (frame: Map3DTrains.Frame, models: Set<Int>) in frame.instances.filter { models.contains($0.model) }.count }
        XCTAssertEqual(count(still, towers), laid.towers.count)
        XCTAssertGreaterThan(count(still, [rope]), 100)
        XCTAssertGreaterThan(count(still, cabins), 20)
        XCTAssertLessThanOrEqual(count(still, cabins), Cableway.mostCabins)
        let placed = { (frame: Map3DTrains.Frame) in frame.instances.filter { cabins.contains($0.model) }.map { $0.transform[12] } }
        XCTAssertNotEqual(placed(still), placed(later), "the cabins move")
        var again = Map3DTrains.Frame()
        laid.add(to: &again, pack: pack, eye: eye, second: 0)
        XCTAssertEqual(placed(still), placed(again))
    }
}
