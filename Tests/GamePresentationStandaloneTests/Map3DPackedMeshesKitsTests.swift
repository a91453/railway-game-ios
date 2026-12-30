import Foundation
@testable import Map3DMeshData
import XCTest

/// Decision 2431: the station and building kits, street props, road
/// vehicles, people, animals and Sky Gate Bridge moved to packs, checked
/// against the Base64 text they were moved from.
final class Map3DPackedMeshesKitsTests: XCTestCase {
    /// Each enum's number of meshes, and the length and FNV-1a 64 of all of
    /// them one after another in their names' byte order. A model made again
    /// changes its line.
    private static let moved: [(meshes: any Map3DPackedMeshes.Type, count: Int, bytes: Int, fnv: UInt64)] = [
        (Map3DArticulatedBusMesh.self, 2, 43874, 0x9e30c80a5215960c),
        (Map3DBicycleMesh.self, 2, 19260, 0xf955a672ed4ed7bd),
        (Map3DCementSiloMesh.self, 2, 26068, 0x519fbe476aa91bbe),
        (Map3DCivicRedesignMesh.self, 2, 18192, 0x823360129af48011),
        (Map3DCivicWave2Mesh.self, 6, 58348, 0xc78624a30ee350d5),
        (Map3DCoastalRedesignMesh.self, 9, 68900, 0xe372bff03e7fe78b),
        (Map3DCommercialPilotMesh.self, 6, 66084, 0x5bb88435d61e3d8c),
        (Map3DCommercialWave2Mesh.self, 8, 64532, 0x97b665a4661c9f82),
        (Map3DCommuterFigureMesh.self, 2, 5792, 0x4551f97f7d9279b7),
        (Map3DCrossingGateMesh.self, 6, 22332, 0xa9072264ad8c26b5),
        (Map3DDepotPartsMesh.self, 8, 76748, 0xc86949560d6fd07a),
        (Map3DEstateAmusementParkMesh.self, 2, 74092, 0xf8484063e5ec8a60),
        (Map3DEstateDayWorkMesh.self, 6, 70616, 0xaa60ed97ff417a06),
        (Map3DEstateDepartmentStoreMesh.self, 2, 24396, 0x08bc7706cce6b262),
        (Map3DEstateHotelTowerMesh.self, 2, 14836, 0x4dc704c10bb09ba3),
        (Map3DEstateNightLeisureMesh.self, 6, 69564, 0xe34593831e49b6f2),
        (Map3DFinlandStreetMesh.self, 13, 31859, 0x947ac15d3e5b2d3e),
        (Map3DFlatironBuildingsMesh.self, 6, 49548, 0xd202b9dafff8a836),
        (Map3DGarbageTruckMesh.self, 2, 20408, 0x0a382df6a28774e5),
        (Map3DGenericStationMesh.self, 13, 45704, 0x89ba9fe36edd8c67),
        (Map3DHarborWaveB2Mesh.self, 14, 66816, 0x728315c2809f8547),
        (Map3DHongKongVehiclesMesh.self, 3, 69596, 0x9c1a65730947db61),
        (Map3DJapanCarsMesh.self, 2, 18104, 0xd0c08772fdd6ea7b),
        (Map3DJapanModernStationMesh.self, 2, 26048, 0x732d7f42a12ee9aa),
        (Map3DJapanPoleMesh.self, 5, 13504, 0xb71c8228e7f8722a),
        (Map3DJapanRoadsideRestaurantMesh.self, 1, 9660, 0x1bd06c7ec5f3e768),
        (Map3DJapanSignalMesh.self, 3, 9708, 0x2b0eb7c020cede70),
        (Map3DJapanStationMesh.self, 2, 33344, 0x40eafd6bc8e9e243),
        (Map3DJapanStudioMesh.self, 4, 11282, 0x81555ebc085e367b),
        (Map3DLightRailStationMesh.self, 2, 49632, 0xaaa3f71a5ac2e758),
        (Map3DMarketParkWorksWaveA2Mesh.self, 9, 47396, 0xe30ca5ee97900087),
        (Map3DMeshyMarketTempleMesh.self, 4, 17384, 0x9685a16566bc2264),
        (Map3DNordicHousesMesh.self, 5, 28640, 0x50412dcfd24f309f),
        (Map3DOldElevatedStationMesh.self, 24, 180636, 0xadc54b63ed5666ed),
        (Map3DOldGroundStationMesh.self, 9, 248764, 0xe8d2d4ded82269b7),
        (Map3DOldOvertrackMesh.self, 6, 135052, 0xc40eab7ab81a8ccd),
        (Map3DOldUndergroundStationMesh.self, 35, 77124, 0x045d8f82f68638f4),
        (Map3DPedestrianBatch2Mesh.self, 17, 56404, 0x749158c527d3b733),
        (Map3DPedestrianMesh.self, 10, 31504, 0xd1a33a9537218d33),
        (Map3DPlatformTransferSignMesh.self, 2, 5952, 0x7f7e606fea50b075),
        (Map3DPlayerSchoolHospitalMesh.self, 3, 32348, 0x868fcba0c9a16233),
        (Map3DPlayerShopOfficeMesh.self, 2, 42260, 0x7c7fc59c5250056e),
        (Map3DRealDepotKitMesh.self, 2, 23372, 0xbba7cef50b36b7f4),
        (Map3DReindeerMesh.self, 8, 150840, 0x098b83f187f307bb),
        (Map3DSceneryPropsMesh.self, 8, 19670, 0x7982896d1a2d744b),
        (Map3DScooterMesh.self, 10, 26556, 0x318c9e490292f850),
        (Map3DSkyGateBridgeMesh.self, 8, 92116, 0x82f894be4c547484),
        (Map3DStationCommercialBuildingMesh.self, 2, 71832, 0x37bfaf87a9002e70),
        (Map3DStationFootbridgeMesh.self, 26, 47544, 0x9b750806780e9c5e),
        (Map3DStationHubKitMesh.self, 4, 27424, 0x2421f39433b33f39),
        (Map3DStreetFurnitureWaveA1Mesh.self, 6, 12976, 0x469fa84f637f0da1),
        (Map3DStreetVehiclesWaveB1Mesh.self, 16, 85304, 0x9673d89f3516cf26),
        (Map3DTaiwanCarsMesh.self, 4, 42036, 0xda65d93918615f7b),
        (Map3DTaiwanStreetMesh.self, 5, 14506, 0x9103768cc9d551dc),
        (Map3DTemplePropMesh.self, 9, 23392, 0xe69fed4eaebe4efa),
        (Map3DTempleStoneLionMesh.self, 2, 11912, 0xf76344182d6f78d9),
        (Map3DTerminalHallMesh.self, 2, 80136, 0xb661c30db0ca7559),
        (Map3DTramStopMesh.self, 2, 11424, 0x89e0fc805edaff7a),
        (Map3DViaductShopsMesh.self, 3, 13776, 0xf5d30231953e3dcf),
        (Map3DVintageLineAccessoriesMesh.self, 10, 58112, 0xc570a03142fa60f7),
        (Map3DWaterfowlMesh.self, 3, 7836, 0xe201339c6667f845),
        (Map3DWaveB3ResidentialMesh.self, 8, 54096, 0xf72090b444546064),
        (Map3DWinterDecorMesh.self, 5, 23792, 0x5807e37807ada43d),
        (Map3DYellowTitMesh.self, 4, 14768, 0x3913356831880a1d),
    ]

    func testTheMovedMeshesAreTheOnesTheBase64Held() throws {
        XCTAssertEqual(Self.moved.count, 64)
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

    /// The commuter's shell keeps the two constants its tool writes.
    func testTheCommuterKeepsItsConstants() {
        XCTAssertEqual(Map3DCommuterFigureMesh.encodedStanding, Map3DCommuterFigureMesh.bytes("encodedStanding")?.base64EncodedString())
        XCTAssertEqual(Map3DCommuterFigureMesh.encodedWalking, Map3DCommuterFigureMesh.bytes("encodedWalking")?.base64EncodedString())
    }

    /// ``Map3DNordicHousesMesh`` is asked before ``Map3DWaveB3ResidentialMesh``,
    /// so a name in both would hide the second's mesh.
    func testTheNordicHousesOfTwoPacksShareNoName() throws {
        let first = try XCTUnwrap(Map3DMeshPack.named("Map3DNordicHousesMesh")).names
        let second = try XCTUnwrap(Map3DMeshPack.named("Map3DWaveB3ResidentialMesh")).names
        XCTAssertEqual(Set(first).intersection(second), [])
    }
}
