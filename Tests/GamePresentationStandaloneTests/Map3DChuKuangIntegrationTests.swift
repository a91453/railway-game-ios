import GameCore
import XCTest
@testable import GamePresentation

/// Decision 430: the Chu-Kuang sets (E200CK, E500CK, R100CK, R200CK and the
/// Midsummer Formosa) run the automatic-door coach (decision 1137: the
/// studio's), near and far.
final class Map3DChuKuangIntegrationTests: XCTestCase {
    private var pack: Map3DModelPack { .unbaked }  // the recipes before decision 439's shade
    private let keys = ["E200CK", "E500CK", "R100CK", "R200CK", "SUMMER"]

    private func model(_ name: String) throws -> Map3DModelPack.Model {
        pack.models[try XCTUnwrap(pack.index(of: name), name)]
    }

    private func set(_ key: String, far: Bool) throws -> Map3DTrainSet {
        try XCTUnwrap(Map3DTrainSet.named(far ? key + "Far" : key), key)
    }

    /// Every vertex field, so a moved vertex, normal, colour or material shows.
    private func payload(_ model: Map3DModelPack.Model) -> [UInt32] {
        model.vertices.flatMap { v in
            [v.x.bitPattern, v.y.bitPattern, v.z.bitPattern, v.nx.bitPattern, v.ny.bitPattern, v.nz.bitPattern,
             v.color, v.u.bitPattern, v.v.bitPattern, v.layer.bitPattern]
        }
    }

    /// FNV-1a over `payload`, to pin a model as it was before this decision.
    private func hash(_ model: Map3DModelPack.Model) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for word in payload(model) {
            for shift in stride(from: 0, to: 32, by: 8) { h = (h ^ UInt64((word >> UInt32(shift)) & 0xFF)) &* 0x100000001b3 }
        }
        return String(h, radix: 16)
    }

    func testTheMiddleCarsAreTheStandardCoachNearAndFar() throws {
        for key in keys {
            for far in [false, true] {
                let set = try set(key, far: far)
                XCTAssertEqual(payload(try model(set.middleName)), payload(Map3DChuKuangPassenger.model(far: far)), set.key)
            }
        }
    }

    /// The coach's orange, white line and cream (decision 1137; decision
    /// 1046 orange all over, navy until then) are in the model; the
    /// line's colour is not painted over them.
    func testTheCoachKeepsItsOwnPaint() throws {
        for key in keys {
            let colours = Set(try model(try set(key, far: false).middleName).vertices.map(\.color))
            XCTAssertTrue(colours.contains(Map3DChuKuangPassenger.bodyColor), key)
            XCTAssertTrue(colours.contains(Map3DChuKuangPassenger.creamColor), key)
            XCTAssertTrue(colours.contains(Map3DChuKuangPassenger.Paint.chuKuang.upper), key)
            XCTAssertFalse(colours.contains(Map3DColor.rgb(UInt32(TrainLivery.chuKuangCoach))), "\(key): no orange")
        }
    }

    func testTheLastCoachIsTheStandardCoachWithTwoLitRedLamps() throws {
        for key in keys {
            for far in [false, true] {
                let set = try set(key, far: far)
                let standard = Map3DChuKuangPassenger.model(far: far)
                XCTAssertFalse(standard.vertices.contains(where: \.glows))
                let tail = try model(set.tailName)
                let lit = tail.vertices.filter(\.glows)
                XCTAssertFalse(lit.isEmpty, set.key)
                // The lantern's red, each face of the box shaded as boxes are.
                func isRed(_ colour: UInt32) -> Bool {
                    let red = colour & 0xFF, green = colour >> 8 & 0xFF, blue = colour >> 16 & 0xFF
                    return red >= 0x90 && green * 3 < red && blue * 3 < red
                }
                XCTAssertTrue(lit.allSatisfy { isRed($0.color) }, "\(set.key): red")
                XCTAssertTrue(lit.contains { $0.color == Map3DPalette.lantern }, set.key)
                // Nothing else is lit, and the coach itself is as it is.
                XCTAssertEqual(Array(payload(tail).prefix(payload(standard).count)), payload(standard), set.key)
                XCTAssertEqual(tail.vertices.count - standard.vertices.count, lit.count, set.key)
                XCTAssertEqual(tail.minimum, standard.minimum, "\(set.key): the lamps do not lengthen the coach")
                XCTAssertEqual(tail.maximum, standard.maximum)
                // The middle cars have none, and the head's lamps are at its front.
                XCTAssertFalse(try model(set.middleName).vertices.contains(where: \.glows), set.key)
            }
        }
    }

    /// Two lamps at the −x end, one each side of the gangway, their backs on
    /// the end wall and clear of the body behind them.
    func testTheLampsStandOnTheEndWall() throws {
        let wall = -Map3DChuKuangPassenger.bodyHalfLength
        for far in [false, true] {
            let standard = Map3DChuKuangPassenger.model(far: far)
            let tail = try model(try set("E500CK", far: far).tailName)
            let lit = tail.vertices.filter(\.glows)
            // The end wall: the body's own face at x = −9.65, the whole
            // width of the coach.
            let face = standard.vertices.filter { abs($0.x - wall) < 1e-4 }
            XCTAssertFalse(face.isEmpty)
            let wallWidth = face.map(\.y).min()!...face.map(\.y).max()!
            let wallHeight = face.map(\.z).min()!...face.map(\.z).max()!
            XCTAssertEqual(wallWidth.upperBound, 1.44, accuracy: 0.03)
            // Back on the wall, front proud of it.
            XCTAssertEqual(lit.map(\.x).max()!, wall, accuracy: 0.011, "touching the wall")
            XCTAssertLessThan(lit.map(\.x).min()!, wall - 0.05, "standing out of it")
            XCTAssertGreaterThan(lit.map(\.x).min()!, wall - 0.3, "not in the gangway's reach")
            // Two lamps, one each side, the same height, outside the gangway
            // (±0.6 m) and on the wall's face.
            let left = lit.filter { $0.y > 0 }, right = lit.filter { $0.y < 0 }
            XCTAssertEqual(left.count, right.count)
            XCTAssertFalse(left.isEmpty)
            XCTAssertEqual(left.map(\.y).min()!, -right.map(\.y).max()!, accuracy: 0.001, "symmetric")
            XCTAssertGreaterThan(left.map(\.y).min()!, 0.62)
            XCTAssertLessThan(left.map(\.y).max()!, wallWidth.upperBound - 0.05)
            XCTAssertEqual(left.map(\.z).min()!, right.map(\.z).min()!, accuracy: 0.001)
            XCTAssertGreaterThan(lit.map(\.z).min()!, wallHeight.lowerBound + 0.1)
            XCTAssertLessThan(lit.map(\.z).max()!, wallHeight.upperBound - 0.1)
            // Not in the body: none of the coach's triangles passes through a lamp.
            for lamp in [left, right] {
                let low = Map3DPoint(lamp.map(\.x).min()!, lamp.map(\.y).min()!, lamp.map(\.z).min()!)
                let high = Map3DPoint(lamp.map(\.x).max()!, lamp.map(\.y).max()!, lamp.map(\.z).max()!)
                let eps: Float = 0.004
                for start in stride(from: 0, to: standard.vertices.count, by: 3) {
                    let t = standard.vertices[start..<start + 3]
                    let inside = t.map(\.x).max()! > low.x + eps && t.map(\.x).min()! < high.x - eps
                        && t.map(\.y).max()! > low.y + eps && t.map(\.y).min()! < high.y - eps
                        && t.map(\.z).max()! > low.z + eps && t.map(\.z).min()! < high.z - eps
                    XCTAssertFalse(inside, "a triangle of the coach is in a lamp")
                    if inside { return }
                }
            }
        }
    }

    /// 3, 6 and 12 cars: the locomotive, the coaches and the lit last coach,
    /// as many cars as before.
    func testEveryCarCountIsLaidAsBefore() throws {
        for key in keys {
            for count in [3, 6, 12] {
                let names = (0..<count).map { car in
                    pack.modelIndex(forType: key, carIndex: car, count: count).map { pack.models[$0].name }
                }
                XCTAssertEqual(names, ["set-\(key)-head"] + Array(repeating: "set-\(key)-car", count: count - 2) + ["set-\(key)-tail"], key)
                XCTAssertFalse(pack.isTurned(forType: key, carIndex: count - 1, count: count), "\(key): the tail is its own model")
            }
        }
        // E500CK and SUMMER were drawn at their models' lengths, as they still are (a coach 20 m, the locomotive's tender between).
        for count in [3, 6, 12] {
            let e500 = try XCTUnwrap(pack.layout(forType: "E500CK", count: count))
            XCTAssertEqual(e500.count, count)
            XCTAssertEqual(e500.dropFirst().map(\.length), Array(repeating: 20.0, count: count - 1))
            XCTAssertTrue(e500.allSatisfy { $0.gap == 0 })
            let summer = try XCTUnwrap(pack.layout(forType: "SUMMER", count: count))
            XCTAssertEqual(summer.count, count + 1, "the locomotive, its tender and the coaches")
            XCTAssertEqual(summer.dropFirst(2).map(\.length), Array(repeating: 20.0, count: count - 1))
        }
    }

    /// The sets stretched to a car's length have no layout of their own, as
    /// before: the 20 m coach is drawn the length it was.
    func testTheStretchedSetsStillHaveNoLayout() throws {
        for key in ["E200CK"] {
            for count in [3, 6, 12] { XCTAssertNil(pack.layout(forType: key, count: count), key) }
            XCTAssertFalse(try set(key, far: false).ownLengths)
            XCTAssertFalse(try set(key, far: true).ownLengths)
            XCTAssertNil(try set(key, far: false).fixedCars)
        }
        XCTAssertEqual(Map3DChuKuangPassenger.model().length, 20.0, accuracy: 0.001)
    }

    /// From 500 m out the light coach, as decisions 420 and 422 do the others.
    func testEachSetSwitchesToItsFarSetAt500Metres() throws {
        for key in keys {
            let near = try set(key, far: false), far = try set(key, far: true)
            XCTAssertEqual(near.far, key + "Far", key)
            XCTAssertNil(far.far, key)
            XCTAssertEqual(Map3DTrainSet.reach(of: key), Map3DTrainSet.tramReach, key)
            XCTAssertEqual(Map3DTrainSet.reach(of: key + "Far"), Map3DTrains.modelReach, key)
            for unit in ["head", "car", "tail"] {
                let index = try XCTUnwrap(pack.index(of: "set-\(key)-\(unit)"))
                let farIndex = try XCTUnwrap(pack.index(of: "set-\(key)Far-\(unit)"))
                XCTAssertEqual(pack.model(index, forType: key, count: 12, at: 499), index, "\(key) \(unit)")
                XCTAssertEqual(pack.model(index, forType: key, count: 12, at: 500), farIndex, "\(key) \(unit)")
                XCTAssertEqual(pack.model(index, forType: key, count: 12, at: 899), farIndex, "\(key) \(unit)")
                XCTAssertNil(pack.model(index, forType: key, count: 12, at: 900), "\(key) \(unit)")
                // The same size, to the light roof's centimetre.
                let a = pack.models[index], b = pack.models[farIndex]
                XCTAssertEqual(a.length, b.length, accuracy: 0.05, "\(key) \(unit)")
                XCTAssertEqual(a.minimum.y, b.minimum.y, accuracy: 0.05, "\(key) \(unit)")
                XCTAssertEqual(a.maximum.z, b.maximum.z, accuracy: 0.05, "\(key) \(unit)")
            }
            XCTAssertLessThan(try model(far.middleName).triangleCount, try model(near.middleName).triangleCount, key)
            XCTAssertLessThan(try model(far.tailName).triangleCount, try model(near.tailName).triangleCount, key)
        }
    }

    /// The locomotives stay as they were (decision 529: but the R200, now
    /// #1589's, near and far, and since decision 1130 the studio's; decision 825: and the E200, drawn from
    /// photographs, near and far; decision 930: and the Midsummer
    /// Formosa's, now the studio's CT273 and its tender, near and far):
    /// the far set has the near one's where it has no light model of its
    /// own, the E500's light model where it has. Decision 2268: the studio's
    /// ones with their curves smoothed, only the normals changed.
    func testTheLocomotivesAreUnchanged() throws {
        let heads: [String: String] = [
            // Decision 1143: the E200 less its hidden faces; decision 1146:
            // its corners and roof rounded; decision 2246: the shared bogies.
            "E200CK": "6f8eba5c4d37e520", "R200CK": "3c6c819321427d24", // decision 1302: the R200's second round
            "SUMMER": "fe77ec06bd316c22",
            // Decision 1137: the studio's E500 (assets-2 #1007); decision
            // 1302: its third round (#1355).
            "E500CK": "6efa4540af2da859",
        ]
        for (key, expected) in heads {
            XCTAssertEqual(hash(try model(try set(key, far: false).headName)), expected, key)
        }
        // Decision 930: the CT273 with a light version of its own.
        XCTAssertEqual(payload(try model(try set("SUMMER", far: true).headName)),
                       payload(Map3DTrainSet.litLenses(try XCTUnwrap(Map3DCT273.model(.locomotive, far: true)), front: true)))
        // Decision 825: the E200 drawn from photographs, with a light
        // version of its own from 500 m out.
        XCTAssertEqual(payload(try model(try set("E200CK", far: true).headName)),
                       payload(Map3DTrainSet.lit(Map3DTrainShapeRefresh.model("refresh-e200", far: true), front: true)))
        // Decision 1130: the R200 is the studio's, near and far, with only
        // its white headlamps lit at the front.
        XCTAssertEqual(hash(try model("set-R200CKFar-head")), "4cba5c85ed4469ce") // decision 1302
        XCTAssertEqual(payload(try model("set-R200CKFar-head")), payload(Map3DR200.leading(far: true)))
        XCTAssertEqual(hash(try model("set-E500CKFar-head")), "cfe003dfb66527e5") // decision 1137: the studio's; 1302: its third round
        XCTAssertEqual(payload(try model("set-E500CKFar-head")), payload(Map3DE500.model(far: true)))
        XCTAssertEqual(hash(try model("set-SUMMER-tender")), "d2c46bd5d7b6c387")
        XCTAssertEqual(payload(try model("set-SUMMERFar-tender")), payload(try XCTUnwrap(Map3DCT273.model(.tender, far: true))))
        // The E200's and the E500's lamps are lit at the front, as before.
        for key in ["E200CK", "E500CK", "R200CK", "SUMMER"] {
            XCTAssertTrue(try model(try set(key, far: false).headName).vertices.contains { $0.glows && $0.x > 4 }, key)
        }
    }

    /// The Blue Train and the steam train are not Chu-Kuang coaches:
    /// every model of them as it was on main before this decision.
    /// (Decision 483 made the Ming-Ri #1480's E200CK units; decision 541
    /// the Blue Train two R100s and #1671's coaches; decision 953 the
    /// Formosa Star's coaches the Chu-Kuang coach, its E500s as they were;
    /// decision 957 the steam train's coaches the studio's wooden coach,
    /// ``Map3DSteamCoachTests``, its locomotive and tender as they were.)
    func testTheOtherHauledSetsAreAsTheyWere() throws {
        let before: [String: String] = [
            // Decision 1137: the studio's E500; decision 1302: its third round.
            "set-STAR-head": "6efa4540af2da859", "set-STARFar-head": "cfe003dfb66527e5",
            "set-STEAM-head": "b043cf673bc3f74a", "set-STEAM-tender": "3f3c9943404f058f",
        ]
        for (name, expected) in before { XCTAssertEqual(hash(try model(name)), expected, name) }
    }

    /// Decision 953: the Formosa Star's coaches are the Chu-Kuang coach,
    /// near and far, every vertex where it is, only the navy and cream
    /// painted the Formosa Star's pink and deep pink; the last one has the
    /// Chu-Kuang's two red lamps.
    func testTheFormosaStarsCoachesAreTheChuKuangCoachInPink() throws {
        let pink = Map3DChuKuangPassenger.Paint.formosaStar
        XCTAssertEqual(pink.body, Map3DColor.rgb(0xF3D3DF))
        XCTAssertEqual(pink.line, Map3DColor.rgb(0xD9467E))
        for far in [false, true] {
            let set = try set("STAR", far: far)
            let standard = Map3DChuKuangPassenger.model(far: far)
            for (name, chuKuang) in [(set.middleName, standard), (set.tailName, Map3DTrainSet.chuKuangTail(far: far))] {
                let star = try model(name)
                XCTAssertEqual(star.vertices.count, chuKuang.vertices.count, name)
                XCTAssertEqual(star.vertices.map { [$0.x, $0.y, $0.z] }, chuKuang.vertices.map { [$0.x, $0.y, $0.z] }, "\(name): the same shape")
                XCTAssertEqual(star.vertices.map(\.glows), chuKuang.vertices.map(\.glows), name)
                let colours = Set(star.vertices.map(\.color))
                XCTAssertTrue(colours.contains(pink.body), name)
                XCTAssertTrue(colours.contains(pink.line), name)
                XCTAssertFalse(colours.contains(Map3DChuKuangPassenger.bodyColor), "\(name): no Chu-Kuang orange")
                XCTAssertFalse(colours.contains(Map3DChuKuangPassenger.creamColor), "\(name): no cream")
                // Glass, roof and the red lamps are the Chu-Kuang's.
                let changed = zip(star.vertices, chuKuang.vertices).filter { $0.color != $1.color }
                XCTAssertFalse(changed.isEmpty, name)
                XCTAssertFalse(changed.contains { $0.1.glows || Map3DTrainMaterial.isGlassColour($0.1.color) }, name)
            }
            XCTAssertEqual(payload(try model(set.middleName)), payload(Map3DChuKuangPassenger.model(far: far, paint: pink)))
        }
        XCTAssertEqual(Map3DTrainSet.named("STAR")?.far, "STARFar")
    }

    /// Decision 1137: the Ming-Ri's coaches are the Chu-Kuang coach in its
    /// charcoal and orange, behind the E500, near and far.
    func testTheMingRiIsTheE500AndTheChuKuangCoachInItsColours() throws {
        let paint = Map3DChuKuangPassenger.Paint.mingRi
        XCTAssertEqual(paint.upper, Map3DColor.rgb(0x3A3D45))
        XCTAssertEqual(paint.line, Map3DColor.rgb(0x3A3D45))
        XCTAssertEqual(paint.body, Map3DColor.rgb(0xE57128))
        for far in [false, true] {
            let set = try set("MINGRI", far: far)
            XCTAssertEqual(payload(try model(set.headName)), payload(Map3DE500.model(far: far)))
            XCTAssertEqual(payload(try model(set.middleName)), payload(Map3DChuKuangPassenger.model(far: far, paint: paint)))
            XCTAssertEqual(payload(try model(set.tailName)), payload(Map3DTrainSet.chuKuangTail(far: far, paint: paint)))
            XCTAssertFalse(Set(try model(set.middleName).vertices.map(\.color)).contains(Map3DChuKuangPassenger.creamColor))
        }
        XCTAssertEqual(Map3DTrainSet.named("MINGRI")?.far, "MINGRIFar")
        XCTAssertEqual(Map3DTrainSet.reach(of: "MINGRI"), 500)
    }
}
