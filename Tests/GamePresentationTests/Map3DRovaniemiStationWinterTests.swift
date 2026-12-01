import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Rovaniemi station (ROI) dedicated winter station building and VR
/// double-deck car-carrier loading ramp (`rovaniemi-station-winter-2026-12`,
/// `assets-2 #852`).
final class Map3DRovaniemiStationWinterTests: XCTestCase {
    private func station(_ profile: Map3DStationKit.Profile) -> Map3DStationKit.Station {
        Map3DStationKit.Station(id: "game-roi", name: "羅瓦涅米", system: "game", latitude: 0, longitude: 0, lines: [],
                                profile: profile, tier: 1, seed: 0, planned: false, isLandmark: false)
    }

    /// Both near and far station models decode at the studio's triangle counts,
    /// bounds and platform-side clearance, using only existing palette slots.
    func testStationWinterModelDecodes() throws {
        let near = try XCTUnwrap(Map3DRovaniemiStationWinter.model())
        let far = try XCTUnwrap(Map3DRovaniemiStationWinter.model(far: true))
        XCTAssertEqual(near.triangleCount, 3_528)
        XCTAssertEqual(far.triangleCount, 1_488)
        XCTAssertLessThan(far.triangleCount * 2, near.triangleCount)
        for model in [near, far] {
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.02)
            XCTAssertEqual(model.maximum.x - model.minimum.x, 48.0, accuracy: 0.05)
            XCTAssertEqual(model.maximum.y - model.minimum.y, 15.0, accuracy: 0.05)
            XCTAssertEqual(model.maximum.y, 7.5, accuracy: 0.02, "platform canopy overhang")
            XCTAssertEqual(model.minimum.y, -7.5, accuracy: 0.02, "street canopy overhang")
            XCTAssertEqual(model.maximum.z, 11.66, accuracy: 0.05, "brick chimney height")
            XCTAssertTrue(model.vertices.allSatisfy { Map3DRovaniemiStationWinter.meshPalette.contains($0.color) })
            XCTAssertEqual(Set(model.vertices.map(\.color)), Set(Map3DRovaniemiStationWinter.meshPalette))
            // Platform-side clearance: past y = +6 m only high eaves and canopy (z >= 3.20 m).
            let lowOverhang = model.vertices.filter { $0.y > 6.001 && $0.z < 3.20 }
            XCTAssertTrue(lowOverhang.isEmpty, "no ground-level geometry past y = +6 m")
        }
        // Key winter station colours present: ochre stucco, red-brown eaves, roof snow, Finnish blue board.
        for colour in [Map3DPalette.houseWalls[4].color, Map3DPalette.cityRoofs[5].color,
                       Map3DPalette.sidewalk, Map3DPalette.finnishSignBlue, Map3DPalette.gold, Map3DPalette.ballast] {
            XCTAssertTrue(near.vertices.contains { $0.color == colour })
        }
    }

    /// Rovaniemi main station draws its dedicated winter station building (both
    /// near and far, and across expansions), while other Finnish stops keep the
    /// country station.
    func testStationKitUsesWinterBuildingForRovaniemiMainStation() throws {
        let nearModel = try XCTUnwrap(Map3DRovaniemiStationWinter.model())
        let farModel = try XCTUnwrap(Map3DRovaniemiStationWinter.model(far: true))
        for profile in [Map3DStationKit.Profile.regional, .halt] {
            var roi = StationKitBuilder()
            roi.finnish = true
            roi.rovaniemiMainStation = true
            roi.genericHouse(station(profile), expansion: nil)
            XCTAssertEqual(roi.mesh.triangleCount, nearModel.triangleCount)

            var roiExpanded = StationKitBuilder()
            roiExpanded.finnish = true
            roiExpanded.rovaniemiMainStation = true
            roiExpanded.genericHouse(station(profile), expansion: .hall)
            XCTAssertEqual(roiExpanded.mesh.triangleCount, nearModel.triangleCount, "keeps dedicated station when expanded")

            var otherFinland = StationKitBuilder()
            otherFinland.finnish = true
            otherFinland.genericHouse(station(profile), expansion: nil)
            XCTAssertEqual(otherFinland.mesh.triangleCount, try XCTUnwrap(Map3DFinlandStation.model()).triangleCount)
        }
        var roiFar = StationKitBuilder()
        roiFar.finnish = true
        roiFar.rovaniemiMainStation = true
        roiFar.genericHouse(station(.regional), expansion: nil, far: true)
        XCTAssertEqual(roiFar.mesh.triangleCount, farModel.triangleCount)

        // Check orientation: back wall at x = 7, platform canopy overhanging to x = 5.5,
        // long 48 m facade running along z (platforms).
        var kit = StationKitBuilder()
        kit.rovaniemiStationWinter(back: 7)
        let bounds = try XCTUnwrap(kit.mesh.bounds)
        XCTAssertEqual(bounds.min.x, 5.5, accuracy: 0.02)
        XCTAssertEqual(bounds.max.x, 20.5, accuracy: 0.02)
        XCTAssertEqual(bounds.max.z - bounds.min.z, 48.0, accuracy: 0.05)
        XCTAssertEqual(bounds.min.y, 0.25, accuracy: 0.02)
    }

    /// Coordinate matching picks Rovaniemi main station (ROI) and leaves other
    /// VR stations (such as Misi) to the Finnish country station.
    func testMainStationMatchingByCoordinateAndName() throws {
        let ground = try RovaniemiRailwaysTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let roi = frame.worldPosition(latitude: Map3DRovaniemiStationWinter.latitude,
                                      longitude: Map3DRovaniemiStationWinter.longitude)
        let misi = frame.worldPosition(latitude: 66.617959, longitude: 26.687584)
        XCTAssertTrue(Map3DRovaniemiStationWinter.isMainStation(at: (roi.x, roi.y), frame: frame, name: "Custom Name"))
        XCTAssertFalse(Map3DRovaniemiStationWinter.isMainStation(at: (misi.x, misi.y), frame: frame, name: "米西"))
        XCTAssertTrue(Map3DRovaniemiStationWinter.isMainStation(at: (0, 0), frame: nil, name: "羅瓦涅米"))
        XCTAssertTrue(Map3DRovaniemiStationWinter.isMainStation(at: (0, 0), frame: nil, name: "Rovaniemi"))
        XCTAssertFalse(Map3DRovaniemiStationWinter.isMainStation(at: (0, 0), frame: nil, name: "米西"))
    }

    /// The VR double-deck car-carrier loading ramp is registered on Rovaniemi's
    /// map, decodes both near and far models cleanly, and stands clear of the
    /// main line in Rovaniemi's scene.
    func testCarLoadingRampRegisteredAndStandsOnRovaniemiMap() throws {
        let ramp = Map3DRovaniemiCarLoadingRamp.registration
        XCTAssertEqual(ramp.id, "rovaniemi-car-loading-ramp")
        XCTAssertEqual(ramp.map, "rovaniemi")
        XCTAssertEqual(Map3DLandmarkRegistry.registration(ramp.id)?.id, ramp.id)

        let near = ramp.model(full: true)
        let far = ramp.model(full: false)
        XCTAssertEqual(near.indices.count / 3, 1_356)
        XCTAssertEqual(far.indices.count / 3, 540)
        XCTAssertLessThan(far.indices.count * 2, near.indices.count)
        XCTAssertEqual(Set(near.vertices.map(\.color)), Set(ramp.palette))
        XCTAssertTrue(near.vertices.contains { $0.color == Map3DPalette.mtrRed })
        XCTAssertTrue(near.vertices.contains { $0.color == Map3DPalette.sidewalk })

        let ground = try RovaniemiRailwaysTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: ramp.latitude, longitude: ramp.longitude)
        let region = WorldRegion(minX: at.x - 400 * metre, minY: at.y - 400 * metre,
                                 maxX: at.x + 400 * metre, maxY: at.y + 400 * metre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
        let built = builder.addHongKongLandmarks(frame: frame)
        XCTAssertTrue(built.contains(ramp.id), "car-loading ramp stands on Rovaniemi's map")
        let heights = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 20 }.map(\.y)
        XCTAssertGreaterThan(heights.max() ?? 0, (heights.min() ?? 0) + 4, "ramp stands 4.6 m tall")
    }

    /// With both VR lines bought, Rovaniemi's east car-loading ramp remains
    /// clear of the acquired main track and platforms.
    @MainActor
    func testCarLoadingRampStandsClearAfterBuyingRovaniemiLines() throws {
        let session = try RovaniemiRailwaysTests.rovaniemi()
        for lineID in ["vr:KJA", "vr:MUL"] {
            let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == lineID }, "missing \(lineID)")
            XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        }
        let ramp = Map3DRovaniemiCarLoadingRamp.registration
        let (_, built) = try Map3DStationLandmarksTests.built(
            round: ramp, world: session.world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(built.contains(ramp.id), "car-loading ramp stays clear of bought VR track and platforms")
    }
}
