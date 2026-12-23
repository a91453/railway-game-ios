@testable import GamePresentation
import GameCore
import XCTest

/// Decision 1912: a railway level crossing's warning post, boom and relay
/// cabinet are the studio's `rail-crossing-signal-kit-2026-12`, each near
/// and from afar.
final class Map3DCrossingGateTests: XCTestCase {
    private typealias Gate = Map3DCrossingGate

    private func model(_ unit: Gate.Unit, far: Bool = false) throws -> Map3DModelPack.Model {
        try XCTUnwrap(Gate.model(unit, far: far), unit.rawValue)
    }

    /// Every model decodes at the studio's triangle counts, in the nine
    /// colours of the kit, all nine used.
    func testTheModelsDecode() throws {
        let counts: [Gate.Unit: (near: Int, far: Int)] = [.post: (1_044, 460), .boom: (316, 112), .relayBox: (172, 68)]
        var used = Set<UInt32>()
        for unit in Gate.Unit.allCases {
            for far in [false, true] {
                let model = try model(unit, far: far)
                XCTAssertEqual(model.triangleCount, far ? counts[unit]?.far : counts[unit]?.near, model.name)
                used.formUnion(model.vertices.map(\.color))
            }
        }
        XCTAssertEqual(Gate.encoded.count, 6, "no mesh left over")
        XCTAssertEqual(Set(Gate.meshPalette).count, 9)
        XCTAssertEqual(used, Set(Gate.meshPalette))
        // The look keeps its black and red.
        XCTAssertTrue(Map3DLook.functional.isSuperset(of: [Map3DScene.Builder.barrierRed, Map3DScene.Builder.barrierBlack]))
    }

    /// Their sizes in metres. The mesh is written in centimetres: read as
    /// millimetres, the default, a 4 m post would stand 0.4 m tall.
    func testTheirSizesAreInMetres() throws {
        XCTAssertEqual(Gate.perMetre, 100)
        for far in [false, true] {
            let post = try model(.post, far: far)
            XCTAssertEqual(post.maximum.z, 4.05, accuracy: 0.011)
            XCTAssertEqual(post.minimum.z, -0.15, accuracy: 0.001, "its foundation")
            let boom = try model(.boom, far: far)
            XCTAssertEqual(boom.maximum.x, 4, accuracy: 0.001)
            XCTAssertEqual(boom.minimum.x, -0.22, accuracy: 0.001, "its counterweight")
            let box = try model(.relayBox, far: far)
            XCTAssertEqual(box.maximum.x - box.minimum.x, 1.2, accuracy: 0.001)
            XCTAssertEqual(box.maximum.y - box.minimum.y, 0.7, accuracy: 0.001)
            XCTAssertEqual(box.maximum.z, 1.65, accuracy: 0.001)
            XCTAssertEqual(box.minimum.z, -0.15, accuracy: 0.001)
        }
    }

    /// From afar each has its near model's outline, so nothing jumps where
    /// one gives way to the other.
    func testTheFarModelsKeepTheOutline() throws {
        for unit in Gate.Unit.allCases {
            let near = try model(unit), far = try model(unit, far: true)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            for (a, b) in [(near.minimum, far.minimum), (near.maximum, far.maximum)] {
                XCTAssertEqual((a - b).length, 0, accuracy: 0.02, unit.rawValue)
            }
        }
    }

    /// The two red lamps are where the game flashes them: 6 cm before the
    /// lenses, on the side of the traffic coming.
    func testTheLampsFlashOnTheirLenses() throws {
        for far in [false, true] {
            let red = try model(.post, far: far).vertices.filter { $0.color == Map3DScene.Builder.barrierRed }
            for (lamp, left) in [(Gate.leftLamp, true), (Gate.rightLamp, false)] {
                let lens = red.filter { ($0.x < 0) == left }
                XCTAssertFalse(lens.isEmpty)
                func middle(_ value: (Map3DVertex) -> Float) -> Float { (lens.map(value).min()! + lens.map(value).max()!) / 2 }
                XCTAssertEqual(middle(\.x), lamp.x, accuracy: 0.011)
                XCTAssertEqual(middle(\.z), lamp.z, accuracy: 0.011)
                XCTAssertEqual(lens.map(\.y).max()! + 0.06, lamp.y, accuracy: 0.011)
            }
        }
    }

    /// Over every width of road that has a level crossing, the boom drawn
    /// as long as the road is wide keeps its counterweight, which grows
    /// with it, off the ground and off the post's foot (0.28 m tall) all
    /// the way up.
    func testTheCounterweightClearsTheGroundOnTheWidestRoad() throws {
        let widths = Map3DBaseMap.RoadKind.allCases.filter { $0 != .motorway }.map { $0.width(ramp: false) }
        XCTAssertEqual(widths.max(), 11)
        for far in [false, true] {
            let boom = try model(.boom, far: far)
            for width in widths {
                for step in 0...12 {
                    let m = Gate.boomTransform(at: .zero, reach: Map3DPoint(1, 0, 0), facing: Map3DPoint(0, 0, -1), closed: Float(step) / 12,
                                               stretch: max(3, width) / boom.maximum.x)
                    let lowest = boom.vertices.map { m[1] * $0.x + m[5] * $0.y + m[9] * $0.z + m[13] }.min()!
                    XCTAssertGreaterThan(lowest, 0.35, "\(width) m, \(step)/12")
                }
            }
        }
    }

    /// In the pack: the boom first, then its version from afar, the post's
    /// and the cabinet's; past ``Map3DCrossingGate/farDistance`` each gives
    /// way to its version from afar, and the cabinet, small, to nothing.
    func testEachGivesWayToItsVersionFromAfar() throws {
        XCTAssertEqual(Gate.drawn.map(\.name), ["crossing-boom", "crossing-boom-far", "crossing-post", "crossing-post-far",
                                                "crossing-relay-box", "crossing-relay-box-far"])
        let pack = Map3DModelPack(models: Gate.drawn), lod = Map3DPropLOD.Table(pack: pack)
        let near = Gate.farDistance, past = Gate.farDistance + 1
        for unit in [Gate.Unit.post, .relayBox] {
            let index = try XCTUnwrap(pack.index(of: unit.rawValue)), far = try XCTUnwrap(pack.index(of: unit.farName))
            XCTAssertEqual(lod.drawn(model: index, chunkDistance: near), index)
            XCTAssertEqual(lod.drawn(model: index, chunkDistance: past), far)
        }
        let box = try XCTUnwrap(pack.index(of: Gate.Unit.relayBox.rawValue)), post = try XCTUnwrap(pack.index(of: Gate.Unit.post.rawValue))
        XCTAssertNil(lod.drawn(model: box, chunkDistance: Map3DPropLOD.smallDistance + 1))
        XCTAssertNotNil(lod.drawn(model: post, chunkDistance: Map3DCrossingBooms.reach))
        XCTAssertEqual(Gate.boom(in: pack, distance: near)?.model, pack.index(of: "crossing-boom"))
        XCTAssertEqual(Gate.boom(in: pack, distance: past)?.model, pack.index(of: "crossing-boom-far"))
        XCTAssertNil(Gate.boom(in: Map3DModelPack(models: []), distance: 0))
    }

    /// In the scene: upright at its foot, its lamps towards the traffic
    /// coming.
    func testThePostStandsInTheScene() throws {
        let foot = Map3DPoint(10, 2, -5), reach = Map3DPoint(0, 0, 1), facing = Map3DPoint(1, 0, 0)
        let m = Map3DInstance.prop(0, at: foot, forward: reach, scale: 1, tint: 0).transform
        func placed(_ p: Map3DPoint) -> Map3DPoint {
            Map3DPoint(m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12], m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13],
                       m[2] * p.x + m[6] * p.y + m[10] * p.z + m[14])
        }
        for (lamp, left) in [(Gate.leftLamp, true), (Gate.rightLamp, false)] {
            XCTAssertEqual((placed(lamp) - Gate.lampPosition(at: foot, reach: reach, facing: facing, left: left)).length, 0, accuracy: 1e-4)
        }
        XCTAssertEqual(placed(Map3DPoint(0, 0, 4)).y, 6, accuracy: 1e-4)
    }
}
