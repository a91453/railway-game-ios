import GameCore
@testable import GamePresentation
import XCTest

/// ARCHITECTURE decision 235: the city's factories, schools, clinics,
/// temples and malls, and the shapes they are put together from.
final class Map3DBuildingsTests: XCTestCase {
    // MARK: - Shapes

    /// Every face of `mesh` looks away from `inside`.
    private func assertFacesOutward(_ mesh: Map3DMesh, from inside: Map3DPoint, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(mesh.isEmpty, name, file: file, line: line)
        for at in stride(from: 0, to: mesh.indices.count, by: 3) {
            let a = mesh.vertices[Int(mesh.indices[at])], b = mesh.vertices[Int(mesh.indices[at + 1])], c = mesh.vertices[Int(mesh.indices[at + 2])]
            let middle = (a.position + b.position + c.position) * (1 / 3)
            let normal = Map3DPoint(a.nx, a.ny, a.nz)
            XCTAssertGreaterThan(normal.dot(middle - inside), 0, "\(name): a face looks in", file: file, line: line)
            // The normal is the triangle's own, wound counter-clockwise.
            let wound = (b.position - a.position).cross(c.position - a.position)
            XCTAssertGreaterThan(wound.dot(normal), 0, "\(name): a face wound the wrong way", file: file, line: line)
        }
    }

    func testRoofsAndCylindersFaceOut() {
        for forward in [Map3DPoint(0, 0, -1), Map3DPoint(1, 0, 0)] {
            var gable = Map3DMesh()
            gable.addGableRoof(base: .zero, forward: forward, length: 12, width: 8, rise: 2, color: 1, gable: 2)
            assertFacesOutward(gable, from: Map3DPoint(0, 0.5, 0), "gable")
            XCTAssertEqual(gable.triangleCount, 6)

            var hip = Map3DMesh()
            hip.addHipRoof(base: .zero, forward: forward, length: 12, width: 8, rise: 2, sweep: 0.6, color: 1)
            assertFacesOutward(hip, from: Map3DPoint(0, 0.5, 0), "hip")

            var barrel = Map3DMesh()
            barrel.addBarrelRoof(base: .zero, forward: forward, length: 20, width: 10, rise: 2, color: 1, end: 2)
            assertFacesOutward(barrel, from: Map3DPoint(0, 0.2, 0), "barrel")
        }
        var cylinder = Map3DMesh()
        cylinder.addCylinder(base: .zero, radius: 2, height: 6, sides: 10, top: 1, side: 2)
        assertFacesOutward(cylinder, from: Map3DPoint(0, 3, 0), "cylinder")
        XCTAssertEqual(cylinder.triangleCount, 10 * 2 + 8)
    }

    func testASawtoothRoofsGlazingLooksForward() {
        var mesh = Map3DMesh()
        let grey = Map3DColor.rgb(0x808080)
        mesh.addSawtoothRoof(base: .zero, forward: Map3DPoint(0, 0, -1), length: 21, width: 10, teeth: 3, rise: 2.4, color: grey, glazing: 7)
        let glazing = mesh.vertices.filter { $0.color == 7 }
        XCTAssertEqual(glazing.count, 3 * 4)
        XCTAssertTrue(glazing.allSatisfy { $0.nz < -0.99 }, "north light")
        // The slopes face up and back.
        let slopes = mesh.vertices.filter { $0.color == grey }
        XCTAssertEqual(slopes.count, 3 * 4)
        XCTAssertTrue(slopes.allSatisfy { $0.ny > 0.9 && $0.nz > 0 })
    }

    // MARK: - Buildings

    private func builder() -> Map3DScene.Builder {
        let world = GameWorld.newGame()
        return Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
    }

    private func drawn(_ build: (inout Map3DScene.Builder) -> Void) -> Map3DMesh {
        drawnByDistance(build).full
    }

    /// What `build` draws from the middle distance (the city in full and
    /// the boxes standing in for the closest detail's models) and close up
    /// (decision 1134: the kits' models; decision 1437: copied from their
    /// instances).
    private func drawnByDistance(_ build: (inout Map3DScene.Builder) -> Void) -> (full: Map3DMesh, close: Map3DMesh) {
        var builder = builder()
        build(&builder)
        var full = Map3DMesh(), close = Map3DMesh()
        for meshes in [builder.meshes, builder.nearMeshes, builder.standInMeshes] {
            for key in meshes.keys.sorted() { full.append(meshes[key] ?? Map3DMesh()) }
        }
        let closeUp = builder.closeMeshesWithCityKits
        for key in closeUp.keys.sorted() { close.append(closeUp[key] ?? Map3DMesh()) }
        return (full, close)
    }

    func testEveryKindOfLotStandsWithinItsLotAndItsBudget() {
        // Many lots of each use, a 40 m lot (the city's standard side) and
        // smaller ones: everything stays on the lot, few hundred triangles
        // from the middle distance (decision 1134: a few thousand more
        // close up), and the same lot draws the same building.
        var kinds = Set<UInt32>()
        for side: Float in [40, 30, 24, 18] {
            for column in Int32(0)..<24 {
                let seed = (column, Int32(7))
                for (name, build) in [
                    ("factory", { (b: inout Map3DScene.Builder) in b.addFactory(base: .zero, side: side, seed: seed) }),
                    ("civic", { (b: inout Map3DScene.Builder) in b.addCivic(base: .zero, side: side, density: 2, seed: seed) }),
                    ("leisure", { (b: inout Map3DScene.Builder) in b.addLeisure(base: .zero, side: side, seed: seed) }),
                ] {
                    let (mesh, close) = drawnByDistance(build)
                    XCTAssertFalse(mesh.isEmpty, name)
                    XCTAssertLessThan(mesh.triangleCount, 700, "\(name) \(side) m, lot \(column)")
                    XCTAssertLessThan(close.triangleCount, 6_000, "\(name) \(side) m, lot \(column) close up")
                    let reach = side / 2 + 2
                    XCTAssertTrue((mesh.vertices + close.vertices).allSatisfy { abs($0.x) <= reach && abs($0.z) <= reach },
                                  "\(name) \(side) m, lot \(column) spills over")
                    let again = drawnByDistance(build)
                    XCTAssertEqual(again.full.vertices, mesh.vertices, "\(name) the same every time")
                    XCTAssertEqual(again.close.vertices, close.vertices, "\(name) the same every time close up")
                    kinds.formUnion(mesh.vertices.map(\.color))
                }
            }
        }
        // Factory yards, tanks and temple ridges (each drawn in its colour
        // unshaded somewhere) are all among them. (Decision 1134: a
        // school's track only on a lot too small for the kits' schools,
        // under 18 m.)
        for color in [Map3DPalette.concrete, Map3DPalette.tankSteel, Map3DPalette.templeRidge] {
            XCTAssertTrue(kinds.contains(color), String(color, radix: 16))
        }
    }

    /// Decision 1173: a civic lot's kit layout stands on the highest drawn
    /// ground under its paving, a wall round the paving down to under the
    /// lowest, so the ground covers none of it (at the lot's middle height
    /// it covered the paving and a door's step on the higher side); and a
    /// lot whose ground falls over 2 m takes no kit layout.
    func testACivicLotsKitStandsOnTheHighestGroundUnderIt() throws {
        let hall = try XCTUnwrap(Map3DScene.Builder.cityKitOffices.first { $0.lot == 16 })
        // Tamsui, where the ground under a lot falls half a metre.
        var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: 25.1700, longitude: 121.4420, half: 300)
        let cell = Double(Land.cellLength)
        let x = ((builder.originX / cell).rounded(.down) + 0.5) * cell, y = ((builder.originY / cell).rounded(.down) + 0.5) * cell
        let centre = builder.point(x: x, y: y, height: 0)
        let base = Map3DPoint(centre.x, builder.ground(x: x, y: y), centre.z)
        let ground = builder.parkGround(Map3DScene.Builder.cityKitFootprint(base: base, lot: 16))
        XCTAssertGreaterThan(ground.high - ground.low, 0.3)
        XCTAssertTrue(builder.cityKitLotHolds(base: base, lot: 16))
        builder.addCityKitLayout(hall, base: base, lot: 16, forward: Map3DPoint(1, 0, 0))
        let model = try XCTUnwrap(builder.closeMeshesWithCityKits.values.first)
        XCTAssertEqual(try XCTUnwrap(model.vertices.map(\.y).min()), ground.high, accuracy: 0.001, "the hall's foot on the highest ground")
        let paved = try XCTUnwrap(builder.meshes.values.first)
        XCTAssertEqual(try XCTUnwrap(paved.vertices.map(\.y).max()), ground.high + 0.03, accuracy: 0.001)
        XCTAssertLessThan(try XCTUnwrap(paved.vertices.map(\.y).min()), ground.low - 0.2, "the wall reaches under the lowest ground")
        XCTAssertEqual(paved.indices.count / 3, 2 + 8, "the paving and four walls")
        // Beitou's slope: 4 m under one lot.
        var (steep, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: 25.1362, longitude: 121.5065, half: 300)
        let sx = ((steep.originX / cell).rounded(.down) + 0.5) * cell, sy = ((steep.originY / cell).rounded(.down) + 0.5) * cell
        let middle = steep.point(x: sx, y: sy, height: 0)
        XCTAssertFalse(steep.cityKitLotHolds(base: Map3DPoint(middle.x, steep.ground(x: sx, y: sy), middle.z), lot: 16))
    }

    /// Decision 1134: a civic lot with room for them draws the kits'
    /// models close up and a box round each building from farther; the
    /// school, clinic and fire station each on a 40 m lot (the city's
    /// standard), and the tall public office and the lot too small for
    /// any kit as decision 235 drew them.
    func testCivicLotsTakeTheKitsModelsWhereTheyFit() {
        let lot: Float = 38
        let school = Map3DScene.Builder.civicKitLayout(lot: lot, pick: 0.2, floors: 3, look: 0)
        XCTAssertEqual(school?.lot, 36, "the studio's school and gym")
        XCTAssertEqual(Map3DScene.Builder.civicKitLayout(lot: 30, pick: 0.2, floors: 3, look: 0)?.lot, 24, "the civic kit's school")
        XCTAssertEqual(Map3DScene.Builder.civicKitLayout(lot: 20, pick: 0.2, floors: 3, look: 0)?.lot, 16, "the kindergarten")
        XCTAssertNil(Map3DScene.Builder.civicKitLayout(lot: 14, pick: 0.2, floors: 3, look: 0))
        // Clinics and offices: the hospital or the library and clinic on
        // the largest lot; nothing for a tower.
        let offices = Set([0, 0.6].compactMap { Map3DScene.Builder.civicKitLayout(lot: lot, pick: 0.6, floors: 4, look: Float($0))?.lot })
        XCTAssertEqual(offices, [30, 33])
        XCTAssertNil(Map3DScene.Builder.civicKitLayout(lot: lot, pick: 0.6, floors: 5, look: 0), "a tower stays decision 235's")
        XCTAssertEqual(Map3DScene.Builder.civicKitLayout(lot: 26, pick: 0.6, floors: 3, look: 0.9)?.lot, 26)
        XCTAssertEqual(Map3DScene.Builder.civicKitLayout(lot: 20, pick: 0.6, floors: 3, look: 0.9)?.lot, 13, "the clinic alone")
        // Decision 1173: or the community hall, where the lot is too small
        // for two offices; its box from farther its tiles over its walls.
        let hall = Map3DScene.Builder.civicKitLayout(lot: 20, pick: 0.6, floors: 3, look: 0)
        XCTAssertEqual(hall?.lot, 16, "the community hall")
        XCTAssertEqual(hall?.boxes.map(\.top), [Map3DPalette.terracottaTile])
        XCTAssertEqual(hall?.boxes.first?.height ?? 0, 7.8, accuracy: 0.01)
        XCTAssertEqual(Map3DScene.Builder.civicKitLayout(lot: 15, pick: 0.6, floors: 3, look: 0)?.lot, 13, "too small for the hall")
        XCTAssertEqual(Map3DScene.Builder.civicKitLayout(lot: lot, pick: 0.9, floors: 3, look: 0)?.lot, 28, "fire station and police post")
        XCTAssertEqual(Map3DScene.Builder.civicKitLayout(lot: 20, pick: 0.9, floors: 3, look: 0)?.lot, 15)
        // Each layout's models stay within the lot it asks for, and each
        // has a box from farther (its buildings), each box within the lot.
        for layout in Map3DScene.Builder.cityKitSchools + Map3DScene.Builder.cityKitOffices + Map3DScene.Builder.cityKitFireStations
            + [Map3DScene.Builder.cityKitWorksYard] {
            let reach = layout.lot / 2 + 1
            XCTAssertFalse(layout.mesh.isEmpty)
            XCTAssertFalse(layout.boxes.isEmpty, "lot \(layout.lot)")
            XCTAssertTrue(layout.mesh.vertices.allSatisfy { abs($0.x) <= reach && abs($0.z) <= reach }, "lot \(layout.lot) spills over")
            for box in layout.boxes {
                XCTAssertLessThanOrEqual(abs(box.centre.x) + box.length / 2, reach, "lot \(layout.lot)")
                XCTAssertLessThanOrEqual(abs(box.centre.z) + box.width / 2, reach, "lot \(layout.lot)")
            }
            // No two boxes overlap (the buildings stand apart).
            for (index, a) in layout.boxes.enumerated() {
                for b in layout.boxes[(index + 1)...] {
                    let apart = abs(a.centre.x - b.centre.x) >= (a.length + b.length) / 2 - 0.01
                        || abs(a.centre.z - b.centre.z) >= (a.width + b.width) / 2 - 0.01
                    XCTAssertTrue(apart, "lot \(layout.lot): two buildings overlap")
                }
            }
            XCTAssertLessThan(layout.mesh.triangleCount, 6_000, "lot \(layout.lot)")
        }
    }

    /// Decision 1134: a civic lot's kit models are drawn close up only, the
    /// boxes in their place from the middle distance, and only the boxes
    /// in the far city; the layout faces the street it is given.
    func testACivicKitLotsModelsAreCloseUpAndItsBoxesFromFarther() throws {
        let world = GameWorld.newGame()
        let seed = try XCTUnwrap((Int32(0)..<200).lazy.map { (column: Int32) in (column, Int32(3)) }.first {
            map3DRandom($0.0, $0.1, salt: 1) < 0.45
        })
        func built(_ target: Map3DScene.Builder.Target, front: Map3DPoint) -> Map3DScene.Builder {
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            builder.target = target
            builder.addCivic(base: Map3DPoint(100, 0, 100), side: 40, density: 2, seed: seed, front: front)
            return builder
        }
        let near = built(.near, front: Map3DPoint(1, 0, 0))
        let close = near.closeMeshesWithCityKits.values.reduce(0) { $0 + $1.triangleCount }
        let standIn = near.standInMeshes.values.reduce(0) { $0 + $1.triangleCount }
        XCTAssertGreaterThan(close, 1_000, "the studio's school close up")
        XCTAssertTrue((2 * 10...2 * 12).contains(standIn), "a box round the school and one round the gym: \(standIn)")
        // In full, only the forecourt's paving.
        XCTAssertEqual(near.nearMeshes.values.reduce(0) { $0 + $1.triangleCount }, 2)
        XCTAssertFalse(near.shadows.isEmpty)
        let far = built(.far, front: Map3DPoint(1, 0, 0))
        XCTAssertTrue(far.closeMeshesWithCityKits.isEmpty && far.standInMeshes.isEmpty)
        XCTAssertFalse(far.farMeshes.isEmpty)
        // Facing east, the school (along the front) stands east of the
        // lot's middle; facing north, north of it.
        func schoolTop(_ builder: Map3DScene.Builder) -> Map3DPoint {
            let top = builder.closeMeshesWithCityKits.values.flatMap(\.vertices).filter { $0.y > 10.5 }.map(\.position)
            return top.reduce(.zero, +) * (1 / Float(max(top.count, 1)))
        }
        XCTAssertGreaterThan(schoolTop(near).x, 105)
        let north = built(.near, front: Map3DPoint(0, 0, -1))
        XCTAssertLessThan(schoolTop(north).z, 95)
    }

    /// Decision 1134: a quarter of the factories (decision 235's arched
    /// warehouse) the works kit's yard on a lot with room; the gable and
    /// sawtooth sheds a forklift and pipes before their doors close up.
    func testFactoriesTakeTheWorksKitCloseUp() {
        var yards = 0, aprons = 0
        for column in Int32(0)..<64 {
            let seed = (column, Int32(11))
            var builder = builder()
            builder.target = .near
            builder.addFactory(base: .zero, side: 40, seed: seed)
            let close = builder.closeMeshesWithCityKits.values.reduce(0) { $0 + $1.triangleCount }
            let kind = Int(map3DRandom(seed.0, seed.1, salt: 1) * 4)
            switch kind {
            case 2:
                XCTAssertFalse(builder.standInMeshes.isEmpty, "lot \(column): the yard's buildings boxed from farther")
                XCTAssertGreaterThan(close, 3_000, "lot \(column)")
                yards += 1
            case 3:
                XCTAssertEqual(close, 0, "lot \(column): the brick plant's yard is full")
            default:
                if close > 0 { aprons += 1 }
            }
        }
        XCTAssertGreaterThan(yards, 5)
        XCTAssertGreaterThan(aprons, 10)
    }

    /// A clinic's shadow lies under the clinic, its long side along the
    /// building's, and the canopy over its door stands out in front.
    func testAClinicsShadowAndCanopyFollowItsFootprint() throws {
        let world = GameWorld.newGame()
        for facing: Float in [0.3, 0.7] {
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            builder.target = .near
            let lot: Float = 60
            // r(6) < 0.5 faces north (along z), otherwise east (along x).
            builder.addClinic(base: Map3DPoint(100, 0, 100), lot: lot, floors: 4, r: { $0 == 6 ? facing : 0.3 })
            let length = lot * (0.6 + 0.3 * 0.2), width = lot * (0.4 + 0.3 * 0.15)
            let inner = Array(try XCTUnwrap(builder.shadows.values.first).vertices.prefix(4))
            let along = facing < 0.5 ? inner.map(\.z) : inner.map(\.x), across = facing < 0.5 ? inner.map(\.x) : inner.map(\.z)
            XCTAssertEqual(along.max()! - along.min()!, length, accuracy: 0.01, "facing \(facing)")
            XCTAssertEqual(across.max()! - across.min()!, width, accuracy: 0.01, "facing \(facing)")
            // The canopy, 3.2 m up: in front of the face, not inside.
            let canopy = builder.nearMeshes.values.flatMap(\.vertices).filter { $0.y > 3.3 && $0.y < 3.6 && $0.color == Map3DPalette.plant }
            XCTAssertFalse(canopy.isEmpty, "facing \(facing)")
            let out = canopy.map { facing < 0.5 ? 100 - $0.z : $0.x - 100 }
            XCTAssertGreaterThanOrEqual(out.min()!, length / 2 - 0.01, "facing \(facing): the canopy is inside the clinic")
        }
    }

    func testTheTownsHaveFactoriesSchoolsAndRoofRooms() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let world = try newGameLine(through: [towns[0], towns[1]])
        let scene = Map3DScene(world: world)
        let colors = Set(scene.chunks.flatMap(\.mesh.vertices).map(\.color))
        // Sheet-steel roofs, on factories and on the houses' roof rooms
        // (decision 370: in the model look).
        XCTAssertFalse(colors.isDisjoint(with: Map3DPalette.tinRoofs.flatMap { [$0, Map3DColor.shaded($0, 0.95), Map3DColor.shaded($0, 0.82)] }.map(Map3DLook.colour)))
        XCTAssertEqual(Map3DScene(world: world).chunks.map(\.mesh.vertices), scene.chunks.map(\.mesh.vertices))
    }
}
