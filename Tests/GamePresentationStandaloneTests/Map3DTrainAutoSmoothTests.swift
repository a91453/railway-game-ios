import Foundation
import XCTest
@testable import GamePresentation

/// Decisions 2268 and 2281: a studio train's painted curves are lit as
/// curves (``Map3DTrainNormals``), across a livery's bands too, and nothing
/// else about it changes.
final class Map3DTrainAutoSmoothTests: XCTestCase {
    private static let white = Map3DColor.rgb(0xE8E8E8), orange = Map3DColor.rgb(0xE06820)
    private static let palette: [UInt32] = [white, orange, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp]
    private typealias Triangle = (Int, Int, Int, paint: Int)

    /// A mesh as `glb_to_swift.py` encodes it, decoded as a train's: paint 2
    /// its glass, paint 3 its lamps.
    private func decoded(_ points: [Map3DPoint], _ triangles: [Triangle], smooth: Bool? = nil) throws -> [Map3DVertex] {
        var bytes: [UInt8] = []
        func u16(_ n: Int) { bytes += [UInt8(n & 255), UInt8(n >> 8 & 255)] }
        u16(points.count)
        for p in points { for v in [p.x, p.y, p.z] { u16(Int(UInt16(bitPattern: Int16((v * 1000).rounded())))) } }
        u16(triangles.count)
        for t in triangles { u16(t.0); u16(t.1); u16(t.2); bytes.append(UInt8(t.paint)) }
        let model = try XCTUnwrap(Map3DRedCommuter.decodedMesh(bytes, named: "test", palette: Self.palette, glass: 2, lamps: [3], smooth: smooth))
        return model.vertices
    }

    /// Panels along y, one after another, each turned `degrees` from the one
    /// before it and `paints` its colour: panel n is triangles 2n and 2n + 1,
    /// its seam with the next at points 2n + 2 and 2n + 3.
    private func bent(_ degrees: Float, paints: [Int], widths: [Float]? = nil) throws -> [Map3DVertex] {
        var points = [Map3DPoint(0, 0, 0), Map3DPoint(0, 4, 0)], at = Map3DPoint(0, 0, 0)
        var triangles: [Triangle] = []
        for (n, paint) in paints.enumerated() {
            let angle = Float(n) * degrees * .pi / 180
            at = at + Map3DPoint(cos(angle), 0, -sin(angle)) * (widths?[n] ?? 2)
            points += [at, at + Map3DPoint(0, 4, 0)]
            triangles += [(2 * n, 2 * n + 2, 2 * n + 3, paint), (2 * n, 2 * n + 3, 2 * n + 1, paint)]
        }
        return try decoded(points, triangles)
    }

    private func normal(_ v: Map3DVertex) -> Map3DPoint { Map3DPoint(v.nx, v.ny, v.nz) }
    private func degrees(_ a: Map3DPoint, _ b: Map3DPoint) -> Float { acos(min(1, max(-1, a.dot(b)))) * 180 / .pi }

    /// The triangle's own normal, from its corners.
    private func own(_ v: [Map3DVertex], _ first: Int) throws -> Map3DPoint {
        try XCTUnwrap((v[first + 1].position - v[first].position).cross(v[first + 2].position - v[first].position).normalized)
    }

    private func assertFlat(_ vertices: [Map3DVertex], _ label: String = "", line: UInt = #line) throws {
        for first in stride(from: 0, to: vertices.count, by: 3) {
            let face = try own(vertices, first)
            for at in first..<first + 3 { XCTAssertEqual(normal(vertices[at]), face, "\(label) triangle \(first / 3)", line: line) }
        }
    }

    func testABoxKeepsItsHardEdges() throws {
        let points = (0..<8).map { Map3DPoint($0 & 1 == 0 ? -1 : 1, $0 & 2 == 0 ? -1.5 : 1.5, $0 & 4 == 0 ? 0 : 2) }
        let quads = [(0, 4, 6, 2), (1, 3, 7, 5), (0, 1, 5, 4), (2, 6, 7, 3), (0, 2, 3, 1), (4, 5, 7, 6)]
        let box = try decoded(points, quads.flatMap { [($0.0, $0.1, $0.2, paint: 0), ($0.0, $0.2, $0.3, paint: 0)] })
        XCTAssertEqual(box.count, 36)
        try assertFlat(box)
        XCTAssertTrue(box.allSatisfy { [$0.nx, $0.ny, $0.nz].filter { $0 == 0 }.count == 2 }, "each face looks along an axis")
    }

    /// At a 20° seam both panels' corners face the same way, halfway
    /// between the two; the outer corners stay their panel's own.
    func testACurvesSeamIsLitTheSameFromBothSides() throws {
        let v = try bent(20, paints: [0, 0, 0])
        let first = try own(v, 0), second = try own(v, 6), third = try own(v, 12)
        for (a, b, faces) in [(first, second, 0..<12), (second, third, 6..<18)] {
            let shared = Dictionary(grouping: faces, by: { v[$0].position }).values.filter { corners in
                corners.contains { $0 < faces.lowerBound + 6 } && corners.contains { $0 >= faces.lowerBound + 6 }
            }
            XCTAssertEqual(shared.count, 2, "a seam has two ends")
            for corners in shared {
                let lit = normal(v[corners[0]])
                XCTAssertTrue(corners.allSatisfy { normal(v[$0]) == lit }, "the same from both sides")
                XCTAssertEqual(lit.length, 1, accuracy: 1e-5)
                XCTAssertGreaterThan(degrees(lit, a), 5)
                XCTAssertGreaterThan(degrees(lit, b), 5)
                XCTAssertEqual(degrees(lit, a) + degrees(lit, b), 20, accuracy: 0.1, "between the two")
            }
        }
    }

    func testTheThresholdIsThirtyFiveDegrees() throws {
        XCTAssertEqual(Map3DTrainNormals.autoSmoothCosThreshold, cos(35 * Float.pi / 180), accuracy: 1e-6)
        try assertFlat(bent(36, paints: [0, 0]), "36°")
        let under = try bent(34, paints: [0, 0])
        XCTAssertTrue(try under.indices.contains { normal(under[$0]) != (try own(under, $0 / 3 * 3)) }, "34° is a curve")
    }

    /// The larger face counts for more: a wide wall by a narrow chamfer
    /// stays nearly its own way.
    func testAWideFaceCountsForMore() throws {
        let v = try bent(30, paints: [0, 0], widths: [6, 0.2])
        let wide = try own(v, 0), narrow = try own(v, 6)
        let seam = try XCTUnwrap(v[0..<6].map(normal).first { $0 != wide })
        XCTAssertLessThan(degrees(seam, wide), degrees(seam, narrow) / 4)
    }

    /// Decision 2281: a livery's band on one curved shell (white by orange
    /// at 12°) is lit the same from both sides of its edge, between the two.
    func testABandsEdgeOnACurveIsLitTheSameFromBothSides() throws {
        for paints in [[0, 1], [1, 0]] {
            let v = try bent(12, paints: paints)
            let first = try own(v, 0), second = try own(v, 6)
            let seam = Dictionary(grouping: 0..<12, by: { v[$0].position }).values.filter { corners in
                corners.contains { $0 < 6 } && corners.contains { $0 >= 6 }
            }
            XCTAssertEqual(seam.count, 2, "a seam has two ends")
            for corners in seam {
                let lit = normal(v[corners[0]])
                XCTAssertTrue(corners.allSatisfy { normal(v[$0]) == lit }, "the same from both sides")
                XCTAssertEqual(lit.length, 1, accuracy: 1e-5)
                XCTAssertGreaterThan(degrees(lit, first), 3)
                XCTAssertGreaterThan(degrees(lit, second), 3)
                XCTAssertEqual(degrees(lit, first) + degrees(lit, second), 12, accuracy: 0.1, "between the two")
            }
            XCTAssertEqual(v.map(\.color), paints.flatMap { [UInt32](repeating: Self.palette[$0], count: 6) }, "the band's edge is as sharp as it was")
        }
    }

    /// Two colours that meet at 25° or more (a door's frame, a fold in the
    /// body) keep their edge, where one colour is a curve up to 35°.
    func testTwoColoursKeepTheirEdgeFromTwentyFiveDegrees() throws {
        XCTAssertEqual(Map3DTrainNormals.crossColorSmoothCosThreshold, cos(25 * Float.pi / 180), accuracy: 1e-6)
        for angle: Float in [26, 30, 40] { try assertFlat(bent(angle, paints: [0, 1]), "\(angle)°") }
        let under = try bent(24, paints: [0, 1])
        XCTAssertTrue(try under.indices.contains { normal(under[$0]) != (try own(under, $0 / 3 * 3)) }, "24° is a curve")
        // White, white, orange, 30° apart: only the white seam is smoothed.
        let v = try bent(30, paints: [0, 0, 1])
        try assertFlat(Array(v[12..<18]), "the orange panel")
        let middle = try own(v, 6)
        for corner in v[6..<12] where v[12..<18].contains(where: { $0.position == corner.position }) {
            XCTAssertEqual(normal(corner), middle, "the white panel at the orange one")
        }
        XCTAssertTrue(v[6..<12].contains { normal($0) != middle }, "the white seam is a curve")
    }

    /// Glass and lamps are never smoothed, nor the paint by them, however
    /// little they turn from it.
    func testGlassAndLampsStayHard() throws {
        for angle: Float in [5, 15] {
            for paints in [[0, 2], [2, 0], [1, 2], [0, 3], [3, 0], [1, 3], [2, 2], [3, 3], [2, 3]] {
                try assertFlat(bent(angle, paints: paints), "\(paints) at \(angle)°")
            }
        }
    }

    /// A mesh that names no glass is no train's, unless it says so.
    func testOnlyATrainsMeshIsSmoothed() throws {
        for node in Map3DOldUndergroundStation.Node.allCases {
            try assertFlat(try XCTUnwrap(Map3DOldUndergroundStation.model(node)).vertices, node.rawValue)
        }
        try assertFlat(Map3DRouteBuses.articulatedModel().vertices, "the articulated bus")
    }

    // MARK: Real cars

    private struct Car {
        let name: String, encoded: String?, palette: [UInt32], glass: Int, cabGlass: Int?
        /// The share of its corners that must be smoothed, at the least.
        let least: Double

        func vertices(smooth: Bool) throws -> [Map3DVertex] {
            let data = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(encoded, name), options: .ignoreUnknownCharacters), name)
            return try XCTUnwrap(Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: palette, glass: glass, cabGlass: cabGlass,
                                                              smooth: smooth), name).vertices
        }
    }

    private static let cars: [Car] = {
        func cars(_ meshes: [String: String], _ palette: [UInt32], _ glass: Int, _ cabGlass: Int?, _ leasts: [String: Double]) -> [Car] {
            leasts.sorted { $0.key < $1.key }.map {
                Car(name: $0.key, encoded: meshes[$0.key], palette: palette, glass: glass, cabGlass: cabGlass, least: $0.value)
            }
        }
        typealias East = Map3DMTREastRailLine
        typealias Urban = Map3DMTRUrbanLine
        typealias Shinkansen = Map3DShinkansen500
        typealias HighSpeed = Map3DTHSR700T
        return cars(East.encoded, East.meshPalette, East.glassIndex, East.cabGlassIndex,
                    ["mtr-east-rail-line-cab": 0.25, "mtr-east-rail-line-cab-far": 0.15, "mtr-east-rail-line-car": 0.05])
            + cars(Urban.encoded, Urban.urbanPalette, Urban.glassIndex, Urban.cabGlassIndex,
                   ["mtr-urban-line-cab": 0.1, "mtr-urban-line-cab-far": 0.05, "mtr-urban-line-car": 0.02])
            + cars(Shinkansen.encoded, Shinkansen.meshPalette, Shinkansen.glassIndex, Shinkansen.cabGlassIndex,
                   ["shinkansen-500-cab": 0.5, "shinkansen-500-cab-far": 0.5, "shinkansen-500-mid": 0.2])
            + cars(HighSpeed.encoded, HighSpeed.meshPalette, HighSpeed.glassIndex, HighSpeed.cabGlassIndex,
                   ["thsr-700t-cab": 0.5, "thsr-700t-cab-far": 0.5, "thsr-700t-middle": 0.05])
            // Decision 2310: the Finnish Sr3 (its glass the cab windows' dark) and control car.
            + cars(Map3DFinlandSr3.encoded, Map3DFinlandSr3.meshPalette, Map3DFinlandSr3.maskIndex, nil,
                   ["finland-sr3-loco": 0.1, "finland-sr3-loco-far": 0.1])
            + cars(Map3DFinlandControlCar.encoded, Map3DFinlandControlCar.meshPalette, Map3DFinlandControlCar.glassIndex,
                   Map3DFinlandControlCar.cabGlassIndex, ["finland-ic-control-car-cab": 0.1, "finland-ic-control-car-cab-far": 0.1])
            + cars(Map3DEMU3000.encoded, Map3DEMU3000.meshPalette, Map3DEMU3000.glassIndex, Map3DEMU3000.cabGlassIndex,
                   ["tra-emu3000-ed": 0.5, "tra-emu3000-ed-far": 0.4, "tra-emu3000-em": 0.3])
            + cars(Map3DN700S.encoded, Map3DN700S.meshPalette, Map3DN700S.glassIndex, nil, ["n700s-cab": 0.15])
            // Decision 2337: the EMU800's second cab.
            + cars(Map3DEMU800.encoded, Map3DEMU800.meshPalette, Map3DEMU800.glassIndex, Map3DEMU800.cabGlassIndex,
                   ["tra-emu800-ed": 0.15, "tra-emu800-ed-far": 0.15])
            // Decision 2319: the EMU900's second cab.
            + cars(Map3DEMU900.encoded, Map3DEMU900.meshPalette, Map3DEMU900.glassIndex, Map3DEMU900.cabGlassIndex,
                   ["emu900-ed": 0.15, "emu900-ed-far": 0.15])
            // Decision 2347: the Finnish sleeping car, its walls flat, its wheels and hoses round.
            + cars(Map3DFinlandSleeper.encoded, Map3DFinlandSleeper.meshPalette, Map3DFinlandSleeper.glassIndex, nil,
                   ["finland-sleeper-double-deck-coach": 0.02, "finland-sleeper-double-deck-coach-far": 0.02])
            // Decision 2306: the Taroko's second models.
            + cars(Map3DTEMU1000.encoded, Map3DTEMU1000.meshPalette, Map3DTEMU1000.glassIndex, Map3DTEMU1000.cabGlassIndex,
                   ["temu1000-leading": 0.15, "temu1000-leading-far": 0.15, "temu1000-middle": 0.02])
    }()

    /// Only the normals of the painted faces change: the triangles, their
    /// order, corners, colours and layers (the door table's, the lamps' and
    /// the liveries' footing) are the flat car's.
    func testARealCarChangesOnlyItsNormals() throws {
        for car in Self.cars {
            let flat = try car.vertices(smooth: false), smooth = try car.vertices(smooth: true)
            XCTAssertEqual(smooth.count, flat.count, car.name)
            var turned = 0, sound = true, same = true, hard = true
            for first in stride(from: 0, to: flat.count, by: 3) {
                let face = normal(flat[first])
                for at in first..<first + 3 {
                    let a = flat[at], b = smooth[at], n = normal(b)
                    same = same && a.position == b.position && a.color == b.color && a.layer == b.layer && a.u == b.u && a.v == b.v
                    sound = sound && abs(n.length - 1) < 1e-4 && n.dot(face) > Map3DTrainNormals.autoSmoothCosThreshold - 1e-4
                    guard n != face else { continue }
                    turned += 1
                    hard = hard && b.layer == Map3DVertex.plain && b.color != car.palette[car.glass]
                }
            }
            XCTAssertTrue(same, "\(car.name): a corner moved or changed colour")
            XCTAssertTrue(sound, "\(car.name): a normal not one long, or over 35° from its face")
            XCTAssertTrue(hard, "\(car.name): its glass or lamps were smoothed")
            XCTAssertGreaterThan(Double(turned), Double(flat.count) * car.least, "\(car.name): its curves are smoothed")
        }
    }

    /// Decision 2281: along a band's edge on a real nose, two painted faces
    /// of different colours under 25° apart are lit nearly the same where
    /// they meet, far nearer than they face.
    func testARealNosesBandsAreLitAsOneShell() throws {
        for car in Self.cars where ["thsr-700t-cab", "shinkansen-500-cab", "tra-emu3000-ed", "finland-ic-control-car-cab", "mtr-east-rail-line-cab"].contains(car.name) {
            let flat = try car.vertices(smooth: false), smooth = try car.vertices(smooth: true)
            var apart: Float = 0, lit: Float = 0, seams = 0
            for corners in Dictionary(grouping: flat.indices, by: { flat[$0].position }).values {
                for a in corners where normal(smooth[a]) != normal(flat[a]) {
                    for b in corners where flat[a].color < flat[b].color && normal(smooth[b]) != normal(flat[b]) {
                        let angle = degrees(normal(flat[a]), normal(flat[b]))
                        guard angle > 2, angle < 25 else { continue }
                        seams += 1
                        apart += angle
                        lit += degrees(normal(smooth[a]), normal(smooth[b]))
                    }
                }
            }
            XCTAssertGreaterThan(seams, 50, car.name)
            XCTAssertLessThan(lit, apart * 0.25, "\(car.name): \(lit / Float(seams))° lit, \(apart / Float(seams))° faced")
        }
    }

    /// What asks which way a face looks (the stainless and the snow, the
    /// opening livery's paint, the walls' top) answers as for the flat car.
    func testWhatAFaceIsDoesNotChange() throws {
        for car in Self.cars {
            let flat = try car.vertices(smooth: false), smooth = try car.vertices(smooth: true)
            for first in stride(from: 0, to: flat.count, by: 3) {
                let face = normal(flat[first]), found = Map3DTrainNormals.faceNormal(smooth, first)
                guard (found - face).length > 1e-5 else { continue }
                XCTFail("\(car.name) triangle \(first / 3): \(found), not \(face)")
                break
            }
            func model(_ vertices: [Map3DVertex]) -> Map3DModelPack.Model {
                let low = Map3DPoint(vertices.map(\.x).min()!, vertices.map(\.y).min()!, vertices.map(\.z).min()!)
                let high = Map3DPoint(vertices.map(\.x).max()!, vertices.map(\.y).max()!, vertices.map(\.z).max()!)
                return Map3DTrainMaterial.marked(.init(name: "set-\(Map3DMTREastRailLine.key)-head", vertices: vertices, minimum: low, maximum: high))
            }
            let a = model(flat), b = model(smooth)
            XCTAssertEqual(a.vertices.map(\.layer), b.vertices.map(\.layer), car.name)
            let top = Map3DChristmasLivery.wallTop(a.vertices, minimum: a.minimum, maximum: a.maximum)
            XCTAssertEqual(Map3DChristmasLivery.wallTop(b.vertices, minimum: b.minimum, maximum: b.maximum), top, car.name)
            for first in stride(from: 0, to: flat.count, by: 3) {
                guard Map3DChristmasLivery.isRoof(a.vertices, first, top: top) != Map3DChristmasLivery.isRoof(b.vertices, first, top: top)
                    || Map3DOpeningLivery.isShell(a.vertices, first, minimum: a.minimum, maximum: a.maximum, top: top)
                    != Map3DOpeningLivery.isShell(b.vertices, first, minimum: b.minimum, maximum: b.maximum, top: top) else { continue }
                XCTFail("\(car.name) triangle \(first / 3) is dressed otherwise")
                break
            }
        }
    }
}
