import XCTest
@testable import GamePresentation

/// Decisions 906, 2306 and 2370: the local studio's TEMU1000 (the Taroko).
final class Map3DTEMU1000Tests: XCTestCase {
    func testIndependentUnitsAndAssembly() {
        let parts = Map3DTEMU1000.Unit.allCases.map(Map3DTEMU1000.model)
        let all = Map3DTEMU1000.formation()
        XCTAssertEqual(parts.count, 4)
        XCTAssertEqual(all.triangleCount, Map3DTEMU1000.order.reduce(0) { $0 + Map3DTEMU1000.model($1).triangleCount })
        // The studio's eight cars pass one model file's limit, as the
        // TEMU2000's do.
        XCTAssertGreaterThan(all.triangleCount, Map3DModelPack.Model.maximumTriangles)
        XCTAssertEqual(Map3DTEMU1000.order.first, .trailing)
        XCTAssertEqual(Map3DTEMU1000.order.last, .leading)
        XCTAssertEqual(Map3DTEMU1000.order.filter { $0 == .pantograph }.count, 2)
        // Each car its real length: 2 × 21.995 + 6 × 20.5.
        XCTAssertEqual(all.length, 166.99, accuracy: 0.05)
        XCTAssertEqual(Map3DTEMU1000.model(.leading).length, Map3DTEMU1000.cabLength, accuracy: 0.01)
        XCTAssertEqual(Map3DTEMU1000.model(.middle).length, Map3DTEMU1000.carLength, accuracy: 0.01)
        // The studio's wheel flanges 25 mm under the rail's top.
        XCTAssertTrue(parts.allSatisfy { abs($0.minimum.z + 0.025) < 0.012 })
        XCTAssertGreaterThan(Map3DTEMU1000.model(.pantograph).vertices.filter { $0.color == Map3DPalette.dark && $0.z > 3.8 }.count, 0)
    }

    /// The trailing cab is the leading one turned round: its nose at −x.
    func testTheTrailingCabIsTheLeadingOneTurned() {
        let lead = Map3DTEMU1000.model(.leading), trail = Map3DTEMU1000.model(.trailing)
        XCTAssertEqual(lead.triangleCount, trail.triangleCount)
        XCTAssertEqual(trail.minimum.x, -lead.maximum.x, accuracy: 0.001)
        XCTAssertEqual(trail.maximum.x, -lead.minimum.x, accuracy: 0.001)
        let lamps = Map3DTEMU1000.model(.trailing, far: false, lamps: true).vertices.filter(\.glows)
        XCTAssertFalse(lamps.isEmpty)
        XCTAssertTrue(lamps.allSatisfy { $0.x < 0 }, "its lamps at −x")
    }

    /// The orange band is the band's only colour, on every car near and
    /// far, so a later livery can change that one colour.
    func testTheBandIsTheRealOrange() {
        XCTAssertEqual(Map3DTEMU1000.band, Map3DColor.rgb(0xEE8A22))
        for unit in Map3DTEMU1000.Unit.allCases {
            for far in [false, true] {
                XCTAssertTrue(Map3DTEMU1000.model(unit, far: far).vertices.contains { $0.color == Map3DTEMU1000.band }, "\(unit) far \(far)")
            }
        }
    }

    func testOperatingTarokoUsesTheStudiosCars() throws {
        let pack = Map3DModelPack.standard
        let layout = try XCTUnwrap(pack.layout(forType: "taroko", count: 8))
        XCTAssertEqual(layout.count, 8)
        let names = layout.map { pack.models[$0.model].name }
        XCTAssertEqual(names.first, "set-taroko-head")
        XCTAssertEqual(names.last, "set-taroko-tail")
        XCTAssertEqual(names.filter { $0 == "set-taroko-panto" }.count, 2)
        XCTAssertFalse(pack.isTurned(forType: "taroko", carIndex: 7, count: 8))
        XCTAssertEqual(pack.models[layout[0].model].triangleCount, Map3DTEMU1000.model(.leading).triangleCount)
        XCTAssertTrue(layout.allSatisfy { $0.gap == 0 })
        XCTAssertEqual(layout.reduce(0) { $0 + $1.length }, 166.99, accuracy: 0.05)
    }

    /// Decision 2306: the cab's glass is a paint of its own, on the cab cars
    /// alone, near and far, from ``Map3DTEMU1000/cabGlassFrom`` on; the
    /// saloon's is behind it. At night the saloon's windows are lit and the
    /// cab's are not.
    func testTheCabGlassIsItsOwnAndDarkAtNight() throws {
        XCTAssertEqual(Map3DTEMU1000.meshPalette.count, 12)
        XCTAssertEqual(Map3DTEMU1000.meshPalette[Map3DTEMU1000.cabGlassIndex], Map3DTEMU1000.passengerGlass)
        XCTAssertEqual(Map3DTEMU1000.meshPalette[Map3DTEMU1000.glassIndex], Map3DTEMU1000.passengerGlass)
        let pack = Map3DModelPack.standard, from = Map3DTEMU1000.cabGlassFrom
        for name in ["set-taroko-head", "set-taroko-tail", "set-tarokoFar-head", "set-tarokoFar-tail"] {
            XCTAssertEqual(Map3DTrainLights.cabReach(for: name), Map3DTEMU1000.cabReach, name)
            let nose: Float = name.hasSuffix("head") ? 1 : -1
            let index = try XCTUnwrap(pack.index(of: name), name), car = pack.models[index]
            var cab = 0, saloon = 0
            for first in stride(from: 0, to: car.vertices.count, by: 3) where car.vertices[first].layer == Map3DVertex.trainGlass {
                let xs = car.vertices[first ..< first + 3].map { $0.x * nose }
                XCTAssertTrue(xs.allSatisfy { $0 > from } || xs.allSatisfy { $0 < from }, name)
                if xs[0] > from { cab += 1 } else { saloon += 1 }
            }
            XCTAssertGreaterThan(cab, 0, name)
            XCTAssertGreaterThan(saloon, 0, name)
            let panes = pack.models[try XCTUnwrap(pack.lights[index]?.windows, name)]
            XCTAssertEqual(panes.triangleCount, saloon, name)
            XCTAssertTrue(panes.vertices.allSatisfy { $0.x * nose < from }, name)
        }
    }

    /// Decision 2306: two single plug doors a side on each car: out 18 mm,
    /// then 0.72 m along the wall, as the models' own check sweeps them.
    func testEveryCarOpensTwoPlugDoorsASide() throws {
        let pack = Map3DModelPack.standard
        for role in ["head", "car", "panto", "tail"] {
            let name = "set-taroko-\(role)"
            let doors = try XCTUnwrap(Map3DTrainDoors.definitions[name], name)
            XCTAssertEqual(doors.filter { $0.side > 0 }.count, 2, name)
            XCTAssertEqual(doors.filter { $0.side < 0 }.count, 2, name)
            let rig = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name)
            XCTAssertEqual(rig.leaves.count, 4, name)
            XCTAssertFalse(rig.slidesInside, name)
            XCTAssertTrue(rig.leaves.allSatisfy { abs($0.travel) == 0.72 }, name)
            // Shut, before they come out, no leaf reaches the dark plate behind its opening.
            for leaf in rig.leaves {
                let inner = try XCTUnwrap(rig.mesh.vertices[leaf.vertices].map { abs($0.y) }.min(), name)
                let plate = try XCTUnwrap(rig.backings[leaf.side].flatMap { rig.mesh.vertices[$0].map { abs($0.y) }.max() }, name)
                XCTAssertGreaterThan(inner, plate + 0.01, name)
            }
        }
    }

    /// Decision 2370: as on the real train, every car's shoulders stay full
    /// beside its roof units, and the upper head lamps sit at the real
    /// train's height, not on a raised forehead.
    func testTheShouldersAreFullAndTheUpperLampsLow() throws {
        /// Half the car's width where the plane `z` cuts its paint, within `reach` of mid-car.
        func half(_ model: Map3DModelPack.Model, at z: Float, reach: Float) -> Float {
            var widest: Float = 0
            for first in stride(from: 0, to: model.vertices.count, by: 3) {
                let corners = model.vertices[first ..< first + 3].map { $0 }
                for (a, b) in [(corners[0], corners[1]), (corners[1], corners[2]), (corners[2], corners[0])]
                where abs(a.x) < reach && abs(b.x) < reach && (a.z - z) * (b.z - z) < 0 {
                    widest = max(widest, abs(a.y + (b.y - a.y) * (z - a.z) / (b.z - a.z)))
                }
            }
            return widest
        }
        for unit in Map3DTEMU1000.Unit.allCases {
            for far in [false, true] {
                let car = Map3DTEMU1000.model(unit, far: far)
                XCTAssertGreaterThan(half(car, at: 3.45, reach: 12), 1.24, "\(unit) far \(far)")
                XCTAssertGreaterThan(half(car, at: 3.2, reach: 12), 1.36, "\(unit) far \(far)")
                XCTAssertLessThan(half(car, at: 3.8, reach: 12), 0.86, "\(unit) far \(far): the roof units' width")
            }
        }
        for unit in [Map3DTEMU1000.Unit.leading, .trailing] {
            for far in [false, true] {
                let upper = Map3DTEMU1000.model(unit, far: far, lamps: true).vertices.filter { $0.glows && $0.z > 3 }
                XCTAssertFalse(upper.isEmpty, "\(unit) far \(far)")
                XCTAssertTrue(upper.allSatisfy { $0.z > 3.3 && $0.z < 3.47 && abs($0.y) < 0.2 }, "\(unit) far \(far)")
            }
        }
    }

    /// The cab cars' own lamps lit, at the nose: the head lamps white and
    /// the tail lamps red; none on the cars between.
    func testTheCabCarsLightTheirOwnLamps() {
        for far in [false, true] {
            for (unit, nose) in [(Map3DTEMU1000.Unit.leading, Float(1)), (.trailing, -1)] {
                let lit = Map3DTEMU1000.model(unit, far: far, lamps: true).vertices.filter(\.glows)
                XCTAssertEqual(Set(lit.map(\.color)), [Map3DTrainStyle.headlamp, Map3DPalette.lantern], "\(unit) far \(far)")
                XCTAssertTrue(lit.allSatisfy { $0.x * nose > 8 }, "\(unit) far \(far): at its nose")
                XCTAssertFalse(Map3DTEMU1000.model(unit, far: far).vertices.contains(where: \.glows), "\(unit): the studies' unlit")
            }
            XCTAssertFalse(Map3DTEMU1000.model(.middle, far: far).vertices.contains(where: \.glows))
        }
    }
}
