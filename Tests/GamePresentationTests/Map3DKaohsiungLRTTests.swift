import XCTest
@testable import GamePresentation

/// Decision 1132: the local studio's Kaohsiung light rail trains, CAF's
/// Urbos 3 (``Map3DKaohsiungCAF``) and Alstom's Citadis 305
/// (``Map3DKaohsiungCitadis``, revision-3's far version).
final class Map3DKaohsiungLRTTests: XCTestCase {
    static var trains: [(key: String, model: (Bool) -> Map3DModelPack.Model?, length: Float, triangles: (Int, Int))] { [
        (Map3DKaohsiungCAF.key, { Map3DKaohsiungCAF.model(far: $0) }, 34.166, (6_572, 3_128)),
        (Map3DKaohsiungCitadis.key, { Map3DKaohsiungCitadis.model(far: $0) }, 33.40, (5_984, 2_436)),
    ] }

    /// Each whole train decodes at its real size, its far version under
    /// half its triangles in the same box, and no triangle crosses the cut.
    func testTheStudioTrainsAreTheirRealSize() throws {
        for train in Self.trains {
            let near = try XCTUnwrap(train.model(false)), far = try XCTUnwrap(train.model(true))
            XCTAssertEqual(near.triangleCount, train.triangles.0, near.name)
            XCTAssertEqual(far.triangleCount, train.triangles.1, far.name)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount)
            XCTAssertEqual(near.maximum.x - near.minimum.x, train.length, accuracy: 0.01, near.name)
            XCTAssertEqual(near.maximum.y - near.minimum.y, 2.65, accuracy: 0.01, near.name)
            XCTAssertEqual(near.minimum.z, 0, accuracy: 0.001, near.name)
            // No overhead wire: the folded collector, not a raised pantograph, is its top.
            XCTAssertLessThanOrEqual(near.maximum.z, 3.61, near.name)
            for (a, b) in [(near.minimum, far.minimum), (near.maximum, far.maximum)] {
                XCTAssertEqual(a.x, b.x, accuracy: 0.001); XCTAssertEqual(a.y, b.y, accuracy: 0.001)
            }
            for start in stride(from: 0, to: near.vertices.count, by: 3) {
                let xs = near.vertices[start..<start + 3].map(\.x)
                XCTAssertFalse(xs.min()! < -0.001 && xs.max()! > 0.001, "\(near.name) crosses the cut")
            }
        }
    }

    /// Both fleets wear the line's deep pine green, near and far, and their
    /// faces tell them apart: the CAF's nose a green ring round a dark
    /// windscreen, the Citadis's front black from its sill to its roof.
    func testTheirPaintAndFaces() throws {
        for train in Self.trains {
            for far in [false, true] {
                let model = try XCTUnwrap(train.model(far))
                XCTAssertTrue(model.vertices.contains { $0.color == Map3DPalette.klrtGreen }, model.name)
            }
        }
        let caf = try XCTUnwrap(Map3DKaohsiungCAF.model())
        let nose = caf.vertices.filter { $0.x > caf.maximum.x - 0.8 && abs($0.y) < 1.0 && $0.z > 0.6 }
        XCTAssertTrue(nose.contains { $0.color == Map3DPalette.klrtGreen })
        XCTAssertTrue(nose.contains { $0.color == Map3DTrainStyle.glass })
        let citadis = try XCTUnwrap(Map3DKaohsiungCitadis.model())
        var face: [UInt32: Int] = [:]
        for v in citadis.vertices where v.x > citadis.maximum.x - 0.12 && abs(v.y) < 0.6 && v.z > 0.6 { face[v.color, default: 0] += 1 }
        XCTAssertGreaterThan(face[Map3DPalette.dark, default: 0] + face[Map3DTrainStyle.glass, default: 0],
                             face[Map3DPalette.tileWhite, default: 0])
    }

    /// The sets cut the train in two at its middle, each half its own
    /// length, the white headlamps lit only at the front and the red tail
    /// lamps only at the back.
    func testTheSetsAreTwoHalves() {
        for train in Self.trains {
            for set in [Map3DTrainSet.named(train.key), Map3DTrainSet.named(train.key + "Far")] {
                guard let set else { return XCTFail("\(train.key): no set") }
                let cars = set.build()
                guard let tail = cars.tail else { return XCTFail("\(set.key): no tail") }
                XCTAssertEqual(cars.head.minimum.x, 0, accuracy: 0.01, set.key)
                XCTAssertEqual(tail.maximum.x, 0, accuracy: 0.01, set.key)
                XCTAssertEqual(cars.head.maximum.x - cars.head.minimum.x + tail.maximum.x - tail.minimum.x,
                               train.length, accuracy: 0.05, set.key)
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

    /// The studies pack shows the two whole trains, near and far; the
    /// standard pack draws them only as their sets, and they replace
    /// neither the shared green tram nor the Kaohsiung metro.
    func testOnlyTheStudiesShowTheWholeTrains() throws {
        let standard = Map3DModelPack.standard
        XCTAssertFalse(standard.models.contains { $0.name.hasPrefix("klrt-") })
        XCTAssertEqual(Map3DModelPack.studies.models.filter { $0.name.hasPrefix("klrt-") }.count, 4)
        let unlocked = try XCTUnwrap(Map3DTrainSet.set(forKey: "greenTram", count: 2))
        XCTAssertEqual(unlocked.key, "fiveSectionLRT")
        XCTAssertEqual(Map3DTrainSet.set(forKey: "greenTram", count: 2, locked: TrainPack.sets)?.key, "greenTram")
        for id in ["set-greenTram-head", "set-fiveSectionLRT-head", "set-kaohsiung-head", "set-kaohsiungFar-head",
                   "set-klrtCAF-head", "set-klrtCAFFar-tail", "set-klrtCitadis-head", "set-klrtCitadisFar-tail"] {
            XCTAssertNotNil(standard.index(of: id), id)
        }
    }
}
