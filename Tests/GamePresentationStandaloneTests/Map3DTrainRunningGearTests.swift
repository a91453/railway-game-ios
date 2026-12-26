@testable import GamePresentation
import XCTest

/// Decision 2246: the bogies and the underfloor equipment shared by the
/// trains made in code (``Map3DTrainRunningGear``): round wheels on the
/// rails of their gauge, frames and springs that hold together, and no
/// empty belly between one bogie and the next.
final class Map3DTrainRunningGearTests: XCTestCase {
    private struct Car {
        let name: String
        let model: Map3DModelPack.Model
        let gauge: Float
        let radius: Float
        let axles: Int
        /// The floor's underside, and where the equipment stands between
        /// the bogies (none on a high-speed car, behind its skirts).
        let seat: Float
        let belly: ClosedRange<Float>?
    }

    /// Every train that takes the shared recipe, each of its cars' kinds.
    private var cars: [Car] {
        let narrow = Map3DTrainRunningGear.narrowGauge, standard = Map3DTrainRunningGear.standardGauge
        var cars: [Car] = []
        for style in Map3DTrainStyle.all {
            for cab in [true, false] {
                for detail in [Map3DTrainShell.Detail.near, .far] {
                    let shell = Map3DTrainShell(style: style, cab: cab, detail: detail)
                    let reach = shell.axles.last! + 0.28 + 0.6
                    cars.append(Car(name: "\(style.name) cab \(cab) \(detail)", model: shell.model(named: style.name), gauge: style.gauge, radius: 0.43,
                                    axles: 4, seat: shell.seat,
                                    belly: style.skirtCover ? nil : shell.bogieCentres[0] + reach...shell.bogieCentres[1] - reach))
                }
            }
        }
        for far in [false, true] {
            cars += [Map3DC371.model(.dm, far: far), Map3DC371.model(.t, far: far), Map3DC381.model(.dm, far: far), Map3DC381.model(.m, far: far)]
                .map { Car(name: "\($0.name) \(far)", model: $0, gauge: standard, radius: 0.425, axles: 4, seat: 0.92, belly: -6.3...6.3) }
            cars += [Map3DC341.model(.dm, far: far), Map3DC341.model(.t, far: far)]
                .map { Car(name: "\($0.name) \(far)", model: $0, gauge: standard, radius: 0.42, axles: 4, seat: 0.88, belly: -5.9...5.9) }
            cars.append(Car(name: "E200 \(far)", model: Map3DTrainShapeRefresh.model("refresh-e200", far: far), gauge: narrow, radius: 0.51,
                            axles: 6, seat: 0.99, belly: -3.0...3.0))
        }
        cars += Map3DFourCarMetro.Unit.allCases.map {
            Car(name: "four \($0)", model: Map3DFourCarMetro.model($0), gauge: standard, radius: 0.38, axles: 4, seat: 0.78, belly: -2.4...2.4)
        }
        cars += Map3DThreeCarUrban.Unit.allCases.map {
            Car(name: "urban \($0)", model: Map3DThreeCarUrban.model($0), gauge: narrow, radius: 0.34, axles: 4, seat: 0.59, belly: -3.4...3.4)
        }
        cars += Map3DGreenCommuter.Unit.allCases.map {
            Car(name: "commuter \($0)", model: Map3DGreenCommuter.model($0), gauge: narrow, radius: 0.38, axles: 4, seat: 0.68, belly: -5.0...5.0)
        }
        cars += Map3DSevenCarBlue.Unit.allCases.map {
            Car(name: "seven \($0)", model: Map3DSevenCarBlue.model($0), gauge: standard, radius: 0.25, axles: 4, seat: 0.55, belly: -0.9...0.9)
        }
        return cars
    }

    private func triangles(_ model: Map3DModelPack.Model) -> [[Map3DVertex]] {
        stride(from: 0, to: model.vertices.count, by: 3).map { Array(model.vertices[$0..<$0 + 3]) }
    }

    /// The groups of `values` more than `gap` apart.
    private func groups(_ values: [Float], gap: Float) -> [[Float]] {
        var groups: [[Float]] = []
        for value in values.sorted() {
            if let last = groups.last?.last, value - last <= gap { groups[groups.count - 1].append(value) } else { groups.append([value]) }
        }
        return groups
    }

    func testEveryWheelIsATwelveSidedDiscOnTheRailOfItsGauge() {
        for car in cars {
            let faces = triangles(car.model).filter { $0[0].color == Map3DTrainRunningGear.wheel && abs($0[0].ny) > 0.99 }.flatMap { $0 }
            XCTAssertEqual(faces.map(\.z).min() ?? -1, 0, accuracy: 0.001, "\(car.name): on the rail")
            XCTAssertEqual(faces.map(\.z).max() ?? -1, 2 * car.radius, accuracy: 0.001, car.name)
            for side: Float in [-1, 1] {
                let own = faces.filter { $0.y * side > 0 }
                let wheels = groups(own.map(\.x), gap: 0.6 * car.radius)
                XCTAssertEqual(wheels.count, car.axles, "\(car.name): a wheel an axle a side")
                for wheel in wheels {
                    let middle = (wheel.first! + wheel.last!) / 2
                    let corners = Set(own.filter { abs($0.x - middle) <= car.radius + 0.01 }.map {
                        [Int((($0.x - middle) * 200).rounded()), Int(($0.z * 200).rounded())]
                    })
                    XCTAssertEqual(corners.count, Map3DTrainRunningGear.wheelSides, "\(car.name): the wheel at \(middle)")
                }
                // The tread over the rail: its middle within a hand's breadth.
                let across = own.map { abs($0.y) }
                XCTAssertLessThan(across.min() ?? 9, car.gauge / 2, car.name)
                XCTAssertGreaterThan(across.max() ?? 0, car.gauge / 2 + 0.05, car.name)
                XCTAssertLessThan(across.max() ?? 9, car.gauge / 2 + 0.15, car.name)
            }
            XCTAssertFalse(car.model.vertices.contains { $0.color == Map3DStreetModel.tyre }, "\(car.name): no near-black wheel is left")
        }
    }

    /// Looked at from the side, something hangs from the floor all the way
    /// from one bogie to the other: nothing of the ground behind shows
    /// through just under the floor.
    func testNoBellyIsEmptyBetweenTheBogies() {
        for car in cars {
            guard let belly = car.belly else { continue }
            let sides = triangles(car.model).filter { $0[0].ny > 0.99 && $0[0].z < car.seat + 0.3 }
            var open: [Float] = []
            for x in stride(from: belly.lowerBound, through: belly.upperBound, by: 0.05) {
                let z = car.seat - 0.06
                let hit = sides.contains { t in
                    func cross(_ a: Map3DVertex, _ b: Map3DVertex) -> Float { (b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x) }
                    let s = [cross(t[0], t[1]), cross(t[1], t[2]), cross(t[2], t[0])]
                    return s.allSatisfy { $0 >= 0 } || s.allSatisfy { $0 <= 0 }
                }
                if !hit { open.append(x) }
            }
            XCTAssertEqual(open, [], "\(car.name): the ground shows through under the floor")
        }
    }

    func testTheEquipmentClearsTheRailAndStaysInsideTheBody() {
        for car in cars {
            let gear: Set<UInt32> = Set([Map3DTrainRunningGear.frame, Map3DTrainRunningGear.deep, Map3DTrainRunningGear.spring]
                .flatMap { colour in [1, 0.92, 0.86, 0.80, 0.70].map { Map3DColor.shaded(colour, $0) } })
            let ends = car.axles == 6 ? Float(7) : (car.model.maximum.x - 1.2)
            let low = car.model.vertices.filter { gear.contains($0.color) && $0.z < car.seat - 0.02 && abs($0.x) < ends }
            XCTAssertFalse(low.isEmpty, car.name)
            XCTAssertGreaterThan(low.map(\.z).min() ?? 0, 0.15, "\(car.name): over the rail")
            let body = max(car.model.maximum.y, -car.model.minimum.y)
            XCTAssertLessThan(low.map { abs($0.y) }.max() ?? 9, body - 0.05, "\(car.name): inside the car's own width")
        }
    }

    // MARK: The parts

    /// Bogies and equipment alone, of every size the trains use.
    private var parts: [(name: String, mesh: Map3DMesh, seat: Float)] {
        let sizes: [(String, Float, [Float], Float, Float)] = [
            ("shell", 1.067, [-1.05, 1.05], 0.43, 0.56), ("low shell", 1.067, [-1.05, 1.05], 0.43, 0.49),
            ("C371", 1.435, [-1.15, 1.15], 0.425, 0.92), ("four", 1.435, [-0.78, 0.78], 0.38, 0.78),
            ("urban", 1.067, [-0.84, 0.84], 0.34, 0.59), ("commuter", 1.067, [-1.02, 1.02], 0.38, 0.68),
            ("seven", 1.435, [-0.52, 0.52], 0.25, 0.55), ("E200", 1.067, [-1.5, 0, 1.5], 0.51, 0.99),
        ]
        return sizes.flatMap { name, gauge, axles, radius, seat -> [(name: String, mesh: Map3DMesh, seat: Float)] in
            [Map3DTrainRunningGear.Detail.near, .plain].flatMap { detail -> [(name: String, mesh: Map3DMesh, seat: Float)] in
                var bogie = StationKitBuilder(), floor = StationKitBuilder()
                bogie.trainBogie(at: 0, Map3DTrainRunningGear(gauge: gauge, axles: axles, radius: radius, seat: seat, detail: detail))
                floor.trainUnderfloor(from: -5, to: 5, halfWidth: 1.2, bottom: 0.26, seat: seat, detail: detail)
                return [("\(name) bogie \(detail)", bogie.mesh, seat), ("\(name) equipment \(detail)", floor.mesh, seat)]
            }
        }
    }

    private func corners(_ mesh: Map3DMesh) -> [[Map3DVertex]] {
        stride(from: 0, to: mesh.indices.count, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] } }
    }

    func testEveryPartIsAClosedSolidFacingOut() {
        struct Point: Hashable {
            let x, y, z: Int
            init(_ v: Map3DVertex) { (x, y, z) = (Int((v.x * 10_000).rounded()), Int((v.y * 10_000).rounded()), Int((v.z * 10_000).rounded())) }
        }
        struct Edge: Hashable { let a, b: Point }
        for (name, mesh, _) in parts {
            var edges: [Edge: Int] = [:]
            var volume: Float = 0
            for t in corners(mesh) {
                let n = (t[1].position - t[0].position).cross(t[2].position - t[0].position)
                XCTAssertGreaterThan(n.length, 1e-5, "\(name): a triangle with no area")
                XCTAssertGreaterThan(n.dot(Map3DPoint(t[0].nx, t[0].ny, t[0].nz)), 0, "\(name): the normal its corners give")
                volume += t[0].position.dot(t[1].position.cross(t[2].position)) / 6
                for i in 0..<3 { edges[Edge(a: Point(t[i]), b: Point(t[(i + 1) % 3])), default: 0] += 1 }
            }
            // Each edge run once each way: closed, and wound one way over.
            let open = edges.filter { $0.value != edges[Edge(a: $0.key.b, b: $0.key.a)] }
            XCTAssertTrue(open.isEmpty, "\(name): \(open.count) open edges")
            XCTAssertGreaterThan(volume, 0, "\(name): faces out")
        }
    }

    /// Two faces the same way in one plane, or under a centimetre apart,
    /// flicker where they overlap: none of the parts' upright and level
    /// faces do. (The tops sunk into the floor are never seen.)
    func testNoTwoFacesOverlapInOnePlane() {
        for (name, mesh, seat) in parts {
            let all = corners(mesh)
            var faces: [(axis: Int, sign: Bool, at: Float, low: (Float, Float), high: (Float, Float), index: Int)] = []
            // Boxes' faces, two triangles each in a row, as the builder adds them.
            var index = 0
            while index + 1 < all.count {
                let a = all[index], b = all[index + 1]
                let n = [a[0].nx, a[0].ny, a[0].nz], m = [b[0].nx, b[0].ny, b[0].nz]
                guard n == m, let axis = n.firstIndex(where: { abs($0) > 0.999 }) else { index += 1; continue }
                let points = (a + b).map { [$0.x, $0.y, $0.z] }, u = (axis + 1) % 3, v = (axis + 2) % 3
                let us = points.map { $0[u] }, vs = points.map { $0[v] }
                // A whole rectangle (a wheel's or a tube's fan is not).
                let buried = axis == 1 && n[1] > 0 && points[0][1] > seat
                if !buried, points.allSatisfy({ ($0[u] == us.min()! || $0[u] == us.max()!) && ($0[v] == vs.min()! || $0[v] == vs.max()!) }) {
                    faces.append((axis, n[axis] > 0, points[0][axis], (us.min()!, vs.min()!), (us.max()!, vs.max()!), index))
                    index += 2
                } else {
                    index += 1
                }
            }
            XCTAssertGreaterThan(faces.count, 4, name)
            for (i, a) in faces.enumerated() {
                for b in faces[(i + 1)...] where a.axis == b.axis && a.sign == b.sign && abs(a.at - b.at) < 0.0095 {
                    let width = min(a.high.0, b.high.0) - max(a.low.0, b.low.0), height = min(a.high.1, b.high.1) - max(a.low.1, b.low.1)
                    XCTAssertFalse(width > 0.005 && height > 0.005, "\(name): axis \(a.axis) at \(a.at) and \(b.at), \(width) by \(height) m")
                }
            }
        }
    }

    /// The paints are the palette's, and no shade of them is taken for a
    /// window or for a stainless body (``Map3DTrainMaterial``).
    func testThePaintsAreNeitherGlassNorStainless() {
        let paints = [Map3DTrainRunningGear.wheel, Map3DTrainRunningGear.frame, Map3DTrainRunningGear.deep, Map3DTrainRunningGear.spring]
        for paint in paints {
            // (A spring is only seen from its side: its ends are sunk.)
            for shade: Float in paint == Map3DTrainRunningGear.spring ? [0.80] : [1, 0.92, 0.86, 0.80, 0.70] {
                XCTAssertFalse(Map3DTrainMaterial.isGlassColour(Map3DColor.shaded(paint, shade)), "\(String(paint, radix: 16)) × \(shade)")
                XCTAssertFalse(Map3DTrainMaterial.isSteelColour(Map3DColor.shaded(paint, shade)), "\(String(paint, radix: 16)) × \(shade)")
            }
        }
        XCTAssertEqual(Set(paints).count, 4)
    }
}
