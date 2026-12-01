import GameCore
import XCTest
@testable import GamePresentation

/// Decision 921: Japan's traffic signal (``Map3DJapanSignal``), the studio's
/// revision-1 model, on Fukuoka's map in place of Taiwan's.
final class Map3DJapanSignalTests: XCTestCase {
    private typealias Unit = Map3DJapanSignal.Unit

    /// Each model decodes in the game's colours, its one lit light
    /// glowing and nothing else.
    func testEachModelLightsItsOwnLamp() throws {
        let lights = Map3DProp.signalLights
        for (unit, index) in zip(Unit.allCases, [0, 1, 2]) {
            let model = try XCTUnwrap(Map3DJapanSignal.model(unit), "\(unit)")
            XCTAssertEqual(model.triangleCount, 316, "\(unit)")
            XCTAssertTrue(model.vertices.allSatisfy { Map3DJapanSignal.meshPalette.contains($0.color) })
            let glowing = Set(model.vertices.filter { $0.layer == Map3DVertex.glowing }.map(\.color))
            XCTAssertEqual(glowing, [lights[index].lit], "\(unit)")
            for (other, light) in lights.enumerated() where other != index {
                XCTAssertTrue(model.vertices.contains { $0.color == light.unlit }, "\(unit)")
                XCTAssertFalse(model.vertices.contains { $0.color == light.lit }, "\(unit)")
            }
        }
        XCTAssertEqual(Map3DJapanSignal.drawn.map(\.name), Unit.allCases.map(\.rawValue))
    }

    /// The lights hang over the lanes at Taiwan's height, looking toward
    /// −x, on an arm reaching toward −y (right of the traffic, Japan keeps
    /// left): green next to the post, amber, red at the arm's end.
    func testTheLightsHangRightOfThePost() throws {
        let model = try XCTUnwrap(Map3DJapanSignal.model(.red))
        func middle(_ color: UInt32) throws -> Map3DPoint {
            let lens = model.vertices.filter { $0.color == color }
            XCTAssertFalse(lens.isEmpty)
            XCTAssertTrue(lens.allSatisfy { $0.nx < -0.9 })
            let n = Float(lens.count)
            return Map3DPoint(lens.map(\.x).reduce(0, +) / n, lens.map(\.y).reduce(0, +) / n, lens.map(\.z).reduce(0, +) / n)
        }
        let red = try middle(Map3DProp.signalLights[0].lit), green = try middle(Map3DProp.signalLights[2].unlit)
        XCTAssertEqual(red.z, 5.6, accuracy: 0.05)
        XCTAssertEqual(green.z, 5.6, accuracy: 0.05)
        XCTAssertLessThan(red.y, green.y)
        XCTAssertLessThan(green.y, -1.5)
        XCTAssertEqual(red.x, -0.10, accuracy: 0.02)
        XCTAssertLessThan(model.minimum.z, 0.01)
        XCTAssertEqual(model.maximum.z, 6.3, accuracy: 0.02)
        XCTAssertGreaterThan(model.maximum.y, -0.3)
    }

    /// The post and the arm are the galvanised grey all over, the head's
    /// body the pale grey and its front plate dark: each part takes its own
    /// colour.
    func testThePostAndTheArmAreOneGrey() throws {
        for unit in Unit.allCases {
            let model = try XCTUnwrap(Map3DJapanSignal.model(unit))
            // Three vertices a triangle, each with the triangle's colour.
            let triangles = stride(from: 0, to: model.vertices.count, by: 3).map { Array(model.vertices[$0..<$0 + 3]) }
            // The post and base flange below the head.
            let post = triangles.filter { $0.contains { $0.z < 5.3 } }
            // The horizontal arm and tie rod above the head.
            let arm = triangles.filter { $0.allSatisfy { $0.z > 5.85 && $0.y < -0.25 } }
            XCTAssertFalse(post.isEmpty, "\(unit)")
            XCTAssertFalse(arm.isEmpty, "\(unit)")
            XCTAssertEqual(Set((post + arm).map { $0[0].color }), [Map3DPalette.steel], "\(unit)")
            XCTAssertFalse(model.vertices.contains { $0.color == Map3DPalette.steel && $0.y < -1.9 && $0.z < 5.74 }, "\(unit): the head is pale grey and dark, not steel")
        }
    }

    /// Each light's hood clears its round lens and keeps pale grey outside,
    /// dark inside: no hood's wall cuts into a lens circle.
    func testTheHoodsClearTheRings() throws {
        let lights = Map3DProp.signalLights.flatMap { [$0.lit, $0.unlit] }
        for unit in Unit.allCases {
            let model = try XCTUnwrap(Map3DJapanSignal.model(unit))
            let triangles = stride(from: 0, to: model.vertices.count, by: 3).map { Array(model.vertices[$0..<$0 + 3]) }
            // Each lens's middle, across the head (y) and height (z).
            let lenses = triangles.filter { lights.contains($0[0].color) }
            var middles: [(y: Float, z: Float)] = []
            var lensRadius: Float = 0
            for colour in Set(lenses.map { $0[0].color }) {
                let verts = lenses.filter { $0[0].color == colour }.flatMap { $0 }
                let ys = verts.map(\.y), zs = verts.map(\.z)
                let cy = (ys.min()! + ys.max()!) / 2, cz = (zs.min()! + zs.max()!) / 2
                middles.append((cy, cz))
                for v in verts {
                    let dy = v.y - cy, dz = v.z - cz
                    lensRadius = max(lensRadius, (dy * dy + dz * dz).squareRoot())
                }
            }
            XCTAssertEqual(middles.count, 3, "\(unit)")
            func radius(_ v: Map3DVertex) -> Float {
                middles.map {
                    let dy = v.y - $0.y, dz = v.z - $0.z
                    return (dy * dy + dz * dz).squareRoot()
                }.min()!
            }
            // The hoods: protruding in front of the head's face (x < -0.105).
            let outerHoods = triangles.filter { $0[0].color == Map3DPalette.tankSteel && $0.contains { $0.x < -0.105 } }
            let innerHoods = triangles.filter { $0[0].color == Map3DPalette.dark && $0.contains { $0.x < -0.105 } }
            XCTAssertEqual(outerHoods.count, 36, "\(unit)")
            XCTAssertEqual(innerHoods.count, 30, "\(unit)")
            let hoodClearance = try XCTUnwrap((outerHoods + innerHoods).flatMap { $0 }.map(radius).min())
            XCTAssertGreaterThan(hoodClearance, lensRadius + 0.01, "\(unit)")
        }
    }

    /// The pack's signal models swap to Japan's lit as the clock says, red
    /// for red and amber together; Taiwan's stay Taiwan's.
    func testTheClockLightsJapansOwn() throws {
        let pack = Map3DModelPack.standard
        let models = try XCTUnwrap(Map3DSignalTiming.Models(pack: pack))
        let japan = try XCTUnwrap(models.japan)
        XCTAssertEqual(pack.models[japan.green].name, Map3DJapanSignal.placedName(.main))
        XCTAssertEqual(pack.models[japan.red].name, Map3DJapanSignal.placedName(.cross))
        XCTAssertEqual(Map3DJapanSignal.modelName(.redAmber), Unit.red.rawValue)
        XCTAssertEqual(models.model(japan.green, group: 0, clock: nil), japan.green)
        XCTAssertEqual(models.model(japan.red, group: 0, clock: nil), japan.red)
        XCTAssertEqual(models.model(models.green, group: 0, clock: nil), models.green)
        var shown = Set<Int>()
        for second in Int64(0)..<Map3DSignalTiming.cycle {
            let clock = Map3DSignalTiming.Clock(GameClock(now: GameTime(seconds: second), speed: .x1), region: .japan)
            shown.insert(models.model(japan.green, group: 0, clock: clock))
            shown.insert(models.model(japan.red, group: 0, clock: clock))
        }
        XCTAssertEqual(shown, [japan.red, japan.amber, japan.green])
        XCTAssertTrue(Map3DStreetRegion.japan.hasJapaneseSignals)
        XCTAssertFalse(Map3DStreetRegion.taiwan.hasJapaneseSignals)
        XCTAssertNotNil(Map3DScene.Builder.japanSignals[.main])
        XCTAssertNotNil(Map3DScene.Builder.japanSignals[.cross])
    }
}
