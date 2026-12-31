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

    /// The studio's own three, decoded from its meshes; the posts of
    /// decision 1936 are below.
    private static let studio: [Gate.Unit] = [.boom, .post, .relayBox]

    /// Every model decodes at the studio's triangle counts, in the nine
    /// colours of the kit, all nine used.
    func testTheModelsDecode() throws {
        let counts: [Gate.Unit: (near: Int, far: Int)] = [.post: (1_044, 460), .boom: (316, 112), .relayBox: (172, 68)]
        var used = Set<UInt32>()
        for unit in Self.studio {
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
                XCTAssertEqual((a - b).length, 0, accuracy: 0.021, unit.rawValue)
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
                                                "crossing-relay-box", "crossing-relay-box-far", "crossing-post-taiwan", "crossing-post-taiwan-far",
                                                "crossing-post-finland", "crossing-post-finland-far", "crossing-boom-taiwan", "crossing-boom-taiwan-far",
                                                "crossing-boom-finland", "crossing-boom-finland-far", "crossing-sign-taiwan", "crossing-sign-taiwan-far"])
        let pack = Map3DModelPack(models: Gate.drawn), lod = Map3DPropLOD.Table(pack: pack)
        let near = Gate.farDistance, past = Gate.farDistance + 1
        for unit in Gate.standing {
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

    // MARK: Decision 1936: whose crossing it is

    /// Each region its own post; Japan's is the studio's as it was.
    func testEachRegionHasItsOwnPost() throws {
        XCTAssertEqual(Gate.Unit.post(in: .japan), .post)
        XCTAssertEqual(Gate.Unit.post(in: .taiwan), .taiwanPost)
        XCTAssertEqual(Gate.Unit.post(in: .finland), .finlandPost)
        XCTAssertEqual(Set(Gate.standing.compactMap { Map3DScene.Builder.crossingGateModels[$0] }), Map3DScene.Builder.standsByTheTrack)
        XCTAssertEqual(Map3DScene.Builder.standsByTheTrack.count, 5)
        let pack = Map3DModelPack(models: Gate.drawn)
        for (region, name) in [(Map3DStreetRegion.japan, "crossing-boom"), (.taiwan, "crossing-boom-taiwan"), (.finland, "crossing-boom-finland")] {
            XCTAssertEqual(Gate.boom(in: pack, distance: 0, region: region)?.model, pack.index(of: name))
            XCTAssertEqual(Gate.boom(in: pack, distance: Gate.farDistance + 1, region: region)?.model, pack.index(of: name + "-far"))
            XCTAssertEqual(try XCTUnwrap(Gate.boom(in: pack, distance: 0, region: region)).length, 4, accuracy: 0.001)
        }
    }

    /// The colours of `model`'s crossbuck: what looks at the traffic in the
    /// cross's place, off the pole in the middle.
    private func crossbuck(_ model: Map3DModelPack.Model, middle: Float) -> Set<UInt32> {
        Set(model.vertices.filter { abs($0.z - middle) < 0.32 && abs($0.x) > 0.13 }.map(\.color))
    }

    /// How many of `model`'s triangles have every corner in `part`.
    private func triangles(_ model: Map3DModelPack.Model, _ part: (Map3DVertex) -> Bool) -> Int {
        stride(from: 0, to: model.vertices.count, by: 3).filter { model.vertices[$0..<$0 + 3].allSatisfy(part) }.count
    }

    /// Taiwan's: the studio's post, its bands orange and black and its cross
    /// yellow and black as it was (photographs at Yuanlin, Xinying and
    /// Tainan), the same shape.
    func testTaiwansPostHasOrangeBands() throws {
        typealias B = Map3DScene.Builder
        for far in [false, true] {
            let japan = try model(.post, far: far), taiwan = try model(.taiwanPost, far: far)
            XCTAssertEqual(triangles(japan, Gate.isCrossbuck), 108, "the whole cross and nothing else")
            XCTAssertEqual(taiwan.vertices.map(\.position), japan.vertices.map(\.position))
            XCTAssertEqual(crossbuck(taiwan, middle: 3.47), [B.barrierYellow, B.barrierBlack])
            XCTAssertEqual(Set(taiwan.vertices.filter { $0.color == B.barrierYellow }.map { $0.z > 3.1 }), [true], "no yellow under the cross")
            XCTAssertTrue(taiwan.vertices.contains { $0.color == Gate.postOrange })
        }
        // The look keeps the bands' orange, as it keeps Japan's yellow.
        let drawn = try XCTUnwrap(Gate.drawn.first { $0.name == Gate.Unit.taiwanPost.rawValue })
        XCTAssertTrue(drawn.vertices.contains { $0.color == Gate.postOrange })
    }

    /// The sign beside it: a white cross edged red over a chevron the same
    /// and a blank plate, no more than some 110 triangles, no taller than
    /// its pole nor wider than the room it is given.
    func testTaiwansSignIsWhiteEdgedRed() throws {
        typealias B = Map3DScene.Builder
        for far in [false, true] {
            let sign = try model(.taiwanSign, far: far)
            XCTAssertLessThanOrEqual(sign.triangleCount, far ? 50 : 110)
            XCTAssertEqual(crossbuck(sign, middle: 2.82), [Gate.signWhite, B.barrierRed, Map3DPalette.steel])
            XCTAssertLessThanOrEqual(max(sign.maximum.x, -sign.minimum.x), 0.5)
            XCTAssertLessThan(sign.maximum.z, 3.2)
            let white = sign.vertices.filter { $0.color == Gate.signWhite }
            XCTAssertTrue(white.allSatisfy { $0.ny > 0.99 }, "its faces to the traffic")
            XCTAssertEqual(try XCTUnwrap(white.map(\.z).min()), 1.8, accuracy: 0.001, "over a walker's head")
        }
    }

    /// The booms: red and white in Taiwan, red and yellow in Finland, the
    /// studio's shape; the hub and the counterweight as they were.
    func testEachRegionsBoomHasItsOwnBands() throws {
        typealias B = Map3DScene.Builder
        for far in [false, true] {
            let japan = try model(.boom, far: far)
            XCTAssertEqual(triangles(japan, Gate.isBoomPole), far ? 76 : 220, "the whole pole and nothing else")
            for (unit, bands) in [(Gate.Unit.taiwanBoom, Set([Gate.signWhite, B.barrierRed])), (.finlandBoom, [B.barrierYellow, B.barrierRed])] {
                let boom = try model(unit, far: far)
                XCTAssertEqual(boom.vertices.map(\.position), japan.vertices.map(\.position), unit.rawValue)
                XCTAssertEqual(Set(boom.vertices.filter(Gate.isBoomPole).map(\.color)), bands, unit.rawValue)
                XCTAssertEqual(boom.vertices.filter { !Gate.isBoomPole($0) }.map(\.color), japan.vertices.filter { !Gate.isBoomPole($0) }.map(\.color))
            }
        }
    }

    /// Finland's: a yellow cross edged red over two red lamps and a white
    /// one, within the kit's budget for it.
    func testFinlandsPostHasAWhiteLampUnderItsRedOnes() throws {
        typealias B = Map3DScene.Builder
        for far in [false, true] {
            let post = try model(.finlandPost, far: far)
            XCTAssertLessThanOrEqual(post.triangleCount, far ? 70 : 160)
            XCTAssertEqual(crossbuck(post, middle: 3.2), [B.barrierYellow, B.barrierRed, Map3DPalette.steel])
            for (lamp, color) in [(Gate.finlandLeftLamp, B.barrierRed), (Gate.finlandRightLamp, B.barrierRed), (Gate.finlandWhiteLamp, Gate.signWhite)] {
                let lens = post.vertices.filter { $0.color == color && $0.z < 2.75 && abs($0.x - lamp.x) < 0.13 && abs($0.z - lamp.z) < 0.13 }
                XCTAssertFalse(lens.isEmpty)
                XCTAssertTrue(lens.allSatisfy { $0.ny > 0.99 && $0.y < lamp.y }, "facing the traffic, the glow before it")
            }
        }
        XCTAssertLessThan(Gate.finlandWhiteLamp.z, Gate.finlandLeftLamp.z)
        XCTAssertEqual(Gate.finlandLeftLamp.z, Gate.finlandRightLamp.z)
    }

    /// Their every colour is one of the game's palette.
    func testTheirColoursAreThePalettes() throws {
        let palette = Set(Gate.meshPalette + [Gate.postOrange, Gate.signWhite, Map3DPalette.tankSteel])
        for unit in [Gate.Unit.taiwanPost, .finlandPost, .taiwanBoom, .finlandBoom, .taiwanSign] {
            for far in [false, true] { XCTAssertTrue(Set(try model(unit, far: far).vertices.map(\.color)).isSubset(of: palette), unit.rawValue) }
        }
    }

    /// Over a second: the red lamps take turns as a train comes; Finland's
    /// white one flashes while none does, and Japan's and Taiwan's posts
    /// are then dark.
    func testTheLampsOfEachRegionFlash() throws {
        let pack = Map3DModelPack(models: Gate.drawn), budget = Map3DMicroAnim.budget(quality: .saving, lowPower: false, heat: .nominal, tier: .higher)
        var crossing = Map3DLevelCrossing(point: .zero, along: Map3DPoint(0, 0, 1), kind: .secondary, trackWay: Map3DPoint(1, 0, 0))
        crossing.gateFeet = [(-1, Map3DPoint(-4, 0, -5)), (1, Map3DPoint(4, 0, 5))]
        var train = Map3DTrains.Head(train: TrainID(rawValue: 1), point: Map3DPoint(-20, 0, 0), forward: Map3DPoint(1, 0, 0))
        (train.middle, train.length, train.speed) = (Map3DPoint(-20, 0, 0), 10, 10)
        func lamps(_ region: Map3DStreetRegion, coming: Bool, second: Double, lit: Bool = true, budget: Map3DMicroAnim.Budget) -> [Map3DGlow.Spot] {
            crossing.region = region
            var frame = Map3DTrains.Frame()
            frame.heads = coming ? [train] : []
            Map3DCrossingBooms.add(to: &frame, crossings: [crossing], pack: pack, eye: Map3DPoint(0, 15, 25), second: second, lit: lit, budget: budget)
            return frame.lamps
        }
        for region in [Map3DStreetRegion.japan, .taiwan, .finland] {
            let first = lamps(region, coming: true, second: 0.1, budget: budget), second = lamps(region, coming: true, second: 0.6, budget: budget)
            XCTAssertEqual([first.count, second.count], [2, 2], "\(region)")
            XCTAssertTrue((first + second).allSatisfy { $0.green < 0.5 }, "\(region): red")
            XCTAssertNotEqual(first.first?.centre, second.first?.centre, "\(region): in turn")
            XCTAssertEqual(first.first?.centre.y, region == .finland ? Gate.finlandLeftLamp.z : Gate.leftLamp.z)
            let clear = [0.1, 0.6].map { lamps(region, coming: false, second: $0, budget: budget) }
            XCTAssertEqual(clear.map(\.count), region == .finland ? [2, 0] : [0, 0], "\(region): no train")
            XCTAssertTrue(clear[0].allSatisfy { $0.green > 0.9 && $0.centre.y == Gate.finlandWhiteLamp.z }, "white, below")
            XCTAssertTrue(lamps(region, coming: false, second: 0.1, lit: false, budget: budget).isEmpty, "by day")
            XCTAssertTrue(lamps(region, coming: false, second: 0.1, budget: .off).isEmpty, "Reduce Motion")
        }
        XCTAssertTrue(lamps(.hongKong, coming: true, second: 0.1, budget: budget).isEmpty, "Hong Kong has none")
    }
}
