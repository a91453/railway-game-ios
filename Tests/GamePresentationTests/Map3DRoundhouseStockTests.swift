import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 581, later: the locomotives parked in the Changhua Roundhouse
/// stand on their stalls' tracks, through the doorway, clear of the walls,
/// the piers and the turntable's pit; every landmark made before the
/// registry is as it was on main.
final class Map3DRoundhouseStockTests: XCTestCase {
    /// Every vertex field and index, FNV-1a.
    private func hash(_ vertices: [Map3DVertex], _ indices: [UInt32]) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        func eat(_ word: UInt32) {
            for shift in stride(from: 0, to: 32, by: 8) { h = (h ^ UInt64((word >> UInt32(shift)) & 0xFF)) &* 0x100000001b3 }
        }
        for v in vertices {
            for word in [v.x.bitPattern, v.y.bitPattern, v.z.bitPattern, v.nx.bitPattern, v.ny.bitPattern, v.nz.bitPattern,
                         v.color, v.u.bitPattern, v.v.bitPattern, v.layer.bitPattern] { eat(word) }
        }
        indices.forEach(eat)
        return String(h, radix: 16)
    }

    /// Main's landmarks: triangles and hash, close by and far off (the
    /// music center decision 1884's; Kaohsiung
    /// Main Station's two towers alone, its old station and its canopy
    /// landmarks of their own since decisions 1898 and 2003; Kaohsiung 85 Sky Tower, the National Theater and the
    /// National Concert Hall decision 1902's; the Shin Kong Life Tower and the
    /// Sun Yat-sen Memorial Hall decision 1910's).
    private static let landmarks: [Map3DTaipeiLandmark: ((Int, String), (Int, String))] = [
        .taipei101: ((6000, "390780660ce6689b"), (2498, "429efae8902b6fd2")), // Decision 1899.
        .taipeiMainStation: ((5964, "e60158f9ff2e2a39"), (2500, "70376f82b1d8d8dd")),
        .kaohsiungMainStation: ((715, "8eef272ad39d5f79"), (165, "b8aa3ebbc1946ef")),
        .kaohsiung85SkyTower: ((5964, "d8223e56820ce9bd"), (2500, "22702e4bfac67d78")),
        .shinKongLifeTower: ((3426, "a1d85dcdd0e8bfbe"), (1594, "3ea42e56510faf20")),
        .kaohsiungMusicCenter: ((5484, "bffaefb3da22ae73"), (2498, "1b34bd3b9404db57")),
        .gushanFerryTerminal: ((774, "b5cc6f28be300997"), (268, "a81434fe3c8223b5")),
        .cijinFerryTerminal: ((1121, "2afe5b61589b3071"), (415, "f040db6e78aee5e6")),
        .chiangKaiShekMemorialHall: ((2976, "308a8cf1fdc0def3"), (1380, "d1f4fcf869fcf23e")),
        .libertySquareGate: ((2994, "7dfb19f7d28ecec4"), (1396, "c0b858de749226c9")),
        .nationalTheater: ((3484, "49d2cbcd80992073"), (1596, "b1e3c58b11947887")),
        .nationalConcertHall: ((3482, "75d8073b361d118d"), (1598, "70de6fc21f4a5292")),
        .presidentialOffice: ((4998, "e7237861675173bf"), (2200, "8259e9d64e70d9ed")),
        .ximenRedHouse: ((2990, "13e62910ad5cbe10"), (1156, "5c2972fac1fd6df")),
        .sunYatSenMemorialHall: ((2988, "2556c7442ec3c01f"), (1400, "2e9db5df77148be")),
        .grandHotel: ((4988, "4003ea3a0fcd05bb"), (2180, "af41d6a391b6cd07")),
    ]

    /// Each landmark made before the registry is main's, close by and far
    /// off (the roundhouse's hashes are in its lock file).
    func testTheLandmarksAreAsTheyWere() {
        XCTAssertEqual(Set(Self.landmarks.keys), Set(Map3DTaipeiLandmark.allCases))
        for landmark in Map3DTaipeiLandmark.allCases {
            guard let pinned = Self.landmarks[landmark] else { continue }
            for (full, expected) in [(true, pinned.0), (false, pinned.1)] {
                let model = landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, expected.0, "\(landmark) \(full)")
                XCTAssertEqual(hash(model.vertices, model.indices), expected.1, "\(landmark) \(full)")
            }
        }
    }

    /// The stalls and their locomotives: fixed, none side by side, at
    /// least one of each kind.
    func testWhichStallsHoldWhich() {
        let stalls = Map3DRoundhouseStock.parked.map(\.stall)
        XCTAssertEqual(stalls, [1, 4, 10, 12])
        XCTAssertEqual(Set(Map3DRoundhouseStock.parked.map(\.kind)), Set(Map3DRoundhouseStock.Kind.allCases))
        for (a, b) in zip(stalls, stalls.dropFirst()) { XCTAssertGreaterThan(b - a, 1) }
    }

    /// Each locomotive, close by and far off, in the roundhouse's own
    /// space: its wheels on the rails, centred on its stall's track, its
    /// front towards the turntable; within its stall's sides and in front
    /// of the back wall; outside the turntable's pit round the focus; and
    /// nothing of the roundhouse itself in the room it takes, through the
    /// doorway under the lintel and the corner haunches.
    func testParkedOnTheStallTracksClearOfTheWalls() throws {
        let focus = LandmarkMesh.roundhouseFocus
        let bounds = LandmarkMesh.roundhouseStallBounds
        let inner = LandmarkMesh.roundhouseStallRIn, outer = LandmarkMesh.roundhouseStallROut
        for full in [true, false] {
            let mesh = Map3DRoundhouseStock.model(full: full)
            let roundhouse = Map3DChanghuaRoundhouse.registration.model(full: full)
            XCTAssertFalse(mesh.vertices.contains { $0.layer == Map3DVertex.glowing }, "parked, its lamps are off")
            var start = 0
            for spot in Map3DRoundhouseStock.parked {
                let count = spot.kind.model(far: !full).vertices.count
                let vertices = mesh.vertices[start ..< start + count]
                start += count
                let i = spot.stall - 1, a0 = bounds[i], a1 = bounds[i + 1]
                let axis = Map3DRoundhouseStock.axis(ofStall: spot.stall) * .pi / 180
                let along = (x: cos(axis), y: sin(axis)), across = (x: -sin(axis), y: cos(axis))
                /// Metres out from the focus along the stall's track, beside
                /// it and over the rails.
                func local(_ v: Map3DVertex) -> SIMD3<Float> {
                    let dx = v.x - focus.x, dy = v.y - focus.y
                    return SIMD3(dx * along.x + dy * along.y, dx * across.x + dy * across.y, v.z - Map3DRoundhouseStock.railTop)
                }
                let points = vertices.map(local)
                for (v, p) in zip(vertices, points) {
                    let dx = v.x - focus.x, dy = v.y - focus.y, r = hypot(dx, dy), angle = atan2(dy, dx) * 180 / .pi
                    let label = "stall \(spot.stall) \(full) at r \(r), angle \(angle), z \(p.z)"
                    XCTAssertGreaterThanOrEqual(p.z, -0.001, label)
                    XCTAssertLessThan(r, inner[i] + 0.9 * (outer[i] - inner[i]), "inside wall: " + label)
                    if r > inner[i] - 0.34 { XCTAssertTrue(angle > a0 && angle < a1, "side walls: " + label) }
                    XCTAssertGreaterThan(r, 9.8 + 0.3, "pit: " + label)
                }
                let low = points.reduce(points[0]) { pointwiseMin($0, $1) }, high = points.reduce(points[0]) { pointwiseMax($0, $1) }
                XCTAssertEqual(low.z, 0, accuracy: 0.001)
                XCTAssertEqual((low.y + high.y) / 2, 0, accuracy: 0.05, "on the track's centre")
                // The front, the model's +x, out of the doorway towards the turntable.
                XCTAssertEqual(low.x, inner[i] - spot.out, accuracy: 0.05)
                XCTAssertLessThan(high.x, outer[i] - 0.25)
                // The room it takes from a wheel's flange over the rails up.
                let room = (low: SIMD3(low.x, low.y, 0.05), high: high)
                var hits = 0
                for at in stride(from: 0, to: roundhouse.indices.count - 2, by: 3) {
                    let corners = (0..<3).map { local(roundhouse.vertices[Int(roundhouse.indices[at + $0])]) }
                    if Self.reaches(corners, into: room.low, room.high) { hits += 1 }
                }
                print("DECISION-2252 stall \(spot.stall) \(full ? "near" : "far"): \(room.low) to \(room.high), \(hits) triangles of the roundhouse in it")
                XCTAssertEqual(hits, 0, "stall \(spot.stall) \(full): the roundhouse in the locomotive")
                // And its rails under the wheels.
                XCTAssertTrue(stride(from: 0, to: roundhouse.indices.count - 2, by: 3).contains { at in
                    Self.reaches((0..<3).map { local(roundhouse.vertices[Int(roundhouse.indices[at + $0])]) },
                                 into: SIMD3(low.x + 1, -0.7, -0.02), SIMD3(high.x - 1, 0.7, 0.02))
                }, "stall \(spot.stall) \(full): no rail under it")
            }
            XCTAssertEqual(start, mesh.vertices.count)
        }
    }

    /// Whether any of the triangle is inside the box, cut by its six sides.
    private static func reaches(_ triangle: [SIMD3<Float>], into low: SIMD3<Float>, _ high: SIMD3<Float>) -> Bool {
        var ring = triangle
        for axis in 0..<3 {
            for (limit, side) in [(low[axis], Float(1)), (-high[axis], -1)] {
                var kept: [SIMD3<Float>] = []
                for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                    let da = side * a[axis] - limit, db = side * b[axis] - limit
                    if da > 0 { kept.append(a) }
                    if (da > 0) != (db > 0) { kept.append(a + (b - a) * (da / (da - db))) }
                }
                ring = kept
                if ring.isEmpty { return false }
            }
        }
        return true
    }

    /// The front is the locomotive's front: the R200's radiator and fan
    /// end (+x, decision 529's lamps lit there in a train) is the end
    /// nearest the turntable.
    func testTheFrontFacesTheTurntable() throws {
        let spot = try XCTUnwrap(Map3DRoundhouseStock.parked.first { $0.kind == .r200 })
        let axis = Map3DRoundhouseStock.axis(ofStall: spot.stall) * .pi / 180
        let focus = LandmarkMesh.roundhouseFocus
        let mesh = Map3DRoundhouseStock.model(full: true)
        let offset = Map3DRoundhouseStock.parked.prefix { $0.stall != spot.stall }.reduce(0) { $0 + $1.kind.model(far: false).vertices.count }
        let model = Map3DR200.model()
        let placed = mesh.vertices[offset ..< offset + model.vertices.count]
        let r0 = Map3DRoundhouseStock.originRadius(stall: spot.stall, front: model.maximum.x, out: spot.out)
        for (v, original) in zip(placed, model.vertices) {
            let radius = (v.x - focus.x) * cos(axis) + (v.y - focus.y) * sin(axis)
            XCTAssertEqual(radius, r0 - original.x, accuracy: 0.01)
        }
    }

    /// Triangles (decision 368): the four close by and far off (decision
    /// 1302: the R100's and R200's second rounds).
    func testTheTriangles() {
        XCTAssertEqual(Map3DRoundhouseStock.model(full: true).indices.count / 3, 2 * 5_492 + 2 * 5_364)
        XCTAssertEqual(Map3DRoundhouseStock.model(full: false).indices.count / 3, 2 * 2_324 + 2 * 2_548)
    }

    /// A new game at the roundhouse builds it with its locomotives, close
    /// by and far off, their colours kept; none where the player's track
    /// left the roundhouse out.
    func testTheSceneHasThem() throws {
        let roundhouse = Map3DChanghuaRoundhouse.registration
        let world = GameWorld.newGame(anchor: GeoAnchor(latitudeDegrees: roundhouse.latitude, longitudeDegrees: roundhouse.longitude)!)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
        func triangles(_ meshes: [Map3DScene.ChunkKey: Map3DMesh]) -> Int { meshes.values.reduce(0) { $0 + $1.indices.count / 3 } }
        builder.addRoundhouseStock(frame: frame)
        XCTAssertEqual(triangles(builder.nearMeshes), 0, "no roundhouse yet")
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(roundhouse.id))
        let near = triangles(builder.nearMeshes), far = triangles(builder.farMeshes)
        builder.addRoundhouseStock(frame: frame)
        XCTAssertEqual(triangles(builder.nearMeshes) - near, Map3DRoundhouseStock.model(full: true).indices.count / 3)
        XCTAssertEqual(triangles(builder.farMeshes) - far, Map3DRoundhouseStock.model(full: false).indices.count / 3)
        XCTAssertTrue(builder.state.landmarks.keptColours.values.contains { $0.contains(Map3DR200.navy) })
        XCTAssertTrue(builder.state.landmarks.keptColours.values.contains { $0.contains(Map3DR200.white) })
    }
}
