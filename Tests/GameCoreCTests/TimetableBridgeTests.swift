import Foundation
import GameCore
import GameCoreC
import XCTest

/// Decision 1870 (AND-C): a line's timetable by time of day answers what
/// GameCore answers, its headways are set period by period through
/// GameWorld's commands, and a change that is refused leaves the world as it
/// was.
final class TimetableBridgeTests: XCTestCase {
    private struct Timetable: Decodable, Equatable {
        struct Hours: Decodable, Equatable {
            let startMinute: Int
            let endMinute: Int
        }

        struct Period: Decodable, Equatable {
            let level: String
            let hours: [Hours]
            let targetHeadwayMinutes: Int64?
            let headwayMinutes: Int64?
            let trainsNeeded: Int?
            let runsToday: Int?
        }

        let schema: Int
        let lineId: Int
        let lineIndex: Int
        let hasFixedTimetable: Bool
        let isPaused: Bool
        let currentLevel: String?
        let minHeadwayMinutes: Int64
        let maxHeadwayMinutes: Int64
        let assignedTrains: Int
        let periods: [Period]
    }

    private static var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func load(_ data: Data) throws -> UnsafeMutableRawPointer {
        try XCTUnwrap(data.withUnsafeBytes { bytes in
            worldLoad(bytes.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count), nil, 0)
        })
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

    private func text(_ handle: UnsafeMutableRawPointer, _ line: Int32 = 0) throws -> String {
        let length = worldLineTimetableJSON(handle, line, nil, 0)
        XCTAssertGreaterThan(length, 0)
        var buffer = [CChar](repeating: 0x55, count: Int(length) + 1)
        XCTAssertEqual(worldLineTimetableJSON(handle, line, &buffer, length + 1), length)
        XCTAssertEqual(buffer[Int(length)], 0)
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private func timetable(_ handle: UnsafeMutableRawPointer, _ line: Int32 = 0) throws -> Timetable {
        try JSONDecoder().decode(Timetable.self, from: Data(text(handle, line).utf8))
    }

    /// A new Taiwan game with the Bannan line bought: 4 trains, 07:00.
    private func bannan() throws -> UnsafeMutableRawPointer {
        let handle = try XCTUnwrap(worldCreateTaiwanNew(0))
        XCTAssertEqual(worldBuyLine(handle, "trtc:BL", nil, nil), rgStatusOk)
        return handle
    }

    // MARK: - Reading

    func testAHeadwayLineAnswersWhatGameCoreAnswers() throws {
        let handle = try bannan()
        defer { worldFree(handle) }
        XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, 5, 9, 20), rgStatusOk)
        let world = try world(handle)
        let line = world.lines[0]
        let read = try timetable(handle)
        XCTAssertEqual(read.schema, 1)
        XCTAssertEqual(read.lineId, line.id.rawValue)
        XCTAssertEqual(read.lineIndex, 0)
        XCTAssertFalse(read.hasFixedTimetable)
        XCTAssertFalse(read.isPaused)
        XCTAssertEqual(read.currentLevel, "peak", "07:00")
        XCTAssertEqual(read.minHeadwayMinutes, 2)
        XCTAssertEqual(read.maxHeadwayMinutes, 60)
        XCTAssertEqual(read.assignedTrains, 4)
        XCTAssertEqual(read.periods.map(\.level), ["peak", "offPeak", "low"])
        XCTAssertEqual(read.periods.map(\.targetHeadwayMinutes), [5, 9, 20])
        for (period, level) in zip(read.periods, ServiceLevel.allCases) {
            XCTAssertEqual(period.headwayMinutes, world.lineHeadway(line.id, at: level))
            XCTAssertEqual(period.trainsNeeded, world.lineTrainsInService(line.id, at: level))
            XCTAssertNil(period.runsToday)
        }
        // The Bannan line runs all day: the night is one stretch over midnight.
        XCTAssertEqual(read.periods[0].hours, [.init(startMinute: 420, endMinute: 600), .init(startMinute: 960, endMinute: 1200)])
        XCTAssertEqual(read.periods[1].hours, [.init(startMinute: 600, endMinute: 960), .init(startMinute: 1200, endMinute: 1260)])
        XCTAssertEqual(read.periods[2].hours, [.init(startMinute: 1260, endMinute: 1440 + 420)])
        XCTAssertEqual(try text(handle), try text(handle), "the same bytes each time")
    }

    func testTheHoursStopWhereTheLineIsShut() throws {
        let handle = try bannan()
        var source = try world(handle)
        worldFree(handle)
        let id = source.lines[0].id
        // 06:00 to 00:30: the half hour after midnight joins the evening's.
        try source.setLineServiceWindow(id, to: .hours(open: 360, close: 1470))
        let late = try load(JSONEncoder().encode(SavedGame(world: source)))
        defer { worldFree(late) }
        XCTAssertEqual(try timetable(late).periods[2].hours, [
            .init(startMinute: 360, endMinute: 420), .init(startMinute: 1260, endMinute: 1470),
        ])
        // Shut at the peak: the period has no hours, and nothing runs now.
        try source.setLineServiceWindow(id, to: .hours(open: 1260, close: 1320))
        let night = try load(JSONEncoder().encode(SavedGame(world: source)))
        defer { worldFree(night) }
        let read = try timetable(night)
        XCTAssertNil(read.currentLevel)
        XCTAssertEqual(read.periods.map(\.hours), [[], [], [.init(startMinute: 1260, endMinute: 1320)]])
    }

    /// The Taoyuan Airport MRT, a line with a real timetable.
    func testARealTimetableCountsTodaysRunsAndCannotBeSet() throws {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("SaveFixtures/v107-terminal-platform-wait.json"))
        let handle = try load(data)
        defer { worldFree(handle) }
        let world = try world(handle)
        let line = world.lines[0]
        XCTAssertTrue(line.hasRuns)
        let read = try timetable(handle)
        XCTAssertTrue(read.hasFixedTimetable)
        let weekday = StationDemand.weekday(ofDay: world.clock.now.seconds / GameTime.secondsPerDay)
        let today = line.runs.filter { $0.days & (1 << weekday) != 0 && line.sends($0) }
        XCTAssertFalse(today.isEmpty)
        XCTAssertEqual(read.periods.reduce(0) { $0 + ($1.runsToday ?? 0) }, today.count)
        XCTAssertEqual(read.periods[0].runsToday, today.filter { run in
            let hour = run.times[0].departure % 86_400 / 3_600
            return (7..<10).contains(hour) || (16..<20).contains(hour)
        }.count)
        for period in read.periods {
            XCTAssertNil(period.targetHeadwayMinutes)
            XCTAssertNil(period.headwayMinutes)
            XCTAssertNil(period.trainsNeeded)
        }
        let before = save(handle)
        XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, 5, 5, 5), rgStatusLocked)
        XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, rgHeadwayAutomatic, rgHeadwayKeep, rgHeadwayKeep), rgStatusLocked)
        XCTAssertEqual(save(handle), before)
    }

    func testTheBufferIsNeverOverrunAndABadLineReadsNothing() throws {
        let handle = try bannan()
        defer { worldFree(handle) }
        let length = worldLineTimetableJSON(handle, 0, nil, 0)
        var small = [CChar](repeating: 0x55, count: Int(length) + 1)
        XCTAssertEqual(worldLineTimetableJSON(handle, 0, &small, length), length, "one byte short")
        XCTAssertEqual(small[0], 0)
        XCTAssertTrue(small.dropFirst().allSatisfy { $0 == 0x55 })
        for index in [Int32(-1), 1, .max, .min] {
            XCTAssertEqual(worldLineTimetableJSON(handle, index, nil, 0), -1)
        }
        XCTAssertEqual(worldLineTimetableJSON(nil, 0, nil, 0), -1)
        XCTAssertNil(lineTimetableJSON(nil, lineIndex: 0))
    }

    // MARK: - Setting

    func testEachPeriodIsSetOnItsOwnAndSaved() throws {
        let handle = try bannan()
        defer { worldFree(handle) }
        let bought = try world(handle).lines[0].targetHeadways
        XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, 3, rgHeadwayKeep, rgHeadwayKeep), rgStatusOk)
        XCTAssertEqual(try world(handle).lines[0].targetHeadways, TargetHeadways(peak: 3, offPeak: bought.offPeak, low: bought.low))
        XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, rgHeadwayKeep, 12, rgHeadwayKeep), rgStatusOk)
        XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, rgHeadwayKeep, rgHeadwayKeep, 60), rgStatusOk)
        let reloaded = try load(save(handle))
        defer { worldFree(reloaded) }
        XCTAssertEqual(try world(reloaded).lines[0].targetHeadways, TargetHeadways(peak: 3, offPeak: 12, low: 60))
        XCTAssertEqual(try timetable(reloaded), try timetable(handle))
        // The headway the line's row and card show follows at once.
        var metrics = [Int64](repeating: 0, count: 8)
        XCTAssertEqual(worldLineDispatchInfo(handle, 0, &metrics, 8), 8)
        XCTAssertEqual(metrics[2], 3)
        XCTAssertEqual(worldAdvance(handle, 600), 1)
    }

    func testAutomaticGoesBackToTheTrainsInService() throws {
        let handle = try bannan()
        defer { worldFree(handle) }
        let before = try world(handle).lines[0]
        XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, rgHeadwayAutomatic, rgHeadwayKeep, rgHeadwayAutomatic), rgStatusOk)
        let world = try world(handle)
        let line = world.lines[0]
        XCTAssertEqual(line.targetHeadways, TargetHeadways(offPeak: before.targetHeadways.offPeak))
        XCTAssertEqual(line.trainsInService, before.trainsInService, "the trains set for the period are still there")
        let read = try timetable(handle)
        XCTAssertNil(read.periods[0].targetHeadwayMinutes)
        XCTAssertEqual(read.periods[0].headwayMinutes, world.lineHeadway(line.id, at: .peak))
        XCTAssertNotNil(read.periods[0].headwayMinutes)
        XCTAssertEqual(read.periods[0].trainsNeeded, 4)
        XCTAssertEqual(read.periods[2].trainsNeeded, 2)
    }

    func testAutomaticNeverStopsAPeriodThatRan() throws {
        let handle = try bannan()
        var source = try world(handle)
        worldFree(handle)
        let id = source.lines[0].id
        // Run by headway alone, as a line set up on iOS can be.
        try source.setLineTrainsInService(id, to: .none)
        let bare = try load(JSONEncoder().encode(SavedGame(world: source)))
        defer { worldFree(bare) }
        XCTAssertEqual(worldLineSetPeriodHeadways(bare, 0, rgHeadwayAutomatic, rgHeadwayAutomatic, rgHeadwayAutomatic), rgStatusOk)
        let line = try world(bare).lines[0]
        XCTAssertEqual(line.targetHeadways, .none)
        XCTAssertEqual(line.trainsInService, TrainsInService(peak: 4, offPeak: 4, low: 2))
        XCTAssertTrue(try timetable(bare).periods.allSatisfy { $0.headwayMinutes != nil })

        // A period with no target and no trains is the player's own choice: asking again leaves it.
        try source.setLineTargetHeadways(id, to: TargetHeadways(peak: 6))
        let closed = try load(JSONEncoder().encode(SavedGame(world: source)))
        defer { worldFree(closed) }
        XCTAssertEqual(worldLineSetPeriodHeadways(closed, 0, rgHeadwayKeep, rgHeadwayAutomatic, rgHeadwayAutomatic), rgStatusOk)
        XCTAssertEqual(try world(closed).lines[0].trainsInService, .none)
        XCTAssertNil(try timetable(closed).periods[2].headwayMinutes)
    }

    func testARefusedChangeLeavesTheWorldAsItWas() throws {
        let handle = try bannan()
        defer { worldFree(handle) }
        let before = save(handle)
        for bad in [Int32(1), 61, -2, .max, .min] {
            XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, bad, 5, 5), rgStatusInvalidTarget, "\(bad)")
            XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, 5, bad, 5), rgStatusInvalidTarget, "\(bad)")
            XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, 5, 5, bad), rgStatusInvalidTarget, "\(bad)")
        }
        for index in [Int32(-1), 1, .max, .min] {
            XCTAssertEqual(worldLineSetPeriodHeadways(handle, index, 5, 5, 5), rgStatusInvalidTarget)
        }
        XCTAssertEqual(worldLineSetPeriodHeadways(nil, 0, 5, 5, 5), rgStatusInvalidTarget)
        XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, rgHeadwayKeep, rgHeadwayKeep, rgHeadwayKeep), rgStatusOk)
        XCTAssertEqual(save(handle), before)
    }

    func testAPausedLineKeepsWhatItResumesTo() throws {
        let handle = try bannan()
        defer { worldFree(handle) }
        XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, 4, 8, 15), rgStatusOk)
        XCTAssertEqual(worldLineSetOperating(handle, 0, 0), rgStatusOk)
        XCTAssertTrue(try timetable(handle).isPaused)
        let paused = save(handle)
        XCTAssertEqual(worldLineSetPeriodHeadways(handle, 0, 10, 10, 10), rgStatusLocked)
        XCTAssertEqual(save(handle), paused)
        XCTAssertEqual(worldLineSetOperating(handle, 0, 1), rgStatusOk)
        let read = try timetable(handle)
        XCTAssertFalse(read.isPaused)
        XCTAssertEqual(read.periods.map(\.targetHeadwayMinutes), [4, 8, 15])
    }
}
