@testable import GamePresentation
import XCTest

/// Decision 2242: the registered landmarks at night: the parts floodlit and
/// the lamps that glow (``Map3DLandmarkRegistration/floodlit``,
/// ``Map3DLandmarkRegistration/glowing``) beside the windows of before.
final class Map3DLandmarkNightLightingTests: XCTestCase {
    /// The bytes of a model of three triangles a material, one upright, one
    /// level and one sloping (`tools/landmarks/glb_to_swift.py`'s format).
    private static func encoded(materials: Int) -> [UInt8] {
        let corners: [(Int, Int, Int)] = [
            (0, 0, 0), (100, 0, 0), (0, 0, 100),        // a wall
            (0, 0, 0), (100, 0, 0), (0, 100, 0),        // a floor
            (0, 0, 0), (100, 0, 0), (0, 200, 100),      // a roof
        ]
        func u16(_ n: Int) -> [UInt8] { [UInt8(n & 0xFF), UInt8(n >> 8 & 0xFF)] }
        var bytes = u16(corners.count)
        for (x, y, z) in corners { bytes += u16(x) + u16(y) + u16(z) }
        bytes += u16(materials * 3)
        for material in 0..<materials {
            for face in 0..<3 { bytes += u16(face * 3) + u16(face * 3 + 1) + u16(face * 3 + 2) + [UInt8(material)] }
        }
        return bytes
    }

    private static let colours = [Map3DPalette.stone, Map3DPalette.steel, Map3DPalette.gold, Map3DPalette.mtrRed, Map3DPalette.paved]

    /// The layers of the wall, the floor and the roof of one material.
    private func layers(_ mesh: LandmarkMesh, _ material: Int) -> [[Float]] {
        (0..<3).map { face in
            mesh.indices[(material * 3 + face) * 3..<(material * 3 + face) * 3 + 3].map { mesh.vertices[Int($0)].layer }
        }
    }

    /// A part floodlit or glowing is so on every face, level and sloping
    /// ones too; glass and banded glass stay windows on upright faces only,
    /// and a part in none of the four sets is plain.
    func testTheDecoderPutsEveryPartOnItsLayer() throws {
        let mesh = try XCTUnwrap(LandmarkMesh.decodedLandmark(Self.encoded(materials: 5), full: true, palette: Self.colours,
                                                              glass: [1], bandedGlass: [2], floodlit: [3], glowing: [4]))
        func all(_ wall: Float, _ floor: Float, _ roof: Float) -> [[Float]] { [wall, floor, roof].map { [$0, $0, $0] } }
        XCTAssertEqual(layers(mesh, 0), all(LandmarkMesh.plain, LandmarkMesh.plain, LandmarkMesh.plain))
        XCTAssertEqual(layers(mesh, 1), all(LandmarkMesh.curtain, LandmarkMesh.plain, LandmarkMesh.plain))
        XCTAssertEqual(layers(mesh, 2), all(LandmarkMesh.floors, LandmarkMesh.plain, LandmarkMesh.plain))
        XCTAssertEqual(layers(mesh, 3), all(Map3DVertex.floodlit, Map3DVertex.floodlit, Map3DVertex.floodlit))
        XCTAssertEqual(layers(mesh, 4), all(Map3DVertex.glowing, Map3DVertex.glowing, Map3DVertex.glowing))
        XCTAssertEqual(Map3DVertex.floodlit, -12)
        XCTAssertEqual(Map3DVertex.glowing, -2)
    }

    /// Lighting a part changes its layer and nothing else, and a call that
    /// names neither set decodes as before.
    func testLightingAPartChangesOnlyItsLayer() throws {
        let bytes = Self.encoded(materials: 5)
        let before = try XCTUnwrap(LandmarkMesh.decodedLandmark(bytes, full: true, palette: Self.colours, glass: [1], bandedGlass: [2]))
        XCTAssertTrue(before.vertices.allSatisfy { [LandmarkMesh.plain, LandmarkMesh.curtain, LandmarkMesh.floors].contains($0.layer) })
        let after = try XCTUnwrap(LandmarkMesh.decodedLandmark(bytes, full: true, palette: Self.colours, glass: [1], bandedGlass: [2],
                                                               floodlit: [0, 3], glowing: [4]))
        XCTAssertEqual(before.indices, after.indices)
        XCTAssertEqual(before.vertices.count, after.vertices.count)
        for (was, now) in zip(before.vertices, after.vertices) {
            XCTAssertEqual([was.x, was.y, was.z, was.nx, was.ny, was.nz, was.u, was.v], [now.x, now.y, now.z, now.nx, now.ny, now.nz, now.u, now.v])
            XCTAssertEqual(was.color, now.color)
            if was.layer != LandmarkMesh.plain { XCTAssertEqual(was.layer, now.layer) }
        }
    }

    /// Every slot named is one of the palette's, in one set only; a model
    /// drawn as instances has no floodlit part, since their stage has no
    /// such layer (`Map3DLandmarkInstancesTests`).
    func testTheSlotsAreThePalettes() {
        for landmark in Map3DLandmarkRegistry.landmarks {
            let sets = [landmark.glass, landmark.bandedGlass, landmark.floodlit, landmark.glowing]
            let slots = sets.flatMap { Array($0) }
            XCTAssertTrue(slots.allSatisfy(landmark.palette.indices.contains), "\(landmark.id): \(slots.sorted()) of \(landmark.palette.count)")
            // Glass and banded glass may share a slot (banded wins), as before.
            let lit = landmark.floodlit, glow = landmark.glowing, windows = landmark.glass.union(landmark.bandedGlass)
            XCTAssertTrue(lit.isDisjoint(with: glow) && lit.isDisjoint(with: windows) && glow.isDisjoint(with: windows), "\(landmark.id): a slot in two sets")
            if landmark.sharedMesh != nil { XCTAssertTrue(lit.isEmpty, "\(landmark.id) is drawn as instances") }
        }
        for bridge in Map3DTrussBridge.allCases {
            XCTAssertTrue(bridge.glowing.allSatisfy(bridge.palette.indices.contains), "\(bridge)")
        }
    }

    /// The layers that give light at night.
    static let lights: Set<Float> = [LandmarkMesh.curtain, LandmarkMesh.floors, Map3DVertex.floodlit, Map3DVertex.glowing]

    static func isLit(_ mesh: LandmarkMesh) -> Bool { mesh.vertices.contains { lights.contains($0.layer) } }

    /// The share of the model's surface on `layer`.
    static func share(_ mesh: LandmarkMesh, _ layer: Float) -> Float {
        var all: Float = 0, on: Float = 0
        for at in stride(from: 0, to: mesh.indices.count, by: 3) {
            let (a, b, c) = (mesh.vertices[Int(mesh.indices[at])], mesh.vertices[Int(mesh.indices[at + 1])], mesh.vertices[Int(mesh.indices[at + 2])])
            let area = Map3DPoint(b.x - a.x, b.y - a.y, b.z - a.z).cross(Map3DPoint(c.x - a.x, c.y - a.y, c.z - a.z)).length
            all += area
            if a.layer == layer { on += area }
        }
        return all > 0 ? on / all : 0
    }

    /// Natural spots, works, planting and ground, and the reconstructions of
    /// an age without lamps: dark on purpose (decision 2242).
    static let darkOnPurpose: Set<String> = [
        "tw-lalu-island", "suizenji-fuji-mound", "suizenji-stone-bridge-west", "suizenji-stone-bridge-east",
        "yehliu-queens-head", "yehliu-mushroom-rock-a", "yehliu-mushroom-rock-b", "kagoshima-tree-kamou-ookusu",
        "jp-yoshinogari-sanctuary", "jp-yoshinogari-watchtower",
        "rovaniemi-car-loading-ramp", "hk-park-paths-trees-west", "hk-park-paths-trees-east", "hk-park-tree-island",
        "hk-park-carousel", "hk-park-teacups",
    ]

    static func isDarkOnPurpose(_ id: String) -> Bool {
        darkOnPurpose.contains(id) || id.hasSuffix("-grove") || id.hasPrefix("fukuoka-gas-holder-") || id.hasPrefix("fukuoka-water-tower-")
    }

    /// Every landmark is lit, close by and from afar, but those dark on
    /// purpose. A new landmark says which of its parts are lit, or joins
    /// ``darkOnPurpose`` with its reason in its decision.
    func testEveryLandmarkIsLitButThoseDarkOnPurpose() {
        var lit = 0, dark: [String] = [], darkFar: [String] = []
        for landmark in Map3DLandmarkRegistry.landmarks where !Self.isDarkOnPurpose(landmark.id) {
            if Self.isLit(landmark.model(full: true)) { lit += 1 } else { dark.append(landmark.id) }
            if !Self.isLit(landmark.model(full: false)) { darkFar.append(landmark.id) }
        }
        XCTAssertEqual(dark, [], "lit nowhere at night")
        XCTAssertEqual(darkFar, [], "lit close by, dark from afar")
        XCTAssertGreaterThanOrEqual(lit, 300)
        for id in Self.darkOnPurpose {
            guard let landmark = Map3DLandmarkRegistry.registration(id) else { XCTFail("\(id) is no landmark"); continue }
            XCTAssertFalse(Self.isLit(landmark.model(full: true)), "\(id) is lit")
        }
    }

    /// The best known of each kind, floodlit or with their lamps on, not
    /// only by their windows, close by and from afar.
    func testTheBestKnownAreLitUp() {
        let signature: [String: [String]] = [
            "lighthouses and towers": ["tw-landmark-eluanbi-lighthouse", "jp-landmark-tokyo-tower", "jp-landmark-tokyo-skytree", "kansai-tsutenkaku",
                                       "kansai-kyoto-tower", "kansai-kobe-port-tower", "oita-beppu-tower", "hk-landmark-tst-clock-tower"],
            "forts, castles and gates": ["tw-fort-san-domingo", "tw-landmark-eternal-golden-castle", "tw-landmark-anping-old-fort", "tw-chihkan-tower",
                                         "tw-landmark-taipei-north-gate", "tw-landmark-hsinchu-east-gate", "kansai-osaka-castle-keep",
                                         "kumamoto-castle-keep", "jp-castles-kokura", "jp-landmark-heijo-suzakumon"],
            "temples, shrines and Buddhas": ["jp-landmark-byodoin-phoenix-hall", "jp-dazaifu-honden", "tw-dragon-tiger-pagodas", "tw-cien-pagoda",
                                             "tw-landmark-beigang-chaotian-temple", "tpe-temple-cixian", "tpe-temple-longshan", "fgs-big-buddha",
                                             "fgs-pagoda-1", "tw-baguashan-buddha", "hk-tiantan-buddha", "jp-landmark-todaiji-daibutsuden"],
            "bridges": ["kansai-kyoto-togetsukyo", "tw-bitan-bridge", "tw-guandu-bridge", "jp-chikugo-lift-bridge", "tw-pengwan-bridge",
                        "tw-landmark-great-harbor-bridge", "nagasaki-meganebashi", "yamaguchi-kintai-bridge", "yamaguchi-kanmon-bridge-moji"],
            "stations and halls": ["tw-kaohsiung-old-station", "jp-mojiko-station", "tw-landmark-national-taiwan-museum", "tw-taichung-opera",
                                   "hk-space-museum", "hk-court-of-final-appeal", "tw-landmark-taipei-dome", "tw-landmark-kaohsiung-national-stadium"],
        ]
        for (kind, ids) in signature {
            for id in ids {
                guard let landmark = Map3DLandmarkRegistry.registration(id) else { XCTFail("\(id) is no landmark"); continue }
                for full in [true, false] {
                    let layers = Set(landmark.model(full: full).vertices.map(\.layer))
                    XCTAssertFalse(layers.isDisjoint(with: [Map3DVertex.floodlit, Map3DVertex.glowing]), "\(kind): \(id) \(full ? "near" : "far")")
                }
            }
        }
        // The lantern shines, the tower under it is floodlit.
        let lighthouse = Map3DLandmarkRegistry.registration("tw-landmark-eluanbi-lighthouse")?.model(full: true).vertices ?? []
        let lantern = lighthouse.filter { $0.layer == Map3DVertex.glowing }.map(\.z).min() ?? 0
        let tower = lighthouse.filter { $0.layer == Map3DVertex.floodlit }.map(\.z).max() ?? 0
        XCTAssertGreaterThan(lantern, 15)
        XCTAssertGreaterThan(tower, 15)
        // The windowed halls that had no window lit before.
        for id in ["tw-fenqihu-garage", "jp-bungo-mori-roundhouse", "hk-peninsula-hotel", "kagoshima-city-hall", "hk-m-plus"] {
            let mesh = Map3DLandmarkRegistry.registration(id)?.model(full: true).vertices ?? []
            XCTAssertTrue(mesh.contains { $0.layer == LandmarkMesh.curtain }, "\(id): its windows")
        }
        XCTAssertTrue(Map3DChanghuaRoundhouse.model(full: true).vertices.contains { $0.layer == LandmarkMesh.curtain })
    }

    /// The two truss bridges' steel glows in its own colour, their decks
    /// and piers stay dark, and nothing of them is floodlit: they are
    /// drawn as instances.
    func testTheTrussBridgesSteelGlows() {
        for bridge in Map3DTrussBridge.allCases {
            var lit: Set<UInt32> = []
            for piece in Set(bridge.pieces.map(\.model)) {
                for full in [true, false] {
                    let vertices = bridge.model(piece, full: full).vertices
                    XCTAssertTrue(vertices.allSatisfy { [LandmarkMesh.plain, Map3DVertex.glowing].contains($0.layer) }, piece)
                    lit.formUnion(vertices.filter { $0.layer == Map3DVertex.glowing }.map(\.color))
                }
            }
            XCTAssertEqual(lit, [bridge.palette[0]], "\(bridge)")
        }
    }

    /// Light picks a landmark's lines out; it does not cover it: at most
    /// three fifths of a model floodlit, a third glowing. The three over
    /// that are nothing but the line: a gate of two posts, a track, arches.
    func testNoLandmarkIsLitAllOver() {
        let lines: Set<String> = ["kagoshima-terukuni-torii", "hk-ocean-park-arctic-blast", "tw-guandu-bridge"]
        for landmark in Map3DLandmarkRegistry.landmarks where !(landmark.floodlit.isEmpty && landmark.glowing.isEmpty) {
            let mesh = landmark.model(full: true)
            let floodlit = Self.share(mesh, Map3DVertex.floodlit), glowing = Self.share(mesh, Map3DVertex.glowing)
            XCTAssertGreaterThan(floodlit + glowing, 0, "\(landmark.id): its lit parts are not drawn")
            if !lines.contains(landmark.id) { XCTAssertLessThanOrEqual(floodlit, 0.6, "\(landmark.id) floodlit") }
            XCTAssertLessThanOrEqual(glowing, 1.0 / 3, "\(landmark.id) glowing")
        }
    }
}

extension Map3DVertex {
    /// A window's face (``Map3DLandmarkRegistration/glass`` or its banded
    /// glass), not a part floodlit or glowing.
    var isWindow: Bool { layer == LandmarkMesh.curtain || layer == LandmarkMesh.floors }
}
