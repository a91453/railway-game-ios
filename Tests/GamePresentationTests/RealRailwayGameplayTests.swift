import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// The app's copy of the real railway data, read the way the app reads it
/// (``RealRailways/load(file:)``), from the repository.
enum BundledRealData {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Resources/RealRailways")

    static func file(_ name: String, _ ext: String) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent("\(name).\(ext)"))
    }

    static let loaded: RealRailways.Loaded = RealRailways.load(pack: HongKongRailwaysTests.pack) { name, ext in try file(name, ext) }

    static func railways() throws -> RealRailways {
        try XCTUnwrap(loaded.railways)
    }

    /// The world point of real coordinate `coordinate` in `world`.
    static func point(_ coordinate: RealRailways.Coordinate, in world: GameWorld) throws -> PlanPoint {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let position = frame.worldPosition(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return PlanPoint(x: Int64(position.x.rounded()), y: Int64(position.y.rounded()))
    }

    /// The first station of `system` named `name`.
    static func station(_ name: String, in system: String) throws -> RealRailways.Station {
        try XCTUnwrap(railways().stations.first { $0.system.id == system && $0.chinese == name })
    }
}

@MainActor
final class RealRailwayGameplayTests: XCTestCase {
    func testTheBundledDataLoadsWithoutIssues() throws {
        let loaded = BundledRealData.loaded
        XCTAssertEqual(loaded.issues, [])
        let railways = try BundledRealData.railways()
        XCTAssertNotNil(railways.stationData?.overtakeTracks)
        XCTAssertNotNil(railways.transfers)
        XCTAssertEqual(railways.operations?.systems.count, 28, "TRA, THSR, AFR, the seven metro and light rail systems, Hong Kong's MTR (decision 712), Rovaniemi's VR (decision 818), Fukuoka's subway (decision 854), the Kyushu Shinkansen (decision 975), JR Kyushu's Relay Kamome (decision 1028), the Sanyo Shinkansen (decision 1029) the Kumamoto City Tram (decision 1041), the Nagasaki Electric Tramway (decision 1102), the Kagoshima City Tram (decision 1119), the Kitakyushu Monorail (decision 1272), and Kansai's JR West, Hankyu, Osaka Metro, Tokaido Shinkansen (decision 1278), Hanshin and Kintetsu (decision 1333), Keihan and Nankai (decision 1349)")
        XCTAssertEqual(railways.operations?.timetableIssues, [])
    }

    /// The overtaking tracks are optional: a copy that does not decode is
    /// listed as an issue and left out, and the rest of the TRA and Taipei
    /// Metro station data still loads.
    func testABrokenOvertakeFileKeepsTheStationData() throws {
        let loaded = RealRailways.load(pack: HongKongRailwaysTests.pack) { name, ext in
            name == "tra_overtake_tracks" ? Data("not json".utf8) : try BundledRealData.file(name, ext)
        }
        XCTAssertEqual(loaded.issues.map(\.file), ["tra_overtake_tracks.json"])
        let data = try XCTUnwrap(loaded.railways?.stationData)
        XCTAssertNil(data.overtakeTracks)
        XCTAssertNotNil(data.stationClass(forStation: "臺北"))
    }

    /// A real-world game at Taipei Main Station, with the bundled data.
    private func taipeiSession(language: DisplayLanguage = .traditionalChinese) throws -> (GameSession, PlanPoint) {
        let tra = try BundledRealData.station("臺北", in: "tra_sched")
        let anchor = try XCTUnwrap(tra.anchor)
        let world = GameWorld.newGame(anchor: anchor)
        let session = GameSession(world: world, language: language)
        session.railways = try BundledRealData.railways()
        return (session, try BundledRealData.point(tra.coordinate, in: world))
    }

    func testTheStationInspectorShowsTheRealStation() throws {
        let (session, taipei) = try taipeiSession()
        var world = session.world
        let id = try world.buildStation(named: "台北", at: taipei).id
        let other = try world.buildStation(named: "我的車站", at: PlanPoint(x: taipei.x + 64_000, y: taipei.y)).id
        let real = try XCTUnwrap(session.railways)
        let english = GameSession(world: world, language: .english)
        english.railways = real
        let chinese = GameSession(world: world, language: .traditionalChinese)
        chinese.railways = real

        let details = english.realStationDetails(of: id)
        XCTAssertTrue(details.contains("TRA 1000 · Special Class"), "\(details)")
        XCTAssertTrue(details.contains { $0.hasPrefix("Address: ") && $0.contains("北平西路") }, "\(details)")
        XCTAssertTrue(details.contains("Taipei Metro BL12 / R10"), "\(details)")
        XCTAssertTrue(details.contains { $0.hasPrefix("Codes: ") && $0.contains("THSR 1000") && $0.contains("TYMC A1") && !$0.contains("TRA 1000") }, "\(details)")
        // Transfer partners: the other railways' routes, not its own.
        let transfers = try XCTUnwrap(details.first { $0.hasPrefix("Transfers: ") })
        XCTAssertTrue(transfers.contains("高鐵"), transfers)
        XCTAssertTrue(chinese.realStationDetails(of: id).contains("台鐵 1000 · 特等站"))
        XCTAssertEqual(english.realStationDetails(of: other), [], "Not a real station")
    }

    func testTheSameNameFarAwayIsNotTheRealStation() throws {
        let (session, taipei) = try taipeiSession()
        var world = session.world
        // 3 km away: not Taipei Main Station.
        let id = try world.buildStation(named: "台北", at: PlanPoint(x: taipei.x + 3_000 * 64, y: taipei.y)).id
        let far = GameSession(world: world, language: .english)
        far.railways = session.railways
        XCTAssertEqual(far.realStationDetails(of: id), [])
    }

    /// Two stations the data tells apart by a suffix (中壢 "Zhongli_Taoyuan",
    /// 中里 "Zhongli_Yilan") are named for players as a place, the suffix in
    /// brackets; no English station name shows an underscore.
    func testNoStationNameShowsTheDatasSuffix() throws {
        let railways = try BundledRealData.railways()
        let names = railways.stations.map { $0.name(in: .english) }
        XCTAssertEqual(names.filter { $0.contains("_") }, [])
        XCTAssertTrue(names.contains("Zhongli (Yilan)"))
        XCTAssertTrue(names.contains("Zhongli (Taoyuan)"))
    }

    func testPlatformLengthDefaultsFromTheTRAStationGrade() throws {
        let session = GameSession(world: .newGame(), language: .english)
        session.railways = try BundledRealData.railways()
        // estLenByTier [378, 330, 307, 270, 188] m in the 20 m cars a new
        // game builds platforms in (real car lengths), at most 16.
        XCTAssertEqual(session.realPlatformCars(forStationNamed: "台北", at: nil), 16, "特等 378 m")
        XCTAssertEqual(session.realPlatformCars(forStationNamed: "猴硐", at: nil), 13, "三等 270 m: 13 cars")
        XCTAssertEqual(session.realPlatformCars(forStationNamed: "三坑", at: nil), 9, "簡易 188 m: 9 cars")
        XCTAssertNil(session.realPlatformCars(forStationNamed: "Station 1", at: nil))
    }

    /// With real car lengths (a new game's default, decision 227) the
    /// platform tool builds in 20 m cars, so the suggested length counts in
    /// those cars too: a platform comes out no longer than the real one.
    func testARealPlatformIsNoLongerThanTheRealOneWithRealCarLengths() throws {
        var world = GameWorld.newGame()
        world.setRealCarLengths(true)
        let session = GameSession(world: world, language: .english)
        session.railways = try BundledRealData.railways()
        for (name, metres) in [("台北", Int64(378)), ("猴硐", 270), ("三坑", 188)] {
            let cars = try XCTUnwrap(session.realPlatformCars(forStationNamed: name, at: nil))
            XCTAssertLessThanOrEqual(
                Int64(cars) * session.world.platformCarLength, metres * WorldCoordinate.unitsPerMetre, name)
        }
        XCTAssertEqual(session.realPlatformCars(forStationNamed: "三坑", at: nil), 9, "簡易 188 m: 9 cars of 20 m")
    }

    /// A real station's length is suggested only for that station: the
    /// next one with no real default is back at the usual 4 cars, unless
    /// the player chose a length.
    func testARealPlatformLengthIsNotKeptForTheNextStation() throws {
        var world = GameWorld.newGame()
        let real = try world.buildStation(named: "三坑", at: PlanPoint(x: 8_192, y: 8_192)).id
        let other = try world.buildStation(named: "Elsewhere", at: PlanPoint(x: 16_384, y: 8_192)).id
        let session = GameSession(world: world, language: .english)
        session.railways = try BundledRealData.railways()
        session.platformStationID = real
        session.suggestPlatformCars()
        XCTAssertEqual(session.platformCars, 9)
        session.platformStationID = other
        session.suggestPlatformCars()
        XCTAssertEqual(session.platformCars, 4)
        session.platformCars = 6
        session.platformStationID = real
        session.suggestPlatformCars()
        XCTAssertEqual(session.platformCars, 6, "the player's length stays")
    }

    func testANewLineOnARealLineStartsWithItsHeadways() throws {
        var world = GameWorld.newGame()
        let tamsui = try world.buildStation(named: "淡水", at: PlanPoint(x: 64_000, y: 64_000)).id
        let hongshulin = try world.buildStation(named: "紅樹林", at: PlanPoint(x: 128_000, y: 64_000)).id
        let elsewhere = try world.buildStation(named: "Nowhere", at: PlanPoint(x: 192_000, y: 64_000)).id
        let session = GameSession(world: world, language: .english)
        session.railways = try BundledRealData.railways()

        let match = try XCTUnwrap(session.realLine(calling: [tamsui, hongshulin]))
        XCTAssertEqual(match.system, "trtc")
        XCTAssertEqual(match.line.id, "R")
        // The red line: 360 s at the peak, 540 s off it.
        XCTAssertEqual(session.realTargetHeadways(of: match.line, inSystem: match.system), TargetHeadways(peak: 6, offPeak: 9))
        XCTAssertNil(session.realLine(calling: [tamsui, elsewhere]), "Two real stops at least")
        XCTAssertNil(session.realLine(calling: [tamsui, elsewhere, tamsui]), "Two real stations, not one called at twice")

        session.selectStation(tamsui)
        session.addSelectedStationToLineDraft()
        session.selectStation(hongshulin)
        session.addSelectedStationToLineDraft()
        session.createLineFromDraft()
        let line = try XCTUnwrap(session.world.lines.last)
        XCTAssertEqual(line.targetHeadways, TargetHeadways(peak: 6, offPeak: 9))
        XCTAssertEqual(session.message?.kind, .success)
        XCTAssertTrue(session.message?.text.contains("Target headways from") == true, "\(String(describing: session.message))")
    }

    func testANewLineOffTheRealLinesHasNoTargets() throws {
        var world = GameWorld.newGame()
        let a = try world.buildStation(named: "Alpha", at: PlanPoint(x: 64_000, y: 64_000)).id
        let b = try world.buildStation(named: "Beta", at: PlanPoint(x: 128_000, y: 64_000)).id
        let session = GameSession(world: world, language: .english)
        session.railways = try BundledRealData.railways()
        session.selectStation(a)
        session.addSelectedStationToLineDraft()
        session.selectStation(b)
        session.addSelectedStationToLineDraft()
        session.createLineFromDraft()
        XCTAssertEqual(session.world.lines.last?.targetHeadways, TargetHeadways.none)
    }

    /// A line on a real line runs its trains by target headway, so
    /// assigning one leaves its counts at none: the tutorial's "start
    /// service" step still counts it as running the train.
    func testTheTutorialCountsALineRunningByTargetHeadway() throws {
        var world = GameWorld.newGame()
        let tamsui = try world.buildStation(named: "淡水", at: PlanPoint(x: 64_000, y: 64_000)).id
        let hongshulin = try world.buildStation(named: "紅樹林", at: PlanPoint(x: 128_000, y: 64_000)).id
        let session = GameSession(world: world, language: .english)
        session.railways = try BundledRealData.railways()
        session.selectStation(tamsui)
        session.addSelectedStationToLineDraft()
        session.selectStation(hongshulin)
        session.addSelectedStationToLineDraft()
        session.createLineFromDraft()
        XCTAssertEqual(session.selectedLine?.targetHeadways, TargetHeadways(peak: 6, offPeak: 9))
        session.purchaseTrain()
        let step = try XCTUnwrap(Tutorial.standardSteps.first { $0.goal == .startService })
        session.tutorial = Tutorial(steps: [step], over: session.world)
        XCTAssertFalse(session.isTutorialStepDone)
        session.assignSelectedTrainToSelectedLine()
        XCTAssertEqual(session.selectedLine?.trainsInService, TrainsInService.none, "the targets set the count")
        XCTAssertTrue(session.isTutorialStepDone)
    }

    func testTheHighSpeedRailTakesItsHeadwaysFromItsTrains() throws {
        let operations = try XCTUnwrap(BundledRealData.railways().operations)
        let thsr = try XCTUnwrap(operations.line(id: "THSR", inSystem: "thsr"))
        XCTAssertEqual(thsr.stations.count, 12)
        XCTAssertNil(thsr.peakHeadwaySec, "thsr_track.json has none")
        let peak = try XCTUnwrap(operations.headway(forLine: "THSR", inSystem: "thsr", peak: true))
        let offPeak = try XCTUnwrap(operations.headway(forLine: "THSR", inSystem: "thsr", peak: false))
        XCTAssertTrue((600 ... 3_600).contains(peak), "\(peak)")
        XCTAssertTrue((600 ... 3_600).contains(offPeak), "\(offPeak)")
    }

    func testTrackSectionsAreShownAsInformation() throws {
        var world = GameWorld.newGame()
        let taipei = try world.buildStation(named: "台北", at: PlanPoint(x: 64_000, y: 64_000)).id
        let wanhua = try world.buildStation(named: "萬華", at: PlanPoint(x: 128_000, y: 64_000)).id
        let sandiaoling = try world.buildStation(named: "三貂嶺", at: PlanPoint(x: 192_000, y: 64_000)).id
        let houtong = try world.buildStation(named: "猴硐", at: PlanPoint(x: 256_000, y: 64_000)).id
        let session = GameSession(world: world, language: .english)
        session.railways = try BundledRealData.railways()
        XCTAssertEqual(session.realTrackSectionText(between: taipei, and: wanhua), "Real: double track (臺北–萬華)")
        XCTAssertNotNil(session.realTrackSectionText(between: sandiaoling, and: houtong))
        XCTAssertNil(session.realTrackSectionText(between: taipei, and: houtong), "No such section")
    }
}
