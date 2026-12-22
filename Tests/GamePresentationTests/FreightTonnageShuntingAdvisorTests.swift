@testable import GameCore
@testable import GamePresentation
import XCTest

final class FreightTonnageShuntingAdvisorTests: XCTestCase {
    private typealias Advisor = FreightTonnageShuntingAdvisor

    private func service(freight: Bool = true) throws -> (GameWorld, TrainID) {
        var world = try makeWorld(balance: 1_000_000)
        let track = TestLine(tiles: 7)
        try track.build(in: &world)
        let a = try track.buildStation(named: "A", beside: 1, at: 0, in: &world)
        let b = try track.buildStation(named: "B", beside: 5, at: 0, in: &world)
        world.enableFreight()
        let line = try world.createLine(named: "A–B", stops: [a, b]).id
        try world.setLineFreight(line, to: freight)
        let train = try world.purchaseTrain(named: "T").id
        try world.setTrainCars(train, to: 4)
        try world.assignTrain(train, to: line)
        return (world, train)
    }

    private func advice(_ world: GameWorld, _ train: TrainID) throws -> Advisor {
        let selection = try XCTUnwrap(Advisor.Selection(world: world, train: train))
        return try XCTUnwrap(Advisor(world: world, selection: selection))
    }

    func testPassengerAndUnassignedEmptyTrainHaveNoCard() throws {
        var (world, train) = try service(freight: false)
        XCTAssertNil(Advisor.Selection(world: world, train: train))
        try world.unassignTrain(train)
        XCTAssertNil(Advisor.Selection(world: world, train: train))
    }

    func testEmptyAndPartLoadedFreightUseCurrentCarsAndCargoWithoutChangingWorld() throws {
        var (world, train) = try service()
        let empty = try advice(world, train)
        XCTAssertEqual(empty.result.trailingTons, 88)
        XCTAssertEqual(empty.result.equivalentGradePermille, 1, "Level track, minimum curve allowance")
        let origin = try XCTUnwrap(world.stations.first).id
        world.freight?.loads = [TrainCargo(train: train, groups: [CargoGroup(origin: origin, tons: 81)])]
        let before = world
        let loaded = try advice(world, train)
        XCTAssertEqual(loaded.result.trailingTons, 172, "Four 22 t wagons with 21 t each after rounding up")
        XCTAssertEqual(loaded.totalTons, 268)
        XCTAssertEqual(loaded.result.consistLengthM, 68)
        XCTAssertEqual(loaded.result.verdict, .singleLocoWithinRating)
        XCTAssertEqual(world, before)

        try world.unassignTrain(train)
        let detached = try advice(world, train)
        XCTAssertEqual(detached.totalTons, loaded.totalTons)
        XCTAssertEqual(detached.result.equivalentGradePermille, 12, "No journey, use the regional profile")
    }

    func testMapAnchorsChooseRegionalStockAndSidings() throws {
        var (world, train) = try service()
        let maps: [(Int64, Int64, RailDiscoveryRegion, String, String)] = [
            (250_478_000, 1_215_170_000, .taiwan, "traR200", "twHepingCementSilo"),
            (222_820_000, 1_141_585_000, .hongKong, "hkSandboxDiesel", "hkHungHomFreightYard"),
            (347_034_000, 1_354_976_000, .kansai, "jrfEF210", "jpNagoyaFreightTerminal"),
            (335_897_000, 1_304_207_000, .kyushu, "jrfEF210", "jpHiroshimaFreightTerminal"),
            (664_979_000, 257_058_000, .rovaniemi, "vrSr3", "fiRovaniemiTimberYard")
        ]
        for (latitude, longitude, region, lead, siding) in maps {
            world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitude: latitude, longitude: longitude)))
            let estimate = try advice(world, train)
            XCTAssertEqual(estimate.region, region)
            XCTAssertEqual(estimate.result.leadLocomotiveId, lead)
            XCTAssertEqual(estimate.result.sidingId, siding)
        }
    }

    func testFullTrainOnSteepRouteNeedsHelperOrIsRejectedWithoutOne() throws {
        var world = try makeWorld(width: 53_248, height: 8_192, balance: 1_000_000)
        // A climb of 192 / 8192, rounded up to 24‰. Both berths are level.
        let heights: [Int64] = [0, 0, 192, 0, 0]
        var nodes: [TrackNodeID] = []
        for (index, height) in heights.enumerated() {
            let point = WorldCoordinate(x: 1_024 + Int64(index) * 8_192, y: 4_096, z: height)
            nodes.append(try world.buildTrackNode(at: point))
        }
        let first = try world.buildTrackEdge(from: nodes[0], to: nodes[1])
        try world.buildTrackEdge(from: nodes[1], to: nodes[2], structure: .bridge)
        try world.buildTrackEdge(from: nodes[2], to: nodes[3], structure: .bridge)
        let last = try world.buildTrackEdge(from: nodes[3], to: nodes[4])
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 5_120, y: 4_608)).id
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 29_696, y: 4_608)).id
        try world.addTrackPlatform(a, on: first, from: 2_048, to: 6_144)
        try world.addTrackPlatform(b, on: last, from: 2_048, to: 6_144)
        let line = try world.createLine(named: "Hill", stops: [a, b]).id
        world.enableFreight()
        try world.setLineFreight(line, to: true)
        let train = try world.purchaseTrain(named: "T").id
        try world.setTrainCars(train, to: 16)
        try world.assignTrain(train, to: line)
        world.freight?.loads = [TrainCargo(train: train, groups: [CargoGroup(origin: a, tons: 640)])]
        let estimate = try advice(world, train)
        XCTAssertEqual(estimate.result.equivalentGradePermille, 25)
        XCTAssertEqual(estimate.result.verdict, .requireBankingHelper)
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitude: 347_034_000, longitude: 1_354_976_000)))
        let rejected = try advice(world, train)
        XCTAssertEqual(rejected.result.verdict, .overRatingRejected)
        XCTAssertEqual(rejected.result.shunting, .notReached)
    }

    func testSharpBendReducesRatingOnLevelTrack() throws {
        var world = try makeWorld(width: 8_192, height: 8_192, balance: 1_000_000)
        let left = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 4_096))
        let right = try world.buildTrackNode(at: WorldCoordinate(x: 6_144, y: 4_096))
        let curve = try world.buildTrackEdge(from: left, to: right, curve: .cubic(.init(x: 2_048, y: 1_024), .init(x: 6_144, y: 1_024)))
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 1_536, y: 3_072)).id
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 4_096, y: 1_024)).id
        try world.addTrackPlatform(a, on: curve, from: 512, to: 1_024)
        try world.addTrackPlatform(b, on: curve, from: 3_072, to: 3_584)
        let line = try world.createLine(named: "Bend", stops: [a, b]).id
        let route = try XCTUnwrap(world.lineJourney(line))
        let track = try XCTUnwrap(Advisor.Track(journey: route, world: world))
        XCTAssertEqual(track.gradePermille, 0)
        XCTAssertLessThan(track.radiusM, 100)
        let estimate = try XCTUnwrap(Advisor(region: .taiwan, cars: 4, cargoTons: 0, track: track))
        XCTAssertGreaterThan(estimate.result.equivalentGradePermille, 8)
    }

    func testReferenceRakesAndRefusalBeforeShunting() throws {
        // Decision 1562 ft-01 to ft-03 exceed the playable 16-car limit.
        let single = try XCTUnwrap(Advisor(region: .taiwan, cars: 30, cargoTons: 1_200))
        XCTAssertEqual(single.result.verdict, .singleLocoWithinRating)
        XCTAssertEqual(single.result.ratedSingleTons, 1_949)
        XCTAssertEqual(single.totalTons, 1_956, "The locomotive counts in train weight but not in the rating")
        let helper = try XCTUnwrap(Advisor(region: .taiwan, type: .e500ChuKuang, cars: 40, cargoTons: 1_600))
        XCTAssertEqual(helper.result.verdict, .requireBankingHelper)
        XCTAssertEqual(helper.result.consistLengthM, 499)
        let split = try XCTUnwrap(Advisor(region: .taiwan, type: .e500ChuKuang, cars: 70, cargoTons: 2_800))
        XCTAssertEqual(split.result.verdict, .splitConsistRequired)
        XCTAssertEqual(split.result.parts, 2)
        XCTAssertEqual(split.result.consistLengthM, 439)
        XCTAssertEqual(split.result.shunting, .clear)
        let mountain = try XCTUnwrap(Advisor(region: .taiwan, type: .alishan, cars: 16, cargoTons: 128))
        XCTAssertEqual(mountain.result.verdict, .splitConsistRequired)
        XCTAssertEqual(mountain.result.parts, 2)
        XCTAssertEqual(mountain.result.consistLengthM, 82)
        let rejected = try XCTUnwrap(Advisor(region: .kansai, cars: 40, cargoTons: 840))
        XCTAssertEqual(rejected.result.verdict, .overRatingRejected)
        XCTAssertEqual(rejected.result.shunting, .notReached)
        XCTAssertNil(rejected.sidingDetails(in: .english))
    }

    func testGameLoadsAreNotClippedToTheModelWagonCapacity() throws {
        let full = try XCTUnwrap(Advisor(region: .kansai, cars: 16, cargoTons: 640))
        XCTAssertEqual(full.result.trailingTons, 944)
        let narrow = try XCTUnwrap(Advisor(region: .taiwan, type: .alishan, cars: 1, cargoTons: 40))
        XCTAssertEqual(narrow.result.verdict, .axleLoadExceeded)
        XCTAssertEqual(narrow.result.shunting, .notReached)
    }

    func testSidingAndCrossingCanRestrictAnOtherwiseHaulableTrain() throws {
        let long = try XCTUnwrap(Advisor(region: .kansai, cars: 27, cargoTons: 567))
        XCTAssertEqual(long.result.verdict, .singleLocoWithinRating)
        XCTAssertEqual(long.result.shunting, .consistTooLongForSiding)
        let timber = try XCTUnwrap(Advisor(region: .rovaniemi, cars: 25, cargoTons: 1_000))
        XCTAssertEqual(timber.result.shunting, .crossingCutRequired)
        XCTAssertEqual(timber.result.crossingOccupancySeconds, 127)
        XCTAssertEqual(timber.result.crossingCuts, 2)
        XCTAssertTrue(timber.sidingWarning)
    }

    func testPlayerTextInAllThreeLanguages() throws {
        let card = try XCTUnwrap(Advisor(region: .hongKong, cars: 16, cargoTons: 640))
        XCTAssertEqual(card.traction(in: .english), "One locomotive is enough")
        XCTAssertEqual(card.traction(in: .traditionalChinese), "單機可牽引")
        XCTAssertEqual(card.traction(in: .japanese), "機関車1両でけん引可能")
        XCTAssertEqual(card.shunting(in: .japanese), "専用線に進入可能")
        XCTAssertEqual(card.tonnage(in: .japanese), "貨車総重量 1,040 t · 単機のけん引定数 2,007 t")
        XCTAssertTrue(card.summary(in: .traditionalChinese).contains("列車估算總重 1,140 噸"))
        for language in DisplayLanguage.allCases {
            let details = try XCTUnwrap(card.sidingDetails(in: language))
            for value in ["16,667 / 20,000", "258", "450", "20", "15 / 25", "10 / 15", "64 / 120"] {
                XCTAssertTrue(details.contains(value), details)
            }
        }
    }

    func testCancelledSnapshotReturnsNilAndLiveSnapshotMatchesInit() async throws {
        let (world, train) = try service()
        let selection = try XCTUnwrap(Advisor.Selection(world: world, train: train))
        let live = await Advisor.snapshot(world: world, selection: selection)
        let sync = try XCTUnwrap(Advisor(world: world, selection: selection))
        XCTAssertEqual(live?.result, sync.result)
        // Pre-cancel the task group before adding the child task so the child
        // deterministically enters `snapshot` with `Task.isCancelled == true`
        // (decision 1818).
        let cancelled: Advisor? = await withTaskGroup(of: Advisor?.self) { group in
            group.cancelAll()
            group.addTask {
                XCTAssertTrue(Task.isCancelled)
                return await Advisor.snapshot(world: world, selection: selection)
            }
            guard let result = await group.next() else {
                XCTFail("cancelled snapshot task did not run")
                return nil
            }
            return result
        }
        XCTAssertNil(cancelled)
    }
}
