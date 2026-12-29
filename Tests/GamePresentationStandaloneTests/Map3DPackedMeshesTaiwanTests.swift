import Foundation
@testable import Map3DMeshData
import XCTest

/// Decision 2415: Taiwan's stations and landmarks that no lock file of
/// `tools/landmarks/locks` holds, checked against the Base64 text they were
/// moved from.
final class Map3DPackedMeshesTaiwanTests: XCTestCase {
    /// Each enum's number of meshes, and the length and FNV-1a 64 of all of
    /// them one after another in their names' byte order. A model made again
    /// changes its line.
    private static let moved: [(meshes: any Map3DPackedMeshes.Type, count: Int, bytes: Int, fnv: UInt64)] = [
        (Map3DBaoanStationMesh.self, 2, 32592, 0x73e0b5f7bfb3d6f4),
        (Map3DBeimenStationMesh.self, 2, 23960, 0xd4a8ee4dc6ac0190),
        (Map3DChanghuaStationMesh.self, 2, 49926, 0x811225bc380235d1),
        (Map3DChaozhouStationMesh.self, 2, 58164, 0xa400b9ff3e4309e5),
        (Map3DChechengStationMesh.self, 2, 40384, 0x0a24def2ee12eff7),
        (Map3DChiayiStationMesh.self, 2, 54304, 0x713d70625492ef63),
        (Map3DChishangStationMesh.self, 2, 30944, 0x88e6825fa82ad5f4),
        (Map3DDashuIronBridgeMesh.self, 4, 16772, 0xe013f64f0b8978e0),
        (Map3DDawuStationMesh.self, 2, 41440, 0x66a4fda281a5c464),
        (Map3DDongshanStationMesh.self, 2, 51448, 0x2313f3640a08c063),
        (Map3DDouliuStationMesh.self, 2, 59816, 0xfee134ea06f87f03),
        (Map3DErshuiStationMesh.self, 2, 36256, 0xf7c4569d976ed829),
        (Map3DFangliaoStationMesh.self, 2, 44320, 0xb7b9783ce6c14474),
        (Map3DFenglinStationMesh.self, 2, 35532, 0x31a63cf4895f47ab),
        (Map3DFengyuanStationMesh.self, 2, 73028, 0x6f09d7bc4699fb5a),
        (Map3DFormosaEntrancesMesh.self, 2, 51608, 0x48ec66dd1d6bb7b2),
        (Map3DFuliStationMesh.self, 2, 29524, 0xfdab2db3b07a160b),
        (Map3DGuangfuStationMesh.self, 2, 43000, 0xa97d1f57691a245c),
        (Map3DGuanshanOldStationMesh.self, 2, 43608, 0xaab7e5a6b0812ff9),
        (Map3DHexingStationMesh.self, 2, 23084, 0xf3ae42f6e741d728),
        (Map3DHsinchuStationMesh.self, 2, 53532, 0xde633efdae8828d7),
        (Map3DHualienCanopyMesh.self, 2, 114352, 0xfb175ca9bf569925),
        (Map3DJijiStationMesh.self, 2, 40308, 0xf9fae8294941c50e),
        (Map3DJingtongStationMesh.self, 2, 25588, 0x2546c777fe845e34),
        (Map3DMiaoliStationMesh.self, 2, 68372, 0xd7a75a2f796e1331),
        (Map3DMinquanWestMesh.self, 83, 148640, 0x2718b9fb2e2e0123),
        (Map3DNangangStationMesh.self, 2, 48432, 0x8981c625a2e2f2a7),
        (Map3DNeiwanStationMesh.self, 2, 28372, 0xb6ea4a3ac5818b2b),
        (Map3DPingtungStationMesh.self, 2, 61908, 0xeca04b8faa1add90),
        (Map3DPingxiStationMesh.self, 2, 44108, 0x1ffd10d7b0aa2b8a),
        (Map3DRinanStationMesh.self, 2, 41436, 0x90f9eb18909403f7),
        (Map3DRuifangStationMesh.self, 2, 26036, 0x8288d3b3ae3ad913),
        (Map3DRuisuiStationMesh.self, 2, 35702, 0xc311ea56d5c07521),
        (Map3DShanjiaStationMesh.self, 2, 39696, 0x3a76a57f317deb72),
        (Map3DShifenStationMesh.self, 2, 30140, 0xa043b8ef93481856),
        (Map3DShuiliStationMesh.self, 2, 41588, 0x0c57bf57071bf2db),
        (Map3DSunMoonLandmarkMeshes.self, 7, 354872, 0x669560bae1cb57d2),
        (Map3DTaichungOldStationMesh.self, 2, 52940, 0x72a4e80f96fe90f4),
        (Map3DTaimaliStationMesh.self, 2, 45068, 0x41d49c6705f8ac16),
        (Map3DTainanStationMesh.self, 2, 53292, 0x4314b166220ca305),
        (Map3DTaipeiMRTStationMeshes.self, 8, 240696, 0x2bd16d01cbbc0f27),
        (Map3DXiluoBridgeMesh.self, 6, 28664, 0xddff016d46683a49),
        (Map3DXinyingStationMesh.self, 2, 39976, 0x6af65138b10164bd),
        (Map3DYuanlinStationMesh.self, 2, 60852, 0xf5304ba80ebf5bd1),
        (Map3DYuliStationMesh.self, 2, 37834, 0xcc825a01abdce874),
        (Map3DZhibenStationMesh.self, 2, 43956, 0x1adafc3926f1869d),
        (Map3DZhuifenStationMesh.self, 2, 38812, 0x087da6c6fedfe86d),
    ]

    func testTheMovedMeshesAreTheOnesTheBase64Held() throws {
        for (meshes, count, length, fnv) in Self.moved {
            let name = String(describing: meshes)
            let pack = try XCTUnwrap(Map3DMeshPack.named(name), name)
            try pack.verifyAllPayloads()
            let names = pack.names.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
            XCTAssertEqual(names.count, count, name)
            var all = Data()
            for mesh in names { all.append(try XCTUnwrap(meshes.bytes(mesh), mesh)) }
            XCTAssertEqual(all.count, length, name)
            XCTAssertEqual(all.withUnsafeBytes(Map3DMeshPack.fnv1a64), fnv, name)
        }
    }

    /// The station's groups keep the GLBs' order, which its pack does not.
    func testMinquanWestKeepsItsOrder() throws {
        let order = Map3DMinquanWestMesh.order, groups = Map3DMinquanWestMesh.groups
        XCTAssertEqual(groups.map(\.name), order.map(\.name))
        XCTAssertEqual(order.count, 83)
        for (group, expected) in zip(groups, order) {
            let bytes = try XCTUnwrap(Data(base64Encoded: group.mesh), group.name)
            XCTAssertEqual(bytes.count, 4 + 6 * expected.vertices + 6 * expected.triangles, group.name)
        }
    }
}
