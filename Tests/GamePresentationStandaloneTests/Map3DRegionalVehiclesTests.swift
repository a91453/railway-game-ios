@testable import GamePresentation
import XCTest

/// Decision 2336: the regions' lorries, and Japan's and Finland's taxis.
final class Map3DRegionalVehiclesTests: XCTestCase {
    private typealias Pool = Map3DStreetVehiclesWaveB1
    private static let lorries: [Pool.Kind] = [.heavyTruckTaiwan, .heavyTruckJapan, .heavyTruckHongKong, .heavyTruckFinland]
    private static let taxis: [Pool.Kind] = [.japanTaxi, .finlandTaxi]

    private func area(_ corners: ArraySlice<Map3DVertex>) -> Float {
        let p = corners.map(\.position)
        return (p[1] - p[0]).cross(p[2] - p[0]).length / 2
    }

    func testTheyFollowTheEncodedPrototypes() throws {
        XCTAssertEqual(Pool.prototypes.count, 28)
        XCTAssertEqual(Array(Pool.prototypes.dropFirst(16)).map(\.kind), Pool.Kind.regionalKinds.flatMap { [$0, $0] })
        XCTAssertEqual(Set(Pool.prototypes.map(\.meshKey)).count, 28)
        for (index, entry) in Pool.prototypes.enumerated().dropFirst(16) {
            XCTAssertEqual(Pool.prototypeIndex(for: entry.kind, far: entry.far), index)
            XCTAssertEqual(try XCTUnwrap(Pool.prototypeModel(at: index)).name, entry.meshKey)
            XCTAssertNil(Map3DModelPack.standard.index(of: entry.meshKey), "the pack is as it was")
        }
        XCTAssertNil(Map3DRegionalVehicles.model(.fireTruck, far: false))
    }

    /// As big as they say, on their wheels, in the middle; no face without
    /// an area; every solid closed with its faces out; few triangles.
    func testTheirMeshesAreSoundAndSmall() throws {
        for kind in Pool.Kind.regionalKinds {
            let lorry = Self.lorries.contains(kind), size = kind.size()
            var triangles: [Int] = []
            for far in [false, true] {
                let mesh = Pool.model(kind, far: far), name = mesh.name
                XCTAssertEqual(mesh.maximum.x - mesh.minimum.x, size.length, accuracy: 0.02, name)
                XCTAssertEqual(mesh.maximum.y - mesh.minimum.y, size.width, accuracy: 0.02, name)
                XCTAssertEqual(mesh.maximum.z, size.height, accuracy: 0.02, name)
                XCTAssertEqual(mesh.minimum.z, 0, accuracy: 0.01, name)
                XCTAssertEqual(mesh.minimum.x + mesh.maximum.x, 0, accuracy: 0.03, name)
                XCTAssertEqual(mesh.minimum.y + mesh.maximum.y, 0, accuracy: 0.01, name)
                for start in stride(from: 0, to: mesh.vertices.count, by: 3) {
                    XCTAssertGreaterThan(area(mesh.vertices[start..<start + 3]), 1e-6, "\(name) triangle \(start / 3)")
                }
                if lorry { XCTAssertTrue(Map3DClosedMeshAudit.audit(mesh).isClosedOutwardCCW, "\(name): \(Map3DClosedMeshAudit.audit(mesh))") }
                XCTAssertTrue(mesh.vertices.contains { $0.color >> 24 == 0 }, "\(name) has the instance's paint")
                let lit = mesh.vertices.filter { $0.layer == Map3DVertex.glowing }
                XCTAssertTrue(lit.contains { $0.x > size.length * 0.35 }, "\(name) headlamps")
                XCTAssertTrue(lit.contains { $0.x < -size.length * 0.35 }, "\(name) tail lamps")
                triangles.append(mesh.triangleCount)
            }
            print("MEASURE \(kind.rawValue) \(size) near \(triangles[0]) far \(triangles[1])")
            XCTAssertLessThan(triangles[1] * 2, triangles[0], "\(kind) from afar")
            // The lorries under decision 1666's largest, the taxis the
            // saloon and its signs.
            XCTAssertLessThanOrEqual(triangles[0], lorry ? 600 : Map3DTaiwanCars.model(.car).triangleCount + 350, "\(kind)")
            XCTAssertLessThanOrEqual(triangles[1], lorry ? 200 : 120, "\(kind) from afar")
        }
    }

    /// The taxis' own parts, which stand on the saloon every region has.
    func testTheTaxisSignsAreClosedSolids() {
        for far in [false, true] {
            var japan = Map3DRegionalVehicles.Solid(), finland = japan
            Map3DRegionalVehicles.addJapanSigns(to: &japan, far: far)
            Map3DRegionalVehicles.addTaksiLight(to: &finland, letters: !far)
            for (name, solid) in [("japan", japan), ("finland", finland)] {
                let audit = Map3DClosedMeshAudit.audit(solid.model(named: name))
                XCTAssertTrue(audit.isClosedOutwardCCW, "\(name) far \(far): \(audit)")
            }
        }
    }

    /// Lit on its roof, and a plate at each end green with its number in
    /// white: never a white plate, a private car's.
    func testJapansTaxiHasItsLampAndGreenPlates() {
        let mesh = Pool.model(.japanTaxi)
        XCTAssertTrue(mesh.vertices.contains { $0.layer == Map3DVertex.glowing && $0.z > 1.55 })
        let green = Map3DRegionalVehicles.commercialPlate
        let (r, g, b) = (green & 0xFF, green >> 8 & 0xFF, green >> 16 & 0xFF)
        XCTAssertTrue(g > r + 20 && g > b, "green: \(r) \(g) \(b)")
        for end: Float in [1, -1] {
            let plate = mesh.vertices.filter { $0.color == green && $0.x * end > 0 }
            XCTAssertFalse(plate.isEmpty, "end \(end)")
            // 33 cm by 16.5 cm, as Japan's plates are.
            let ys = plate.map(\.y), zs = plate.map(\.z)
            XCTAssertEqual(ys.max()! - ys.min()!, 0.33, accuracy: 0.001)
            XCTAssertEqual(zs.max()! - zs.min()!, 0.165, accuracy: 0.001)
            // The number is on it, smaller all round, and stands out of it.
            let number = mesh.vertices.filter { $0.color == Map3DPalette.tileWhite && $0.x * end > 2.2 && abs($0.y) < 0.13 && $0.z > zs.min()! && $0.z < zs.max()! }
            XCTAssertFalse(number.isEmpty)
            XCTAssertGreaterThan(number.map { $0.x * end }.max()!, plate.map { $0.x * end }.max()!)
            XCTAssertLessThan(number.map(\.z).max()!, zs.max()!)
            XCTAssertGreaterThan(number.map(\.z).min()!, zs.min()!)
            // And both outside the saloon's own face there.
            let own = Map3DTaiwanCars.model(.car).vertices.filter { abs($0.y) < 0.5 && $0.z > zs.min()! - 0.05 && $0.z < zs.max()! + 0.05 }.map { $0.x * end }.max()!
            XCTAssertGreaterThan(plate.map { $0.x * end }.max()!, own - 0.001, "end \(end)")
        }
    }

    /// The yellow light, lit, with TAKSI across its front and its back.
    func testFinlandsTaxiHasItsYellowLight() {
        for far in [false, true] {
            let light = Pool.model(.finlandTaxi, far: far).vertices.filter { $0.color == Map3DRegionalVehicles.taksiYellow }
            XCTAssertFalse(light.isEmpty)
            XCTAssertTrue(light.allSatisfy { $0.layer == Map3DVertex.glowing && $0.z > 1.38 })
        }
        let yellow = Map3DRegionalVehicles.taksiYellow
        XCTAssertTrue(yellow & 0xFF > 200 && yellow >> 8 & 0xFF > 150 && yellow >> 16 & 0xFF < 120, "yellow")
        let letters = Pool.model(.finlandTaxi).vertices.filter { $0.color == Map3DRegionalVehicles.taksiLetters && $0.z > 1.44 }
        for end: Float in [1, -1] {
            let face = letters.filter { $0.x * end > 0 }
            // T on the reader's left: the car's right (-y) for one in front
            // of it, its left (+y) for one behind.
            let first = face.filter { $0.y * end < -0.17 }, last = face.filter { $0.y * end > 0.21 }
            XCTAssertFalse(first.isEmpty, "T, end \(end)")
            XCTAssertFalse(last.isEmpty, "I, end \(end)")
            XCTAssertTrue(face.allSatisfy { abs($0.x) > 0.075 && $0.z < 1.6 })
        }
    }

    /// No flat piece lies in the plane of another colour's, which would
    /// flicker: every pair of faces in one plane, facing alike and
    /// overlapping, is one colour.
    func testNoTwoColoursShareAPlane() {
        for kind in Self.lorries {
            for far in [false, true] {
                let mesh = Pool.model(kind, far: far)
                let faces = stride(from: 0, to: mesh.vertices.count, by: 3).map { Array(mesh.vertices[$0..<$0 + 3]) }
                for (number, a) in faces.enumerated() {
                    let n = Map3DPoint(a[0].nx, a[0].ny, a[0].nz)
                    for b in faces.dropFirst(number + 1) where a[0].color != b[0].color {
                        let m = Map3DPoint(b[0].nx, b[0].ny, b[0].nz)
                        guard n.dot(m) > 0.999, abs(n.dot(b[0].position - a[0].position)) < 0.002 else { continue }
                        XCTAssertFalse(overlap(a.map(\.position), b.map(\.position), normal: n), "\(mesh.name): \(a.map(\.position)) \(b.map(\.position))")
                    }
                }
            }
        }
    }

    /// Whether two triangles in one plane overlap by more than a sliver.
    private func overlap(_ a: [Map3DPoint], _ b: [Map3DPoint], normal: Map3DPoint) -> Bool {
        for (first, second) in [(a, b), (b, a)] {
            for index in 0..<3 {
                let edge = first[(index + 1) % 3] - first[index]
                guard let out = edge.cross(normal).normalized else { continue }
                if second.allSatisfy({ ($0 - first[index]).dot(out) > -0.002 }) { return false }
            }
        }
        return true
    }
}
