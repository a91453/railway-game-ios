import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1747: the Taiwan, Kyushu, Kansai and Hong Kong discovery spots
/// say what the railway really does there, and the Danhai one stands on the
/// light rail's real track (`rail_tracks.json`, OSM, decision 402).
final class RailDiscovery4RegionsAlignmentTests: XCTestCase {
    /// The Danhai light rail's tracks, as (latitude, longitude) polylines.
    private static func danhaiTracks() throws -> [[(Double, Double)]] {
        let url = Map3DRealTrainsTests.resources.appendingPathComponent("RealRailways/rail_tracks.json")
        let tracks = try RealRailTracks(data: Data(contentsOf: url))
        let lines = tracks.tracks.filter { $0.system == "ntdlrt" }.map { $0.points.map { ($0.latitude, $0.longitude) } }
        XCTAssertFalse(lines.isEmpty)
        return lines
    }

    /// Metres from `point` to the segment `a`–`b` on a local flat plane.
    private static func metres(_ point: (Double, Double), _ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let kx = 111_320 * cos(point.0 * .pi / 180), ky = 110_540.0
        let ax = (a.1 - point.1) * kx, ay = (a.0 - point.0) * ky
        let dx = (b.1 - a.1) * kx, dy = (b.0 - a.0) * ky
        let length = dx * dx + dy * dy
        let t = length == 0 ? 0 : max(0, min(1, -(ax * dx + ay * dy) / length))
        return hypot(ax + t * dx, ay + t * dy)
    }

    private static func metres(_ point: (Double, Double), toPolyline line: [(Double, Double)]) -> Double {
        zip(line, line.dropFirst()).map { metres(point, $0, $1) }.min() ?? .infinity
    }

    private func spot(_ id: String) throws -> RailScenicSpot {
        try XCTUnwrap(RailDiscovery.allScenicSpots.first { $0.id == id }, id)
    }

    func testDanhaiSpotLiesOnTheLightRail() throws {
        let danhai = try spot("tw-danhai-bay")
        let point = (danhai.latitude, danhai.longitude)
        let nearest = try Self.danhaiTracks().map { Self.metres(point, toPolyline: $0) }.min() ?? .infinity
        // It stood 352 m off the track before decision 1747.
        XCTAssertLessThanOrEqual(nearest, 50, "tw-danhai-bay is \(Int(nearest)) m from the light rail")
        XCTAssertEqual(danhai.headingDegrees, 225)
    }

    func testDanhaiGuideDoesNotCallTheBlueOceanLineElevated() throws {
        let danhai = try spot("tw-danhai-bay")
        XCTAssertFalse(danhai.guideZH.contains("高架"))
        XCTAssertFalse(danhai.guideEN.lowercased().contains("elevated"))
        XCTAssertFalse(danhai.guideJA.contains("高架"))
        XCTAssertTrue(danhai.guideEN.contains("street level"))
    }

    /// The Pingxi Line leaves the Yilan Line at Sandiaoling; at Ruifang only
    /// the Shen'ao Line branches off.
    func testRuifangGuideBranchesOnlyTheShenaoLine() throws {
        let ruifang = try spot("tw-ruifang-coast")
        XCTAssertTrue(ruifang.guideZH.contains("分出深澳線"))
        XCTAssertTrue(ruifang.guideEN.contains("Shen'ao Line leaves"))
        XCTAssertTrue(ruifang.guideJA.contains("深澳線が分岐"))
        XCTAssertFalse(ruifang.guideZH.contains("平溪線在此分流"))
        XCTAssertFalse(ruifang.guideEN.contains("splits toward Pingxi"))
        XCTAssertFalse(ruifang.guideJA.contains("平渓線・深澳線が分岐"))
    }

    /// Only the East Rail Line crosses the harbour from Hung Hom.
    func testHungHomGuideSendsOnlyTheEastRailLineAcrossTheHarbour() throws {
        let hungHom = try spot("hk-hung-hom-heritage")
        XCTAssertFalse(hungHom.guideZH.contains("東鐵綫與屯馬綫"))
        XCTAssertFalse(hungHom.guideEN.contains("East Rail and Tuen Ma Lines"))
        XCTAssertFalse(hungHom.guideJA.contains("東鉄線と屯馬線が"))
        XCTAssertTrue(hungHom.guideEN.contains("East Rail Line now continues under the harbour"))
    }

    func testKaohsiungCanopyUsesItsOfficialName() throws {
        let canopy = try spot("tw-kaohsiung-canopy")
        XCTAssertTrue(canopy.titleZH.contains("綠之丘"))
        XCTAssertTrue(canopy.titleEN.contains("Green Hill"))
        XCTAssertTrue(canopy.titleJA.contains("緑の丘"))
        XCTAssertFalse(canopy.guideZH.contains("雲朵"))
    }

    func testNagasakiGuideSaysHillsideTownNotRiceTerraces() throws {
        let nagasaki = try spot("jp-nagasaki-harbor")
        XCTAssertFalse(nagasaki.guideZH.contains("梯田"))
        XCTAssertTrue(nagasaki.guideZH.contains("坂道山城"))
    }

    /// The discovery panel covers the five launch maps and nothing else, and
    /// every spot stands inside its own map's bounds.
    func testSpotsStayWithinTheFiveLaunchMaps() {
        XCTAssertEqual(RailDiscoveryRegion.allCases, [.taiwan, .kyushu, .kansai, .hongKong, .rovaniemi])
        let spots = RailDiscovery.allScenicSpots
        XCTAssertEqual(Set(spots.map(\.id)).count, spots.count)
        for spot in spots {
            let bounds = spot.region.coordinateBounds
            XCTAssertTrue((bounds.minLatitude...bounds.maxLatitude).contains(spot.latitude), spot.id)
            XCTAssertTrue((bounds.minLongitude...bounds.maxLongitude).contains(spot.longitude), spot.id)
            XCTAssertEqual(RailDiscovery.curatedSpots(for: spot.region).filter { $0.id == spot.id }.count, 1, spot.id)
        }
    }
}
