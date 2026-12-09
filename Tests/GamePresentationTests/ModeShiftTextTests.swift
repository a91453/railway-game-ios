import GameCore
@testable import GamePresentation
import XCTest

/// Decision 332: what the station and line cards say of the riders who
/// take a scooter or a car instead, and what brings most of them back.
final class ModeShiftTextTests: XCTestCase {
    private static let track = TestLine(tiles: 140)
    private let a = StationID(rawValue: 1)
    private let b = StationID(rawValue: 2)
    private let near = StationID(rawValue: 3)

    private func loss(switched: Int64 = 0, tooExpensive: Int64 = 0, waitsLongest: Bool = false, byCar: Bool = false,
                      isNear: Bool = false) -> ModeShiftLoss {
        ModeShiftLoss(destination: b, switched: switched, tooExpensive: tooExpensive, waitsLongest: waitsLongest,
                      byCar: byCar, isNear: isNear, lines: [])
    }

    func testTheReasonIsWhatLostMost() throws {
        let waiting = try XCTUnwrap(ModeShiftSummary([loss(switched: 300, waitsLongest: true), loss(switched: 200)]))
        XCTAssertEqual(waiting.reason, .fewTrains)
        XCTAssertEqual(waiting.riders, 500)
        let riding = try XCTUnwrap(ModeShiftSummary([loss(switched: 100, waitsLongest: true), loss(switched: 200)]))
        XCTAssertEqual(riding.reason, .slowTrains)
        let fares = try XCTUnwrap(ModeShiftSummary([loss(switched: 100), loss(tooExpensive: 150)]))
        XCTAssertEqual(fares.reason, .fares)
        XCTAssertEqual(fares.riders, 250)
        // A tie goes to more trains, then to faster ones.
        XCTAssertEqual(ModeShiftSummary([loss(switched: 100, waitsLongest: true), loss(switched: 100)])?.reason, .fewTrains)
        XCTAssertEqual(ModeShiftSummary([loss(switched: 100), loss(tooExpensive: 100)])?.reason, .slowTrains)
    }

    func testRidersAreRoundedToTensAndCarsShowWhenMoreDrive() throws {
        XCTAssertEqual(ModeShiftSummary([loss(switched: 14)])?.riders, 10)
        XCTAssertEqual(ModeShiftSummary([loss(switched: 15)])?.riders, 20)
        XCTAssertNil(ModeShiftSummary([loss(switched: 4)]))
        XCTAssertNil(ModeShiftSummary([]))
        XCTAssertEqual(ModeShiftSummary([loss(switched: 30, byCar: true), loss(switched: 20)])?.symbol, "car.fill")
        XCTAssertEqual(ModeShiftSummary([loss(switched: 20, byCar: true), loss(switched: 20)])?.symbol, "scooter")
    }

    func testNearbyStationsSayPeopleWalk() throws {
        let nearby = try XCTUnwrap(ModeShiftSummary([loss(isNear: true)]))
        XCTAssertEqual(nearby.reason, .nearby)
        XCTAssertEqual(nearby.stationText(in: .english), "Most people this close walk or ride")
        XCTAssertNil(ModeShiftSummary([loss(isNear: true), loss()]))
    }

    func testTheTextsSayHowManyAndWhatBringsThemBack() {
        let summary = ModeShiftSummary(riders: 1_250, reason: .fewTrains, byCar: false)
        XCTAssertEqual(summary.stationText(in: .english), "About 1,250 a day ride or drive instead")
        XCTAssertEqual(summary.stationText(in: .traditionalChinese), "每天約 1,250 人改騎機車或開車")
        XCTAssertEqual(summary.reasonText(in: .english), "Trains are too few; more trains bring them back")
        XCTAssertEqual(ModeShiftSummary(riders: 10, reason: .fares, byCar: true).reasonText(in: .traditionalChinese),
                       "票價太貴，降一點可以拉回來")
    }

    /// A–Near–B, as in ModeShiftTests: a train every 10 minutes, the
    /// simple rule; A's riders to B wait longer than they ride.
    private func corridor() throws -> GameWorld {
        var world = try makeWorld(width: 143 * TestLine.tile, height: 4 * TestLine.tile, balance: 100_000_000)
        try Self.track.build(in: &world)
        _ = try Self.track.buildStation(named: "A", beside: 1, at: 2, in: &world)
        _ = try Self.track.buildStation(named: "B", beside: 135, at: 2, in: &world)
        _ = try Self.track.buildStation(named: "Near", beside: 10, at: 2, in: &world)
        let line = try world.createLine(named: "Main", stops: [a, near, b]).id
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineTargetHeadways(line, to: TargetHeadways(peak: 10, offPeak: 10, low: 10))
        let train = try world.purchaseTrain(named: "T").id
        try world.assignTrain(train, to: line)
        try world.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 10_000))
        try world.setStationDemand(b, to: StationDemand(kind: .office, dailyTrips: 10_000))
        try world.setStationDemand(near, to: StationDemand(kind: .office, dailyTrips: 10_000))
        world.setPassengerRoutingMode(.network)
        return world
    }

    func testTheCardsReadTheWorld() throws {
        var world = try corridor()
        let line = try XCTUnwrap(world.lines.first).id
        XCTAssertNil(world.stationModeShift(of: a))
        XCTAssertNil(world.lineModeShift(line))
        try world.setModeShift(.simple)

        let station = try XCTUnwrap(world.stationModeShift(of: a))
        XCTAssertEqual(station, ModeShiftSummary(riders: 1_000, reason: .fewTrains, byCar: false))

        let onLine = try XCTUnwrap(world.lineModeShift(line))
        let lost = [a, b, near].flatMap { world.modeShiftLosses(from: $0) }.reduce(0) { $0 + $1.switched + $1.tooExpensive }
        XCTAssertEqual(onLine.riders, (lost + 5) / 10 * 10)
        XCTAssertEqual(onLine.riders, 4_000)
        XCTAssertEqual(onLine.top?.from, a)
        XCTAssertEqual(onLine.top?.to, b)
        XCTAssertEqual(onLine.lineText(in: world, language: .english),
                       "About 4,000 a day on this line ride or drive instead; most from A to B")
        XCTAssertEqual(onLine.lineText(in: world, language: .traditionalChinese), "這條線每天約 4,000 人改騎車；最多的是A到B")
    }

    func testTheStationMasterSaysItOnceWhenATenthSwitch() throws {
        var world = try corridor()
        XCTAssertNil(world.modeShiftHint(), "nobody switches without the rule")
        XCTAssertFalse(ModeShiftHint.looks(in: world, seen: false, tutorialRuns: false))
        try world.setModeShift(.simple)
        XCTAssertTrue(ModeShiftHint.looks(in: world, seen: false, tutorialRuns: false))
        XCTAssertFalse(ModeShiftHint.looks(in: world, seen: true, tutorialRuns: false), "once")
        XCTAssertFalse(ModeShiftHint.looks(in: world, seen: false, tutorialRuns: true))

        // 4,000 of 30,000 trips switch (13%), 2,000 of them from B.
        let switched = [a, b, near].map { id in world.modeShiftLosses(from: id).reduce(0) { $0 + $1.switched } }
        let riding = [a, b, near].map { id in world.dailyDemands(from: id).values.reduce(0, +) }
        XCTAssertEqual(switched, [1_000, 2_000, 1_000])
        XCTAssertEqual(riding.reduce(0, +), 26_000)
        let hint = try XCTUnwrap(world.modeShiftHint())
        XCTAssertEqual(hint, .modeShift(station: b))
        XCTAssertFalse(hint.isWorry)
        XCTAssertEqual(hint.text(in: .traditionalChinese), "有些客人覺得騎車比較快。加開班次就能把他們拉回來。")

        // After the worries, before the rest.
        XCTAssertEqual(ModeShiftHint.advice(.createLine, hint: hint), hint)
        XCTAssertEqual(ModeShiftHint.advice(nil, hint: hint), hint)
        XCTAssertEqual(ModeShiftHint.advice(.inDebt, hint: hint), .inDebt)
        XCTAssertEqual(ModeShiftHint.advice(.createLine, hint: nil), .createLine)
    }

    // MARK: - Decision 1236: shared route graph & cooperative cancellation

    /// Multi-station, two-line corridor with tourism, fares, and realistic
    /// mode shift, matching the real-world panel workload shape.
    private func multiStationNetwork(stationCount: Int) throws -> (world: GameWorld, stations: [StationID], local: LineID, express: LineID) {
        let spacing = stationCount <= 12 ? 128 : 50
        let tiles = stationCount * spacing + 10
        let track = TestLine(tiles: tiles)
        var world = try makeWorld(width: Int64(tiles + 4) * TestLine.tile, height: 6 * TestLine.tile, balance: 1_000_000_000_000)
        world.setEconomyMode(.management)
        try track.build(in: &world)

        let kinds: [StationDemandKind] = [.residential, .office, .shopping, .scenic]
        var stations: [StationID] = []
        for index in 0..<stationCount {
            let column = 1 + index * spacing
            let id = try track.buildStation(named: "S\(index + 1)", beside: column, at: 2, in: &world)
            stations.append(id)
            try world.setStationDemand(id, to: StationDemand(kind: kinds[index % kinds.count], dailyTrips: Int64(10_000 + (index % 5) * 2_000)))
        }

        let local = try world.createLine(named: "Local", stops: stations).id
        try world.setLineServiceWindow(local, to: .allDay)
        try world.setLineTargetHeadways(local, to: TargetHeadways(peak: 60, offPeak: 60, low: 60))
        try world.assignTrain(try world.purchaseTrain(named: "L1").id, to: local)

        let expressStops = stride(from: 0, to: stationCount, by: 4).map { stations[$0] }
        let express = try world.createLine(named: "Express", stops: expressStops).id
        try world.setLineServiceWindow(express, to: .allDay)
        try world.setLineTargetHeadways(express, to: TargetHeadways(peak: 50, offPeak: 50, low: 50))
        try world.assignTrain(try world.purchaseTrain(named: "E1").id, to: express)

        world.setOutsideConnections(true)
        let sightIndices = [2, stationCount / 3, (stationCount * 2) / 3, stationCount - 2]
        let attractions: [Attraction] = sightIndices.enumerated().compactMap { offset, stationIndex in
            guard stations.indices.contains(stationIndex), let station = world.station(id: stations[stationIndex]) else { return nil }
            return Attraction(
                id: AttractionID(rawValue: offset + 1),
                name: "景點\(offset + 1)",
                englishName: "Sight \(offset + 1)",
                point: PlanPoint(x: station.location.x + 128, y: station.location.y),
                kind: offset % 2 == 0 ? .town : .landmark,
                baseStars: 300
            )
        }
        world.setTourism(attractions)
        try world.setFareRules(.flat(Money(1_800)))
        try world.setDayPass(Money(4_500))
        try world.setModeShift(ModeShift.realistic())
        world.setPassengerRoutingMode(.network)
        return (world, stations, local, express)
    }

    /// Reference unshared lineModeShift computed station-by-station without a
    /// shared context, matching the pre-1236 implementation.
    private func unsharedLineModeShift(_ id: LineID, in world: GameWorld) -> ModeShiftSummary? {
        guard world.modeShift != nil else { return nil }
        var losses: [ModeShiftLoss] = []
        var top: (from: StationID, to: StationID, lost: Int64)?
        for station in world.stations.map(\.id).sorted() {
            for loss in world.modeShiftLosses(from: station) where loss.lines.contains(id) {
                losses.append(loss)
                let lost = loss.switched + loss.tooExpensive
                if lost > (top?.lost ?? 0) { top = (station, loss.destination, lost) }
            }
        }
        return ModeShiftSummary(losses.filter { !$0.isNear || $0.switched + $0.tooExpensive > 0 }, top: top.map { ($0.from, $0.to) })
    }

    /// Reference unshared modeShiftHint computed station-by-station without a
    /// shared context, matching the pre-1236 implementation.
    private func unsharedModeShiftHint(in world: GameWorld) -> StationMasterAdvice? {
        guard world.modeShift != nil else { return nil }
        var switched: Int64 = 0
        var riding: Int64 = 0
        var top: (station: StationID, switched: Int64)?
        for id in world.stations.map(\.id).sorted() {
            let lost = world.modeShiftLosses(from: id).reduce(0) { $0 + $1.switched }
            switched += lost
            riding += world.dailyDemands(from: id).values.reduce(0, +)
            if lost > (top?.switched ?? 0) { top = (id, lost) }
        }
        guard let top, switched * 1_000 > (switched + riding) * ModeShiftHint.share else { return nil }
        return .modeShift(station: top.station)
    }

    func testLineModeShiftHintAndFlowLostRowsMatchUnsharedBaselineWithTourism() throws {
        let (world, _, local, express) = try multiStationNetwork(stationCount: 8)

        for line in [local, express] {
            let shared = world.lineModeShift(line)
            let baseline = unsharedLineModeShift(line, in: world)
            XCTAssertNotNil(shared, "line \(line) should report mode-shift summary")
            XCTAssertEqual(shared, baseline, "lineModeShift must be bit-identical for line \(line)")
        }

        let context = world.dailyDemandContext()
        for station in world.stations {
            XCTAssertEqual(
                world.stationModeShift(of: station.id, context: context) { true },
                world.stationModeShift(of: station.id),
                "stationModeShift with shared context must be bit-identical for \(station.id)"
            )
            XCTAssertNil(world.stationModeShift(of: station.id, context: context) { false })
        }

        let sharedHint = world.modeShiftHint()
        let baselineHint = unsharedModeShiftHint(in: world)
        XCTAssertNotNil(sharedHint, "modeShiftHint should trigger on slow corridor")
        XCTAssertEqual(sharedHint, baselineHint, "modeShiftHint must be bit-identical")

        // NetworkFlowReport.lostRows also shares the demand context.
        var unsharedRows: [NetworkFlowReport.UnmetRow] = []
        for station in world.stations {
            for loss in world.modeShiftLosses(from: station.id) where loss.switched + loss.tooExpensive > 0 {
                unsharedRows.append(NetworkFlowReport.UnmetRow(
                    kind: .lost, from: station.id, to: loss.destination,
                    people: loss.switched + loss.tooExpensive, bothWays: false, longestWaitMinutes: nil
                ))
            }
        }
        XCTAssertEqual(NetworkFlowReport.lostRows(of: world), NetworkFlowReport.ranked(unsharedRows))
    }

    func testLineModeShiftAndHintStopEarlyWhenCancelled() async throws {
        let (world, _, local, _) = try multiStationNetwork(stationCount: 8)

        // Immediate cancellation before building context.
        XCTAssertNil(world.lineModeShift(local) { false })
        XCTAssertNil(world.modeShiftHint { false })

        // Verify structured cancellation forwarding through Task.detached +
        // withTaskCancellationHandler (as in LinesPanel / StationMasterView).
        let outer = Task {
            let worker = Task.detached(priority: .utility) {
                world.lineModeShift(local) { !Task.isCancelled }
            }
            return await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
        }
        outer.cancel()
        let cancelledResult = await outer.value
        XCTAssertNil(cancelledResult)

        // Mid-context and mid-station-loop cancellation: determine how many
        // checks full completion makes, then cancel both during context setup
        // and inside the per-station loop and confirm immediate stop + nil.
        var fullLineChecks = 0
        XCTAssertNotNil(world.lineModeShift(local) {
            fullLineChecks += 1
            return true
        })
        for stopAt in [max(2, fullLineChecks / 2), fullLineChecks - 3] {
            var cancelledLineChecks = 0
            XCTAssertNil(world.lineModeShift(local) {
                cancelledLineChecks += 1
                return cancelledLineChecks < stopAt
            })
            XCTAssertEqual(cancelledLineChecks, stopAt, "lineModeShift should stop immediately once cancelled at \(stopAt)")
            XCTAssertLessThan(cancelledLineChecks, fullLineChecks)
        }

        var fullHintChecks = 0
        XCTAssertNotNil(world.modeShiftHint {
            fullHintChecks += 1
            return true
        })
        for hintStopAt in [max(2, fullHintChecks / 2), fullHintChecks - 3] {
            var cancelledHintChecks = 0
            XCTAssertNil(world.modeShiftHint {
                cancelledHintChecks += 1
                return cancelledHintChecks < hintStopAt
            })
            XCTAssertEqual(cancelledHintChecks, hintStopAt, "modeShiftHint should stop immediately once cancelled at \(hintStopAt)")
            XCTAssertLessThan(cancelledHintChecks, fullHintChecks)
        }
    }

    func testLargeStationNetworkModeShiftReusesGraphWithoutQuadraticRebuild() throws {
        let (world, stations, local, _) = try multiStationNetwork(stationCount: 20)
        XCTAssertEqual(stations.count, 20)

        let clock = ContinuousClock()
        var sharedLine: ModeShiftSummary?
        let sharedLineTime = clock.measure {
            sharedLine = world.lineModeShift(local)
        }
        var sharedHint: StationMasterAdvice?
        let sharedHintTime = clock.measure {
            sharedHint = world.modeShiftHint()
        }
        XCTAssertNotNil(sharedLine)
        XCTAssertNotNil(sharedHint)

        // Verify exact bit-identical equivalence against the unshared baseline
        // and confirm shared context beats per-station graph/tourist rebuilds.
        var unsharedLine: ModeShiftSummary?
        let unsharedLineTime = clock.measure {
            unsharedLine = unsharedLineModeShift(local, in: world)
        }
        var unsharedHint: StationMasterAdvice?
        let unsharedHintTime = clock.measure {
            unsharedHint = unsharedModeShiftHint(in: world)
        }
        XCTAssertEqual(sharedLine, unsharedLine)
        XCTAssertEqual(sharedHint, unsharedHint)
        XCTAssertLessThan(sharedLineTime, unsharedLineTime,
                          "shared lineModeShift (\(sharedLineTime)) should beat unshared (\(unsharedLineTime))")
        XCTAssertLessThan(sharedHintTime, unsharedHintTime,
                          "shared modeShiftHint (\(sharedHintTime)) should beat unshared (\(unsharedHintTime))")
    }
}
