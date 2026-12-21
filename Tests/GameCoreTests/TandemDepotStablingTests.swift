import Foundation
@testable import GameCore
import XCTest

/// Decision 1725 (TANDEM-DEPOT-STABLING): a depot's siding long enough
/// holds several trains one behind another, last in, first out.
///
/// The yard of these tests is a depot a player could build: a lead with a
/// turnout every 96 m, a dead-end siding off each, and beyond the lead a
/// loop past the line's two stations, so that every train runs the same
/// way round and the only place trains meet is the depot's own lead.
///
///   S1 ══════╗                       ┌──── B ────┐
///   S2 ══════╬═ K2 ─ K1 ─ J ────────<            )
///   S3 ══════╝                       └──── A ────┘
///
/// A train out of the depot runs up to B, takes a run round to A, and from
/// A, where no run leaves, runs on empty into the depot.
final class TandemDepotStablingTests: XCTestCase {
    private struct Yard {
        var world: GameWorld
        let b: StationID
        let a: StationID
        let depot: StationID
        let line: LineID
        /// The sidings' edges, the one nearest the stations first, each
        /// built from its turnout to its buffer stop.
        let sidings: [TrackEdgeID]
        /// The track past A, from the loop's far end towards the depot.
        let bottom: TrackEdgeID
        var trains: [TrainID] = []

        /// The slot `number` of siding `siding` for a train `length` long,
        /// run in to forward (towards the buffer stop).
        func slot(_ number: Int, of siding: Int, length: Int64) -> DepotStablingSlot? {
            world.depotStablingSlots(depot, length: length).first { $0.edge == sidings[siding] && $0.direction == .forward && $0.number == number }
        }

        /// A new train of `cars` cars standing in slot `number` of siding
        /// `siding`, of `line`.
        @discardableResult
        mutating func stand(_ name: String, cars: Int, slot number: Int, of siding: Int, on line: LineID? = nil) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: cars)
            let length = Int64(cars - 1) * Train.carLength
            let slot = try XCTUnwrap(self.slot(number, of: siding, length: length), "slot \(number) of siding \(siding)")
            // Placed, a train would have its edge to the end; one stood
            // behind another has no more than a train run in has.
            let control = world.isTrafficControlEnabled
            try world.setTrafficControl(false)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: slot.edge, direction: .forward), offset: slot.end))
            try world.setTrainContinuation(id, along: [], stoppingAt: slot.end)
            try world.setTrafficControl(control)
            try world.setTrainMovementRate(id, to: 1_024)
            try world.assignTrain(id, to: line ?? self.line)
            trains.append(id)
            return id
        }

        /// A new train of `cars` cars standing at A, its run done, of
        /// `line`.
        @discardableResult
        mutating func standAtA(_ name: String, cars: Int, on line: LineID? = nil) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: cars)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: bottom, direction: .forward), offset: 12_288))
            try world.setTrainContinuation(id, along: [], stoppingAt: 12_288)
            try world.setTrainMovementRate(id, to: 1_024)
            try world.assignTrain(id, to: line ?? self.line)
            trains.append(id)
            return id
        }

        /// Which slot of which siding train `id` stands in, run in to
        /// forward; `nil` when it stands in none.
        func place(of id: TrainID) -> (siding: Int, slot: Int)? {
            guard let train = world.train(id: id), train.execution == nil, case .onEdge(let traversal, let offset)? = train.position,
                  traversal.direction == .forward, let siding = sidings.firstIndex(of: traversal.edge),
                  let slot = world.depotStablingSlots(depot, length: train.length).first(where: {
                      $0.edge == traversal.edge && $0.direction == .forward && $0.end == offset
                  })
            else { return nil }
            return (siding, slot.number)
        }

        func train(_ id: TrainID) throws -> Train { try XCTUnwrap(world.train(id: id)) }

        /// The siding (its index) and the stretch of it each train stands
        /// along, for the trains standing in the depot without a service.
        func stabled() -> [TrainID: (siding: Int, range: ClosedRange<Int64>)] {
            var found: [TrainID: (siding: Int, range: ClosedRange<Int64>)] = [:]
            for train in world.trains where train.execution == nil && world.stationsStoppedAt(by: train.id).contains(depot) {
                for (index, edge) in sidings.enumerated() {
                    if let range = world.standingRange(of: train, on: edge) { found[train.id] = (index, range) }
                }
            }
            return found
        }

        /// The first pair of trains with any of their bodies on one
        /// siding less than ``GameWorld/tandemGap`` apart, moving or not.
        func tooClose() -> String? {
            for edge in sidings {
                let on = world.trains.compactMap { train in world.standingRange(of: train, on: edge).map { (train.name, $0) } }
                for (index, first) in on.enumerated() {
                    for second in on[(index + 1)...] where first.1.lowerBound < second.1.upperBound + GameWorld.tandemGap
                        && second.1.lowerBound < first.1.upperBound + GameWorld.tandemGap {
                        return "\(first.0) at \(first.1) and \(second.0) at \(second.1) on \(edge)"
                    }
                }
            }
            return nil
        }
    }

    /// A run of the line from B to A leaving at `minute` of the day, four
    /// minutes on the way.
    private static func run(at minute: Int64) -> LineRun {
        LineRun(from: 0, to: 1, times: [
            LineRunTime(arrival: minute * 60, departure: minute * 60), LineRunTime(arrival: (minute + 4) * 60, departure: (minute + 4) * 60),
        ])
    }

    /// The yard, with `sidings` sidings whose platforms are `platform`
    /// long, and a line from B to A with runs leaving at `runs` (minutes
    /// of the day). The clock starts at `start` minutes.
    private func makeYard(sidings count: Int, platform: Int64, runs: [Int64] = [], start: Int64 = 240, control: Bool = true, blocks: Bool = true) throws -> Yard {
        let pitch: Int64 = 6_144, reach: Int64 = 25_600, drop: Int64 = 1_280, rise: Int64 = 4_096, middle: Int64 = 16_384
        let junctionX = Int64(count) * pitch + reach + 8_192
        var world = try GameWorld(
            bounds: WorldBounds(width: junctionX + 49_152, height: 32_768), economy: GameEconomy(balance: 100_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: start), speed: .normal)
        )
        // The lead and the sidings: every siding leaves the lead 1 in 20.
        let junction = try world.buildTrackNode(at: WorldCoordinate(x: junctionX, y: middle))
        var before = junction
        var sidings: [TrackEdgeID] = []
        for index in 1...count {
            let turnout = try world.buildTrackNode(at: WorldCoordinate(x: junctionX - Int64(index) * pitch, y: middle))
            try world.buildTrackEdge(from: before, to: turnout)
            let buffer = try world.buildTrackNode(at: WorldCoordinate(x: junctionX - Int64(index) * pitch - reach, y: middle - drop))
            sidings.append(try world.buildTrackEdge(from: turnout, to: buffer))
            before = turnout
        }
        // The loop: out along the top past B, round, and back along the
        // bottom past A.
        let topNear = try world.buildTrackNode(at: WorldCoordinate(x: junctionX + 16_384, y: middle - rise))
        let topFar = try world.buildTrackNode(at: WorldCoordinate(x: junctionX + 32_768, y: middle - rise))
        let bottomFar = try world.buildTrackNode(at: WorldCoordinate(x: junctionX + 32_768, y: middle + rise))
        let bottomNear = try world.buildTrackNode(at: WorldCoordinate(x: junctionX + 16_384, y: middle + rise))
        try world.buildTrackEdge(from: junction, to: topNear, curve: .cubic(
            PlanPoint(x: junctionX + 8_192, y: middle), PlanPoint(x: junctionX + 8_192, y: middle - rise)
        ))
        let top = try world.buildTrackEdge(from: topNear, to: topFar)
        let bulge = 2 * rise * 2 / 3
        try world.buildTrackEdge(from: topFar, to: bottomFar, curve: .cubic(
            PlanPoint(x: junctionX + 32_768 + bulge, y: middle - rise), PlanPoint(x: junctionX + 32_768 + bulge, y: middle + rise)
        ))
        let bottom = try world.buildTrackEdge(from: bottomFar, to: bottomNear)
        try world.buildTrackEdge(from: bottomNear, to: junction, curve: .cubic(
            PlanPoint(x: junctionX + 8_192, y: middle + rise), PlanPoint(x: junctionX + 8_192, y: middle)
        ))
        let b = try world.buildStation(named: "B", at: PlanPoint(x: junctionX + 24_576, y: middle - rise - 2_048)).id
        try world.addTrackPlatform(b, on: top, from: 4_096, to: 12_288)
        let a = try world.buildStation(named: "A", at: PlanPoint(x: junctionX + 24_576, y: middle + rise + 2_048)).id
        try world.addTrackPlatform(a, on: bottom, from: 4_096, to: 12_288)
        let depot = try world.buildStation(named: "Depot", at: PlanPoint(x: 8_192, y: middle + 4_096)).id
        for siding in sidings {
            let length = try XCTUnwrap(world.trackEdge(siding)?.length)
            try world.addTrackPlatform(depot, on: siding, from: length - 256 - platform, to: length - 256)
        }
        try world.setStationDepot(depot, to: true)
        let line = try world.createLine(named: "Loop", stops: [b, a]).id
        try world.setLineRuns(line, to: runs.map(Self.run))
        try world.setLineDepots(line, to: [depot])
        try world.setTrafficControl(control)
        world.setBlockSections(blocks)
        return Yard(world: world, b: b, a: a, depot: depot, line: line, sidings: sidings, bottom: bottom)
    }

    // MARK: - Slots

    /// A siding has a slot for every train's length and gap that fit, and
    /// one too short for two has the one it had.
    func testASidingHasASlotForEveryTrainThatFits() throws {
        let gap = GameWorld.tandemGap
        XCTAssertEqual(gap, 2_048, "32 m between two trains' end cars' centres")
        XCTAssertGreaterThan(gap, RailwayNetwork.spanLength, "a span boundary lies between two trains")
        // A 12-car train on the platform the game lays for it: one.
        XCTAssertEqual(GameWorld.stablingSlots(platform: 13 * 1_024, length: 11 * 1_024), 1)
        XCTAssertEqual(GameWorld.stablingSlots(platform: 11 * 1_024 - 1, length: 11 * 1_024), 0, "it does not fit")
        // 240 m: two trains of seven cars (96 m), three of four (48 m).
        XCTAssertEqual(GameWorld.stablingSlots(platform: 15_360, length: 6 * 1_024), 2)
        XCTAssertEqual(GameWorld.stablingSlots(platform: 15_360, length: 3 * 1_024), 3)
        XCTAssertEqual(GameWorld.stablingSlots(platform: 2 * 6_144 + gap - 1, length: 6_144), 1, "a unit short of two")
        XCTAssertEqual(GameWorld.stablingSlots(platform: 2 * 6_144 + gap, length: 6_144), 2)
        XCTAssertEqual(GameWorld.stablingSlots(platform: 3 * 6_144 + 2 * gap, length: 6_144), 3)
    }

    /// Slot 0 is the berth a siding always had, at its buffer stop; the
    /// slots count up towards the points, each a train's length and the
    /// gap from the one before, none over another, all on the platform.
    func testTheSlotsLieOneBehindAnotherFromTheBufferStop() throws {
        let yard = try makeYard(sidings: 2, platform: 15_360)
        let length: Int64 = 3 * 1_024
        XCTAssertEqual(yard.world.depotStablingCapacity(yard.depot, length: length), 6)
        XCTAssertEqual(yard.world.depotStablingCapacity(yard.depot, length: 6 * 1_024), 4)
        XCTAssertEqual(yard.world.depotStablingCapacity(yard.depot, length: 15 * 1_024), 2, "a train of 16 cars, one a siding")
        XCTAssertEqual(yard.world.depotStablingCapacity(yard.a, length: length), 0, "no depot")
        let platform = try XCTUnwrap(yard.world.network.platforms(on: yard.sidings[0]).first)
        let slots = yard.world.depotStablingSlots(yard.depot, length: length).filter { $0.edge == yard.sidings[0] && $0.direction == .forward }
        XCTAssertEqual(slots.map(\.number), [0, 1, 2])
        XCTAssertEqual(slots[0].end, platform.end, "slot 0 at the buffer stop's end of the platform")
        for (inner, outer) in zip(slots, slots.dropFirst()) {
            XCTAssertEqual(inner.start - outer.end, GameWorld.tandemGap, "the gap between two slots")
            XCTAssertEqual(outer.end - outer.start, length)
        }
        XCTAssertGreaterThanOrEqual(slots[2].start, platform.start, "the last within the platform, clear of the points")
        // The berths a train stops at are those slots, slot 0 first.
        let edgeLength = try XCTUnwrap(yard.world.trackEdge(yard.sidings[0])?.length)
        let way = TrackTraversal(edge: yard.sidings[0], direction: .forward)
        let berths = (yard.world.berths(of: yard.depot, length: length) + yard.world.tandemBerths(of: yard.depot, length: length)).filter { $0.traversal == way }
        XCTAssertEqual(berths.map(\.offset), slots.map { $0.headOffset(onEdgeOfLength: edgeLength) })
        // The berths every other search knows are the two a platform had.
        XCTAssertEqual(yard.world.berths(of: yard.depot, length: length).count, 4)
        XCTAssertEqual(yard.world.berths(of: yard.a, length: 0).count, 2)
        XCTAssertEqual(yard.world.tandemBerths(of: yard.a, length: 0), [], "a station that is no depot has none behind another")
    }

    /// Runs `yard` on until `minute` of its clock, a minute at a time,
    /// and tells the first moment two trains on one siding were
    /// nearer than the gap: none ever runs into or through another.
    private func advance(_ yard: inout Yard, to minute: Int64, step: Int = 1, file: StaticString = #filePath, line: UInt = #line) throws {
        var reported = false
        while yard.world.clock.now.seconds < minute * 60 {
            try yard.world.advance(ticks: step)
            if !reported, let pair = yard.tooClose() {
                reported = true
                XCTFail("at \(yard.world.clock.now.seconds / 60):\(yard.world.clock.now.seconds % 60) \(pair)", file: file, line: line)
            }
        }
    }

    /// How a game stands a line's trains in a depot when it lays one:
    /// under traffic control a placed train has its edge to the end until
    /// it is told to stop where it stands, so on each siding the train
    /// nearest the points is stood first and the one at the buffer stop
    /// last.
    func testUnderTrafficControlASidingIsFilledFromThePoints() throws {
        var yard = try makeYard(sidings: 1, platform: 15_360)
        XCTAssertTrue(yard.world.isTrafficControlEnabled)
        var ids: [TrainID] = []
        for number in [2, 1, 0] {
            let id = try yard.world.purchaseTrain(named: "T\(number)").id
            try yard.world.setTrainCars(id, to: 4)
            let slot = try XCTUnwrap(yard.slot(number, of: 0, length: 3_072))
            try yard.world.placeTrain(id, at: .onEdge(TrackTraversal(edge: slot.edge, direction: .forward), offset: slot.end))
            try yard.world.setTrainContinuation(id, along: [], stoppingAt: slot.end)
            try yard.world.assignTrain(id, to: yard.line)
            ids.append(id)
        }
        XCTAssertEqual(ids.map { yard.place(of: $0)?.slot }, [2, 1, 0])
        XCTAssertNil(yard.tooClose())
        XCTAssertEqual(WorldInvariants.violations(in: yard.world), [])
        // The other way round the second is refused: the first has not
        // been passed.
        var refused = try makeYard(sidings: 1, platform: 15_360)
        try refused.stand("T0", cars: 4, slot: 0, of: 0)
        let late = try refused.world.purchaseTrain(named: "T1").id
        try refused.world.setTrainCars(late, to: 4)
        let slot = try XCTUnwrap(refused.slot(1, of: 0, length: 3_072))
        XCTAssertThrowsError(try refused.world.placeTrain(late, at: .onEdge(TrackTraversal(edge: slot.edge, direction: .forward), offset: slot.end)))
    }

    // MARK: - Running in

    /// An empty siding first: with a train on the first siding, a train
    /// bound for the depot may take only the far end of the second.
    func testATrainRunsIntoAnEmptySidingFirst() throws {
        var yard = try makeYard(sidings: 2, platform: 15_360)
        try yard.stand("T1", cars: 4, slot: 0, of: 0)
        let asking = try yard.standAtA("T2", cars: 4)
        let train = try yard.train(asking)
        let free = try XCTUnwrap(yard.world.freeDepotBerths(yard.depot, for: train))
        XCTAssertEqual(Set(free.map(\.traversal.edge)), [yard.sidings[1]], "only the empty siding")
        let slot = try XCTUnwrap(yard.slot(0, of: 1, length: train.length))
        XCTAssertTrue(free.contains { $0.traversal.direction == .forward && $0.offset == slot.end }, "its far end")
        XCTAssertFalse(free.contains { $0.traversal.direction == .forward && $0.offset != slot.end }, "no slot nearer the points")
        XCTAssertTrue(yard.world.depotHasRoom(yard.depot, for: train))
    }

    /// With a train on every siding, one goes in behind a train of its
    /// own line, to the slot next to it, and not behind another line's.
    func testATrainStacksBehindItsOwnLinesTrainsOnly() throws {
        var yard = try makeYard(sidings: 2, platform: 15_360)
        let other = try yard.world.createLine(named: "Other", stops: [yard.b, yard.a]).id
        try yard.world.setLineRuns(other, to: [Self.run(at: 1_200)])
        try yard.world.setLineDepots(other, to: [yard.depot])
        try yard.stand("O1", cars: 4, slot: 0, of: 0, on: other)
        try yard.stand("T1", cars: 4, slot: 0, of: 1)
        let asking = try yard.standAtA("T2", cars: 4)
        var train = try yard.train(asking)
        var free = try XCTUnwrap(yard.world.freeDepotBerths(yard.depot, for: train))
        let behind = try XCTUnwrap(yard.slot(1, of: 1, length: train.length))
        XCTAssertEqual(free.filter { $0.traversal.direction == .forward }.map(\.traversal.edge), [yard.sidings[1]], "behind its own line's train")
        XCTAssertEqual(free.filter { $0.traversal.direction == .forward }.map(\.offset), [behind.end], "the slot next to it")
        XCTAssertFalse(free.contains { $0.traversal.direction == .backward }, "none from the buffer stop's end: T1 stands at it")
        XCTAssertTrue(yard.world.depotHasRoom(yard.depot, for: train))
        // One more of its line behind T1, and the siding is full: three
        // four-car trains fit, the third slot is left.
        try yard.stand("T3", cars: 4, slot: 1, of: 1)
        free = try XCTUnwrap(yard.world.freeDepotBerths(yard.depot, for: train))
        let last = try XCTUnwrap(yard.slot(2, of: 1, length: train.length))
        XCTAssertEqual(free.filter { $0.traversal.direction == .forward }.map(\.offset), [last.end])
        try yard.stand("T4", cars: 4, slot: 2, of: 1)
        XCTAssertNil(yard.world.freeDepotBerths(yard.depot, for: train), "no room behind another line's train")
        XCTAssertFalse(yard.world.depotHasRoom(yard.depot, for: train))
        // A longer train of the line has no slot behind three short ones
        // either; a siding counts what fits behind what stands on it.
        try yard.world.unplaceTrain(asking)
        try yard.world.setTrainCars(asking, to: 7)
        try yard.world.placeTrain(asking, at: .onEdge(TrackTraversal(edge: yard.bottom, direction: .forward), offset: 12_288))
        try yard.world.setTrainContinuation(asking, along: [], stoppingAt: 12_288)
        train = try yard.train(asking)
        XCTAssertNil(yard.world.freeDepotBerths(yard.depot, for: train))
        XCTAssertEqual(WorldInvariants.violations(in: yard.world), [])
    }

    /// Two trains run in one after the other to the one siding stand in
    /// slot 0 and slot 1, their bodies the gap apart; a third, with no
    /// slot left, stays where it is rather than run in on top of them.
    func testTwoTrainsRunInOneBehindTheOther() throws {
        for blocks in [true, false] {
            var yard = try makeYard(sidings: 1, platform: 15_360, runs: [300, 306, 312], blocks: blocks)
            let first = try yard.standAtA("T1", cars: 7)
            try advance(&yard, to: 250)
            let second = try yard.standAtA("T2", cars: 7)
            try advance(&yard, to: 260)
            let third = try yard.standAtA("T3", cars: 7)
            try advance(&yard, to: 270)
            XCTAssertEqual(yard.place(of: first).map { [$0.siding, $0.slot] }, [0, 0], "at the buffer stop, block sections \(blocks)")
            XCTAssertEqual(yard.place(of: second).map { [$0.siding, $0.slot] }, [0, 1], "behind it, block sections \(blocks)")
            let stabled = yard.stabled()
            let inner = try XCTUnwrap(stabled[first]?.range), outer = try XCTUnwrap(stabled[second]?.range)
            XCTAssertEqual(inner.lowerBound - outer.upperBound, GameWorld.tandemGap, "the gap between them")
            XCTAssertNil(stabled[third], "no slot for a third")
            XCTAssertEqual(yard.world.stationsStoppedAt(by: third), [yard.a], "it stays at A, block sections \(blocks)")
            XCTAssertEqual(yard.world.deadlockedTrains(), [])
            XCTAssertEqual(WorldInvariants.violations(in: yard.world), [])
        }
    }

    // MARK: - Running out

    /// Last in, first out: of two trains on a siding the one nearer the
    /// points is sent out for the first run, the one behind it is boxed
    /// in until it has gone and takes the next; neither runs through the
    /// other, and back from their runs they stand one behind the other
    /// again.
    func testTheOuterTrainLeavesFirstAndTheInnerOneOnceItHasGone() throws {
        for (control, blocks) in [(true, true), (true, false), (false, false)] {
            let label = "traffic control \(control), block sections \(blocks)"
            var yard = try makeYard(sidings: 1, platform: 15_360, runs: [300, 304], control: control, blocks: blocks)
            let inner = try yard.stand("T1", cars: 7, slot: 0, of: 0)
            let outer = try yard.stand("T2", cars: 7, slot: 1, of: 0)
            XCTAssertTrue(try yard.world.isBoxedIn(yard.train(inner), at: yard.depot, turned: true), label)
            XCTAssertFalse(try yard.world.isBoxedIn(yard.train(outer), at: yard.depot, turned: true), label)
            XCTAssertFalse(try yard.world.isBoxedIn(yard.train(inner), at: yard.depot, turned: false), "nothing between it and the buffer stop")
            XCTAssertTrue(try yard.world.isBoxedIn(yard.train(outer), at: yard.depot, turned: false), "the inner train between it and the buffer stop")
            // Until the outer one has left the siding the inner one does
            // not move.
            let stood = try yard.train(inner).position
            var left = false
            while yard.world.clock.now.seconds < 300 * 60, !left {
                try yard.world.advance(ticks: 1)
                XCTAssertNil(yard.tooClose(), label)
                left = try yard.world.standingRange(of: yard.train(outer), on: yard.sidings[0]) == nil
                if !left {
                    XCTAssertEqual(try yard.train(inner).position, stood, label)
                    XCTAssertNil(try yard.train(inner).execution, label)
                }
            }
            XCTAssertTrue(left, "the outer train was sent out for the 05:00, \(label)")
            XCTAssertFalse(try yard.world.isBoxedIn(yard.train(inner), at: yard.depot, turned: true), "the way out is free, \(label)")
            try advance(&yard, to: 330)
            let runs = try XCTUnwrap(yard.world.line(id: yard.line)).runDays
            XCTAssertEqual(runs, [0, 0], "both runs ran, \(label)")
            // The outer train came back to the far end of the siding the
            // inner one had left by then, and the inner one behind it.
            XCTAssertEqual(yard.place(of: outer).map { [$0.siding, $0.slot] }, [0, 0], label)
            XCTAssertEqual(yard.place(of: inner).map { [$0.siding, $0.slot] }, [0, 1], label)
            XCTAssertEqual(yard.world.deadlockedTrains(), [], label)
            XCTAssertEqual(WorldInvariants.violations(in: yard.world), [], label)
        }
    }

    /// With the runs further apart the outer train is back behind the
    /// inner one before the next: it takes that one too, and the inner
    /// one stays where it is, never wanted while it is boxed in.
    func testTheOuterTrainTakesEveryRunWhileItComesBackBetweenThem() throws {
        var yard = try makeYard(sidings: 1, platform: 15_360, runs: [300, 320, 340])
        let inner = try yard.stand("T1", cars: 7, slot: 0, of: 0)
        let outer = try yard.stand("T2", cars: 7, slot: 1, of: 0)
        let stood = try yard.train(inner).position
        while yard.world.clock.now.seconds < 360 * 60 {
            try yard.world.advance(ticks: 1)
            XCTAssertEqual(try yard.train(inner).position, stood)
            XCTAssertNil(try yard.train(inner).execution)
            XCTAssertNil(yard.tooClose())
        }
        XCTAssertEqual(try XCTUnwrap(yard.world.line(id: yard.line)).runDays, [0, 0, 0])
        XCTAssertEqual(yard.place(of: outer).map { [$0.siding, $0.slot] }, [0, 1])
        XCTAssertEqual(yard.world.deadlockedTrains(), [])
        XCTAssertEqual(WorldInvariants.violations(in: yard.world), [])
    }

    /// On a line without a table of runs too (decision 209): the train
    /// nearer the points is the one sent out, and the one behind it once
    /// the line wants a second.
    func testOnALineWithoutRunsTheOuterTrainIsSentOutFirst() throws {
        for control in [true, false] {
            var yard = try makeYard(sidings: 1, platform: 15_360, start: 300, control: control)
            try yard.world.setLineServiceWindow(yard.line, to: .standard)
            try yard.world.setLineTrainsInService(yard.line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
            let inner = try yard.stand("T1", cars: 4, slot: 0, of: 0)
            let outer = try yard.stand("T2", cars: 4, slot: 1, of: 0)
            let stood = try yard.train(inner).position
            var left = false
            for _ in 0..<180 where !left {
                try yard.world.advance(ticks: 1)
                XCTAssertEqual(try yard.train(inner).position, stood, "traffic control \(control)")
                XCTAssertNil(yard.tooClose())
                left = try yard.world.standingRange(of: yard.train(outer), on: yard.sidings[0]) == nil
            }
            XCTAssertTrue(left, "the outer train was sent out, traffic control \(control)")
            try yard.world.setLineTrainsInService(yard.line, to: TrainsInService(peak: 2, offPeak: 2, low: 2))
            var second = false
            for _ in 0..<180 where !second {
                try yard.world.advance(ticks: 1)
                second = try yard.train(inner).position != stood
            }
            XCTAssertTrue(second, "and the inner one after it, traffic control \(control)")
        }
    }

    /// A train of another line stood in the way by hand, which the rules
    /// never do, still boxes the train behind it in: that train is not
    /// sent through the other for its run, nothing is stuck, and once the
    /// other has left for its own run it leaves for its next.
    func testATrainBoxedInByAnotherLinesTrainWaitsForItToLeave() throws {
        var yard = try makeYard(sidings: 2, platform: 15_360, runs: [300, 400])
        let other = try yard.world.createLine(named: "Other", stops: [yard.b, yard.a]).id
        try yard.world.setLineRuns(other, to: [Self.run(at: 330)])
        try yard.world.setLineDepots(other, to: [yard.depot])
        let inner = try yard.stand("T1", cars: 7, slot: 0, of: 0)
        let outer = try yard.stand("O1", cars: 7, slot: 1, of: 0, on: other)
        let stood = try yard.train(inner).position
        while yard.world.clock.now.seconds < 320 * 60 {
            try yard.world.advance(ticks: 1)
            XCTAssertEqual(try yard.train(inner).position, stood)
            XCTAssertNil(try yard.train(inner).execution)
            XCTAssertNil(yard.tooClose())
        }
        XCTAssertEqual(yard.world.deadlockedTrains(), [], "waiting is no deadlock")
        try advance(&yard, to: 420)
        XCTAssertEqual(try XCTUnwrap(yard.world.line(id: other)).runDays, [0], "the other line's train ran its run")
        XCTAssertEqual(try XCTUnwrap(yard.world.line(id: yard.line)).runDays.last, 0, "and the train behind it its next")
        // Back in the depot each has a siding: neither stands behind a
        // train of the other's line.
        XCTAssertEqual(yard.place(of: outer)?.slot, 0)
        XCTAssertEqual(yard.place(of: inner)?.slot, 0)
        XCTAssertEqual(yard.world.deadlockedTrains(), [])
        XCTAssertEqual(WorldInvariants.violations(in: yard.world), [])
    }

    // MARK: - Saves

    /// Nothing new is saved: a world saved with trains one behind another
    /// loads with each in its slot, the same train boxed in, and plays on
    /// to the same state.
    func testASaveKeepsEveryTrainInItsSlot() throws {
        var yard = try makeYard(sidings: 2, platform: 15_360, runs: [300, 306, 312, 318, 324])
        for (index, place) in [(0, 0), (1, 0), (0, 1), (1, 1), (0, 2)].enumerated() {
            try yard.stand("T\(index + 1)", cars: 4, slot: place.1, of: place.0)
        }
        // Mid-morning, some out and some in.
        try advance(&yard, to: 309)
        let data = try JSONEncoder().encode(SavedGame(world: yard.world))
        var loaded = yard
        loaded.world = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded.world, yard.world)
        for id in yard.trains {
            XCTAssertEqual(loaded.place(of: id).map { [$0.siding, $0.slot] }, yard.place(of: id).map { [$0.siding, $0.slot] })
            for turned in [true, false] {
                XCTAssertEqual(try loaded.world.isBoxedIn(loaded.train(id), at: yard.depot, turned: turned),
                               try yard.world.isBoxedIn(yard.train(id), at: yard.depot, turned: turned))
            }
        }
        XCTAssertEqual(loaded.world.depotStablingSlots(yard.depot, length: 3_072), yard.world.depotStablingSlots(yard.depot, length: 3_072))
        try advance(&yard, to: 360)
        try advance(&loaded, to: 360)
        XCTAssertEqual(loaded.world, yard.world, "the loaded game plays on as the saved one")
        XCTAssertEqual(try XCTUnwrap(yard.world.line(id: yard.line)).runDays, [0, 0, 0, 0, 0])
        XCTAssertEqual(Set(yard.trains.compactMap { yard.place(of: $0).map { [$0.siding, $0.slot] } }).count, 5, "each in a slot of its own")
        XCTAssertEqual(yard.world.deadlockedTrains(), [])
        XCTAssertEqual(WorldInvariants.violations(in: yard.world), [])
        XCTAssertNil(WorldInvariants.roundTripProblem(of: yard.world))
    }

    /// A batch of minutes ends where the minutes one by one do: who is
    /// boxed in is asked each minute, not kept from the batch's first.
    func testABatchEndsWhereMinutesDo() throws {
        for control in [true, false] {
            var yard = try makeYard(sidings: 2, platform: 15_360, runs: [300, 303, 306, 309, 330, 333], control: control)
            for (index, place) in [(0, 0), (1, 0), (0, 1), (1, 1), (0, 2)].enumerated() {
                try yard.stand("T\(index + 1)", cars: 4, slot: place.1, of: place.0)
            }
            var batched = yard.world
            try advance(&yard, to: 240 + 150)
            try batched.advance(ticks: 150)
            XCTAssertEqual(batched, yard.world, "traffic control \(control)")
            XCTAssertEqual(try XCTUnwrap(yard.world.line(id: yard.line)).runDays, [0, 0, 0, 0, 0, 0], "traffic control \(control)")
        }
    }

    // MARK: - A whole day

    /// A depot a player builds for a line of 22 trains: 12 sidings of
    /// 240 m, two seven-car trains each. Every train goes out for the
    /// morning and comes back, goes out for the evening and comes back
    /// for the night, and the next morning the same: every run runs, no
    /// two trains ever touch, nothing is stuck, and at night all 22 stand
    /// in the depot, no two in one slot.
    func testTwelveSidingsHoldTwentyTwoTrainsThroughTheDay() throws {
        let count = 22
        let morning = (0..<count).map { Int64(360 + 6 * $0) }, evening = (0..<count).map { Int64(1_080 + 6 * $0) }
        var yard = try makeYard(sidings: 12, platform: 15_360, runs: morning + evening)
        XCTAssertEqual(yard.world.depotStablingCapacity(yard.depot, length: 6 * 1_024), 24)
        for index in 0..<count {
            try yard.stand("T\(index + 1)", cars: 7, slot: index / 12, of: index % 12)
        }
        func night(_ day: Int64, file: StaticString = #filePath, line: UInt = #line) throws {
            let runs = try XCTUnwrap(yard.world.line(id: yard.line)).runDays
            XCTAssertEqual(runs, Array(repeating: day, count: 2 * count), "every run of day \(day) ran", file: file, line: line)
            let places = yard.trains.compactMap { yard.place(of: $0).map { [$0.siding, $0.slot] } }
            XCTAssertEqual(places.count, count, "every train stands in a slot, day \(day)", file: file, line: line)
            XCTAssertEqual(Set(places).count, count, "each in one of its own, day \(day)", file: file, line: line)
            XCTAssertEqual(yard.world.deadlockedTrains(), [], file: file, line: line)
            XCTAssertEqual(WorldInvariants.violations(in: yard.world), [], file: file, line: line)
        }
        try advance(&yard, to: 1_439)
        try night(0)
        try advance(&yard, to: 2 * 1_440 - 1)
        try night(1)
        XCTAssertNil(WorldInvariants.roundTripProblem(of: yard.world))
    }
}
