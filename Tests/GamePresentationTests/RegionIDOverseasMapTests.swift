import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1245: every ``OverseasMap`` is one ``RegionID`` and back, and a
/// `pack.json` without `borderPortals` or `connectedRegionIDs` (every pack
/// the game has but Kansai's, decision 1262) reads as having none
/// (``MapPack/RegionLinks``).
final class RegionIDOverseasMapTests: XCTestCase {
    private static let packs = BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("MapPacks")

    func testEachMapIsOneRegionAndBack() {
        for map in OverseasMap.allCases {
            XCTAssertEqual(map.regionID.overseasMap, map, "\(map)")
            // Decision 1262: Kansai's region was named before its map
            // (decision 1245's `jp-kansai`). Decision 1278: the map is
            // open (``OverseasMaps/open``); GameCore's `isOpenForGameplay`,
            // which no rule reads yet, still names only the four first.
            XCTAssertEqual(map.regionID.rawValue, map == .kansai ? "jp-kansai" : map == .tokyo ? "jp-tokyo" : map.rawValue, "a map's region keeps its name: \(map)")
            XCTAssertEqual(map.regionID.isOpenForGameplay, ![.kansai, .tokyo].contains(map), "\(map)")
        }
        XCTAssertTrue(OverseasMaps.open.contains(.kansai))
        XCTAssertFalse(OverseasMaps.open.contains(.tokyo), "decision 1855")
        for region in RegionID.allCases {
            if let map = region.overseasMap { XCTAssertEqual(map.regionID, region) }
        }
        XCTAssertNil(RegionID.taiwan.overseasMap, "Taiwan's map is the game's own")
        XCTAssertEqual(RegionID.allCases.filter { $0.overseasMap == nil }, [.taiwan, .jpNagoya, .jpSanyo, .jpHokuriku])
        XCTAssertEqual(Set(OverseasMap.allCases.map(\.regionID)).count, OverseasMap.allCases.count, "no two maps are one region")
    }

    /// Decision 1262: Kansai's pack is the first with links, the portals
    /// of decision 1245's table that touch its region and the regions on
    /// their other sides.
    func testKansaisPackHasItsPortals() throws {
        let manifest = Self.packs.appendingPathComponent(OverseasMap.kansai.packFolder).appendingPathComponent("pack.json")
        let links = try MapPack.RegionLinks(manifest: try Data(contentsOf: manifest))
        XCTAssertEqual(links.borderPortals, BorderPortalCatalog.portals(touching: .jpKansai))
        XCTAssertEqual(links.borderPortals.count, 3)
        XCTAssertEqual(links.connectedRegionIDs, BorderPortalCatalog.neighbours(of: .jpKansai))
        XCTAssertEqual(MapPack(root: manifest.deletingLastPathComponent()).regionLinks, links)
        XCTAssertNotNil(MapPack.Layout(manifest: try Data(contentsOf: manifest)))
    }

    func testThePacksTheGameHasHaveNoLinksYet() throws {
        for map in OverseasMap.allCases where map != .kansai && OverseasMaps.open.contains(map) {
            let manifest = Self.packs.appendingPathComponent(map.packFolder).appendingPathComponent("pack.json")
            let data = try Data(contentsOf: manifest)
            XCTAssertEqual(try MapPack.RegionLinks(manifest: data), .empty, "\(map)")
            XCTAssertEqual(MapPack(root: manifest.deletingLastPathComponent()).regionLinks, .empty, "\(map)")
            XCTAssertNotNil(MapPack.Layout(manifest: data), "\(map) still opens")
        }
    }

    func testAPackReadsItsPortalsAndNeighbours() throws {
        let manifest = Data("""
            {"extent":{"north":35.1,"south":34.5,"west":135.0,"east":136.0},
             "connectedRegionIDs":["jp-sanyo","jp-nagoya"],
             "borderPortals":[{"id":"portal-sanyo-kansai","fromRegion":"jp-sanyo","toRegion":"jp-kansai","latitude":346978189,"longitude":1351523830,"headingDegrees":80,"systemIDs":["sanyoshinkansen"],"tunnelSectionID":"sanyo-kobe-tunnel","handoverSpeedLimitKmh":275}]}
            """.utf8)
        let links = try MapPack.RegionLinks(manifest: manifest)
        XCTAssertEqual(links.connectedRegionIDs, [.jpSanyo, .jpNagoya])
        XCTAssertEqual(links.borderPortals, [try XCTUnwrap(BorderPortalCatalog.portal(id: "portal-sanyo-kansai"))])
        XCTAssertNotNil(MapPack.Layout(manifest: manifest), "the links do not change how the map lies")
    }

    func testAPackWithLinksOutOfShapeStillOpens() throws {
        let manifest = Data("""
            {"extent":{"north":35.1,"south":34.5,"west":135.0,"east":136.0},"connectedRegionIDs":["jp-moon"]}
            """.utf8)
        XCTAssertThrowsError(try MapPack.RegionLinks(manifest: manifest))
        XCTAssertNotNil(MapPack.Layout(manifest: manifest))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("region-links-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try manifest.write(to: folder.appendingPathComponent("pack.json"))
        XCTAssertEqual(MapPack(root: folder).regionLinks, .empty)
    }
}
