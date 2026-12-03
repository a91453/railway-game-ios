import XCTest
@testable import GamePresentation

/// Decision 1122: the local studio's Danhai and Ankeng light rail trains.
final class Map3DNewTaipeiLRTTests: XCTestCase {
    /// Each whole train decodes at its real size, its far version under
    /// half its triangles in the same box, and no triangle crosses the cut.
    func testTheStudioTrainsAreTheirRealSize() throws {
        for (model, triangles) in [(Map3DDanhaiLRT.model, (6_144, 2_692)), (Map3DAnkengLRT.model, (5_688, 2_588))] {
            let near = try XCTUnwrap(model(false)), far = try XCTUnwrap(model(true))
            XCTAssertEqual(near.triangleCount, triangles.0, near.name)
            XCTAssertEqual(far.triangleCount, triangles.1, far.name)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount)
            XCTAssertEqual(near.maximum.x - near.minimum.x, 34.45, accuracy: 0.01, near.name)
            XCTAssertEqual(near.maximum.y - near.minimum.y, 2.65, accuracy: 0.01, near.name)
            XCTAssertEqual(near.minimum.z, 0, accuracy: 0.001, near.name)
            for (a, b) in [(near.minimum, far.minimum), (near.maximum, far.maximum)] {
                XCTAssertEqual(a.x, b.x, accuracy: 0.001); XCTAssertEqual(a.y, b.y, accuracy: 0.001)
            }
            for start in stride(from: 0, to: near.vertices.count, by: 3) {
                let xs = near.vertices[start..<start + 3].map(\.x)
                XCTAssertFalse(xs.min()! < -0.001 && xs.max()! > 0.001, "\(near.name) crosses the cut")
            }
        }
    }

    /// The two lines' trains are told apart by their paint: Danhai's sea
    /// blue and wave band, Ankeng's gold.
    func testEachLineHasItsOwnPaint() throws {
        let danhai = Set(try XCTUnwrap(Map3DDanhaiLRT.model()).vertices.map(\.color))
        let ankeng = Set(try XCTUnwrap(Map3DAnkengLRT.model()).vertices.map(\.color))
        XCTAssertTrue(danhai.isSuperset(of: [Map3DPalette.water, Map3DPalette.danhaiWave]))
        XCTAssertFalse(danhai.contains(Map3DPalette.ankengGold))
        XCTAssertTrue(ankeng.contains(Map3DPalette.ankengGold))
        XCTAssertFalse(ankeng.contains(Map3DPalette.danhaiWave))
    }

    /// The sets cut the train in two at its middle, each half its own 17.2 m,
    /// the white headlamps lit only at the front and the red tail lamps only
    /// at the back.
    func testTheSetsAreTwoHalves() {
        for key in [Map3DDanhaiLRT.key, Map3DAnkengLRT.key] {
            for set in [Map3DTrainSet.named(key), Map3DTrainSet.named(key + "Far")] {
                guard let set else { return XCTFail("\(key): no set") }
                let cars = set.build()
                guard let tail = cars.tail else { return XCTFail("\(set.key): no tail") }
                XCTAssertEqual(cars.head.minimum.x, 0, accuracy: 0.01, set.key)
                XCTAssertEqual(tail.maximum.x, 0, accuracy: 0.01, set.key)
                XCTAssertEqual(cars.head.maximum.x - cars.head.minimum.x, 17.225, accuracy: 0.05, set.key)
                func lit(_ model: Map3DModelPack.Model, _ colour: UInt32) -> Bool {
                    model.vertices.contains { $0.layer == Map3DVertex.glowing && $0.color == colour }
                }
                XCTAssertTrue(lit(cars.head, Map3DPalette.tunnelLamp), set.key)
                XCTAssertFalse(lit(cars.head, Map3DPalette.lantern), set.key)
                XCTAssertTrue(lit(tail, Map3DPalette.lantern), set.key)
                XCTAssertFalse(lit(tail, Map3DPalette.tunnelLamp), set.key)
            }
        }
    }
}
