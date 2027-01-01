import Foundation
@testable import GameCore
import XCTest

/// Decision 2535: ``GameWorld/unassignTrains(_:)`` takes multiple trains off
/// their lines in one pass and checks waiting passengers / stranded riders
/// once at the end, staying byte-for-byte identical to sequential
/// ``GameWorld/unassignTrain(_:)`` while preserving strict failure atomicity.
final class BatchUnassignTrainsTests: XCTestCase {
    private let corridor = TestLine(tiles: 9)

    private func encodeSorted(_ world: GameWorld) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(SavedGame(world: world))
    }

    /// Multi-line world with a main+pattern line (Line 1), a `hasRuns`
    /// timetable line (Line 2), a branch line sharing a transfer station
    /// (Line 3), active services carrying riders, and stations loaded with
    /// waiting direct and transfer passengers.
    private func makePopulatedMultiLineWorld() throws -> (
        world: GameWorld,
        mainTrains: [TrainID],
        patternTrains: [TrainID],
        runTrains: [TrainID],
        branchTrains: [TrainID],
        unassigned: TrainID
    ) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 16_384, height: 8_192),
            economy: GameEconomy(balance: 10_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 6 * 60), speed: .normal)
        )
        world.passengerRoutingMode = .network
        try corridor.build(in: &world)
        let alpha = try corridor.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        let beta = try corridor.buildStation(named: "Beta", beside: 3, at: 0, in: &world)
        let gamma = try corridor.buildStation(named: "Gamma", beside: 5, at: 0, in: &world)
        let delta = try corridor.buildStation(named: "Delta", beside: 7, at: 0, in: &world)

        // Line 1: all-stops main service + express pattern (Alpha <-> Delta).
        let line1 = try world.createLine(named: "LocalExpress", stops: [alpha, beta, gamma, delta]).id
        try world.setLineServiceWindow(line1, to: .allDay)
        try world.setLineTrainsInService(line1, to: TrainsInService(peak: 2, offPeak: 2, low: 2))
        let expressPattern = try world.addLinePattern(line1, calling: [0, 3])
        try world.setLineTrainsInService(line1, to: TrainsInService(peak: 2, offPeak: 2, low: 2), pattern: expressPattern)

        // Line 2: `hasRuns` timetable line (Alpha -> Beta -> Gamma).
        let line2 = try world.createLine(named: "RunService", stops: [alpha, beta, gamma]).id
        try world.setLineRuns(line2, to: [
            LineRun(from: 0, to: 2, times: [
                LineRunTime(arrival: 6 * 3_600 + 60, departure: 6 * 3_600 + 120),
                LineRunTime(arrival: 6 * 3_600 + 240, departure: 6 * 3_600 + 300),
                LineRunTime(arrival: 6 * 3_600 + 420, departure: 6 * 3_600 + 420),
            ]),
            LineRun(from: 2, to: 0, times: [
                LineRunTime(arrival: 6 * 3_600 + 600, departure: 6 * 3_600 + 660),
                LineRunTime(arrival: 6 * 3_600 + 780, departure: 6 * 3_600 + 840),
                LineRunTime(arrival: 6 * 3_600 + 960, departure: 6 * 3_600 + 960),
            ]),
        ])

        // Line 3: shuttle Beta <-> Delta (shares transfer stations with Lines 1 & 2).
        let line3 = try world.createLine(named: "Shuttle", stops: [beta, gamma, delta]).id
        try world.setLineServiceWindow(line3, to: .allDay)
        try world.setLineTrainsInService(line3, to: TrainsInService(peak: 2, offPeak: 2, low: 2))

        func addTrain(_ name: String, tile: Int, to line: LineID?, pattern: Int? = nil) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.placeTrain(id, at: corridor.at(tile, facingEast: true))
            try world.setTrainMovementRate(id, to: 1_024)
            if let line {
                try world.assignTrain(id, to: line, pattern: pattern)
            }
            return id
        }

        let mainTrains = [
            try addTrain("M1", tile: 1, to: line1),
            try addTrain("M2", tile: 1, to: line1),
        ]
        let patternTrains = [
            try addTrain("P1", tile: 1, to: line1, pattern: expressPattern),
            try addTrain("P2", tile: 1, to: line1, pattern: expressPattern),
        ]
        let runTrains = [
            try addTrain("R1", tile: 1, to: line2),
            try addTrain("R2", tile: 5, to: line2),
        ]
        let branchTrains = [
            try addTrain("B1", tile: 3, to: line3),
            try addTrain("B2", tile: 3, to: line3),
        ]
        let unassigned = try addTrain("Idle", tile: 7, to: nil)

        // Enable substantial passenger demand at every station.
        try world.setStationDemand(alpha, to: StationDemand(kind: .residential, dailyTrips: 4_000))
        try world.setStationDemand(beta, to: StationDemand(kind: .office, dailyTrips: 3_500))
        try world.setStationDemand(gamma, to: StationDemand(kind: .residential, dailyTrips: 3_500))
        try world.setStationDemand(delta, to: StationDemand(kind: .office, dailyTrips: 4_000))

        // Advance so passengers are released, waiting across all lines, and boarding running trains.
        try world.advance(ticks: 15)
        let waitingCount = world.passengers.reduce(Int64(0)) { $0 + $1.waitingCount }
        XCTAssertGreaterThan(waitingCount, 0, "world must have waiting passengers")
        return (world, mainTrains, patternTrains, runTrains, branchTrains, unassigned)
    }

    func testEmptyArrayIsNoOpAndPreservesWorldBytes() throws {
        var (world, _, _, _, _, _) = try makePopulatedMultiLineWorld()
        let before = world
        let beforeBytes = try encodeSorted(world)

        try world.unassignTrains([])

        XCTAssertEqual(world, before)
        XCTAssertEqual(try encodeSorted(world), beforeBytes)
    }

    func testErrorOrderDuplicatesAndFailureAtomicity() throws {
        var (world, mainTrains, patternTrains, runTrains, _, unassigned) = try makePopulatedMultiLineWorld()
        let ghost = TrainID(rawValue: 999)
        let before = world
        let beforeBytes = try encodeSorted(world)

        // Unknown train alone
        XCTAssertThrowsGameError(try world.unassignTrains([ghost]), .unknownTrain(ghost))
        XCTAssertEqual(world, before)

        // Unassigned train alone
        XCTAssertThrowsGameError(try world.unassignTrains([unassigned]), .trainNotOnLine(unassigned))
        XCTAssertEqual(world, before)

        // Valid train followed by unknown -> throws unknown, first train stays assigned
        XCTAssertThrowsGameError(try world.unassignTrains([mainTrains[0], ghost]), .unknownTrain(ghost))
        XCTAssertEqual(world, before)
        XCTAssertNotNil(world.assignedLine(of: mainTrains[0]))

        // Valid train followed by unassigned -> throws trainNotOnLine, first train stays assigned
        XCTAssertThrowsGameError(try world.unassignTrains([mainTrains[0], unassigned]), .trainNotOnLine(unassigned))
        XCTAssertEqual(world, before)

        // Duplicate assigned train -> matches sequential error (.trainNotOnLine on 2nd occurrence) and stays atomic
        XCTAssertThrowsGameError(try world.unassignTrains([mainTrains[0], mainTrains[0]]), .trainNotOnLine(mainTrains[0]))
        XCTAssertEqual(world, before)

        // Duplicate assigned train on a pattern -> throws .trainNotOnLine and stays atomic
        XCTAssertThrowsGameError(try world.unassignTrains([patternTrains[0], runTrains[0], patternTrains[0]]), .trainNotOnLine(patternTrains[0]))
        XCTAssertEqual(world, before)

        // Error ordering: duplicate before unknown throws .trainNotOnLine first
        XCTAssertThrowsGameError(try world.unassignTrains([mainTrains[0], mainTrains[0], ghost]), .trainNotOnLine(mainTrains[0]))
        XCTAssertEqual(world, before)

        // Error ordering: unknown before duplicate throws .unknownTrain first
        XCTAssertThrowsGameError(try world.unassignTrains([ghost, mainTrains[0], mainTrains[0]]), .unknownTrain(ghost))
        XCTAssertEqual(world, before)
        XCTAssertEqual(try encodeSorted(world), beforeBytes)
    }

    func testBatchMatchesSequentialByteForByteAcrossMultipleLinesPatternsAndPassengers() throws {
        let (base, mainTrains, patternTrains, runTrains, branchTrains, _) = try makePopulatedMultiLineWorld()
        let allAssigned = mainTrains + patternTrains + runTrains + branchTrains

        let scenarios: [(String, [TrainID])] = [
            ("partial cross-line mixed", [mainTrains[0], patternTrains[1], runTrains[0], branchTrains[1]]),
            ("empty hasRuns line with waiting passengers", runTrains),
            ("all assigned trains in order", allAssigned),
            ("all assigned trains reversed", Array(allAssigned.reversed())),
            ("interleaved cross-line order", [branchTrains[0], runTrains[1], patternTrains[0], mainTrains[1], runTrains[0], mainTrains[0], branchTrains[1], patternTrains[1]]),
        ]

        for (label, ids) in scenarios {
            var batch = base
            var sequential = base

            try batch.unassignTrains(ids)
            for id in ids {
                try sequential.unassignTrain(id)
            }

            XCTAssertEqual(batch, sequential, "\(label): GameWorld mismatch")
            XCTAssertEqual(try encodeSorted(batch), try encodeSorted(sequential), "\(label): SavedGame JSON bytes mismatch")
            for id in ids {
                XCTAssertNil(batch.assignedLine(of: id), "\(label): train \(id) still assigned")
            }

            // Advancing 6 hours afterwards keeps both worlds bit-for-bit identical.
            try batch.advance(ticks: 6 * 60)
            try sequential.advance(ticks: 6 * 60)
            XCTAssertEqual(batch, sequential, "\(label): post-advance GameWorld mismatch")
            XCTAssertEqual(try encodeSorted(batch), try encodeSorted(sequential), "\(label): post-advance SavedGame bytes mismatch")
        }
    }
}
