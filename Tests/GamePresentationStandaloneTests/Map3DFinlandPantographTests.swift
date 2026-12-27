import XCTest
@testable import GamePresentation

/// Decision 1951: the back pantographs of the Finnish Sr2 and Sr3 are up,
/// on the 6.1 m wire of decision 1937. Decision 2310: the Sr3's in its own
/// mesh, the Sr2's by ``Map3DFinlandPantograph``.
final class Map3DFinlandPantographTests: XCTestCase {
    private struct Locomotive {
        let name: String, model: Map3DModelPack.Model, pantograph: Map3DFinlandPantograph, far: Bool
        /// The triangles the studio's lowered one had.
        let lowered: Int
    }

    /// The Sr2 and the Sr3, near and far, as the game draws them.
    private func raised() throws -> [(name: String, model: Map3DModelPack.Model)] {
        try locomotives().map { ($0.name, $0.model) } + [("Sr3", try XCTUnwrap(Map3DFinlandSr3.model())),
                                                         ("Sr3 far", try XCTUnwrap(Map3DFinlandSr3.model(far: true)))]
    }

    /// The Sr2's, whose raised pantograph the game puts on.
    private func locomotives() throws -> [Locomotive] {
        [
            Locomotive(name: "Sr2", model: try XCTUnwrap(Map3DFinlandSr2.model()), pantograph: .sr2, far: false, lowered: 108),
            Locomotive(name: "Sr2 far", model: try XCTUnwrap(Map3DFinlandSr2.model(far: true)), pantograph: .sr2, far: true, lowered: 108),
        ]
    }

    /// The strips are on the wire of the Finnish map, over the middle of
    /// the track and as far either side as the wire swings; the front
    /// pantograph is down.
    func testTheBackPantographReachesTheWire() throws {
        let wire = Map3DOverheadLook(.finland).contact
        XCTAssertEqual(wire, 6.1)
        for item in try raised() {
            XCTAssertEqual(item.model.maximum.z, wire, accuracy: 0.02, item.name)
            let top = try XCTUnwrap(item.model.vertices.map(\.z).max())
            XCTAssertEqual(top, wire, accuracy: 0.02, item.name)
            let strips = item.model.vertices.filter { $0.z > wire - 0.01 }
            XCTAssertLessThan(strips.map(\.y).min() ?? 0, -Map3DScene.Builder.wireStagger - 0.3, item.name)
            XCTAssertGreaterThan(strips.map(\.y).max() ?? 0, Map3DScene.Builder.wireStagger + 0.3, item.name)
            XCTAssertTrue(strips.allSatisfy { $0.x < -5 && $0.x > -6.3 }, "\(item.name): behind")
            XCTAssertLessThan(item.model.vertices.filter { $0.x > -4 }.map(\.z).max() ?? 9, 4.41, "\(item.name): the front one down")
        }
    }

    /// The same on the trains the game draws, near and far.
    func testEveryFinnishTrainsLocomotiveReachesTheWire() throws {
        let pack = Map3DModelPack.standard
        for key in [Map3DFinlandSr2.key, Map3DFinlandSr3.key, Map3DFinlandSleeper.key, Map3DFinlandSleeper.sr3Key] {
            for name in ["set-\(key)-head", "set-\(key)Far-head"] {
                let head = pack.models[try XCTUnwrap(pack.index(of: name), name)]
                XCTAssertEqual(head.maximum.z, Map3DOverheadLook.finland.contact, accuracy: 0.02, name)
            }
        }
    }

    /// Only the lowered back pantograph is gone: none of its faces are
    /// left, and nothing else of the studio's model went with it.
    func testOnlyTheLoweredBackPantographIsReplaced() throws {
        for item in try locomotives() {
            let encoded = Map3DFinlandSr2.encoded[Map3DFinlandSr2.name + (item.far ? "-far" : "")]
            let data = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(encoded), options: .ignoreUnknownCharacters))
            let studio = try XCTUnwrap(Map3DRedCommuter.decodedMesh(
                [UInt8](data), named: item.name, palette: Map3DFinlandSr2.meshPalette))
            let gone = stride(from: 0, to: studio.vertices.count, by: 3).filter { item.pantograph.isLowered(studio.vertices[$0..<$0 + 3]) }
            XCTAssertEqual(gone.count, item.lowered, item.name)
            let parts = item.pantograph.parts(far: item.far)
            XCTAssertEqual(parts.count / 3, item.far ? 72 : 168, item.name)
            XCTAssertEqual(item.model.triangleCount, studio.triangleCount - item.lowered + parts.count / 3, item.name)
            // What is left, and what is gone, are closed by themselves.
            XCTAssertTrue(Self.isClosed(gone.flatMap { Array(studio.vertices[$0..<$0 + 3]) }, openings: 48), item.name)
        }
    }

    /// Each part is a closed box with its faces outwards, in colours the
    /// locomotive has, and none floats: from the base plate up, every part
    /// runs into one before it.
    func testTheRaisedPantographIsWatertightAndStandsOnItsPlate() throws {
        for item in try locomotives() {
            let parts = item.pantograph.parts(far: item.far)
            XCTAssertTrue(Self.isClosed(parts, openings: 0), item.name)
            XCTAssertTrue(Set(parts.map(\.color)).isSubset(of: [item.pantograph.arm, item.pantograph.frame]), item.name)
            var boxes: [(low: Map3DPoint, high: Map3DPoint)] = []
            for start in stride(from: 0, to: parts.count, by: 36) {
                let box = parts[start..<start + 36]
                var volume: Float = 0
                let middle = box.reduce(Map3DPoint(0, 0, 0)) { $0 + Map3DPoint($1.x, $1.y, $1.z) } * (1 / 36)
                for at in stride(from: start, to: start + 36, by: 3) {
                    let (a, b, c) = (Self.point(parts[at]), Self.point(parts[at + 1]), Self.point(parts[at + 2]))
                    let normal = Map3DPoint(parts[at].nx, parts[at].ny, parts[at].nz)
                    XCTAssertGreaterThan(try XCTUnwrap((b - a).cross(c - a).normalized).dot(normal), 0.999, item.name)
                    volume += (a - middle).dot((b - middle).cross(c - middle)) / 6
                }
                XCTAssertGreaterThan(volume, 0, "\(item.name): faces outwards")
                let points = box.map(Self.point)
                boxes.append((Map3DPoint(points.map(\.x).min()!, points.map(\.y).min()!, points.map(\.z).min()!),
                              Map3DPoint(points.map(\.x).max()!, points.map(\.y).max()!, points.map(\.z).max()!)))
            }
            // From the plate up.
            var held = boxes.indices.filter { boxes[$0].low.z < item.pantograph.plateTop && boxes[$0].high.z > item.pantograph.plateTop }
            XCTAssertFalse(held.isEmpty, "\(item.name): on the plate")
            var next = 0
            while next < held.count {
                let a = boxes[held[next]]
                next += 1
                for index in boxes.indices where !held.contains(index) {
                    let b = boxes[index]
                    if a.low.x < b.high.x, b.low.x < a.high.x, a.low.y < b.high.y, b.low.y < a.high.y, a.low.z < b.high.z, b.low.z < a.high.z {
                        held.append(index)
                    }
                }
            }
            XCTAssertEqual(held.count, boxes.count, "\(item.name): no part floats")
        }
    }

    /// Decision 2310: the Sr3's mesh has both its pantographs, the back one
    /// up and the front one down, their lower arms the palette's red. The
    /// whole locomotive is watertight, and no part of it floats: from the
    /// largest on, each runs into one before it.
    func testTheSr3sOwnPantographIsUpWatertightAndHeld() throws {
        for item in try raised().suffix(2) {
            let v = item.model.vertices
            let red = v.filter { $0.color == Map3DPalette.trainRed }
            XCTAssertGreaterThan(red.filter { $0.x < 0 }.map(\.z).max() ?? 0, 4.6, "\(item.name): the back arm up")
            XCTAssertLessThan(red.filter { $0.x > 0 }.map(\.z).max() ?? 9, 4.41, "\(item.name): the front arm down")
            struct Corner: Hashable { let x: Int, y: Int, z: Int }
            struct Edge: Hashable { let from: Corner, to: Corner }
            func corner(_ v: Map3DVertex) -> Corner {
                Corner(x: Int((v.x * 1_000).rounded()), y: Int((v.y * 1_000).rounded()), z: Int((v.z * 1_000).rounded()))
            }
            var edges: [Edge: Int] = [:], parent: [Corner: Corner] = [:]
            func root(_ c: Corner) -> Corner {
                var c = c
                while let up = parent[c], up != c { c = up }
                return c
            }
            for start in stride(from: 0, to: v.count, by: 3) {
                let c = (0..<3).map { corner(v[start + $0]) }
                for i in 0..<3 {
                    edges[Edge(from: c[i], to: c[(i + 1) % 3]), default: 0] += 1
                    if parent[c[i]] == nil { parent[c[i]] = c[i] }
                }
                for i in 1..<3 { parent[root(c[i])] = root(c[0]) }
            }
            XCTAssertTrue(edges.allSatisfy { edges[Edge(from: $0.key.to, to: $0.key.from)] == $0.value }, "\(item.name): watertight")
            var boxes: [Corner: (low: [Int], high: [Int])] = [:]
            for c in parent.keys {
                let at = [c.x, c.y, c.z], box = boxes[root(c)] ?? (at, at)
                boxes[root(c)] = (zip(box.low, at).map { min($0, $1) }, zip(box.high, at).map { max($0, $1) })
            }
            let parts = boxes.values.sorted { $0.high[0] - $0.low[0] > $1.high[0] - $1.low[0] }
            var held = [0], next = 0
            while next < held.count {
                let a = parts[held[next]]
                next += 1
                for index in parts.indices where !held.contains(index) {
                    if (0..<3).allSatisfy({ a.low[$0] <= parts[index].high[$0] && parts[index].low[$0] <= a.high[$0] }) { held.append(index) }
                }
            }
            XCTAssertEqual(held.count, parts.count, "\(item.name): no part floats")
        }
    }

    private static func point(_ v: Map3DVertex) -> Map3DPoint { Map3DPoint(v.x, v.y, v.z) }

    /// Whether every edge is met by one face each way, but `openings` edges
    /// the studio left open (the bottoms and tops buried in another part).
    private static func isClosed(_ vertices: [Map3DVertex], openings: Int) -> Bool {
        struct Corner: Hashable { let x: Int, y: Int, z: Int }
        struct Edge: Hashable { let from: Corner, to: Corner }
        func corner(_ v: Map3DVertex) -> Corner {
            Corner(x: Int((v.x * 10_000).rounded()), y: Int((v.y * 10_000).rounded()), z: Int((v.z * 10_000).rounded()))
        }
        var edges: [Edge: Int] = [:]
        for start in stride(from: 0, to: vertices.count, by: 3) {
            let c = (0..<3).map { corner(vertices[start + $0]) }
            for i in 0..<3 { edges[Edge(from: c[i], to: c[(i + 1) % 3]), default: 0] += 1 }
        }
        return edges.values.allSatisfy { $0 == 1 } && edges.keys.filter { edges[Edge(from: $0.to, to: $0.from)] == nil }.count == openings
    }
}
