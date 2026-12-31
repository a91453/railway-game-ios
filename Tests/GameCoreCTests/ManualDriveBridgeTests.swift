import Foundation
import GameCore
import GameCoreC
@testable import GamePresentation
import XCTest

/// Decision 2451: a train driven by hand through the C interface is taken
/// over, signalled, settled and told of as iOS does it: the same GameCore
/// code answers both, and only a settled run changes the world.
@MainActor
final class ManualDriveBridgeTests: XCTestCase {
    /// `ManualDriveTakeOver` of Android's `ManualDriveBridge.kt`.
    private struct TakeOver: Decodable {
        struct Limit: Decodable {
            let startMicrometres: Int64
            let endMicrometres: Int64
            let speedKmh: Int64
        }

        let schema, trainId, atSecond, cycle, scheduledSeconds: Int64
        let stop: Int
        let lineId: Int?
        let departureSecond: Int64?
        let hasMoreStops: Bool
        let nextDepartureSecond: Int64?
        let assists, protects: Bool
        let trainType: String?
        let performance: TrainPerformance
        let cars: Int
        let carPitchMicrometres, lengthMicrometres, speedMicrometresPerSecond: Int64
        let points, distanceMicrometres, sceneOriginMicrometres: [Int64]
        let originMicrometres, stopMicrometres: Int64
        let bridges, tunnels, tunnelsBehind, surfaces: [[Int64]]
        let turnouts: [Int64]
        let limits: [Limit]
        let gradeStepMicrometres: Int64
        let gradeBillionths: [Int64]
        let rail: String
        let timetableMicrometresPerSecond: [Int64]
        let clearEndMicrometres: Int64?
    }

    private struct Answer: Decodable {
        struct Marks: Decodable { let position, time, handling, total: Int; let grade: String }
        struct Record: Decodable, Equatable { let runs, arrivals, best, earnedCents, last, assisted: Int64 }

        let schema: Int
        let isSettled: Bool
        let reason: String?
        let marks: Marks?
        let riders, bonusCents: Int64?
        let keepsAccounts, isBest, isCapped: Bool?
        let record: Record?
    }

    private struct HUD: Decodable {
        struct Limit: Decodable, Equatable { let speedKmh, metres: Int64 }
        struct Prompt: Decodable, Equatable { let kind: String; let metres, latenessSeconds: Int64? }

        let trainId: Int64
        let language: String
        let lineId: Int?
        let lineName, place, stationName: String?
        let stationId: Int?
        let metresToNext, latenessSeconds: Int64?
        let speedKmh: Int64
        let limitHereKmh: Int64?
        let limitAhead: Limit?
        let prompt: Prompt?
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    /// A bend with its limit; grades, tunnels and signals; a managed company.
    private static let curves = "v58-curve-speed-limits", island = "v107-full-end-south-island", managed = "v92-assisted-run"

    private func open(_ name: String) throws -> UnsafeMutableRawPointer {
        try load(Data(contentsOf: Self.root.appendingPathComponent("SaveFixtures/\(name).json")))
    }

    private func load(_ data: Data) throws -> UnsafeMutableRawPointer {
        let handle = try XCTUnwrap(data.withUnsafeBytes { worldLoad($0.bindMemory(to: UInt8.self).baseAddress, Int64($0.count), nil, 0) })
        addTeardownBlock { @MainActor in worldFree(handle) }
        return handle
    }

    private func save(_ handle: UnsafeMutableRawPointer) -> Data {
        let count = Int(worldSave(handle, nil, 0))
        var bytes = [UInt8](repeating: 0, count: count)
        XCTAssertEqual(Int(worldSave(handle, &bytes, Int64(count))), count)
        return Data(bytes)
    }

    private func world(_ handle: UnsafeMutableRawPointer) throws -> GameWorld {
        try JSONDecoder().decode(SavedGame.self, from: save(handle)).world
    }

    /// The length asked first, then the whole; `nil` for -1.
    private func text(_ call: (UnsafeMutablePointer<CChar>?, Int32) -> Int32) -> Data? {
        let length = call(nil, 0)
        guard length >= 0 else {
            XCTAssertEqual(length, -1)
            return nil
        }
        var buffer = [CChar](repeating: 0x55, count: Int(length) + 1)
        XCTAssertEqual(call(&buffer, length + 1), length, "the same answer again")
        XCTAssertEqual(buffer[Int(length)], 0)
        return Data(buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) })
    }

    private func takeOverText(_ handle: UnsafeMutableRawPointer?, _ train: Int64, assists: Int32 = 0, protects: Int32 = 1) -> Data? {
        text { manualDriveTakeOver(handle, train, assists, protects, $0, $1) }
    }

    private func takeOver(_ handle: UnsafeMutableRawPointer?, _ train: Int64) throws -> TakeOver? {
        try takeOverText(handle, train).map { try JSONDecoder().decode(TakeOver.self, from: $0) }
    }

    private func settle(_ handle: UnsafeMutableRawPointer?, _ json: Data) throws -> Answer? {
        var buffer = [CChar](repeating: 0x55, count: Int(drivenRunSettlementCapacity))
        let length = json.withUnsafeBytes {
            settleDrivenRun(handle, $0.bindMemory(to: UInt8.self).baseAddress, Int64($0.count), &buffer, drivenRunSettlementCapacity)
        }
        guard length >= 0 else { return nil }
        return try JSONDecoder().decode(Answer.self, from: Data(buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }))
    }

    private func settle(_ handle: UnsafeMutableRawPointer?, _ run: DrivenRun) throws -> Answer? { try settle(handle, JSONEncoder().encode(run)) }

    private func hud(_ handle: UnsafeMutableRawPointer?, _ train: Int64, _ language: String = "en") throws -> HUD? {
        try text { driverHUD(handle, train, language, $0, $1) }.map { try JSONDecoder().decode(HUD.self, from: $0) }
    }

    private func metres(_ micrometres: Int64) -> Double { Double(micrometres) / 1_000_000 }

    /// The run as the app makes it of the JSON (`ManualDriveTakeOver.takeOver()`).
    private func drive(_ read: TakeOver) -> ManualDrive {
        let train = ManualDrive.Train(read.performance, type: read.trainType.flatMap(TrainType.init(rawValue:)))
        let rail: ManualDrive.Rail = ["dry": .dry, "wet": .wet, "storm": .storm][read.rail] ?? .snow
        let limits = read.limits.map { ManualDrive.Limit(start: metres($0.startMicrometres), end: metres($0.endMicrometres), speed: Double($0.speedKmh) / 3.6) }
        let grades = read.gradeBillionths.map { Double($0) / 1e9 }
        let timetable = ManualDrive.Course(stop: metres(read.stopMicrometres), limits: limits, scheduled: Double(read.scheduledSeconds), grades: grades, rail: rail)
        let allowance = ManualDrive.allowance(train: train, course: timetable, speeds: read.timetableMicrometresPerSecond.map(metres))
        var drive = ManualDrive(train: train, course: .init(stop: timetable.stop, limits: limits, scheduled: timetable.scheduled + allowance, grades: grades, rail: rail),
                                speed: metres(read.speedMicrometresPerSecond), assists: read.assists, protects: read.protects)
        drive.setSignal(read.clearEndMicrometres.map(metres))
        return drive
    }

    // MARK: - Taking over

    func testOnlyATrainOnATimetableCanBeDriven() throws {
        let handle = try open(Self.curves)
        XCTAssertEqual(canManualDrive(handle, 1), 1)
        for id in [Int64(0), -1, 99, .max, .min] {
            XCTAssertEqual(canManualDrive(handle, id), 0, "\(id)")
            XCTAssertNil(takeOverText(handle, id), "\(id)")
            XCTAssertNil(try hud(handle, id), "\(id)")
        }
        XCTAssertEqual(canManualDrive(nil, 1), 0)
        XCTAssertNil(takeOverText(nil, 1))
        XCTAssertNil(try hud(nil, 1))
        XCTAssertTrue(manualDriveClearEnd(nil, 1, 1, 0).isNaN)
    }

    /// Every train of the saves that can be taken over: the run iOS makes
    /// of the world and the one the app makes of the JSON are one.
    func testARunTakenOverIsTheOneIOSTakesOver() throws {
        var taken = 0, graded = 0, limited = 0, underground = 0, behind = 0, points = 0
        for name in [Self.curves, Self.island, Self.managed] {
            let handle = try open(name)
            let before = save(handle)
            let world = try world(handle)
            for train in world.trains {
                let id = Int64(train.id.rawValue)
                guard let found = world.drivenRunTakeOver(of: train.id, behind: 50 * WorldCoordinate.unitsPerMetre) else {
                    XCTAssertNil(takeOverText(handle, id), "\(name) \(id)")
                    continue
                }
                let read = try XCTUnwrap(takeOver(handle, id), "\(name) \(id)")
                taken += 1
                XCTAssertEqual(read.schema, 1)
                XCTAssertEqual(read.trainId, id)
                XCTAssertEqual(read.atSecond, world.clock.now.seconds)
                XCTAssertEqual(read.departureSecond, train.times?.departure?.seconds)
                XCTAssertEqual(read.lineId, world.assignedLine(of: train.id)?.rawValue)
                XCTAssertEqual(read.hasMoreStops, found.hasMoreStops)
                XCTAssertEqual(read.nextDepartureSecond, found.nextDeparture?.seconds)
                XCTAssertEqual(train.execution, .travellingToStop(read.stop, cycle: read.cycle))
                XCTAssertEqual(read.trainType, train.type?.rawValue)
                XCTAssertEqual(read.performance, train.performance)
                XCTAssertEqual(read.cars, train.cars)
                XCTAssertEqual(read.lengthMicrometres, train.length * 15_625)
                XCTAssertEqual(read.carPitchMicrometres, train.carPitch * 15_625)

                // The track, its heights and where the head is on it.
                XCTAssertEqual(read.points, found.track.coordinates.flatMap { [$0.x, $0.y, $0.z] })
                XCTAssertEqual(read.distanceMicrometres.count * 3, read.points.count)
                XCTAssertEqual(read.distanceMicrometres.first, 0)
                points += read.distanceMicrometres.count
                let head = try XCTUnwrap(train.position.flatMap { world.location(of: $0) }).position
                let origin = found.track.coordinate(at: metres(read.originMicrometres) * 64)
                XCTAssertLessThanOrEqual(max(abs(origin.x - head.x), abs(origin.y - head.y), abs(origin.z - head.z)), 1, "\(name) \(id)")
                for (told, span) in zip(read.bridges + read.tunnels + read.surfaces, found.track.bridgeSpans + found.track.tunnelSpans + found.track.surfaceSpans) {
                    XCTAssertEqual(told.map(metres), [span.lowerBound, span.upperBound], "a unit crosses unrounded")
                }
                XCTAssertEqual(read.tunnels.count, found.track.tunnelSpans.count)
                // Behind the head too, for the cars: each point of the track
                // under them is in a tunnel as its edge says.
                XCTAssertTrue(read.tunnelsBehind.allSatisfy { $0[0] < $0[1] && $0[1] <= 0 })
                behind += read.tunnelsBehind.count
                if case .onEdge(let traversal, let offset)? = train.position, let edge = world.network.edge(traversal.edge) {
                    for back in stride(from: Int64(32), to: min(offset, train.length), by: 640) {
                        let place = traversal.direction == .forward ? offset - back : edge.length - offset + back
                        let isIn = edge.sectionSpans.contains { $0.kind == .tunnel && $0.start < place && place < $0.end }
                        XCTAssertEqual(read.tunnelsBehind.contains { metres($0[0]) <= Double(-back) / 64 && Double(-back) / 64 <= metres($0[1]) }, isIn,
                                       "\(name) \(id) \(back)")
                    }
                }
                XCTAssertEqual(read.turnouts.map(metres), found.track.turnoutMetres)
                XCTAssertEqual(metres(read.gradeStepMicrometres), ManualDrive.gradeStepMetres, "GameCore's step is the driving's")
                XCTAssertEqual(DrivenRunTrack.gradeStepMetres, ManualDrive.gradeStepMetres)
                graded += read.gradeBillionths.isEmpty ? 0 : 1
                limited += read.limits.isEmpty ? 0 : 1
                underground += read.tunnels.isEmpty ? 0 : 1

                let mine = drive(read)
                guard let ios = ManualDriveRun.takeOver(train.id, in: world, protects: true) else {
                    // The one thing the app is left to say: too fast to stop by hand.
                    XCTAssertGreaterThan(mine.speed, try XCTUnwrap(mine.pattern()).speed, "\(name) \(id)")
                    continue
                }
                XCTAssertEqual(mine.train, ios.drive.train)
                XCTAssertEqual(mine.course.stop, ios.drive.course.stop, accuracy: 1e-6)
                XCTAssertEqual(mine.course.scheduled, ios.drive.course.scheduled, accuracy: 1e-4)
                XCTAssertEqual(mine.course.limits, ios.drive.course.limits)
                XCTAssertEqual(mine.course.rail, ios.drive.course.rail)
                XCTAssertEqual(mine.course.grades.count, ios.drive.course.grades.count)
                for (a, b) in zip(mine.course.grades, ios.drive.course.grades) { XCTAssertEqual(a, b, accuracy: 1e-9) }
                XCTAssertEqual(mine.speed, ios.drive.speed, accuracy: 1e-6)
                XCTAssertEqual(mine.signal ?? -1, ios.drive.signal ?? -1, accuracy: 1e-6)
                XCTAssertTrue(mine.protects)
            }
            XCTAssertEqual(save(handle), before, "\(name): taking over changes nothing")
        }
        XCTAssertGreaterThan(taken, 2)
        XCTAssertGreaterThan(limited, 0, "one has a curve's limit on its way")
        XCTAssertGreaterThan(graded, 0, "one climbs or falls")
        XCTAssertGreaterThan(underground, 0, "one goes through a tunnel")
        XCTAssertGreaterThan(behind, 0, "one has cars in a tunnel still")
        XCTAssertGreaterThan(points, 20)
    }

    func testTheDriversSettingsAreToldBack() throws {
        let handle = try open(Self.curves)
        for (assists, protects) in [(Int32(0), Int32(0)), (1, 0), (0, 1), (1, 1)] {
            let read = try JSONDecoder().decode(TakeOver.self, from: XCTUnwrap(takeOverText(handle, 1, assists: assists, protects: protects)))
            XCTAssertEqual(read.assists, assists == 1)
            XCTAssertEqual(read.protects, protects == 1)
        }
    }

    /// Second by second to the stop and off again: `nil` standing and under
    /// 300 m, a run everywhere else.
    func testATrainStandingOrNearItsStopIsWaitedFor() throws {
        let handle = try open(Self.curves)
        XCTAssertEqual(worldSetSpeed(handle, 10), 1)
        var standing = 0, near = 0, running = 0
        for _ in 0..<400 {
            let world = try world(handle)
            let read = try takeOver(handle, 1)
            if let found = world.manualDriveTakeOver(of: TrainID(rawValue: 1)) {
                let left = Double(found.run.length - found.covered) / 64
                XCTAssertEqual(read == nil, left < 300, "\(left) m")
                if left < 300 { near += 1 } else { running += 1 }
                if let read { XCTAssertEqual(metres(read.stopMicrometres), left, accuracy: 3) }
            } else {
                XCTAssertNil(read)
                standing += 1
            }
            XCTAssertEqual(canManualDrive(handle, 1), 1, "waited for, all the same")
            XCTAssertEqual(worldAdvance(handle, 10), 1)
        }
        XCTAssertGreaterThan(standing, 0)
        XCTAssertGreaterThan(near, 0)
        XCTAssertGreaterThan(running, 0)
    }

    // MARK: - Past the stop driven to (decision 2511)

    /// Of every run in these saves: as the train's own timetable has it.
    func testWhetherAndWhenTheTrainLeavesTheStopIsItsTimetables() throws {
        var goingOn = 0, ending = 0
        for name in [Self.curves, Self.island, Self.managed, "v54-depot", "v59-run-depots", "v127-freight-export"] {
            let handle = try open(name)
            XCTAssertEqual(worldSetSpeed(handle, 10), 1)
            for _ in 0..<8 {
                for train in try world(handle).trains {
                    guard let read = try takeOver(handle, Int64(train.id.rawValue)) else { continue }
                    let goesOn = read.stop + 1 < train.timetable.count || train.timetablePeriod != nil
                    XCTAssertEqual(read.hasMoreStops, goesOn, "\(name) \(train.id)")
                    let departure = train.timetable[read.stop].departure.seconds + read.cycle * (train.timetablePeriod ?? 0)
                    XCTAssertEqual(read.nextDepartureSecond, goesOn ? departure : nil, "\(name) \(train.id)")
                    if goesOn { goingOn += 1 } else { ending += 1 }
                }
                XCTAssertEqual(worldAdvance(handle, 200), 1)
            }
        }
        XCTAssertGreaterThan(goingOn, 0)
        XCTAssertGreaterThan(ending, 0, "one runs to where its service ends")
    }

    /// Two stations 3 km apart, and a train on a timetable of its own that
    /// leaves the first at 23:55 and the second at 00:05.
    private func midnight(repeatingEvery period: Int64?) throws -> UnsafeMutableRawPointer {
        var world = try GameWorld(
            bounds: WorldBounds(width: 262_144, height: 16_384),
            economy: GameEconomy(balance: 1_000_000_000, costs: ConstructionCosts(track: 100, station: 1_000, train: 500)),
            clock: GameClock(now: GameTime(seconds: 86_000))
        )
        let y: Int64 = 8_192, x: Int64 = 8_192
        let nodes = try [x, x + 4_096, x + 196_096, x + 200_192].map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: y)) }
        let first = try world.buildTrackEdge(from: nodes[0], to: nodes[1])
        _ = try world.buildTrackEdge(from: nodes[1], to: nodes[2])
        let last = try world.buildTrackEdge(from: nodes[2], to: nodes[3])
        let a = try world.buildStation(named: "A", at: PlanPoint(x: x + 2_048, y: y + 512)).id
        try world.addTrackPlatform(a, on: first, from: 0, to: 4_096)
        let b = try world.buildStation(named: "B", at: PlanPoint(x: x + 198_144, y: y + 512)).id
        try world.addTrackPlatform(b, on: last, from: 0, to: 4_096)
        let train = try world.purchaseTrain(named: "Night").id
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: first, direction: .forward), offset: 4_096))
        try world.setTrainMovementRate(train, to: 1_024)
        func stop(_ station: StationID, _ arrival: Int64, _ departure: Int64) -> ScheduledStop {
            ScheduledStop(station: station, arrival: GameTime(seconds: arrival), departure: GameTime(seconds: departure), reverses: true)
        }
        try world.setTrainTimetable(train, to: [
            ScheduledStop(station: a, arrival: GameTime(seconds: 86_000), departure: GameTime(seconds: 86_100)),
            stop(b, 86_340, 86_700), stop(a, 86_940, 87_100),
        ], repeatingEvery: period)
        try world.startTrainService(train)
        world.setSpeed(.normal)
        return try load(JSONEncoder().encode(SavedGame(world: world)))
    }

    /// The clock counts on over midnight, so 00:05 is 600 s after 23:55 and
    /// not a day before it; and the train does leave when it was told to.
    func testATimetableOverMidnightGoesOnCounting() throws {
        for period in [Int64?.none, 1_200] {
            let handle = try midnight(repeatingEvery: period)
            XCTAssertEqual(worldSetSpeed(handle, 10), 1)
            var told: [[Int64?]] = [], due: Int64?
            for _ in 0..<200 {
                if let read = try takeOver(handle, 1), told.last?[0] != read.departureSecond {
                    if let due { XCTAssertGreaterThanOrEqual(try XCTUnwrap(read.departureSecond), due, "never before it was told to") }
                    told.append([read.departureSecond, read.nextDepartureSecond])
                    XCTAssertEqual(read.hasMoreStops, read.nextDepartureSecond != nil)
                    due = read.nextDepartureSecond
                }
                XCTAssertEqual(worldAdvance(handle, 10), 1)
            }
            if period == nil {
                XCTAssertEqual(told, [[86_100, 86_700], [86_700, nil]], "one trip there and back, and no more")
            } else {
                // Its last stop is where it starts again: it stands on there
                // until the first departure of the next time round.
                XCTAssertEqual(told.prefix(3), [[86_100, 86_700], [86_700, 87_100], [87_300, 87_900]])
            }
        }
    }

    // MARK: - The signal ahead

    func testTheEndOfTheClearTrackIsReadForTheRunTakenOver() throws {
        let handle = try open(Self.island)
        XCTAssertTrue(manualDriveClearEnd(handle, 1, 1, 0).isNaN, "nothing taken over yet")
        XCTAssertEqual(worldSetSpeed(handle, 10), 1)
        var held = 0, clear = 0
        for _ in 0..<12 where held == 0 || clear == 0 {
            let before = try world(handle)
            for train in before.trains {
                let id = Int64(train.id.rawValue)
                guard let read = try takeOver(handle, id) else { continue }
                let track = try XCTUnwrap(before.drivenRunTakeOver(of: train.id, behind: 3_200)).track
                let end = manualDriveClearEnd(handle, id, Int32(read.stop), read.cycle)
                XCTAssertEqual(end.isNaN ? nil : end, track.clearEnd(in: before))
                XCTAssertEqual(read.clearEndMicrometres, end.isNaN ? nil : Int64((end * 1_000_000).rounded()))
                if end.isNaN {
                    clear += 1
                } else {
                    held += 1
                    XCTAssertGreaterThanOrEqual(end, 0)
                    XCTAssertLessThan(end, metres(read.stopMicrometres))
                }
                // Another run's is not told.
                XCTAssertTrue(manualDriveClearEnd(handle, id, Int32(read.stop) + 1, read.cycle).isNaN)
                XCTAssertTrue(manualDriveClearEnd(handle, id, Int32(read.stop), read.cycle + 1).isNaN)
                XCTAssertTrue(manualDriveClearEnd(handle, id + 1_000, Int32(read.stop), read.cycle).isNaN)
                // Later it is read of the world as it is then, on the same track.
                XCTAssertEqual(worldAdvance(handle, 10), 1)
                let later = manualDriveClearEnd(handle, id, Int32(read.stop), read.cycle)
                XCTAssertEqual(later.isNaN ? nil : later, track.clearEnd(in: try world(handle)))
                break
            }
            XCTAssertEqual(worldAdvance(handle, 200), 1)
        }
        XCTAssertGreaterThan(held, 0, "one is held by a signal")
        XCTAssertGreaterThan(clear, 0, "and one is not")
    }

    // MARK: - Settling

    private func run(_ train: Int, outcome: DrivenRun.Outcome = .stopped, offset: Int64 = 10, lateness: Int64 = 2_000, assisted: Bool = false) -> DrivenRun {
        DrivenRun(train: TrainID(rawValue: train), outcome: outcome, offset: offset, lateness: lateness, overspeed: 0, usedEmergency: false, assisted: assisted)
    }

    func testARunIsSettledAsTheWorldSettlesIt_andASaveKeepsIt() throws {
        for name in [Self.managed, Self.curves] {
            let handle = try open(name)
            XCTAssertEqual(worldSetSpeed(handle, 10), 1)
            var expected = try world(handle)
            for assisted in [false, true] {
                XCTAssertEqual(worldAdvance(handle, 300), 1)
                expected = try world(handle)
                let run = run(1, assisted: assisted)
                let settled = try expected.settleDrivenRun(run)
                let answer = try XCTUnwrap(settle(handle, run))
                XCTAssertTrue(answer.isSettled)
                XCTAssertNil(answer.reason)
                XCTAssertEqual(answer.marks?.position, settled.marks.position)
                XCTAssertEqual(answer.marks?.time, settled.marks.time)
                XCTAssertEqual(answer.marks?.handling, settled.marks.handling)
                XCTAssertEqual(answer.marks?.total, settled.marks.total)
                XCTAssertEqual(answer.marks?.grade, settled.marks.grade.rawValue)
                XCTAssertEqual(answer.riders, settled.riders)
                XCTAssertEqual(answer.bonusCents, settled.bonus.amount)
                XCTAssertEqual(answer.keepsAccounts, settled.keepsAccounts)
                XCTAssertEqual(answer.isBest, settled.isBest)
                XCTAssertEqual(answer.isCapped, settled.isCapped)
                let record = settled.record
                XCTAssertEqual(answer.record, .init(runs: record.runs, arrivals: record.arrivals, best: Int64(record.best),
                                                    earnedCents: record.earned.amount, last: record.last, assisted: record.assisted))
            }
            // The save written now is a version 132 one that reads back the same.
            let data = save(handle)
            XCTAssertEqual(SavedGame.currentVersion, 132)
            let loaded = try world(load(data))
            XCTAssertEqual(loaded.driving, expected.driving)
            XCTAssertNotNil(loaded.driving)
            XCTAssertEqual(loaded.economy, expected.economy)
            XCTAssertEqual(loaded.accounts, expected.accounts)
        }
    }

    func testARefusedRunChangesNothing() throws {
        let handle = try open(Self.managed)
        XCTAssertEqual(worldSetSpeed(handle, 10), 1)
        XCTAssertEqual(worldAdvance(handle, 300), 1)
        XCTAssertEqual(try settle(handle, run(1))?.isSettled, true)
        let after = save(handle)
        XCTAssertEqual(try settle(handle, run(1))?.reason, "invalidDrivenRun", "settled already, under 20 s ago")
        XCTAssertEqual(try settle(handle, run(99))?.reason, "unknownTrain")
        XCTAssertEqual(try settle(handle, run(1, offset: 51 * 64))?.reason, "invalidDrivenRun", "no stop is that far off")
        XCTAssertEqual(try settle(handle, run(1, offset: .min))?.reason, "invalidDrivenRun")
        for text in ["", "{}", "[1]", "{\"train\":1}", "{\"train\":1,\"outcome\":\"flew\",\"offset\":0,\"lateness\":0,\"overspeed\":0,\"usedEmergency\":false}"] {
            XCTAssertEqual(try settle(handle, Data(text.utf8))?.reason, "unreadable", text)
        }
        XCTAssertNil(try settle(nil, run(1)))

        // No room for the answer: not settled either.
        XCTAssertEqual(worldAdvance(handle, 300), 1)
        let later = save(handle)
        let json = try JSONEncoder().encode(run(1))
        json.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self).baseAddress, count = Int64(raw.count)
            var small = [CChar](repeating: 0x55, count: 1_023)
            XCTAssertEqual(settleDrivenRun(handle, bytes, count, &small, 1_023), -1)
            XCTAssertEqual(settleDrivenRun(handle, bytes, count, nil, 1_024), -1)
        }
        XCTAssertEqual(save(handle), later)
        XCTAssertNotEqual(after, later, "the clock went on")
        XCTAssertEqual(try settle(handle, run(1))?.isSettled, true, "and can be now")
    }

    // MARK: - The driving display

    func testTheDisplaysFiguresAreIOSs() throws {
        let handle = try open(Self.curves)
        XCTAssertEqual(worldSetSpeed(handle, 10), 1)
        var kinds = Set<String>(), limits = 0
        for step in 0..<160 {
            let world = try world(handle)
            let (code, language) = [("en", DisplayLanguage.english), ("zh-Hant", .traditionalChinese), ("ja", .japanese)][step % 3]
            let mine = try XCTUnwrap(hud(handle, 1, code)), ios = try XCTUnwrap(world.map3DDriverHUD(of: TrainID(rawValue: 1), in: language))
            XCTAssertEqual(mine.trainId, 1)
            XCTAssertEqual(mine.language, code)
            XCTAssertEqual(mine.lineId, ios.line?.rawValue)
            XCTAssertEqual(mine.lineName, ios.lineName)
            XCTAssertEqual(mine.stationName, ios.placeName)
            XCTAssertEqual(mine.stationId.flatMap { world.station(id: StationID(rawValue: $0)) }?.name, ios.placeName)
            switch ios.place {
            case .next?: XCTAssertEqual(mine.place, "next")
            case .at?: XCTAssertEqual(mine.place, "at")
            case nil: XCTAssertNil(mine.place)
            }
            XCTAssertEqual(mine.metresToNext, ios.metresToNext)
            XCTAssertEqual(mine.latenessSeconds, ios.lateness)
            XCTAssertEqual(mine.speedKmh, ios.speed)
            XCTAssertEqual(mine.limitHereKmh, ios.limitHere)
            XCTAssertEqual(mine.limitAhead, ios.limitAhead.map { .init(speedKmh: $0.speed, metres: $0.metres) })
            switch ios.prompt {
            case .approaching(_, let metres)?: XCTAssertEqual(mine.prompt, .init(kind: "approaching", metres: metres, latenessSeconds: nil))
            case .arrived(let lateness)?: XCTAssertEqual(mine.prompt, .init(kind: "arrived", metres: nil, latenessSeconds: lateness))
            case nil: XCTAssertNil(mine.prompt)
            }
            kinds.formUnion([mine.place, mine.prompt?.kind].compactMap { $0 })
            limits += mine.limitHereKmh == nil && mine.limitAhead == nil ? 0 : 1
            XCTAssertEqual(worldAdvance(handle, 20), 1)
        }
        XCTAssertEqual(kinds, ["next", "at", "approaching", "arrived"])
        XCTAssertGreaterThan(limits, 0)
    }

    // MARK: - What Android's tests read

    /// `ManualDriveBridgeJsonTest` reads these files in place of the native
    /// library; `MANUAL_DRIVE_JSON_NEW=1` writes them anew.
    func testAndroidsSamplesAreWhatTheInterfaceSays() throws {
        let folder = Self.root.appendingPathComponent("Android/app/src/test/resources/manual-drive")
        var samples: [(String, Data?)] = []
        for (name, train) in [(Self.curves, Int64(1)), (Self.island, 1)] {
            let handle = try open(name)
            samples.append(("take-over-\(name).json", takeOverText(handle, train, assists: 1)))
            samples.append(("hud-\(name).json", text { driverHUD(handle, train, "zh-Hant", $0, $1) }))
        }
        let handle = try open(Self.managed)
        XCTAssertEqual(worldSetSpeed(handle, 10), 1)
        XCTAssertEqual(worldAdvance(handle, 300), 1)
        for name in ["settled", "refused"] {
            let json = try JSONEncoder().encode(run(1, assisted: true))
            samples.append(("\(name).json", json.withUnsafeBytes { raw in
                var buffer = [CChar](repeating: 0, count: 1_024)
                let length = settleDrivenRun(handle, raw.bindMemory(to: UInt8.self).baseAddress, Int64(raw.count), &buffer, 1_024)
                return Data(buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) })
            }))
        }
        for (name, said) in samples {
            let said = try XCTUnwrap(said, name), file = folder.appendingPathComponent(name)
            if ProcessInfo.processInfo.environment["MANUAL_DRIVE_JSON_NEW"] == "1" {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try (said + Data("\n".utf8)).write(to: file)
            }
            XCTAssertEqual(try Data(contentsOf: file), said + Data("\n".utf8), "\(name): MANUAL_DRIVE_JSON_NEW=1 writes it anew")
        }
    }
}
