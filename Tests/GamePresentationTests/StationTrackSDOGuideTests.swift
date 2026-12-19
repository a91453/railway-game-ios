import Foundation
import GameCore
import XCTest
@testable import GamePresentation

/// Decision 1592: the station track and selective-door guide reads decision
/// 1510's corridor, the Taitung Line's measured profile and decision 1529's
/// door engine, and holds no fact of its own (StationTrackSDOGuide.swift).
@MainActor
final class StationTrackSDOGuideTests: XCTestCase {
    private typealias Guide = StationTrackSDOGuide

    private func card(_ name: String, cars: Int = 12, carLengthMM: Int = 20_000,
                      language: DisplayLanguage = .traditionalChinese, stops: [String]? = nil) throws -> StationTrackSDOCard {
        try XCTUnwrap(Guide.card(forStationName: name, trainCars: cars, carLengthMM: carLengthMM,
                                 language: language, lineStops: stops), name)
    }

    /// Hualien and Yuli are hubs with stabling; Guanshan and Fuli passing
    /// stations of single stretches, their tracks and lengths decision
    /// 1510's.
    func testTheTaitungLineStationsKindsAndTracks() throws {
        let hualien = try card("花蓮")
        XCTAssertEqual(hualien.kind, .hub)
        XCTAssertEqual(hualien.totalTracks, 6)
        XCTAssertEqual(hualien.effectiveLengthM, 340)
        XCTAssertEqual(hualien.kindText, "6 股樞紐站（含留置線）")
        XCTAssertFalse(hualien.hasStudioBuilding)
        XCTAssertEqual(hualien.studioText, "")

        let yuli = try card("玉里")
        XCTAssertEqual(yuli.kind, .hub, "decision 1363's four-track station")
        XCTAssertEqual(yuli.kindText, "4 股樞紐站（含留置線）")
        XCTAssertEqual(yuli.effectiveLengthM, 340)
        XCTAssertTrue(yuli.hasStudioBuilding)

        for (name, length) in [("關山", 300), ("富里", 260)] {
            let station = try card(name)
            XCTAssertEqual(station.kind, .singleTrackPassing, name)
            XCTAssertEqual(station.kindText, "單線區間待避站", name)
            XCTAssertEqual(station.effectiveLengthM, length, name)
            XCTAssertTrue(station.hasStudioBuilding, name)
            XCTAssertEqual(station.trackSummary, "正線 1 股、側線 \(station.sidingTracks) 股，月台股道有效長 \(length) 公尺")
        }
        let node = try XCTUnwrap(EastSouthTopology.registry.node(named: "富里"))
        XCTAssertEqual(try card("富里").mainTracks, node.mainTracks)
        XCTAssertEqual(try card("富里").sidingTracks, node.sidingTracks)
    }

    /// With the line's stops, the measured profile decides double or
    /// single: Ji'an (double by decision 1510's segments) sits on the
    /// single 壽豐–花蓮 stretch, Guangfu at the start of the double
    /// 光復–壽豐 one.
    func testTheMeasuredProfileDecidesWhenTheStopsAreGiven() throws {
        let stops = RealLineTrackProfileTests.taitungStops
        XCTAssertEqual(try card("吉安").kind, .doubleTrack)
        XCTAssertEqual(try card("吉安", stops: stops).kind, .singleTrackPassing)
        XCTAssertEqual(try card("光復").kind, .singleTrackPassing)
        XCTAssertEqual(try card("光復", stops: stops).kind, .doubleTrack)
        XCTAssertEqual(try card("光復", stops: stops).kindText, "雙線區間站")
        XCTAssertEqual(try card("光復", stops: Array(stops.reversed())).kind, .doubleTrack, "either way round")
        XCTAssertEqual(try card("玉里", stops: stops).kind, .hub)
        XCTAssertEqual(try card("關山", stops: stops).kind, .singleTrackPassing)
    }

    /// Every stop on every card is exactly decision 1529's engine at the
    /// station's own length.
    func testEveryStopIsTheDoorEnginesOwnAnswer() throws {
        for node in EastSouthTopology.registry.nodes where !node.isSignalPost {
            let station = try card(node.name)
            let length = node.sidingEffectiveLengthMM / 1_000
            let platform = Guide.platform(forEffectiveLengthM: length)
            XCTAssertEqual(station.commonStops.map(\.cars), [4, 8, 12], node.name)
            for stop in station.commonStops {
                let formation = try XCTUnwrap(TraCarriageDoorPlatformRegistry.formation(stop.formation))
                let engine = TraPlatformFitChecker.check(
                    formation: formation, platform: platform, platformLengthCm: length * 100, policy: .centered)
                XCTAssertEqual(stop.result, engine, "\(node.name) \(stop.cars)")
                XCTAssertEqual(stop.openCars, engine.openCars.count)
                XCTAssertEqual(stop.closedCars, engine.lockedCars)
            }
            XCTAssertEqual(station.requested, station.commonStops.last, node.name)
        }
    }

    /// A short platform (東竹, 220 m) opens ten of an EMU3000's twelve
    /// cars; a standard long one (玉里, 340 m; 富里, 260 m) all of them;
    /// 4 and 8 cars open every door at both.
    func testShortAndLongPlatformsAtFourEightAndTwelveCars() throws {
        let short = try card("東竹")
        XCTAssertEqual(short.effectiveLengthM, 220)
        XCTAssertEqual(short.commonStops.map(\.verdict), [.allDoorsOpen, .allDoorsOpen, .selectiveDoorOperation])
        XCTAssertEqual(short.commonStops.map(\.openCars), [4, 8, 10])
        XCTAssertEqual(short.commonStops[2].closedCars, [1, 12])
        XCTAssertEqual(short.sdoHint, "12 輛編組停靠此站時將開啟靠月台之 10 節車門，第 1、12 車不開門。")
        XCTAssertEqual(
            try card("東竹", language: .english).sdoHint,
            "A 12-car train stopping here opens the doors of the 10 cars at the platform; cars 1, 12 stay shut.")

        for name in ["玉里", "富里", "花蓮", "關山"] {
            let long = try card(name)
            XCTAssertEqual(long.commonStops.map(\.verdict), [.allDoorsOpen, .allDoorsOpen, .allDoorsOpen], name)
            XCTAssertEqual(long.commonStops.map(\.openCars), [4, 8, 12], name)
            XCTAssertEqual(long.sdoHint, "12 輛編組停靠此站時全部車門開啟。", name)
        }
        XCTAssertEqual(try card("東竹", cars: 8).requested?.openCars, 8)
        XCTAssertEqual(try card("東竹", cars: 4).sdoHint, "4 輛編組停靠此站時全部車門開啟。")
        XCTAssertEqual(try card("東竹", cars: 10).requested?.formation, .emu900Commuter)

        // The engine's own standard case C05 (12 cars at a 200 m platform).
        let emu3000 = try XCTUnwrap(TraCarriageDoorPlatformRegistry.formation(.emu3000Express))
        let c05 = TraPlatformFitChecker.check(
            formation: emu3000, platform: Guide.platform(forEffectiveLengthM: 200), platformLengthCm: 20_000, policy: .centered)
        XCTAssertEqual(c05.openCars.count, 10)
    }

    /// The corridor overview lists the passenger stations in order and
    /// counts the selective-door stops.
    func testTheCorridorOverview() {
        let taitung = Guide.corridorOverview(forLine: .taitungLine, language: .traditionalChinese)
        XCTAssertEqual(taitung.cards.map(\.stationName),
                       ["花蓮", "吉安", "壽豐", "鳳林", "光復", "瑞穗", "玉里", "東竹", "富里", "池上", "關山", "鹿野", "臺東"])
        XCTAssertEqual(taitung.selectiveDoorStations, 1)
        XCTAssertEqual(taitung.title, "臺東線各站股道與開門")
        XCTAssertEqual(taitung.summary, "共 13 站；12 輛編組在其中 1 站只開部分車門。")
        XCTAssertEqual(Guide.corridorOverview(forLine: .taitungLine, trainCars: 8, language: .english).selectiveDoorStations, 0)

        let southLink = Guide.corridorOverview(forLine: .southLinkLine, language: .english)
        XCTAssertFalse(southLink.cards.contains { $0.stationName.hasSuffix("號誌") || $0.stationName == "枋野" }, "no signal post")
        XCTAssertEqual(southLink.cards.count, 7)
        XCTAssertEqual(southLink.cards.last?.stationName, "枋寮")
        XCTAssertEqual(southLink.cards.last?.kind, .hub)
        XCTAssertEqual(southLink.title, "South-Link Line: station tracks and doors")
    }

    /// Unknown names and signal posts give no card; a train the engine has
    /// no formation for gives a card with no stop and says so.
    func testUnknownStationsAndTrainsFallBackSafely() throws {
        for language in DisplayLanguage.allCases {
            XCTAssertNil(Guide.card(forStationName: "不存在站", language: language))
            XCTAssertNil(Guide.card(forStationName: "", language: language))
            XCTAssertNil(Guide.card(forStationName: "古莊號誌", language: language))
        }
        let odd = try card("富里", carLengthMM: 21_000)
        XCTAssertNil(odd.requested)
        XCTAssertEqual(odd.commonStops.count, 3)
        XCTAssertEqual(odd.sdoHint, "此編組的車門配置未知，無法判斷停靠此站時如何開門。")
        XCTAssertNil(try card("富里", cars: 7).requested)
        XCTAssertNil(try card("富里", cars: 0).requested)
    }

    /// Every sentence is written in all three languages: Japanese from the
    /// translation table, not the English.
    func testEverySentenceInThreeLanguages() throws {
        let english = try card("東竹", language: .english)
        let chinese = try card("東竹", language: .traditionalChinese)
        let japanese = try card("東竹", language: .japanese)
        let yuliEnglish = try card("玉里", language: .english)
        let yuliJapanese = try card("玉里", language: .japanese)
        let lines: [(StationTrackSDOCard) -> String] = [\.title, \.kindText, \.trackSummary, \.sdoHint]
        for text in lines {
            XCTAssertFalse(text(english).isEmpty)
            XCTAssertFalse(text(chinese).isEmpty)
            XCTAssertFalse(text(japanese).isEmpty)
            XCTAssertNotEqual(text(english), text(chinese))
            XCTAssertNotEqual(text(english), text(japanese))
        }
        XCTAssertNotEqual(yuliEnglish.kindText, yuliJapanese.kindText)
        XCTAssertNotEqual(yuliEnglish.studioText, yuliJapanese.studioText)
        XCTAssertFalse(yuliJapanese.studioText.isEmpty)
        for language in DisplayLanguage.allCases {
            for kind in StationTrackKind.allCases {
                XCTAssertFalse(Guide.kindText(kind, tracks: 4, language: language).isEmpty)
            }
            let odd = try card("富里", carLengthMM: 21_000, language: language)
            XCTAssertFalse(odd.sdoHint.isEmpty)
            let overview = Guide.corridorOverview(forLine: .southLinkLine, language: language)
            XCTAssertFalse(overview.title.isEmpty)
            XCTAssertFalse(overview.summary.isEmpty)
            for stop in try card("花蓮", language: language).commonStops {
                XCTAssertFalse(stop.hint.isEmpty)
            }
        }
        XCTAssertNotEqual(
            Guide.kindText(.singleTrack, tracks: 1, language: .english),
            Guide.kindText(.singleTrack, tracks: 1, language: .japanese))
        XCTAssertNotEqual(
            Guide.corridorOverview(forLine: .taitungLine, language: .english).summary,
            Guide.corridorOverview(forLine: .taitungLine, language: .japanese).summary)
    }
}

/// Decision 1614: the card reaches the station panel through
/// ``GameSession/realStationSDOGuide(of:)``, for a real station of the
/// corridor standing where the real one is, with the longest passenger
/// train stopping there and the Taitung Line's stops as the game sells it.
extension StationTrackSDOGuideTests {
    /// A real-world game anchored at TRA station `name`, with the bundled
    /// data, and the world point of that station.
    private func realSession(at name: String, realCarLengths: Bool = true) throws -> (GameSession, PlanPoint) {
        let tra = try BundledRealData.station(name, in: "tra_sched")
        var world = GameWorld.newGame(anchor: try XCTUnwrap(tra.anchor), balance: Money(100_000_000_000))
        world.setRealCarLengths(realCarLengths)
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try BundledRealData.railways()
        return (session, try BundledRealData.point(tra.coordinate, in: world))
    }

    /// `world` in a session with the bundled data.
    private func session(_ world: GameWorld, language: DisplayLanguage = .traditionalChinese) throws -> GameSession {
        let session = GameSession(world: world, language: language)
        session.railways = try BundledRealData.railways()
        return session
    }

    /// Dongzhu's 220 m platform stops a 12-car train with selective doors
    /// when no train calls there; Yuli is a hub with its own building.
    func testTheSessionGivesTheCardOfARealCorridorStation() throws {
        let (dongzhuGame, dongzhu) = try realSession(at: "東竹")
        var world = dongzhuGame.world
        let id = try world.buildStation(named: "東竹", at: dongzhu).id
        let card = try XCTUnwrap(try session(world).realStationSDOGuide(of: id))
        XCTAssertEqual(card.stationName, "東竹")
        XCTAssertEqual(card.effectiveLengthM, 220)
        XCTAssertEqual(card.requested?.cars, 12)
        XCTAssertEqual(card.requested?.verdict, .selectiveDoorOperation)
        XCTAssertEqual(card.sdoHint, "12 輛編組停靠此站時將開啟靠月台之 10 節車門，第 1、12 車不開門。")
        XCTAssertEqual(card.commonStops.map(\.cars), [4, 8, 12])
        XCTAssertEqual(
            try XCTUnwrap(try session(world, language: .english).realStationSDOGuide(of: id)).sdoHint,
            "A 12-car train stopping here opens the doors of the 10 cars at the platform; cars 1, 12 stay shut.")

        let (yuliGame, yuliPoint) = try realSession(at: "玉里")
        world = yuliGame.world
        let yuli = try world.buildStation(named: "玉里", at: yuliPoint).id
        let yuliCard = try XCTUnwrap(try session(world).realStationSDOGuide(of: yuli))
        XCTAssertEqual(yuliCard.kind, .hub)
        XCTAssertTrue(yuliCard.hasStudioBuilding)
        XCTAssertEqual(yuliCard.studioText, "3D 地圖上有此站的實景專屬站房。")
    }

    /// The Taitung Line's stops as the game sells it are given, so the
    /// measured profile decides: Ji'an a passing station of the single
    /// 壽豐–花蓮 stretch, Guangfu on the double 光復–壽豐 one.
    func testTheSessionReadsTheTaitungLinesMeasuredProfile() throws {
        let stops = try XCTUnwrap(BundledRealData.railways().branchRuns[RealBranchLine.taitungNetwork]?.stops)
        for (name, kind) in [("吉安", StationTrackKind.singleTrackPassing), ("光復", .doubleTrack)] {
            let (game, point) = try realSession(at: name)
            var world = game.world
            let id = try world.buildStation(named: name, at: point).id
            let card = try XCTUnwrap(try session(world).realStationSDOGuide(of: id), name)
            XCTAssertEqual(card.kind, kind, name)
            XCTAssertEqual(card, Guide.card(forStationName: name, language: .traditionalChinese, lineStops: stops), name)
        }
    }

    /// No card for a real station off the corridor, a station far from
    /// the real one of its name, or a station the data does not know.
    func testTheSessionGivesNoCardOffTheCorridor() throws {
        let (taipeiGame, taipei) = try realSession(at: "臺北")
        var world = taipeiGame.world
        let id = try world.buildStation(named: "台北", at: taipei).id
        XCTAssertFalse(try session(world).realStationDetails(of: id).isEmpty, "a real station")
        XCTAssertNil(try session(world).realStationSDOGuide(of: id), "not on the east coast corridor")

        let (dongzhuGame, dongzhu) = try realSession(at: "東竹")
        world = dongzhuGame.world
        // 3 km away: not Dongzhu station.
        let far = try world.buildStation(named: "東竹", at: PlanPoint(x: dongzhu.x + 3_000 * 64, y: dongzhu.y)).id
        let mine = try world.buildStation(named: "我的車站", at: PlanPoint(x: dongzhu.x, y: dongzhu.y + 3_000 * 64)).id
        XCTAssertNil(try session(world).realStationSDOGuide(of: far))
        XCTAssertNil(try session(world).realStationSDOGuide(of: mine))
        XCTAssertNil(GameSession(world: world, language: .english).realStationSDOGuide(of: far), "no real data")
    }

    /// The train asked about is the longest passenger train of the lines
    /// calling there: 8 standard cars open every door at Dongzhu; a
    /// 12-car EMU3000 (20.3 m cars, a car's 20 m to the whole metre)
    /// opens ten.
    func testTheSessionAsksAboutTheLongestTrainCallingThere() throws {
        let (game, dongzhu) = try realSession(at: "東竹", realCarLengths: false)
        var world = game.world
        let id = try world.buildStation(named: "東竹", at: dongzhu).id
        let other = try world.buildStation(named: "我的車站", at: PlanPoint(x: dongzhu.x + 2_000 * 64, y: dongzhu.y)).id
        let line = try world.createLine(named: "東線", stops: [id, other]).id
        let short = try world.purchaseTrain(named: "Short").id
        try world.setTrainCars(short, to: 4)
        try world.assignTrain(short, to: line)
        let long = try world.purchaseTrain(named: "Long").id
        try world.setTrainCars(long, to: 8)
        try world.assignTrain(long, to: line)
        // A train on no line is not asked about.
        let spare = try world.purchaseTrain(named: "Spare").id
        try world.setTrainCars(spare, to: 12)

        let card = try XCTUnwrap(try session(world).realStationSDOGuide(of: id))
        XCTAssertEqual(card.requested?.cars, 8)
        XCTAssertEqual(card.requested?.formation, .emu800Commuter)
        XCTAssertEqual(card.requested?.verdict, .allDoorsOpen)
        XCTAssertEqual(card.sdoHint, "8 輛編組停靠此站時全部車門開啟。")

        world.setRealCarLengths(true)
        let express = try world.purchaseTrain(named: "Express", as: .emu3000).id
        try world.setTrainCars(express, to: 12)
        try world.assignTrain(express, to: line)
        let expressGame = try session(world)
        XCTAssertEqual(expressGame.realStationSDOTrain(at: id).cars, 12)
        XCTAssertEqual(expressGame.realStationSDOTrain(at: id).carLengthMM, 20_000)
        let expressCard = try XCTUnwrap(expressGame.realStationSDOGuide(of: id))
        XCTAssertEqual(expressCard.requested?.formation, .emu3000Express)
        XCTAssertEqual(expressCard.requested?.openCars, 10)
    }
}
