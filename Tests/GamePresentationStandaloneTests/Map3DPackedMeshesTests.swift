import Foundation
@testable import Map3DMeshData
import XCTest

/// Check the original bytes of the first batch (decision 2372) and
/// samples from subsequent migrations.
final class Map3DPackedMeshesTests: XCTestCase {
    private typealias Mesh = (bytes: Int, fnv: UInt64)

    /// Each near model's name (its far one's ends in `-far`), and the length
    /// and FNV-1a 64 of both, taken from the Base64 text before the move. A
    /// model made again changes its line.
    private static let moved: [(meshes: any Map3DPackedMeshes.Type, name: String, near: Mesh, far: Mesh)] = [
        (Map3DChiangKaiShekMemorialHallMesh.self, "tw-landmark-cks-memorial-hall",
         near: (32920, 0x5f507c4af5d7a5e2), far: (14752, 0xd7e3ab036b86cb30)),
        (Map3DChimeiMuseumMesh.self, "tw-landmark-chimei-museum",
         near: (61800, 0x79da38804398e986), far: (27588, 0x791d6ef789e725a8)),
        (Map3DGrandHotelMesh.self, "tw-landmark-grand-hotel-taipei",
         near: (54600, 0xe4b5a1ce8eb504c0), far: (24000, 0xba636ed908f1e610)),
        (Map3DKaohsiung85TowerMesh.self, "tw-landmark-kaohsiung-85-tower",
         near: (62080, 0x8ee12f62943da775), far: (27536, 0x0376a9c330d36fa3)),
        (Map3DKaohsiungMusicCenterMesh.self, "tw-kaohsiung-music-center",
         near: (59272, 0xabb8c07ac58ff0e9), far: (27804, 0xd7664ec907e22e00)),
        (Map3DLibertySquareGateMesh.self, "tw-landmark-liberty-square-gate",
         near: (32512, 0x797be5525bcc5550), far: (15332, 0x87e7a168dc815638)),
        (Map3DNationalConcertHallMesh.self, "tw-landmark-national-concert-hall",
         near: (38316, 0x8721c0a179670950), far: (17520, 0x612a1cacd773c567)),
        (Map3DNationalPalaceMuseumMesh.self, "tw-landmark-national-palace-museum",
         near: (43756, 0x7dab1639558f4181), far: (18876, 0x01064e98bcd73898)),
        (Map3DNationalTheaterMesh.self, "tw-landmark-national-theater",
         near: (38336, 0x17b3ab3211c8558d), far: (17500, 0xbffd644a7ddb9c83)),
        (Map3DPresidentialOfficeMesh.self, "tw-landmark-presidential-office",
         near: (53740, 0xc9cced01bda7beb8), far: (23672, 0xce80c6a3384b194a)),
        (Map3DShinKongLifeTowerMesh.self, "tw-landmark-shin-kong-life-tower",
         near: (35488, 0xa1ef172ce7bffb42), far: (16760, 0xf0bfc010ae97f19f)),
        (Map3DSunYatSenMemorialHallMesh.self, "tw-landmark-sun-yat-sen-memorial",
         near: (32068, 0xe82e2834247c3580), far: (15552, 0xb613544fdab56dc4)),
        (Map3DTaipei101Mesh.self, "tw-landmark-taipei-101",
         near: (63316, 0x5bb1968314f1597a), far: (26256, 0x0ee0be8f0f5f4ccf)),
        (Map3DTaipeiMainStationMesh.self, "tw-taipei-main-station",
         near: (71260, 0xaf0a705122d35391), far: (31316, 0x9f3fd926675b34ef)),
        (Map3DXimenRedHouseMesh.self, "tw-landmark-ximen-red-house",
         near: (33384, 0x8ca2dbc2b94a27de), far: (12968, 0x43dcb11dba72e63c)),
        // Decision 2382: a shared registration file, a station and a Tokyo tower.
        (Map3DOsakaCastleKeepMesh.self, "kansai-osaka-castle-keep",
         near: (44332, 0x621a90e7eb7eda43), far: (18412, 0x965c3e01fda79219)),
        (Map3DKyotoStationMesh.self, "jp-station-kyoto",
         near: (57136, 0x7248f6dd9c3dc3b0), far: (24836, 0x74e1bd0f9ab1bdb6)),
        (Map3DTokyoSkytreeMesh.self, "jp-landmark-tokyo-skytree",
         near: (46228, 0x89e2c3e75ac666d0), far: (18228, 0x3612d92f6c022a39)),
        // Decision 2397: Hakata Station, Fukuoka Tower and Kumamoto Castle's keep.
        (Map3DHakataStationMesh.self, "hakata-station",
         near: (102576, 0x9ee569d36baa7840), far: (42704, 0x357775b61d303f06)),
        (Map3DFukuokaTowerMesh.self, "fukuoka-tower",
         near: (37352, 0x9694f5cf4b7bef20), far: (16316, 0x6c2deb72097865be)),
        (Map3DKumamotoCastleKeepMesh.self, "kumamoto-castle-keep",
         near: (54768, 0x6061286fbb3bf710), far: (24752, 0x42b9927e40e6370c)),
    ]

    func testTheMovedMeshesAreTheOnesTheBase64Held() throws {
        for (meshes, name, near, far) in Self.moved {
            let enumName = String(describing: meshes)
            let pack = try XCTUnwrap(Map3DMeshPack.named(enumName), enumName)
            try pack.verifyAllPayloads()
            XCTAssertEqual(Set(pack.names), [name, name + "-far"])
            let encoded = meshes.encoded
            XCTAssertEqual(Set(encoded.keys), [name, name + "-far"])
            for (mesh, expected) in [(name, near), (name + "-far", far)] {
                let bytes = try XCTUnwrap(meshes.bytes(mesh), mesh)
                XCTAssertEqual(bytes.count, expected.bytes, mesh)
                XCTAssertEqual(bytes.withUnsafeBytes(Map3DMeshPack.fnv1a64), expected.fnv, mesh)
                XCTAssertEqual(encoded[mesh].flatMap { Data(base64Encoded: $0) }, bytes, mesh)
            }
            XCTAssertNil(meshes.bytes(name + "-none"))
        }
    }

    func testAnEnumWithNoPackHasNoMeshes() {
        enum Map3DNoPackMesh: Map3DPackedMeshes {}
        XCTAssertNil(Map3DNoPackMesh.bytes("mesh"))
        XCTAssertEqual(Map3DNoPackMesh.encoded, [:])
    }
}
