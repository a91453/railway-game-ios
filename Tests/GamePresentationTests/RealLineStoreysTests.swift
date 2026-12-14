import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1297 (STOREY-STATION-NAME): `RealLineLaying.isAnotherRealStation`
/// must not break when a player renames an acquired station (for example
/// Midosuji's Umeda or Hankyu's Osaka-Umeda) in game.
@MainActor
final class RealLineStoreysTests: XCTestCase {
    private static let midosuji = KansaiShinOsakaTests.midosuji
    private static let hankyu = KansaiShinOsakaTests.hankyu
    private static let jr = KansaiShinOsakaTests.jr
    private static let tokaido = KansaiShinOsakaTests.tokaido

    /// Buying the Midosuji Line, renaming its Umeda station to an arbitrary
    /// player name, and then buying Hankyu's Kyoto Main Line must still keep
    /// Hankyu's Osaka-Umeda separate from the renamed Umeda station.
    func testRenamedUmedaStaysSeparateFromHankyuOsakaUmeda() throws {
        let session = try KansaiRailwaysTests.kansai(flat: true, held: false)
        _ = try SharedStationLayoutTests.buy([Self.midosuji], on: session)

        let umeda = try XCTUnwrap(session.world.stations.first { $0.name == "梅田" })
        try session.world.renameStation(umeda.id, to: "北新地轉運站")
        XCTAssertEqual(session.world.station(id: umeda.id)?.name, "北新地轉運站")

        _ = try SharedStationLayoutTests.buy([Self.hankyu], on: session)
        let world = session.world

        let renamedUmeda = try XCTUnwrap(world.station(id: umeda.id))
        let osakaUmeda = try XCTUnwrap(world.stations.first { $0.name == "大阪梅田" })
        XCTAssertNotEqual(renamedUmeda.id, osakaUmeda.id, "Hankyu Osaka-Umeda must not merge into renamed Umeda")

        let midosujiBought = try XCTUnwrap(world.acquisition(of: Self.midosuji))
        let hankyuBought = try XCTUnwrap(world.acquisition(of: Self.hankyu))
        let midosujiLine = try XCTUnwrap(world.line(id: try XCTUnwrap(midosujiBought.line)))
        let hankyuLine = try XCTUnwrap(world.line(id: try XCTUnwrap(hankyuBought.line)))
        XCTAssertTrue(midosujiLine.stops.contains(renamedUmeda.id))
        XCTAssertFalse(hankyuLine.stops.contains(renamedUmeda.id))
        XCTAssertTrue(hankyuLine.stops.contains(osakaUmeda.id))

        let midosujiEdges = Set(try XCTUnwrap(midosujiBought.track))
        let hankyuEdges = Set(try XCTUnwrap(hankyuBought.track))
        let umedaPlatforms = world.network.platforms(of: renamedUmeda.id)
        let osakaUmedaPlatforms = world.network.platforms(of: osakaUmeda.id)
        XCTAssertFalse(umedaPlatforms.isEmpty)
        XCTAssertFalse(osakaUmedaPlatforms.isEmpty)
        XCTAssertTrue(umedaPlatforms.allSatisfy { midosujiEdges.contains($0.edge) && !hankyuEdges.contains($0.edge) },
                      "Renamed Umeda must hold only Midosuji platforms")
        XCTAssertTrue(osakaUmedaPlatforms.allSatisfy { hankyuEdges.contains($0.edge) && !midosujiEdges.contains($0.edge) },
                      "Hankyu Osaka-Umeda must hold only Hankyu platforms")
    }

    /// Even if the player renames Midosuji's Umeda to literally "大阪梅田",
    /// `isAnotherRealStation` still identifies it as Midosuji's Umeda via
    /// `world.acquisitions` rather than trusting the editable `station.name`.
    func testAcquiredIdentitySurvivesAdversarialRenameToOtherStationName() throws {
        let session = try KansaiRailwaysTests.kansai(flat: true, held: false)
        let hankyuLine = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.hankyu })
        let midosujiLine = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.midosuji })
        _ = try SharedStationLayoutTests.buy([Self.midosuji], on: session)

        let umeda = try XCTUnwrap(session.world.stations.first { $0.name == "梅田" })
        try session.world.renameStation(umeda.id, to: "大阪梅田")
        let renamedUmeda = try XCTUnwrap(session.world.station(id: umeda.id))

        let railways = try XCTUnwrap(session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let osakaUmedaPoint = try XCTUnwrap(RealLineLaying.realPoint(of: "大阪梅田", system: "hankyu", railways: railways, frame: frame))
        let umedaPoint = try XCTUnwrap(RealLineLaying.realPoint(of: "梅田", system: "osakametro", railways: railways, frame: frame))

        let laying = session.realLineLaying
        XCTAssertTrue(
            laying.isAnotherRealStation(renamedUmeda, than: "大阪梅田", of: hankyuLine, at: osakaUmedaPoint, railways: railways, frame: frame),
            "Acquired Midosuji Umeda renamed to '大阪梅田' must still report as another real station from Hankyu Osaka-Umeda"
        )
        XCTAssertFalse(
            laying.isAnotherRealStation(renamedUmeda, than: "梅田", of: midosujiLine, at: umedaPoint, railways: railways, frame: frame),
            "Acquired Midosuji Umeda renamed to '大阪梅田' must still match Midosuji Umeda"
        )
    }

    /// Direct `isAnotherRealStation` check covering:
    /// - coordinate fallback when no acquisition exists for a renamed station at Umeda / Osaka-Umeda;
    /// - same real station (Shin-Osaka renamed) still returning `false` so storeys stay joined;
    /// - a player-built station outside `stationReach` of declared sites still returning `false`.
    func testIsAnotherRealStationHandlesRenamedStationsWithoutAcquisitionAndKeepsSameStationJoined() throws {
        let session = try KansaiRailwaysTests.kansai(flat: true, held: true)
        let railways = try XCTUnwrap(session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let hankyuLine = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.hankyu })
        let midosujiLine = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.midosuji })
        let tokaidoLine = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.tokaido })

        let umedaPoint = try XCTUnwrap(RealLineLaying.realPoint(of: "梅田", system: "osakametro", railways: railways, frame: frame))
        let osakaUmedaPoint = try XCTUnwrap(RealLineLaying.realPoint(of: "大阪梅田", system: "hankyu", railways: railways, frame: frame))
        let shinOsakaPoint = try XCTUnwrap(RealLineLaying.realPoint(of: "新大阪", system: "jrwest", railways: railways, frame: frame))

        // Un-acquired station standing at Umeda's coordinate with a renamed title.
        let customAtUmeda = try session.world.buildStation(named: "My Custom Hub", at: umedaPoint.plan)
        // Un-acquired station standing at Osaka-Umeda's coordinate with a renamed title.
        let customAtOsakaUmeda = try session.world.buildStation(named: "My Hankyu Terminal", at: osakaUmedaPoint.plan)
        // Un-acquired station standing at Shin-Osaka's coordinate with a renamed title.
        let customAtShinOsaka = try session.world.buildStation(named: "My Shin-Osaka", at: shinOsakaPoint.plan)
        // Player station midway between Umeda and Osaka-Umeda (~153.5 m from each, > stationReach = 150 m).
        let midway = (umedaPoint + osakaUmedaPoint) * 0.5
        let playerMidway = try session.world.buildStation(named: "Player Midway", at: midway.plan)

        let laying = session.realLineLaying
        XCTAssertTrue(
            laying.isAnotherRealStation(customAtUmeda, than: "大阪梅田", of: hankyuLine, at: osakaUmedaPoint, railways: railways, frame: frame),
            "Renamed station at Umeda's coordinate must be recognized as another real station from Osaka-Umeda"
        )
        XCTAssertFalse(
            laying.isAnotherRealStation(customAtUmeda, than: "梅田", of: midosujiLine, at: umedaPoint, railways: railways, frame: frame),
            "Renamed station at Umeda's coordinate is the same real station as Midosuji Umeda"
        )
        XCTAssertTrue(
            laying.isAnotherRealStation(customAtOsakaUmeda, than: "梅田", of: midosujiLine, at: umedaPoint, railways: railways, frame: frame),
            "Renamed station at Osaka-Umeda's coordinate must be recognized as another real station from Umeda"
        )
        XCTAssertFalse(
            laying.isAnotherRealStation(customAtOsakaUmeda, than: "大阪梅田", of: hankyuLine, at: osakaUmedaPoint, railways: railways, frame: frame),
            "Renamed station at Osaka-Umeda's coordinate is the same real station as Hankyu Osaka-Umeda"
        )
        XCTAssertFalse(
            laying.isAnotherRealStation(customAtShinOsaka, than: "新大阪", of: tokaidoLine, at: shinOsakaPoint, railways: railways, frame: frame),
            "Renamed station at Shin-Osaka must still count as the same real station for storey sharing"
        )
        XCTAssertFalse(
            laying.isAnotherRealStation(playerMidway, than: "大阪梅田", of: hankyuLine, at: osakaUmedaPoint, railways: railways, frame: frame),
            "Player-built station outside stationReach of declared real sites may still join"
        )
    }

    /// Decision 1399 (review L51 P3-8): `RealRailways.station(id:)` finds
    /// exactly what the linear search found, for every station.
    func testStationByIDMatchesTheLinearSearch() throws {
        let session = try KansaiRailwaysTests.kansai(flat: true, held: true)
        let railways = try XCTUnwrap(session.railways)
        XCTAssertFalse(railways.stations.isEmpty)
        for station in railways.stations {
            XCTAssertEqual(railways.station(id: station.id), railways.stations.first { $0.id == station.id })
        }
        XCTAssertNil(railways.station(id: "osakametro|no such station"))
    }

    /// Decision 1399: one `DeclaredStations` built for a purchase answers
    /// as each call building its own did, stations acquired or not.
    func testPrebuiltDeclaredStationsGiveTheSameAnswers() throws {
        // The Midosuji Line bought (its stations known by the purchase),
        // and, on a map with nothing bought, stations of the player's at
        // Umeda, Osaka-umeda, Shin-Osaka and between the first two.
        let bought = try KansaiRailwaysTests.kansai(flat: true, held: false)
        let lines = try [Self.midosuji, Self.hankyu, Self.tokaido].map { id in
            try XCTUnwrap(bought.buyableRealLines.first { $0.id == id })
        }
        _ = try SharedStationLayoutTests.buy([Self.midosuji], on: bought)
        let built = try KansaiRailwaysTests.kansai(flat: true, held: true)
        let names = ["梅田", "大阪梅田", "新大阪"], systems = ["osakametro", "hankyu", "jrwest"]

        var separate = 0
        for (round, session) in [bought, built].enumerated() {
            let railways = try XCTUnwrap(session.railways)
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
            let points = try names.indices.map { index in
                try XCTUnwrap(RealLineLaying.realPoint(of: names[index], system: systems[index], railways: railways, frame: frame))
            }
            if round == 1 {
                _ = try session.world.buildStation(named: "My Custom Hub", at: points[0].plan)
                _ = try session.world.buildStation(named: "My Hankyu Terminal", at: points[1].plan)
                _ = try session.world.buildStation(named: "My Shin-Osaka", at: points[2].plan)
                _ = try session.world.buildStation(named: "Player Midway", at: ((points[0] + points[1]) * 0.5).plan)
            }
            let laying = session.realLineLaying
            let declared = RealLineLaying.DeclaredStations(railways: railways, frame: frame, language: laying.language)
            XCTAssertFalse(declared.entries.isEmpty)
            for index in names.indices {
                for station in session.world.stations {
                    let alone = laying.isAnotherRealStation(station, than: names[index], of: lines[index], at: points[index],
                                                            railways: railways, frame: frame)
                    let shared = laying.isAnotherRealStation(station, than: names[index], of: lines[index], at: points[index],
                                                             railways: railways, frame: frame, declaredStations: declared)
                    XCTAssertEqual(shared, alone, "\(station.name) against \(names[index])")
                    if alone { separate += 1 }
                }
            }
        }
        XCTAssertGreaterThan(separate, 0, "some answer is that the stations are separate")
    }
}
