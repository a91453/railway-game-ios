import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 581, later: the locomotives parked in the Changhua Roundhouse
/// stand on their stalls' tracks, through the doorway, clear of the walls,
/// the piers and the turntable's pit; the turntable and every other
/// landmark are as they were on main, the roundhouse decision 1154's.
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
    /// roundhouse decision 1154's, the music center decision 1884's; Kaohsiung
    /// Main Station without its old station, a landmark of its own since
    /// decision 1898; Kaohsiung 85 Sky Tower, the National Theater and the
    /// National Concert Hall decision 1902's; the Shin Kong Life Tower and the
    /// Sun Yat-sen Memorial Hall decision 1910's).
    private static let landmarks: [Map3DTaipeiLandmark: ((Int, String), (Int, String))] = [
        .taipei101: ((6000, "390780660ce6689b"), (2498, "429efae8902b6fd2")), // Decision 1899.
        .taipeiMainStation: ((5964, "e60158f9ff2e2a39"), (2500, "70376f82b1d8d8dd")),
        .kaohsiungMainStation: ((5175, "1da1c1b0ce143840"), (1765, "5eb95698097cd9ec")),
        .kaohsiung85SkyTower: ((5964, "d8223e56820ce9bd"), (2500, "22702e4bfac67d78")),
        .shinKongLifeTower: ((3426, "a1d85dcdd0e8bfbe"), (1594, "3ea42e56510faf20")),
        .changhuaRoundhouse: ((5466, "57307f2fe1e7fb9d"), (2134, "b1974212fe4788f")),
        .greatHarborBridge: ((1190, "24d63acf20f009b9"), (466, "953685369d06f14f")),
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
        .northGate: ((550, "45c021b0f214875"), (254, "b19de8210b88fc3e")),
        .eastGate: ((770, "d0ac19154df5c17f"), (370, "e66997502e61b288")),
        .southGate: ((914, "81227e1961eac32b"), (370, "9a0dc8b1e0f6b454")),
        .smallSouthGate: ((582, "381dd7e14f101bd"), (262, "aa78cdf67928014e")),
    ]

    /// The roundhouse (decision 1154) and its turntable (decision 441) are
    /// main's, and so is every other landmark, close by and far off.
    func testTheLandmarksAndTheTurntableAreAsTheyWere() {
        XCTAssertEqual(Set(Self.landmarks.keys), Set(Map3DTaipeiLandmark.allCases))
        for landmark in Map3DTaipeiLandmark.allCases {
            guard let pinned = Self.landmarks[landmark] else { continue }
            for (full, expected) in [(true, pinned.0), (false, pinned.1)] {
                let model = landmark.model(full: full)
                XCTAssertEqual(model.indices.count / 3, expected.0, "\(landmark) \(full)")
                XCTAssertEqual(hash(model.vertices, model.indices), expected.1, "\(landmark) \(full)")
            }
        }
        XCTAssertEqual(hash(Map3DDepotFacilities.turntable.vertices, Map3DDepotFacilities.turntable.indices), "2b84de18cfdb7a61")
        XCTAssertEqual(hash(Map3DDepotFacilities.turntableFar.vertices, Map3DDepotFacilities.turntableFar.indices), "a8c505f8448f48fe")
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
    /// of the dark inside wall; through the doorway under the lintel
    /// (5.29 m), clear of the piers (a tenth of the stall's width each
    /// side, the old model's) and the corner haunches (a fifth, from
    /// 4.92 m); outside the turntable's pit round the focus.
    func testParkedOnTheStallTracksClearOfTheWalls() {
        let focus = LandmarkMesh.roundhouseFocus
        let bounds = LandmarkMesh.roundhouseStallBounds
        let inner = LandmarkMesh.roundhouseStallRIn, outer = LandmarkMesh.roundhouseStallROut
        for full in [true, false] {
            let mesh = Map3DRoundhouseStock.model(full: full)
            XCTAssertFalse(mesh.vertices.contains { $0.layer == Map3DVertex.glowing }, "parked, its lamps are off")
            var start = 0
            for spot in Map3DRoundhouseStock.parked {
                let count = spot.kind.model(far: !full).vertices.count
                let vertices = mesh.vertices[start ..< start + count]
                start += count
                let i = spot.stall - 1, a0 = bounds[i], a1 = bounds[i + 1], span = a1 - a0
                let axis = Map3DRoundhouseStock.axis(ofStall: spot.stall) * .pi / 180
                let along = (x: cos(axis), y: sin(axis)), across = (x: -sin(axis), y: cos(axis))
                var radii: [Float] = [], sides: [Float] = []
                for v in vertices {
                    let dx = v.x - focus.x, dy = v.y - focus.y
                    let r = (dx * dx + dy * dy).squareRoot()
                    let angle = atan2(dy, dx) * 180 / .pi
                    radii.append(dx * along.x + dy * along.y)
                    sides.append(dx * across.x + dy * across.y)
                    let label = "stall \(spot.stall) \(full) at r \(r), angle \(angle), z \(v.z)"
                    XCTAssertGreaterThanOrEqual(v.z, Map3DRoundhouseStock.railTop - 0.001, label)
                    XCTAssertLessThan(r, inner[i] + 0.9 * (outer[i] - inner[i]), "inside wall: " + label)
                    if r > inner[i] + 0.45 {
                        XCTAssertTrue(angle > a0 && angle < a1, "side walls: " + label)
                    } else if r > inner[i] - 0.34 {
                        XCTAssertTrue(angle > a0 + 0.11 * span && angle < a1 - 0.11 * span, "piers: " + label)
                        XCTAssertLessThan(v.z, 5.29, "lintel: " + label)
                        if v.z > 4.90 {
                            XCTAssertTrue(angle > a0 + 0.19 * span && angle < a1 - 0.19 * span, "haunches: " + label)
                        }
                    }
                    let tx = v.x - focus.x, ty = v.y - focus.y
                    XCTAssertGreaterThan((tx * tx + ty * ty).squareRoot(), Map3DDepotFacilities.pitRadius + 0.3, "pit: " + label)
                }
                XCTAssertEqual(vertices.map(\.z).min() ?? 0, Map3DRoundhouseStock.railTop, accuracy: 0.001)
                XCTAssertEqual(((sides.min() ?? 0) + (sides.max() ?? 0)) / 2, 0, accuracy: 0.05, "on the track's centre")
                // The front, the model's +x, out of the doorway towards the turntable.
                XCTAssertEqual(radii.min() ?? 0, inner[i] - spot.out, accuracy: 0.05)
                XCTAssertLessThan(radii.max() ?? 0, outer[i] - 0.25)
            }
            XCTAssertEqual(start, mesh.vertices.count)
        }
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
    /// by and far off, their colours kept; Taipei's scene has none.
    func testTheSceneHasThem() throws {
        let roundhouse = Map3DTaipeiLandmark.changhuaRoundhouse
        let world = GameWorld.newGame(anchor: GeoAnchor(latitudeDegrees: roundhouse.latitude, longitudeDegrees: roundhouse.longitude)!)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
        XCTAssertEqual(Set(builder.addTaipeiLandmarks(frame: frame).keys), [roundhouse])
        func triangles(_ meshes: [Map3DScene.ChunkKey: Map3DMesh]) -> Int { meshes.values.reduce(0) { $0 + $1.indices.count / 3 } }
        XCTAssertEqual(triangles(builder.nearMeshes),
                       roundhouse.trianglesWithYard(full: true) + Map3DRoundhouseStock.model(full: true).indices.count / 3)
        XCTAssertEqual(triangles(builder.farMeshes),
                       roundhouse.trianglesWithYard(full: false) + Map3DRoundhouseStock.model(full: false).indices.count / 3)
        XCTAssertTrue(builder.keptColours.contains(Map3DR200.navy))
        XCTAssertTrue(builder.keptColours.contains(Map3DR200.white))
    }
}

extension Map3DTaipeiLandmark {
    /// Decision 1162: the triangles of its model and of the yard it
    /// lays round its foot (``yard``), as the scene builds them.
    func trianglesWithYard(full: Bool) -> Int {
        var mesh = model(full: full)
        if let colour = yard, let foot = model(full: true).footOutline() {
            mesh.addPlinth(foot.ring, top: -Self.yardUnder, bottom: -1, colour: colour)
        }
        return mesh.indices.count / 3
    }
}
