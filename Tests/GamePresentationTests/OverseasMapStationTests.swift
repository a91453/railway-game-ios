import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1266: ``OverseasMap/map(ofSystem:station:)``, the map a real
/// station is on when its system has a section on two maps (the Sanyo
/// Shinkansen: Hakata to Shin-Iwakuni on Fukuoka's, Shin-Osaka and
/// Shin-Kobe on Kansai's), and the station stamps and exploration bounties
/// that group by it.
@MainActor
final class OverseasMapStationTests: XCTestCase {
    /// The Sanyo Shinkansen's stations from Shin-Osaka to Himeji are
    /// Kansai's, in either spelling; Kokura, Hakata and those between are
    /// Fukuoka's; ``OverseasMap/map(ofSystem:)`` is unchanged.
    func testTheSanyoShinkansenIsSplitByStation() {
        for name in ["新大阪", "新神戶", "新神戸", "西明石", "姬路", "姫路"] {
            XCTAssertEqual(OverseasMap.map(ofSystem: "sanyoshinkansen", station: name), .kansai, name)
        }
        for name in ["小倉", "博多", "新下關", "新山口", "新岩國"] {
            XCTAssertEqual(OverseasMap.map(ofSystem: "sanyoshinkansen", station: name), .fukuoka, name)
        }
        XCTAssertEqual(OverseasMap.map(ofSystem: "sanyoshinkansen"), .fukuoka)
    }

    /// A system only one map holds is that map's whatever the station,
    /// and one of Taiwan's is on none.
    func testASystemOfOneMapIgnoresTheStation() {
        XCTAssertEqual(OverseasMap.map(ofSystem: "osakametro", station: "梅田"), .kansai)
        XCTAssertEqual(OverseasMap.map(ofSystem: "jrwest", station: "新大阪"), .kansai)
        XCTAssertEqual(OverseasMap.map(ofSystem: "tokaidoshinkansen", station: "新大阪"), .kansai)
        XCTAssertEqual(OverseasMap.map(ofSystem: "kyushushinkansen", station: "博多"), .fukuoka)
        XCTAssertEqual(OverseasMap.map(ofSystem: "hkmtr", station: "中環"), .hongKong)
        XCTAssertNil(OverseasMap.map(ofSystem: "thsr_sched", station: "新大阪"))
    }

    /// Every station of each pack's own Sanyo Shinkansen section is on
    /// that pack's map, read with both of Japan's maps open.
    func testEachPacksSectionIsItsOwnMaps() throws {
        let both = RealRailways.load(overseas: [.fukuoka, .kansai], pack: HongKongRailwaysTests.pack) { try BundledRealData.file($0, $1) }
        XCTAssertEqual(both.issues, [])
        let railways = try XCTUnwrap(both.railways)
        let kansai = Set(try KansaiRailwaysTests.railways().stations.filter { $0.system.id == "sanyoshinkansen" }.map(\.chinese))
        let fukuoka = Set(try FukuokaRailwaysTests.railways().stations.filter { $0.system.id == "sanyoshinkansen" }.map(\.chinese))
        XCTAssertEqual(kansai, ["新大阪", "新神戶"])
        XCTAssertEqual(fukuoka, Set(SanyoShinkansenTests.stops))
        for station in railways.stations where station.system.id == "sanyoshinkansen" {
            let expected: OverseasMap = kansai.contains(station.chinese) ? .kansai : .fukuoka
            XCTAssertEqual(OverseasMap.map(ofSystem: "sanyoshinkansen", station: station.chinese), expected, station.chinese)
        }

        // The passport groups them so: Shin-Osaka under Kansai's name,
        // Kokura under Fukuoka's.
        let placesURL = BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("RealWorld/taiwan_place_names.json")
        let places = try PlaceNames(data: Data(contentsOf: placesURL))
        let counties = StationStampCounties.counties(of: railways, in: places)
        XCTAssertEqual(counties[RealRailways.stationKey("新神戶")], OverseasMap.kansai.name(in: .traditionalChinese))
        XCTAssertEqual(counties[RealRailways.stationKey("小倉")], OverseasMap.fukuoka.name(in: .traditionalChinese))
    }

    /// Decision 1278: the bounties count a Kansai Sanyo Shinkansen stamp
    /// with Kansai's own region of bounties, and Kokura's with Kyushu's.
    func testTheBountiesCountKansaiStampsWithKansais() {
        let day = Date(timeIntervalSince1970: 1_792_603_800)
        let stamps = [
            StationStamp(key: "新大阪", chinese: "新大阪", english: "Shin-Osaka", system: "sanyoshinkansen", earned: day),
            StationStamp(key: "新神戶", chinese: "新神戶", english: "Shin-Kobe", system: "sanyoshinkansen", earned: day),
        ]
        XCTAssertEqual(ExplorationBountyRegion.inferFromStamps(stamps), .kansai)
        let kokura = [StationStamp(key: "小倉", chinese: "小倉", english: "Kokura", system: "sanyoshinkansen", earned: day)]
        XCTAssertEqual(ExplorationBountyRegion.inferFromStamps(kokura), .kyushu)
    }
}
