@testable import GamePresentation
import XCTest

/// Decision 2173: the opening livery on the pack's running cars: a navy
/// shell, a gold waist line and a round headmark, from the car's own
/// triangles, in the palette's colours.
final class Map3DOpeningLiveryTests: XCTestCase {
    private typealias Livery = Map3DOpeningLivery

    private struct Dressed {
        let model: Map3DModelPack.Model, wear: Map3DChristmasLivery.Wear
        /// The car's own triangles in the livery, and the ones added.
        let shell: [Map3DVertex], marks: [Map3DVertex]
        var half: Float { max(abs(model.minimum.y), abs(model.maximum.y)) }
    }

    private func dressed(_ name: String) throws -> Dressed {
        let pack = Map3DModelPack.standard, index = try XCTUnwrap(pack.index(of: name), name)
        let model = pack.models[index], wear = try XCTUnwrap(pack.christmas[index], name)
        let all = Livery.dressed(model.vertices, minimum: model.minimum, maximum: model.maximum, wear: wear, keepsPaint: Livery.keepsPaint(name))
        return Dressed(model: model, wear: wear, shell: Array(all.prefix(model.vertices.count)), marks: Array(all.dropFirst(model.vertices.count)))
    }

    /// Heads of every kind: long noses, flat fronts, trams, a metro, a
    /// charcoal express, black and white ones, dark grey ones.
    private static let heads = ["set-highSpeed-head", "set-puyuma-head", "set-emu500-head", "set-emu3000-head", "set-emu800-head",
                                "set-wenhu370-head", "set-danhaiLRT-head", "set-mtrUrbanLine-head", "set-pushPull-head", "set-ALISHAN-head",
                                "set-n700a-head", "set-greenTram-head"]

    private func isShade(_ colour: UInt32, of base: UInt32) -> Bool {
        let have = Map3DChristmasLivery.channels(colour), want = Map3DChristmasLivery.channels(base)
        guard let most = want.indices.max(by: { want[$0] < want[$1] }), want[most] > 0 else { return false }
        let factor = have[most] / want[most]
        return factor <= 1.001 && zip(have, want).allSatisfy { abs($0 - $1 * factor) <= 1.5 }
    }

    /// Its sides turn navy; glass, lamps, the roof and the running gear
    /// stay; no vertex moves.
    func testTheShellTurnsNavyAndTheGlassAndLampsStay() throws {
        for name in Self.heads {
            let car = try dressed(name), model = car.model
            var side: Float = 0, painted: Float = 0
            for first in stride(from: 0, to: model.vertices.count - 2, by: 3) {
                let old = model.vertices[first], new = car.shell[first]
                for at in first..<first + 3 { XCTAssertEqual(model.vertices[at].position, car.shell[at].position) }
                if old != new {
                    XCTAssertTrue(isShade(new.color, of: Livery.navy), name)
                    XCTAssertFalse(old.glows || Map3DTrainLights.isGlass(old.color) || Map3DTrainLights.lensColours.contains(old.color), name)
                    XCTAssertFalse([Map3DVertex.trainGlass, Map3DVertex.trainGlassLit].contains(old.layer), name)
                }
                // How much of the wall is painted, by its area.
                let b = model.vertices[first + 1].position, c = model.vertices[first + 2].position
                let middle = (old.position + b + c) * (1 / 3)
                guard abs(old.ny) >= Map3DChristmasLivery.sideward, !Map3DTrainLights.isGlass(old.color),
                      [Map3DVertex.plain, Map3DVertex.trainSteel].contains(old.layer), abs(middle.y) >= car.half * 0.8,
                      middle.z >= model.minimum.z + (model.maximum.z - model.minimum.z) * 0.25, middle.z <= car.wear.top else { continue }
                let area = (b - old.position).cross(c - old.position).length
                side += area
                if old != new { painted += area }
            }
            XCTAssertGreaterThan(painted, side * 0.6, "\(name): navy")
        }
    }

    /// The line runs along both sides, just out of the wall; the headmark
    /// is on the cab's front, close to it, under the glass and clear of it.
    func testTheWaistLineAndTheHeadmark() throws {
        for name in Self.heads {
            let car = try dressed(name), model = car.model
            let line = car.marks.filter { abs($0.ny) > 0.9 && $0.color == Livery.gold }
            for s: Float in [1, -1] {
                let xs = line.filter { $0.y * s > 0 }.map(\.x)
                XCTAssertGreaterThan((xs.max() ?? 0) - (xs.min() ?? 0), model.length * 0.5, "\(name): the line along side \(s)")
            }
            for v in car.marks { XCTAssertLessThanOrEqual(abs(v.y), car.half + 0.12, name) }
            let face = car.marks.filter { $0.color == Livery.cream }
            XCTAssertEqual(face.count, Livery.markSteps * 3, "\(name): one headmark")
            XCTAssertTrue(car.marks.contains { $0.color == Livery.red }, "\(name): 祝")
            for v in face {
                XCTAssertGreaterThan(v.x, model.maximum.x - model.length * Map3DChristmasLivery.cabShare, name)
                XCTAssertLessThanOrEqual(v.x, model.maximum.x + 0.15, "\(name): not hung out in front")
            }
        }
    }

    /// A dark grey express (its body is as dark as glass) turns navy too:
    /// the most of its walls, though they pass for glass by colour.
    func testADarkBodyTurnsNavy() throws {
        let car = try dressed("set-kyushu787-head"), model = car.model
        let changed = stride(from: 0, to: model.vertices.count - 2, by: 3).filter { model.vertices[$0] != car.shell[$0] }
        XCTAssertGreaterThan(changed.count, 100)
        for first in changed { XCTAssertTrue(isShade(car.shell[first].color, of: Livery.navy)) }
        let body = try XCTUnwrap(Livery.darkBody(of: model.vertices, minimum: model.minimum, maximum: model.maximum, top: car.wear.top))
        XCTAssertTrue(body.isGlassColoured)
        // Its windows are panes of their own, and stay.
        XCTAssertTrue(changed.allSatisfy { ![Map3DVertex.trainGlass, Map3DVertex.trainGlassLit].contains(model.vertices[$0].layer) })
    }

    /// A long nose is the shell up to the full height of the roof, with no
    /// piece of its own colour left on it; a flat front has none.
    func testALongNoseIsPaintedWhole() throws {
        for name in ["set-n700a-head", "set-highSpeed-head", "set-n700s-head"] {
            let car = try dressed(name), model = car.model
            let noses = Livery.noses(of: model.vertices, minimum: model.minimum, maximum: model.maximum, wear: car.wear)
            XCTAssertLessThan(noses.front, model.maximum.x - 3, name)
            XCTAssertGreaterThan(noses.front, 0, name)
            var left: Float = 0, all: Float = 0
            for first in stride(from: 0, to: model.vertices.count - 2, by: 3) {
                let a = model.vertices[first], b = model.vertices[first + 1].position, c = model.vertices[first + 2].position
                let middle = (a.position + b + c) * (1 / 3)
                guard middle.x > noses.front, a.nz > 0.5, a.layer == Map3DVertex.plain, !a.glows, !Map3DTrainLights.isGlass(a.color),
                      Map3DChristmasLivery.luminance(a.color) > 0.6 else { continue }
                let area = (b - a.position).cross(c - a.position).length
                all += area
                if a == car.shell[first] { left += area }
            }
            XCTAssertGreaterThan(all, 0, name)
            XCTAssertLessThan(left, all * 0.05, "\(name): what still shows its own colour")
        }
        // Nor has one whose roof is higher over its air conditioners.
        for name in ["set-emu500-head", "set-jreastE235-head", "set-nagasakiTram5000-head", "set-keikyuNew1000-head"] {
            let flat = try dressed(name)
            XCTAssertEqual(Livery.noses(of: flat.model.vertices, minimum: flat.model.minimum, maximum: flat.model.maximum, wear: flat.wear).front, .infinity, name)
        }
    }

    /// A tram's windscreen reaches low: the headmark is under the glass.
    func testATramsHeadmarkIsClearOfItsGlass() throws {
        for name in ["set-greenTram-head", "set-fiveSectionLRT-head", "set-sevenSectionLRT-head", "set-nagasakiTram3000-head", "set-nagasakiTram6000-head"] {
            let car = try dressed(name), model = car.model
            // The lowest corner of the panes on the front.
            let panes = stride(from: 0, to: model.vertices.count - 2, by: 3).filter { first in
                let a = model.vertices[first]
                return [Map3DVertex.trainGlass, Map3DVertex.trainGlassLit].contains(a.layer) && a.nx > 0.5 && a.x > model.maximum.x - 1.5
            }
            let glass = try XCTUnwrap(panes.flatMap { model.vertices[$0..<$0 + 3].map(\.z) }.min(), name)
            let face = car.marks.filter { $0.color == Livery.cream }
            XCTAssertFalse(face.isEmpty, name)
            for v in face { XCTAssertLessThanOrEqual(v.z, glass + 0.01, name) }
        }
    }

    /// A black steam engine and its tender keep their own paint, with the
    /// line and the headmark alone; every other car is painted.
    func testABlackSteamEngineKeepsItsPaint() throws {
        for name in ["set-SUMMER-head", "set-SUMMER-tender", "set-SUMMERFar-head"] {
            XCTAssertTrue(Livery.keepsPaint(name), name)
            let car = try dressed(name)
            XCTAssertEqual(car.shell, car.model.vertices, name)
        }
        XCTAssertTrue(try dressed("set-SUMMER-head").marks.contains { $0.color == Livery.cream })
        for name in Self.heads + ["set-SUMMER-car"] { XCTAssertFalse(Livery.keepsPaint(name), name) }
    }

    /// A far car has the shell and the line, no headmark, and few triangles.
    func testAFarCarHasNoHeadmark() throws {
        for name in ["set-emu500Far-head", "set-pushPullFar-car"] {
            let car = try dressed(name)
            XCTAssertTrue(car.wear.far)
            XCTAssertFalse(car.marks.isEmpty, name)
            XCTAssertTrue(car.marks.allSatisfy { $0.color == Livery.gold }, name)
            XCTAssertLessThanOrEqual(car.marks.count / 3, 40, name)
        }
    }

    /// A middle car has no headmark; every triangle added is one of the
    /// four colours, unlit.
    func testOnlyThePalettesColoursAreAdded() throws {
        let colours: Set<UInt32> = [Livery.navy, Livery.gold, Livery.cream, Livery.red]
        for name in Self.heads { XCTAssertTrue(try dressed(name).marks.allSatisfy { colours.contains($0.color) && !$0.glows }, name) }
        XCTAssertFalse(try dressed("commuter-car").marks.contains { $0.color == Livery.cream })
        XCTAssertFalse(try dressed("commuter-car").marks.isEmpty)
    }

    /// The same car always comes out the same, and the pack's own model
    /// and hash are untouched (`Map3DModelPackLock` pins those).
    func testDressingIsTheSameEachTime() throws {
        XCTAssertEqual(try dressed("set-emu500-head").marks, try dressed("set-emu500-head").marks)
        XCTAssertEqual(try dressed("set-emu500-head").shell, try dressed("set-emu500-head").shell)
    }

    /// The frame's cars wear it on a line chosen, never with the
    /// Christmas livery, and a batch keeps the two apart.
    func testABatchIsOneLivery() {
        var cars = (0..<3).map { _ in Map3DInstance(model: 0, transform: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1], stripe: (0, 0, 0)) }
        cars[0].livery = .opening
        cars[2].christmas = true
        XCTAssertEqual(cars.map(\.livery), [.opening, .own, .christmas])
        XCTAssertEqual(cars.map(\.christmas), [false, false, true])
        XCTAssertEqual(Map3DInstance.carDrawBatches(inSorted: Map3DInstance.sortedByModelAndLivery(cars)).map(\.livery), [.own, .christmas, .opening])
    }
}
