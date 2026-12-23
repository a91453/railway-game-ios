import GameCore
@testable import GamePresentation
import Observation
import XCTest

/// Decision 1865: the 3D map shows the alert bubbles too
/// (``GameSession/mapBubbles``), so the game loop's ticks keep them and the
/// station master's hour (``GameSession/adviceHour``) up to date under it,
/// once in each ``GameSession/situationAlertsPeriod``, without telling the
/// covered 2D map, which reads ``GameSession/world``.
@MainActor
final class MapBubblesUnderMap3DTests: XCTestCase {
    private final class Told: @unchecked Sendable {
        var value = false
    }

    /// One tick as the game loop runs it: worked out off the main actor,
    /// then taken.
    private func loopTick(_ session: GameSession) async {
        _ = await session.runLoopStep(ticks: 1)
    }

    private func period(_ session: GameSession) -> Int64 {
        session.world.clock.now.seconds / GameSession.situationAlertsPeriod
    }

    /// Runs the game loop's ticks into the next period of the alerts.
    private func runIntoTheNextPeriod(_ session: GameSession) async {
        let start = period(session)
        for _ in 0..<1_000 where period(session) == start { await loopTick(session) }
        XCTAssertGreaterThan(period(session), start)
    }

    private func stuckTrains(_ session: GameSession) -> [TrainID] {
        stuckTrains(session.mapBubbles.map(\.alert))
    }

    /// Worked out afresh, whatever the session shows.
    private func stuckTrains(in world: GameWorld) -> [TrainID] {
        stuckTrains(world.situationAlerts())
    }

    private func stuckTrains(_ alerts: [MapAlert]) -> [TrainID] {
        alerts.compactMap { alert in
            if case .trainStuck(let id) = alert.kind { id } else { nil }
        }
    }

    /// A single track from West to East under traffic control: the runner
    /// leaves West at 0:05 for East, where a train out of service stands in
    /// its way and does not move off by itself.
    private func trackWithATrainInTheWay() throws -> (world: GameWorld, runner: TrainID, parked: TrainID) {
        var world = try makeWorld(width: 36_864, height: 12_288, balance: 100_000_000, speed: .normal)
        for x in [1_024, 9_216, 25_600, 33_792] as [Int64] { try world.buildTrackNode(at: WorldCoordinate(x: x, y: 4_096)) }
        for edge in 1...3 { try world.buildTrackEdge(from: .node(edge), to: .node(edge + 1)) }
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 3_072, y: 8_192)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 31_744, y: 8_192)).id
        try world.addTrackPlatform(west, on: .edge(1), from: 1_024, to: 3_072)
        try world.addTrackPlatform(east, on: .edge(3), from: 5_120, to: 7_168)
        func train(_ name: String, on traversal: TrackTraversal) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(traversal, offset: 3_072))
            try world.setTrainContinuation(id, along: [], stoppingAt: 3_072)
            try world.setTrainMovementRate(id, to: 1_024)
            return id
        }
        let runner = try train("Runner", on: TrackTraversal(edge: .edge(1), direction: .forward))
        let parked = try train("Parked", on: TrackTraversal(edge: .edge(3), direction: .backward))
        try world.setTrainTimetable(runner, to: [
            ScheduledStop(station: west, arrival: GameTime(minutes: 0), departure: GameTime(minutes: 5)),
            ScheduledStop(station: east, arrival: GameTime(minutes: 9), departure: GameTime(minutes: 9)),
        ])
        try world.startTrainService(runner)
        try world.setTrafficControl(true)
        return (world, runner, parked)
    }

    /// A train that gets stuck while the 3D map is open shows its bubble
    /// there by the next period, and one no longer stuck loses it, the 3D
    /// map open all along and the 2D map never told.
    func testAStuckTrainsBubbleComesAndGoesUnderTheThreeDMap() async throws {
        let (world, runner, parked) = try trackWithATrainInTheWay()
        let session = GameSession(world: world)
        XCTAssertEqual(stuckTrains(session), [], "nothing is stuck before the runner is due")
        session.setMap3DOpen(true)
        let told2D = Told(), toldBubbles = Told()
        withObservationTracking { _ = session.world } onChange: { told2D.value = true }
        withObservationTracking { _ = session.mapBubbles } onChange: { toldBubbles.value = true }

        await runIntoTheNextPeriod(session)
        XCTAssertEqual(stuckTrains(in: session.world), [runner], "the runner waits for the parked train")
        XCTAssertEqual(stuckTrains(session), [runner], "and the 3D map's bubbles say so")
        XCTAssertTrue(toldBubbles.value, "the 3D map is told its bubbles changed")

        session.sellTrain(parked)
        XCTAssertNil(session.world.train(id: parked), session.message?.text ?? "")
        await runIntoTheNextPeriod(session)
        XCTAssertEqual(stuckTrains(in: session.world), [], "the way is free")
        XCTAssertEqual(stuckTrains(session), [], "and the bubble is gone")
        XCTAssertFalse(told2D.value, "the covered 2D map waits until the 3D map closes")
        XCTAssertTrue(session.worldChangedUnderMap3D, "and is told then")
    }

    /// Two stations on a line without a train, whose passengers gather all
    /// day: a station gets crowded, then full, with no command.
    private func gatheringStations() throws -> GameWorld {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 100_000)
        let alpha = try world.buildStation(named: "Alpha", at: TestLine.centre(1, 0)).id
        let beta = try world.buildStation(named: "Beta", at: TestLine.centre(3, 0)).id
        try world.createLine(named: "Main", stops: [alpha, beta])
        try world.setStationDemand(alpha, to: StationDemand(kind: .residential, dailyTrips: 100_000))
        try world.setStationDemand(beta, to: StationDemand(kind: .office, dailyTrips: 1_000))
        world.setSpeed(.normal)
        return world
    }

    /// Over a game day under the 3D map, each new period leaves the bubbles
    /// and the hour as the world shows them, and the ticks between leave
    /// them alone; nothing the 2D map reads is told.
    func testTheBubblesAndTheHourFollowEachPeriodUnderTheThreeDMap() async throws {
        let session = GameSession(world: try gatheringStations())
        session.setMap3DOpen(true)
        let told2D = Told(), toldSights = Told()
        withObservationTracking { _ = session.world } onChange: { told2D.value = true }
        withObservationTracking { _ = session.mapSights } onChange: { toldSights.value = true }
        let startHour = session.adviceHour
        var periods = 0, between = 0, changes = 0
        let end = session.world.clock.now.seconds + GameTime.secondsPerDay
        while session.world.clock.now.seconds < end {
            let before = period(session), bubbles = session.mapBubbles, told = Told()
            withObservationTracking { _ = session.mapBubbles } onChange: { told.value = true }
            await loopTick(session)
            if period(session) == before {
                between += 1
                XCTAssertFalse(told.value, "only a new period looks at the bubbles again")
                continue
            }
            periods += 1
            if told.value { changes += 1 }
            XCTAssertEqual(told.value, session.mapBubbles != bubbles, "told only when the bubbles changed")
            let fresh = MapMarks(world: session.world, situationAlerts: session.world.situationAlerts())
            XCTAssertEqual(session.mapBubbles, fresh.bubbles, "period \(periods)")
            XCTAssertEqual(session.adviceHour, session.world.clock.now.seconds / GameTime.secondsPerHour, "period \(periods)")
        }
        print("[map-bubbles-3d] a game day: \(periods) periods, \(between) ticks between, bubbles changed \(changes) times")
        XCTAssertGreaterThan(changes, 1, "the stations got crowded and full on their own")
        XCTAssertGreaterThanOrEqual(session.adviceHour, startHour + 23)
        XCTAssertFalse(toldSights.value, "the 3D map shows no sight marks")
        XCTAssertFalse(told2D.value, "the covered 2D map is not told")
    }

    /// On the 2D map a loop tick refreshes the marks as before.
    func testOnTheTwoDMapALoopTickStillRefreshesTheMarks() async throws {
        let session = try ScreenFactsTests.runningLine()
        for _ in 0..<50 {
            await loopTick(session)
            let fresh = MapMarks(world: session.world, situationAlerts: session.situationAlerts)
            XCTAssertEqual(session.mapBubbles, fresh.bubbles)
            XCTAssertEqual(session.mapSights, fresh.sights)
            XCTAssertEqual(session.adviceHour, session.world.clock.now.seconds / GameTime.secondsPerHour)
        }
    }
}
