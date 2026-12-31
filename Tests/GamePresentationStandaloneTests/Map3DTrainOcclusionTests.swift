import GameCore
import XCTest
@testable import GamePresentation

/// Decision 439: the trains' soft shade, baked into their colour once, when
/// the pack is made.
final class Map3DTrainOcclusionTests: XCTestCase {
    private var pack: Map3DModelPack { .standard }
    private var recipes: Map3DModelPack { .unbaked }

    private func brightness(_ colour: UInt32) -> Int {
        Int(colour & 0xFF) + Int((colour >> 8) & 0xFF) + Int((colour >> 16) & 0xFF)
    }

    func testThePackIsTheRecipesWithTheShadeBaked() {
        // Decision 449: the running cars' window models follow the recipes.
        XCTAssertEqual(pack.models.prefix(recipes.models.count).map(\.name), recipes.models.map(\.name))
        XCTAssertTrue(pack.models.dropFirst(recipes.models.count).allSatisfy { $0.name.hasPrefix(Map3DTrainLights.prefix) })
        for (shaded, recipe) in zip(pack.models, recipes.models) {
            XCTAssertEqual(shaded.vertices.count, recipe.vertices.count, recipe.name)
            // Decision 450: glass and stainless keep their shade in `u` too.
            XCTAssertEqual(shaded.vertices.map { [$0.x, $0.y, $0.z, $0.nx, $0.ny, $0.nz, $0.isTrainMaterial ? 0 : $0.u, $0.v] },
                           recipe.vertices.map { [$0.x, $0.y, $0.z, $0.nx, $0.ny, $0.nz, $0.u, $0.v] }, recipe.name)
            if Map3DTrainLights.isRunning(recipe.name) {
                // Decision 449: a running car's lamps light only at its train's ends.
                XCTAssertEqual(shaded.vertices, Map3DTrainLights.unlit(Map3DTrainOcclusion.baked(Map3DTrainMaterial.marked(recipe))).vertices, recipe.name)
            } else if Map3DTrainOcclusion.isTrain(recipe.name) {
                XCTAssertEqual(shaded.vertices, Map3DTrainOcclusion.baked(Map3DTrainMaterial.marked(recipe)).vertices, recipe.name)
            } else {
                XCTAssertEqual(shaded.vertices, recipe.vertices, "\(recipe.name): props, people and road vehicles are not shaded")
            }
        }
    }

    func testTheShadeOnlyDarkensAndLeavesLampsAndLineShares() {
        for (shaded, recipe) in zip(pack.models, recipes.models) where Map3DTrainOcclusion.isTrain(recipe.name) {
            for (after, before) in zip(shaded.vertices, recipe.vertices) {
                XCTAssertEqual(after.color >> 24, before.color >> 24, "\(recipe.name): the line colour's share stays")
                if before.glows {
                    XCTAssertEqual(after.color, before.color, "\(recipe.name): a lamp is not darkened")
                } else {
                    XCTAssertLessThanOrEqual(brightness(after.color), brightness(before.color), recipe.name)
                    // At most 42% darker (a channel rounds by one).
                    XCTAssertGreaterThanOrEqual(brightness(after.color) + 3, brightness(before.color) * 58 / 100, recipe.name)
                }
            }
        }
    }

    func testUnderTheCarIsDarkerThanItsSide() throws {
        let index = try XCTUnwrap(pack.index(of: "commuter-car"))
        let shaded = pack.models[index].vertices, recipe = recipes.models[index].vertices
        func darkening(_ keep: (Map3DVertex) -> Bool) -> Double {
            let pairs = zip(shaded, recipe).filter { keep($0.1) && !$0.1.glows && brightness($0.1.color) > 0 }
            XCTAssertFalse(pairs.isEmpty)
            return pairs.map { 1 - Double(brightness($0.0.color)) / Double(brightness($0.1.color)) }.reduce(0, +) / Double(pairs.count)
        }
        let under = darkening { $0.nz < -0.5 }
        let side = darkening { abs($0.ny) > 0.9 && $0.z > 2 }
        XCTAssertGreaterThan(under, 0.1, "the underframe is in shade")
        XCTAssertLessThan(side, 0.05, "the open side is not")
    }

    func testALongFaceIsOneShade() {
        for (shaded, recipe) in zip(pack.models, recipes.models) where Map3DTrainOcclusion.isTrain(recipe.name) {
            for start in stride(from: 0, to: recipe.vertices.count, by: 3) {
                let corners = recipe.vertices[start ..< start + 3]
                guard Set(corners.map(\.color)).count == 1 else { continue }
                let long = zip(corners, corners.dropFirst() + corners.prefix(1)).contains { a, b in
                    let dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z
                    return (dx * dx + dy * dy + dz * dz).squareRoot() > Map3DTrainOcclusion.longEdge
                }
                if long {
                    XCTAssertEqual(Set(shaded.vertices[start ..< start + 3].map(\.color)).count, 1, recipe.name)
                }
            }
        }
    }

    func testTheBakeIsTheSameEveryTimeAndInAnyOrder() throws {
        let names = ["commuter-car", "commuter-cab", "express-car"]
        let models = try names.map { recipes.models[try XCTUnwrap(recipes.index(of: $0))] }
        let together = Map3DTrainOcclusion.baked(models + models.reversed())
        XCTAssertEqual(together.map(\.vertices), (models + models.reversed()).map { Map3DTrainOcclusion.baked($0).vertices })
    }

    // MARK: - Decision 2285: a slope is not shut in by itself

    /// A flat face as triangles 30 cm across (no long edges), a colour of
    /// its own, facing `u` × `v`.
    private func panel(_ corner: Map3DPoint, _ u: Map3DPoint, _ v: Map3DPoint) throws -> [Map3DVertex] {
        let normal = try XCTUnwrap(u.cross(v).normalized)
        let across = Int((u.length / 0.3).rounded(.up)), up = Int((v.length / 0.3).rounded(.up))
        func at(_ i: Int, _ j: Int) -> Map3DVertex {
            Map3DVertex(corner + u * (Float(i) / Float(across)) + v * (Float(j) / Float(up)), normal: normal, color: Map3DColor.rgb(0xE8E8E8))
        }
        return (0..<across).flatMap { i in
            (0..<up).flatMap { j in [at(i, j), at(i + 1, j), at(i + 1, j + 1), at(i, j), at(i + 1, j + 1), at(i, j + 1)] }
        }
    }

    private func model(_ vertices: [Map3DVertex]) -> Map3DModelPack.Model {
        .init(name: "test-cab", vertices: vertices,
              minimum: Map3DPoint(vertices.map(\.x).min() ?? 0, vertices.map(\.y).min() ?? 0, vertices.map(\.z).min() ?? 0),
              maximum: Map3DPoint(vertices.map(\.x).max() ?? 0, vertices.map(\.y).max() ?? 0, vertices.map(\.z).max() ?? 0))
    }

    /// A box's nearest corner stays off the face it is held out from,
    /// whichever way the face looks; an upright face's box is where it was,
    /// to the bit; and the cubes reach as far as any box does.
    func testABoxStaysOffItsOwnFaceWhicheverWayItLooks() {
        for cell in [Map3DTrainOcclusion.nearCell, Map3DTrainOcclusion.farCell] {
            for half in Map3DTrainOcclusion.scales {
                for (x, y, z): (Float, Float, Float) in [(1, 0, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1), (0, 0, 0)] {
                    let sway = Map3DTrainOcclusion.sway(x, y, z)
                    XCTAssertEqual(sway, 1)
                    XCTAssertEqual(Map3DTrainOcclusion.standoff(half: half, cell: cell, sway: sway), half + cell * 0.75)
                }
                for (x, y, z): (Float, Float, Float) in [(1, 0, 1), (0, 1, -1), (1, 1, 1), (-3, 1, 2), (0.2, 0.1, 5)] {
                    let length = (x * x + y * y + z * z).squareRoot()
                    let sway = Map3DTrainOcclusion.sway(x, y, z), out = Map3DTrainOcclusion.standoff(half: half, cell: cell, sway: sway)
                    let reach = (half + cell / 2) * (abs(x) + abs(y) + abs(z)) / length
                    XCTAssertEqual(out - reach, cell / 4, accuracy: 1e-5, "a quarter of a cube off (\(x), \(y), \(z))")
                    XCTAssertLessThan(out + half + cell / 2, 2 * half + 4 * cell, "within the cubes laid round the model")
                }
            }
        }
    }

    /// A ridge of two 45° slopes and a corner that slopes three ways, well
    /// over the rail: open to the sky everywhere, so no shade at all, where
    /// the box's corner used to dig into the slope's own cubes.
    func testAnOpenSlopeHasNoShade() throws {
        for lift: Float in [2, 2.07, 2.13, 2.21] {
            let ridge = try panel(Map3DPoint(0, -2, lift), Map3DPoint(6, 0, 0), Map3DPoint(0, 2, 2))
                + panel(Map3DPoint(0, 0, lift + 2), Map3DPoint(6, 0, 0), Map3DPoint(0, 2, -2))
            let corner = try panel(Map3DPoint(3, 0, lift), Map3DPoint(-3, 3, 0), Map3DPoint(-1.5, -1.5, 3))
            for slope in [ridge, corner] {
                XCTAssertTrue(slope.allSatisfy { $0.nz > 0.5 && Map3DTrainOcclusion.sway($0.nx, $0.ny, $0.nz) > 1.4 })
                XCTAssertEqual(Map3DTrainOcclusion.shades(of: model(slope)).max(), 0, "lifted \(lift) m")
            }
        }
    }

    /// The same slope with a wall square to it is shut in at the wall's
    /// foot, and only there.
    func testAWallSquareToASlopeStillShadesIt() throws {
        let slope = try panel(Map3DPoint(0, -4, 2), Map3DPoint(4, 0, 0), Map3DPoint(0, 4, 4))
        let wall = try panel(Map3DPoint(0, -2, 4), Map3DPoint(4, 0, 0), Map3DPoint(0, -1.5, 1.5))
        let shade = Map3DTrainOcclusion.shades(of: model(slope + wall))
        // How far down the slope from the wall's foot, in metres.
        func below(_ v: Map3DVertex) -> Float { (-2 - v.y) * Float(2).squareRoot() }
        let foot = zip(slope, shade).filter { (0.1...0.6).contains(below($0.0)) && abs($0.0.x - 2) < 1 }.map(\.1)
        let away = zip(slope, shade).filter { below($0.0) > 2.5 }.map(\.1)
        XCTAssertGreaterThan(try XCTUnwrap(foot.min()), 0.2)
        XCTAssertEqual(away.max(), 0)
    }

    /// The real noses: the body colours' slopes on the front of the 500 and
    /// the 700T are open, while the floor and the bogies are still in shade.
    func testTheStreamlinedNosesAreClearAndTheirFloorsAreNot() throws {
        for name in ["set-shinkansen500-head", "set-highSpeed-head"] {
            let cab = recipes.models[try XCTUnwrap(recipes.index(of: name))]
            let shade = Map3DTrainOcclusion.shades(of: cab), front = cab.maximum.x - 6
            func shades(_ keep: (Map3DVertex) -> Bool) -> [Float] { zip(cab.vertices, shade).filter { keep($0.0) }.map(\.1) }
            // The body's own white, orange, grey and blue: not glass, the
            // black hollow, a wiper, the red lamps' sunken case or the light
            // grey walls of the 700T's sunken lamp wells (decision 2453).
            func isBody(_ v: Map3DVertex) -> Bool {
                let red = v.color & 0xFF, green = (v.color >> 8) & 0xFF, blue = (v.color >> 16) & 0xFF
                return !v.glows && !v.isTrainMaterial && v.color != Map3DPalette.concrete && max(red, green, blue) > 0xC0 && green > 0x60
            }
            let nose = shades { isBody($0) && $0.x > front && $0.z > 1.1 && $0.nz > 0.15 && Map3DTrainOcclusion.sway($0.nx, $0.ny, $0.nz) > 1.15 }
            XCTAssertGreaterThan(nose.count, 2_000, name)
            XCTAssertLessThan(try XCTUnwrap(nose.max()), 0.02, "\(name): the open nose")
            let floor = shades { $0.nz < -0.5 && $0.z < 1.2 }
            XCTAssertGreaterThan(floor.reduce(0, +) / Float(floor.count), 0.3, "\(name): under the floor")
            let gear = shades { $0.z < 0.95 && abs($0.y) < 1.3 }
            XCTAssertGreaterThan(gear.reduce(0, +) / Float(gear.count), 0.2, "\(name): the bogies")
        }
    }
}
