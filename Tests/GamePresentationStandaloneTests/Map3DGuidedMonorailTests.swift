import Foundation
import Map3DMeshData
import XCTest
@testable import GamePresentation

/// Decision 1321: the straddle monorail train (``Map3DGuidedMonorail``) as
/// the studio's second round made it: every mesh decodes whole, its far
/// cars are light, its cab's glass is its own material and dark at night
/// as the studio's night drawing has it, its doors' leaves fill the frames
/// the studio measured, and the studio's beam sample is the beam the game
/// draws.
final class Map3DGuidedMonorailTests: XCTestCase {
    private var pack: Map3DModelPack { .standard }

    /// The studio's triangle counts, near and far, and the beam's.
    private static let triangles: [String: Int] = [
        "guided-monorail-cab": 4_918, "guided-monorail-cab-far": 1_868,
        "guided-monorail-middle": 3_988, "guided-monorail-middle-far": 1_440,
        Map3DGuidedMonorail.beamSample: 48,
    ]

    private func decoded(_ name: String, palette: [UInt32] = Map3DGuidedMonorail.meshPalette) throws -> Map3DModelPack.Model {
        try XCTUnwrap(Map3DGuidedTrains.model(name, in: Map3DGuidedMonorailMesh.self, palette: palette, lift: Map3DGuidedMonorail.lift), name)
    }

    /// Each palette index its own colour, to find a material's faces.
    private func marker(_ index: Int) -> [UInt32] {
        Map3DGuidedMonorail.meshPalette.indices.map { $0 == index ? 0xFF01_0203 : Map3DGuidedMonorail.meshPalette[$0] }
    }

    func testEveryMeshDecodesWholeAndTheFarCarsAreLight() throws {
        XCTAssertEqual(Set(Map3DGuidedMonorailMesh.encoded.keys), Set(Self.triangles.keys))
        for (name, count) in Self.triangles {
            // No face lost to the millimetre grid.
            XCTAssertEqual(try decoded(name).vertices.count / 3, count, name)
        }
        for car in ["guided-monorail-cab", "guided-monorail-middle"] {
            XCTAssertLessThan(Double(Self.triangles[car + "-far"]!) / Double(Self.triangles[car]!), 0.4, car)
        }
        // The palette the material order names, the shared eleven first.
        XCTAssertEqual(Map3DGuidedMonorail.meshPalette.count, 13)
        XCTAssertEqual(Array(Map3DGuidedMonorail.meshPalette.prefix(11)),
                       Map3DGuidedTrains.palette(band: CableParts.Paint.blue, accent: CableParts.Paint.red, beam: Map3DPalette.concrete))
        XCTAssertEqual(Map3DGuidedMonorail.meshPalette[Map3DGuidedMonorail.cabGlassIndex], Map3DTrainStyle.glass)
        XCTAssertEqual(Map3DGuidedMonorail.meshPalette[Map3DGuidedMonorail.doorIndex], CableParts.Paint.white)
    }

    /// The cab's windscreen and side windows (80 faces near, 10 far) are
    /// not marked as windows, the passenger glass is; so at night the
    /// passenger windows light (256 faces a cab car, 288 a middle car near;
    /// 32 and 36 far) and the cab's glass stays dark.
    func testTheCabGlassIsItsOwnAndDarkAtNight() throws {
        for far in [false, true] {
            let suffix = far ? "-far" : ""
            let cab = try decoded("guided-monorail-cab" + suffix)
            let marked = try decoded("guided-monorail-cab" + suffix, palette: marker(Map3DGuidedMonorail.cabGlassIndex))
            var cabGlass = 0, windows = 0
            for start in stride(from: 0, to: cab.vertices.count, by: 3) {
                if marked.vertices[start].color == 0xFF01_0203 {
                    cabGlass += 1
                    XCTAssertEqual(cab.vertices[start].layer, Map3DVertex.plain, "far=\(far): the cab's glass not a window")
                    // At the cab: past the passenger doors, within the reach
                    // the lights keep dark anyway.
                    XCTAssertGreaterThan(cab.vertices[start].x, cab.maximum.x - Map3DTrainLights.cabReach, "far=\(far)")
                } else if cab.vertices[start].layer == Map3DVertex.trainGlass {
                    windows += 1
                }
            }
            XCTAssertEqual(cabGlass, far ? 10 : 80, "far=\(far)")
            XCTAssertEqual(windows, far ? 32 : 256, "far=\(far)")

            let key = Map3DGuidedMonorail.key + (far ? "Far" : "")
            func model(_ name: String) throws -> Map3DModelPack.Model {
                try XCTUnwrap(pack.models.first { $0.name == name }, name)
            }
            let lit: [String: Int] = ["head": far ? 32 : 256, "tail": far ? 32 : 256, "car": far ? 36 : 288]
            for (car, count) in lit {
                let panes = try model("\(Map3DTrainLights.prefix)set-\(key)-\(car)").vertices
                XCTAssertEqual(panes.count / 3, count, "\(key) \(car): its lit windows")
                let body = try model("set-\(key)-\(car)")
                // No lit pane at a cab: the head's at +x, the tail's at -x.
                if car == "head" { XCTAssertTrue(panes.allSatisfy { $0.x < body.maximum.x - Map3DTrainLights.cabReach }, key) }
                if car == "tail" { XCTAssertTrue(panes.allSatisfy { $0.x > body.minimum.x + Map3DTrainLights.cabReach }, key) }
            }
            // The head's white lamps at its front, the tail's red at its back.
            XCTAssertEqual(Map3DTrainLights.car(try model("set-\(key)-head")).front.head.count / 3, far ? 16 : 32, key)
            XCTAssertEqual(Map3DTrainLights.car(try model("set-\(key)-tail")).back.tail.count / 3, far ? 16 : 32, key)
        }
    }

    /// The doors' leaves (48 faces a door near, 24 far) fill the frames the
    /// studio measured: two a side, 3.25–4.55 m either side of the middle,
    /// their sills at the platform's top.
    func testTheDoorsFillTheirFrames() throws {
        let sill = Map3DGuideway.Kind.straddle.platformTop
        for name in ["guided-monorail-cab", "guided-monorail-middle"] {
            for far in [false, true] {
                let marked = try decoded(name + (far ? "-far" : ""), palette: marker(Map3DGuidedMonorail.doorIndex))
                let leaves = marked.vertices.filter { $0.color == 0xFF01_0203 }
                XCTAssertEqual(leaves.count / 3, far ? 96 : 192, "\(name) far=\(far)")
                for v in leaves {
                    XCTAssertTrue((3.25 - 0.0005 ... 4.55 + 0.0005).contains(abs(v.x)), "\(name) far=\(far) x \(v.x)")
                    XCTAssertTrue((sill - 0.0005 ... sill + 1.85 + 0.0005).contains(v.z), "\(name) far=\(far) z \(v.z)")
                    XCTAssertGreaterThan(abs(v.y), 1.5, "\(name) far=\(far)")
                }
                XCTAssertEqual(try XCTUnwrap(leaves.map(\.z).min()), sill, accuracy: 0.002, "\(name) far=\(far)")
                for side: Float in [-1, 1] {
                    for way: Float in [-1, 1] {
                        XCTAssertTrue(leaves.contains { $0.y * side > 0 && $0.x * way > 0 }, "\(name) far=\(far): a door each side and end")
                    }
                }
            }
        }
    }

    /// The studio's beam sample, its concrete, is the straddle beam the
    /// game draws (``Map3DGuideway/Kind/straddle``).
    func testTheBeamSampleIsTheGuidewaysBeam() throws {
        let beam = try decoded(Map3DGuidedMonorail.beamSample)
        let concrete = beam.vertices.filter { $0.color == Map3DPalette.concrete }
        XCTAssertFalse(concrete.isEmpty)
        let part = try XCTUnwrap(Map3DGuideway.Kind.straddle.body.first)
        let lift = Map3DGuidedMonorail.lift
        XCTAssertEqual(try XCTUnwrap(concrete.map(\.y).min()), part.left, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(concrete.map(\.y).max()), part.right, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(concrete.map(\.z).min()) - lift, part.bottom, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(concrete.map(\.z).max()) - lift, part.top, accuracy: 0.001)
        XCTAssertEqual(part.colour, Map3DPalette.concrete)
    }
}
