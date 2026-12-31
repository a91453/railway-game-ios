import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1046: the Taiwan Railway trains built in their real colours,
/// the game's colours kept as paints.
final class TrainPaintTaiwanTests: XCTestCase {
    private let pack = Map3DModelPack.standard

    private func vertices(_ name: String) throws -> [Map3DVertex] {
        pack.models[try XCTUnwrap(pack.index(of: name), name)].vertices
    }

    private func count(_ vertices: [Map3DVertex], shadesOf colour: UInt32) -> Int {
        vertices.filter {
            $0.color >> 24 == 0xFF && ($0.layer == Map3DVertex.plain || $0.layer == Map3DVertex.trainSteel)
                && TrainPaint.shade(of: $0.color, in: colour) != nil
        }.count
    }

    private func changed(_ paint: TrainPaint, _ vertices: [Map3DVertex]) -> Int {
        zip(vertices, paint.painted(vertices)).filter { $0 != $1 }.count
    }

    /// Each set is in its family: the near one and its far one.
    func testTheFamiliesTakeTheirSets() throws {
        for (key, family) in [("E200CK", "chuKuang"), ("R100CK", "chuKuang"), ("R200CK", "chuKuang"), ("SUMMER", "chuKuang"),
                              ("E500CK", "e500ChuKuang"), ("STAR", "formosaStar"), ("pushPull", "pushPull"),
                              ("pushPullE1000", "pushPullE1000"), ("emu500", "emu500"), ("emu3000", "emu3000")] {
            XCTAssertEqual(TrainPaintFamily.named(set: key)?.id, family, key)
            XCTAssertEqual(TrainPaintFamily.named(set: key + "Far")?.id, family, key + "Far")
        }
        XCTAssertNil(TrainPaintFamily.named(set: "MINGRI"), "the Ming-Ri's own black and orange")
    }

    /// The coaches are orange and cream, no navy; "navy" turns the orange
    /// navy and leaves the locomotive that hauls them as it is.
    func testTheChuKuangCoachesAreOrangeAndNavyLeavesTheLocomotive() throws {
        for (key, familyID) in [("E200CK", "chuKuang"), ("R100CK", "chuKuang"), ("R200CK", "chuKuang"),
                                ("SUMMER", "chuKuang"), ("E500CK", "e500ChuKuang")] {
            for far in [false, true] {
                let set = try XCTUnwrap(Map3DTrainSet.byKey[far ? key + "Far" : key], key)
                let navy = try XCTUnwrap(TrainPaintFamily.all.first { $0.id == familyID }?.paint("navy"))
                let coach = try vertices(set.middleName)
                let orange = count(coach, shadesOf: Map3DPalette.chuKuangOrange)
                XCTAssertGreaterThan(orange, 0, "\(set.key): orange coaches")
                XCTAssertEqual(count(coach, shadesOf: Map3DPalette.chuKuangNavy), 0, "\(set.key): no navy of their own")
                XCTAssertEqual(changed(navy, coach), orange, "\(set.key): every orange vertex navy, nothing else")
                XCTAssertEqual(changed(navy, try vertices(set.headName)), 0, "\(set.key): the locomotive stays")
            }
        }
        // The E500's game colours: the locomotive teal too.
        let set = try XCTUnwrap(Map3DTrainSet.byKey["E500CK"])
        let game = try XCTUnwrap(TrainPaintFamily.named(set: "E500CK")?.paint("game"))
        let head = try vertices(set.headName)
        XCTAssertGreaterThan(count(head, shadesOf: Map3DPalette.e500Orange), 0)
        XCTAssertEqual(count(game.painted(head), shadesOf: Map3DPalette.e500Orange), 0, "no orange left on the E500")
        XCTAssertEqual(count(game.painted(try vertices(set.middleName)), shadesOf: Map3DPalette.chuKuangOrange), 0)
    }

    /// The E500, the E1000 and the push-pull coaches: orange, no teal of
    /// their own; "teal" brings back the game's teal.
    func testThePushPullIsOrangeAndTealIsAPaint() throws {
        let teal = Map3DPalette.taiwanGameTeal
        for key in ["pushPull", "pushPullE1000", "STAR"] {
            let set = try XCTUnwrap(Map3DTrainSet.byKey[key])
            let paint = try XCTUnwrap(TrainPaintFamily.named(set: key)?.paint("teal"))
            for name in [set.headName, set.middleName] where key != "STAR" || name == set.headName {
                let car = try vertices(name)
                XCTAssertEqual(count(car, shadesOf: teal), 0, "\(name): no teal of its own")
                let painted = paint.painted(car)
                XCTAssertGreaterThan(count(painted, shadesOf: teal), 0, "\(name): teal when painted")
                XCTAssertEqual(count(painted, shadesOf: Map3DPalette.e500Orange) + count(painted, shadesOf: Map3DPalette.pushPullOrange), 0,
                               "\(name): no orange left")
            }
        }
        // The Formosa Star's pink coaches are not the E500's to paint.
        let star = try XCTUnwrap(Map3DTrainSet.byKey["STAR"])
        let paint = try XCTUnwrap(TrainPaintFamily.named(set: "STAR")?.paint("teal"))
        XCTAssertEqual(changed(paint, try vertices(star.middleName)), 0)
    }

    /// The EMU500's face blue, the EMU3000's black with a red shoulder
    /// band (decision 1305); their game colours are paints that change
    /// only those.
    func testTheEMUFacesAndTheirGameColours() throws {
        let emu500 = try XCTUnwrap(Map3DTrainSet.byKey["emu500"])
        let teal = try XCTUnwrap(TrainPaintFamily.named(set: "emu500")?.paint("teal"))
        let head = try vertices(emu500.headName)
        let blue = count(head, shadesOf: Map3DPalette.emu500Blue)
        XCTAssertGreaterThan(blue, 0)
        XCTAssertEqual(count(head, shadesOf: Map3DPalette.taiwanGameTeal), 0)
        XCTAssertEqual(changed(teal, head), blue)

        let emu3000 = try XCTUnwrap(Map3DTrainSet.byKey["emu3000"])
        let game = try XCTUnwrap(TrainPaintFamily.named(set: "emu3000")?.paint("game"))
        let cab = try vertices(emu3000.headName)
        let black = count(cab, shadesOf: Map3DPalette.emu3000Black), shoulder = count(cab, shadesOf: Map3DEMU3000.accentColor)
        XCTAssertGreaterThan(black, 0)
        XCTAssertGreaterThan(shoulder, 0)
        // (Its darkest hardware is dark enough to pass for a shade of anything grey.)
        XCTAssertFalse(cab.contains { $0.color == Map3DPalette.tunnelLining }, "no slate face of its own")
        XCTAssertEqual(changed(game, cab), black + shoulder, "only the face and the shoulder")
    }
}
