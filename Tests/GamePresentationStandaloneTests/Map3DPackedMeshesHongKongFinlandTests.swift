import Foundation
@testable import Map3DMeshData
import XCTest

/// Decision 2410. The registry locks cover the registered landmarks. Check the
/// other meshes against their lengths and FNV-1a values before packing, including
/// the station canopy and the gondola which have no separate far model.
final class Map3DPackedMeshesHongKongFinlandTests: XCTestCase {
    func testMeshesOutsideTheLandmarkRegistry() throws {
        try check(Map3DFinlandStationMesh.self, [
            "station-generic-finland": (21476, 0x00fdb9c334b3d0e7),
            "station-generic-finland-far": (4372, 0xb4c745a1bd06e697),
        ])
        try check(Map3DHKDreamParkTurningMesh.self, [
            "hk-park-arm-spinner-arms": (11324, 0xa974d0fff19ab1bb),
            "hk-park-arm-spinner-arms-far": (5284, 0x20066b83019a70c9),
            "hk-park-carousel-turntable": (17396, 0xf365cbaf5fa7fa5b),
            "hk-park-carousel-turntable-far": (6964, 0xe0abeba49ef1b6a3),
            "hk-park-rocket-spinner-arms": (11324, 0x5d5d291b668200e8),
            "hk-park-rocket-spinner-arms-far": (4084, 0xe941543c86f7a9b3),
            "hk-park-teacups-sub1": (8752, 0x4ea4e0d22c4f049f),
            "hk-park-teacups-sub1-far": (3168, 0x940f01973b3585c1),
            "hk-park-teacups-sub2": (8752, 0x55a4e5f0a95ddc88),
            "hk-park-teacups-sub2-far": (3168, 0xc2d95c9c7b849ff9),
            "hk-park-teacups-sub3": (8752, 0x4ea4e0d22c4f049f),
            "hk-park-teacups-sub3-far": (3168, 0x940f01973b3585c1),
            "hk-park-teacups-turntable": (3308, 0xd64f617421d39368),
            "hk-park-teacups-turntable-far": (2188, 0xdef611473be9dc10),
        ])
        try check(Map3DHongKongLandmarkMeshes.self, [
            "cheung-kong-center": (40710, 0x6e37d68592dc0b44),
            "cheung-kong-center-far": (13445, 0x4c114de7428fb374),
            "convention-centre": (118489, 0x0efec6ca2c707ce6),
            "convention-centre-far": (52179, 0x5221559fb3f8df75),
            "hsbc-main-building": (105002, 0x5ebc24b248e52f1e),
            "hsbc-main-building-far": (33270, 0xce98dc8e583708cf),
            "international-commerce-centre": (33331, 0xe73c53fd67608b0b),
            "international-commerce-centre-far": (16395, 0x6a2febaf2fc1c27a),
        ])
        try check(Map3DHongKongStationMesh.self, [
            "station-generic-hk-1f": (7132, 0xd990d3132968a486),
            "station-generic-hk-1f-far": (3288, 0x94259afcbb081564),
            "station-generic-hk-2f": (13536, 0x8d5927902e871d62),
            "station-generic-hk-2f-far": (3580, 0x6908b63611d03cc4),
            "station-generic-hk-front-canopy": (1352, 0x7c75152ae6d98110),
            "station-generic-hk-halt": (11444, 0xe23932400fd4f7b5),
            "station-generic-hk-halt-far": (2472, 0x89274b2aef637488),
            "station-generic-hk-wing-1": (3220, 0xc115677f992645b6),
            "station-generic-hk-wing-1-far": (1060, 0x665493282ccfb179),
            "station-generic-hk-wing-2": (6408, 0x2aa96092a61b5b6a),
            "station-generic-hk-wing-2-far": (1480, 0x149ed3d3d7e01879),
        ])
        try check(Map3DOceanParkCableCarMesh.self, [
            "hk-ocean-park-cable-tower": (6472, 0xe2a688599746efd0),
            "hk-ocean-park-cable-tower-far": (3040, 0xc5f43a80403d3d10),
            "hk-ocean-park-gondola": (2852, 0x8013929e1dbd3bd0),
        ])
        try check(Map3DOceanParkWheelRotorMesh.self, [
            "hk-ocean-park-wheel-cabin-blue": (296, 0xc635f55cdcbec180),
            "hk-ocean-park-wheel-cabin-blue-far": (136, 0x01740873993c45c7),
            "hk-ocean-park-wheel-cabin-teal": (296, 0x06e003355f0369dc),
            "hk-ocean-park-wheel-cabin-teal-far": (136, 0x04f1d7904981a10f),
            "hk-ocean-park-wheel-cabin-white": (296, 0x16950148edcb2b5b),
            "hk-ocean-park-wheel-cabin-white-far": (136, 0x85efac32d328986b),
            "hk-ocean-park-wheel-cabin-yellow": (296, 0x5e59914556f6a393),
            "hk-ocean-park-wheel-cabin-yellow-far": (136, 0xe44f21fa24639abf),
            "hk-ocean-park-wheel-ring": (20960, 0xb22f8421463d79cd),
            "hk-ocean-park-wheel-ring-far": (5936, 0xd97a74903791ef41),
        ])
        try check(Map3DRovaniemiStationWinterMesh.self, [
            "station-rovaniemi-winter": (37564, 0x62216325ec5bcdc2),
            "station-rovaniemi-winter-far": (16276, 0x609065e881105f85),
        ])
    }

    private func check(_ meshes: any Map3DPackedMeshes.Type, _ expected: [String: (length: Int, fnv: UInt64)]) throws {
        let name = String(describing: meshes)
        let pack = try XCTUnwrap(Map3DMeshPack.named(name), name)
        try pack.verifyAllPayloads()
        XCTAssertEqual(Set(pack.names), Set(expected.keys), name)
        for (key, value) in expected {
            let data = try XCTUnwrap(meshes.bytes(key), key)
            XCTAssertEqual(data.count, value.length, key)
            XCTAssertEqual(data.withUnsafeBytes(Map3DMeshPack.fnv1a64), value.fnv, key)
        }
    }
}
